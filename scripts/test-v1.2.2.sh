#!/bin/bash
# test-v1.2.2.sh: offline tests for Liberalis V1.2.2 (Liberalis Power, the
# Cardwire-aware dGPU cutoff, Desktop on Radeon only, upgrade + rollback).
# Uses the fake G14 from fake-g14.sh; never touches the real system.
# Called by welcome/run-tests.sh; can also run alone: bash scripts/test-v1.2.2.sh
# ok() always succeeds, so "test && ok || bad" is safe here.
# shellcheck disable=SC2015
set -uo pipefail
export LC_ALL=C
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B="$ROOT/branding/rootfs"
LX="$B/usr/libexec/liberalis"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; fail=1; }
export LIBERALIS_POWER_LIB="$LX/liberalis-power-lib.sh"
F="$T/g14"
fresh() {  # a new fake G14 on battery, Cardwire as on the test G14
    unset KWIN_DRM_DEVICES
    eval "$("$ROOT/scripts/fake-g14.sh" "$F")"
    export LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_PROC="$T/proc" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan"
    export LIBERALIS_POWER_RUN="$F/run"
    rm -rf "$T/proc"; mkdir -p "$T/proc"
    plug   # turn the cutoff on while plugged in; unplug before "apply"
}
ATTR() { cat "$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
PROP() { cat "$F/cardwire-bus/$1"; }
BUSLOG() { cat "$F/cardwire-bus/log" 2>/dev/null; }
holder() { mkdir -p "$T/proc/$1"; echo "$2" >"$T/proc/$1/comm"; }  # <pid> <comm>
unplug() { echo 0 >"$F/sys/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$F/sys/class/power_supply/ACAD/online"; }
cat >"$T/fuser" <<'FU'
#!/bin/bash
# fake fuser: pids from $FAKE_FUSER_PIDS, exit 1 when none
[ -n "${FAKE_FUSER_PIDS:-}" ] || exit 1
echo " $FAKE_FUSER_PIDS"
FU
cat >"$T/rescan" <<'RS'
#!/bin/bash
# fake PCI rescan: the NVIDIA GPU comes back while dgpu_disable=0
s=$LIBERALIS_POWER_SYSFS
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
RS
chmod +x "$T/fuser" "$T/rescan"
DG() { "$LX/liberalis-dgpu-cutoff" "$@"; }
DK() { "$LX/liberalis-desktop-gpu" "$@"; }

echo "== Cardwire settings: read from cardwired over D-Bus, not the stale file"
fresh
out=$(DG status)
echo "$out" | grep -q '^cardwire_battery_switch=true$' && ok "switch on battery = on (daemon), although cardwire.toml says false (the V1.2.1 bug)" || bad "status: $out"
echo "$out" | grep -q '^cardwire_source=cardwired$' && ok "source: cardwired" || bad "source"
echo "$out" | grep -q '^cardwire_ac_mode=hybrid$' && echo "$out" | grep -q '^cardwire_nvidia_block=true$' \
  && echo "$out" | grep -q '^cardwire_auto_apply=true$' && echo "$out" | grep -q '^cardwire_display_switch=true$' \
  && echo "$out" | grep -q '^cardwire_mode=hybrid$' && ok "status shows all five Cardwire GUI settings + mode" || bad "settings: $out"

echo "== enable: Switch mode on battery off (verified); the rest untouched"
out=$(DG enable 2>&1)
echo "$out" | grep -q 'turned off (verified)' && [ "$(PROP Config.BatteryAutoSwitch)" = "b false" ] && ok "BatteryAutoSwitch set false over D-Bus and read back" || bad "enable: $out"
! echo "$out" | grep -q 'already off' && ok "no false 'already off'" || bad "said already off"
[ "$(cat "$F/state/cardwire-battery-switch.prev" 2>/dev/null)" = true ] && ok "old value remembered for disable" || bad "prev not saved"
[ "$(PROP Config.BatteryAutoSwitchMode)" = "u 1" ] && [ "$(PROP Config.ExternalDisplayAutoSwitch)" = "b true" ] \
  && [ "$(PROP Config.ExperimentalNvidiaBlock)" = "b true" ] && [ "$(PROP Config.AutoApplyGpuState)" = "b true" ] \
  && ok "AC=Hybrid, display auto-switch, NVIDIA block, auto apply unchanged" || bad "other settings changed: $(BUSLOG)"
! BUSLOG | grep -qE 'BatteryAutoSwitchMode|ExternalDisplay|ExperimentalNvidia|AutoApply' && ok "never written" || bad "wrote other settings"

echo "== on battery with cardwired + nvidia-powerd holding /dev/nvidia*"
# V1.2.6: kwin_wayland holding the GPU's own nodes now blocks the cut (a PCI
# remove would wait forever in the NVIDIA driver); see test-v1.2.6.sh.
unplug; holder 2823 kwin_wayland; holder 1758 cardwired; holder 1500 nvidia-powerd
echo active >"$F/sys/bus/pci/devices/0000:64:00.0/power/runtime_status"
out=$(FAKE_FUSER_PIDS="1758 1500" DG apply 2>&1)
[ "$(ATTR)" = 1 ] && ok "cutoff fires: dgpu_disable=1" || bad "did not cut: $out"
[ "$(PROP Mode.Mode)" = "u 0" ] && ok "Cardwire switched to Integrated first" || bad "mode $(PROP Mode.Mode)"
BUSLOG | grep -n 'Mode u 0' >/dev/null && ok "mode change logged before the cut" || bad "no mode set"
[ "$(cat "$F/state/cardwire-mode.prev" 2>/dev/null)" = hybrid ] && ok "previous mode (hybrid) remembered" || bad "mode.prev"

echo "== a real app on the dGPU still blocks"
fresh; DG enable >/dev/null 2>&1; unplug
holder 2823 kwin_wayland; holder 4242 steam
out=$(FAKE_FUSER_PIDS="2823 4242" DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out$(DG status)" | grep -q 'steam(4242)' && ok "waits for steam(4242); kwin not named" || bad "app case: $out"
! echo "$out$(DG status | grep ^last)" | grep -q 'kwin_wayland' && ok "kwin_wayland not blamed" || bad "kwin blamed"
[ "$(PROP Mode.Mode)" = "u 1" ] && ok "Cardwire left in Hybrid while an app uses the GPU" || bad "mode switched although blocked"
holder 4243 python3
out=$(FAKE_FUSER_PIDS="4243" DG apply 2>&1); [ "$(ATTR)" = 0 ] && ok "CUDA/python holder blocks too" || bad "python3"
# V1.2.6: an ignored app that still has the GPU open only passes with DGPU_STRICT_HOLDERS=0.
printf 'DGPU_IGNORE_HOLDERS=kwin_wayland,cardwired,python3\nDGPU_STRICT_HOLDERS=0\n' >"$F/etc/liberalis/power.conf"
out=$(FAKE_FUSER_PIDS="4243" DG apply 2>&1); [ "$(ATTR)" = 1 ] && ok "DGPU_IGNORE_HOLDERS in /etc/liberalis/power.conf is honoured" || bad "ignore list: $out"

echo "== Cardwire's battery switch turned back on in its app while the cutoff is on"
fresh; DG enable >/dev/null 2>&1; unplug; echo "b true" >"$F/cardwire-bus/Config.BatteryAutoSwitch"
FAKE_FUSER_PIDS="" DG apply >/dev/null 2>&1
[ "$(PROP Config.BatteryAutoSwitch)" = "b false" ] && [ "$(ATTR)" = 1 ] && ok "turned off again at the next cut" || bad "self-heal"
echo "b true" >"$F/cardwire-bus/Config.BatteryAutoSwitch"
DG cardwire-sync >/dev/null 2>&1; [ "$(PROP Config.BatteryAutoSwitch)" = "b false" ] && ok "cardwire-sync (run by the upgrade) turns it off" || bad "cardwire-sync"

echo "== plugged in: GPU back, Cardwire back to Hybrid"
plug; out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ -d "$F/sys/bus/pci/devices/0000:64:00.0" ] && ok "dgpu_disable=0 + rescan" || bad "restore: $out"
[ "$(PROP Mode.Mode)" = "u 1" ] && [ ! -e "$F/state/cardwire-mode.prev" ] && ok "Cardwire Hybrid again" || bad "mode back: $(PROP Mode.Mode)"
[ "$(PROP Config.BatteryAutoSwitch)" = "b false" ] && ok "switch on battery stays off while the cutoff is on" || bad "switch flipped"

echo "== disable puts Cardwire's battery switch back"
out=$(DG disable 2>&1)
[ "$(PROP Config.BatteryAutoSwitch)" = "b true" ] && echo "$out" | grep -q 'turned back on' && ok "BatteryAutoSwitch true again" || bad "disable: $out"

echo "== cardwired refuses the write"
fresh; : >"$F/cardwire-bus/refuse.BatteryAutoSwitch"
out=$(DG enable 2>&1)
echo "$out" | grep -q 'WARNING.*could not be turned off' && [ "$(PROP Config.BatteryAutoSwitch)" = "b true" ] && ok "warns instead of claiming success" || bad "refuse: $out"

echo "== cardwired stopped: the config file is used"
fresh; export LIBERALIS_CARDWIRE_ACTIVE=0
printf '[global_settings.battery_switch]\nenabled = true\nac_mode = "Hybrid"\n' >"$F/etc/cardwire/cardwire.toml"
out=$(DG enable 2>&1)
grep -q '^enabled = false$' "$F/etc/cardwire/cardwire.toml" && grep -q 'ac_mode = "Hybrid"' "$F/etc/cardwire/cardwire.toml" && ok "file edited, AC mode kept" || bad "file: $out"
grep -q '^cardwire_source=file$' <<<"$(DG status)" && ok "status: source file" || bad "source file"
printf 'battery_auto_switch = true\nbattery_auto_switch_mode = "Hybrid"\n' >"$F/etc/cardwire/cardwire.toml"; rm -f "$F/state/cardwire-battery-switch.prev"
DG disable >/dev/null 2>&1; DG enable >/dev/null 2>&1
grep -q '^battery_auto_switch = false$' "$F/etc/cardwire/cardwire.toml" && ok "older Cardwire config layout handled" || bad "old layout"
unset LIBERALIS_CARDWIRE_ACTIVE

echo "== logging tag"
grep -q '^TAG=liberalis-dgpu-cutoff$' "$LX/liberalis-dgpu-cutoff" && ok "journalctl -t liberalis-dgpu-cutoff" || bad "tag"
grep -q '^TAG=liberalis-desktop-gpu$' "$LX/liberalis-desktop-gpu" && ok "journalctl -t liberalis-desktop-gpu" || bad "tag2"

echo "== Desktop on Radeon only"
fresh
want="$F/dev/dri/by-path/pci-0000\\:65\\:00.0-card"
[ "$(DK resolve)" = "$want" ] && ok "resolves the Radeon by-path node, colons escaped" || bad "resolve: $(DK resolve)"
grep -q '^desktop_radeon=off$' <<<"$(DK status)" && [ -z "$(DK login)" ] && ok "default off: login sets nothing" || bad "default"
DK on >/dev/null && [ "$(DK login)" = "$want" ] && ok "on: login prints the value" || bad "on"
env_out=$(PATH="$T/envbin:$PATH" bash -c '
  sed "s#/usr/libexec/liberalis/liberalis-desktop-gpu#'"$LX"'/liberalis-desktop-gpu#g" "$1" >"$2"; . "$2"; printf %s "${KWIN_DRM_DEVICES:-}"' _ \
  "$B/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" "$T/env.sh")
[ "$env_out" = "$want" ] && ok "Plasma env script exports KWIN_DRM_DEVICES" || bad "env script: $env_out"
DK session-ok
DK login >/dev/null; DK login >/dev/null
[ -z "$(DK login)" ] && grep -q 'last_skipped=.*did not reach the desktop' <<<"$(DK status)" && ok "two failed logins: the third skips it" || bad "recovery"
DK session-ok; [ "$(DK login)" = "$want" ] && ok "desktop reached once: used again" || bad "session-ok"
DK session-ok
mv "$F/dev/dri/by-path/pci-0000:65:00.0-card" "$T/node"
[ -z "$(DK login)" ] && ok "Radeon node missing: ignored (no black screen)" || bad "missing node"
mv "$T/node" "$F/dev/dri/by-path/pci-0000:65:00.0-card"
echo 0 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value"
[ -z "$(DK login)" ] && ok "MUX in dGPU-only mode: ignored" || bad "mux"
echo 1 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value"
rm -rf "$F/sys/class/drm/card1-eDP-1"
[ -z "$(DK login)" ] && ok "Radeon not driving the panel: ignored" || bad "no eDP"
DK off >/dev/null; grep -q '^desktop_radeon=off$' <<<"$(DK status)" && ok "off" || bad "off"

echo "== Liberalis Power helper (pkexec target)"
H="$LX/liberalis-power-helper"
for a in dgpu-cutoff-on dgpu-cutoff-off dgpu-restore tdp-on tdp-off desktop-radeon-on desktop-radeon-off; do
    "$H" --dry-run "$a" 2>&1 | grep -q "RESULT_OK $a" || bad "helper $a"
done; ok "all seven actions accepted (dry run)"
"$H" --dry-run 'rm -rf /' >/dev/null 2>&1; [ $? -eq 2 ] && ok "unknown action rejected" || bad "helper accepted junk"
"$H" --dry-run tdp-on tdp-off >/dev/null 2>&1; [ $? -eq 2 ] && ok "one action per call" || bad "two actions"
grep -q 'org.liberalis.power.manage' "$ROOT/welcome/data/org.liberalis.power.policy" \
  && grep -q '/usr/libexec/liberalis/liberalis-power-helper' "$ROOT/welcome/data/org.liberalis.power.policy" && ok "polkit policy names the helper" || bad "policy"

# ---------------------------------------------------------------------------
mk_root() {  # <dir> <build id>: a fake installed Liberalis (ASUS, asusctl)
    local r=$1
    rm -rf "$r"
    mkdir -p "$r/etc/liberalis" "$r/etc/bluetooth" "$r/etc/asusd" "$r/usr/lib/systemd/system" \
        "$r/etc/systemd/system/multi-user.target.wants" "$r/usr/share/liberalis"
    printf 'NAME="LiberalisOS"\nID=liberalis\nBUILD_ID="%s"\nIMAGE_VERSION="%s"\n' "$2" "${2^^}" >"$r/etc/os-release"
    echo CO_OFFSET=-10 >"$r/etc/liberalis/undervolt.conf"
    echo asusctl >"$r/etc/liberalis/power-manager"
    printf '[Policy]\n#AutoEnable=true\n' >"$r/etc/bluetooth/main.conf"
    for u in tuned tuned-ppd power-profiles-daemon stratisd asusd; do : >"$r/usr/lib/systemd/system/$u.service"; done
    for u in tuned tuned-ppd power-profiles-daemon; do ln -s /dev/null "$r/etc/systemd/system/$u.service"; done
}
unset LIBERALIS_POWER_SYSFS LIBERALIS_POWER_ETC LIBERALIS_POWER_SHARE LIBERALIS_DGPU_TEST LIBERALIS_DGPU_STATE \
      LIBERALIS_DESKTOP_GPU_TEST LIBERALIS_DESKTOP_GPU_STATE LIBERALIS_DESKTOP_GPU_DEV LIBERALIS_CARDWIRE_BUSCTL \
      LIBERALIS_CARDWIRE_ACTIVE LIBERALIS_POWER_RUN
UPENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/nosys")
mkdir -p "$T/nosys"
snap() { (cd "$1" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort); }
UR="$T/root"
UP() { env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.2.sh" "$@"; }
RB() { env LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/nosys" "$ROOT/scripts/liberalis-rollback-1.2.2.sh" "$@"; }

echo "== upgrade 1.2.2 from V1.2.1 (fake root)"
mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.1.sh" >"$T/s.txt" 2>&1 || { bad "V1.2.1 setup"; tail "$T/s.txt"; }
sed -i -E 's/BUILD_LABEL = "V1\.2\.[0-9]+"/BUILD_LABEL = "V1.2.1"/' "$UR/usr/share/liberalis-welcome/catalog.py"
grep -q '^BUILD_ID="v1.2.1"$' "$UR/etc/os-release" || bad "setup: not v1.2.1"
# The V1.2.1 setup copied from this (V1.2.2) tree: make it look like real V1.2.1.
printf '#!/bin/bash\n# V1.2.1 liberalis-dgpu-cutoff\nexit 0\n' >"$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff"
rm -rf "$UR/usr/libexec/liberalis/liberalis-desktop-gpu" "$UR/usr/libexec/liberalis/liberalis-power-helper" \
       "$UR/usr/bin/liberalis-power-gui" "$UR/usr/share/liberalis-welcome/liberalis_ui.py" \
       "$UR/usr/share/applications/liberalis-power.desktop" "$UR/usr/share/polkit-1/actions/org.liberalis.power.policy" \
       "$UR/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" "$UR/etc/xdg/autostart/liberalis-desktop-gpu-ok.desktop"
find "$UR/usr/share/icons" -name 'liberalis-power.*' -delete 2>/dev/null
echo on >"$UR/etc/liberalis/dgpu-cutoff"
snap "$UR" >"$T/b.txt"; UP --dry-run >"$T/d.txt" 2>&1 || bad "dry run exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
grep -q "liberalis-desktop-gpu" "$T/d.txt" && grep -q "liberalis-power-gui" "$T/d.txt" && ok "dry run lists the new files" || bad "dry run list"
UP >"$T/u1.txt" 2>&1 || { bad "upgrade exit"; tail -20 "$T/u1.txt"; }
UP >"$T/u2.txt" 2>&1 || bad "second run exit"
grep -q "Summary: 0 new, 0 updated" "$T/u2.txt" && ok "second run: nothing to do" || { bad "not idempotent"; grep -E "new|update" "$T/u2.txt"; }
grep -q '^BUILD_ID="v1.2.2"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2.2"$' "$UR/etc/os-release" && ok "os-release v1.2.2" || bad "os-release"
for f in usr/libexec/liberalis/liberalis-desktop-gpu usr/libexec/liberalis/liberalis-power-helper usr/bin/liberalis-power-gui \
         usr/share/polkit-1/actions/org.liberalis.power.policy usr/share/applications/liberalis-power.desktop \
         etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh etc/xdg/autostart/liberalis-desktop-gpu-ok.desktop \
         usr/share/liberalis-welcome/liberalis_ui.py; do
    [ -e "$UR/$f" ] || bad "missing /$f"
done; ok "V1.2.2 files installed"
grep -q 'BatteryAutoSwitch' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" && ok "new cutoff (Cardwire over D-Bus)" || bad "old cutoff"
grep -qE 'BUILD_LABEL = "V1\.2\.[2-9]"' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "Welcome V1.2.2+" || bad "welcome"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && [ ! -e "$UR/etc/liberalis/desktop-radeon" ] && ok "cutoff setting kept; Desktop on Radeon only stays off" || bad "settings changed"
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" && ok "undervolt.conf untouched" || bad "undervolt"

echo "== rollback 1.2.2"
echo on >"$UR/etc/liberalis/desktop-radeon"; mkdir -p "$UR/var/lib/liberalis"; echo hybrid >"$UR/var/lib/liberalis/cardwire-mode.prev"
snap "$UR" >"$T/b.txt"; RB --dry-run >"$T/r0.txt" 2>&1 || bad "rollback dry exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry run changed things"
RB >"$T/r1.txt" 2>&1 || { bad "rollback exit"; tail -20 "$T/r1.txt"; }
grep -q '^BUILD_ID="v1.2.1"$' "$UR/etc/os-release" && ok "os-release v1.2.1" || bad "rollback os-release"
grep -q 'BUILD_LABEL = "V1.2.1"' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "Welcome V1.2.1 restored" || bad "rollback welcome"
for f in usr/libexec/liberalis/liberalis-desktop-gpu usr/libexec/liberalis/liberalis-power-helper usr/bin/liberalis-power-gui \
         etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh etc/liberalis/desktop-radeon var/lib/liberalis/cardwire-mode.prev; do
    [ ! -e "$UR/$f" ] || bad "still there: /$f"
done; ok "V1.2.2 files, Desktop on Radeon only and Cardwire state removed"
[ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] && grep -q 'V1.2.1 liberalis-dgpu-cutoff' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" && ok "V1.2.1 cutoff back" || bad "cutoff not rolled back"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && ok "cutoff setting kept" || bad "cutoff setting"

echo "== upgrade 1.2.2 straight from V1.1 (chains)"
mk_root "$UR" v1.1
UP >"$T/c1.txt" 2>&1 || { bad "chained exit"; tail -20 "$T/c1.txt"; }
grep -q '^BUILD_ID="v1.2.2"$' "$UR/etc/os-release" && [ -x "$UR/usr/bin/liberalis-power-gui" ] && [ "$(cat "$UR/etc/tuned/active_profile" 2>/dev/null)" = liberalis-ac ] \
  && ok "V1.1 -> V1.2.2 in one run" || bad "chain: $(grep BUILD_ID "$UR/etc/os-release")"
UP >"$T/c2.txt" 2>&1; grep -q "Summary: 0 new, 0 updated" "$T/c2.txt" && ok "second run: nothing to do" || bad "chained second run"

echo
[ "$fail" -eq 0 ] && echo "V1.2.2 tests: all passed" || echo "V1.2.2 tests: FAILURES"
exit $fail
