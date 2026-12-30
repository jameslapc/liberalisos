#!/bin/bash
# liberalis-upgrade-1.2.1.sh: upgrade an INSTALLED Liberalis V1.2 system to
# V1.2.1 in place, no reinstall. A V1.1 (or V1) system gets the V1.2 upgrade
# first, in the same run. From the unzipped bundle:
#
#   cd liberalis-kickstart
#   sudo ./scripts/liberalis-upgrade-1.2.1.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-upgrade-1.2.1.sh             # do it
#   sudo ./scripts/liberalis-rollback-1.2.1.sh            # undo it again (back to V1.2)
#
# What V1.2.1 adds:
#   - dGPU battery cutoff, OPT-IN and OFF after the upgrade: on battery the
#     NVIDIA GPU is powered fully off (ASUS dgpu_disable=1) while nothing uses
#     it; on AC, at boot on AC, before sleep on AC and at shutdown it is
#     switched back on (dgpu_disable=0 + PCI rescan). Turn it on in Liberalis
#     Welcome (Optional add-ons) or with: sudo liberalis-power dgpu-cutoff on
#   - `sudo liberalis-power dgpu-restore`: force the NVIDIA GPU back on.
#   - `liberalis-power status` shows dgpu_disable and the cutoff state.
#   - Liberalis Welcome V1.2.1: the switch (with a warning first) and the
#     power profile manager card describing the V1.2 TuneD + asusd hybrid.
#   - BUILD_ID="v1.2.1" / IMAGE_VERSION="V1.2.1" in os-release.
# Installs `psmisc` (fuser, used to check nothing is using the GPU) with dnf
# only if missing. Never touches /home, the undervolt setting, repos, audio,
# asusd fan curves and profiles, or Cardwire (until you turn the cutoff on).
#
# Idempotent: a second run changes nothing. Replaced files are copied to
# /var/backups/liberalis-upgrade-1.2.1/<timestamp>/ first; the state before the
# first run is kept in /var/lib/liberalis/upgrade-1.2.1/ for the rollback.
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
        -h|--help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

# ---- 0. older than V1.2: run the V1.2 upgrade first (it chains V1.1) -----------
build_id=$(sed -n 's/^BUILD_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$ROOT/etc/os-release" 2>/dev/null | head -n 1)
FROM=${build_id:-v1}
case "$build_id" in
    v1.2|v1.2.1|v1.2.2) ;;
    *)
        echo "== This system is ${build_id:-V1}: running the V1.2 upgrade first"
        "$HERE/scripts/liberalis-upgrade-1.2.sh" "${pass[@]+"${pass[@]}"}"
        echo ""
        echo "== Now V1.2.1"
        ;;
esac

TS=$(date +%Y%m%d-%H%M%S)
BACKUP="$ROOT/var/backups/liberalis-upgrade-1.2.1/$TS"
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2.1"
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

pkg_present() {
    if [ -n "$ROOT" ]; then
        case " ${LIBERALIS_UPGRADE_PKGS:-tuned iw psmisc} " in *" $1 "*) return 0 ;; esac
        return 1
    fi
    rpm -q "$1" >/dev/null 2>&1
}

# ---- 1. state before the first V1.2.1 run (for the rollback) -------------------
PRE="$STATE_DIR/pre-upgrade.env"
if [ "$DRY" -eq 0 ] && [ ! -f "$PRE" ]; then
    mkdir -p "$STATE_DIR"
    {
        echo "# State before the first liberalis-upgrade-1.2.1.sh run ($TS)."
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
    # new in V1.2.1
    usr/libexec/liberalis/liberalis-dgpu-cutoff
    usr/lib/systemd/system/liberalis-dgpu-cutoff.service
    usr/lib/systemd/system/liberalis-dgpu-retry.service
    usr/lib/systemd/system/liberalis-dgpu-retry.timer
    # changed in V1.2.1 (the rest of V1.2 is listed so it stays current)
    usr/libexec/liberalis/liberalis-power-source
    usr/bin/liberalis-power
    usr/lib/systemd/system/liberalis-power-source.service
    usr/lib/systemd/system-sleep/liberalis-power-source
    usr/lib/systemd/system-preset/80-liberalis.preset
    usr/share/doc/liberalis-release/RELEASE-NOTES.md
    usr/lib/tuned/profiles/liberalis-battery/tuned.conf
    usr/lib/tuned/profiles/liberalis-battery/script.sh
    usr/lib/tuned/profiles/liberalis-ac/tuned.conf
    usr/lib/tuned/profiles/liberalis-ac/script.sh
    usr/libexec/liberalis/liberalis-power-lib.sh
    usr/libexec/liberalis/liberalis-power-session
    usr/libexec/liberalis/liberalis-tuned-devices
    usr/libexec/liberalis/liberalis-asusd-tdp
    usr/libexec/liberalis/liberalis-bluetooth-boot
    usr/share/liberalis/power.conf
    usr/lib/systemd/system/liberalis-asusd-tdp.service
    usr/lib/systemd/user/liberalis-power-session.service
    usr/lib/udev/rules.d/90-liberalis-power-source.rules
    usr/lib/systemd/user-preset/80-liberalis.preset
)
for f in "${FILES[@]}"; do
    install -D -m "$(stat -c %a "$B/$f")" "$B/$f" "$STAGE/$f"
done
say "== Liberalis files$([ "$DRY" -eq 1 ] && echo ' (dry run: nothing is written)')"
while IFS= read -r -d '' f; do
    rel=${f#"$STAGE"}
    put "$f" "$rel" "$(stat -c %a "$f")"
done < <(find "$STAGE" -type f -print0 | sort -z)

# ---- 3. packages: psmisc (fuser) -----------------------------------------------------
say "== Packages"
if pkg_present psmisc; then
    say "  ok      psmisc (fuser) installed"; SAME=$((SAME + 1))
elif [ "$NO_DNF" -eq 1 ]; then
    say "  skip    psmisc missing (--no-dnf); install with: sudo dnf install psmisc"
else
    say "  change  dnf install psmisc (fuser: checks nothing is using the NVIDIA GPU)"; CHANGED=$((CHANGED + 1))
    if live; then
        dnf install -y --setopt=install_weak_deps=False psmisc || say "  WARNING dnf install psmisc failed; the cutoff then waits instead of cutting"
    fi
fi

# ---- 4. services ---------------------------------------------------------------------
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
say "  note    dGPU battery cutoff stays OFF. Turn it on in Liberalis Welcome > Optional add-ons,"
say "          or: sudo liberalis-power dgpu-cutoff on"

# ---- 5. os-release build marker ------------------------------------------------------
say "== Build marker (os-release)"
for rel in /usr/share/liberalis/os-release /etc/os-release; do
    f="$ROOT$rel"
    if [ ! -f "$f" ] || [ -L "$f" ]; then continue; fi
    if grep -q '^BUILD_ID="v1.2.1"$' "$f" && grep -q '^IMAGE_VERSION="V1.2.1"$' "$f"; then
        SAME=$((SAME + 1)); continue
    fi
    # A newer point release (V1.2.2) chains this script: keep its marker.
    if grep -q '^BUILD_ID="v1.2.2"$' "$f"; then SAME=$((SAME + 1)); continue; fi
    say "  update  $rel (BUILD_ID=\"v1.2.1\", IMAGE_VERSION=\"V1.2.1\")"
    CHANGED=$((CHANGED + 1))
    [ "$DRY" -eq 1 ] && continue
    sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$f"
    printf 'BUILD_ID="v1.2.1"\nIMAGE_VERSION="V1.2.1"\n' >>"$f"
done

# ---- 6. housekeeping -------------------------------------------------------------------
if live; then
    systemctl daemon-reload || true
    if command -v restorecon >/dev/null 2>&1; then
        restorecon -R /usr/bin/liberalis-welcome /usr/bin/liberalis-power /usr/libexec/liberalis \
            /usr/share/liberalis-welcome /usr/share/liberalis /usr/lib/systemd /usr/lib/tuned/profiles \
            /etc/os-release /etc/liberalis 2>/dev/null || true
    fi
    # Started now so its shutdown step is armed without a reboot (inert while off).
    systemctl start liberalis-dgpu-cutoff.service >/dev/null 2>&1 || true
fi

say ""
say "Summary: $NEW new, $CHANGED updated, $SAME already up to date."
if [ "$DRY" -eq 1 ]; then
    say "Dry run: nothing was changed. Run again without --dry-run to apply."
elif [ $((NEW + CHANGED)) -gt 0 ]; then
    say "Backups of replaced files: ${BACKUP#"$ROOT"} (undo: sudo ./scripts/liberalis-rollback-1.2.1.sh)"
    say "Next: reboot, then see TESTING-V1.2.1.md (turn the cutoff on in Liberalis Welcome)."
else
    say "Nothing to do: this system already has V1.2.1."
fi
say "Not touched: your files, undervolt setting, repos, audio settings, asusd fan curves, Cardwire settings."
