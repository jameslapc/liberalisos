#!/bin/bash
# test-pre-shutdown.sh: offline tests for Liberalis hotfix 1.2.6.3-shutdown-persist.
# Uses the fake G14 from fake-g14.sh; never touches the real system, PCI, or
# 0000:00:03.1 on a laptop. No root required.
#
#   bash scripts/test-pre-shutdown.sh
#
# Also re-runs the V1.2.6 dGPU suite against the patched cutoff script when
# the repository root is present (or set LIBERALIS_V126_TREE).
# shellcheck disable=SC2015,SC2016
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(cd "$HERE/../.." && pwd)/branding/rootfs
CUT="$PKG/usr/libexec/liberalis/liberalis-dgpu-cutoff"
UNIT="$PKG/usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service"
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

echo "== 1.2.6.3 pre-shutdown unit file"
! grep -E '^[^#]*(suspend|hibernate|hybrid-sleep|sleep)\.target' "$UNIT" \
  && ok "unit does not Conflict/Before any sleep target" || bad "unit mentions a sleep target as a dependency"
grep -qx 'Conflicts=shutdown.target' "$UNIT" && grep -qx 'Before=shutdown.target' "$UNIT" \
  && ok "unit Conflicts/Before shutdown.target only (reboot/poweroff/halt/kexec pull it in)" || bad "Conflicts line"
grep -qx 'After=local-fs.target asusd.service cardwired.service liberalis-dgpu-cutoff.service' "$UNIT" \
  && ! grep -qE '^Before=.*liberalis-dgpu-cutoff' "$UNIT" \
  && ok "After= cutoff/asusd: ExecStop runs before the late cutoff stop and while asusd is up" || bad "ordering"
grep -q 'TimeoutStopSec=45' "$UNIT" && grep -q 'TimeoutStopFailureMode=terminate' "$UNIT" \
  && ok "unit TimeoutStopSec=45 and FailureMode=terminate (no Fedora abort coredump)" || bad "timeout settings"
grep -q 'ExecStop=/usr/libexec/liberalis/liberalis-dgpu-cutoff pre-shutdown' "$UNIT" \
  && ok "unit ExecStop is pre-shutdown" || bad "ExecStop"
grep -q 'WantedBy=multi-user.target' "$UNIT" && ok "unit enabled at multi-user.target" || bad "Install"

echo "== pre-shutdown is a no-op unless the system is stopping"
cutnow
[ "$(ATTR)" = 1 ] && [ ! -d "$GPUDIR" ] || bad "cutnow setup"
out=$(DG pre-shutdown 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'pre-shutdown: system is not stopping; nothing to do' \
  && ! echo "$out" | grep -q 'persisting dgpu_disable=0' \
  && ok "pre-shutdown without STOPPING: no-op, attr stays 1" || bad "not-stopping: $out"

echo "== cutoff off and no MARK: no-op even when stopping"
fresh
# default is off (no CONF file). Force attr=1 without MARK to mimic
# "another tool set it".
echo 1 >"$(ATTRF)"
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 DG pre-shutdown 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'nothing to persist' \
  && ok "cutoff off, no MARK, attr=1: left alone" || bad "cutoff off: $out"

echo "== battery cut, stopping: persists 0 WITH wake, no nvidia/cardwired start, no rescan"
cutnow
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG pre-shutdown 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'pre-shutdown: persisting dgpu_disable=0 with wake' \
  && echo "$out" | grep -q 'root port 0000:00:03.1: active, power rail on' \
  && echo "$out" | grep -q 'pre-shutdown: dgpu_disable=0' \
  && ! echo "$out" | grep -qE 'starting nvidia-powerd|start --no-block nvidia|restarting cardwired.service now that the NVIDIA GPU is back' \
  && ! grep -qv '^hotadd$' "$T/rescan.log" 2>/dev/null \
  && ok "pre-shutdown (stopping, cut): write 0 with wake, no service start, no PCI rescan" || bad "happy path: $out"
# The fake port-kernel wake should have brought the GPU back (no NO_HOTADD).
[ -d "$GPUDIR" ] && echo "$out" | grep -q 'pre-shutdown: NVIDIA GPU is back' \
  && ok "pre-shutdown: GPU came back after the woken write (no rescan from us)" || bad "gpu back: $out"

echo "== then late ExecStop (shutdown, stopping) is a fast no-op"
out2=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG shutdown 2>&1)
[ "$(ATTR)" = 0 ] && ! echo "$out2" | grep -q 'writing dgpu_disable=0' \
  && ! echo "$out2" | grep -q 'persisting dgpu_disable=0' \
  && ok "late shutdown after pre-shutdown: no second write (attr already 0)" || bad "idempotent shutdown: $out2"

echo "== already 0: pre-shutdown writes nothing"
fresh; DG enable >/dev/null 2>&1
# On AC, attr is 0 (never cut).
[ "$(ATTR)" = 0 ] || bad "fresh enable on AC should be 0, got $(ATTR)"
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 DG pre-shutdown 2>&1)
echo "$out" | grep -qE 'already 0; nothing to write|nothing to persist' \
  && ! echo "$out" | grep -q 'persisting dgpu_disable=0 with wake' \
  && ok "pre-shutdown when already 0: no write" || bad "already 0: $out"

echo "== failed early write: late ExecStop fallback still --no-wake"
cutnow
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_FAIL_ZERO=1 DG pre-shutdown 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'pre-shutdown: persisting dgpu_disable=0 with wake' \
  && echo "$out" | grep -q 'write did not take' \
  && ok "failed early write: attr stays 1, late ExecStop will try" || bad "fail-zero pre: $out"
out2=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG shutdown 2>&1)
[ "$(ATTR)" = 0 ] && ! echo "$out2" | grep -q 'waking root port' \
  && ! echo "$out2" | grep -q 'root port 0000:00:03.1' \
  && [ ! -d "$GPUDIR" ] \
  && ok "fallback shutdown (stopping): 0 saved, port not woken, no hot-add (M-2 preserved)" || bad "fallback: $out2"

echo "== late shutdown without pre-shutdown still --no-wake (M-2 unchanged)"
cutnow
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG shutdown 2>&1)
[ "$(ATTR)" = 0 ] && [ ! -d "$GPUDIR" ] && ! echo "$out" | grep -q 'waking root port' \
  && ! echo "$out" | grep -q 'root port 0000:00:03.1' \
  && ok "shutdown (stopping) without pre-shutdown: --no-wake, no hot-add" || bad "M-2 still: $out"

echo "== inflight flag: shutdown will not start a second write"
cutnow
mkdir -p "$F/run"
# A live pid that exists in the fake /proc (our own test shell).
printf '%s\n' "$$" >"$F/run/pre-shutdown-inflight"
mkdir -p "$T/proc/$$"
echo test-shell >"$T/proc/$$/comm"
echo "$$ (test-shell) S 0 0 0" >"$T/proc/$$/stat"
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 DG shutdown 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'a pre-shutdown dgpu_disable write is still in the kernel' \
  && ! echo "$out" | grep -q 'writing dgpu_disable=0' \
  && ok "inflight: shutdown skips a second write, attr stays 1" || bad "inflight: $out"
rm -f "$F/run/pre-shutdown-inflight"

echo "== L-2: stuck kernel task is named when the late write is skipped"
cutnow
mkdir -p "$F/run" "$T/proc"
# Stale inflight pid (process gone) plus a persistent hot-plug task in D.
printf '99999\n' >"$F/run/pre-shutdown-inflight"
stuck 4242 kacpi_hotplug "acpiphp_disable_and_eject_slot nv_pci_remove_helper"
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 DG shutdown 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'a kernel task is still in PCI hot-plug or power management (kacpi_hotplug(4242) acpiphp_disable_and_eject_slot)' \
  && ! echo "$out" | grep -q 'writing dgpu_disable=0' \
  && ok "L-2: skipped late write names the stuck task" || bad "L-2 stuck log: $out"
rm -f "$F/run/pre-shutdown-inflight"
rm -rf "$T/proc/4242"

echo "== M-1: after pre-shutdown, battery boot then plug-in with no cut restores Cardwire"
cutnow
[ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ok "M-1 setup: cut left Cardwire in Integrated with a saved mode" || bad "M-1 setup: mode $(PROP Mode.Mode) prev=$(ls "$F/state/cardwire-mode.prev" 2>/dev/null)"
LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG pre-shutdown >/dev/null 2>&1
[ "$(ATTR)" = 0 ] && [ ! -e "$F/state/dgpu-cutoff-active" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && [ "$(PROP Mode.Mode)" = "u 0" ] \
  && ok "M-1: pre-shutdown cleared MARK, left Cardwire in Integrated" || bad "M-1 after pre-shutdown: attr=$(ATTR) mode=$(PROP Mode.Mode)"
# Battery boot: must not restore Cardwire (a cut may still be due).
out=$(DG boot 2>&1)
[ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ! echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && ok "M-1: battery boot does not call cardwire_back" || bad "M-1 boot: $out mode=$(PROP Mode.Mode)"
plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG apply 2>&1)
[ "$(ATTR)" = 0 ] && ! echo "$out" | grep -q 'writing dgpu_disable=1' \
  && echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && [ "$(PROP Mode.Mode)" = "u 1" ] && [ ! -e "$F/state/cardwire-mode.prev" ] \
  && ok "M-1: plug-in after battery boot, no cut, restores Cardwire to Hybrid" || bad "M-1 apply: $out mode=$(PROP Mode.Mode)"

echo "== M-1 negative: battery with an active cut must not call cardwire_back"
cutnow
[ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] && [ -e "$F/state/dgpu-cutoff-active" ] \
  || bad "M-1 neg setup"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && [ -e "$F/state/dgpu-cutoff-active" ] \
  && [ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ! echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && ok "M-1: apply on battery with an active cut leaves Integrated" || bad "M-1 neg apply: $out mode=$(PROP Mode.Mode)"
# session-up on battery with an active cut must also leave the mode alone.
: >"$F/run/session-reached"
out=$(DG session-up 2>&1)
[ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ! echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && ok "M-1: session-up on battery with an active cut does not call cardwire_back" || bad "M-1 neg session-up: $out"

echo "== M-1: apply on AC during shutdown does not call cardwire_back"
cutnow
LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG pre-shutdown >/dev/null 2>&1
plug
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG apply 2>&1)
[ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ! echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && ok "M-1: apply on AC while stopping skips cardwire_back" || bad "M-1 stopping apply: $out mode=$(PROP Mode.Mode)"

echo "== S-1: prev + no MARK + attr=1 on AC must not call cardwire_back"
cutnow
# A leftover prev with no Liberalis MARK, firmware still disabled (another
# tool, or a failed restore). Disable the cutoff so apply does not bring_back.
rm -f "$F/state/dgpu-cutoff-active"
echo off >"$F/etc/liberalis/dgpu-cutoff"
plug
[ "$(ATTR)" = 1 ] && [ ! -e "$F/state/dgpu-cutoff-active" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  || bad "S-1 setup"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && [ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ! echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && echo "$out" | grep -q 'Cardwire mode left as is: dgpu_disable is 1 with no Liberalis cut' \
  && ok "S-1: attr=1 no MARK on AC leaves Integrated, keeps prev, logs why" || bad "S-1: $out mode=$(PROP Mode.Mode)"

echo "== M-1 pending: cardwired not running yet logs and keeps prev"
cutnow
LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG pre-shutdown >/dev/null 2>&1
plug
out=$(LIBERALIS_CARDWIRE_ACTIVE=0 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ "$(PROP Mode.Mode)" = "u 0" ] && [ -e "$F/state/cardwire-mode.prev" ] \
  && ! echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && echo "$out" | grep -q 'Cardwire mode restore pending: cardwired not running yet' \
  && ok "pending: cardwired down logs and keeps prev" || bad "pending: $out mode=$(PROP Mode.Mode)"

echo "== L-1: cardwire_back failure is WARNING once per boot, then info"
cutnow
LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG pre-shutdown >/dev/null 2>&1
plug
touch "$F/cardwire-bus/refuse.Mode"
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG apply 2>&1)
[ -e "$F/state/cardwire-mode.prev" ] && [ -e "$F/run-liberalis/cardwire-back-failed" ] \
  && echo "$out" | grep -q 'WARNING Cardwire did not switch back to Hybrid' \
  && ok "L-1: first failure logs WARNING and writes the /run/liberalis marker" || bad "L-1 first: $out"
out2=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG apply 2>&1)
echo "$out2" | grep -q 'Cardwire did not switch back to Hybrid' \
  && ! echo "$out2" | grep -q 'WARNING Cardwire did not switch back' \
  && [ -e "$F/state/cardwire-mode.prev" ] \
  && ok "L-1: later failure is info, still retries, prev kept" || bad "L-1 second: $out2"
rm -f "$F/cardwire-bus/refuse.Mode"

echo "== plug-in after a successful early persist: attr stays 0, Cardwire Hybrid"
cutnow
LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG pre-shutdown >/dev/null 2>&1
[ "$(ATTR)" = 0 ] || bad "pre-shutdown should have set 0"
plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG apply 2>&1)
[ "$(ATTR)" = 0 ] && ! echo "$out" | grep -q 'writing dgpu_disable=1' \
  && echo "$out" | grep -q 'Cardwire: back to Hybrid' \
  && [ "$(PROP Mode.Mode)" = "u 1" ] && [ ! -e "$F/state/cardwire-mode.prev" ] \
  && ok "plug-in after pre-shutdown: attr stays 0, no battery cut, Cardwire Hybrid" || bad "plugin: $out mode=$(PROP Mode.Mode)"

echo "== sleep-pre is unchanged (on AC after a cut, still restores; unit does not hook sleep)"
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 DG sleep-pre 2>&1)
[ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] \
  && ok "sleep-pre on AC after a cut: still brings the GPU back" || bad "sleep-pre: $out"


echo ""
if [ "$fail" -eq 0 ]; then
    echo "1.2.6.3 pre-shutdown tests: all passed"
else
    echo "1.2.6.3 pre-shutdown tests: FAILURES"
fi
exit "$fail"
