#!/bin/bash
# liberalis-rollback-1.2.1.sh: undo scripts/liberalis-upgrade-1.2.1.sh and go
# back to V1.2, without a reinstall.
#
#   sudo ./scripts/liberalis-rollback-1.2.1.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-rollback-1.2.1.sh             # do it, then reboot
#
# It first makes sure the NVIDIA GPU is ON (turns the dGPU battery cutoff off:
# dgpu_disable=0 + PCI rescan, Cardwire's own battery switch put back), then
# disables the cutoff units, restores the V1.2 files from the oldest backup in
# /var/backups/liberalis-upgrade-1.2.1/ and deletes the files V1.2.1 added.
# psmisc stays installed. If the V1.2.1 upgrade also brought this system from
# V1.1 to V1.2 in the same run, run ./scripts/liberalis-rollback-1.2.sh after
# this one to get back to V1.1.
set -euo pipefail
export LC_ALL=C
DRY=0
for a in "$@"; do
    case "$a" in
        -n|--dry-run) DRY=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done
ROOT=${LIBERALIS_UPGRADE_ROOT:-}
if [ -z "$ROOT" ] && [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo (or use --dry-run)." >&2; exit 1
fi
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2.1"
PRE="$STATE_DIR/pre-upgrade.env"
if [ ! -f "$PRE" ]; then
    echo "No V1.2.1 upgrade record found ($PRE). Nothing to roll back." >&2
    exit 1
fi
say() { printf '%s\n' "$*"; }
live() { [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; }
pre() { sed -n "s/^$1=//p" "$PRE" | head -n 1; }
N=0

# ---- 1. NVIDIA GPU on, cutoff off ---------------------------------------------------
say "== dGPU battery cutoff"
DG="$ROOT/usr/libexec/liberalis/liberalis-dgpu-cutoff"
if [ -x "$DG" ]; then
    if [ "$DRY" -eq 1 ]; then
        say "  would run: liberalis-dgpu-cutoff disable (NVIDIA GPU back on if it is off, Cardwire setting put back)"
    elif [ -n "$ROOT" ]; then
        # Fake root (tests): config and state inside ROOT, fake /sys from the caller.
        LIBERALIS_POWER_ETC="$ROOT/etc" LIBERALIS_DGPU_STATE="$ROOT/var/lib/liberalis" \
            LIBERALIS_POWER_SYSFS="${LIBERALIS_POWER_SYSFS:-$ROOT/sys}" LIBERALIS_DGPU_TEST=1 \
            LIBERALIS_POWER_LIB="$ROOT/usr/libexec/liberalis/liberalis-power-lib.sh" \
            LIBERALIS_CARDWIRE_TOML="$ROOT/etc/cardwire/cardwire.toml" "$DG" disable | sed 's/^/  /' || true
    else
        "$DG" disable | sed 's/^/  /' || true
        [ -e /var/lib/liberalis/dgpu-cutoff-active ] && { "$DG" restore | sed 's/^/  /' || true; }
    fi
    N=$((N + 1))
fi
if live; then
    systemctl stop liberalis-dgpu-retry.timer >/dev/null 2>&1 || true
    systemctl disable --now liberalis-dgpu-cutoff.service >/dev/null 2>&1 || true
fi
say "  disable liberalis-dgpu-cutoff.service"; N=$((N + 1))
if [ -n "$ROOT" ] && [ "$DRY" -eq 0 ]; then
    rm -f "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-cutoff.service"
fi
for f in /etc/liberalis/dgpu-cutoff /var/lib/liberalis/dgpu-cutoff.last /var/lib/liberalis/dgpu-cutoff-active \
         /var/lib/liberalis/cardwire-battery-switch.prev; do
    [ -e "$ROOT$f" ] || continue
    say "  remove  $f"; N=$((N + 1))
    [ "$DRY" -eq 1 ] || rm -f "$ROOT$f"
done

# ---- 2. restore replaced files (oldest backup = the pre-V1.2.1 copy) -----------------
say "== Restore replaced files"
declare -A SEEN=()
shopt -s nullglob
for dir in "$ROOT"/var/backups/liberalis-upgrade-1.2.1/*/; do
    while IFS= read -r -d '' f; do
        rel=${f#"${dir%/}"}
        [ -n "${SEEN[$rel]:-}" ] && continue
        SEEN[$rel]=1
        say "  restore $rel"; N=$((N + 1))
        [ "$DRY" -eq 1 ] && continue
        mkdir -p "$ROOT$(dirname "$rel")"
        cp -a "$f" "$ROOT$rel"
    done < <(find "$dir" -type f -print0 | sort -z)
done

# ---- 3. delete files V1.2.1 created ---------------------------------------------------
say "== Remove files added by V1.2.1"
if [ -f "$STATE_DIR/new-files.txt" ]; then
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        [ -n "${SEEN[$rel]:-}" ] && continue
        [ -e "$ROOT$rel" ] || continue
        say "  remove  $rel"; N=$((N + 1))
        [ "$DRY" -eq 1 ] || rm -f "$ROOT$rel"
    done <"$STATE_DIR/new-files.txt"
fi

# ---- 4. housekeeping -------------------------------------------------------------------
if live; then
    systemctl daemon-reload || true
    command -v restorecon >/dev/null 2>&1 && restorecon -R /etc/os-release /usr/bin /usr/libexec/liberalis /usr/lib/systemd 2>/dev/null || true
fi
from=$(pre FROM)
if [ "$DRY" -eq 0 ]; then
    mv "$STATE_DIR" "$STATE_DIR.rolled-back-$(date +%Y%m%d-%H%M%S)"
fi
say ""
say "$N step(s) $([ "$DRY" -eq 1 ] && echo 'would be done (dry run: nothing changed)' || echo 'done')."
case "$from" in
    v1.2|v1.2.1) ;;
    *) say "This system was ${from} before; the same run also did the V1.2 upgrade. For V1.1 run: sudo ./scripts/liberalis-rollback-1.2.sh" ;;
esac
[ "$DRY" -eq 1 ] || say "Reboot to finish (plugged in)."
