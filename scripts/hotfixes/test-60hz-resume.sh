#!/bin/bash
# test-60hz-resume.sh: offline tests for the 1.2.6.1 60 Hz path, re-run
# against the 1.2.6.2 hook (which keeps that behavior and adds brightness
# resync). No hardware, no root, no network. The user unit and
# liberalis-power are unchanged in 1.2.6.2; if they are not in this packet,
# the tests fall back to the 1.2.6.1 tree or skip those checks.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
HOOK="$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-session"
POWER="$HERE/branding/rootfs/usr/bin/liberalis-power"
UNIT="$HERE/branding/rootfs/usr/lib/systemd/user/liberalis-power-session.service"
LIB="${LIBERALIS_POWER_LIB:-}"
if [ -z "$LIB" ]; then
    for c in \
        "$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh" \
        "$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh" \
        /usr/libexec/liberalis/liberalis-power-lib.sh
    do
        [ -f "$c" ] && LIB=$c && break
    done
fi
[ -f "$HOOK" ] || { echo "missing $HOOK" >&2; exit 1; }
[ -f "$LIB" ] || { echo "missing liberalis-power-lib.sh (set LIBERALIS_POWER_LIB)" >&2; exit 1; }

PASS=0
FAIL=0
ok() { printf '  ok  %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

# --- logind line parser -------------------------------------------------------
got=$("$HOOK" --logind-event '/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)')
[ "$got" = resume ] && ok "logind PrepareForSleep (false,) -> resume" || bad "false -> '$got'"
got=$("$HOOK" --logind-event '/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)')
[ "$got" = sleep ] && ok "logind PrepareForSleep (true,) -> sleep" || bad "true -> '$got'"
got=$("$HOOK" --logind-event 'some other signal (false,)')
[ -z "$got" ] && ok "unrelated line is ignored" || bad "unrelated -> '$got'"

if grep -qE '^export LC_ALL=C$' "$HOOK"; then
    bad "hook still exports LC_ALL=C"
else
    ok "hook does not export LC_ALL=C"
fi
if [ -f "$UNIT" ]; then
    grep -q 'RestartSec=2' "$UNIT" \
        && ok "user unit has RestartSec=2" \
        || bad "user unit missing RestartSec=2"
    grep -q 'Restart=on-failure' "$UNIT" \
        && ok "user unit has Restart=on-failure" \
        || bad "user unit missing Restart=on-failure"
    grep -q 'StartLimitIntervalSec=120' "$UNIT" \
        && ok "user unit has StartLimitIntervalSec=120" \
        || bad "user unit missing StartLimitIntervalSec=120"
    grep -q 'StartLimitBurst=10' "$UNIT" \
        && ok "user unit has StartLimitBurst=10" \
        || bad "user unit missing StartLimitBurst=10"
else
    ok "user unit not in this packet (unchanged from 1.2.6.1; checks skipped)"
fi
grep -q 'exec 3<"\$fifo"' "$HOOK" && grep -q 'read -r -t 60 -u 3' "$HOOK" \
    && ok "watch_upower opens the FIFO once and reads with -u 3" \
    || bad "watch_upower still reopens the FIFO on every read"
grep -q 'flock -w 60 9' "$HOOK" && grep -q 'apply lock busy; skipping' "$HOOK" \
    && ok "apply_all uses flock -w 60 and skips if the lock is busy" \
    || bad "apply_all missing flock -w 60 / skip"
grep -q '9>&-' "$HOOK" \
    && ok "child commands close fd 9 so they cannot inherit the apply lock" \
    || bad "child commands do not close fd 9"

# --- fixtures -----------------------------------------------------------------
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/sys/class/power_supply/ACAD" "$WORK/sys/class/power_supply/BAT1" \
         "$WORK/bin" "$WORK/config/liberalis" "$WORK/run" "$WORK/hotfix/hotfix-1.2.6.1"
printf 'Mains\n' >"$WORK/sys/class/power_supply/ACAD/type"
printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
printf 'Battery\n' >"$WORK/sys/class/power_supply/BAT1/type"
printf 'System\n' >"$WORK/sys/class/power_supply/BAT1/scope"
printf 'Discharging\n' >"$WORK/sys/class/power_supply/BAT1/status"
printf 'SWITCH_REFRESH=1\nPAUSE_BALOO=0\n' >"$WORK/config/liberalis/power-session.conf"

# Realistic kscreen-doctor -j: type 7 = Panel, mode names WxH@R, ids 1=120 2=60.
JSON_READY='{"outputs":[{"id":1,"name":"eDP-1","type":7,"connected":true,"enabled":true,"currentModeId":"1","preferredModes":["1","2"],"modes":[{"id":"1","name":"2880x1800@120","refreshRate":120.0,"size":{"width":2880,"height":1800}},{"id":"2","name":"2880x1800@60","refreshRate":60.0,"size":{"width":2880,"height":1800}}]}]}'
JSON_AT60='{"outputs":[{"id":1,"name":"eDP-1","type":7,"connected":true,"enabled":true,"currentModeId":"2","preferredModes":["1","2"],"modes":[{"id":"1","name":"2880x1800@120","refreshRate":120.0,"size":{"width":2880,"height":1800}},{"id":"2","name":"2880x1800@60","refreshRate":60.0,"size":{"width":2880,"height":1800}}]}]}'
JSON_EMPTY='{"outputs":[]}'
JSON_PLACEHOLDER='{"outputs":[{"id":0,"name":"Placeholder","type":0,"connected":false,"enabled":true,"currentModeId":"0","modes":[]}]}'
# L-2: a panel with no eDP/LVDS/DSI name, identified only by type 7.
JSON_PANEL_ONLY='{"outputs":[{"id":1,"name":"Unknown-1","type":7,"connected":true,"enabled":true,"currentModeId":"1","modes":[{"id":"1","name":"2880x1800@120","refreshRate":120.0,"size":{"width":2880,"height":1800}},{"id":"2","name":"2880x1800@60","refreshRate":60.0,"size":{"width":2880,"height":1800}}]}]}'
# IDs swapped vs today (mode 9 is 60 Hz) — M-1 must not assume index 2.
JSON_SWAPPED='{"outputs":[{"id":1,"name":"eDP-1","type":7,"connected":true,"enabled":true,"currentModeId":"3","modes":[{"id":"3","name":"2880x1800@120","refreshRate":120.0,"size":{"width":2880,"height":1800}},{"id":"9","name":"2880x1800@60","refreshRate":60.0,"size":{"width":2880,"height":1800}}]}]}'

write_doctor() {  # uses env: MOCK_STATE, MOCK_FAILS, MOCK_JSON_READY, MOCK_JSON_AFTER (optional), MOCK_STICKY
    cat >"$WORK/bin/kscreen-doctor" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
count=0
[ -f "$STATE/count" ] && count=$(cat "$STATE/count")
if [ "${1:-}" = "-j" ] || [ "${1:-}" = "--json" ]; then
    count=$((count + 1))
    printf '%s\n' "$count" >"$STATE/count"
    need=${MOCK_FAILS:-0}
    if [ "$count" -le "$need" ]; then
        if [ $((count % 2)) -eq 0 ]; then
            printf '%s\n' "${MOCK_JSON_EMPTY}"
        else
            printf '%s\n' "${MOCK_JSON_PLACEHOLDER}"
        fi
        exit 0
    fi
    # After a set, optionally report the post-set JSON (or stay at 120).
    if [ -f "$STATE/set.log" ] && [ -n "${MOCK_JSON_AFTER:-}" ]; then
        printf '%s\n' "${MOCK_JSON_AFTER}"
        exit 0
    fi
    printf '%s\n' "${MOCK_JSON_READY}"
    exit 0
fi
printf '%s\n' "$*" >>"$STATE/set.log"
if [ -n "${MOCK_SET_SLEEP:-}" ]; then
    sleep "$MOCK_SET_SLEEP"
fi
exit 0
MOCK
    chmod 755 "$WORK/bin/kscreen-doctor"
}

# gdbus mock: NameHasOwner / hideOsd / monitor (EOF immediately unless MOCK_GDBUS_HOLD)
write_gdbus() {
    cat >"$WORK/bin/gdbus" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/gdbus.log"
# NameHasOwner
for a in "$@"; do
    if [ "$a" = "NameHasOwner" ] || [ "$a" = "org.freedesktop.DBus.NameHasOwner" ]; then
        if [ "${MOCK_OSD_OWNED:-true}" = true ]; then
            printf '(true,)\n'
        else
            printf '(false,)\n'
        fi
        exit 0
    fi
    if [ "$a" = "org.kde.kscreen.osdService.hideOsd" ] || [ "$a" = "hideOsd" ]; then
        printf 'hideOsd\n' >>"$STATE/hide.log"
        printf '()\n'
        exit 0
    fi
done
# monitor: hold if requested, else exit (EOF) so M-2 can be tested
if [ "${1:-}" = "monitor" ]; then
    if [ "${MOCK_GDBUS_HOLD:-0}" = 1 ]; then
        sleep 30
    fi
    exit 0
fi
exit 0
MOCK
    chmod 755 "$WORK/bin/gdbus"
}

write_doctor
write_gdbus

run_once() {
    rm -f "$WORK/run/count" "$WORK/run/set.log" "$WORK/run/gdbus.log" "$WORK/run/hide.log" "$WORK/run/env.log"
    mkdir -p "$WORK/run"
    MOCK_STATE="$WORK/run" \
    MOCK_FAILS="${1:-0}" \
    MOCK_OSD_OWNED="${MOCK_OSD_OWNED:-true}" \
    MOCK_JSON_READY="${MOCK_JSON_READY:-$JSON_READY}" \
    MOCK_JSON_AFTER="${MOCK_JSON_AFTER:-}" \
    MOCK_JSON_EMPTY="$JSON_EMPTY" \
    MOCK_JSON_PLACEHOLDER="$JSON_PLACEHOLDER" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_REFRESH_WAIT_SEC="${LIBERALIS_REFRESH_WAIT_SEC:-8}" \
    LIBERALIS_REFRESH_RETRY_SEC="${LIBERALIS_REFRESH_RETRY_SEC:-1}" \
    LIBERALIS_KSCREEN_JSON_TIMEOUT=2 \
    LIBERALIS_RECHECK_SEC="${LIBERALIS_RECHECK_SEC:-0}" \
    "$HOOK" --once
}

# --- retry until the panel appears, then set 60 Hz by values (not index) ------
export MOCK_JSON_READY="$JSON_READY" MOCK_JSON_AFTER="$JSON_AT60"
out=$(run_once 3 2>&1) || true
echo "$out" | grep -q 'kscreen has no internal output yet; retrying' \
    && ok "retry is logged while the panel is missing" || bad "retry not logged: $out"
echo "$out" | grep -q 'internal panel visible after' \
    && ok "success after retry is logged" || bad "visible-after log missing: $out"
echo "$out" | grep -q 'on battery: screen mode set (2880x1800@60 (id 2))' \
    && ok "mode is logged as 2880x1800@60 (id 2)" || bad "log format: $out"
if [ -f "$WORK/run/set.log" ] && grep -q 'output.eDP-1.mode.2$' "$WORK/run/set.log" && ! grep -q '2880x1800@60' "$WORK/run/set.log"; then
    ok "kscreen-doctor was called with the snapshot id (mode.2), name only in the log"
else
    bad "set.log expected mode.2: $(cat "$WORK/run/set.log" 2>/dev/null || echo none)"
fi
# After set, re-read shows 60 Hz so no second set
sets=$(wc -l <"$WORK/run/set.log")
[ "$sets" -eq 1 ] && ok "no second set when the mode already stuck" || bad "set count=$sets (expected 1)"

# L-1: NameHasOwner true -> hideOsd called
if grep -q NameHasOwner "$WORK/run/gdbus.log" 2>/dev/null && [ -f "$WORK/run/hide.log" ]; then
    ok "hideOsd ran only after NameHasOwner (OSD was on the bus)"
else
    bad "NameHasOwner/hideOsd not recorded: $(cat "$WORK/run/gdbus.log" 2>/dev/null || true)"
fi

# L-1: NameHasOwner false -> no hideOsd
MOCK_OSD_OWNED=false
export MOCK_JSON_READY="$JSON_READY" MOCK_JSON_AFTER="$JSON_AT60"
out=$(run_once 0 2>&1) || true
if [ -f "$WORK/run/hide.log" ]; then
    bad "hideOsd was called even though NameHasOwner was false"
else
    ok "hideOsd skipped when the OSD service is not on the bus"
fi
unset MOCK_OSD_OWNED
MOCK_OSD_OWNED=true

# Already at 60: idempotent, no set (L-4)
export MOCK_JSON_READY="$JSON_AT60" MOCK_JSON_AFTER=""
out=$(run_once 0 2>&1) || true
if echo "$out" | grep -q 'screen mode set'; then
    bad "set ran even though the panel was already at 60 Hz: $out"
else
    ok "already at 60 Hz: no set (idempotent)"
fi
[ ! -f "$WORK/run/set.log" ] && ok "already at 60 Hz: kscreen-doctor set not called" \
    || bad "set.log exists when already correct"

# L-1: IDs swapped — must set mode.9 from this snapshot, not a name or mode.2
export MOCK_JSON_READY="$JSON_SWAPPED" MOCK_JSON_AFTER=""
out=$(run_once 0 2>&1) || true
echo "$out" | grep -q '2880x1800@60 (id 9)' \
    && ok "swapped IDs: logs 2880x1800@60 (id 9)" || bad "swapped IDs log: $out"
if [ -f "$WORK/run/set.log" ] && grep -q 'output.eDP-1.mode.9$' "$WORK/run/set.log" && ! grep -q 'mode.2$' "$WORK/run/set.log"; then
    ok "swapped IDs: set used snapshot id 9, not name or hardcoded mode.2"
else
    bad "swapped IDs set.log: $(cat "$WORK/run/set.log" 2>/dev/null || echo none)"
fi

# M-1 re-check: KWin reverts to 120 after the set -> one more set + log
export MOCK_JSON_READY="$JSON_READY" MOCK_JSON_AFTER="$JSON_READY"
out=$(run_once 0 2>&1) || true
echo "$out" | grep -q 'KWin changed the mode back after resume; set again' \
    && ok "KWin revert is logged and retried once" || bad "no KWin revert log: $out"
sets=$(wc -l <"$WORK/run/set.log")
[ "$sets" -eq 2 ] && ok "KWin revert causes exactly one extra set" || bad "set count=$sets (expected 2)"

# L-2: type 7 Panel with name Unknown-1 is still treated as internal
export MOCK_JSON_READY="$JSON_PANEL_ONLY" MOCK_JSON_AFTER=""
out=$(run_once 0 2>&1) || true
echo "$out" | grep -q '2880x1800@60 (id 2)' \
    && ok "type 7 Panel is used even when the name is not eDP*" || bad "Panel-only: $out"
if [ -f "$WORK/run/set.log" ] && grep -q 'output.Unknown-1.mode.2$' "$WORK/run/set.log"; then
    ok "Panel-only output was set by snapshot id (mode.2)"
else
    bad "Panel-only set.log: $(cat "$WORK/run/set.log" 2>/dev/null || echo none)"
fi

# Timeout skip
export MOCK_JSON_READY="$JSON_READY" MOCK_JSON_AFTER=""
LIBERALIS_REFRESH_WAIT_SEC=2
out=$(run_once 99 2>&1) || true
echo "$out" | grep -q 'refresh switch skipped' \
    && ok "timeout skip is logged when the panel never appears" || bad "skip not logged: $out"
[ ! -f "$WORK/run/set.log" ] && ok "no mode set when the panel never appears" \
    || bad "set was called although the panel never appeared"
LIBERALIS_REFRESH_WAIT_SEC=8

# LC_ALL not leaked into kscreen-doctor (also log from a wrapper)
# The doctor mock does not record env; wrap it.
cat >"$WORK/bin/kscreen-doctor-wrap" <<'W'
#!/bin/bash
printf 'LC_ALL=%s\n' "${LC_ALL-unset}" >>"${MOCK_STATE}/env.log"
exec kscreen-doctor.real "$@"
W
# Simpler: add env log to write_doctor? Re-write a tiny wrapper in PATH that the hook finds first...
# Hook calls kscreen-doctor; our mock already is kscreen-doctor. Append env log:
write_doctor
# patch mock to log LC_ALL
ed -s "$WORK/bin/kscreen-doctor" >/dev/null 2>&1 <<'ED' || true
ED
# prepend env log
{ echo '#!/bin/bash'; echo 'printf "LC_ALL=%s\n" "${LC_ALL-unset}" >>"${MOCK_STATE}/env.log"'; tail -n +2 "$WORK/bin/kscreen-doctor"; } >"$WORK/bin/kscreen-doctor.new"
mv "$WORK/bin/kscreen-doctor.new" "$WORK/bin/kscreen-doctor"
chmod 755 "$WORK/bin/kscreen-doctor"
export MOCK_JSON_READY="$JSON_READY" MOCK_JSON_AFTER="$JSON_AT60"
out=$(run_once 0 2>&1) || true
if grep -q 'LC_ALL=C$' "$WORK/run/env.log" 2>/dev/null; then
    bad "kscreen-doctor child saw LC_ALL=C ($(cat "$WORK/run/env.log"))"
else
    ok "kscreen-doctor child did not inherit LC_ALL=C"
fi

# M-2: watch mode, gdbus monitor exits immediately -> hook exits non-zero
write_gdbus
write_doctor
export MOCK_JSON_READY="$JSON_AT60" MOCK_JSON_AFTER="" MOCK_GDBUS_HOLD=0
rm -rf "$WORK/run"/*
mkdir -p "$WORK/run"
set +e
timeout 8 env \
    MOCK_STATE="$WORK/run" \
    MOCK_FAILS=0 \
    MOCK_OSD_OWNED=true \
    MOCK_GDBUS_HOLD=0 \
    MOCK_JSON_READY="$JSON_AT60" \
    MOCK_JSON_AFTER="" \
    MOCK_JSON_EMPTY="$JSON_EMPTY" \
    MOCK_JSON_PLACEHOLDER="$JSON_PLACEHOLDER" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_REFRESH_WAIT_SEC=8 \
    LIBERALIS_REFRESH_RETRY_SEC=1 \
    LIBERALIS_KSCREEN_JSON_TIMEOUT=2 \
    LIBERALIS_RECHECK_SEC=0 \
    "$HOOK" >"$WORK/run/watch.out" 2>&1
rc=$?
set -e
if [ "$rc" -eq 0 ]; then
    bad "watch mode exited 0 after the monitor died (should be non-zero)"
elif [ "$rc" -eq 124 ]; then
    bad "watch mode hung after the monitor died: $(cat "$WORK/run/watch.out")"
else
    ok "watch mode exits non-zero when a monitor pipeline dies (rc=$rc)"
fi
grep -q 'monitor pipeline ended\|session monitor ended' "$WORK/run/watch.out" \
    && ok "monitor death is logged" || bad "monitor death not logged: $(cat "$WORK/run/watch.out")"

# H-1: UPower watcher keeps the FIFO open; a burst of lines during a slow
# apply_all must not kill gdbus, and a later 4th line must still be handled.
write_doctor
cat >"$WORK/bin/gdbus" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/gdbus.log"
for a in "$@"; do
    if [ "$a" = "NameHasOwner" ] || [ "$a" = "org.freedesktop.DBus.NameHasOwner" ]; then
        printf '(false,)\n'
        exit 0
    fi
done
if [ "${1:-}" = "monitor" ]; then
    case "$*" in
        *UPower*)
            if [ -n "${MOCK_GDBUS_FEED:-}" ] && [ -f "$MOCK_GDBUS_FEED" ]; then
                # Follow a regular file so the test can append without a FIFO deadlock.
                python3 -c '
import sys, time
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    while True:
        line = f.readline()
        if line:
            sys.stdout.write(line)
            sys.stdout.flush()
        else:
            time.sleep(0.05)
' "$MOCK_GDBUS_FEED"
            fi
            sleep 60
            exit 0
            ;;
        *)
            sleep 60
            exit 0
            ;;
    esac
fi
exit 0
MOCK
chmod 755 "$WORK/bin/gdbus"
rm -rf "$WORK/run"
mkdir -p "$WORK/run"
FEED="$WORK/run/gdbus.feed"
: >"$FEED"
# Start already at 60 Hz on battery so the initial apply_all is a no-op.
set +e
timeout 25 env \
    MOCK_STATE="$WORK/run" \
    MOCK_FAILS=0 \
    MOCK_OSD_OWNED=false \
    MOCK_SET_SLEEP=2 \
    MOCK_GDBUS_FEED="$FEED" \
    MOCK_JSON_READY="$JSON_AT60" \
    MOCK_JSON_AFTER="$JSON_READY" \
    MOCK_JSON_EMPTY="$JSON_EMPTY" \
    MOCK_JSON_PLACEHOLDER="$JSON_PLACEHOLDER" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_REFRESH_WAIT_SEC=8 \
    LIBERALIS_REFRESH_RETRY_SEC=1 \
    LIBERALIS_KSCREEN_JSON_TIMEOUT=2 \
    LIBERALIS_RECHECK_SEC=0 \
    "$HOOK" >"$WORK/run/h1.out" 2>&1 &
h1pid=$!
# Wait until the UPower FIFO is open (watcher is in its read loop).
h1ready=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if [ -p "$WORK/run/liberalis-power/upower.fifo" ] && [ -f "$WORK/run/liberalis-power/monitor.pids" ]; then
        sleep 0.3
        h1ready=1
        break
    fi
    sleep 0.2
done
if [ "$h1ready" -ne 1 ]; then
    bad "H-1: watcher never opened upower.fifo: $(cat "$WORK/run/h1.out" 2>/dev/null)"
    kill "$h1pid" 2>/dev/null || true
    wait "$h1pid" 2>/dev/null || true
else
    # First line of a burst should start a slow apply_all (AC, 2 s set).
    printf '1\n' >"$WORK/sys/class/power_supply/ACAD/online"
    printf 'PropertiesChanged 1\nPropertiesChanged 2\nPropertiesChanged 3\n' >>"$FEED"
    # Wait for the slow first set (120 Hz on AC).
    h1first=0
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if [ -f "$WORK/run/set.log" ] && grep -q 'output.eDP-1.mode.1$' "$WORK/run/set.log"; then
            h1first=1
            break
        fi
        sleep 0.4
    done
    if [ "$h1first" -ne 1 ]; then
        bad "H-1: first burst did not trigger a set: out=$(cat "$WORK/run/h1.out" 2>/dev/null) set=$(cat "$WORK/run/set.log" 2>/dev/null || echo none)"
    else
        ok "H-1: first of three burst lines started apply_all"
        # 4th line after the slow apply: back on battery, must still be handled.
        printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
        printf 'PropertiesChanged 4\n' >>"$FEED"
        h1fourth=0
        for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
            if [ -f "$WORK/run/set.log" ] && grep -q 'output.eDP-1.mode.2$' "$WORK/run/set.log"; then
                h1fourth=1
                break
            fi
            sleep 0.4
        done
        if [ "$h1fourth" -eq 1 ]; then
            ok "H-1: watcher survived the burst and reacted to a 4th line"
        else
            bad "H-1: 4th line was not handled (gdbus may have died): out=$(cat "$WORK/run/h1.out" 2>/dev/null) set=$(cat "$WORK/run/set.log" 2>/dev/null || echo none)"
        fi
    fi
    if kill -0 "$h1pid" 2>/dev/null; then
        ok "H-1: hook is still running after the 4th line"
    else
        wait "$h1pid" 2>/dev/null
        bad "H-1: hook exited early (rc=$?): $(cat "$WORK/run/h1.out" 2>/dev/null)"
    fi
    kill "$h1pid" 2>/dev/null || true
    wait "$h1pid" 2>/dev/null || true
fi
# Restore battery sysfs for the status tests.
printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
set -e

# liberalis-power status hotfixes line (binary unchanged from 1.2.6.1)
if [ -f "$POWER" ]; then
    printf '1.2.6.1-60hz-resume\n' >"$WORK/hotfix/hotfix-1.2.6.1/applied"
    set +e
    hf_out=$(
        LIBERALIS_POWER_LIB="$LIB" \
        LIBERALIS_POWER_SYSFS="$WORK/sys" \
        LIBERALIS_HOTFIX_ROOT="$WORK/hotfix" \
        XDG_CONFIG_HOME="$WORK/config" \
        "$POWER" status 2>/dev/null
    )
    set -e
    echo "$hf_out" | grep -q 'hotfixes.*1.2.6.1-60hz-resume' \
        && ok "liberalis-power status prints hotfixes=1.2.6.1-60hz-resume" \
        || bad "status hotfix line missing: $hf_out"
    mkdir -p "$WORK/hotfix/hotfix-1.2.6.2"
    printf '1.2.6.2-brightness-resync\n' >"$WORK/hotfix/hotfix-1.2.6.2/applied"
    set +e
    hf_both=$(
        LIBERALIS_POWER_LIB="$LIB" \
        LIBERALIS_POWER_SYSFS="$WORK/sys" \
        LIBERALIS_HOTFIX_ROOT="$WORK/hotfix" \
        XDG_CONFIG_HOME="$WORK/config" \
        "$POWER" status 2>/dev/null
    )
    set -e
    echo "$hf_both" | grep -q '1.2.6.1-60hz-resume' && echo "$hf_both" | grep -q '1.2.6.2-brightness-resync' \
        && ok "liberalis-power status lists both 1.2.6.1 and 1.2.6.2 stamps" \
        || bad "status both-stamps missing: $hf_both"
    hf_none=$(
        LIBERALIS_POWER_LIB="$LIB" \
        LIBERALIS_POWER_SYSFS="$WORK/sys" \
        LIBERALIS_HOTFIX_ROOT="$WORK/empty-hotfix" \
        LIBERALIS_INCLUDED_HOTFIXES="$WORK/no-included-hotfixes" \
        XDG_CONFIG_HOME="$WORK/config" \
        "$POWER" status 2>/dev/null
    )
    echo "$hf_none" | grep -q 'hotfixes.*none' \
        && ok "liberalis-power status prints hotfixes none when no stamp" \
        || bad "status none missing: $hf_none"
    hf_inc=$(
        LIBERALIS_POWER_LIB="$LIB" \
        LIBERALIS_POWER_SYSFS="$WORK/sys" \
        LIBERALIS_HOTFIX_ROOT="$WORK/empty-hotfix" \
        LIBERALIS_INCLUDED_HOTFIXES="$HERE/branding/rootfs/usr/lib/liberalis/included-hotfixes" \
        XDG_CONFIG_HOME="$WORK/config" \
        "$POWER" status 2>/dev/null
    )
    echo "$hf_inc" | grep -q '1.2.6.1' && echo "$hf_inc" | grep -q '1.2.6.4' \
        && ok "liberalis-power status lists image included-hotfixes" \
        || bad "status included-hotfixes missing: $hf_inc"
    mkdir -p "$WORK/hotfix/hotfix-1.2.6.3"
    printf '1.2.6.3-shutdown-persist\n' >"$WORK/hotfix/hotfix-1.2.6.3/applied"
    hf_dup=$(
        LIBERALIS_POWER_LIB="$LIB" \
        LIBERALIS_POWER_SYSFS="$WORK/sys" \
        LIBERALIS_HOTFIX_ROOT="$WORK/hotfix" \
        LIBERALIS_INCLUDED_HOTFIXES="$HERE/branding/rootfs/usr/lib/liberalis/included-hotfixes" \
        XDG_CONFIG_HOME="$WORK/config" \
        "$POWER" status 2>/dev/null
    )
    echo "$hf_dup" | grep -q '1.2.6.3-shutdown-persist' \
        && bad "status duplicated 1.2.6.3 stamp beside image entry: $hf_dup" \
        || { echo "$hf_dup" | grep -q '1.2.6.3' \
            && ok "liberalis-power status dedupes hotfix stamps by version prefix" \
            || bad "status missing 1.2.6.3 after dedupe: $hf_dup"; }
else
    ok "liberalis-power not in this packet (unchanged from 1.2.6.1; status checks skipped)"
fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
