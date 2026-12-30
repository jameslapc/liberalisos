#!/bin/bash
# t6-forced-mismatch-fake.sh — no-sudo checks for 1.2.6.2 pass 3.
#
# This does not write the real panel, does not use sudo, and does not
# touch PCI or the dGPU. There is no safe way to inject PowerDevil's
# stuck 0.3 dimming ratio from user space, so the mismatch path is
# exercised against a fake sysfs tree and mock busctl/systemctl.
#
#   ./scripts/t6-forced-mismatch-fake.sh
#       1) matching KDE 5500 / panel 220000/400000 -> no restart
#       2) live 15:53 case KDE 6000 / panel 72001   -> one restart,
#          panel becomes 240000, log says brightness fixed
#
#   ./scripts/t6-forced-mismatch-fake.sh --live
#       After install: read the real KDE value and amdgpu_bl*. If they
#       already match, run liberalis-power-session --brightness-resync
#       resume and confirm it is a no-op (no powerdevil restart). If
#       they do not match, print the evidence and exit 2 without
#       restarting anything (so a routine check cannot surprise-restart
#       PowerDevil). No sysfs writes.
#
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
HOOK=${LIBERALIS_SESSION_HOOK:-$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-session}
LIB=${LIBERALIS_POWER_LIB:-}

usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; }

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    usage
    exit 0
fi

if [ "${1:-}" = "--live" ]; then
    hook=${LIBERALIS_SESSION_HOOK:-/usr/libexec/liberalis/liberalis-power-session}
    [ -x "$hook" ] || { echo "missing hook $hook (install 1.2.6.2 first, or set LIBERALIS_SESSION_HOOK)" >&2; exit 1; }
    uid=$(id -u)
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S /run/user/"$uid"/bus ]; then
        export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus"
        export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
    fi
    [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || {
        echo "no session bus (run this as the graphical user, or set DBUS_SESSION_BUS_ADDRESS)" >&2
        exit 1
    }
    panel=
    for d in /sys/class/backlight/amdgpu_bl*; do
        [ -r "$d/brightness" ] && [ -r "$d/max_brightness" ] || continue
        typ=$(tr -cd 'a-z' <"$d/type" 2>/dev/null || true)
        [ "$typ" = raw ] || continue
        panel=$d
        break
    done
    [ -n "$panel" ] || { echo "no amdgpu_bl* raw panel under /sys/class/backlight" >&2; exit 1; }
    cur=$(tr -cd '0-9' <"$panel/brightness")
    pmax=$(tr -cd '0-9' <"$panel/max_brightness")
    names=$(busctl --user get-property org.kde.ScreenBrightness /org/kde/ScreenBrightness org.kde.ScreenBrightness DisplaysDBusNames)
    path=
    for name in $(printf '%s\n' "$names" | grep -o '"[^"]*"' | tr -d '"'); do
        p=/org/kde/ScreenBrightness/$name
        isint=$(busctl --user get-property org.kde.ScreenBrightness "$p" org.kde.ScreenBrightness.Display IsInternal || true)
        case "$isint" in
            *true*) path=$p; break ;;
        esac
    done
    [ -n "$path" ] || { echo "no IsInternal ScreenBrightness display" >&2; exit 1; }
    k_val=$(busctl --user get-property org.kde.ScreenBrightness "$path" org.kde.ScreenBrightness.Display Brightness | awk '$1=="i"{print $2; exit}')
    k_max=$(busctl --user get-property org.kde.ScreenBrightness "$path" org.kde.ScreenBrightness.Display MaxBrightness | awk '$1=="i"{print $2; exit}')
    expected=$(( (k_val * pmax + k_max / 2) / k_max ))
    echo "KDE $path Brightness=$k_val/$k_max  panel ${panel##*/}=$cur/$pmax  expected=$expected"
    delta=$(( expected - cur ))
    [ "$delta" -lt 0 ] && delta=$(( -delta ))
    band_a=$(( pmax * 2 / 100 ))
    band_b=$(( expected * 10 / 100 ))
    band=$band_a
    [ "$band_b" -gt "$band" ] && band=$band_b
    too_dim=0
    if [ "$cur" -lt "$expected" ]; then
        if [ "$delta" -gt "$band" ] || [ $((cur * 10)) -lt $((expected * 9)) ]; then
            too_dim=1
        fi
    fi
    if [ "$too_dim" -eq 1 ]; then
        echo "MISMATCH: panel is below KDE (this is the stuck-dim pattern)." >&2
        echo "Refusing to auto-restart PowerDevil from --live. Restart by hand if you want:" >&2
        echo "  systemctl --user restart plasma-powerdevil.service" >&2
        exit 2
    fi
    echo "Matching: running $hook --brightness-resync resume (expect a silent no-op)"
    # shellcheck disable=SC2086
    out=$("$hook" --brightness-resync resume 2>&1) || true
    if printf '%s\n' "$out" | grep -q 'powerdevil restart'; then
        echo "UNEXPECTED: hook restarted or tried to restart PowerDevil on a matching panel:" >&2
        printf '%s\n' "$out" >&2
        exit 1
    fi
    echo "OK: no powerdevil restart"
    [ -n "$out" ] && printf '%s\n' "$out"
    exit 0
fi

[ -x "$HOOK" ] || { echo "missing hook $HOOK" >&2; exit 1; }
# The 1.2.6.2 packet is hook-only; the lib is already on the laptop
# (and in the V1.2.6 tree). Ignore a stale LIBERALIS_POWER_LIB.
if [ -n "$LIB" ] && [ ! -f "$LIB" ]; then
    LIB=
fi
if [ -z "$LIB" ]; then
    for cand in \
        /usr/libexec/liberalis/liberalis-power-lib.sh \
        "$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh" \
        "$HERE/branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh"
    do
        if [ -f "$cand" ]; then LIB=$cand; break; fi
    done
fi
[ -f "$LIB" ] || { echo "cannot find liberalis-power-lib.sh (set LIBERALIS_POWER_LIB)" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/config/liberalis" "$WORK/run" \
         "$WORK/sys/class/backlight/amdgpu_bl1"
printf 'SWITCH_REFRESH=0\nPAUSE_BALOO=0\n' >"$WORK/config/liberalis/power-session.conf"
printf 'raw\n' >"$WORK/sys/class/backlight/amdgpu_bl1/type"
printf '400000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/max_brightness"

cat >"$WORK/bin/busctl" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/busctl.log"
[ "${1:-}" = "--user" ] && shift
if [ "${1:-}" = "get-property" ]; then
    dest=$2; obj=$3; member=$5
    case "$dest $member" in
        "org.kde.ScreenBrightness DisplaysDBusNames") printf 'as 1 "display0"\n'; exit 0 ;;
        "org.kde.ScreenBrightness IsInternal") printf 'b true\n'; exit 0 ;;
        "org.kde.ScreenBrightness Brightness") printf 'i %s\n' "${MOCK_KDE_BRIGHTNESS:-5500}"; exit 0 ;;
        "org.kde.ScreenBrightness MaxBrightness") printf 'i %s\n' "${MOCK_KDE_MAX:-10000}"; exit 0 ;;
    esac
    exit 1
fi
if [ "${1:-}" = "call" ] && [ "${5:-}" = "GetActive" ]; then
    printf 'b false\n'; exit 0
fi
exit 0
MOCK
chmod 755 "$WORK/bin/busctl"

cat >"$WORK/bin/systemctl" <<'MOCK'
#!/bin/bash
STATE="${MOCK_STATE:?}"
printf '%s\n' "$*" >>"$STATE/systemctl.log"
if [ "${1:-}" = "--user" ] && [ "${2:-}" = "restart" ] && [ "${3:-}" = "plasma-powerdevil.service" ]; then
    printf 'restart plasma-powerdevil.service\n' >>"$STATE/restart.log"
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

run() {
    rm -f "$WORK/run/restart.log" "$WORK/run/systemctl.log"
    env -i \
        PATH="$WORK/bin:/usr/bin:/bin" \
        HOME="$WORK" \
        MOCK_STATE="$WORK/run" \
        MOCK_PANEL="$WORK/sys/class/backlight/amdgpu_bl1" \
        MOCK_PANEL_MAX=400000 \
        MOCK_KDE_BRIGHTNESS="$1" \
        MOCK_KDE_MAX=10000 \
        LIBERALIS_POWER_LIB="$LIB" \
        LIBERALIS_BACKLIGHT_SYSFS="$WORK/sys" \
        LIBERALIS_POWER_SYSFS="$WORK/sys" \
        XDG_CONFIG_HOME="$WORK/config" \
        XDG_RUNTIME_DIR="$WORK/run" \
        LIBERALIS_SESSION_LOCKED=no \
        LIBERALIS_BRIGHTNESS_PERSIST_SEC=0 \
        LIBERALIS_POWERDEVIL_RESTART_WAIT_SEC=0 \
        "$HOOK" --brightness-resync "${3:-resume}" 2>&1
}

fail=0
printf '220000\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
out=$(run 5500 220000 resume || true)
if [ -f "$WORK/run/restart.log" ]; then
    echo "FAIL matching: unexpected restart. output: $out" >&2
    fail=1
else
    echo "OK matching: KDE 5500 / panel 220000, no restart"
fi

printf '72001\n' >"$WORK/sys/class/backlight/amdgpu_bl1/brightness"
out=$(run 6000 72001 resume || true)
after=$(tr -cd '0-9' <"$WORK/sys/class/backlight/amdgpu_bl1/brightness")
n=0
[ -f "$WORK/run/restart.log" ] && n=$(wc -l <"$WORK/run/restart.log")
if [ "$n" -eq 1 ] && [ "$after" = 240000 ] && printf '%s\n' "$out" | grep -q 'powerdevil restarted: brightness fixed (KDE 60%, panel 240000/400000)'; then
    echo "OK mismatch: KDE 6000 / panel 72001 -> one restart, panel 240000, log: $out"
else
    echo "FAIL mismatch: n=$n after=$after out=$out" >&2
    fail=1
fi

if [ "$fail" -ne 0 ]; then
    echo "t6-forced-mismatch-fake: FAILED" >&2
    exit 1
fi
echo "t6-forced-mismatch-fake: 2/2 passed (no sudo, no real sysfs writes)"
exit 0
