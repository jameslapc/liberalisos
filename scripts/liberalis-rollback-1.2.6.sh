#!/bin/bash
# liberalis-rollback-1.2.6.sh: undo scripts/liberalis-upgrade-1.2.6.sh and go
# back to V1.2.5, without a reinstall.
#
#   sudo ./scripts/liberalis-rollback-1.2.6.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-rollback-1.2.6.sh             # do it
#
# It first makes sure the NVIDIA GPU is ON (dgpu-restore if Liberalis switched
# it off, including a stuck half-state, and Cardwire back in its old mode),
# then restores the V1.2.5 files from the oldest backup in
# /var/backups/liberalis-upgrade-1.2.6/ and deletes any files V1.2.6 added.
# The dGPU battery cutoff setting and "Desktop on Radeon only" are kept
# (V1.2.5 has both). If the V1.2.6 upgrade also brought this system up from
# an older version in the same run, run ./scripts/liberalis-rollback-1.2.5.sh
# (and then the older rollback scripts) after this one.
set -euo pipefail
export LC_ALL=C
DRY=0
for a in "$@"; do
    case "$a" in
        -n|--dry-run) DRY=1 ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done
ROOT=${LIBERALIS_UPGRADE_ROOT:-}
if [ -z "$ROOT" ] && [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo (or use --dry-run)." >&2; exit 1
fi
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2.6"
PRE="$STATE_DIR/pre-upgrade.env"
if [ ! -f "$PRE" ]; then
    echo "No V1.2.6 upgrade record found ($PRE). Nothing to roll back." >&2
    exit 1
fi
say() { printf '%s\n' "$*"; }
live() { [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; }
pre() { sed -n "s/^$1=//p" "$PRE" | head -n 1; }
N=0

# ---- 1. NVIDIA GPU on (if Liberalis switched it off, or stuck half-state) ------
say "== GPU"
DG="$ROOT/usr/libexec/liberalis/liberalis-dgpu-cutoff"
fake_env=(env LIBERALIS_POWER_ETC="$ROOT/etc" LIBERALIS_DGPU_STATE="$ROOT/var/lib/liberalis"
    LIBERALIS_POWER_SYSFS="${LIBERALIS_POWER_SYSFS:-$ROOT/sys}" LIBERALIS_DGPU_TEST=1 LIBERALIS_DESKTOP_GPU_TEST=1
    LIBERALIS_POWER_LIB="$ROOT/usr/libexec/liberalis/liberalis-power-lib.sh"
    LIBERALIS_CARDWIRE_TOML="$ROOT/etc/cardwire/cardwire.toml")
need_restore=0
if [ -x "$DG" ]; then
    if [ -e "$ROOT/var/lib/liberalis/dgpu-cutoff-active" ]; then
        need_restore=1
    elif [ "$(head -n 1 "$ROOT/sys/class/firmware-attributes/"*/attributes/dgpu_disable/current_value 2>/dev/null | head -n 1)" = 1 ]; then
        need_restore=1
        say "  note    dgpu_disable=1 (including a possible stuck half-state)"
    fi
fi
if [ "$need_restore" -eq 1 ]; then
    say "  restore NVIDIA GPU (dgpu_disable=0, wait for it, then cardwired)"; N=$((N + 1))
    if [ "$DRY" -eq 0 ]; then
        if [ -n "$ROOT" ]; then "${fake_env[@]}" "$DG" restore | sed 's/^/  /' || true
        else "$DG" restore | sed 's/^/  /' || true; fi
    fi
elif [ -x "$DG" ] && [ -e "$ROOT/var/lib/liberalis/cardwire-mode.prev" ]; then
    say "  Cardwire back to $(cat "$ROOT/var/lib/liberalis/cardwire-mode.prev")"; N=$((N + 1))
    if [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; then
        cardwire set "$(tr -cd '[:lower:]' <"$ROOT/var/lib/liberalis/cardwire-mode.prev")" >/dev/null 2>&1 || true
    fi
fi
# Desktop on Radeon only and the cutoff setting are kept (both exist in V1.2.5).

# ---- 2. disable the pre-shutdown unit before its file is removed -------------------
say "== Pre-shutdown unit"
say "  systemctl disable --now liberalis-dgpu-pre-shutdown.service"; N=$((N + 1))
if live; then
    systemctl disable --now liberalis-dgpu-pre-shutdown.service >/dev/null 2>&1 || true
fi

# ---- 3. restore replaced files (oldest backup = the pre-V1.2.6 copy) -----------------
say "== Restore replaced files"
declare -A SEEN=()
shopt -s nullglob
for dir in "$ROOT"/var/backups/liberalis-upgrade-1.2.6/*/; do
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

# ---- 4. delete files V1.2.6 created ---------------------------------------------------
say "== Remove files added by V1.2.6"
if [ -f "$STATE_DIR/new-files.txt" ]; then
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        [ -n "${SEEN[$rel]:-}" ] && continue
        [ -e "$ROOT$rel" ] || continue
        say "  remove  $rel"; N=$((N + 1))
        [ "$DRY" -eq 1 ] || rm -f "$ROOT$rel"
    done <"$STATE_DIR/new-files.txt"
fi

# ---- 5. restore the pre-upgrade enable state of the pre-shutdown unit ----------
prev_pre=$(pre PRE_SHUTDOWN_ENABLED)
if [ "$prev_pre" = enabled ]; then
    say "== Pre-shutdown unit"
    say "  systemctl enable --now liberalis-dgpu-pre-shutdown.service"; N=$((N + 1))
    if live; then
        systemctl enable --now liberalis-dgpu-pre-shutdown.service >/dev/null 2>&1 || true
    elif [ -n "$ROOT" ] && [ -e "$ROOT/usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service" ]; then
        mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
        ln -sfn /usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service \
            "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service"
    fi
else
    say "== Pre-shutdown unit"
    say "  systemctl disable --now liberalis-dgpu-pre-shutdown.service"; N=$((N + 1))
    if live; then
        systemctl disable --now liberalis-dgpu-pre-shutdown.service >/dev/null 2>&1 || true
    elif [ -n "$ROOT" ]; then
        rm -f "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service"
    fi
fi

# ---- 6. housekeeping -------------------------------------------------------------------
if live; then
    systemctl daemon-reload || true
    command -v restorecon >/dev/null 2>&1 && restorecon -R /etc/os-release /usr/bin /usr/libexec/liberalis /usr/lib/systemd /usr/share/applications /etc/xdg 2>/dev/null || true
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications 2>/dev/null || true
fi
from=$(pre FROM)
if [ "$DRY" -eq 0 ]; then
    mv "$STATE_DIR" "$STATE_DIR.rolled-back-$(date +%Y%m%d-%H%M%S)"
fi
say ""
say "$N step(s) $([ "$DRY" -eq 1 ] && echo 'would be done (dry run: nothing changed)' || echo 'done')."
case "$from" in
    v1.2.5|v1.2.6|v1.2.6.4) ;;
    *) say "This system was ${from} before; the same run also did the earlier upgrades. To go further back run: sudo ./scripts/liberalis-rollback-1.2.5.sh (then -1.2.4.sh, -1.2.3.sh, ...)" ;;
esac
[ "$DRY" -eq 1 ] || say "Reopen Liberalis Power. A reboot is not required."
