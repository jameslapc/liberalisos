#!/bin/bash
# test-v1.2.4.sh: offline tests for Liberalis V1.2.4 (EGL vendor pin,
# AC restore poll/rescan, TDP reapply, status/GUI, Cardwire re-assert,
# cumulative upgrade + rollback). Uses the fake G14 from fake-g14.sh;
# never touches the real system.
#   bash scripts/test-v1.2.4.sh
# shellcheck disable=SC2015,SC2005,SC2016,SC2119,SC2120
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
fresh() {
    unset KWIN_DRM_DEVICES __EGL_VENDOR_LIBRARY_FILENAMES
    eval "$("$ROOT/scripts/fake-g14.sh" "$F")"
    export LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_PROC="$T/proc" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan"
    export LIBERALIS_POWER_RUN="$F/run"
    unset LIBERALIS_ASUSD_STATE
    export LIBERALIS_DGPU_GRAPHICAL=1
    rm -rf "$T/proc"; mkdir -p "$T/proc" "$F/run"
    rm -f "$T/fuser.pids"
    unset FAKE_FUSER_PIDS
    plug
}
ATTR() { cat "$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
PROP() { cat "$F/cardwire-bus/$1"; }
unplug() { echo 0 >"$F/sys/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$F/sys/class/power_supply/ACAD/online"; }
GPUDIR="$F/sys/bus/pci/devices/0000:64:00.0"
cat >"$T/fuser" <<'FU'
#!/bin/bash
pf=$(dirname "$0")/fuser.pids
if [ -s "$pf" ]; then
    echo " $(cat "$pf")"
    exit 0
fi
[ -n "${FAKE_FUSER_PIDS:-}" ] || exit 1
echo " $FAKE_FUSER_PIDS"
FU
cat >"$T/rescan" <<'RS'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
RS
chmod +x "$T/fuser" "$T/rescan"
DG() { "$LX/liberalis-dgpu-cutoff" "$@"; }
DK() { "$LX/liberalis-desktop-gpu" "$@"; }

echo "== EGL vendor pin (Desktop on Radeon only)"
fresh
json="$T/50_mesa.json"; echo '{}' >"$json"
DK on >/dev/null
# Rewrite the env script to call this tree's desktop-gpu, then source it.
env_run() {  # prints KWIN and EGL after sourcing
    local egl=${1:-}
    PATH="$T/envbin:$PATH" LIBERALIS_EGL_VENDOR="$egl" bash -c '
      sed "s#/usr/libexec/liberalis/liberalis-desktop-gpu#'"$LX"'/liberalis-desktop-gpu#g" "$1" >"$2"
      . "$2"
      printf "KWIN=%s\nEGL=%s\n" "${KWIN_DRM_DEVICES:-}" "${__EGL_VENDOR_LIBRARY_FILENAMES:-}"
    ' _ "$B/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" "$T/env.sh"
}
out=$(env_run "$json")
echo "$out" | grep -q '^KWIN=' && echo "$out" | grep -q "EGL=$json" \
  && ok "on + mesa json present: exports KWIN_DRM_DEVICES and __EGL_VENDOR_LIBRARY_FILENAMES" \
  || bad "EGL on: $out"
out=$(env_run "$T/missing-mesa.json")
echo "$out" | grep -q '^EGL=$' && echo "$out" | grep -q '^KWIN=.' \
  && ok "on but json missing: KWIN set, EGL not exported" || bad "EGL missing json: $out"
DK off >/dev/null
out=$(env_run "$json")
echo "$out" | grep -q '^KWIN=$' && echo "$out" | grep -q '^EGL=$' \
  && ok "feature off: neither KWIN nor EGL exported" || bad "EGL off: $out"
grep -q '__EGL_VENDOR_LIBRARY_FILENAMES' "$B/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" \
  && grep -q '50_mesa.json' "$B/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" \
  && ok "env script contains the guarded Mesa EGL export" || bad "env script text"

echo "== AC restore: poll rescan until 10de, then cardwired"
fresh
DG enable >/dev/null 2>&1
# Card already "cut": disable=0 (the V1.2.3 false failure), GPU gone
plug
echo 0 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
rm -rf "$GPUDIR"
: >"$F/state/dgpu-cutoff-active"
# Delay the GPU until the 3rd rescan
cat >"$T/rescan" <<'RS'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
c=$(dirname "$0")/rescan.count
n=0; [ -f "$c" ] && n=$(cat "$c")
n=$((n + 1)); echo "$n" >"$c"
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
[ "$n" -ge 3 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
RS
chmod +x "$T/rescan"
rm -f "$T/rescan.count"
export LIBERALIS_DGPU_RESCAN_TRIES=20 LIBERALIS_DGPU_RESCAN_SLEEP=0
out=$(DG restore 2>&1)
echo "$out" | grep -q 'PCI rescan 3/' && [ -d "$GPUDIR" ] && [ "$(ATTR)" = 0 ] \
  && echo "$out" | grep -q 'NVIDIA GPU is back' \
  && ok "restore rescans until 10de appears, then succeeds" || bad "delayed rescan: $out"
echo "$(DG status)" | grep -q '^gpu_restore=ok$' && ok "status gpu_restore=ok after a good restore" || bad "gpu_restore after ok: $(DG status | grep gpu_restore)"
# Mode re-asserted (default hybrid when no prev, or saved)
[ "$(PROP Mode.Mode)" = "u 1" ] && ok "Cardwire re-asserted Hybrid after restore" || bad "mode after restore: $(PROP Mode.Mode)"
last=$(DG status | sed -n 's/^last=//p')
echo "$last" | grep -qi 'GPU back' && ok "last result reports a successful restore" || bad "last after restore: $last"

echo "== AC restore: still missing after rescans is a reported failure"
fresh
DG enable >/dev/null 2>&1
plug
echo 0 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
rm -rf "$GPUDIR"
: >"$F/state/dgpu-cutoff-active"
cat >"$T/rescan" <<'RS'
#!/bin/bash
# Never bring the GPU back.
exit 0
RS
chmod +x "$T/rescan"
export LIBERALIS_DGPU_RESCAN_TRIES=3 LIBERALIS_DGPU_RESCAN_SLEEP=0
out=$(DG restore 2>&1) || true
echo "$out" | grep -q 'restore FAILED' && [ ! -d "$GPUDIR" ] \
  && ok "restore reports failure if 10de never appears" || bad "missing GPU restore: $out"
st=$(DG status)
echo "$st" | grep -q '^gpu_restore=failed$' && echo "$st" | grep -q '^nvidia_on_pci=no$' \
  && echo "$st" | grep -q '^dgpu_disable=0$' \
  && ok "status: gpu_restore=failed while dgpu_disable=0 and no PCI GPU" || bad "failed status: $st"
# Restore the default rescan helper for later tests
cat >"$T/rescan" <<'RS'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
RS
chmod +x "$T/rescan"
unset LIBERALIS_DGPU_RESCAN_TRIES
export LIBERALIS_DGPU_RESCAN_SLEEP=0

echo "== already-off cut updates last result; session-up reapplies TDP"
fresh
DG enable >/dev/null 2>&1
unplug
mkdir -p "$F/state"
printf 'waiting: desktop not up yet\n' >"$F/state/dgpu-cutoff-last"
echo 1 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
rm -rf "$GPUDIR"
: >"$F/state/dgpu-cutoff-active"
# Fake tdp reapply
cat >"$T/tdp" <<'TD'
#!/bin/bash
echo "tdp reapply $*" >>"$(dirname "$0")/tdp.log"
echo "OK reapplied profile Quiet; live limits: ppt_pl1_spl=18, ppt_pl2_sppt=25, ppt_pl3_fppt=35"
exit 0
TD
chmod +x "$T/tdp"
export LIBERALIS_ASUSD_TDP="$T/tdp"
rm -f "$T/tdp.log"
out=$(DG apply 2>&1)
echo "$out" | grep -q 'already off' || true
last=$(DG status | sed -n 's/^last=//p')
echo "$last" | grep -q 'already off on battery' \
  && ! echo "$last" | grep -q 'waiting: desktop not up yet' \
  && ok "already-off cut overwrites last result" || bad "last still waiting: $last"
grep -q 'tdp reapply' "$T/tdp.log" && ok "already-off cut re-applies battery TDP" || bad "no tdp on already-off: $(cat "$T/tdp.log" 2>/dev/null)"
# session-up also does this
printf 'waiting: desktop not up yet\n' >"$F/state/dgpu-cutoff-last"
rm -f "$T/tdp.log"
# V1.2.5: session-up only acts after the user session wrote the flag.
date -Iseconds >"$F/run/session-reached"
out=$(DG session-up 2>&1)
last=$(DG status | sed -n 's/^last=//p')
echo "$last" | grep -q 'already off on battery' \
  && grep -q 'tdp reapply' "$T/tdp.log" \
  && ok "session-up refreshes last result and re-applies TDP" || bad "session-up: last=$last log=$(cat "$T/tdp.log" 2>/dev/null) out=$out"
# session-reached must still only watch-clear (V1.2.3 boot-watch contract)
printf 'waiting: desktop not up yet\n' >"$F/state/dgpu-cutoff-last"
: >"$F/state/dgpu-boot-pending"
DG session-reached >/dev/null
[ -e "$F/state/dgpu-boot-pending" ] && ok "session-reached does not itself finish the cut (still pending)" \
  || bad "session-reached cleared pending too soon"
unset LIBERALIS_ASUSD_TDP

echo "== Desktop on Radeon only stays on when the NVIDIA card is cut off"
fresh
DG enable >/dev/null 2>&1
DK on >/dev/null
unplug
echo 1 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
rm -rf "$GPUDIR"
: >"$F/state/dgpu-cutoff-active"
st=$(DK status)
echo "$st" | grep -q '^supported=yes$' && echo "$st" | grep -q '^nvidia_currently=off$' \
  && echo "$st" | grep -qi 'currently off' \
  && ok "desktop-gpu: supported=yes, card currently off" || bad "desktop-gpu while cut: $st"
# CLI wording
st=$(LIBERALIS_POWER_LIBEXEC="$LX" LIBERALIS_POWER_ETC="$F/etc" LIBERALIS_POWER_SYSFS="$F/sys" \
     LIBERALIS_POWER_RUN="$F/run" LIBERALIS_DGPU_STATE="$F/state" \
     LIBERALIS_DESKTOP_GPU_TEST=1 \
     "$B/usr/bin/liberalis-power" status 2>/dev/null || true)
echo "$st" | grep -q 'on, card currently off' \
  && ok "liberalis-power status: on, card currently off" || bad "CLI desktop: $st"

echo "== gpu_restore pending/failed shown instead of switched off (AC, disable=0)"
fresh
plug
echo 0 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
rm -rf "$GPUDIR"
rm -f "$F/state/dgpu-cutoff-last" "$F/state/dgpu-cutoff-active"
st=$(DG status)
echo "$st" | grep -q '^gpu_restore=pending$' && echo "$st" | grep -q '^dgpu_disable=0$' \
  && ok "AC, disable=0, no GPU, no failed last: gpu_restore=pending" || bad "pending: $st"
st=$(LIBERALIS_POWER_LIBEXEC="$LX" LIBERALIS_POWER_ETC="$F/etc" LIBERALIS_POWER_SYSFS="$F/sys" \
     LIBERALIS_POWER_RUN="$F/run" LIBERALIS_DGPU_STATE="$F/state" \
     "$B/usr/bin/liberalis-power" status 2>/dev/null || true)
echo "$st" | grep -qi 'restoring' && ! echo "$st" | grep -q 'switched off by Liberalis' \
  && ok "CLI: restoring, not switched off by Liberalis" || bad "CLI restore pending: $st"

echo "== Cardwire running is reported even when D-Bus GetAll fails"
fresh
# Replace busctl with one that always fails
cat >"$T/busctl-fail" <<'BS'
#!/bin/bash
exit 1
BS
chmod +x "$T/busctl-fail"
export LIBERALIS_CARDWIRE_BUSCTL="$T/busctl-fail" LIBERALIS_CARDWIRE_ACTIVE=1
st=$(DG status)
echo "$st" | grep -q '^cardwire_running=yes$' && echo "$st" | grep -q '^cardwire_source=unavailable$' \
  && ok "cardwired running, D-Bus down: running=yes, source=unavailable" || bad "cw unavailable: $st"
unset LIBERALIS_CARDWIRE_BUSCTL
export LIBERALIS_CARDWIRE_ACTIVE=1

echo "== TDP reapply: asusctl profile set Quiet (no -P), live PPT verified"
# Minimal asusd.ron + sysfs like test-v1.2.sh
TS="$T/tdpsys"
mkdir -p "$TS/class/power_supply/BAT0" "$TS/class/power_supply/ACAD" \
         "$TS/class/firmware-attributes/asus-armoury/attributes"
echo Battery >"$TS/class/power_supply/BAT0/type"
echo 0 >"$TS/class/power_supply/ACAD/online"
echo Mains >"$TS/class/power_supply/ACAD/type"
for a in ppt_pl1_spl:15:35 ppt_pl2_sppt:25:35 ppt_pl3_fppt:35:65; do
    IFS=: read -r n lo hi <<<"$a"
    d="$TS/class/firmware-attributes/asus-armoury/attributes/$n"
    mkdir -p "$d"
    echo "$lo" >"$d/min_value"; echo "$hi" >"$d/max_value"
    # start at the AC-like 35/35/65 defaults (clamped: pl2 max 35)
    echo 35 >"$d/current_value"
done
# pl3 default 65
echo 65 >"$TS/class/firmware-attributes/asus-armoury/attributes/ppt_pl3_fppt/current_value"
cat >"$T/asusd.ron" <<'RON'
(
    platform_profile_on_battery: Quiet,
    platform_profile_on_ac: Performance,
    change_platform_profile_on_battery: true,
    dc_profile_tunings: {
        Quiet: (enabled: true, group: {PptPl1Spl: 18, PptPl2Sppt: 25, PptPl3Fppt: 35}),
    },
    ac_profile_tunings: {},
)
RON
cat >"$T/asusctl" <<'AS'
#!/bin/bash
echo "asusctl $*" >>"$(dirname "$0")/asusctl.log"
# Only the documented syntax: profile set <name>, never -P
if [ "$1" = profile ] && [ "$2" = set ] && [ -n "$3" ] && [ -z "${4:-}" ]; then
    sys=${LIBERALIS_POWER_SYSFS}/class/firmware-attributes/asus-armoury/attributes
    echo 18 >"$sys/ppt_pl1_spl/current_value"
    echo 25 >"$sys/ppt_pl2_sppt/current_value"
    echo 35 >"$sys/ppt_pl3_fppt/current_value"
    echo "profile set $3" >>"$(dirname "$0")/asusctl.log"
    exit 0
fi
echo "bad asusctl usage: $*" >&2
exit 2
AS
chmod +x "$T/asusctl"
rm -f "$T/asusctl.log"
TDP() { LIBERALIS_ASUSD_RON="$T/asusd.ron" LIBERALIS_POWER_SYSFS="$TS" LIBERALIS_TDP_NO_SYSTEMCTL=1 \
        LIBERALIS_ASUSCTL="$T/asusctl" "$LX/liberalis-asusd-tdp" "$@"; }
out=$(TDP reapply)
echo "$out" | grep -q 'OK reapplied profile Quiet' \
  && echo "$out" | grep -q 'ppt_pl1_spl=18' && echo "$out" | grep -q 'ppt_pl2_sppt=25' \
  && echo "$out" | grep -q 'ppt_pl3_fppt=35' \
  && ok "reapply sets Quiet and verifies live 18/25/35" || bad "reapply: $out"
grep -qx 'asusctl profile set Quiet' "$T/asusctl.log" \
  && ! grep -q -- '-P' "$T/asusctl.log" \
  && ok "asusctl invoked as: profile set Quiet (no -P)" || bad "asusctl log: $(cat "$T/asusctl.log")"
# on AC: no-op
echo 1 >"$TS/class/power_supply/ACAD/online"
out=$(TDP reapply)
echo "$out" | grep -q 'OK on AC' && ok "reapply on AC is a no-op" || bad "reapply AC: $out"

echo "== power-source on battery calls tdp reapply"
cat >"$T/tuned-adm" <<'TA'
#!/bin/bash
echo "Current active profile: liberalis-battery"
exit 0
TA
chmod +x "$T/tuned-adm"
# reuse battery sysfs from fake g14? Use TS (battery) but power-source needs full lib hooks
# Simpler: grep the script, and run with a stub TDP + DGPU on the fake G14
fresh
unplug
cat >"$T/tdp2" <<'TD'
#!/bin/bash
echo "power-source tdp $*" >>"$(dirname "$0")/tdp2.log"
exit 0
TD
chmod +x "$T/tdp2"
rm -f "$T/tdp2.log"
# dgpu apply no-op stub so we only test tdp_reapply
cat >"$T/dgpu-stub" <<'DS'
#!/bin/bash
exit 0
DS
chmod +x "$T/dgpu-stub"
LIBERALIS_ASUSD_TDP="$T/tdp2" LIBERALIS_DGPU_TOOL="$T/dgpu-stub" \
  LIBERALIS_TUNED_ADM="$T/tuned-adm" \
  "$LX/liberalis-power-source" >/dev/null 2>&1 || true
grep -q 'tdp reapply' "$T/tdp2.log" && ok "power-source on battery runs tdp reapply" \
  || bad "power-source tdp: $(cat "$T/tdp2.log" 2>/dev/null)"

echo "== GUI / CLI source strings"
G="$ROOT/welcome/src/liberalis-power-gui"
grep -q 'Restore failed' "$G" && grep -q 'Restoring' "$G" \
  && grep -q 'card currently off' "$G" \
  && grep -q 'settings could not be read' "$G" \
  && ok "Power app has restore / card-off / Cardwire-running strings" || bad "GUI strings"
grep -q 'gpu_restore' "$B/usr/bin/liberalis-power" \
  && grep -q 'on, card currently off' "$B/usr/bin/liberalis-power" \
  && grep -q 'restore failed' "$B/usr/bin/liberalis-power" \
  && ok "liberalis-power CLI has the V1.2.4 status wording" || bad "CLI strings"
grep -q 'session-up' "$B/usr/lib/systemd/system/liberalis-dgpu-session-reached.service" \
  && ok "session-reached.service runs session-up" || bad "session unit"
# Header versions
# V1.2.5: the tree now carries the V1.2.5 labels (the 1.2.4 upgrade still writes v1.2.4 below).
grep -qE 'BUILD_LABEL = "V1\.2\.[56]"' "$ROOT/welcome/src/catalog.py" && ok "Welcome BUILD_LABEL V1.2.5+" || bad "catalog"
grep -qE 'BUILD_ID="v1\.2\.(5|6|6\.4)"' "$B/usr/share/liberalis/os-release" && ok "os-release v1.2.5+" || bad "os-release"

# ---------------------------------------------------------------------------
mk_root() {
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
      LIBERALIS_CARDWIRE_ACTIVE LIBERALIS_POWER_RUN LIBERALIS_ASUSD_STATE LIBERALIS_DGPU_GRAPHICAL LIBERALIS_DGPU_SETTLE \
      LIBERALIS_ASUSD_TDP LIBERALIS_EGL_VENDOR LIBERALIS_DGPU_RESCAN_TRIES LIBERALIS_DGPU_RESCAN_SLEEP
UPENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/nosys")
mkdir -p "$T/nosys"
snap() { (cd "$1" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort); }
UR="$T/root"
UP() { env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.4.sh" "$@"; }
RB() { env LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/nosys" "$ROOT/scripts/liberalis-rollback-1.2.4.sh" "$@"; }

echo "== upgrade 1.2.4 from V1.2.3 (fake root)"
mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.3.sh" >"$T/s.txt" 2>&1 \
  || { bad "V1.2.3 setup"; tail "$T/s.txt"; }
# Make it look like a settled V1.2.3 install even if this tree already has 1.2.4 files
sed -i -E 's/BUILD_LABEL = "V1\.2\.[0-9]+"/BUILD_LABEL = "V1.2.3"/' "$UR/usr/share/liberalis-welcome/catalog.py" 2>/dev/null || true
# A distinctive V1.2.3-era env script (no EGL pin) so the 1.2.4 update is visible
if [ -f "$UR/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" ]; then
    sed -i '/__EGL_VENDOR_LIBRARY_FILENAMES/d' "$UR/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" 2>/dev/null || true
fi
echo on >"$UR/etc/liberalis/dgpu-cutoff"
sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$UR/etc/os-release"
printf 'BUILD_ID="v1.2.3"\nIMAGE_VERSION="V1.2.3"\n' >>"$UR/etc/os-release"
snap "$UR" >"$T/b.txt"; UP --dry-run >"$T/d.txt" 2>&1 || bad "dry run exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
grep -q "liberalis-desktop-radeon.sh" "$T/d.txt" && grep -q "CHANGELOG-V1.2.4" "$T/d.txt" && ok "dry run lists the V1.2.4 updates" || bad "dry run list: $(head "$T/d.txt")"
UP >"$T/u1.txt" 2>&1 || { bad "upgrade exit"; tail -20 "$T/u1.txt"; }
grep -q "Detected V1.2.3: skipping V1.2 through V1.2.3" "$T/u1.txt" \
  && ! grep -q "applying V1.2, V1.2.1, V1.2.2 and V1.2.3 first" "$T/u1.txt" \
  && ok "from V1.2.3: earlier upgrades skipped" || bad "did not skip earlier: $(head -20 "$T/u1.txt")"
UP >"$T/u2.txt" 2>&1 || bad "second run exit"
grep -q "Detected V1.2.4: skipping V1.2 through V1.2.3" "$T/u2.txt" \
  && grep -q "Summary: 0 new, 0 updated" "$T/u2.txt" && ok "second run: nothing to do" || { bad "not idempotent"; grep -E "new     |update  |Detected |Summary" "$T/u2.txt" | head; }
grep -q '^BUILD_ID="v1.2.4"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2.4"$' "$UR/etc/os-release" && ok "os-release v1.2.4" || bad "os-release"
grep -q '__EGL_VENDOR_LIBRARY_FILENAMES' "$UR/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" && ok "EGL pin installed" || bad "env script not updated"
grep -q 'session-up' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" \
  && grep -q 'gpu_restore' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" \
  && ok "V1.2.4 cutoff installed" || bad "old cutoff"
grep -q 'cmd_reapply' "$UR/usr/libexec/liberalis/liberalis-asusd-tdp" && ok "TDP reapply installed" || bad "tdp"
grep -q 'session-up' "$UR/usr/lib/systemd/system/liberalis-dgpu-session-reached.service" && ok "session unit runs session-up" || bad "session unit"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && ok "cutoff setting kept" || bad "cutoff setting"
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" && ok "undervolt.conf untouched" || bad "undervolt"
grep -qE 'BUILD_LABEL = "V1\.2\.[456]"' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "Welcome V1.2.4+" || bad "welcome"
[ -f "$UR/usr/share/doc/liberalis-release/TESTING-V1.2.4.md" ] && ok "TESTING-V1.2.4.md installed" || bad "testing doc"

echo "== rollback 1.2.4"
snap "$UR" >"$T/b.txt"; RB --dry-run >"$T/r0.txt" 2>&1 || bad "rollback dry exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry run changed things"
RB >"$T/r1.txt" 2>&1 || { bad "rollback exit"; tail -20 "$T/r1.txt"; }
grep -q '^BUILD_ID="v1.2.3"$' "$UR/etc/os-release" && ok "os-release v1.2.3 after rollback" || bad "rollback os-release: $(grep BUILD_ID "$UR/etc/os-release")"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && ok "cutoff setting kept after rollback" || bad "cutoff setting"

echo "== upgrade 1.2.4 straight from V1.1 (chains)"
mk_root "$UR" v1.1
UP >"$T/c1.txt" 2>&1 || { bad "chained exit"; tail -20 "$T/c1.txt"; }
grep -q "Detected V1.1: applying V1.2, V1.2.1, V1.2.2 and V1.2.3 first, then V1.2.4." "$T/c1.txt" \
  && ok "V1.1: cumulative path announced" || bad "V1.1 detect: $(head -15 "$T/c1.txt")"
grep -q '^BUILD_ID="v1.2.4"$' "$UR/etc/os-release" && [ -x "$UR/usr/bin/liberalis-power-gui" ] \
  && [ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] \
  && grep -q '__EGL_VENDOR_LIBRARY_FILENAMES' "$UR/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" \
  && grep -q 'cmd_reapply' "$UR/usr/libexec/liberalis/liberalis-asusd-tdp" \
  && ok "V1.1 -> V1.2.4 in one run" \
  || bad "chain: $(grep BUILD_ID "$UR/etc/os-release")"
UP >"$T/c2.txt" 2>&1
grep -q "Detected V1.2.4: skipping V1.2 through V1.2.3" "$T/c2.txt" \
  && grep -q "Summary: 0 new, 0 updated" "$T/c2.txt" && ok "V1.1 second run: earlier steps skipped, nothing to do" \
  || bad "chained second run: $(grep -E "Detected |Summary:" "$T/c2.txt")"

echo "== upgrade 1.2.4 from V1.1 on a VM (no ASUS, no battery, no NVIDIA)"
mk_root "$UR" v1.1
echo tuned-ppd >"$UR/etc/liberalis/power-manager"
rm -f "$UR/etc/asusd/asusd.ron"
VMS="$T/vm-sys"
mkdir -p "$VMS/class/power_supply" "$VMS/bus/pci/devices/0000:00:01.0"
echo 0x1af4 >"$VMS/bus/pci/devices/0000:00:01.0/vendor"
VMENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$VMS" LIBERALIS_DETECT_VIRT=qemu)
UPVM() { env "${VMENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.4.sh" "$@"; }
UPVM >"$T/vm1.txt" 2>&1 || { bad "VM upgrade exit"; tail -30 "$T/vm1.txt"; }
grep -q "Detected V1.1: applying V1.2, V1.2.1, V1.2.2 and V1.2.3 first, then V1.2.4." "$T/vm1.txt" \
  && ok "VM from V1.1: cumulative path announced" || bad "VM detect: $(head -15 "$T/vm1.txt")"
grep -q "skipped: dGPU battery cutoff: not applicable on this hardware" "$T/vm1.txt" \
  && grep -q "skipped: ASUS TDP: not applicable on this hardware" "$T/vm1.txt" \
  && grep -q "skipped: battery-only settings: not applicable on this hardware" "$T/vm1.txt" \
  && ok "VM: ASUS, dGPU, TDP and battery-only parts skipped" || bad "VM skips: $(grep skipped "$T/vm1.txt")"
if grep -qiE 'RESULT_FAIL|^ERROR |^  ERROR' "$T/vm1.txt"; then
    bad "VM upgrade printed an error: $(grep -iE 'RESULT_FAIL|^ERROR |^  ERROR' "$T/vm1.txt" | head)"
else
    ok "VM: no errors in the upgrade log"
fi
grep -q '^BUILD_ID="v1.2.4"$' "$UR/etc/os-release" && ok "VM: os-release v1.2.4" || bad "VM os-release"
st=$(LIBERALIS_POWER_SYSFS="$VMS" LIBERALIS_POWER_ETC="$UR/etc" LIBERALIS_POWER_LIB="$UR/usr/libexec/liberalis/liberalis-power-lib.sh" \
     LIBERALIS_POWER_LIBEXEC="$UR/usr/libexec/liberalis" LIBERALIS_DETECT_VIRT=qemu \
     LIBERALIS_ASUSD_RON="$UR/etc/asusd/asusd.ron" \
     "$UR/usr/bin/liberalis-power" status 2>/dev/null || true)
echo "$st" | grep -q "not applicable (no battery)" \
  && echo "$st" | grep -q "not applicable on this hardware" \
  && echo "$st" | grep -q "not applicable (no asusd / no ASUS firmware attributes)" \
  && ok "VM: liberalis-power status shows dGPU, TDP and battery as not applicable" \
  || bad "VM status: $st"
UPVM >"$T/vm2.txt" 2>&1 || bad "VM second run exit"
grep -q "Summary: 0 new, 0 updated" "$T/vm2.txt" && ok "VM second run: nothing to do" || bad "VM not idempotent"

echo
[ "$fail" -eq 0 ] && echo "V1.2.4 tests: all passed" || echo "V1.2.4 tests: FAILURES"
exit $fail
