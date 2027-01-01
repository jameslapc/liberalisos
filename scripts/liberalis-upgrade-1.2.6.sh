#!/bin/bash
# liberalis-upgrade-1.2.6.sh: cumulative in-place upgrade to V1.2.6, no reinstall.
# A machine already on V1.2.5 only gets the V1.2.6 files; anything older gets
# the earlier upgrades first (through V1.2.5), in one run. Safe to rerun
# (idempotent). On a VM or any machine without the ASUS dGPU switch the
# dGPU parts stay inactive (ConditionPathExists), as before. From the tree:
#
#   cd liberalis-kickstart
#   sudo ./scripts/liberalis-upgrade-1.2.6.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-upgrade-1.2.6.sh             # do it
#   sudo ./scripts/liberalis-rollback-1.2.6.sh            # undo it again (back to V1.2.5)
#
# What V1.2.6 fixes (G14 ACPI tables + live tests, 29 Nov 2026):
#   - The battery cut saved nothing (~16 W idle either way): Liberalis removed
#     the GPU from PCI while it was still open, the NVIDIA driver's remove
#     waited forever, the firmware never ran its eject (_EJ0), so the GPU's
#     power rail (ACPI \_SB.PCI0.GPP9.PG00) stayed on and the stuck remove
#     blocked every later PCI rescan (the plug-in hang). Now every GPU service
#     is stopped, nothing may hold the GPU's own nodes, the firmware ejects
#     the GPU itself, and the rail is read back. G14: 16.9 W -> 5.2 W.
#   - Plug-in never rescans the whole bus: it wakes the GPU's root port during
#     the 0 write (then at most one port power cycle and one port-only rescan),
#     else leaves the GPU off until the next reboot ("Reboot recommended").
#   - Tasks stuck in the kernel's PCI hot-plug path are detected; Liberalis
#     Power shows "Reboot recommended" and nothing more is tried.
#   - Leftover debug output to /tmp/holders.debug removed.
#   - Docs and Welcome no longer send you to Fedora or Red Hat for help.
#   - BUILD_ID="v1.2.6.4" / IMAGE_VERSION="V1.2.6" in os-release.
# Settings stay as they are (cutoff on/off, undervolt, asusd, Cardwire).
#
# Replaced files are copied to /var/backups/liberalis-upgrade-1.2.6/<timestamp>/
# first; the state before the first run is kept in /var/lib/liberalis/upgrade-1.2.6/.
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
        -h|--help) sed -n '2,35p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

ver_lt() {  # ver_lt A B: 0 when A < B (v-prefixed dotted versions)
    local a=${1#v} b=${2#v} ia ib
    ia=$(printf '%s' "${a:-0}" | awk -F. '{printf "%d%03d%03d", $1+0,$2+0,$3+0}')
    ib=$(printf '%s' "${b:-0}" | awk -F. '{printf "%d%03d%03d", $1+0,$2+0,$3+0}')
    [ "${ia:-0}" -lt "${ib:-0}" ]
}
build_id=$(sed -n 's/^BUILD_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$ROOT/etc/os-release" 2>/dev/null | head -n 1)
FROM=${build_id:-v1}
DETECTED=V${FROM#v}
SYS=${LIBERALIS_POWER_SYSFS:-}
if [ -z "$SYS" ]; then
    if [ -n "$ROOT" ]; then SYS="$ROOT/sys"; else SYS=/sys; fi
fi
has_dgpu() {
    [ -e "$SYS/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value" ] \
        || [ -d "$SYS/class/firmware-attributes/asus-armoury/attributes/dgpu_disable" ]
}

echo "== Liberalis V1.2.6 upgrade (cumulative)"
if ver_lt "${build_id:-v0}" v1.2.5; then
    echo "Detected $DETECTED: applying earlier upgrades through V1.2.5 first, then V1.2.6."
    "$HERE/scripts/liberalis-upgrade-1.2.5.sh" "${pass[@]+"${pass[@]}"}"
    echo ""
    echo "== Now V1.2.6"
elif [ "$build_id" = v1.2.6.4 ]; then
    echo "Detected $DETECTED: skipping V1.2 through V1.2.5 (already applied). Safe to rerun."
else
    echo "Detected $DETECTED: skipping V1.2 through V1.2.5 (already applied). Applying V1.2.6."
fi

TS=$(date +%Y%m%d-%H%M%S)
BACKUP="$ROOT/var/backups/liberalis-upgrade-1.2.6/$TS"
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2.6"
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

# ---- 1. state before the first V1.2.6 run (for the rollback) -------------------
PRE="$STATE_DIR/pre-upgrade.env"
pre_shutdown_enabled() {
    if [ -n "$ROOT" ]; then
        # -L: the wants symlink may point at a unit path that is not present on the build host.
        { [ -L "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service" ] \
            || [ -e "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service" ]; } && echo enabled || echo disabled
    else
        systemctl is-enabled liberalis-dgpu-pre-shutdown.service 2>/dev/null || echo disabled
    fi
}
if [ "$DRY" -eq 0 ] && [ ! -f "$PRE" ]; then
    mkdir -p "$STATE_DIR"
    {
        echo "# State before the first liberalis-upgrade-1.2.6.sh run ($TS)."
        echo "FROM=$FROM"
        echo "BACKUP=${BACKUP#"$ROOT"}"
        echo "PRE_SHUTDOWN_ENABLED=$(pre_shutdown_enabled)"
    } >"$PRE"
    for f in /etc/os-release /usr/share/liberalis/os-release; do
        [ -e "$ROOT$f" ] && [ ! -L "$ROOT$f" ] && backup "$ROOT$f"
    done
fi

# ---- 2. files ----------------------------------------------------------------------
B="$HERE/branding/rootfs"
FILES=(
    usr/libexec/liberalis/liberalis-dgpu-cutoff
    usr/libexec/liberalis/liberalis-power-source
    usr/lib/systemd/system-sleep/liberalis-power-source
    usr/lib/systemd/system/liberalis-power-source.service
    usr/lib/systemd/system/liberalis-dgpu-resume.timer
    usr/lib/systemd/system/liberalis-dgpu-retry.service
    usr/lib/systemd/system/liberalis-dgpu-after-graphical.service
    usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service
    usr/lib/systemd/system/liberalis-dgpu-resume-settle.service
    usr/libexec/liberalis/liberalis-power-session
    usr/lib/systemd/user/liberalis-power-session.service
    usr/lib/liberalis/included-hotfixes
    usr/lib/systemd/system-preset/80-liberalis.preset
    usr/lib/systemd/user-preset/80-liberalis.preset
    usr/lib/tmpfiles.d/liberalis-power.conf
    usr/share/liberalis/power.conf
    usr/bin/liberalis-power
    usr/bin/liberalis-power-gui
    usr/share/liberalis-welcome/catalog.py
    usr/share/doc/liberalis-release/RELEASE-NOTES.md
    usr/share/doc/liberalis-release/CHANGELOG-V1.2.6.md
    usr/share/doc/liberalis-release/TESTING-V1.2.6.md
)
say "== Liberalis files$([ "$DRY" -eq 1 ] && echo ' (dry run: nothing is written)')"
for f in "${FILES[@]}"; do
    put "$B/$f" "/$f" "$(stat -c %a "$B/$f")"
done

# ---- 3. services -------------------------------------------------------------------
say "== Services"
say "  systemctl daemon-reload"
if live; then
    systemctl daemon-reload || true
    # Create the empty session flag now (an existing flag is left as it is).
    systemd-tmpfiles --create /usr/lib/tmpfiles.d/liberalis-power.conf >/dev/null 2>&1 || true
fi
if has_dgpu; then
    # Never restart an active liberalis-dgpu-cutoff.service (that would run
    # its shutdown step mid-session). The new cutoff is used from the next
    # plug/unplug or 3-minute retry on.
    say "  note    the new dGPU cutoff is used from the next unplug/plug (no restart needed)."
    # --now: ExecStop of the pre-shutdown unit only runs if the unit is active.
    say "  systemctl enable --now liberalis-dgpu-pre-shutdown.service"
    if live; then
        systemctl enable --now liberalis-dgpu-pre-shutdown.service >/dev/null 2>&1 || true
    elif [ -n "$ROOT" ]; then
        mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
        ln -sfn /usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service \
            "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service"
    fi
    if live && systemctl is-failed -q liberalis-dgpu-cutoff.service 2>/dev/null; then
        systemctl reset-failed liberalis-dgpu-cutoff.service 2>/dev/null || true
        systemctl start liberalis-dgpu-cutoff.service >/dev/null 2>&1 || true
    fi
else
    say "  skipped: dGPU battery cutoff: not applicable on this hardware (no ASUS dgpu_disable)"
fi

# ---- 4. os-release build marker ------------------------------------------------------
say "== Build marker (os-release)"
for rel in /usr/share/liberalis/os-release /etc/os-release; do
    f="$ROOT$rel"
    if [ ! -f "$f" ] || [ -L "$f" ]; then continue; fi
    if grep -q '^BUILD_ID="v1.2.6.4"$' "$f" && grep -q '^IMAGE_VERSION="V1.2.6"$' "$f"; then
        SAME=$((SAME + 1)); continue
    fi
    say "  update  $rel (BUILD_ID=\"v1.2.6.4\", IMAGE_VERSION=\"V1.2.6\")"
    CHANGED=$((CHANGED + 1))
    [ "$DRY" -eq 1 ] && continue
    sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$f"
    printf 'BUILD_ID="v1.2.6.4"\nIMAGE_VERSION="V1.2.6"\n' >>"$f"
done

# ---- 5. housekeeping -------------------------------------------------------------------
if live; then
    systemctl daemon-reload || true
    if command -v restorecon >/dev/null 2>&1; then
        restorecon -R /usr/libexec/liberalis /usr/share/liberalis /usr/share/liberalis-welcome /usr/lib/systemd \
            /usr/lib/tmpfiles.d /usr/share/doc/liberalis-release /etc/os-release /run/liberalis-power 2>/dev/null || true
    fi
fi

say ""
say "Summary: $NEW new, $CHANGED updated, $SAME already up to date."
if [ "$DRY" -eq 1 ]; then
    say "Dry run: nothing was changed. Run again without --dry-run to apply."
elif [ $((NEW + CHANGED)) -gt 0 ]; then
    say "Backups of replaced files: ${BACKUP#"$ROOT"} (undo: sudo ./scripts/liberalis-rollback-1.2.6.sh)"
    say "Next: close and reopen Liberalis Power, then follow TESTING-V1.2.6.md (unplug, measure, plug in, suspend)."
    say "No reboot is required. Log out and back in for the 60 Hz and brightness fixes (session hook)."
else
    say "Nothing to do: this system already has V1.2.6."
fi
say "Not touched: your files, undervolt setting, repos, audio settings, asusd fan curves, Cardwire settings."
