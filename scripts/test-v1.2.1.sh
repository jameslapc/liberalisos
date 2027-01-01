#!/bin/bash
# test-v1.2.1.sh: offline tests for Liberalis V1.2.1 (dGPU battery cutoff).
# Fake /sys, /dev, /etc and Cardwire config; never touches the real system.
# Called by welcome/run-tests.sh; can also run alone: bash scripts/test-v1.2.1.sh
# ok() always succeeds, so "test && ok || bad" is safe here.
# shellcheck disable=SC2015
set -uo pipefail
export LC_ALL=C
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B="$ROOT/branding/rootfs"
LX="$B/usr/libexec/liberalis"
HELPER="$ROOT/welcome/src/liberalis-welcome-helper"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; fail=1; }
export LIBERALIS_POWER_LIB="$LX/liberalis-power-lib.sh"
unset LIBERALIS_CARDWIRE_ACTIVE LIBERALIS_CARDWIRE_BUSCTL LIBERALIS_DGPU_PROC LIBERALIS_DGPU_FUSER

# ---------------------------------------------------------------------------
# Fake G14: AC adapter, battery, asus-armoury dgpu_disable + gpu_mux_mode,
# NVIDIA GPU 0000:64:00.0 (+ audio .1), its DRM card with an HDMI connector.
S="$T/sys"; D="$T/dev"; E="$T/etc"; ST="$T/state"; RUN="$T/run"
mk_gpu() {
    local g="$S/bus/pci/devices/0000:64:00.0" a="$S/bus/pci/devices/0000:64:00.1"
    mkdir -p "$g/power" "$g/driver" "$a"
    echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
    echo 0x10de >"$a/vendor"; echo 0x040300 >"$a/class"
}
mk_sys() {
    rm -rf "$S" "$D" "$E" "$ST" "$RUN"
    mkdir -p "$S/class/power_supply/ACAD" "$S/class/power_supply/BAT0" "$S/bus/pci/devices/0000:65:00.0" \
        "$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable" \
        "$S/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode" \
        "$S/class/drm/card1/device" "$S/class/drm/card1-HDMI-A-1" "$D/dri" "$E/liberalis" "$ST"
    echo Mains >"$S/class/power_supply/ACAD/type"; echo 1 >"$S/class/power_supply/ACAD/online"
    echo Battery >"$S/class/power_supply/BAT0/type"
    echo 0x1002 >"$S/bus/pci/devices/0000:65:00.0/vendor"; echo 0x030000 >"$S/bus/pci/devices/0000:65:00.0/class"
    echo 0 >"$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
    echo 1 >"$S/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value"
    echo 0x10de >"$S/class/drm/card1/device/vendor"; echo disabled >"$S/class/drm/card1-HDMI-A-1/enabled"
    : >"$D/nvidia0"; : >"$D/nvidiactl"
    mk_gpu
}
ATTR() { cat "$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
unplug() { echo 0 >"$S/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$S/class/power_supply/ACAD/online"; }
cat >"$T/fuser" <<'FU'
#!/bin/bash
# fake fuser: pids from $FAKE_FUSER_PIDS, exit 1 when none
[ -n "${FAKE_FUSER_PIDS:-}" ] || exit 1
echo " $FAKE_FUSER_PIDS"
FU
cat >"$T/rescan" <<RS
#!/bin/bash
# fake PCI rescan: the GPU reappears only while dgpu_disable=0
[ "\$(cat "$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$S/bus/pci/devices/0000:64:00.0"; mkdir -p "\$g/power" "\$g/driver"
echo 0x10de >"\$g/vendor"; echo 0x030000 >"\$g/class"; echo suspended >"\$g/power/runtime_status"
echo rescan >>"$T/rescan.log"
RS
chmod +x "$T/fuser" "$T/rescan"
export LIBERALIS_POWER_SYSFS="$S" LIBERALIS_POWER_ETC="$E" LIBERALIS_POWER_SHARE="$B/usr/share" \
       LIBERALIS_POWER_RUN="$RUN" LIBERALIS_DGPU_STATE="$ST" LIBERALIS_DGPU_DEV="$D" \
       LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_TEST=1 LIBERALIS_DGPU_TEST_RESCAN="$T/rescan" \
       LIBERALIS_DGPU_SETTLE=0 LIBERALIS_CARDWIRE_TOML="$E/cardwire/cardwire.toml" LIBERALIS_CARDWIRE_CLI=/nonexistent
DG() { "$LX/liberalis-dgpu-cutoff" "$@"; }
GPU="$S/bus/pci/devices/0000:64:00.0"

echo "== dGPU cutoff: default off"
mk_sys
st=$(DG status)
echo "$st" | grep -qx "cutoff=off" && echo "$st" | grep -qx "dgpu_disable=0" && ok "status: cutoff=off, dgpu_disable=0" || bad "status: $st"
unplug; DG apply >/dev/null
[ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && ok "cutoff off: battery leaves the GPU alone" || bad "acted while off"

echo "== dGPU cutoff: on, battery, idle GPU"
mk_sys
mkdir -p "$E/cardwire"
cat >"$E/cardwire/cardwire.toml" <<'TOML'
[global_settings]
restore_gpu_states = true
switch_on_display = false

[global_settings.battery_switch]
enabled = true
ac_mode = "hybrid"
bat_mode = "integrated"

[experimental_features]
advanced_nvidia_blocking = true
TOML
out=$(DG enable)
[ "$(cat "$E/liberalis/dgpu-cutoff")" = on ] && ok "enable writes /etc/liberalis/dgpu-cutoff=on" || bad "enable: $out"
grep -A1 'battery_switch\]' "$E/cardwire/cardwire.toml" | grep -q 'enabled = false' && [ "$(cat "$ST/cardwire-battery-switch.prev")" = true ] \
  && ok "Cardwire battery switch turned off (previous value kept)" || bad "cardwire: $out"
grep -q 'bat_mode = "integrated"' "$E/cardwire/cardwire.toml" && ok "rest of cardwire.toml kept" || bad "cardwire.toml mangled"
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q "next time you unplug" && ok "enable on AC: waits for unplug" || bad "enable on AC cut off"
unplug; out=$(DG apply)
[ "$(ATTR)" = 1 ] && [ ! -d "$GPU" ] && [ ! -d "$S/bus/pci/devices/0000:64:00.1" ] && [ -e "$ST/dgpu-cutoff-active" ] \
  && ok "battery: GPU + audio removed from PCI, dgpu_disable=1, marker set" || bad "cutoff: $out"
[ -d "$S/bus/pci/devices/0000:65:00.0" ] && ok "iGPU untouched" || bad "iGPU removed!"
out=$(DG apply); echo "$out" | grep -q "already off" && ok "second battery run: already off" || bad "repeat: $out"
plug; out=$(DG apply)
[ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && [ ! -e "$ST/dgpu-cutoff-active" ] && echo "$out" | grep -q "back at 0000:64:00.0" \
  && ok "AC: dgpu_disable=0, PCI rescan, GPU back, logged" || bad "restore: $out"
DG status | grep -q '^last=.*GPU back at 0000:64:00.0' && ok "status shows last result" || bad "last result"

echo "== dGPU cutoff: busy GPU is never cut"
mk_sys; echo on >"$E/liberalis/dgpu-cutoff"; unplug
out=$(FAKE_FUSER_PIDS="$$" DG apply)
[ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && echo "$out" | grep -q "waiting: in use by" && ok "process on /dev/nvidia*: waits, retries later" || bad "busy proc: $out"
grep -q "waiting: in use" "$ST/dgpu-cutoff.last" && ok "busy reason logged for status" || bad "busy not logged"
echo enabled >"$S/class/drm/card1-HDMI-A-1/enabled"
out=$(DG apply); [ "$(ATTR)" = 0 ] && echo "$out" | grep -q "NVIDIA output card1-HDMI-A-1" && ok "monitor on NVIDIA HDMI: waits" || bad "display: $out"
echo disabled >"$S/class/drm/card1-HDMI-A-1/enabled"; echo active >"$GPU/power/runtime_status"
# V1.2.2: KWin can keep the GPU awake; with no app on it, awake no longer blocks.
out=$(DG apply); [ "$(ATTR)" = 1 ] && echo "$out" | grep -q "still awake" && ok "GPU awake but no app on it: cut off (V1.2.2)" || bad "awake: $out"
DG restore >/dev/null
echo suspended >"$GPU/power/runtime_status"; echo 0 >"$S/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value"
out=$(DG apply); [ "$(ATTR)" = 0 ] && echo "$out" | grep -q "dGPU-only" && ok "MUX in dGPU-only mode: skipped" || bad "mux: $out"
echo 1 >"$S/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value"
out=$(DG apply); [ "$(ATTR)" = 1 ] && ok "idle again: cut off" || bad "after busy: $out"

echo "== recovery paths"
out=$(DG restore); [ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && ok "restore (dgpu-restore): forced 0 + rescan" || bad "restore: $out"
# Firmware kept dgpu_disable=1 over a reboot, booting on AC.
DG apply >/dev/null; plug; [ "$(ATTR)" = 1 ] || bad "setup"
out=$(DG boot); [ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && ok "boot on AC: GPU brought back" || bad "boot AC: $out"
unplug; DG apply >/dev/null
out=$(DG sleep-pre); [ "$(ATTR)" = 1 ] && ok "sleep on battery: stays off" || bad "sleep-pre battery"
plug; out=$(DG sleep-pre); [ "$(ATTR)" = 0 ] && ok "sleep on AC: GPU back first" || bad "sleep-pre AC: $out"
unplug; DG apply >/dev/null
out=$(DG shutdown); [ "$(ATTR)" = 0 ] && [ ! -e "$ST/dgpu-cutoff-active" ] && ok "shutdown/stop: dgpu_disable=0 for the next boot" || bad "shutdown: $out"
# GPU missing with dgpu_disable already 0 (the V1.2 case): restore just rescans.
rm -rf "$GPU"; out=$(DG restore); [ -d "$GPU" ] && ok "dgpu_disable=0 but GPU missing: restore rescans" || bad "rescan only: $out"
# Firmware refuses the write.
cat >"$T/rescan-never" <<'RN'
#!/bin/bash
exit 0
RN
chmod +x "$T/rescan-never"
DG apply >/dev/null; plug
out=$(LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-never" DG restore); rc=$?
[ "$rc" -ne 0 ] && echo "$out" | grep -q "reboot while plugged in" && ok "GPU does not come back: says reboot plugged in (exit $rc)" || bad "no-comeback: $out"
DG restore >/dev/null

echo "== disable"
mkdir -p "$E/cardwire"; printf '[global_settings.battery_switch]\nenabled = false\nbat_mode = "integrated"\n' >"$E/cardwire/cardwire.toml"
echo true >"$ST/cardwire-battery-switch.prev"
unplug; DG apply >/dev/null; [ "$(ATTR)" = 1 ] || bad "setup2"
out=$(DG disable)
[ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && [ "$(cat "$E/liberalis/dgpu-cutoff")" = off ] && ok "disable on battery: GPU back, cutoff=off" || bad "disable: $out"
grep -A1 'battery_switch\]' "$E/cardwire/cardwire.toml" | grep -q 'enabled = true' && [ ! -e "$ST/cardwire-battery-switch.prev" ] \
  && ok "disable puts Cardwire's battery switch back" || bad "cardwire restore: $(cat "$E/cardwire/cardwire.toml")"
DG apply >/dev/null; [ "$(ATTR)" = 0 ] && ok "off again: battery leaves the GPU alone" || bad "acted after disable"
echo 1 >"$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
out=$(DG disable); [ "$(ATTR)" = 1 ] && echo "$out" | grep -q "did not set it" && ok "dgpu_disable=1 set by another tool: disable leaves it, says how to restore" || bad "foreign: $out"
echo 0 >"$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"

echo "== old Cardwire config format + no dgpu_disable switch"
mk_sys; mkdir -p "$E/cardwire"; printf 'auto_apply_gpu_state = true\nbattery_auto_switch = true\nbattery_auto_switch_mode = "hybrid"\n' >"$E/cardwire/cardwire.toml"
DG enable >/dev/null; grep -qx 'battery_auto_switch = false' "$E/cardwire/cardwire.toml" && ok "old format: battery_auto_switch = false" || bad "old cardwire format"
mk_sys; rm -rf "$S/class/firmware-attributes"
out=$(DG enable); rc=$?; [ "$rc" -eq 3 ] && [ ! -e "$E/liberalis/dgpu-cutoff" ] && ok "no dgpu_disable switch: enable refuses (exit 3)" || bad "unsupported: $out"
st=$(DG status); echo "$st" | grep -q '^dgpu_disable=none' && ok "status on a laptop without the switch" || bad "status unsupported: $st"
# Legacy asus-nb-wmi path.
mk_sys; rm -rf "$S/class/firmware-attributes"; mkdir -p "$S/devices/platform/asus-nb-wmi"; echo 0 >"$S/devices/platform/asus-nb-wmi/dgpu_disable"
echo on >"$E/liberalis/dgpu-cutoff"; unplug; DG apply >/dev/null
[ "$(cat "$S/devices/platform/asus-nb-wmi/dgpu_disable")" = 1 ] && ok "asus-nb-wmi dgpu_disable path works" || bad "nb-wmi path"

echo "== hooked into liberalis-power-source"
mk_sys; echo on >"$E/liberalis/dgpu-cutoff"; echo tuned-ppd >"$E/liberalis/power-manager"; unplug
LIBERALIS_DGPU_TOOL="$LX/liberalis-dgpu-cutoff" LIBERALIS_TUNED_ADM=/bin/true "$LX/liberalis-power-source" >/dev/null
[ "$(ATTR)" = 1 ] && ok "power-source (tuned-ppd manager) runs the cutoff" || bad "power-source tuned-ppd"
echo asusctl >"$E/liberalis/power-manager"; plug
cat >"$T/tadm" <<'TA'
#!/bin/bash
[ "$1" = active ] && echo "Current active profile: liberalis-ac"
exit 0
TA
chmod +x "$T/tadm"
LIBERALIS_DGPU_TOOL="$LX/liberalis-dgpu-cutoff" LIBERALIS_TUNED_ADM="$T/tadm" "$LX/liberalis-power-source" >/dev/null
[ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && ok "power-source (asusctl hybrid) on AC brings it back" || bad "power-source asusctl"
out=$(LIBERALIS_DGPU_TOOL="$LX/liberalis-dgpu-cutoff" LIBERALIS_TUNED_ADM="$T/tadm" "$LX/liberalis-power-source" --dry-run)
echo "$out" | grep -q "would run: .*liberalis-dgpu-cutoff apply" && ok "power-source --dry-run only prints" || bad "dry: $out"
out=$(LIBERALIS_POWER_LIBEXEC="$LX" "$B/usr/bin/liberalis-power" status 2>&1)
echo "$out" | grep -q "dGPU battery cutoff  *on" && echo "$out" | grep -q "dgpu_disable  *0" && ok "liberalis-power status: cutoff + dgpu_disable" || bad "status: $out"
out=$(LIBERALIS_POWER_LIBEXEC="$LX" "$B/usr/bin/liberalis-power" dgpu-cutoff status); echo "$out" | grep -qx cutoff=on && ok "liberalis-power dgpu-cutoff status" || bad "cli status: $out"

echo "== systemd units"
for u in liberalis-dgpu-cutoff.service liberalis-dgpu-retry.service liberalis-dgpu-retry.timer; do
  [ -f "$B/usr/lib/systemd/system/$u" ] && ok "$u present" || bad "$u missing"
done
grep -q '^ExecStop=.*liberalis-dgpu-cutoff shutdown' "$B/usr/lib/systemd/system/liberalis-dgpu-cutoff.service" && grep -q '^RemainAfterExit=yes' "$B/usr/lib/systemd/system/liberalis-dgpu-cutoff.service" \
  && ok "cutoff service restores at shutdown (ExecStop)" || bad "no shutdown restore"
grep -q 'sleep-pre' "$B/usr/lib/systemd/system-sleep/liberalis-power-source" && ok "sleep hook calls sleep-pre" || bad "sleep hook"
grep -q '^enable liberalis-dgpu-cutoff.service' "$B/usr/lib/systemd/system-preset/80-liberalis.preset" && ok "preset enables the (inert) cutoff service" || bad "preset"

echo "== Welcome helper (dry run)"
out=$(LIBERALIS_WELCOME_DGPU_TOOL="$LX/liberalis-dgpu-cutoff" "$HELPER" --dry-run install dgpu-cutoff-on 2>&1)
echo "$out" | grep -q "RESULT_OK dgpu-cutoff:on" && ok "dgpu-cutoff-on" || bad "helper on: $out"
out=$("$HELPER" --dry-run install dgpu-cutoff-off 2>&1); echo "$out" | grep -q "RESULT_OK dgpu-cutoff:off" && ok "dgpu-cutoff-off" || bad "helper off: $out"
"$HELPER" --dry-run install dgpu-cutoff-on dgpu-cutoff-off >/dev/null 2>&1; [ $? -eq 4 ] && ok "on + off together rejected (exit 4)" || bad "mutual exclusion"
out=$("$HELPER" --dry-run status 2>&1); echo "$out" | grep -q "STATUS dgpu-cutoff" && ok "helper status reports dgpu-cutoff" || bad "helper status"
unset LIBERALIS_POWER_SYSFS LIBERALIS_POWER_ETC LIBERALIS_DGPU_TEST LIBERALIS_DGPU_STATE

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
UPENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/nosys")
mkdir -p "$T/nosys"
snap() { (cd "$1" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort); }

echo "== upgrade 1.2.1 from V1.2 (fake root)"
UR="$T/root"; mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.sh" >"$T/u12.txt" 2>&1 || { bad "V1.2 setup failed"; tail "$T/u12.txt"; }
# Make it look like the real V1.2 files (older power-source, no dGPU lines).
printf '#!/bin/bash\n# V1.2 liberalis-power-source\nexit 0\n' >"$UR/usr/libexec/liberalis/liberalis-power-source"
sed -i -E 's/BUILD_LABEL = "V1\.2\.[0-9]+"/BUILD_LABEL = "V1.2"/' "$UR/usr/share/liberalis-welcome/catalog.py"
rm -f "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" "$UR/usr/lib/systemd/system/liberalis-dgpu-"*
grep -q '^BUILD_ID="v1.2"$' "$UR/etc/os-release" || bad "setup: not v1.2"
UP() { env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.1.sh" "$@"; }
snap "$UR" >"$T/b.txt"; UP --dry-run >"$T/d.txt" 2>&1 || bad "dry run exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
grep -q "new     /usr/libexec/liberalis/liberalis-dgpu-cutoff" "$T/d.txt" && ok "dry run lists the new tool" || bad "dry run list"
UP >"$T/u1.txt" 2>&1 || { bad "upgrade exit"; tail -20 "$T/u1.txt"; }
UP >"$T/u2.txt" 2>&1 || bad "second run exit"
grep -q "Summary: 0 new, 0 updated" "$T/u2.txt" && ok "second run: Summary: 0 new, 0 updated" || { bad "not idempotent"; grep -E "new|update|change" "$T/u2.txt"; }
grep -q '^BUILD_ID="v1.2.1"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2.1"$' "$UR/etc/os-release" && ok "os-release v1.2.1" || bad "os-release"
[ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] && [ -f "$UR/usr/lib/systemd/system/liberalis-dgpu-retry.timer" ] && ok "V1.2.1 files installed" || bad "files"
grep -q dgpu_step "$UR/usr/libexec/liberalis/liberalis-power-source" && ok "power-source updated" || bad "power-source not updated"
grep -qE 'BUILD_LABEL = "V1\.2\.[1-9]"' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "Welcome V1.2.1+ installed" || bad "welcome"
[ -L "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-cutoff.service" ] && ok "cutoff service enabled (inert)" || bad "unit"
[ ! -e "$UR/etc/liberalis/dgpu-cutoff" ] && ok "cutoff stays OFF after the upgrade" || bad "cutoff turned on by upgrade!"
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" && ok "undervolt.conf untouched" || bad "undervolt"

echo "== rollback 1.2.1 (cutoff on and GPU off at the time)"
mk_sys; echo 1 >"$S/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; rm -rf "$S/bus/pci/devices/0000:64:00.0"
echo on >"$UR/etc/liberalis/dgpu-cutoff"; mkdir -p "$UR/var/lib/liberalis"; : >"$UR/var/lib/liberalis/dgpu-cutoff-active"
mkdir -p "$UR/etc/cardwire"; printf '[global_settings.battery_switch]\nenabled = false\n' >"$UR/etc/cardwire/cardwire.toml"; echo true >"$UR/var/lib/liberalis/cardwire-battery-switch.prev"
RB() { LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$S" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan" LIBERALIS_DGPU_SETTLE=0 "$ROOT/scripts/liberalis-rollback-1.2.1.sh" "$@"; }
snap "$UR" >"$T/b.txt"; RB --dry-run >"$T/r0.txt" 2>&1 || bad "rollback dry exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry run changed things"
RB >"$T/r1.txt" 2>&1 || { bad "rollback exit"; tail -20 "$T/r1.txt"; }
[ "$(ATTR)" = 0 ] && [ -d "$GPU" ] && ok "rollback: NVIDIA GPU back on first (dgpu_disable=0, rescan)" || { bad "rollback gpu"; cat "$T/r1.txt"; }
grep -q 'enabled = true' "$UR/etc/cardwire/cardwire.toml" && ok "rollback: Cardwire battery switch put back" || bad "rollback cardwire"
grep -q '^BUILD_ID="v1.2"$' "$UR/etc/os-release" && ok "rollback: os-release v1.2" || bad "rollback os-release"
grep -q 'V1.2 liberalis-power-source' "$UR/usr/libexec/liberalis/liberalis-power-source" && ok "rollback: V1.2 power-source restored" || bad "rollback power-source"
grep -q 'BUILD_LABEL = "V1.2"$' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "rollback: Welcome V1.2 restored" || bad "rollback welcome"
[ ! -e "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] && [ ! -e "$UR/usr/lib/systemd/system/liberalis-dgpu-cutoff.service" ] \
  && [ ! -e "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-cutoff.service" ] && ok "rollback: V1.2.1 files + unit link removed" || bad "rollback files"
[ ! -e "$UR/etc/liberalis/dgpu-cutoff" ] && [ ! -e "$UR/var/lib/liberalis/dgpu-cutoff-active" ] && ok "rollback: cutoff config + marker removed" || bad "rollback state files"
[ -x "$UR/usr/libexec/liberalis/liberalis-power-lib.sh" ] || [ -f "$UR/usr/libexec/liberalis/liberalis-power-lib.sh" ] && ok "rollback: V1.2 files kept" || bad "rollback removed V1.2 files"
ls -d "$UR"/var/lib/liberalis/upgrade-1.2.1.rolled-back-* >/dev/null 2>&1 && ok "rollback: state kept as .rolled-back" || bad "rollback state dir"

echo "== upgrade 1.2.1 straight from V1.1 (chains V1.2)"
UR="$T/root11"; mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.1.sh" >"$T/c1.txt" 2>&1 || { bad "chained upgrade exit"; tail -20 "$T/c1.txt"; }
grep -q "running the V1.2 upgrade first" "$T/c1.txt" && ok "V1.1: runs the V1.2 upgrade first" || bad "no chain"
grep -q '^BUILD_ID="v1.2.1"$' "$UR/etc/os-release" && ok "ends as v1.2.1" || bad "chained os-release: $(grep BUILD_ID "$UR/etc/os-release")"
[ "$(cat "$UR/etc/tuned/active_profile" 2>/dev/null)" = liberalis-ac ] && [ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] && ok "V1.2 hybrid + V1.2.1 tool both installed" || bad "chained content"
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.1.sh" >"$T/c2.txt" 2>&1
! grep -q "running the V1.2 upgrade first" "$T/c2.txt" && grep -q "Summary: 0 new, 0 updated" "$T/c2.txt" && ok "second run: no chain, nothing to do" || bad "chained second run"
LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/nosys" "$ROOT/scripts/liberalis-rollback-1.2.1.sh" >"$T/c3.txt" 2>&1
grep -q "liberalis-rollback-1.2.sh" "$T/c3.txt" && grep -q '^BUILD_ID="v1.2"$' "$UR/etc/os-release" && ok "rollback says how to get back to V1.1" || { bad "chained rollback"; cat "$T/c3.txt"; }

echo
[ "$fail" -eq 0 ] && echo "V1.2.1 tests: all passed" || echo "V1.2.1 tests: FAILURES"
exit $fail
