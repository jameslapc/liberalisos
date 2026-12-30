#!/bin/bash
# liberalis-upgrade-1.2.4.sh: cumulative in-place upgrade to V1.2.4, no reinstall.
# Detects the installed version (BUILD_ID in os-release) and skips steps already
# done: a fresh V1.1 install gets V1.2 through V1.2.3 first, then V1.2.4, in one
# run; a machine already on V1.2.3 only gets the V1.2.4 files. Safe to rerun
# (idempotent). On a VM (systemd-detect-virt) or any machine without ASUS
# firmware, a dGPU switch, or a battery, those parts are skipped with
# "skipped: not applicable on this hardware" and the matching systemd units
# stay inactive (ConditionPathExists). From the unzipped bundle:
#
#   cd liberalis-kickstart
#   sudo ./scripts/liberalis-upgrade-1.2.4.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-upgrade-1.2.4.sh             # do it
#   sudo ./scripts/liberalis-rollback-1.2.4.sh            # undo it again (back to V1.2.3)
#
# What V1.2.4 adds or fixes (live G14 findings on V1.2.3):
#   - Desktop on Radeon only also exports __EGL_VENDOR_LIBRARY_FILENAMES to
#     Mesa's 50_mesa.json (only when the pin is actually on and that file
#     exists), so KWin does not load NVIDIA's EGL vendor and hold
#     /dev/nvidia-modeset. That was the remaining live-unplug failure.
#   - AC restore: after writing dgpu_disable=0 (a write error is ignored if
#     the value is already 0), poll a PCI rescan every second for up to
#     about 20 s until vendor 10de appears, then restart cardwired and
#     re-assert Hybrid (or the saved Cardwire mode). Success and failure
#     are reported accurately.
#   - Battery TDP is re-applied after a cut, a login and a power-source
#     change with `asusctl profile set Quiet` (no -P), then live PPT values
#     are checked.
#   - Status / Power app: last result is updated when the card is already
#     off; "Desktop on Radeon only" stays on when the card is just cut off
#     ("on, card currently off"); the Cardwire tile shows running even if
#     D-Bus settings cannot be read while the GPU is gone; on AC with
#     dgpu_disable=0 but no GPU, the line is "restoring" or "restore failed"
#     instead of "switched off by Liberalis".
#   - A successful restore always re-asserts Hybrid (or the saved mode),
#     because opening the Cardwire GUI or AutoApply can leave the 5080 off.
#   - BUILD_ID="v1.2.4" / IMAGE_VERSION="V1.2.4" in os-release.
# Your settings stay as they are: if the cutoff was on, it stays on. Never
# touches /home, the undervolt setting, repos, audio, asusd fan curves and
# profiles, or Cardwire settings (except the cutoff's usual "Switch mode on
# battery" off, already done in V1.2.2, and re-asserting the mode after a
# restore).
#
# Idempotent: a second run changes nothing. Replaced files are copied to
# /var/backups/liberalis-upgrade-1.2.4/<timestamp>/ first; the state before the
# first run is kept in /var/lib/liberalis/upgrade-1.2.4/ for the rollback.
set -euo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "$0")/.." && pwd)
DRY=0
FORCE=0
NO_DNF=0
for a in "$@"; do
    case "$a" in
        -n|--dry-run) DRY=1 ;;
        --force) FORCE=1 ;;
        --no-dnf) NO_DNF=1 ;;
        -h|--help) sed -n '2,50p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done
ROOT=${LIBERALIS_UPGRADE_ROOT:-}          # test hook: install into a fake root
if [ -z "$ROOT" ] && [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo (or use --dry-run)." >&2; exit 1
fi
if [ -z "$ROOT" ] && grep -qE 'rd\.live|root=live:' /proc/cmdline 2>/dev/null; then
    echo "This is a live session; install Liberalis first (this script is for installed systems)." >&2; exit 1
fi
if [ "$FORCE" -eq 0 ] && ! grep -q '^ID=liberalis' "$ROOT/etc/os-release" 2>/dev/null; then
    echo "This does not look like Liberalis (no ID=liberalis in /etc/os-release). Use --force to override." >&2
    exit 1
fi
pass=()
[ "$DRY" -eq 1 ] && pass+=(--dry-run)
[ "$FORCE" -eq 1 ] && pass+=(--force)
[ "$NO_DNF" -eq 1 ] && pass+=(--no-dnf)

# ---- 0. detect version; older than V1.2.2 gets the earlier upgrades first ------
ver_lt() {  # ver_lt A B: 0 when A < B (v-prefixed dotted versions)
    local a=${1#v} b=${2#v} ia ib
    ia=$(printf '%s' "${a:-0}" | awk -F. '{printf "%d%03d%03d", $1+0,$2+0,$3+0}')
    ib=$(printf '%s' "${b:-0}" | awk -F. '{printf "%d%03d%03d", $1+0,$2+0,$3+0}')
    [ "${ia:-0}" -lt "${ib:-0}" ]
}
build_id=$(sed -n 's/^BUILD_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$ROOT/etc/os-release" 2>/dev/null | head -n 1)
FROM=${build_id:-v1}
# Pretty form for messages: v1.2.2 -> V1.2.2
DETECTED=V${FROM#v}

# Hardware / VM detection. Test hooks: LIBERALIS_POWER_SYSFS, LIBERALIS_DETECT_VIRT
# (qemu, kvm, …, or "none"). When installing into a fake root, do not probe the
# host hypervisor; use the hook and the fake sysfs only.
SYS=${LIBERALIS_POWER_SYSFS:-}
if [ -z "$SYS" ]; then
    if [ -n "$ROOT" ]; then SYS="$ROOT/sys"; else SYS=/sys; fi
fi
is_virt() {
    case "${LIBERALIS_DETECT_VIRT:-}" in
        none|0|false|no) return 1 ;;
        "") ;;
        *) return 0 ;;
    esac
    if [ -z "$ROOT" ] && command -v systemd-detect-virt >/dev/null 2>&1; then
        systemd-detect-virt --quiet
        return
    fi
    return 1
}
has_asus() { [ -d "$SYS/class/firmware-attributes/asus-armoury" ]; }
has_dgpu() {
    [ -e "$SYS/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value" ] \
        || [ -d "$SYS/class/firmware-attributes/asus-armoury/attributes/dgpu_disable" ]
}
has_bat() {
    local d type scope
    for d in "$SYS"/class/power_supply/*; do
        [ -r "$d/type" ] || continue
        type=$(cat "$d/type" 2>/dev/null)
        [ "$type" = Battery ] || continue
        scope=$(cat "$d/scope" 2>/dev/null || true)
        [ "$scope" = Device ] || return 0
    done
    return 1
}

echo "== Liberalis V1.2.4 upgrade (cumulative)"
if ver_lt "${build_id:-v0}" v1.2.3; then
    case "$build_id" in
        v1.1) echo "Detected V1.1: applying V1.2, V1.2.1, V1.2.2 and V1.2.3 first, then V1.2.4." ;;
        v1.2) echo "Detected V1.2: applying V1.2.1, V1.2.2 and V1.2.3 first, then V1.2.4." ;;
        v1.2.1) echo "Detected V1.2.1: applying V1.2.2 and V1.2.3 first, then V1.2.4." ;;
        v1.2.2) echo "Detected V1.2.2: applying V1.2.3 first, then V1.2.4." ;;
        *) echo "Detected $DETECTED: applying earlier upgrades through V1.2.3 first, then V1.2.4." ;;
    esac
    "$HERE/scripts/liberalis-upgrade-1.2.3.sh" "${pass[@]+"${pass[@]}"}"
    echo ""
    echo "== Now V1.2.4"
elif [ "$build_id" = v1.2.4 ]; then
    echo "Detected $DETECTED: skipping V1.2 through V1.2.3 (already applied). Safe to rerun."
else
    echo "Detected $DETECTED: skipping V1.2 through V1.2.3 (already applied). Applying V1.2.4."
fi

TS=$(date +%Y%m%d-%H%M%S)
BACKUP="$ROOT/var/backups/liberalis-upgrade-1.2.4/$TS"
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2.4"
CHANGED=0; SAME=0; NEW=0
say() { printf '%s\n' "$*"; }
mode_of() { stat -c %a "$1" 2>/dev/null || echo none; }
live() { [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; }

backup() {  # <absolute path inside ROOT>
    local f=$1 rel=${1#"$ROOT"}
    [ "$DRY" -eq 1 ] && return 0
    if [ ! -e "$f" ]; then
        mkdir -p "$STATE_DIR"
        grep -qxF "$rel" "$STATE_DIR/new-files.txt" 2>/dev/null || printf '%s\n' "$rel" >>"$STATE_DIR/new-files.txt"
        return 0
    fi
    mkdir -p "$BACKUP$(dirname "$rel")"
    cp -a "$f" "$BACKUP$rel"
}

put() {  # <source file> <destination path (absolute, without ROOT)> <mode>
    local src=$1 dst="$ROOT$2" mode=$3
    if [ -f "$dst" ] && cmp -s "$src" "$dst" && [ "$(mode_of "$dst")" = "$mode" ]; then
        SAME=$((SAME + 1)); return 0
    fi
    if [ -e "$dst" ]; then
        say "  update  $2"; CHANGED=$((CHANGED + 1))
    else
        say "  new     $2"; NEW=$((NEW + 1))
    fi
    [ "$DRY" -eq 1 ] && return 0
    backup "$dst"
    install -D -m "$mode" "$src" "$dst"
}

unit_enabled() {  # <unit>
    if [ -n "$ROOT" ]; then
        ls "$ROOT"/etc/systemd/system/*.wants/"$1" >/dev/null 2>&1
    else
        [ "$(systemctl is-enabled "$1" 2>/dev/null || true)" = enabled ]
    fi
}

# ---- 1. state before the first V1.2.3 run (for the rollback) -------------------
PRE="$STATE_DIR/pre-upgrade.env"
if [ "$DRY" -eq 0 ] && [ ! -f "$PRE" ]; then
    mkdir -p "$STATE_DIR"
    {
        echo "# State before the first liberalis-upgrade-1.2.4.sh run ($TS)."
        echo "FROM=$FROM"
        echo "BACKUP=${BACKUP#"$ROOT"}"
    } >"$PRE"
    for f in /etc/os-release /usr/share/liberalis/os-release; do
        [ -e "$ROOT$f" ] && [ ! -L "$ROOT$f" ] && backup "$ROOT$f"
    done
fi

# ---- 2. files ----------------------------------------------------------------------
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DEST="$STAGE" "$HERE/welcome/sync-to-rootfs.sh" >/dev/null
B="$HERE/branding/rootfs"
FILES=(
    usr/libexec/liberalis/liberalis-dgpu-cutoff
    usr/bin/liberalis-power
    usr/bin/liberalis-power-gui
    usr/libexec/liberalis/liberalis-desktop-gpu
    usr/libexec/liberalis/liberalis-power-helper
    usr/libexec/liberalis/liberalis-asusd-tdp
    usr/libexec/liberalis/liberalis-power-source
    usr/libexec/liberalis/liberalis-session-up
    etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh
    usr/lib/systemd/system/liberalis-dgpu-session-reached.service
    usr/lib/systemd/system/liberalis-dgpu-session-reached.path
    usr/share/doc/liberalis-release/RELEASE-NOTES.md
    usr/share/doc/liberalis-release/CHANGELOG-V1.2.4.md
    usr/share/doc/liberalis-release/TESTING-V1.2.4.md
)

for f in "${FILES[@]}"; do
    install -D -m "$(stat -c %a "$B/$f")" "$B/$f" "$STAGE/$f"
done
say "== Liberalis files$([ "$DRY" -eq 1 ] && echo ' (dry run: nothing is written)')"
while IFS= read -r -d '' f; do
    rel=${f#"$STAGE"}
    put "$f" "$rel" "$(stat -c %a "$f")"
done < <(find "$STAGE" -type f -print0 | sort -z)

# ---- 3. services ---------------------------------------------------------------------
say "== Services"
if live; then systemctl daemon-reload || true; fi
if unit_enabled liberalis-dgpu-cutoff.service; then
    SAME=$((SAME + 1))
else
    say "  change  enable liberalis-dgpu-cutoff.service (does nothing until the cutoff is turned on)"; CHANGED=$((CHANGED + 1))
    if live; then
        systemctl enable liberalis-dgpu-cutoff.service || say "  WARNING could not enable liberalis-dgpu-cutoff.service"
    elif [ "$DRY" -eq 0 ]; then
        mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
        ln -sfn /usr/lib/systemd/system/liberalis-dgpu-cutoff.service "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-cutoff.service"
    fi
fi
if unit_enabled liberalis-dgpu-after-graphical.timer; then
    SAME=$((SAME + 1))
else
    say "  change  enable liberalis-dgpu-after-graphical.timer (battery cut waits until the desktop is up)"
    CHANGED=$((CHANGED + 1))
    if live; then
        systemctl enable --now liberalis-dgpu-after-graphical.timer 2>/dev/null || \
            systemctl enable liberalis-dgpu-after-graphical.timer || say "  WARNING could not enable liberalis-dgpu-after-graphical.timer"
    elif [ "$DRY" -eq 0 ]; then
        mkdir -p "$ROOT/etc/systemd/system/graphical.target.wants"
        ln -sfn /usr/lib/systemd/system/liberalis-dgpu-after-graphical.timer "$ROOT/etc/systemd/system/graphical.target.wants/liberalis-dgpu-after-graphical.timer"
    fi
fi
if unit_enabled liberalis-dgpu-session-reached.path; then
    SAME=$((SAME + 1))
else
    say "  change  enable liberalis-dgpu-session-reached.path (after login: finish the cut, clear the watch, re-apply TDP)"
    CHANGED=$((CHANGED + 1))
    if live; then
        systemctl enable --now liberalis-dgpu-session-reached.path 2>/dev/null ||             systemctl enable liberalis-dgpu-session-reached.path || say "  WARNING could not enable liberalis-dgpu-session-reached.path"
    elif [ "$DRY" -eq 0 ]; then
        mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
        ln -sfn /usr/lib/systemd/system/liberalis-dgpu-session-reached.path "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-session-reached.path"
    fi
fi
cut=$(head -n 1 "$ROOT/etc/liberalis/dgpu-cutoff" 2>/dev/null || echo off)
if has_dgpu; then
    say "  note    dGPU battery cutoff is ${cut:-off} (kept). The new cutoff script is used"
    say "          on the next unplug or: sudo liberalis-power apply"
    say "  note    At boot the battery cut waits until ~45s after the desktop is up."
    say "  note    If two boots in a row never finish the cutoff after login, it turns itself off."
    say "  note    Close and reopen Liberalis Power so it polls Cardwire every 30 s."
else
    if is_virt; then
        say "  skipped: dGPU battery cutoff: not applicable on this hardware (VM, no ASUS dgpu_disable)"
    else
        say "  skipped: dGPU battery cutoff: not applicable on this hardware (no ASUS dgpu_disable)"
    fi
fi
if has_asus; then
    say "  note    ASUS firmware attributes present; battery TDP is available if asusd is installed."
else
    say "  skipped: ASUS TDP: not applicable on this hardware (no asus-armoury firmware attributes)"
fi
if has_bat; then
    say "  note    A system battery was found; battery/AC switching is available."
else
    say "  skipped: battery-only settings: not applicable on this hardware (no battery)"
fi

# ---- 4. os-release build marker ------------------------------------------------------
say "== Build marker (os-release)"
for rel in /usr/share/liberalis/os-release /etc/os-release; do
    f="$ROOT$rel"
    if [ ! -f "$f" ] || [ -L "$f" ]; then continue; fi
    if grep -q '^BUILD_ID="v1.2.4"$' "$f" && grep -q '^IMAGE_VERSION="V1.2.4"$' "$f"; then
        SAME=$((SAME + 1)); continue
    fi
    say "  update  $rel (BUILD_ID=\"v1.2.3\", IMAGE_VERSION=\"V1.2.3\")"
    CHANGED=$((CHANGED + 1))
    [ "$DRY" -eq 1 ] && continue
    sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$f"
    printf 'BUILD_ID="v1.2.4"\nIMAGE_VERSION="V1.2.4"\n' >>"$f"
done

# ---- 5. housekeeping -------------------------------------------------------------------
if live; then
    systemctl daemon-reload || true
    if command -v restorecon >/dev/null 2>&1; then
        restorecon -R /usr/bin/liberalis-welcome /usr/bin/liberalis-power /usr/bin/liberalis-power-gui \
            /usr/libexec/liberalis /usr/share/liberalis-welcome /usr/share/liberalis /usr/lib/systemd \
            /usr/lib/tuned/profiles /usr/share/applications /usr/share/polkit-1 /usr/share/icons/hicolor \
            /etc/xdg /etc/os-release /etc/liberalis 2>/dev/null || true
    fi
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications 2>/dev/null || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t /usr/share/icons/hicolor 2>/dev/null || true
    # Armed without a reboot (inert while the cutoff is off). Not restarted:
    # a restart would run its shutdown step and bring the GPU back mid-session.
    # On a VM or a machine without dgpu_disable the unit is Condition-skipped.
    if has_dgpu; then
        systemctl start liberalis-dgpu-cutoff.service >/dev/null 2>&1 || true
    fi
fi

say ""
say "Summary: $NEW new, $CHANGED updated, $SAME already up to date."
if [ "$DRY" -eq 1 ]; then
    say "Dry run: nothing was changed. Run again without --dry-run to apply."
elif [ $((NEW + CHANGED)) -gt 0 ]; then
    say "Backups of replaced files: ${BACKUP#"$ROOT"} (undo: sudo ./scripts/liberalis-rollback-1.2.4.sh)"
    say "Next: close and reopen Liberalis Power, then follow TESTING-V1.2.4.md (EGL pin after relogin, live unplug, AC restore, battery TDP)."
    say "No reboot is required."
else
    say "Nothing to do: this system already has V1.2.4."
fi
say "Not touched: your files, undervolt setting, repos, audio settings, asusd fan curves, Cardwire settings."
