#!/bin/bash
# test-v1.2.5.sh: offline tests for Liberalis V1.2.5 (G14 log fixes):
# boot/restore on AC without a saved Cardwire mode, dgpu_disable read-back
# after a write error, passive wait + root-port rescan with a timeout,
# battery cut delayed after resume, session flag contract, Cardwire status
# cache for a non-root user (one GetAll, no per-property Gets), one journal
# line per message, units, and upgrade/rollback 1.2.5 in a fake root.
# Uses the fake G14 from fake-g14.sh; never touches the real system.
#   bash scripts/test-v1.2.5.sh
# shellcheck disable=SC2015
set -uo pipefail
export LC_ALL=C
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B="$ROOT/branding/rootfs"
LX="$B/usr/libexec/liberalis"
T=$(mktemp -d)
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; fail=1; }
export LIBERALIS_POWER_LIB="$LX/liberalis-power-lib.sh"
F="$T/g14"
ATTRF() { echo "$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
ATTR() { cat "$(ATTRF)"; }
PROP() { cat "$F/cardwire-bus/$1"; }
unplug() { echo 0 >"$F/sys/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$F/sys/class/power_supply/ACAD/online"; }
GPUDIR="$F/sys/bus/pci/devices/0000:64:00.0"
mkgpu() { mkdir -p "$GPUDIR/power" "$GPUDIR/driver"; echo 0x10de >"$GPUDIR/vendor"; echo 0x030000 >"$GPUDIR/class"; echo suspended >"$GPUDIR/power/runtime_status"; }
cat >"$T/fuser" <<'FU'
#!/bin/bash
[ -n "${FAKE_FUSER_PIDS:-}" ] || exit 1
echo " $FAKE_FUSER_PIDS"
FU
# Default rescan: GPU comes back while dgpu_disable=0; logs the port it was given.
cat >"$T/rescan" <<'RS'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
echo "${LIBERALIS_DGPU_RESCAN_PORT:-none}" >>"$(dirname "$0")/rescan.log"
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
RS
cat >"$T/rescan-hang" <<'RS'
#!/bin/bash
echo hang >>"$(dirname "$0")/rescan.log"
sleep 30
RS
chmod +x "$T/fuser" "$T/rescan" "$T/rescan-hang"
fresh() {
    eval "$("$ROOT/scripts/fake-g14.sh" "$F")"
    export LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_PROC="$T/proc" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan"
    export LIBERALIS_POWER_RUN="$F/run" LIBERALIS_DGPU_GRAPHICAL=1 LIBERALIS_DGPU_RESCAN_SLEEP=0
    unset LIBERALIS_ASUSD_STATE LIBERALIS_DGPU_PASSIVE_WAIT LIBERALIS_DGPU_RESCAN_TIMEOUT LIBERALIS_DGPU_ROOT_PORT \
          LIBERALIS_DGPU_RESUME_DELAY LIBERALIS_DGPU_RESCAN_TRIES FAKE_FUSER_PIDS
    rm -rf "$T/proc"; mkdir -p "$T/proc" "$F/run"
    rm -f "$T/rescan.log"
    plug
}
DG() { "$LX/liberalis-dgpu-cutoff" "$@"; }

echo "== 1. boot / restore on AC with no saved Cardwire mode (V1.2.4: want: unbound variable)"
for cut in on off; do
    fresh
    [ "$cut" = on ] && DG enable >/dev/null 2>&1
    rm -f "$F/state/cardwire-mode.prev"
    out=$(DG boot 2>&1); rc=$?
    [ "$rc" -eq 0 ] && ! echo "$out" | grep -q 'unbound variable' \
      && ok "boot on AC, cutoff $cut, no saved mode: exit 0" || bad "boot cutoff $cut: rc=$rc $out"
done
echo "$out" | grep -q 'Cardwire: back to Hybrid' && [ "$(PROP Mode.Mode)" = "u 1" ] \
  && ok "boot on AC with no saved mode re-asserts Hybrid" || bad "boot mode: $out"
fresh
DG enable >/dev/null 2>&1
rm -f "$F/state/cardwire-mode.prev"
LIBERALIS_CARDWIRE_ACTIVE=0 DG boot >"$T/o.txt" 2>&1; rc=$?
[ "$rc" -eq 0 ] && grep -q 'cardwire set hybrid' "$T/o.txt" && ok "boot on AC, Cardwire not running: exit 0, hint names hybrid" || bad "boot no cardwired: rc=$rc $(cat "$T/o.txt")"
fresh
DG enable >/dev/null 2>&1
rm -f "$F/state/cardwire-mode.prev"
echo 0 >"$(ATTRF)"; rm -rf "$GPUDIR"; : >"$F/state/dgpu-cutoff-active"
out=$(DG restore 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'NVIDIA GPU is back' && ! echo "$out" | grep -q unbound \
  && ok "restore on AC with no saved mode: GPU back, exit 0" || bad "restore no prev: rc=$rc $out"
fresh
DG enable >/dev/null 2>&1
rm -f "$F/state/cardwire-mode.prev"
echo 1 >"$(ATTRF)"; rm -rf "$GPUDIR"; : >"$F/state/dgpu-cutoff-active"
out=$(DG apply 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && ! echo "$out" | grep -q unbound \
  && ok "plug-in apply on AC with no saved mode: exit 0, GPU back" || bad "apply no prev: rc=$rc $out"
out=$(DG disable 2>&1); rc=$?
[ "$rc" -eq 0 ] && ! echo "$out" | grep -q unbound && ok "disable with no saved mode: exit 0" || bad "disable: rc=$rc $out"

echo "== 2. dgpu_disable: a failed write that took is read back at once (no blind retries)"
fresh
DG enable >/dev/null 2>&1
unplug
echo 1 >"$(ATTRF)"           # firmware already at 1 ...
chmod 444 "$(ATTRF)"         # ... and the write itself errors (the G14 asus_armoury case)
out=$(DG apply 2>&1); rc=$?
chmod 644 "$(ATTRF)"
if [ "$(id -u)" -eq 0 ]; then
    ok "skipped (running as root: chmod cannot make the fake write fail)"
else
    # V1.2.6 (H3): the 1 write is never retried; the read-back now says it waits for the eject.
    echo "$out" | grep -q 'Failed to set dgpu_disable=1' \
      && echo "$out" | grep -q 'dgpu_disable reads 1 after the error' \
      && ! echo "$out" | grep -q 'retrying the firmware write' \
      && [ "$(echo "$out" | grep -c 'Failed to set dgpu_disable=1')" -eq 1 ] \
      && ok "one failed write, read back 1, no retry" || bad "read-back: rc=$rc $out"
fi
fresh
DG enable >/dev/null 2>&1
unplug
echo 0 >"$(ATTRF)"; chmod 444 "$(ATTRF)"   # write fails and the value did NOT take
out=$(DG apply 2>&1); rc=$?
chmod 644 "$(ATTRF)"
if [ "$(id -u)" -ne 0 ]; then
    # V1.2.6 (H3): a failed 1 write is not retried; the GPU is restored without a 0 write (L4).
    ! echo "$out" | grep -q 'retrying the firmware write' \
      && echo "$out" | grep -q 'writing dgpu_disable=1 failed; bringing the GPU back' \
      && echo "$out" | grep -q 'dgpu_disable is already 0' \
      && ok "a write that really failed is not retried, then the GPU is restored" || bad "real failure: rc=$rc $out"
fi

echo "== 3. restore: passive wait first, root-port rescan, background + timeout"
fresh
DG enable >/dev/null 2>&1
echo 0 >"$(ATTRF)"; rm -rf "$GPUDIR"; : >"$F/state/dgpu-cutoff-active"
( sleep 1; mkgpu ) &
out=$(LIBERALIS_DGPU_PASSIVE_WAIT=5 DG restore 2>&1); rc=$?
wait
[ "$rc" -eq 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'waiting up to 5s for the firmware' \
  && ! echo "$out" | grep -q 'PCI rescan' && [ ! -s "$T/rescan.log" ] \
  && ok "GPU hot-added by the firmware: no rescan at all" || bad "passive: rc=$rc log=$(cat "$T/rescan.log" 2>/dev/null) $out"
fresh
DG enable >/dev/null 2>&1
echo 0 >"$(ATTRF)"; rm -rf "$GPUDIR"; : >"$F/state/dgpu-cutoff-active"
out=$(LIBERALIS_DGPU_PASSIVE_WAIT=1 DG restore 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'PCI rescan 1/20 (root port 0000:00:03.1)' \
  && [ "$(cat "$T/rescan.log")" = 0000:00:03.1 ] \
  && ok "no hot-add: one rescan of the default root port 0000:00:03.1" || bad "root port: rc=$rc log=$(cat "$T/rescan.log" 2>/dev/null) $out"
# Root port learned at cut time (GPU dir is a symlink under its bridge, as in real sysfs)
fresh
DG enable >/dev/null 2>&1
rm -rf "$GPUDIR"
mkdir -p "$F/sys/devices/pci0000:00/0000:00:01.1/0000:64:00.0"
ln -s "$F/sys/devices/pci0000:00/0000:00:01.1/0000:64:00.0" "$GPUDIR"
mkgpu
unplug
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && [ "$(cat "$F/state/dgpu-root-port" 2>/dev/null)" = 0000:00:01.1 ] \
  && ok "cut remembers the GPU's root port (0000:00:01.1)" || bad "save port: $(cat "$F/state/dgpu-root-port" 2>/dev/null) $out"
plug
rm -f "$T/rescan.log"
# V1.2.6: plug-in (apply) never rescans; a manual restore still may.
out=$(LIBERALIS_DGPU_PASSIVE_WAIT=0 DG restore 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$(head -n 1 "$T/rescan.log" 2>/dev/null)" = 0000:00:01.1 ] && [ -d "$GPUDIR" ] \
  && ok "restore rescans the remembered root port only" || bad "use port: rc=$rc log=$(cat "$T/rescan.log" 2>/dev/null) $out"
# A rescan that hangs in the kernel: give up after the timeout, no second rescan, clear failure
fresh
DG enable >/dev/null 2>&1
echo 0 >"$(ATTRF)"; rm -rf "$GPUDIR"; : >"$F/state/dgpu-cutoff-active"
t0=$(date +%s)
out=$(LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-hang" LIBERALIS_DGPU_RESCAN_TIMEOUT=1 DG restore 2>&1); rc=$?
t1=$(date +%s)
[ "$rc" -ne 0 ] && [ $((t1 - t0)) -lt 10 ] && echo "$out" | grep -q 'did not finish within 1s' \
  && [ "$(grep -c hang "$T/rescan.log")" -eq 1 ] && echo "$out" | grep -q 'reboot while plugged in' \
  && ok "hung rescan: gave up in $((t1 - t0))s, one attempt only, says reboot plugged in" || bad "hang: rc=$rc $((t1 - t0))s log=$(cat "$T/rescan.log") $out"
last=$(DG status | sed -n 's/^last=//p')
echo "$last" | grep -q 'stuck in the kernel' && ok "last result: rescan stuck in the kernel" || bad "last after hang: $last"
pkill -f "$T/rescan-hang" 2>/dev/null || true

echo "== 4. battery cut waits ~20 s after resume"
fresh
DG enable >/dev/null 2>&1
unplug
date +%s >"$F/run/resumed-at"
out=$(DG apply 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'just resumed: delaying the dGPU cutoff ~20s' \
  && ok "just resumed: cut deferred (dgpu_disable stays 0)" || bad "resume defer: rc=$rc $out"
DG status | grep -q '^last=.*just resumed' && ok "last result says waiting after resume" || bad "last resume: $(DG status | grep '^last=')"
echo $(( $(date +%s) - 25 )) >"$F/run/resumed-at"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'dGPU cut off for battery' && ok "25 s after resume: the cut runs" || bad "after delay: $out"
fresh
DG enable >/dev/null 2>&1
unplug
date +%s >"$F/run/resumed-at"
out=$(LIBERALIS_DGPU_RESUME_DELAY=0 DG apply 2>&1)
[ "$(ATTR)" = 1 ] && ok "DGPU_RESUME_DELAY=0 turns the delay off" || bad "delay 0: $out"
grep -q '/run/liberalis-power/resumed-at' "$B/usr/lib/systemd/system-sleep/liberalis-power-source" \
  && ok "sleep hook writes resumed-at after resume" || bad "sleep hook"
grep -q '^OnActiveSec=20s$' "$B/usr/lib/systemd/system/liberalis-dgpu-resume.timer" \
  && grep -q '^Unit=liberalis-dgpu-retry.service$' "$B/usr/lib/systemd/system/liberalis-dgpu-resume.timer" \
  && ! grep -q '^\[Install\]' "$B/usr/lib/systemd/system/liberalis-dgpu-resume.timer" \
  && ok "liberalis-dgpu-resume.timer: 20 s, runs the retry service, started on demand only" || bad "resume timer"

echo "== 5. session flag: boot never writes it; session-up needs a non-empty flag"
grep -qx 'f /run/liberalis-power/session-reached 0666 root root -' "$B/usr/lib/tmpfiles.d/liberalis-power.conf" \
  && ok "tmpfiles creates the empty session flag (0666)" || bad "tmpfiles"
fresh
DG enable >/dev/null 2>&1
unplug
: >"$F/run/session-reached"; touch -d '2026-01-01 00:00' "$F/run/session-reached"
m0=$(stat -c %Y "$F/run/session-reached")
DG boot >/dev/null 2>&1
[ ! -s "$F/run/session-reached" ] && [ "$(stat -c %Y "$F/run/session-reached")" = "$m0" ] \
  && ok "boot leaves an existing empty flag untouched (path unit not triggered)" || bad "boot touched the flag"
[ -e "$F/state/dgpu-boot-pending" ] && ok "boot on battery sets the boot watch" || bad "no pending"
out=$(DG session-up 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$F/run/session-reached" ] && [ -e "$F/state/dgpu-boot-pending" ] \
  && echo "$out" | grep -q 'has not written the session flag yet' \
  && ok "session-up at boot (empty flag): nothing done, flag not written, watch kept" || bad "session-up early: rc=$rc $out"
DG session-reached >/dev/null 2>&1
[ -s "$F/run/session-reached" ] && ok "session-reached (user login) writes the flag" || bad "flag not written"
out=$(DG session-up 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$(ATTR)" = 1 ] && [ ! -e "$F/state/dgpu-boot-pending" ] \
  && ok "session-up after login: cut done, boot watch cleared" || bad "session-up after login: rc=$rc pending=$(ls "$F/state")) $out"
fresh
rm -f "$F/run/session-reached"
DG enable >/dev/null 2>&1
unplug
DG boot >/dev/null 2>&1
[ -e "$F/run/session-reached" ] && [ ! -s "$F/run/session-reached" ] && ok "missing flag: boot creates it empty" || bad "boot no flag"

echo "== 6. Cardwire status cache: user run uses \$XDG_RUNTIME_DIR and one GetAll per interface"
fresh
cat >"$T/busctl-count" <<BC
#!/bin/bash
echo "\$*" >>"$T/busctl.calls"
exec "$F/busctl" "\$@"
BC
chmod +x "$T/busctl-count"
rm -f "$T/busctl.calls"
mkdir -p "$T/xdg"; chmod 700 "$T/xdg"
chmod 555 "$F/run"           # like /run/liberalis-power (root-owned) for the desktop user
st=$(XDG_RUNTIME_DIR="$T/xdg" LIBERALIS_CARDWIRE_BUSCTL="$T/busctl-count" DG status 2>&1)
chmod 755 "$F/run"
if [ "$(id -u)" -eq 0 ]; then
    ok "skipped (running as root)"
else
    ga=$(grep -c 'GetAll' "$T/busctl.calls" 2>/dev/null); ga=${ga:-0}
    gp=$(grep -c 'get-property' "$T/busctl.calls" 2>/dev/null); gp=${gp:-0}
    [ "$ga" -ge 1 ] && [ "$gp" -eq 0 ] && ok "status: $ga GetAll, $gp per-property Get" || bad "status bus calls: GetAll=$ga get-property=$gp"
    echo "$st" | grep -q '^cardwire_mode=hybrid$' && echo "$st" | grep -q '^cardwire_running=yes$' \
      && ok "status still reads Cardwire mode from the cache" || bad "status values: $st"
    [ -z "$(ls -A "$T/xdg")" ] && ok "cache directory removed after status" || bad "cache left: $(ls -A "$T/xdg")"
fi
rm -f "$T/busctl.calls"
st=$(env -u XDG_RUNTIME_DIR LIBERALIS_CARDWIRE_BUSCTL="$T/busctl-count" "$LX/liberalis-dgpu-cutoff" status 2>&1)
gp=$(grep -c 'get-property' "$T/busctl.calls" 2>/dev/null); gp=${gp:-0}
[ "$gp" -eq 0 ] && echo "$st" | grep -q '^cardwire_mode=hybrid$' && ok "no XDG_RUNTIME_DIR: still cached (writable run dir)" || bad "no xdg: gp=$gp"

echo "== 7. one journal line per message"
cat >"$T/logger" <<'LG'
#!/bin/bash
echo "logger $*" >>"$(dirname "$0")/logger.calls"
LG
chmod +x "$T/logger"
for tool in liberalis-dgpu-cutoff liberalis-power-source; do
    f="$LX/$tool"
    fns=$(sed -n '/^stdout_is_journal() {/,/^}/p; /^log() {/,/^}/p' "$f")
    rm -f "$T/logger.calls" "$T/out.txt"
    : >"$T/out.txt"
    js=$(stat -L -c '%d:%i' "$T/out.txt")
    env -u LIBERALIS_POWER_SYSFS PATH="$T:$PATH" JOURNAL_STREAM="$js" TESTING="" DRY=0 TAG=t bash -c "$fns"'
log "hello journal"' >>"$T/out.txt" 2>&1
    [ ! -s "$T/out.txt" ] && [ "$(grep -c 'hello journal' "$T/logger.calls" 2>/dev/null)" = 1 ] \
      && ok "$tool: under systemd the line goes to the journal once (logger only)" || bad "$tool journal: out=$(cat "$T/out.txt") logger=$(cat "$T/logger.calls" 2>/dev/null)"
    rm -f "$T/logger.calls"
    out=$(env -u LIBERALIS_POWER_SYSFS PATH="$T:$PATH" JOURNAL_STREAM="" TESTING="" DRY=0 TAG=t bash -c "$fns"'
log "hello terminal"')
    [ "$out" = "hello terminal" ] && [ "$(grep -c 'hello terminal' "$T/logger.calls" 2>/dev/null)" = 1 ] \
      && ok "$tool: in a terminal it prints and logs" || bad "$tool terminal: out=$out"
done

echo "== 8. units, versions, docs"
# V1.2.6 (review M-D): 45 s so the exit trap can finish; still bounded.
grep -qE '^TimeoutStopSec=(20|45)$' "$B/usr/lib/systemd/system/liberalis-power-source.service" \
  && ok "liberalis-power-source.service TimeoutStopSec bounded (V1.2.6: 45)" || bad "TimeoutStopSec"
grep -q 'local want="" i=0' "$LX/liberalis-dgpu-cutoff" && ok "cardwire_back initialises want" || bad "want init"
grep -qE 'BUILD_LABEL = "V1\.2\.[56]"' "$ROOT/welcome/src/catalog.py" && ok "Welcome BUILD_LABEL V1.2.5+" || bad "catalog"
grep -qE '^BUILD_ID="v1\.2\.(5|6|6\.4)"$' "$B/usr/share/liberalis/os-release" && ok "os-release v1.2.5+" || bad "os-release"
for d in CHANGELOG-V1.2.5.md TESTING-V1.2.5.md; do
    [ -f "$ROOT/$d" ] && cmp -s "$ROOT/$d" "$B/usr/share/doc/liberalis-release/$d" && ok "$d in tree and rootfs doc" || bad "$d"
done
grep -q 'V1.2.5' "$B/usr/share/doc/liberalis-release/RELEASE-NOTES.md" && grep -q 'V1.2.5' "$ROOT/RELEASE-NOTES.md" \
  && ok "release notes mention V1.2.5" || bad "release notes"
if grep -rIl -iE 'fedoraproject|bugzilla\.redhat|redhat\.com' "$LX/liberalis-dgpu-cutoff" "$LX/liberalis-power-source" \
    "$ROOT/CHANGELOG-V1.2.5.md" "$ROOT/TESTING-V1.2.5.md" "$ROOT/scripts/liberalis-upgrade-1.2.5.sh" >/dev/null 2>&1; then
    bad "a V1.2.5 file points at Fedora/Red Hat"
else
    ok "no V1.2.5 file points users at Fedora/Red Hat"
fi

# ---------------------------------------------------------------------------
echo "== 9. upgrade 1.2.5 from V1.2.4 (fake root), idempotent, rollback"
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
      LIBERALIS_DGPU_RESCAN_SLEEP LIBERALIS_DGPU_TEST_RESCAN
UPENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/nosys")
mkdir -p "$T/nosys"
snap() { (cd "$1" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort); }
UR="$T/root"
UP() { env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.5.sh" "$@"; }
RB() { env LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/nosys" "$ROOT/scripts/liberalis-rollback-1.2.5.sh" "$@"; }
mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.4.sh" >"$T/s.txt" 2>&1 \
  || { bad "V1.2.4 setup"; tail "$T/s.txt"; }
# Make it look like the shipped V1.2.4: the old cutoff (with the bug) and old units.
OLD="$ROOT/../base-1.2.4/branding/rootfs"
if [ -d "$OLD" ]; then
    for f in usr/libexec/liberalis/liberalis-dgpu-cutoff usr/libexec/liberalis/liberalis-power-source \
             usr/lib/systemd/system/liberalis-power-source.service usr/lib/tmpfiles.d/liberalis-power.conf; do
        [ -f "$OLD/$f" ] && install -D -m "$(stat -c %a "$OLD/$f")" "$OLD/$f" "$UR/$f"
    done
else
    sed -i 's/local want="" i=0.*/local want i=0/' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff"
    sed -i '/^TimeoutStopSec=/d' "$UR/usr/lib/systemd/system/liberalis-power-source.service" 2>/dev/null || true
fi
rm -f "$UR/usr/lib/systemd/system/liberalis-dgpu-resume.timer"
echo on >"$UR/etc/liberalis/dgpu-cutoff"
grep -q '^BUILD_ID="v1.2.4"$' "$UR/etc/os-release" && ok "fake root is V1.2.4" || bad "setup os-release: $(grep BUILD_ID "$UR/etc/os-release")"
snap "$UR" >"$T/b.txt"; UP --dry-run >"$T/d.txt" 2>&1 || bad "dry run exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
grep -q 'liberalis-dgpu-resume.timer' "$T/d.txt" && grep -q 'liberalis-dgpu-cutoff' "$T/d.txt" && ok "dry run lists the V1.2.5 files" || bad "dry list: $(cat "$T/d.txt")"
UP >"$T/u1.txt" 2>&1 || { bad "upgrade exit"; tail -20 "$T/u1.txt"; }
grep -q "Detected V1.2.4: skipping V1.2 through V1.2.4 (already applied). Applying V1.2.5." "$T/u1.txt" \
  && ok "from V1.2.4: earlier upgrades skipped" || bad "detect: $(head "$T/u1.txt")"
grep -q 'local want="" i=0' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" \
  && grep -qE '^TimeoutStopSec=(20|45)$' "$UR/usr/lib/systemd/system/liberalis-power-source.service" \
  && [ -f "$UR/usr/lib/systemd/system/liberalis-dgpu-resume.timer" ] \
  && grep -q 'session-reached 0666' "$UR/usr/lib/tmpfiles.d/liberalis-power.conf" \
  && ok "V1.2.5 cutoff, units and tmpfiles installed" || bad "files not installed"
grep -q '^BUILD_ID="v1.2.5"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2.5"$' "$UR/etc/os-release" && ok "os-release v1.2.5" || bad "os-release after upgrade"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" \
  && ok "cutoff setting and undervolt kept" || bad "settings changed"
UP >"$T/u2.txt" 2>&1 || bad "second run exit"
grep -q "Summary: 0 new, 0 updated" "$T/u2.txt" && ok "second run: nothing to do" || { bad "not idempotent"; grep -E "new     |update  |Summary" "$T/u2.txt"; }
snap "$UR" >"$T/b.txt"; RB --dry-run >"$T/r0.txt" 2>&1 || bad "rollback dry exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry changed things"
RB >"$T/r1.txt" 2>&1 || { bad "rollback exit"; tail -20 "$T/r1.txt"; }
grep -q '^BUILD_ID="v1.2.4"$' "$UR/etc/os-release" && [ ! -f "$UR/usr/lib/systemd/system/liberalis-dgpu-resume.timer" ] \
  && grep -q 'local want i=0' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" \
  && ok "rollback: back to V1.2.4 files, new timer removed" || bad "rollback: $(grep BUILD_ID "$UR/etc/os-release") $(cat "$T/r1.txt")"
echo "== 9b. upgrade 1.2.5 straight from V1.1 (chains through 1.2.4)"
mk_root "$UR" v1.1
UP >"$T/c1.txt" 2>&1 || { bad "chained exit"; tail -20 "$T/c1.txt"; }
grep -q 'Detected V1.1: applying earlier upgrades through V1.2.4 first, then V1.2.5.' "$T/c1.txt" \
  && grep -q '^BUILD_ID="v1.2.5"$' "$UR/etc/os-release" && [ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] \
  && ok "V1.1 -> V1.2.5 in one run" || bad "chain: $(grep -E 'Detected|BUILD' "$T/c1.txt" "$UR/etc/os-release")"
UP >"$T/c2.txt" 2>&1
grep -q "Summary: 0 new, 0 updated" "$T/c2.txt" && ok "chained second run: nothing to do" || bad "chained second run: $(grep -E 'new     |update  |Summary' "$T/c2.txt")"

echo ""
if [ "$fail" -eq 0 ]; then echo "V1.2.5 tests: all passed"; else echo "V1.2.5 tests: FAILURES"; fi
exit "$fail"
