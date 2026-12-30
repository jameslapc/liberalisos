#!/bin/bash
# liberalis-rollback-1.2.sh: undo scripts/liberalis-upgrade-1.2.sh and go back
# to V1.1 behaviour, without a reinstall.
#
#   sudo ./scripts/liberalis-rollback-1.2.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-rollback-1.2.sh             # do it, then reboot
#
# Uses what the upgrade saved: the state before its first run
# (/var/lib/liberalis/upgrade-1.2/pre-upgrade.env), the list of files it
# created (new-files.txt) and the oldest backup of every file it replaced
# (/var/backups/liberalis-upgrade-1.2/*). It:
#   - removes the battery TDP limit it added to asusd (liberalis-asusd-tdp off)
#   - puts tuned.service, tuned-ppd and power-profiles-daemon back the way they
#     were (on the ASUS image: tuned masked again), CPU boost back on
#   - disables liberalis-power-source.service and the per-user session service
#   - re-enables stratisd if it was enabled before
#   - restores /etc/bluetooth/main.conf, the KDE Bluetooth default and
#     os-release from the backups; restores the V1.1 Welcome app and helper
#   - deletes the files V1.2 added (TuneD profiles, scripts, units, udev rule)
# Packages installed by the upgrade (tuned, iw) are kept; they do nothing
# while tuned is masked. Your files and the undervolt setting are not touched.
set -euo pipefail
export LC_ALL=C
DRY=0
for a in "$@"; do
    case "$a" in
        -n|--dry-run) DRY=1 ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done
ROOT=${LIBERALIS_UPGRADE_ROOT:-}
if [ -z "$ROOT" ] && [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo (or use --dry-run)." >&2; exit 1
fi
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2"
PRE="$STATE_DIR/pre-upgrade.env"
if [ ! -f "$PRE" ]; then
    echo "No V1.2 upgrade record found ($PRE). Nothing to roll back." >&2
    exit 1
fi
say() { printf '%s\n' "$*"; }
live() { [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; }
pre() { sed -n "s/^$1=//p" "$PRE" | head -n 1; }
N=0
do_() {  # <description> <cmd...>: print, and run on a live system
    say "  $1"; N=$((N + 1)); shift
    if live; then "$@" || say "    (failed, continuing)"; fi
}

# ---- 1. asusd battery TDP
say "== Battery TDP (asusd)"
TDP="$ROOT/usr/libexec/liberalis/liberalis-asusd-tdp"
if [ -x "$TDP" ] && [ -f "$ROOT/etc/asusd/asusd.ron" ]; then
    if [ "$DRY" -eq 1 ]; then
        say "  would run: liberalis-asusd-tdp off (only removes the Liberalis 18/25/35 W battery limit)"
    elif [ -n "$ROOT" ]; then
        LIBERALIS_ASUSD_RON="$ROOT/etc/asusd/asusd.ron" LIBERALIS_TDP_NO_SYSTEMCTL=1 \
            LIBERALIS_TDP_BACKUP_DIR="$ROOT/var/backups/liberalis-power" "$TDP" off | sed 's/^/  /'
    else
        "$TDP" off | sed 's/^/  /' || true
    fi
    N=$((N + 1))
fi

# ---- 2. power services back to the pre-upgrade state
say "== Power services"
restore_unit() {  # <unit> <state before>
    local u=$1 st=$2
    case "$st" in
        masked)
            do_ "mask $u again" sh -c "systemctl disable --now '$u' >/dev/null 2>&1; systemctl mask '$u'"
            [ -n "$ROOT" ] && [ "$DRY" -eq 0 ] && { rm -f "$ROOT"/etc/systemd/system/*.wants/"$u"; mkdir -p "$ROOT/etc/systemd/system"; ln -sfn /dev/null "$ROOT/etc/systemd/system/$u"; }
            ;;
        enabled)
            do_ "unmask + enable $u again" sh -c "systemctl unmask '$u' >/dev/null 2>&1; systemctl enable --now '$u'"
            [ -n "$ROOT" ] && [ "$DRY" -eq 0 ] && rm -f "$ROOT/etc/systemd/system/$u"
            ;;
        disabled|absent)
            do_ "unmask + disable $u" sh -c "systemctl unmask '$u' >/dev/null 2>&1; systemctl disable --now '$u' >/dev/null 2>&1 || true"
            [ -n "$ROOT" ] && [ "$DRY" -eq 0 ] && { rm -f "$ROOT/etc/systemd/system/$u"; rm -f "$ROOT"/etc/systemd/system/*.wants/"$u"; }
            ;;
    esac
    return 0
}
do_ "stop + disable liberalis-power-source.service" systemctl disable --now liberalis-power-source.service
do_ "disable liberalis-power-session.service for all users" systemctl --global disable liberalis-power-session.service
if [ -n "$ROOT" ] && [ "$DRY" -eq 0 ]; then
    rm -f "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-power-source.service" \
          "$ROOT/etc/systemd/user/graphical-session.target.wants/liberalis-power-session.service"
fi
restore_unit tuned.service "$(pre TUNED)"
restore_unit tuned-ppd.service "$(pre TUNED_PPD)"
restore_unit power-profiles-daemon.service "$(pre PPD)"
case "$(pre STRATISD)" in
    enabled|enabled-runtime)
        do_ "re-enable stratisd.service" systemctl enable --now stratisd.service
        if [ -n "$ROOT" ] && [ "$DRY" -eq 0 ]; then mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"; ln -sfn /usr/lib/systemd/system/stratisd.service "$ROOT/etc/systemd/system/multi-user.target.wants/stratisd.service"; fi
        ;;
esac
# CPU boost back on (the switcher may have turned it off on battery).
for f in "$ROOT"/sys/devices/system/cpu/cpufreq/boost "$ROOT"/sys/devices/system/cpu/cpufreq/policy*/boost; do
    [ -w "$f" ] || continue
    live && { echo 1 >"$f" 2>/dev/null || true; }
done
live && rm -f /run/liberalis-power/boost-capped
say "  CPU boost back on"

# ---- 3. restore replaced files (oldest backup = the pre-V1.2 copy)
say "== Restore replaced files"
declare -A SEEN=()
shopt -s nullglob
BACKUP_DIRS=("$ROOT"/var/backups/liberalis-upgrade-1.2/*/)   # timestamps sort oldest first
for dir in "${BACKUP_DIRS[@]}"; do
    while IFS= read -r -d '' f; do
        rel=${f#"${dir%/}"}
        [ -n "${SEEN[$rel]:-}" ] && continue
        SEEN[$rel]=1
        # asusd.ron: never restore an old copy (it would undo fan curves or
        # profiles changed since); liberalis-asusd-tdp off handled it above.
        [ "$rel" = /etc/asusd/asusd.ron ] && continue
        say "  restore $rel"; N=$((N + 1))
        [ "$DRY" -eq 1 ] && continue
        mkdir -p "$ROOT$(dirname "$rel")"
        cp -a "$f" "$ROOT$rel"
    done < <(find "$dir" -type f -print0 | sort -z)
done

# ---- 4. delete files V1.2 created
say "== Remove files added by V1.2"
if [ -f "$STATE_DIR/new-files.txt" ]; then
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        [ -n "${SEEN[$rel]:-}" ] && continue     # existed before: restored above
        [ -e "$ROOT$rel" ] || continue
        say "  remove  $rel"; N=$((N + 1))
        [ "$DRY" -eq 1 ] || rm -f "$ROOT$rel"
    done <"$STATE_DIR/new-files.txt"
fi
if [ "$DRY" -eq 0 ]; then
    rmdir "$ROOT/usr/lib/tuned/profiles/liberalis-battery" "$ROOT/usr/lib/tuned/profiles/liberalis-ac" 2>/dev/null || true
fi
if [ "$(pre POWER_MANAGER)" = none ] && [ -f "$ROOT/etc/liberalis/power-manager" ] && [ -z "${SEEN[/etc/liberalis/power-manager]:-}" ]; then
    say "  remove  /etc/liberalis/power-manager (did not exist before)"; N=$((N + 1))
    [ "$DRY" -eq 1 ] || rm -f "$ROOT/etc/liberalis/power-manager"
fi

# ---- 5. housekeeping
if live; then
    /usr/libexec/liberalis/liberalis-fix-os-release 2>/dev/null || true
    systemctl daemon-reload || true
    udevadm control --reload >/dev/null 2>&1 || true
    command -v restorecon >/dev/null 2>&1 && restorecon -R /etc/bluetooth /etc/xdg /etc/os-release /etc/tuned /usr/bin /usr/libexec/liberalis 2>/dev/null || true
    systemctl try-restart asusd.service >/dev/null 2>&1 || true
fi
if [ "$DRY" -eq 0 ]; then
    mv "$STATE_DIR" "$STATE_DIR.rolled-back-$(date +%Y%m%d-%H%M%S)"
fi
say ""
say "$N step(s) $([ "$DRY" -eq 1 ] && echo 'would be done (dry run: nothing changed)' || echo 'done')."
[ "$DRY" -eq 1 ] || say "Reboot to finish. tuned and iw stay installed (unused while tuned is masked). Your KDE per-user Bluetooth setting (~/.config/bluedevilglobalrc) is left as it is."
