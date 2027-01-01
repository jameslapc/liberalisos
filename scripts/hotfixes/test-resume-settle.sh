#!/bin/bash
# test-resume-settle.sh: offline tests for Liberalis hotfix 1.2.6.4-resume-settle.
# Uses the fake G14 from fake-g14.sh; never touches the real system, PCI, or
# 0000:00:03.1 on a laptop. No root required.
#
#   bash scripts/test-resume-settle.sh
#
# shellcheck disable=SC2015,SC2016,SC2034,SC2329
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(cd "$HERE/../.." && pwd)/branding/rootfs
CUT="$PKG/usr/libexec/liberalis/liberalis-dgpu-cutoff"
UNIT="$PKG/usr/lib/systemd/system/liberalis-dgpu-resume-settle.service"
HOOK="$PKG/usr/lib/systemd/system-sleep/liberalis-power-source"
FAKE="$HERE/../fake-g14.sh"
LIB="$PKG/usr/libexec/liberalis/liberalis-power-lib.sh"
export LIBERALIS_POWER_LIB="$LIB"
T=$(mktemp -d)
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; fail=1; }

[ -x "$CUT" ] || { echo "missing $CUT" >&2; exit 2; }
[ -f "$UNIT" ] || { echo "missing $UNIT" >&2; exit 2; }
[ -x "$FAKE" ] || { echo "missing $FAKE" >&2; exit 2; }
bash -n "$CUT" || { echo "bash -n cutoff failed" >&2; exit 2; }

F="$T/g14"
ATTRF() { echo "$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
ATTR() { cat "$(ATTRF)"; }
unplug() { echo 0 >"$F/sys/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$F/sys/class/power_supply/ACAD/online"; }
PROP() { cat "$F/cardwire-bus/$1"; }
holder() { mkdir -p "$T/proc/$1"; echo "$2" >"$T/proc/$1/comm"; }
stuck()  { holder "$1" "$2"; printf '%s\n' "$3" >"$T/proc/$1/stack"; echo "$1 ($2) D 2 0 0" >"$T/proc/$1/stat"; }
GPUDIR="$F/sys/bus/pci/devices/0000:64:00.0"
PORTD="$F/sys/bus/pci/devices/0000:00:03.1"
RAIL="$F/sys/bus/acpi/devices/LNXPOWER:07"
port() { # <control> <runtime_status>
    mkdir -p "$PORTD/power"
    echo "$1" >"$PORTD/power/control"
    echo "$2" >"$PORTD/power/runtime_status"
}

# Rescan stand-in (same contract as test-v1.2.6.sh): logs the port, and
# "hotadd" creates the fake GPU. Never talks to a real PCI bus.
cat >"$T/rescan" <<'RS'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
echo "${LIBERALIS_DGPU_RESCAN_PORT:-none}" >>"$(dirname "$0")/rescan.log"
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"
echo suspended >"$g/power/runtime_status"; echo auto >"$g/power/control"
RS
chmod +x "$T/rescan"
cat >"$T/fuser" <<'FU'
#!/bin/bash
[ -n "${FAKE_FUSER_PIDS:-}" ] || exit 1
echo " $FAKE_FUSER_PIDS"
FU
chmod +x "$T/fuser"

fresh() {
    eval "$("$FAKE" "$F")"
    export LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_PROC="$T/proc" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan"
    export LIBERALIS_POWER_RUN="$F/run" LIBERALIS_RUN="$F/run-liberalis" LIBERALIS_DGPU_GRAPHICAL=1 LIBERALIS_DGPU_RESCAN_SLEEP=0
    unset LIBERALIS_ASUSD_STATE LIBERALIS_DGPU_PASSIVE_WAIT LIBERALIS_DGPU_RESCAN_TIMEOUT LIBERALIS_DGPU_ROOT_PORT
    unset LIBERALIS_DGPU_RESUME_DELAY LIBERALIS_DGPU_RESCAN_TRIES FAKE_FUSER_PIDS LIBERALIS_DGPU_RETURN_WAIT
    unset LIBERALIS_DGPU_TEST_NO_EJECT LIBERALIS_DGPU_TEST_NO_HOTADD LIBERALIS_DGPU_TEST_STOPPING
    unset LIBERALIS_DGPU_TEST_FAIL_ZERO LIBERALIS_DGPU_TEST_ZERO_ERR LIBERALIS_DGPU_TEST_PORT_KERNEL
    rm -rf "$T/proc"; mkdir -p "$T/proc" "$F/run" "$F/run-liberalis"
    rm -f "$T/rescan.log"
    mkdir -p "$RAIL"; printf '\\_SB_.PCI0.GPP9.PG00\n' >"$RAIL/path"; echo 1 >"$RAIL/status"
    mkdir -p "$F/sys/bus/acpi/devices/LNXPOWER:01"
    printf '\\_SB_.PRWL\n' >"$F/sys/bus/acpi/devices/LNXPOWER:01/path"
    echo 1 >"$F/sys/bus/acpi/devices/LNXPOWER:01/status"
    # Fake root port (the G14 dGPU lives under 0000:00:03.1). This is a
    # directory inside the fake sysfs, never the laptop's real port.
    mkdir -p "$PORTD/power" "$F/state"
    echo auto >"$PORTD/power/control"
    echo suspended >"$PORTD/power/runtime_status"
    echo 0000:00:03.1 >"$F/state/dgpu-root-port"
    plug
}
DG() { "$CUT" "$@"; }
cutnow() { fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; port auto suspended; }

mark_sleep() { printf '%s %s\n' "$1" "${2:-4242}" >"$F/run/sleeping"; }
resumed() { echo "$1" >"$F/run/resumed-at"; }      # epoch seconds
now() { date +%s; }
gpu_on_battery() { fresh; DG enable >/dev/null 2>&1; unplug; step ":"; }   # enabled on AC, GPU on; then unplug (no apply yet)
export LIBERALIS_DGPU_SETTLE_SLEEP=0
STEP="$T/step"
step() { printf '#!/bin/bash\n%s\n' "$1" >"$STEP"; chmod +x "$STEP"; }
settle() { LIBERALIS_DGPU_TEST_SETTLE_STEP="$STEP" DG resume-settle 2>&1; }

echo "== settle_clock uses CLOCK_MONOTONIC and does not read /proc/uptime"
clock_body=$(sed -n '/^settle_clock() {/,/^}/p' "$CUT")
echo "$clock_body" | grep -q 'CLOCK_MONOTONIC' \
  && ! echo "$clock_body" | sed 's/#.*//' | grep -q '/proc/uptime' \
  && ok "settle_clock uses CLOCK_MONOTONIC and does not read /proc/uptime" \
  || bad "settle_clock body: $clock_body"

echo "== unit file and sleep hook"
grep -qx 'ExecStart=/usr/libexec/liberalis/liberalis-dgpu-cutoff resume-settle' "$UNIT" \
  && grep -qx 'Type=oneshot' "$UNIT" && ! grep -q '^\[Install\]' "$UNIT" \
  && ok "settle unit: oneshot, resume-settle, not enabled at boot" || bad "unit basics"
grep -qx 'After=asusd.service liberalis-dgpu-cutoff.service liberalis-dgpu-pre-shutdown.service' "$UNIT" \
  && ok "settle unit ordered after cutoff, asusd and pre-shutdown" || bad "unit ordering"
grep -q 'TimeoutStopFailureMode=terminate' "$UNIT" && grep -q 'TimeoutStartSec=900' "$UNIT" \
  && ok "settle unit timeouts" || bad "unit timeouts"
sh -n "$HOOK" && ok "sleep hook passes sh -n" || bad "hook syntax"
pre_l=$(grep -n '>/run/liberalis-power/sleeping' "$HOOK" | head -n1 | cut -d: -f1); sp_l=$(grep -n 'cutoff sleep-pre' "$HOOK" | cut -d: -f1)
ra_l=$(grep -n '>/run/liberalis-power/resumed-at' "$HOOK" | cut -d: -f1); rm_l=$(grep -n 'rm -f /run/liberalis-power/sleeping' "$HOOK" | cut -d: -f1)
st_l=$(grep -n 'start liberalis-power-source.service' "$HOOK" | cut -d: -f1)
[ "$pre_l" -lt "$sp_l" ] && [ "$ra_l" -lt "$rm_l" ] && [ "$rm_l" -lt "$st_l" ] \
  && ok "hook order: marker before sleep-pre; resumed-at before marker removal before power-source start" || bad "hook order $pre_l $sp_l $ra_l $rm_l $st_l"
# Run a copy of the hook against a temp RUN dir with stub systemctl/cutoff.
HT="$T/hook"; mkdir -p "$HT/bin" "$HT/run"
sed -e "s#/run/liberalis-power#$HT/run#g" -e "s#/usr/libexec/liberalis/liberalis-dgpu-cutoff#$HT/bin/cutoff#g" "$HOOK" >"$HT/hook"
printf '#!/bin/sh\necho "cutoff $*" >>%s/calls\n[ -e %s/run/sleeping ] && echo "marker-present-at-sleep-pre" >>%s/calls\nexit 0\n' "$HT" "$HT" "$HT" >"$HT/bin/cutoff"
printf '#!/bin/sh\necho "systemctl $*" >>%s/calls\n[ -e %s/run/sleeping ] && echo "marker-present-at-start" >>%s/calls\nexit 0\n' "$HT" "$HT" "$HT" >"$HT/bin/systemctl"
chmod +x "$HT/bin/cutoff" "$HT/bin/systemctl" "$HT/hook"
PATH="$HT/bin:$PATH" sh "$HT/hook" pre suspend
[ -s "$HT/run/sleeping" ] && grep -q 'marker-present-at-sleep-pre' "$HT/calls" && grep -qE '^[0-9]+ [0-9]+$' "$HT/run/sleeping" \
  && ok "hook pre: writes 'epoch pid' marker, then runs sleep-pre" || bad "hook pre: $(cat "$HT/calls" 2>/dev/null)"
PATH="$HT/bin:$PATH" sh "$HT/hook" post suspend
[ ! -e "$HT/run/sleeping" ] && [ -s "$HT/run/resumed-at" ] && grep -q 'systemctl --no-block start liberalis-power-source.service' "$HT/calls" \
  && ! grep -q 'marker-present-at-start' "$HT/calls" \
  && ok "hook post: resumed-at written, marker removed before power-source starts" || bad "hook post: $(cat "$HT/calls")"

echo "== apply: unplug while awake, not near a resume: cut at once (unchanged)"
gpu_on_battery
resumed $(( $(now) - 3600 ))
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && ! echo "$out" | grep -q 'resume-settle' && ok "awake unplug: immediate cut" || bad "awake unplug: $out"

echo "== apply: the 4 Dec race (udev before the post hook: marker present, resumed-at 19 h old)"
gpu_on_battery
resumed $(( $(now) - 68400 )); mark_sleep $(( $(now) - 68400 ))
out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: deferring cut ~20s (resume not finished yet (sleep hook marker present))' \
  && ! echo "$out" | grep -q 'writing dgpu_disable=1' && ! echo "$out" | grep -q 'Cardwire: switched to Integrated' \
  && ok "marker present: cut deferred to the settle unit, nothing touched" || bad "race: $out"
DG status | grep -q '^last=.*just resumed' && ok "status last= says waiting after resume" || bad "status: $(DG status | grep '^last=')"

echo "== apply: post hook already ran (resumed-at 5 s old): deferred"
gpu_on_battery; resumed $(( $(now) - 5 ))
out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: deferring cut ~20s (just resumed)' \
  && echo "$out" | grep -q 'just resumed: delaying the dGPU cutoff ~20s' && ok "fresh resumed-at: deferred (V1.2.5 line kept)" || bad "fresh: $out"

echo "== apply: battery-to-battery sleep with the GPU already cut: no deferral, nothing written"
cutnow; [ "$(ATTR)" = 1 ] || bad "cutnow"
resumed $(( $(now) - 2 ))
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'dGPU already off' && ! echo "$out" | grep -q 'resume-settle' \
  && ok "already off after resume: no settle, no write" || bad "already off: $out"

echo "== resume-settle: marker from this resume, then the post hook runs: settles and cuts"
gpu_on_battery
resumed $(( $(now) - 68400 )); mark_sleep $(( $(now) - 68400 )) 777
step 'if [ "$1" = 2 ]; then echo $(( $(date +%s) - 30 )) >"'"$F"'/run/resumed-at"; rm -f "'"$F"'/run/sleeping"; fi'
out=$(settle)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'resume-settle: waiting: resume not finished yet' \
  && echo "$out" | grep -q 'resume-settle: settled after' && echo "$out" | grep -q 'resume-settle: cutting now' \
  && ! echo "$out" | grep -q 'cancelled' && ! echo "$out" | grep -q 'slept again' \
  && ok "settle: waits for the post hook, then cuts" || bad "settle happy: $out"

echo "== resume-settle: waits >= 20 s after resume (age gate)"
gpu_on_battery
resumed $(( $(now) - 5 ))
step ':'   # resumed-at stays 5 s old for the whole (capped) wait
out=$(LIBERALIS_DGPU_SETTLE_MAX=3 settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -qE 'resume-settle: waiting: [0-9]+s since resume \(need 20s\)' \
  && echo "$out" | grep -q 'handing over to the 3-minute retry' \
  && ok "settle: no cut while resume is younger than 20 s; hands over to the retry at the cap" || bad "age gate: $out"

echo "== resume-settle: AC back during the wait: cancelled"
gpu_on_battery; resumed $(( $(now) - 5 ))
step 'if [ "$1" = 2 ]; then echo 1 >"'"$F"'/sys/class/power_supply/ACAD/online"; fi'
out=$(settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: cancelled (AC back)' && ! echo "$out" | grep -q 'cutting now' \
  && ok "settle: replug cancels, no cut" || bad "replug: $out"

echo "== resume-settle: a new suspend starts during the wait: cut cancelled, no cut while the marker is there"
gpu_on_battery; resumed $(( $(now) - 100 ))
echo disabled >"$F/sys/class/drm/card1-eDP-1/enabled"
step 'case "$1" in 1) printf "%s 999\n" "$(date +%s)" >"'"$F"'/run/sleeping" ;; 4) echo 1 >"'"$F"'/sys/class/power_supply/ACAD/online" ;; esac'
out=$(settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: cancelled (suspending); waiting again after the next resume' \
  && echo "$out" | grep -q 'waiting: resume not finished yet' && ! echo "$out" | grep -q 'cutting now' \
  && ok "settle: new sleep marker cancels the cut and keeps waiting (then AC: exit, no cut)" || bad "suspend: $out"

echo "== resume-settle: suspend during the wait, then a real resume 30 s ago: cuts after the new resume"
gpu_on_battery; resumed $(( $(now) - 100 ))
echo disabled >"$F/sys/class/drm/card1-eDP-1/enabled"
step 'case "$1" in 1) printf "%s 999\n" "$(date +%s)" >"'"$F"'/run/sleeping" ;; 3) echo $(( $(date +%s) - 30 )) >"'"$F"'/run/resumed-at"; rm -f "'"$F"'/run/sleeping"; echo enabled >"'"$F"'/sys/class/drm/card1-eDP-1/enabled" ;; esac'
out=$(settle)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'cancelled (suspending)' && echo "$out" | grep -q 'resume-settle: cutting now' \
  && ! echo "$out" | grep -q 'slept again' && ok "settle: after the next resume settles, cuts" || bad "suspend+resume: $out"

echo "== resume-settle: marker at start, then a DIFFERENT token (post ran + slept again between polls): no cut"
gpu_on_battery; resumed $(( $(now) - 100 )); mark_sleep $(( $(now) - 100 )) 111
step 'case "$1" in 2) printf "%s 222\n" "$(date +%s)" >"'"$F"'/run/sleeping" ;; 4) echo 1 >"'"$F"'/sys/class/power_supply/ACAD/online" ;; esac'
out=$(settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: cancelled (suspending)' && ! echo "$out" | grep -q 'cutting now' \
  && ok "settle: token change cancels" || bad "token: $out"

echo "== resume-settle: a suspend starts while waiting for the lock: exits, no cut"
gpu_on_battery; resumed $(( $(now) - 100 ))
# sleep-pre stand-in: holds the lock, writes the marker, releases (like the real hook order).
( flock -n 9 || exit 1; sleep 0.5; printf '%s 333\n' "$(date +%s)" >"$F/run/sleeping"; sleep 0.5 ) 9>"$F/run/dgpu-cutoff.lock" &
sleep 0.2
out=$(LIBERALIS_DGPU_LOCK_WAIT=5 settle)
wait
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'cancelled (suspending); the next resume decides again' && ! echo "$out" | grep -q 'cutting now' \
  && ok "settle: marker seen under the lock: no cut" || bad "lock+suspend: $out"
rm -f "$F/run/sleeping"

echo "== resume-settle: slept and resumed again between two polls (marker never seen): waits again"
gpu_on_battery; resumed $(( $(now) - 100 ))
echo disabled >"$F/sys/class/drm/card1-eDP-1/enabled"   # holds the wait open at first
step 'case "$1" in 1) echo "$(date +%s)" >"'"$F"'/run/resumed-at" ;; 2) echo enabled >"'"$F"'/sys/class/drm/card1-eDP-1/enabled" ;; 4) echo 1 >"'"$F"'/sys/class/power_supply/ACAD/online" ;; esac'
out=$(settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'the system slept again during the wait; waiting again from the new resume' \
  && ! echo "$out" | grep -q 'cutting now' && ok "settle: a missed re-sleep restarts the wait (no cut right after it)" || bad "missed sleep: $out"

echo "== resume-settle: cutoff switched off during the wait / system stopping"
gpu_on_battery; resumed $(( $(now) - 5 ))
step 'if [ "$1" = 1 ]; then echo off >"'"$F"'/etc/liberalis/dgpu-cutoff"; fi'
out=$(settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: cancelled (cutoff switched off)' && ok "settle: disable cancels" || bad "disable: $out"
gpu_on_battery; resumed $(( $(now) - 100 ))
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: cancelled (shutting down)' && ok "settle: shutdown cancels" || bad "stopping: $out"

echo "== resume-settle: busy units / dark panel are waited for, then waived after SOFT_MAX"
gpu_on_battery; resumed $(( $(now) - 100 ))
out=$(LIBERALIS_DGPU_TEST_SETTLE_BUSY='nvidia-powerd.service(deactivating)' LIBERALIS_DGPU_SETTLE_SOFT_MAX=3 settle)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'resume-settle: waiting on: nvidia-powerd.service(deactivating)' \
  && echo "$out" | grep -q 'still waiting on: nvidia-powerd.service(deactivating) after 3s; cutting anyway' \
  && ok "settle: busy nvidia-powerd waited for, waived after 3 s" || bad "busy: $out"
gpu_on_battery; resumed $(( $(now) - 100 ))
echo disabled >"$F/sys/class/drm/card1-eDP-1/enabled"
step 'if [ "$1" = 2 ]; then echo enabled >"'"$F"'/sys/class/drm/card1-eDP-1/enabled"; fi'
out=$(settle)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'waiting on: internal panel not on yet' && ! echo "$out" | grep -q 'cutting anyway' \
  && echo "$out" | grep -q 'resume-settle: cutting now' && ok "settle: waits for the internal panel, cuts once it is on" || bad "panel: $out"
gpu_on_battery; resumed $(( $(now) - 100 ))
echo disabled >"$F/sys/class/drm/card1-eDP-1/enabled"
out=$(LIBERALIS_DGPU_SETTLE_SOFT_MAX=2 settle)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'internal panel not on yet after 2s; cutting anyway' && ok "settle: dark panel waived after SOFT_MAX" || bad "panel waive: $out"

echo "== resume-settle: wait, new marker, 8h jump, late post hook, then a fresh wait"
gpu_on_battery
resumed $(( $(now) - 100 ))
echo disabled >"$F/sys/class/drm/card1-eDP-1/enabled"
CLOCKF="$T/mono-clock"
echo 1000 >"$CLOCKF"
DATEBIN="$T/datebin"
mkdir -p "$DATEBIN"
REAL_DATE=$(command -v date)
cat >"$DATEBIN/date" <<EOF
#!/bin/bash
# Wall-clock shim: after the jump file exists, date +%s is 8h ahead.
if [ -e "$T/wall-jumped" ] && [ "\${1:-}" = "+%s" ]; then
  echo \$(( \$($REAL_DATE +%s) + 28800 ))
else
  exec $REAL_DATE "\$@"
fi
EOF
chmod +x "$DATEBIN/date"
# Poll 0: still waiting. Poll 1: new marker. Poll 2: wall clock jumps 8h.
# Poll 3: late post hook writes a fresh resumed-at and clears the marker.
# Poll 4+: fresh wait. No cut until that wait completes (resumed-at aged past 20s).
step 'echo $((1000 + $1)) >"'"$CLOCKF"'"
case "$1" in
  1) printf "%s 888\n" "$(date +%s)" >"'"$F"'/run/sleeping" ;;
  2) touch "'"$T"'/wall-jumped" ;;
  3) echo $(( $(date +%s) - 1 )) >"'"$F"'/run/resumed-at"; rm -f "'"$F"'/run/sleeping"; echo enabled >"'"$F"'/sys/class/drm/card1-eDP-1/enabled" ;;
  28) echo $(( $(date +%s) - 30 )) >"'"$F"'/run/resumed-at" ;;
esac'
out=$(PATH="$DATEBIN:$PATH" LIBERALIS_DGPU_TEST_CLOCK="$CLOCKF" LIBERALIS_DGPU_SETTLE_MAX=40 settle)
[ "$(ATTR)" = 1 ] \
  && echo "$out" | grep -q 'resume not finished yet' \
  && ! echo "$out" | grep -q 'marker is still there' \
  && echo "$out" | grep -q 'resume-settle: settled after' \
  && echo "$out" | grep -q 'resume-settle: cutting now' \
  && ok "settle: 8h jump and late post hook wait again, then cut" || bad "full clock sequence: $out"
rm -f "$T/wall-jumped"
unset LIBERALIS_DGPU_TEST_CLOCK

echo "== resume-settle: leftover marker (post hook never ran) is ignored after SLEEP_MARK_STALE"
gpu_on_battery; resumed $(( $(now) - 100 )); mark_sleep $(( $(now) - 100 )) 555
out=$(LIBERALIS_DGPU_SLEEP_MARK_STALE=3 settle)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'WARNING resume-settle: the sleep marker is still there after 3s awake' \
  && [ ! -e "$F/run/sleeping" ] && echo "$out" | grep -q 'trying again in 3 minutes' \
  && ! echo "$out" | grep -q 'cutting now' \
  && ok "settle: stale marker removed, no cut, retry later" || bad "stale: $out"

echo "== resume-settle: resumed again while waiting for the lock: retry, no silent exit"
gpu_on_battery; resumed $(( $(now) - 100 ))
# Hold the lock, then during the wait the marker comes and goes and resumed-at changes.
( flock -n 9 || exit 1
  sleep 0.4
  printf '%s 444\n' "$(date +%s)" >"$F/run/sleeping"
  sleep 0.2
  echo "$(date +%s)" >"$F/run/resumed-at"
  rm -f "$F/run/sleeping"
  sleep 0.4
) 9>"$F/run/dgpu-cutoff.lock" &
sleep 0.2
out=$(LIBERALIS_DGPU_LOCK_WAIT=5 settle)
wait
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'resume-settle: resumed again while waiting for the lock; handing over to the 3-minute retry' \
  && echo "$out" | grep -q 'resumed again during the settle lock wait' \
  && echo "$out" | grep -q 'trying again in 3 minutes' \
  && ! echo "$out" | grep -q 'cutting now' \
  && ok "settle: re-resume during the lock wait hands over to the retry" || bad "lock re-resume: $out"
rm -f "$F/run/sleeping"

echo "== resume-settle: lock busy -> retry later (no cut, no hang)"
gpu_on_battery; resumed $(( $(now) - 100 ))
exec 8>"$F/run/dgpu-cutoff.lock"; flock -n 8
out=$(LIBERALIS_DGPU_LOCK_WAIT=1 settle)
exec 8>&-
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'skipping this run (resume-settle)' && echo "$out" | grep -q 'trying again in 3 minutes' \
  && ok "settle: busy lock hands over to the retry timer" || bad "lock: $out"

echo "== resume-settle: already on AC at start / GPU already off"
gpu_on_battery; plug; resumed $(( $(now) - 100 ))
out=$(settle); [ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'cancelled (AC back)' && ok "settle on AC: nothing" || bad "ac start: $out"
cutnow; resumed $(( $(now) - 100 ))
out=$(settle); [ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'dGPU already off' && ! echo "$out" | grep -q 'writing dgpu_disable' \
  && ok "settle with GPU already off: idempotent" || bad "already off settle: $out"

echo "== sleep-pre / shutdown / pre-shutdown paths unchanged vs the deployed 1.2.6.3 r3 script"
BASE="${LIBERALIS_BASE_CUTOFF:-$PKG/deployed/usr/libexec/liberalis/liberalis-dgpu-cutoff}"
if [ -f "$BASE" ]; then
    for fn in bring_back persist_zero_early pre_shutdown_write_inflight cardwire_back_if_stranded; do
        a=$(sed -n "/^$fn() {/,/^}/p" "$BASE" | sha256sum); b=$(sed -n "/^$fn() {/,/^}/p" "$CUT" | sha256sum)
        [ "$a" = "$b" ] && ok "$fn() byte-identical" || bad "$fn() changed"
    done
    for c in shutdown pre-shutdown sleep-pre restore boot; do
        a=$(sed -n "/^    $c)\$/,/^        ;;\$/p" "$BASE" | sha256sum); b=$(sed -n "/^    $c)\$/,/^        ;;\$/p" "$CUT" | sha256sum)
        [ "$a" = "$b" ] && ok "case $c) byte-identical" || bad "case $c) changed"
    done
else
    echo "  skip (no deployed baseline at $BASE)"
fi


echo ""
if [ "$fail" -eq 0 ]; then echo "1.2.6.4 resume-settle tests: all passed"; else echo "1.2.6.4 resume-settle tests: FAILURES"; fi
exit "$fail"
