#!/bin/bash
# test-brightness-resync.sh: offline tests for hotfix 1.2.6.2-brightness-resync
# (pass 4: HDR skip, extra-trigger switch, powerdevilrc window). No hardware,
# no root, no network. Mocks busctl, systemctl, gdbus, and sysfs backlight.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
HOOK="$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-session"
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
HOOK1261=/nonexistent/liberalis-v1.2.6.1-hook
[ -f "$HOOK" ] || { echo "missing $HOOK" >&2; exit 1; }
[ -f "$LIB" ] || { echo "missing liberalis-power-lib.sh (set LIBERALIS_POWER_LIB)" >&2; exit 1; }

PASS=0
FAIL=0
ok() { printf '  ok  %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

# --- static checks ------------------------------------------------------------
grep -q '1.2.6.2-brightness-resync' "$HOOK" \
    && ok "hook comments mention stamp 1.2.6.2-brightness-resync" \
    || bad "hook missing 1.2.6.2 stamp comment"
grep -q 'plasma-powerdevil.service' "$HOOK" && grep -q 'systemctl --user restart' "$HOOK" \
    && ok "hook restarts plasma-powerdevil.service" \
    || bad "hook missing powerdevil restart"
if grep -q 'SetBrightnessWithContext\|kde_nudge_set\|SetBrightness iu' "$HOOK"; then
    bad "hook still contains the pass-2 re-push/nudge"
else
    ok "pass-2 re-push/nudge has been removed"
fi
if grep -v '^#' "$HOOK" | grep -q 'GetSessionIdleTime'; then
    bad "hook still calls GetSessionIdleTime (unsupported on this Wayland session)"
else
    ok "hook does not call GetSessionIdleTime"
fi
grep -q 'org.freedesktop.ScreenSaver' "$HOOK" && grep -q 'ActiveChanged' "$HOOK" && grep -q 'GetActive' "$HOOK" \
    && ok "H-1: hook uses org.freedesktop.ScreenSaver GetActive / ActiveChanged" \
    || bad "H-1: ScreenSaver path missing"
if grep -n 'gdbus monitor' "$HOOK" | grep -q 'session/auto'; then
    bad "H-1: a gdbus monitor still targets session/auto"
else
    ok "H-1: no gdbus monitor targets session/auto"
fi
grep -q 'flock -w 10 9' "$HOOK" \
    && ok "L-1: brightness_resync takes the apply lock (flock -w 10)" \
    || bad "L-1: brightness_resync does not flock -w 10"
if awk '/if \[ "\$\{1:-\}" = "--brightness-resync" \]/,/^fi$/' "$HOOK" | grep -q mark_nvidia_seen; then
    bad "L-2: --brightness-resync still calls mark_nvidia_seen"
else
    ok "L-2: --brightness-resync does not touch NVIDIA_SEEN"
fi
grep -q 'brightness_resync startup' "$HOOK" \
    && ok "L-3: hook start runs brightness_resync startup when nvidia_* is present" \
    || bad "L-3: missing startup resync"
grep -q 'mark_brightness_window' "$HOOK" && grep -q 'BRIGHTNESS_ACTION_WINDOW_SEC' "$HOOK" \
    && ok "action is limited to a post-event window" \
    || bad "missing post-event window"
grep -q 'mismatch_persists' "$HOOK" && grep -q 'BRIGHTNESS_PERSIST_SEC' "$HOOK" \
    && ok "mismatch must persist across two reads" \
    || bad "missing persistence check"
grep -q 'rate_allow_restart' "$HOOK" && grep -q 'POWERDEVIL_RESTART_MIN_SEC' "$HOOK" \
    && ok "restarts are rate-limited" \
    || bad "missing rate limit"
if grep -E '>\s*"?(\$\{?[A-Za-z0-9_]*\}?/)?sys/class/backlight|tee .*/sys/class/backlight' "$HOOK" \
    | grep -v '^#' >/dev/null; then
    bad "hook appears to write sysfs backlight"
else
    ok "hook does not write /sys/class/backlight"
fi
grep -q '9>&-' "$HOOK" \
    && ok "bus/child commands close fd 9" \
    || bad "fd 9 is not closed for children"
grep -q 'timeout "$BRIGHTNESS_BUS_TIMEOUT"' "$HOOK" && grep -q 'timeout "$POWERDEVIL_RESTART_TIMEOUT"' "$HOOK" \
    && ok "busctl and systemctl restart use bounded timeouts" \
    || bad "missing bounded timeouts"
grep -q 'apply lock busy; skipping' "$HOOK" && grep -A2 'apply lock busy; skipping' "$HOOK" | grep -q 'return 1' \
    && ok "L-1: apply_all returns 1 on lock-busy skip" \
    || bad "L-1: apply_all does not return 1 on lock-busy"
grep -A8 'if apply_all' "$HOOK" | grep -q 'LAST=' \
    && ok "L-1: LAST is updated only when apply_all succeeds" \
    || bad "L-1: LAST update is not gated on apply_all"
if grep -A6 'gdbus not found; logind monitor unavailable' "$HOOK" | grep -q 'sleep infinity'; then
    ok "L-2: missing gdbus logs once and sleep infinity"
else
    bad "L-2: missing gdbus still returns instead of sleep infinity"
fi
if awk '/current_mismatch\(\)/,/^}/' "$HOOK" | grep -q 'tuple=$(read_brightness_tuple) || return 1'; then
    ok "L-1: current_mismatch uses tuple=\$(read_brightness_tuple) || return 1"
else
    bad "L-1: current_mismatch still uses set -- \$(read_brightness_tuple) || return 1"
fi
grep -q 'brightness check skipped (HDR / software brightness)' "$HOOK" \
    && grep -q 'kscreen_skip_software_brightness' "$HOOK" \
    && grep -q 'kscreen_get_json' "$HOOK" \
    && ok "M-2: hook skips when kscreen-doctor -j reports HDR / software brightness" \
    || bad "M-2: HDR / software-brightness skip missing"
grep -q 'BRIGHTNESS_EXTRA_TRIGGERS' "$HOOK" \
    && grep -q 'extra_triggers_on' "$HOOK" \
    && grep -q 'default OFF' "$HOOK" \
    && ok "L-2: AC and dgpu-return triggers are behind BRIGHTNESS_EXTRA_TRIGGERS (default off)" \
    || bad "L-2: extra-trigger switch missing or not default-off"
grep -q 'powerdevilrc' "$HOOK" && grep -q 'DimDisplayWhenIdle' "$HOOK" \
    && grep -q 'DimDisplayIdleTimeoutSec' "$HOOK" && grep -q 'dim_window_from' "$HOOK" \
    && ok "L-3: action window is derived from powerdevilrc DimDisplay idle timeout" \
    || bad "L-3: powerdevilrc window logic missing"

# --- fixtures -----------------------------------------------------------------
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/config/liberalis" "$WORK/run" \
         "$WORK/sys/class/power_supply/ACAD" "$WORK/sys/class/power_supply/BAT1" \
         "$WORK/sys/devices/pci0000:00/0000:00:08.1/drm/card1/card1-eDP-1" \
         "$WORK/sys/class/backlight/amdgpu_bl1"
printf 'Mains\n' >"$WORK/sys/class/power_supply/ACAD/type"
printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
printf 'Battery\n' >"$WORK/sys/class/power_supply/BAT1/type"
printf 'System\n' >"$WORK/sys/class/power_supply/BAT1/scope"
printf 'Discharging\n' >"$WORK/sys/class/power_supply/BAT1/status"
printf 'SWITCH_REFRESH=0\nPAUSE_BALOO=0\n' >"$WORK/config/liberalis/power-session.conf"
ln -sfn "$WORK/sys/devices/pci0000:00/0000:00:08.1/drm/card1/card1-eDP-1" \
    "$WORK/sys/class/backlight/amdgpu_bl1/device"
printf 'enabled\n' >"$WORK/sys/devices/pci0000:00/0000:00:08.1/drm/card1/card1-eDP-1/enabled"
printf 'raw\n' >"$WORK/sys/class/backlight/amdgpu_bl1/type"
printf '400000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/max_brightness"
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
cat >"$WORK/bin/kscreen-doctor" <<'MOCK'
#!/bin/bash
exit 0
MOCK
chmod 755 "$WORK/bin/kscreen-doctor"

write_busctl() {
    cat >"$WORK/bin/busctl" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/busctl.log"
if [ "${MOCK_BUSCTL_HANG:-0}" = 1 ]; then
    sleep 30
    exit 0
fi
if [ "${1:-}" = "--user" ]; then
    shift
fi
cmd=${1:-}
if [ "$cmd" = "get-property" ]; then
    dest=$2
    obj=$3
    member=$5
    case "$dest $member" in
        "org.freedesktop.login1 LockedHint")
            if [ "${MOCK_LOCKED:-false}" = true ]; then printf 'b true\n'; else printf 'b false\n'; fi
            exit 0
            ;;
        "org.kde.ScreenBrightness DisplaysDBusNames")
            printf '%s\n' "${MOCK_DISPLAYS:-as 1 \"display4\"}"
            exit 0
            ;;
        "org.kde.ScreenBrightness IsInternal")
            name=${obj##*/}
            case " ${MOCK_INTERNAL:-display4} " in
                *" $name "*) printf 'b true\n' ;;
                *) printf 'b false\n' ;;
            esac
            exit 0
            ;;
        "org.kde.ScreenBrightness Brightness")
            printf 'i %s\n' "${MOCK_KDE_BRIGHTNESS:-5500}"
            exit 0
            ;;
        "org.kde.ScreenBrightness MaxBrightness")
            printf 'i %s\n' "${MOCK_KDE_MAX:-10000}"
            exit 0
            ;;
    esac
    exit 1
fi
if [ "$cmd" = "call" ]; then
    member=$5
    if [ "$member" = "GetActive" ]; then
        [ "${MOCK_NO_SCREENSAVER:-0}" = 1 ] && exit 1
        if [ "${MOCK_LOCKED:-false}" = true ]; then printf 'b true\n'; else printf 'b false\n'; fi
        exit 0
    fi
    if [ "$member" = "GetSession" ]; then
        printf 'o "/org/freedesktop/login1/session/_32"\n'
        exit 0
    fi
    exit 1
fi
exit 0
MOCK
    chmod 755 "$WORK/bin/busctl"
}

write_systemctl() {
    cat >"$WORK/bin/systemctl" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/systemctl.log"
if [ "${1:-}" = "--user" ] && [ "${2:-}" = "restart" ] && [ "${3:-}" = "plasma-powerdevil.service" ]; then
    printf 'restart plasma-powerdevil.service\n' >>"$STATE/restart.log"
    if [ "${MOCK_SYSTEMCTL_RC:-0}" != 0 ]; then
        exit "${MOCK_SYSTEMCTL_RC}"
    fi
    # Simulate the proven fix: after restart the panel matches KDE.
    panel="${MOCK_PANEL:-}"
    if [ -n "$panel" ] && [ -n "${MOCK_PANEL_MAX:-}" ]; then
        kmax=${MOCK_KDE_MAX:-10000}
        val=${MOCK_KDE_BRIGHTNESS:-5500}
        expected=$(( (val * MOCK_PANEL_MAX + kmax / 2) / kmax ))
        printf '%s\n' "$expected" >"$panel/brightness"
    fi
    exit 0
fi
exit 0
MOCK
    chmod 755 "$WORK/bin/systemctl"
}

write_loginctl() {
    cat >"$WORK/bin/loginctl" <<'MOCK'
#!/bin/bash
printf '%s\n' "$*" >>"${MOCK_STATE:?}/loginctl.log"
if [ "${1:-}" = "show-user" ]; then
    printf '%s\n' "${MOCK_LOGIN_DISPLAY:-3}"
    exit 0
fi
exit 0
MOCK
    chmod 755 "$WORK/bin/loginctl"
}

write_gdbus() {
    cat >"$WORK/bin/gdbus" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/gdbus.log"
if [ "${1:-}" = "monitor" ]; then
    case "$*" in
        *ScreenSaver*|*session/_32*|*session/auto*)
            if [ -n "${MOCK_SESSION_FEED:-}" ] && [ -f "$MOCK_SESSION_FEED" ]; then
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
' "$MOCK_SESSION_FEED"
            fi
            sleep 60
            exit 0
            ;;
        *UPower*)
            if [ -n "${MOCK_UPOWER_FEED:-}" ] && [ -f "$MOCK_UPOWER_FEED" ]; then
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
' "$MOCK_UPOWER_FEED"
            fi
            sleep 60
            exit 0
            ;;
        *login1*)
            sleep 60
            exit 0
            ;;
    esac
    sleep 60
    exit 0
fi
exit 0
MOCK
    chmod 755 "$WORK/bin/gdbus"
}

write_busctl
write_systemctl
write_loginctl
write_gdbus

common_env() {
    # Usage: common_env cmd [args]
    MOCK_STATE="$WORK/run" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_BRIGHTNESS_BUS_TIMEOUT="${LIBERALIS_BRIGHTNESS_BUS_TIMEOUT:-3}" \
    LIBERALIS_BRIGHTNESS_PERSIST_SEC="${LIBERALIS_BRIGHTNESS_PERSIST_SEC:-0}" \
    LIBERALIS_POWERDEVIL_RESTART_WAIT_SEC="${LIBERALIS_POWERDEVIL_RESTART_WAIT_SEC:-0}" \
    LIBERALIS_POWERDEVIL_RESTART_TIMEOUT="${LIBERALIS_POWERDEVIL_RESTART_TIMEOUT:-3}" \
    LIBERALIS_POWERDEVIL_RESTART_MIN_SEC="${LIBERALIS_POWERDEVIL_RESTART_MIN_SEC:-0}" \
    LIBERALIS_POWERDEVIL_RESTART_MAX_HOUR="${LIBERALIS_POWERDEVIL_RESTART_MAX_HOUR:-3}" \
    LIBERALIS_SESSION_LOCKED="${LIBERALIS_SESSION_LOCKED:-}" \
    MOCK_LOCKED="${MOCK_LOCKED:-false}" \
    MOCK_KDE_BRIGHTNESS="${MOCK_KDE_BRIGHTNESS:-5500}" \
    MOCK_KDE_MAX="${MOCK_KDE_MAX:-10000}" \
    MOCK_DISPLAYS="${MOCK_DISPLAYS:-as 1 \"display4\"}" \
    MOCK_INTERNAL="${MOCK_INTERNAL:-display4}" \
    MOCK_PANEL="$WORK/sys/class/backlight/amdgpu_bl1" \
    MOCK_PANEL_MAX="${MOCK_PANEL_MAX:-400000}" \
    MOCK_SYSTEMCTL_RC="${MOCK_SYSTEMCTL_RC:-0}" \
    MOCK_NO_SCREENSAVER="${MOCK_NO_SCREENSAVER:-0}" \
    MOCK_BUSCTL_HANG="${MOCK_BUSCTL_HANG:-0}" \
    MOCK_SESSION_FEED="${MOCK_SESSION_FEED:-}" \
    MOCK_UPOWER_FEED="${MOCK_UPOWER_FEED:-}" \
    MOCK_LOGIN_DISPLAY="${MOCK_LOGIN_DISPLAY:-3}" \
    "$@"
}

run_resync() {
    mkdir -p "$WORK/run"
    rm -f "$WORK/run/busctl.log" "$WORK/run/systemctl.log"
    # restart.log is append-only across a rate-limit series; tests clear it themselves.
    common_env "$HOOK" --brightness-resync "${1:-resync}"
}

# --- matching -> no restart ---------------------------------------------------
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=5500 LIBERALIS_SESSION_LOCKED=no
out=$(run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "matching: powerdevil was restarted: $(cat "$WORK/run/restart.log") out=$out"
else
    ok "matching: no restart when panel already matches KDE (5500 -> 220000)"
fi
echo "$out" | grep -q 'powerdevil restarted' \
    && bad "matching: unexpected restart log: $out" \
    || ok "matching: silent no-op (no restart log)"

# Live near-equality (120001 vs expected 120000) is not "too dim"
printf '120001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=3000
out=$(run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "near-match 120001 vs 120000 triggered a restart: $(cat "$WORK/run/restart.log")"
else
    ok "near-match (120001 vs expected 120000) is not below the band; no restart"
fi

# --- live 30% cap: KDE 6000, panel 72001 (expected 240000) --------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000 LIBERALIS_SESSION_LOCKED=no
rm -f "$WORK/run/liberalis-power/powerdevil-restarts"
out=$(run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ] && grep -q 'restart plasma-powerdevil.service' "$WORK/run/restart.log"; then
    ok "mismatch (KDE 6000, panel 72001/400000): one powerdevil restart"
else
    bad "mismatch: no restart: $out set=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
fi
echo "$out" | grep -q 'resume: powerdevil restarted: brightness fixed (KDE 60%, panel 240000/400000)' \
    && ok "mismatch: log shows brightness fixed after restart (KDE 60%, 240000/400000)" \
    || bad "mismatch: fix log missing or wrong: $out"
cur=$(tr -d '\n' <"$WORK/sys/class/backlight/amdgpu_bl1/brightness")
[ "$cur" = 240000 ] && ok "mismatch: mock restart wrote the expected panel value 240000" \
    || bad "mismatch: panel after restart is $cur"
n=$(wc -l <"$WORK/run/restart.log" 2>/dev/null || echo 0)
[ "${n:-0}" -eq 1 ] && ok "mismatch: exactly one restart (no loop)" \
    || bad "mismatch: restart count $n"

# --- persistence: first dim, second match -> no restart -----------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
# After the first read, flip the panel to the expected value so the second read matches.
(
    sleep 0.15
    printf '240000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
) &
out=$(LIBERALIS_BRIGHTNESS_PERSIST_SEC=1 run_resync resume 2>&1) || true
wait || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "persistence: restarted even though the second read matched: $out"
else
    ok "persistence: no restart when the mismatch does not survive the second read"
fi

# --- rate limit: min interval -------------------------------------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/liberalis-power/powerdevil-restarts" "$WORK/run/restart.log"
out1=$(LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=120 run_resync resume 2>&1) || true
# Reset the panel to the dim value; the first restart wrote 240000.
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
out2=$(LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=120 run_resync resume 2>&1) || true
n=$(wc -l <"$WORK/run/restart.log" 2>/dev/null || echo 0)
if [ "${n:-0}" -eq 1 ] && echo "$out2" | grep -q 'powerdevil restart skipped (rate limited)'; then
    ok "rate limit: a second restart inside 120 s is skipped and logged"
else
    bad "rate limit min-interval: n=$n out2=$out2 out1=$out1"
fi

# --- rate limit: max 3 per hour (min interval 0) ------------------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/liberalis-power/powerdevil-restarts" "$WORK/run/restart.log"
for i in 1 2 3 4; do
    printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
    out=$(LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=0 LIBERALIS_POWERDEVIL_RESTART_MAX_HOUR=3 run_resync resume 2>&1) || true
    eval "out$i=\$out"
done
n=$(wc -l <"$WORK/run/restart.log" 2>/dev/null || echo 0)
if [ "${n:-0}" -eq 3 ] && echo "$out4" | grep -q 'powerdevil restart skipped (rate limited)'; then
    ok "rate limit: a 4th restart in the same hour is skipped"
else
    bad "rate limit max-hour: n=$n out4=$out4"
fi

# --- restart failure is logged, not looped ------------------------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000 MOCK_SYSTEMCTL_RC=1
rm -f "$WORK/run/liberalis-power/powerdevil-restarts" "$WORK/run/restart.log"
out=$(LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=0 run_resync resume 2>&1) || true
n=$(wc -l <"$WORK/run/restart.log" 2>/dev/null || echo 0)
if [ "${n:-0}" -eq 1 ] && echo "$out" | grep -q 'resume: powerdevil restart failed'; then
    ok "restart failure is logged once and not retried in a loop"
else
    bad "restart failure: n=$n out=$out"
fi
export MOCK_SYSTEMCTL_RC=0

# --- outside the post-event window --------------------------------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
# --brightness-resync marks the window itself, so stamp an old time *after*
# that by calling the hook with ACTION_WINDOW_SEC=0 (already expired).
out=$(LIBERALIS_BRIGHTNESS_ACTION_WINDOW_SEC=0 run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "outside window: restarted: $out"
else
    echo "$out" | grep -q 'outside post-event window' \
        && ok "outside window: check is skipped and logged, no restart" \
        || bad "outside window: skip log missing: $out"
fi
export LIBERALIS_BRIGHTNESS_ACTION_WINDOW_SEC=90

# --- KDE 0: never act ---------------------------------------------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=0
rm -f "$WORK/run/restart.log"
out=$(run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "KDE 0: restarted: $(cat "$WORK/run/restart.log")"
else
    ok "KDE 0: no restart (and we never set a brightness of 0)"
fi
export MOCK_KDE_BRIGHTNESS=6000

# --- missing busctl -----------------------------------------------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
mkdir -p "$WORK/coreutils"
for c in date tr timeout sleep mkdir mv cat rm wc flock head awk grep sed          mkfifo id ln dirname basename cut mktemp python3 bash true false; do
    src=$(command -v "$c" 2>/dev/null) || continue
    [ -e "$WORK/coreutils/$c" ] || ln -sf "$src" "$WORK/coreutils/$c"
done
rm -f "$WORK/bin/busctl"
out=$(
    MOCK_STATE="$WORK/run" \
    PATH="$WORK/bin:$WORK/coreutils" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_SESSION_LOCKED=no \
    LIBERALIS_BRIGHTNESS_PERSIST_SEC=0 \
    "$HOOK" --brightness-resync resume 2>&1
) || true
write_busctl
echo "$out" | grep -q 'busctl not found' \
    && ok "missing busctl: skipped and logged (no busctl in PATH)" \
    || bad "missing busctl after hiding it: $out"

# --- hung busctl is bounded ---------------------------------------------------
export MOCK_BUSCTL_HANG=1 LIBERALIS_SESSION_LOCKED= LIBERALIS_BRIGHTNESS_BUS_TIMEOUT=1
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
start=$(date +%s)
out=$(run_resync resume 2>&1) || true
end=$(date +%s)
export MOCK_BUSCTL_HANG=0 LIBERALIS_SESSION_LOCKED=no
elapsed=$((end - start))
if [ "$elapsed" -lt 10 ]; then
    ok "hung busctl is bounded by timeout (elapsed ${elapsed}s)"
else
    bad "hung busctl was not bounded (elapsed ${elapsed}s): $out"
fi

# --- nvidia_0 appearance (rising edge) ----------------------------------------
rm -rf "$WORK/sys/class/backlight/nvidia_0"
rm -f "$WORK/run/liberalis-power/nvidia-seen" "$WORK/run/restart.log"
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=5500
run_poll() {
    rm -f "$WORK/run/restart.log"
    common_env "$HOOK" --poll-nvidia-once
}
out=$(run_poll 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "nvidia poll with no nvidia_* still restarted: $out"
else
    ok "nvidia poll: no trigger when nvidia_* is absent"
fi

mkdir -p "$WORK/sys/class/backlight/nvidia_0"
printf 'raw\n' >"$WORK/sys/class/backlight/nvidia_0/type"
printf '100\n' >"$WORK/sys/class/backlight/nvidia_0/max_brightness"
printf '100\n' >"$WORK/sys/class/backlight/nvidia_0/brightness"
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=5500
out=$(run_poll 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "nvidia appear (matching panel) restarted: $(cat "$WORK/run/restart.log")"
else
    ok "nvidia appear (matching panel): rising edge runs the check, which no-ops"
fi
[ -f "$WORK/run/liberalis-power/nvidia-seen" ] \
    && ok "nvidia appear: nvidia-seen flag is set" \
    || bad "nvidia appear: nvidia-seen flag missing"

printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
out=$(run_poll 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "nvidia still present re-triggered a restart: $(cat "$WORK/run/restart.log")"
else
    ok "nvidia poll: no second trigger while nvidia_* stays present"
fi

rm -rf "$WORK/sys/class/backlight/nvidia_0"
out=$(run_poll 2>&1) || true
ok_disappear=1
[ -f "$WORK/run/restart.log" ] && ok_disappear=0
[ -f "$WORK/run/liberalis-power/nvidia-seen" ] && ok_disappear=0
if [ "$ok_disappear" -eq 1 ]; then
    ok "nvidia removal: no restart, nvidia-seen flag cleared"
else
    bad "nvidia removal: restart=$(cat "$WORK/run/restart.log" 2>/dev/null) seen=$(ls "$WORK/run/liberalis-power/nvidia-seen" 2>/dev/null)"
fi

mkdir -p "$WORK/sys/class/backlight/nvidia_0"
printf 'raw\n' >"$WORK/sys/class/backlight/nvidia_0/type"
printf '100\n' >"$WORK/sys/class/backlight/nvidia_0/max_brightness"
printf '100\n' >"$WORK/sys/class/backlight/nvidia_0/brightness"
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/liberalis-power/powerdevil-restarts" "$WORK/run/restart.log"
out=$(run_poll 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "L-2 default: nvidia reappear restarted with extra triggers off: $out"
else
    ok "L-2 default: nvidia reappear does not restart (extra triggers off)"
fi
[ -f "$WORK/run/liberalis-power/nvidia-seen" ] \
    && ok "L-2 default: nvidia-seen is still updated on the rising edge" \
    || bad "L-2 default: nvidia-seen was not set on the rising edge"

rm -f "$WORK/run/liberalis-power/nvidia-seen" "$WORK/run/liberalis-power/powerdevil-restarts" "$WORK/run/restart.log"
out=$(LIBERALIS_BRIGHTNESS_EXTRA_TRIGGERS=1 run_poll 2>&1) || true
if [ -f "$WORK/run/restart.log" ] && echo "$out" | grep -q 'dgpu-return: powerdevil restarted: brightness fixed'; then
    ok "nvidia reappear: extra triggers on, rising edge restarts powerdevil (dgpu-return)"
else
    bad "nvidia reappear with extra triggers on: no restart: $out set=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
fi

# --- L-2 manual path leaves NVIDIA_SEEN alone ---------------------------------
rm -f "$WORK/run/liberalis-power/nvidia-seen" "$WORK/run/restart.log"
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=5500 LIBERALIS_SESSION_LOCKED=no
out=$(run_resync resume 2>&1) || true
if [ -e "$WORK/run/liberalis-power/nvidia-seen" ]; then
    bad "L-2: --brightness-resync created NVIDIA_SEEN"
else
    ok "L-2: --brightness-resync leaves NVIDIA_SEEN untouched (still absent)"
fi
: >"$WORK/run/liberalis-power/nvidia-seen"
out=$(run_resync resume 2>&1) || true
[ -f "$WORK/run/liberalis-power/nvidia-seen" ] \
    && ok "L-2: --brightness-resync does not remove an existing NVIDIA_SEEN flag" \
    || bad "L-2: --brightness-resync removed NVIDIA_SEEN"
rm -f "$WORK/run/liberalis-power/nvidia-seen"

# --- L-3 startup resync when nvidia_* is already present ----------------------
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
out=$(
    common_env "$HOOK" --once 2>&1
) || true
if echo "$out" | grep -q 'startup: powerdevil restarted: brightness fixed' \
    && [ -f "$WORK/run/restart.log" ]; then
    ok "L-3: --once with nvidia_* present restarts powerdevil on a stuck dim"
else
    bad "L-3: startup restart missing: $out set=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
fi
[ -f "$WORK/run/liberalis-power/nvidia-seen" ] \
    && ok "L-3: hook start still sets NVIDIA_SEEN after the startup check" \
    || bad "L-3: NVIDIA_SEEN missing after --once"
rm -rf "$WORK/sys/class/backlight/nvidia_0"
rm -f "$WORK/run/liberalis-power/nvidia-seen"

# --- locked skip, then unlock re-run ------------------------------------------
rm -rf "$WORK/sys/class/backlight/nvidia_0"
rm -f "$WORK/run/liberalis-power/nvidia-seen" "$WORK/run/liberalis-power/brightness-pending" \
      "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000 LIBERALIS_SESSION_LOCKED=yes
out=$(run_resync resume 2>&1) || true
echo "$out" | grep -q 'resume: brightness check skipped (session locked)' \
    && ok "locked: resume check is skipped and logged" \
    || bad "locked: skip log missing: $out"
if [ -f "$WORK/run/restart.log" ]; then
    bad "locked: powerdevil was restarted while locked: $(cat "$WORK/run/restart.log")"
else
    ok "locked: no restart while GetActive would be true"
fi
[ -f "$WORK/run/liberalis-power/brightness-pending" ] \
    && ok "locked: pending flag is set" \
    || bad "locked: pending flag missing"

write_gdbus
FEED="$WORK/run/session.feed"
: >"$FEED"
rm -f "$WORK/run/restart.log" "$WORK/run/set.count"
export LIBERALIS_SESSION_LOCKED=no
# Recreate dim + pending (the start of the hook must not have nvidia).
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
: >"$WORK/run/liberalis-power/brightness-pending"
rm -f "$WORK/run/liberalis-power/powerdevil-restarts"
set +e
timeout 20 env \
    MOCK_STATE="$WORK/run" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_BRIGHTNESS_PERSIST_SEC=0 \
    LIBERALIS_POWERDEVIL_RESTART_WAIT_SEC=0 \
    LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=0 \
    LIBERALIS_SESSION_LOCKED=no \
    MOCK_LOCKED=false \
    MOCK_KDE_BRIGHTNESS=6000 \
    MOCK_KDE_MAX=10000 \
    MOCK_DISPLAYS='as 1 "display4"' \
    MOCK_INTERNAL=display4 \
    MOCK_PANEL="$WORK/sys/class/backlight/amdgpu_bl1" \
    MOCK_PANEL_MAX=400000 \
    MOCK_SESSION_FEED="$FEED" \
    "$HOOK" >"$WORK/run/unlock.out" 2>&1 &
uppid=$!
ready=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if [ -p "$WORK/run/liberalis-power/session.fifo" ] && [ -f "$WORK/run/liberalis-power/monitor.pids" ]; then
        sleep 0.3
        ready=1
        break
    fi
    sleep 0.2
done
if [ "$ready" -ne 1 ]; then
    bad "unlock: watcher never opened session.fifo: $(cat "$WORK/run/unlock.out" 2>/dev/null)"
    kill "$uppid" 2>/dev/null || true
    wait "$uppid" 2>/dev/null || true
else
    printf '/ScreenSaver: org.freedesktop.ScreenSaver.ActiveChanged (false,)\n' >>"$FEED"
    got=0
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if grep -q 'unlock: powerdevil restarted: brightness fixed' "$WORK/run/unlock.out" 2>/dev/null; then
            got=1
            break
        fi
        sleep 0.3
    done
    if [ "$got" -eq 1 ]; then
        ok "unlock: pending check restarted powerdevil after ActiveChanged(false)"
    else
        bad "unlock: no restart after ActiveChanged: out=$(cat "$WORK/run/unlock.out" 2>/dev/null) rst=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
    fi
    if [ ! -f "$WORK/run/liberalis-power/brightness-pending" ]; then
        ok "unlock: pending flag is cleared after the restart"
    else
        bad "unlock: pending flag still present"
    fi
    : >"$WORK/run/restart.log"
    printf '/ScreenSaver: org.freedesktop.ScreenSaver.ActiveChanged (false,)\n' >>"$FEED"
    sleep 0.8
    if [ -s "$WORK/run/restart.log" ]; then
        bad "unlock: second ActiveChanged(false) restarted again: $(cat "$WORK/run/restart.log")"
    else
        ok "unlock: second ActiveChanged(false) is a no-op once pending is cleared"
    fi
    if kill -0 "$uppid" 2>/dev/null; then
        ok "unlock: hook is still running after ActiveChanged(false)"
    else
        wait "$uppid" 2>/dev/null
        bad "unlock: hook exited early (rc=$?): $(cat "$WORK/run/unlock.out" 2>/dev/null)"
    fi
    kill "$uppid" 2>/dev/null || true
    wait "$uppid" 2>/dev/null || true
fi
set -e

# Fallback: ScreenSaver missing, resolved logind path, LockedHint -> false.
rm -rf "$WORK/sys/class/backlight/nvidia_0"
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
: >"$WORK/run/liberalis-power/brightness-pending"
: >"$FEED"
export MOCK_KDE_BRIGHTNESS=6000 LIBERALIS_SESSION_LOCKED=no
set +e
timeout 20 env \
    MOCK_STATE="$WORK/run" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_BRIGHTNESS_PERSIST_SEC=0 \
    LIBERALIS_POWERDEVIL_RESTART_WAIT_SEC=0 \
    LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=0 \
    LIBERALIS_SESSION_LOCKED=no \
    MOCK_LOCKED=false \
    MOCK_NO_SCREENSAVER=1 \
    MOCK_LOGIN_DISPLAY=3 \
    MOCK_KDE_BRIGHTNESS=6000 \
    MOCK_KDE_MAX=10000 \
    MOCK_DISPLAYS='as 1 "display4"' \
    MOCK_INTERNAL=display4 \
    MOCK_PANEL="$WORK/sys/class/backlight/amdgpu_bl1" \
    MOCK_PANEL_MAX=400000 \
    MOCK_SESSION_FEED="$FEED" \
    "$HOOK" >"$WORK/run/hint.out" 2>&1 &
hppid=$!
ready=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if [ -p "$WORK/run/liberalis-power/session.fifo" ] && [ -f "$WORK/run/liberalis-power/monitor.pids" ]; then
        sleep 0.3
        ready=1
        break
    fi
    sleep 0.2
done
if [ "$ready" -ne 1 ]; then
    bad "logind fallback: watcher never opened session.fifo: $(cat "$WORK/run/hint.out" 2>/dev/null)"
    kill "$hppid" 2>/dev/null || true
    wait "$hppid" 2>/dev/null || true
else
    printf "The property org.freedesktop.login1.Session.LockedHint changed to false.\n" >>"$FEED"
    got=0
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if grep -q 'unlock: powerdevil restarted' "$WORK/run/hint.out" 2>/dev/null; then
            got=1
            break
        fi
        sleep 0.3
    done
    if [ "$got" -eq 1 ]; then
        ok "logind fallback: pending resync ran after LockedHint false on the resolved path"
    else
        bad "logind fallback: no restart: out=$(cat "$WORK/run/hint.out" 2>/dev/null) rst=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
    fi
    kill "$hppid" 2>/dev/null || true
    wait "$hppid" 2>/dev/null || true
fi
set -e

# DisplaysDBusNames: internal display among two names. Matching -> no restart.
printf '240000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_DISPLAYS='as 2 "display3" "display4"' MOCK_INTERNAL=display4 \
       MOCK_KDE_BRIGHTNESS=6000 LIBERALIS_SESSION_LOCKED=no
rm -f "$WORK/run/restart.log"
out=$(run_resync resume 2>&1) || true
# 6000 -> 240000 matches, no restart. If it picked the wrong display, Brightness read might fail
# or restart. Success is no crash + no restart.
if [ -f "$WORK/run/restart.log" ]; then
    bad "DisplaysDBusNames: unexpected restart: $out"
else
    ok "DisplaysDBusNames: picks the IsInternal=true object (display4), matching no-op"
fi
export MOCK_DISPLAYS='as 1 "display4"' MOCK_INTERNAL=display4

# --- M-3: source change to AC starts a post-AC poll window --------------------
write_gdbus
write_busctl
write_systemctl
printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
UFEED="$WORK/run/upower.feed"
: >"$UFEED"
: >"$FEED"
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts" \
      "$WORK/run/liberalis-power/nvidia-seen"
rm -rf "$WORK/sys/class/backlight/nvidia_0"
set +e
timeout 20 env \
    MOCK_STATE="$WORK/run" \
    PATH="$WORK/bin:$PATH" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_BRIGHTNESS_PERSIST_SEC=0 \
    LIBERALIS_POWERDEVIL_RESTART_WAIT_SEC=0 \
    LIBERALIS_POWERDEVIL_RESTART_MIN_SEC=0 \
    LIBERALIS_BRIGHTNESS_WINDOW_SEC=6 \
    LIBERALIS_BRIGHTNESS_POLL_SEC=1 \
    LIBERALIS_BRIGHTNESS_EXTRA_TRIGGERS=1 \
    LIBERALIS_SESSION_LOCKED=no \
    MOCK_LOCKED=false \
    MOCK_KDE_BRIGHTNESS=6000 \
    MOCK_KDE_MAX=10000 \
    MOCK_DISPLAYS='as 1 "display4"' \
    MOCK_INTERNAL=display4 \
    MOCK_PANEL="$WORK/sys/class/backlight/amdgpu_bl1" \
    MOCK_PANEL_MAX=400000 \
    MOCK_SESSION_FEED="$FEED" \
    MOCK_UPOWER_FEED="$UFEED" \
    "$HOOK" >"$WORK/run/ac.out" 2>&1 &
acpid=$!
ready=0
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if [ -p "$WORK/run/liberalis-power/upower.fifo" ] && [ -f "$WORK/run/liberalis-power/monitor.pids" ]; then
        sleep 0.3
        ready=1
        break
    fi
    sleep 0.2
done
if [ "$ready" -ne 1 ]; then
    bad "M-3: watcher never opened upower.fifo: $(cat "$WORK/run/ac.out" 2>/dev/null)"
    kill "$acpid" 2>/dev/null || true
    wait "$acpid" 2>/dev/null || true
else
    printf '1\n' >"$WORK/sys/class/power_supply/ACAD/online"
    printf 'PropertiesChanged AC\n' >>"$UFEED"
    sleep 0.6
    mkdir -p "$WORK/sys/class/backlight/nvidia_0"
    printf 'raw\n' >"$WORK/sys/class/backlight/nvidia_0/type"
    printf '100\n' >"$WORK/sys/class/backlight/nvidia_0/max_brightness"
    printf '100\n' >"$WORK/sys/class/backlight/nvidia_0/brightness"
    printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
    got=0
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
        if grep -q 'dgpu-return: powerdevil restarted: brightness fixed' "$WORK/run/ac.out" 2>/dev/null; then
            got=1
            break
        fi
        sleep 0.5
    done
    if [ "$got" -eq 1 ]; then
        ok "M-3: with extra triggers on, post-AC poll window restarted powerdevil"
    else
        bad "M-3: no dgpu-return restart after AC + nvidia appear: out=$(cat "$WORK/run/ac.out" 2>/dev/null) rst=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
    fi
    kill "$acpid" 2>/dev/null || true
    wait "$acpid" 2>/dev/null || true
fi
set -e
printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
rm -rf "$WORK/sys/class/backlight/nvidia_0"
rm -f "$WORK/run/liberalis-power/nvidia-seen"

# --- M-2: HDR / software brightness skip --------------------------------------
write_busctl
write_systemctl
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000 LIBERALIS_SESSION_LOCKED=no
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
# G14-like JSON: brightness present, no "hdr" key (HDR: incapable). Must not skip.
cat >"$WORK/run/kscreen-g14.json" <<'JSON'
{"outputs":[{"id":1,"name":"eDP-1","type":7,"connected":true,"enabled":true,"currentModeId":"1","brightness":0.55,"iccProfilePath":"","edrPolicy":1,"modes":[]}],"screen":{}}
JSON
out=$(LIBERALIS_KSCREEN_JSON="$WORK/run/kscreen-g14.json" run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ] && echo "$out" | grep -q 'powerdevil restarted: brightness fixed'; then
    ok "M-2: G14-like JSON (brightness 0.55, no hdr key) still restarts on a stuck dim"
else
    bad "M-2: G14-like JSON should not skip the check: $out rst=$(cat "$WORK/run/restart.log" 2>/dev/null || echo none)"
fi

printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
# HDR enabled: field name is "hdr" (libkscreen ConfigSerializer v6.8.3).
cat >"$WORK/run/kscreen-hdr.json" <<'JSON'
{"outputs":[{"id":1,"name":"eDP-1","type":7,"connected":true,"enabled":true,"currentModeId":"1","hdr":true,"sdr-brightness":300,"brightness":0.55,"modes":[]}],"screen":{}}
JSON
out=$(LIBERALIS_KSCREEN_JSON="$WORK/run/kscreen-hdr.json" run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "M-2: HDR JSON still restarted: $out"
elif echo "$out" | grep -q 'brightness check skipped (HDR / software brightness)'; then
    ok "M-2: hdr=true skips the check and logs HDR / software brightness"
else
    bad "M-2: HDR JSON did not log the skip: $out"
fi

printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
# Not backlight-backed: sdr-brightness present, no brightness key.
cat >"$WORK/run/kscreen-sw.json" <<'JSON'
{"outputs":[{"id":1,"name":"eDP-1","type":7,"connected":true,"enabled":true,"sdr-brightness":300,"modes":[]}],"screen":{}}
JSON
out=$(LIBERALIS_KSCREEN_JSON="$WORK/run/kscreen-sw.json" run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "M-2: software-brightness JSON still restarted: $out"
elif echo "$out" | grep -q 'brightness check skipped (HDR / software brightness)'; then
    ok "M-2: sdr-brightness without brightness key is treated as software brightness"
else
    bad "M-2: software-brightness JSON did not log the skip: $out"
fi
unset LIBERALIS_KSCREEN_JSON
rm -f "$WORK/run/kscreen-g14.json" "$WORK/run/kscreen-hdr.json" "$WORK/run/kscreen-sw.json"

# --- L-3: action window from powerdevilrc -------------------------------------
# Do not set LIBERALIS_BRIGHTNESS_ACTION_WINDOW_SEC so the hook computes it.
unset LIBERALIS_BRIGHTNESS_ACTION_WINDOW_SEC
run_action_window() {
    common_env "$HOOK" --action-window
}
# No rc, battery fixture (ACAD online=0): ProfileDefaults Battery 120s -> window 90.
rm -f "$WORK/config/powerdevilrc"
out=$(run_action_window 2>/dev/null) || true
echo "$out" | grep -q 'ac=90 battery=90 current=90' \
    && ok "L-3: no powerdevilrc, desktop defaults, window is 90 s for AC and Battery" \
    || bad "L-3: unexpected default windows: $out"

# G14-like: Battery dimming disabled, no AC section.
cat >"$WORK/config/powerdevilrc" <<'RC'
[Battery][Display]
DimDisplayWhenIdle=false
TurnOffDisplayWhenIdle=false

[Battery][SuspendAndShutdown]
AutoSuspendAction=0
RC
out=$(run_action_window 2>/dev/null) || true
echo "$out" | grep -q 'ac=90 battery=90 current=90' \
    && ok "L-3: G14 powerdevilrc (Battery DimDisplayWhenIdle=false) uses 90 s" \
    || bad "L-3: G14-like rc windows: $out"

# Battery dimming on, 60 s timeout -> min(90, 50) = 50.
cat >"$WORK/config/powerdevilrc" <<'RC'
[Battery][Display]
DimDisplayWhenIdle=true
DimDisplayIdleTimeoutSec=60
RC
out=$(run_action_window 2>/dev/null) || true
echo "$out" | grep -q 'battery=50' \
    && ok "L-3: Battery timeout 60 s -> action window 50 s" \
    || bad "L-3: expected battery=50: $out"

# The 50 s window is actually applied (stamp 55 s ago is outside).
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
export MOCK_KDE_BRIGHTNESS=6000 LIBERALIS_SESSION_LOCKED=no
mkdir -p "$WORK/run/liberalis-power"
echo $(( $(date +%s) - 55 )) >"$WORK/run/liberalis-power/brightness-window"
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
out=$(LIBERALIS_SKIP_MARK_WINDOW=1 run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ]; then
    bad "L-3: 55 s-old stamp inside a 50 s window still restarted: $out"
elif echo "$out" | grep -q 'outside post-event window'; then
    ok "L-3: 55 s-old stamp is outside the 50 s dim-timeout window"
else
    bad "L-3: expected outside-window log: $out"
fi
# 40 s-old stamp is still inside 50 s.
echo $(( $(date +%s) - 40 )) >"$WORK/run/liberalis-power/brightness-window"
rm -f "$WORK/run/restart.log" "$WORK/run/liberalis-power/powerdevil-restarts"
printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
out=$(LIBERALIS_SKIP_MARK_WINDOW=1 run_resync resume 2>&1) || true
if [ -f "$WORK/run/restart.log" ] && echo "$out" | grep -q 'powerdevil restarted: brightness fixed'; then
    ok "L-3: 40 s-old stamp inside the 50 s window still restarts"
else
    bad "L-3: 40 s-old stamp should still be in window: $out"
fi

# Long timeout (300 s) stays at 90; AC 40 s -> 30; very short timeout floors at 1.
cat >"$WORK/config/powerdevilrc" <<'RC'
[AC][Display]
DimDisplayWhenIdle=true
DimDisplayIdleTimeoutSec=40

[Battery][Display]
DimDisplayWhenIdle=true
DimDisplayIdleTimeoutSec=300
RC
out=$(run_action_window 2>/dev/null) || true
echo "$out" | grep -q 'ac=30 battery=90' \
    && ok "L-3: AC timeout 40 s -> 30 s, Battery 300 s stays 90 s" \
    || bad "L-3: expected ac=30 battery=90: $out"
printf '1\n' >"$WORK/sys/class/power_supply/ACAD/online"
out=$(run_action_window 2>/dev/null) || true
echo "$out" | grep -q 'current=30' \
    && ok "L-3: current window follows the AC profile when on mains" \
    || bad "L-3: on AC, expected current=30: $out"
printf '0\n' >"$WORK/sys/class/power_supply/ACAD/online"
cat >"$WORK/config/powerdevilrc" <<'RC'
[Battery][Display]
DimDisplayWhenIdle=true
DimDisplayIdleTimeoutSec=8
RC
out=$(run_action_window 2>/dev/null) || true
echo "$out" | grep -q 'battery=1' \
    && ok "L-3: timeout 8 s is floored to a 1 s window (not 0)" \
    || bad "L-3: expected battery=1 floor: $out"
rm -f "$WORK/config/powerdevilrc"

# --- L-2 runtime: missing gdbus must not exit the hook ------------------------
rm -f "$WORK/bin/gdbus"
set +e
timeout 3 env \
    MOCK_STATE="$WORK/run" \
    PATH="$WORK/bin:$WORK/coreutils" \
    LIBERALIS_POWER_LIB="$LIB" \
    LIBERALIS_POWER_SYSFS="$WORK/sys" \
    LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
    XDG_CONFIG_HOME="$WORK/config" \
    XDG_RUNTIME_DIR="$WORK/run" \
    LIBERALIS_SESSION_LOCKED=no \
    "$HOOK" >"$WORK/run/nogdbus.out" 2>&1
rc=$?
set -e
write_gdbus
if [ "$rc" -eq 124 ]; then
    echo "$(cat "$WORK/run/nogdbus.out")" | grep -q 'gdbus not found; logind monitor unavailable, waiting' \
        && ok "L-2 runtime: missing gdbus logs once and the hook stays running" \
        || bad "L-2 runtime: hook stayed up but log missing: $(cat "$WORK/run/nogdbus.out")"
elif [ "$rc" -eq 0 ]; then
    bad "L-2 runtime: hook exited 0 without gdbus: $(cat "$WORK/run/nogdbus.out")"
else
    bad "L-2 runtime: hook exited rc=$rc without gdbus: $(cat "$WORK/run/nogdbus.out")"
fi

printf "\n%s passed, %s failed\n" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
