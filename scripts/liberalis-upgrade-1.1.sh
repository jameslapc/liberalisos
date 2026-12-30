#!/bin/bash
# liberalis-upgrade-1.1.sh — upgrade an INSTALLED Liberalis V1 system to V1.1
# in place (no reinstall). Run from the unzipped V1.1 bundle:
#
#   cd liberalis-kickstart
#   sudo ./scripts/liberalis-upgrade-1.1.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-upgrade-1.1.sh             # do it
#
# Installs (Liberalis-owned files only):
#   - Liberalis Welcome V1.1: app, privileged helper, catalog, polkit policy,
#     desktop files, signing keys (Terra, RPM Fusion, COPR, browser vendors)
#   - liberalis-undervolt CLI, its service, resume hook, generations table
#   - liberalis-kernel (boot previous kernel once, OGC removal, status)
#   - dnf5 drop-in: installonly_limit=4
#   - staggered-kernel files, shipped DISABLED (/usr/share/liberalis/kernel-staggering)
#   - GRUB menu visible at every boot (GRUB_TIMEOUT_STYLE=menu, 5 s, no auto-hide)
#   - BUILD_ID="v1.1" / IMAGE_VERSION="V1.1" in os-release
# Never touches: /home or any user file, your undervolt setting
# (/etc/liberalis/undervolt.conf and its boot-safety state), the power-manager
# choice, repo files, or installed packages (nothing is installed or removed).
#
# Idempotent: files already identical are skipped; running it twice changes
# nothing the second time. Every replaced or edited file is first copied to
# /var/backups/liberalis-upgrade-1.1/<timestamp>/<original path>.
# Undo: copy the files back from that directory (and run grub2-mkconfig).
set -euo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "$0")/.." && pwd)
DRY=0
ASSUME_LIBERALIS=0
for a in "$@"; do
    case "$a" in
        -n|--dry-run) DRY=1 ;;
        --force) ASSUME_LIBERALIS=1 ;;
        -h|--help) sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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
if [ "$ASSUME_LIBERALIS" -eq 0 ] && ! grep -q '^ID=liberalis' "$ROOT/etc/os-release" 2>/dev/null; then
    echo "This does not look like Liberalis (no ID=liberalis in /etc/os-release). Use --force to override." >&2
    exit 1
fi

TS=$(date +%Y%m%d-%H%M%S)
BACKUP="$ROOT/var/backups/liberalis-upgrade-1.1/$TS"
CHANGED=0; SAME=0; NEW=0
say() { printf '%s\n' "$*"; }
mode_of() { stat -c %a "$1" 2>/dev/null || echo none; }

backup() {  # <absolute path inside ROOT>
    local f=$1 rel=${1#"$ROOT"}
    [ -e "$f" ] || return 0
    [ "$DRY" -eq 1 ] && return 0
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

# ---- 1. files: stage with the same script the ISO build uses, then compare
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DEST="$STAGE" "$HERE/welcome/sync-to-rootfs.sh" >/dev/null
B="$HERE/branding/rootfs"
install -D -m 0644 "$B/usr/share/dnf5/libdnf.conf.d/30-liberalis-installonly.conf" \
    "$STAGE/usr/share/dnf5/libdnf.conf.d/30-liberalis-installonly.conf"
for f in "$B"/usr/share/liberalis/kernel-staggering/*; do
    install -D -m 0644 "$f" "$STAGE/usr/share/liberalis/kernel-staggering/$(basename "$f")"
done
install -D -m 0644 "$B/usr/share/doc/liberalis-release/RELEASE-NOTES.md" \
    "$STAGE/usr/share/doc/liberalis-release/RELEASE-NOTES.md"
install -D -m 0755 "$B/usr/libexec/liberalis/liberalis-apply-grub-theme" \
    "$STAGE/usr/libexec/liberalis/liberalis-apply-grub-theme"

say "== Liberalis files$([ "$DRY" -eq 1 ] && echo ' (dry run: nothing is written)')"
while IFS= read -r -d '' f; do
    rel=${f#"$STAGE"}
    put "$f" "$rel" "$(stat -c %a "$f")"
done < <(find "$STAGE" -type f -print0 | sort -z)

# ---- 2. GRUB menu visible
say "== GRUB menu"
G="$ROOT/etc/default/grub"
grub_needs=0
if [ -f "$G" ]; then
    grep -q '^GRUB_TIMEOUT_STYLE="\{0,1\}menu"\{0,1\}$' "$G" || grub_needs=1
    if grep -qE '^GRUB_TIMEOUT="?0"?$' "$G" || ! grep -q '^GRUB_TIMEOUT=' "$G"; then grub_needs=1; fi
fi
envfile="$ROOT/boot/grub2/grubenv"
if [ -f "$envfile" ] && grep -q '^menu_auto_hide=' "$envfile"; then grub_needs=1; fi
if [ ! -f "$G" ]; then
    say "  skip    no /etc/default/grub"
elif [ "$grub_needs" -eq 0 ]; then
    say "  ok      menu already visible"
    SAME=$((SAME + 1))
else
    say "  update  /etc/default/grub (GRUB_TIMEOUT_STYLE=menu, GRUB_TIMEOUT=5 if 0), unset menu_auto_hide, grub2-mkconfig"
    CHANGED=$((CHANGED + 1))
    if [ "$DRY" -eq 0 ]; then
        backup "$G"
        [ -f "$envfile" ] && backup "$envfile"
        if [ -z "$ROOT" ]; then
            /usr/libexec/liberalis/liberalis-apply-grub-theme
        else
            # fake root (tests): just the /etc/default/grub edits
            if grep -q '^GRUB_TIMEOUT_STYLE=' "$G"; then sed -i 's/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE="menu"/' "$G"; else echo 'GRUB_TIMEOUT_STYLE="menu"' >> "$G"; fi
            if grep -qE '^GRUB_TIMEOUT="?0"?$' "$G"; then sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT="5"/' "$G"; fi
            grep -q '^GRUB_TIMEOUT=' "$G" || echo 'GRUB_TIMEOUT="5"' >> "$G"
            [ -f "$envfile" ] && sed -i '/^menu_auto_hide=/d' "$envfile"
        fi
    fi
fi

# ---- 3. os-release build marker
say "== Build marker (os-release)"
for rel in /usr/share/liberalis/os-release /etc/os-release; do
    f="$ROOT$rel"
    if [ ! -f "$f" ] || [ -L "$f" ]; then continue; fi
    if grep -q '^BUILD_ID="v1.1"$' "$f" && grep -q '^IMAGE_VERSION="V1.1"$' "$f"; then
        SAME=$((SAME + 1)); continue
    fi
    say "  update  $rel (BUILD_ID=\"v1.1\", IMAGE_VERSION=\"V1.1\")"
    CHANGED=$((CHANGED + 1))
    [ "$DRY" -eq 1 ] && continue
    backup "$f"
    sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$f"
    printf 'BUILD_ID="v1.1"\nIMAGE_VERSION="V1.1"\n' >> "$f"
done

# ---- 4. systemd / SELinux housekeeping
if [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; then
    systemctl daemon-reload || true
    if command -v restorecon >/dev/null 2>&1; then
        restorecon -R /usr/bin/liberalis-welcome /usr/bin/liberalis-kernel /usr/bin/liberalis-undervolt \
            /usr/libexec/liberalis /usr/share/liberalis-welcome /usr/share/liberalis \
            /usr/share/dnf5/libdnf.conf.d /usr/share/polkit-1/actions /usr/lib/systemd \
            /etc/xdg/autostart /etc/os-release /etc/default/grub 2>/dev/null || true
    fi
fi

say ""
say "Summary: $NEW new, $CHANGED updated, $SAME already up to date."
if [ "$DRY" -eq 1 ]; then
    say "Dry run: nothing was changed. Run again without --dry-run to apply."
elif [ $((NEW + CHANGED)) -gt 0 ]; then
    say "Backups of replaced files: ${BACKUP#"$ROOT"}"
    say "Next: open Liberalis Welcome from the app menu (Update now), or run: sudo dnf upgrade --refresh"
else
    say "Nothing to do: this system already has V1.1."
fi
say "Not touched: your files, your undervolt setting, power-manager choice, repos and installed packages."
