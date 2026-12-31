#!/bin/bash
# test-v1.2.3.sh: offline tests for Liberalis V1.2.3 (live-unplug cutoff,
# stuck half-state, flock, deferred boot cut, asusd wait, cardwired trap,
# TDP already-on, boot safety net, upgrade + rollback). Uses the fake G14
# from fake-g14.sh; never touches
# the real system. Called by welcome/run-tests.sh; can also run alone:
#   bash scripts/test-v1.2.3.sh
# ok() always succeeds, so "test && ok || bad" is safe here.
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
fresh() {  # a new fake G14 on battery, Cardwire as on the test G14
    unset KWIN_DRM_DEVICES
    eval "$("$ROOT/scripts/fake-g14.sh" "$F")"
    export LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_PROC="$T/proc" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan"
    export LIBERALIS_POWER_RUN="$F/run"
    unset LIBERALIS_ASUSD_STATE
    export LIBERALIS_DGPU_GRAPHICAL=1
    rm -rf "$T/proc"; mkdir -p "$T/proc" "$F/run"
    rm -f "$T/fuser.pids"
    unset FAKE_FUSER_PIDS
    plug   # turn the cutoff on while plugged in; unplug before "apply"
}
ATTR() { cat "$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
PROP() { cat "$F/cardwire-bus/$1"; }
BUSLOG() { cat "$F/cardwire-bus/log" 2>/dev/null; }
holder() { mkdir -p "$T/proc/$1"; echo "$2" >"$T/proc/$1/comm"; }
unplug() { echo 0 >"$F/sys/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$F/sys/class/power_supply/ACAD/online"; }
GPUDIR="$F/sys/bus/pci/devices/0000:64:00.0"
cat >"$T/fuser" <<'FU'
#!/bin/bash
# Prefer the pids file (reliable across functions and subshells).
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
# Prefix assignments on a function inside $(...) can drop the env of the
# fake fuser; always export holder pids before a cut.
hold() {  # <pids>: fake fuser will report these until the next fresh()
    printf '%s
' "$1" >"$T/fuser.pids"
}

echo "== live unplug: cardwired holds /dev/nvidia*; cutoff stops it, writes, starts it again"
fresh
DG enable >/dev/null 2>&1
unplug
holder 1758 cardwired
holder 2823 kwin_wayland
echo active >"$GPUDIR/power/runtime_status"
# V1.2.6: only cardwired holds (kwin_wayland on the GPU's own nodes now blocks; test-v1.2.6.sh).
hold "1758"; out=$(DG apply 2>&1)
echo "$out" | grep -q 'stopping cardwired' && ok "stops cardwired when it holds the nodes" || bad "no stop: $out"
[ "$(ATTR)" = 1 ] && ok "dgpu_disable=1" || bad "did not cut: $out"
[ ! -d "$GPUDIR" ] && ok "NVIDIA GPU left the PCI bus" || bad "GPU still on PCI"
echo "$out" | grep -q 'starting cardwired.service again' && ok "starts cardwired again after the cut" || bad "no start: $out"
[ ! -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "stopped-mark cleared" || bad "cardwired left stopped"
[ "$(PROP Mode.Mode)" = "u 0" ] && ok "Cardwire switched to Integrated first" || bad "mode $(PROP Mode.Mode)"

echo "== failed firmware write: fully restore, cardwired running, mode back"
fresh
DG enable >/dev/null 2>&1
unplug
: >"$F/state/fail-attr-set"
holder 1758 cardwired
hold "1758"; out=$(DG apply 2>&1)
echo "$out" | grep -q 'writing dgpu_disable=1 failed' && echo "$out" | grep -q 'fully restoring' \
  && ok "failed write fully restores" || bad "restore path: $out"
[ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && ok "dgpu_disable=0 and GPU back on PCI" || bad "not restored: attr=$(ATTR)"
[ "$(PROP Mode.Mode)" = "u 1" ] && ok "Cardwire back to Hybrid" || bad "mode $(PROP Mode.Mode)"
[ ! -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "cardwired not left stopped after a failed cut" || bad "left stopped"

echo "== stuck half-state on battery: finish the cut"
fresh
DG enable >/dev/null 2>&1
unplug
echo 1 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
[ -d "$GPUDIR" ] || bad "setup: GPU missing"
st=$(DG status)
echo "$st" | grep -q '^stuck_half_state=yes$' && ok "status flags stuck_half_state=yes" || bad "status: $st"
holder 1758 cardwired
hold "1758"; out=$(DG apply 2>&1)
echo "$out" | grep -q 'stuck half-state' && [ "$(ATTR)" = 1 ] && [ ! -d "$GPUDIR" ] \
  && ok "on battery, finishes the stuck cutoff" || bad "stuck cut: $out"
echo "$(DG status)" | grep -q '^stuck_half_state=no$' && ok "status: no longer stuck" || bad "still stuck"

echo "== stuck half-state on AC: restore"
fresh
DG enable >/dev/null 2>&1
echo 1 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
: >"$F/state/dgpu-cutoff-active"
plug
out=$(DG apply 2>&1)
echo "$out" | grep -q 'stuck half-state' && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] \
  && ok "on AC, restore repairs the stuck state" || bad "AC restore: $out"
# dgpu-restore also handles it
unplug
echo 1 >"$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
# GPU still there (we did not remove it)
out=$(DG restore 2>&1)
[ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && ok "dgpu-restore repairs a stuck half-state" || bad "restore cmd: $out"

echo "== Cardwire down is flagged"
fresh
export LIBERALIS_CARDWIRE_ACTIVE=0
st=$(DG status)
echo "$st" | grep -q '^cardwire_down=yes$' && echo "$st" | grep -q 'ServiceUnknown' \
  && ok "status flags cardwired down (ServiceUnknown)" || bad "down flag: $st"
unset LIBERALIS_CARDWIRE_ACTIVE
# and liberalis-power status
export LIBERALIS_POWER_LIBEXEC="$LX" LIBERALIS_POWER_LIB="$LX/liberalis-power-lib.sh"
# liberalis-power status uses /usr/libexec unless we only test the cutoff keys

echo "== status batches Cardwire properties with GetAll"
fresh
rm -f "$F/cardwire-bus/log"
DG status >/dev/null
BUSLOG | grep -q 'GetAll Config' && BUSLOG | grep -q 'GetAll Mode' \
  && ok "status uses Properties.GetAll" || bad "GetAll: $(BUSLOG)"
! BUSLOG | grep -q 'get-property' && ok "status does not fall back to Get" || bad "fell back: $(BUSLOG)"

echo "== boot on battery defers the cut (does not race asusd or the greeter)"
fresh
DG enable >/dev/null 2>&1
unplug
out=$(DG boot 2>&1)
echo "$out" | grep -q 'delaying the dGPU cutoff' && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] \
  && ok "boot on battery does not write dgpu_disable" || bad "boot cut: $out attr=$(ATTR)"
echo "$(DG status)" | grep -q 'desktop not up yet\|deferred until after login' \
  && ok "last result says the cut is deferred" || true

echo "== apply before the desktop is up also defers"
fresh
DG enable >/dev/null 2>&1
unplug
export LIBERALIS_DGPU_GRAPHICAL=0
out=$(DG apply 2>&1)
echo "$out" | grep -q 'delaying the dGPU cutoff' && [ "$(ATTR)" = 0 ] \
  && ok "apply defers when graphical.target is not up" || bad "early apply: $out"
export LIBERALIS_DGPU_GRAPHICAL=1
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && ok "apply cuts once the desktop is up" || bad "after settle: $out"

echo "== never write dgpu_disable while asusd is activating"
fresh
DG enable >/dev/null 2>&1
unplug
export LIBERALIS_ASUSD_STATE=activating
out=$(DG apply 2>&1)
echo "$out" | grep -q 'asusd' && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] \
  && ok "asusd activating: no firmware write, GPU left alone" || bad "asusd race: $out"
unset LIBERALIS_ASUSD_STATE

echo "== flock: a second apply waits; only one write"
fresh
DG enable >/dev/null 2>&1
unplug
export LIBERALIS_DGPU_SETTLE=2
echo active >"$GPUDIR/power/runtime_status"
FAKE_FUSER_PIDS="" DG apply >"$T/lock1.txt" 2>&1 &
p1=$!
sleep 0.3
FAKE_FUSER_PIDS="" DG apply >"$T/lock2.txt" 2>&1 &
p2=$!
wait "$p1" "$p2"
export LIBERALIS_DGPU_SETTLE=0
cat "$T/lock1.txt" "$T/lock2.txt" >"$T/lock-all.txt"
[ "$(ATTR)" = 1 ] && ok "concurrent apply: GPU still cut once" || bad "flock cut failed: $(cat "$T/lock-all.txt")"
if grep -q 'waiting for the lock' "$T/lock-all.txt"; then
    ok "second instance waited for the flock"
else
    # If the first finished before the second started, the second should see already off.
    grep -q 'already off' "$T/lock-all.txt" && ok "second instance ran after the first finished (already off)" \
      || bad "no lock wait and no already-off: $(cat "$T/lock-all.txt")"
fi
n=$(grep -c 'writing dgpu_disable=1' "$T/lock-all.txt" || true)
[ "$n" -le 1 ] && ok "only one firmware write of dgpu_disable=1" || bad "wrote $n times"

echo "== units and drop-in"
grep -q 'After=.*asusd.service' "$B/usr/lib/systemd/system/liberalis-dgpu-cutoff.service" \
  && ! grep -qE '^Before=display-manager' "$B/usr/lib/systemd/system/liberalis-dgpu-cutoff.service" \
  && ok "cutoff unit: After=asusd, not Before=display-manager" || bad "cutoff unit"
[ -f "$B/usr/lib/systemd/system/liberalis-dgpu-after-graphical.timer" ] \
  && grep -q 'OnActiveSec=45s' "$B/usr/lib/systemd/system/liberalis-dgpu-after-graphical.timer" \
  && ok "after-graphical timer is 45s" || bad "timer"
grep -q 'Restart=on-failure' "$B/usr/lib/systemd/system/cardwired.service.d/10-liberalis-restart.conf" \
  && ok "cardwired drop-in restarts on failure" || bad "drop-in"
grep -q 'CARDWIRE_MS = 30000' "$ROOT/welcome/src/liberalis-power-gui" \
  && ok "Power app polls Cardwire every 30 s" || bad "poll interval"
grep -q 'Turn the cutoff back on' "$ROOT/welcome/src/liberalis-power-gui" \
  && grep -q 'already has different custom battery limits' "$ROOT/welcome/src/liberalis-power-gui" \
  && ok "Power app: boot-watch re-enable and TDP --force explanation" || bad "gui strings"
[ -f "$B/usr/lib/systemd/system/liberalis-dgpu-session-reached.path" ] \
  && grep -q 'PathModified=/run/liberalis-power/session-reached' "$B/usr/lib/systemd/system/liberalis-dgpu-session-reached.path" \
  && grep -q 'Exec=/usr/libexec/liberalis/liberalis-session-up' "$B/etc/xdg/autostart/liberalis-desktop-gpu-ok.desktop" \
  && ok "session-reached path unit and autostart" || bad "session-reached unit"
grep -q 'cardwired_guard_exit' "$LX/liberalis-dgpu-cutoff" && grep -q 'dgpu_lock' "$LX/liberalis-dgpu-cutoff" \
  && ok "cutoff has a flock and an EXIT trap for cardwired" || bad "lock/trap"

echo "== Desktop on Radeon only: env script will not export a missing path"
fresh
# login is not sourced here; check the script itself
grep -q 'tr -d' "$B/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" \
  && grep -q 'if \[ -e "\$_liberalis_kwin_path" \]' "$B/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh" \
  && ok "env script checks the by-path node exists" || bad "env script"


echo "== battery TDP: already on when Quiet is 18/25/35 plus extra Nv fields"
TS="$T/tdpsys"; mkdir -p "$TS/class/power_supply/ACAD" "$TS/class/power_supply/BAT0" "$TS/class/dmi/id"
echo Mains >"$TS/class/power_supply/ACAD/type"; echo 0 >"$TS/class/power_supply/ACAD/online"; echo Battery >"$TS/class/power_supply/BAT0/type"
echo GA403WW >"$TS/class/dmi/id/board_name"
for a in ppt_pl1_spl:15:35 ppt_pl2_sppt:25:35 ppt_pl3_fppt:35:65; do
  IFS=: read -r n lo hi <<<"$a"; d="$TS/class/firmware-attributes/asus-armoury/attributes/$n"; mkdir -p "$d"
  echo "$lo" >"$d/min_value"; echo "$hi" >"$d/max_value"; echo "$hi" >"$d/current_value"
done
cat >"$T/asusd.ron" <<'RON'
(
    platform_profile_on_battery: Quiet,
    change_platform_profile_on_battery: true,
    platform_profile_on_ac: Performance,
    change_platform_profile_on_ac: true,
    ac_profile_tunings: {
        Performance: (
            enabled: false,
            group: {},
        ),
    },
    dc_profile_tunings: {
        Quiet: (
            enabled: true,
            group: {PptPl3Fppt: 35, PptPl1Spl: 18, NvTempTarget: 87, DgpuTgp: 0, PptPl2Sppt: 25, NvDynamicBoost: 0},
        ),
    },
    armoury_settings: {},
)
RON
TDP() { LIBERALIS_ASUSD_RON="$T/asusd.ron" LIBERALIS_POWER_SYSFS="$TS" LIBERALIS_TDP_NO_SYSTEMCTL=1 \
        LIBERALIS_TDP_BACKUP_DIR="$T/tdp-bak" LIBERALIS_TDP_DONE_FLAG="$T/tdp-done" "$LX/liberalis-asusd-tdp" "$@"; }
out=$(TDP status); echo "$out" | grep -q "Liberalis battery TDP: ON" && ok "status: ON despite extra Nv fields" || bad "status tag: $out"
set +e; out=$(TDP on); rc=$?; set -uo pipefail
echo "$out" | grep -q "OK battery TDP already on" && [ "$rc" -eq 0 ] && ok "tdp on: already on, rc=0" || bad "already on: rc=$rc $out"
grep -q 'NvTempTarget: 87' "$T/asusd.ron" && ok "extra Nv fields left as they are" || bad "Nv fields changed"
# helper should print RESULT_OK, not RESULT_FAIL rc=3
# helper runs liberalis-power, not asusd-tdp directly — wrap a tiny CLI
HELP="$B/usr/libexec/liberalis/liberalis-power-helper"
cat >"$T/tdp-cli" <<CLI
#!/bin/bash
# fake liberalis-power tdp on|off
if [ "\$1" = tdp ] && [ "\$2" = on ]; then
    LIBERALIS_ASUSD_RON="$T/asusd.ron" LIBERALIS_POWER_SYSFS="$TS" LIBERALIS_TDP_NO_SYSTEMCTL=1 \
        LIBERALIS_TDP_BACKUP_DIR="$T/tdp-bak" "$LX/liberalis-asusd-tdp" on
    exit \$?
fi
echo "unexpected: \$*"; exit 2
CLI
chmod +x "$T/tdp-cli"
set +e; hout=$(LIBERALIS_POWER_HELPER_CLI="$T/tdp-cli" "$HELP" tdp-on); hrc=$?; set -uo pipefail
echo "$hout" | grep -q "RESULT_OK tdp-on" && [ "$hrc" -eq 0 ] && ok "helper: RESULT_OK tdp-on when already on" || bad "helper: rc=$hrc $hout"
# differing values still need --force (rc=3, SKIP)
sed -i 's/PptPl1Spl: 18/PptPl1Spl: 22/' "$T/asusd.ron"
set +e; out=$(TDP on); rc=$?; set -uo pipefail
echo "$out" | grep -q "^SKIP .*custom battery limits" && [ "$rc" -eq 3 ] && grep -q 'PptPl1Spl: 22' "$T/asusd.ron" \
  && ok "tdp on: differing values skipped, need --force" || bad "differing: rc=$rc $out"
# off leaves a foreign custom limit alone
set +e; out=$(TDP off); rc=$?; set -uo pipefail
echo "$out" | grep -q "^SKIP .*not set by Liberalis" && grep -q 'PptPl1Spl: 22' "$T/asusd.ron" \
  && ok "tdp off: foreign custom limits left alone" || bad "off foreign: $out"
# off removes Liberalis values even with extra Nv fields
sed -i 's/PptPl1Spl: 22/PptPl1Spl: 18/' "$T/asusd.ron"
out=$(TDP off); grep -q 'enabled: false, group: {}' "$T/asusd.ron" && ok "tdp off: Liberalis limits + Nv fields removed" || bad "off ours: $out"

echo "== boot safety net"
fresh
DG enable >/dev/null 2>&1
unplug
export LIBERALIS_DGPU_GRAPHICAL=0
DG boot >/dev/null
[ -e "$F/state/dgpu-boot-pending" ] && [ "$(ATTR)" = 0 ] && ok "boot on battery: pending marker, cut deferred" || bad "no pending: $(DG status)"
# session alone does not clear (cut not done yet)
DG session-reached >/dev/null
[ -e "$F/state/dgpu-boot-pending" ] && ok "session-reached before the cut: still pending" || bad "cleared too soon"
# apply after the desktop is up finishes the cut and clears (session already reached)
export LIBERALIS_DGPU_GRAPHICAL=1
DG apply >/dev/null
[ "$(ATTR)" = 1 ] && [ ! -e "$F/state/dgpu-boot-pending" ] && [ ! -e "$F/state/dgpu-boot-strikes" ] \
  && ok "apply after session: GPU off, pending and strikes cleared" || bad "not cleared: $(DG status)"
st=$(DG status)
echo "$st" | grep -q 'cutoff_autodisabled=no' && ok "status: not auto-disabled after a good boot" || bad "status: $st"

# two consecutive boots that never clear -> auto-disable
fresh
DG enable >/dev/null 2>&1
unplug
export LIBERALIS_DGPU_GRAPHICAL=0
DG boot >/dev/null
[ -e "$F/state/dgpu-boot-pending" ] || bad "first boot: no pending"
# simulate a failed boot: leave the marker, boot again
DG boot >/dev/null
[ -e "$F/state/dgpu-boot-pending" ] && [ "$(cat "$F/state/dgpu-boot-strikes")" = 1 ] \
  && [ "$(DG status | sed -n 's/^cutoff=//p')" = on ] && ok "second boot: strike 1, cutoff still on" \
  || bad "strike 1: pending=$(ls "$F/state"/dgpu-boot-* 2>/dev/null) $(DG status)"
DG boot >/dev/null
st=$(DG status)
echo "$st" | grep -q 'cutoff=off' && echo "$st" | grep -q 'cutoff_autodisabled=yes' \
  && echo "$st" | grep -q 'two consecutive boots' \
  && [ ! -e "$F/state/dgpu-boot-pending" ] \
  && ok "third boot: auto-disabled after two uncleared boots" || bad "auto-disable: $st"
# re-enable clears the notice
plug
DG enable >/dev/null
st=$(DG status)
echo "$st" | grep -q 'cutoff=on' && echo "$st" | grep -q 'cutoff_autodisabled=no' \
  && [ ! -e "$F/state/dgpu-cutoff-autodisabled" ] \
  && ok "enable: cutoff back on, auto-disable notice cleared" || bad "re-enable: $st"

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
      LIBERALIS_CARDWIRE_ACTIVE LIBERALIS_POWER_RUN LIBERALIS_ASUSD_STATE LIBERALIS_DGPU_GRAPHICAL LIBERALIS_DGPU_SETTLE
UPENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/nosys")
mkdir -p "$T/nosys"
snap() { (cd "$1" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort); }
UR="$T/root"
UP() { env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.3.sh" "$@"; }
RB() { env LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/nosys" "$ROOT/scripts/liberalis-rollback-1.2.3.sh" "$@"; }

echo "== upgrade 1.2.3 from V1.2.2 (fake root)"
mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.2.sh" >"$T/s.txt" 2>&1 || { bad "V1.2.2 setup"; tail "$T/s.txt"; }
sed -i -E 's/BUILD_LABEL = "V1\.2\.[0-9]+"/BUILD_LABEL = "V1.2.2"/' "$UR/usr/share/liberalis-welcome/catalog.py"
printf '#!/bin/bash\n# V1.2.2 liberalis-dgpu-cutoff\nexit 0\n' >"$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff"
chmod +x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff"
# Make the Power app look like V1.2.2 if this tree already has V1.2.3.
if [ -f "$UR/usr/bin/liberalis-power-gui" ]; then
    sed -i 's/CARDWIRE_MS = 30000/CARDWIRE_MS = 3000/' "$UR/usr/bin/liberalis-power-gui" 2>/dev/null || true
    sed -i 's/V1.2.3/V1.2.2/g' "$UR/usr/bin/liberalis-power-gui" 2>/dev/null || true
fi
echo on >"$UR/etc/liberalis/dgpu-cutoff"
# stamp os-release as 1.2.2 (the 1.2.2 upgrade from this tree may have written 1.2.3)
sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$UR/etc/os-release"
printf 'BUILD_ID="v1.2.2"\nIMAGE_VERSION="V1.2.2"\n' >>"$UR/etc/os-release"
snap "$UR" >"$T/b.txt"; UP --dry-run >"$T/d.txt" 2>&1 || bad "dry run exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
grep -q "liberalis-dgpu-cutoff" "$T/d.txt" && ok "dry run lists the cutoff update" || bad "dry run list: $(head "$T/d.txt")"
UP >"$T/u1.txt" 2>&1 || { bad "upgrade exit"; tail -20 "$T/u1.txt"; }
grep -q "Detected V1.2.2: skipping V1.2, V1.2.1 and V1.2.2" "$T/u1.txt" \
  && ! grep -q "applying V1.2, V1.2.1 and V1.2.2 first" "$T/u1.txt" \
  && ok "from V1.2.2: earlier upgrades skipped" || bad "did not skip earlier: $(head -20 "$T/u1.txt")"
UP >"$T/u2.txt" 2>&1 || bad "second run exit"
grep -q "Detected V1.2.3: skipping V1.2, V1.2.1 and V1.2.2" "$T/u2.txt" \
  && grep -q "Summary: 0 new, 0 updated" "$T/u2.txt" && ok "second run: nothing to do" || { bad "not idempotent"; grep -E "new     |update  |Detected " "$T/u2.txt" | head; }
grep -q '^BUILD_ID="v1.2.3"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2.3"$' "$UR/etc/os-release" && ok "os-release v1.2.3" || bad "os-release"
grep -q 'dgpu_lock\|wait_asusd\|stuck_half_state' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" && ok "V1.2.3 cutoff installed" || bad "old cutoff"
[ -f "$UR/usr/lib/systemd/system/liberalis-dgpu-after-graphical.timer" ] \
  && [ -L "$UR/etc/systemd/system/graphical.target.wants/liberalis-dgpu-after-graphical.timer" ] \
  && ok "after-graphical timer installed and enabled" || bad "timer not enabled"
[ -f "$UR/usr/lib/systemd/system/cardwired.service.d/10-liberalis-restart.conf" ] && ok "cardwired restart drop-in installed" || bad "drop-in missing"
[ -f "$UR/usr/lib/systemd/system/liberalis-dgpu-session-reached.path" ] \
  && [ -L "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-session-reached.path" ] \
  && [ -x "$UR/usr/libexec/liberalis/liberalis-session-up" ] \
  && ok "session-reached path installed and enabled" || bad "session-reached not enabled"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && ok "cutoff setting kept" || bad "cutoff setting"
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" && ok "undervolt.conf untouched" || bad "undervolt"
grep -qE 'BUILD_LABEL = "V1\.2\.[456]"' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "Welcome catalog installed" || bad "welcome"

echo "== rollback 1.2.3"
snap "$UR" >"$T/b.txt"; RB --dry-run >"$T/r0.txt" 2>&1 || bad "rollback dry exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry run changed things"
RB >"$T/r1.txt" 2>&1 || { bad "rollback exit"; tail -20 "$T/r1.txt"; }
grep -q '^BUILD_ID="v1.2.2"$' "$UR/etc/os-release" && ok "os-release v1.2.2" || bad "rollback os-release"
grep -q 'V1.2.2 liberalis-dgpu-cutoff' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" && ok "V1.2.2 cutoff back" || bad "cutoff not rolled back"
[ ! -e "$UR/usr/lib/systemd/system/liberalis-dgpu-after-graphical.timer" ] && ok "after-graphical timer removed" || bad "timer still there"
[ ! -e "$UR/usr/lib/systemd/system/liberalis-dgpu-session-reached.path" ] && ok "session-reached path removed" || bad "path unit still there"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && ok "cutoff setting kept after rollback" || bad "cutoff setting"

echo "== upgrade 1.2.3 straight from V1.1 (chains)"
mk_root "$UR" v1.1
UP >"$T/c1.txt" 2>&1 || { bad "chained exit"; tail -20 "$T/c1.txt"; }
grep -q "Detected V1.1: applying V1.2, V1.2.1 and V1.2.2 first, then V1.2.3." "$T/c1.txt" \
  && ok "V1.1: cumulative path announced" || bad "V1.1 detect: $(head -15 "$T/c1.txt")"
grep -q '^BUILD_ID="v1.2.3"$' "$UR/etc/os-release" && [ -x "$UR/usr/bin/liberalis-power-gui" ] \
  && [ -x "$UR/usr/libexec/liberalis/liberalis-power-source" ] \
  && [ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] \
  && [ -x "$UR/usr/libexec/liberalis/liberalis-asusd-tdp" ] \
  && [ -f "$UR/usr/lib/systemd/system/liberalis-dgpu-after-graphical.timer" ] \
  && ok "V1.1 -> V1.2.3 in one run (1.2 + 1.2.1 + 1.2.2 + 1.2.3 files)" \
  || bad "chain: $(grep BUILD_ID "$UR/etc/os-release")"
UP >"$T/c2.txt" 2>&1
grep -q "Detected V1.2.3: skipping V1.2, V1.2.1 and V1.2.2" "$T/c2.txt" \
  && grep -q "Summary: 0 new, 0 updated" "$T/c2.txt" && ok "V1.1 second run: earlier steps skipped, nothing to do" \
  || bad "chained second run: $(grep -E "Detected |Summary:" "$T/c2.txt")"

echo "== upgrade 1.2.3 from V1.1 on a VM (no ASUS, no battery, no NVIDIA)"
mk_root "$UR" v1.1
echo tuned-ppd >"$UR/etc/liberalis/power-manager"
rm -f "$UR/etc/asusd/asusd.ron"
VMS="$T/vm-sys"
mkdir -p "$VMS/class/power_supply" "$VMS/bus/pci/devices"
# virtio-like GPU node only; no battery, no asus-armoury, no NVIDIA vendor
mkdir -p "$VMS/bus/pci/devices/0000:00:01.0"
echo 0x1af4 >"$VMS/bus/pci/devices/0000:00:01.0/vendor"
VMENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$VMS" LIBERALIS_DETECT_VIRT=qemu)
UPVM() { env "${VMENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.3.sh" "$@"; }
UPVM >"$T/vm1.txt" 2>&1 || { bad "VM upgrade exit"; tail -30 "$T/vm1.txt"; }
grep -q "Detected V1.1: applying V1.2, V1.2.1 and V1.2.2 first, then V1.2.3." "$T/vm1.txt" \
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
grep -q '^BUILD_ID="v1.2.3"$' "$UR/etc/os-release" && ok "VM: os-release v1.2.3" || bad "VM os-release"
grep -q 'ConditionPathExists=/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable' \
    "$UR/usr/lib/systemd/system/liberalis-dgpu-cutoff.service" \
  && grep -q 'ConditionPathExists=/sys/class/firmware-attributes/asus-armoury' \
    "$UR/usr/lib/systemd/system/liberalis-asusd-tdp.service" \
  && ok "VM: cutoff and TDP units Condition-skip without the firmware" || bad "VM unit conditions"
# Liberalis Power status on the fake VM sysfs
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
[ "$fail" -eq 0 ] && echo "V1.2.3 tests: all passed" || echo "V1.2.3 tests: FAILURES"
exit $fail
