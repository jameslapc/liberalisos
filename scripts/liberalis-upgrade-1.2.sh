#!/bin/bash
# liberalis-upgrade-1.2.sh: upgrade an INSTALLED Liberalis V1.1 system to V1.2
# (the battery update) in place, no reinstall. Run from the unzipped bundle:
#
#   cd liberalis-kickstart
#   sudo ./scripts/liberalis-upgrade-1.2.sh --dry-run   # show what would change
#   sudo ./scripts/liberalis-upgrade-1.2.sh             # do it
#   sudo ./scripts/liberalis-rollback-1.2.sh            # undo it again
#
# What V1.2 adds:
#   - TuneD + asusd hybrid (ASUS laptops where asusctl manages power):
#     tuned.service runs the device-only profiles liberalis-battery /
#     liberalis-ac (PCI runtime PM, Wi-Fi power save, NMI watchdog off,
#     longer disk write-back, USB autosuspend for non-input devices). asusd
#     keeps platform_profile, CPU EPP, fans and Fn+F5. tuned-ppd and
#     power-profiles-daemon stay masked. Switching happens on plug/unplug
#     (udev), at boot and after resume (liberalis-power-source.service).
#   - CPU boost off on battery; battery TDP limit through asusd
#     (PL1 18 W / PL2 25 W / PL3 35 W, only if asusd's battery profile has no
#     custom limits yet).
#   - Baloo file indexing paused on battery (per-user service, all users).
#   - Optional 60 Hz on battery (off until `liberalis-power refresh on`).
#   - stratisd disabled (unused).
#   - Bluetooth off at boot by default (only if never chosen before), with a
#     "Turn on Bluetooth at boot" switch in Liberalis Welcome.
#   - Liberalis Welcome V1.2, `liberalis-power` status tool,
#     BUILD_ID="v1.2" / IMAGE_VERSION="V1.2" in os-release.
# Installs `tuned` and `iw` with dnf only if missing (never tuned-ppd or
# power-profiles-daemon). Never touches /home, your undervolt setting, repos,
# audio settings, or your asusd fan curves and profiles.
#
# Idempotent: a second run changes nothing. Replaced files are copied to
# /var/backups/liberalis-upgrade-1.2/<timestamp>/ first; the state before the
# first run is kept in /var/lib/liberalis/upgrade-1.2/ for the rollback script.
# A V1 system (BUILD_ID older than v1.1) gets the V1.1 upgrade run first.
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
        -h|--help) sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

# ---- 0. V1 -> V1.1 first (GRUB menu, installonly, kernel tools) -------------
build_id=$(sed -n 's/^BUILD_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$ROOT/etc/os-release" 2>/dev/null | head -n 1)
case "$build_id" in
    v1.1|v1.2|v1.2.1|v1.2.2) ;;
    *)
        echo "== This system is ${build_id:-V1}: running the V1.1 upgrade first"
        v11_args=()
        [ "$DRY" -eq 1 ] && v11_args+=(--dry-run)
        [ "$FORCE" -eq 1 ] && v11_args+=(--force)
        "$HERE/scripts/liberalis-upgrade-1.1.sh" "${v11_args[@]+"${v11_args[@]}"}"
        echo ""
        ;;
esac

TS=$(date +%Y%m%d-%H%M%S)
BACKUP="$ROOT/var/backups/liberalis-upgrade-1.2/$TS"
STATE_DIR="$ROOT/var/lib/liberalis/upgrade-1.2"
CHANGED=0; SAME=0; NEW=0
say() { printf '%s\n' "$*"; }
mode_of() { stat -c %a "$1" 2>/dev/null || echo none; }
live() { [ "$DRY" -eq 0 ] && [ -z "$ROOT" ]; }   # really change the running system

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

change() {  # <description>: count + print one planned/applied change
    say "  change  $1"; CHANGED=$((CHANGED + 1))
}

unit_state() {  # is-enabled output, or "absent"
    local s
    if [ -n "$ROOT" ]; then
        # fake root: a mask is a symlink to /dev/null in /etc/systemd/system
        if [ -L "$ROOT/etc/systemd/system/$1" ] && [ "$(readlink "$ROOT/etc/systemd/system/$1")" = /dev/null ]; then
            echo masked
        elif ls "$ROOT"/etc/systemd/system/*.wants/"$1" >/dev/null 2>&1; then
            echo enabled
        elif [ -e "$ROOT/usr/lib/systemd/system/$1" ]; then
            echo disabled
        else
            echo absent
        fi
        return
    fi
    s=$(systemctl is-enabled "$1" 2>/dev/null || true)
    if [ -z "$s" ] || { [ "$s" = disabled ] && ! systemctl cat "$1" >/dev/null 2>&1; }; then
        systemctl cat "$1" >/dev/null 2>&1 && echo disabled || echo absent
    else
        echo "$s"
    fi
}

pkg_present() {
    if [ -n "$ROOT" ]; then
        # fake root: tests pretend via LIBERALIS_UPGRADE_PKGS="tuned iw asusctl"
        case " ${LIBERALIS_UPGRADE_PKGS:-tuned iw} " in *" $1 "*) return 0 ;; esac
        return 1
    fi
    rpm -q "$1" >/dev/null 2>&1
}

# ---- 1. files ----------------------------------------------------------------
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DEST="$STAGE" "$HERE/welcome/sync-to-rootfs.sh" >/dev/null
B="$HERE/branding/rootfs"
V12_FILES=(
    usr/lib/tuned/profiles/liberalis-battery/tuned.conf
    usr/lib/tuned/profiles/liberalis-battery/script.sh
    usr/lib/tuned/profiles/liberalis-ac/tuned.conf
    usr/lib/tuned/profiles/liberalis-ac/script.sh
    usr/libexec/liberalis/liberalis-power-lib.sh
    usr/libexec/liberalis/liberalis-power-source
    usr/libexec/liberalis/liberalis-power-session
    usr/libexec/liberalis/liberalis-tuned-devices
    usr/libexec/liberalis/liberalis-asusd-tdp
    usr/libexec/liberalis/liberalis-bluetooth-boot
    usr/bin/liberalis-power
    usr/share/liberalis/power.conf
    usr/lib/systemd/system/liberalis-power-source.service
    usr/lib/systemd/system/liberalis-asusd-tdp.service
    usr/lib/systemd/system-sleep/liberalis-power-source
    usr/lib/systemd/user/liberalis-power-session.service
    usr/lib/udev/rules.d/90-liberalis-power-source.rules
    usr/lib/systemd/system-preset/80-liberalis.preset
    usr/lib/systemd/user-preset/80-liberalis.preset
    usr/share/doc/liberalis-release/RELEASE-NOTES.md
)
for f in "${V12_FILES[@]}"; do
    install -D -m "$(stat -c %a "$B/$f")" "$B/$f" "$STAGE/$f"
done
# Same V1.1 files the 1.1 script installs, so the newest copies win.
install -D -m 0644 "$B/usr/share/dnf5/libdnf.conf.d/30-liberalis-installonly.conf" \
    "$STAGE/usr/share/dnf5/libdnf.conf.d/30-liberalis-installonly.conf"
install -D -m 0755 "$B/usr/libexec/liberalis/liberalis-apply-grub-theme" \
    "$STAGE/usr/libexec/liberalis/liberalis-apply-grub-theme"

say "== Liberalis files$([ "$DRY" -eq 1 ] && echo ' (dry run: nothing is written)')"
while IFS= read -r -d '' f; do
    rel=${f#"$STAGE"}
    put "$f" "$rel" "$(stat -c %a "$f")"
done < <(find "$STAGE" -type f -print0 | sort -z)

# ---- 2. state before the first V1.2 run (for liberalis-rollback-1.2.sh) -----
PRE="$STATE_DIR/pre-upgrade.env"
if [ "$DRY" -eq 0 ] && [ ! -f "$PRE" ]; then
    mkdir -p "$STATE_DIR"
    {
        echo "# State before the first liberalis-upgrade-1.2.sh run ($TS)."
        echo "TUNED=$(unit_state tuned.service)"
        echo "TUNED_PPD=$(unit_state tuned-ppd.service)"
        echo "PPD=$(unit_state power-profiles-daemon.service)"
        echo "STRATISD=$(unit_state stratisd.service)"
        echo "POWER_MANAGER=$(head -n 1 "$ROOT/etc/liberalis/power-manager" 2>/dev/null || echo none)"
        echo "BT_STATE=$([ -f "$ROOT/etc/liberalis/bluetooth-boot" ] && echo present || echo absent)"
        echo "BACKUP=${BACKUP#"$ROOT"}"
    } >"$PRE"
    # Copies of everything the steps below edit in place.
    # (Files that do not exist yet are listed as new, so the rollback removes them.)
    for f in /etc/tuned/active_profile /etc/tuned/profile_mode /etc/bluetooth/main.conf \
             /etc/xdg/bluedevilglobalrc /etc/liberalis/bluetooth-boot /etc/liberalis/power-manager; do
        backup "$ROOT$f"
    done
    for f in /etc/os-release /usr/share/liberalis/os-release; do
        [ -e "$ROOT$f" ] && backup "$ROOT$f"
    done
fi

# ---- 3. packages: tuned (+ iw for Wi-Fi power save) ---------------------------
say "== Packages"
MISSING=()
for p in tuned iw; do pkg_present "$p" || MISSING+=("$p"); done
if [ "${#MISSING[@]}" -eq 0 ]; then
    say "  ok      tuned and iw installed"; SAME=$((SAME + 1))
elif [ "$NO_DNF" -eq 1 ]; then
    say "  skip    missing ${MISSING[*]} (--no-dnf); install with: sudo dnf install ${MISSING[*]}"
else
    change "dnf install ${MISSING[*]} (no weak deps, so no tuned-ppd)"
    if live; then
        dnf install -y --setopt=install_weak_deps=False "${MISSING[@]}" || say "  WARNING dnf install ${MISSING[*]} failed; TuneD steps may be skipped"
    fi
fi

# ---- 4. power manager: TuneD + asusd hybrid --------------------------------------
say "== Power: TuneD + asusd hybrid"
MANAGER=$(head -n 1 "$ROOT/etc/liberalis/power-manager" 2>/dev/null | tr -cd 'a-z-' || true)
if [ -z "$MANAGER" ]; then
    if [ "$(unit_state tuned-ppd.service)" = masked ] || [ "$(unit_state asusd.service)" = enabled ]; then
        MANAGER=asusctl
    else
        MANAGER=tuned-ppd
    fi
fi
if [ "$MANAGER" != asusctl ]; then
    say "  skip    power profiles are managed by $MANAGER, not asusctl (switch in Liberalis Welcome to get the hybrid)"
elif ! pkg_present tuned; then
    if [ "$DRY" -eq 1 ]; then
        say "  plan    tuned is installed in the step above, then: mask tuned-ppd + power-profiles-daemon, enable tuned with liberalis-ac/-battery"
    else
        say "  skip    tuned is not installed (dnf failed?): asusd alone keeps managing power. Install it and run this again."
    fi
else
    [ -f "$ROOT/etc/liberalis/power-manager" ] || { change "/etc/liberalis/power-manager = asusctl"; [ "$DRY" -eq 1 ] || { mkdir -p "$ROOT/etc/liberalis"; echo asusctl >"$ROOT/etc/liberalis/power-manager"; }; }
    for u in tuned-ppd.service power-profiles-daemon.service; do
        if [ "$(unit_state "$u")" = masked ]; then
            SAME=$((SAME + 1))
        else
            change "mask $u (PowerDevil cannot respawn it)"
            if live; then
                systemctl disable --now "$u" >/dev/null 2>&1 || true
                systemctl mask "$u" || say "  WARNING could not mask $u"
            elif [ "$DRY" -eq 0 ]; then
                mkdir -p "$ROOT/etc/systemd/system"; ln -sfn /dev/null "$ROOT/etc/systemd/system/$u"
            fi
        fi
    done
    want_profile=liberalis-ac
    if [ "$(cat "$ROOT/etc/tuned/active_profile" 2>/dev/null)" = "$want_profile" ] \
        || [ "$(cat "$ROOT/etc/tuned/active_profile" 2>/dev/null)" = liberalis-battery ]; then
        SAME=$((SAME + 1))
    else
        change "/etc/tuned/active_profile = $want_profile, profile_mode = manual (liberalis-power-source picks battery/AC)"
        if [ "$DRY" -eq 0 ]; then
            mkdir -p "$ROOT/etc/tuned"
            echo "$want_profile" >"$ROOT/etc/tuned/active_profile"
            echo manual >"$ROOT/etc/tuned/profile_mode"
        fi
    fi
    if [ "$(unit_state tuned.service)" = enabled ] && { [ -n "$ROOT" ] || systemctl is-active -q tuned.service; }; then
        SAME=$((SAME + 1))
    else
        change "unmask + enable --now tuned.service (Liberalis device profiles only)"
        if live; then
            systemctl unmask tuned.service >/dev/null 2>&1 || true
            systemctl enable --now tuned.service || say "  WARNING could not start tuned.service (see: journalctl -u tuned)"
        elif [ "$DRY" -eq 0 ]; then
            rm -f "$ROOT/etc/systemd/system/tuned.service"
            mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
            ln -sfn /usr/lib/systemd/system/tuned.service "$ROOT/etc/systemd/system/multi-user.target.wants/tuned.service"
        fi
    fi
fi

# ---- 5. Liberalis power services -------------------------------------------------
say "== Services"
if live; then
    systemctl daemon-reload || true
    udevadm control --reload >/dev/null 2>&1 || true
fi
if [ "$(unit_state liberalis-power-source.service)" = enabled ]; then
    SAME=$((SAME + 1))
else
    change "enable liberalis-power-source.service (boot, plug/unplug, resume)"
    if live; then systemctl enable liberalis-power-source.service || say "  WARNING could not enable liberalis-power-source.service"
    elif [ "$DRY" -eq 0 ]; then
        mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
        ln -sfn /usr/lib/systemd/system/liberalis-power-source.service "$ROOT/etc/systemd/system/multi-user.target.wants/liberalis-power-source.service"
    fi
fi
if [ -L "$ROOT/etc/systemd/user/graphical-session.target.wants/liberalis-power-session.service" ]; then
    SAME=$((SAME + 1))
else
    change "enable liberalis-power-session.service for every user (Baloo pause, optional 60 Hz)"
    if live; then systemctl --global enable liberalis-power-session.service || say "  WARNING could not enable liberalis-power-session.service"
    elif [ "$DRY" -eq 0 ]; then
        mkdir -p "$ROOT/etc/systemd/user/graphical-session.target.wants"
        ln -sfn /usr/lib/systemd/user/liberalis-power-session.service "$ROOT/etc/systemd/user/graphical-session.target.wants/liberalis-power-session.service"
    fi
fi
case "$(unit_state stratisd.service)" in
    enabled|enabled-runtime)
        change "disable --now stratisd.service (Stratis storage, unused)"
        if live; then systemctl disable --now stratisd.service || say "  WARNING could not disable stratisd.service"
        elif [ "$DRY" -eq 0 ]; then rm -f "$ROOT"/etc/systemd/system/*.wants/stratisd.service; fi
        ;;
    *) SAME=$((SAME + 1)) ;;
esac

# ---- 6. Bluetooth at boot: off by default, only if never chosen -----------------
say "== Bluetooth at boot"
BT_TOOL="$ROOT/usr/libexec/liberalis/liberalis-bluetooth-boot"
[ "$DRY" -eq 1 ] && BT_TOOL="$B/usr/libexec/liberalis/liberalis-bluetooth-boot"
if [ -f "$ROOT/etc/liberalis/bluetooth-boot" ]; then
    say "  ok      already chosen: $(head -n 1 "$ROOT/etc/liberalis/bluetooth-boot") (change it in Liberalis Welcome > The basics)"
    SAME=$((SAME + 1))
else
    change "Bluetooth off at boot (BlueZ AutoEnable=false, KDE launchState=disable); switch: Liberalis Welcome > The basics"
    if [ "$DRY" -eq 0 ]; then
        backup "$ROOT/etc/bluetooth/main.conf"; backup "$ROOT/etc/xdg/bluedevilglobalrc"; backup "$ROOT/etc/liberalis/bluetooth-boot"
        if [ -n "$ROOT" ]; then LIBERALIS_BT_ETC="$ROOT/etc" "$BT_TOOL" default >/dev/null
        else "$BT_TOOL" default >/dev/null; fi
    fi
fi
if [ -n "${SUDO_USER:-}" ] && [ -z "$ROOT" ]; then
    uhome=$(getent passwd "$SUDO_USER" | cut -d: -f6)
    ulaunch=$(sed -n 's/^launchState=//p' "$uhome/.config/bluedevilglobalrc" 2>/dev/null | head -n 1)
    bt_now=$(cat /etc/liberalis/bluetooth-boot 2>/dev/null || echo off)
    want=$([ "$bt_now" = on ] && echo enable || echo disable)
    if [ -n "$ulaunch" ] && [ "$ulaunch" != "$want" ]; then
        say "  note    your own KDE Bluetooth setting says launchState=$ulaunch, which wins over the system default."
        say "          To follow Liberalis ($bt_now at boot), run as $SUDO_USER (no sudo):"
        say "          kwriteconfig6 --file bluedevilglobalrc --group General --key launchState $want"
    fi
fi

# ---- 7. battery TDP through asusd ---------------------------------------------------
say "== Battery TDP (asusd)"
if [ "$MANAGER" = asusctl ] && [ -f "$ROOT/etc/asusd/asusd.ron" ]; then
    TDP="$ROOT/usr/libexec/liberalis/liberalis-asusd-tdp"
    [ "$DRY" -eq 1 ] && TDP="$B/usr/libexec/liberalis/liberalis-asusd-tdp"
    if [ "$DRY" -eq 1 ]; then
        say "  plan    $TDP on   (PL1 18 W / PL2 25 W / PL3 35 W for asusd's battery profile; skipped if custom limits exist)"
    else
        if [ -n "$ROOT" ]; then
            out=$(LIBERALIS_ASUSD_RON="$ROOT/etc/asusd/asusd.ron" LIBERALIS_TDP_NO_SYSTEMCTL=1 \
                  LIBERALIS_TDP_BACKUP_DIR="$ROOT/var/backups/liberalis-power" "$TDP" on 2>&1 || true)
        else
            out=$("$TDP" on 2>&1 || true)
        fi
        case "$out" in
            "OK battery TDP already"*) SAME=$((SAME + 1)); say "  ok      ${out%%$'\n'*}" ;;
            OK*) CHANGED=$((CHANGED + 1)); say "  change  ${out%%$'\n'*}" ;;
            *"unplug the charger"*)
                say "  later   ${out%%$'\n'*}"
                say "          (liberalis-asusd-tdp.service retries at every boot until it can)"
                if live; then systemctl enable liberalis-asusd-tdp.service >/dev/null 2>&1 || true; fi
                ;;
            *) say "  skip    ${out%%$'\n'*}" ;;
        esac
    fi
elif [ "$MANAGER" = asusctl ]; then
    say "  later   /etc/asusd/asusd.ron does not exist yet (asusd writes it on its first start)"
    say "          liberalis-asusd-tdp.service sets the battery limit at the next boot"
    if live; then systemctl enable liberalis-asusd-tdp.service >/dev/null 2>&1 || true; fi
else
    say "  skip    asusctl does not manage power here"
fi

# ---- 8. os-release build marker ---------------------------------------------------
say "== Build marker (os-release)"
for rel in /usr/share/liberalis/os-release /etc/os-release; do
    f="$ROOT$rel"
    if [ ! -f "$f" ] || [ -L "$f" ]; then continue; fi
    # A newer build (V1.2.1 chains this script) keeps its own marker.
    if grep -qE '^BUILD_ID="v1\.2\.[12]"$' "$f"; then SAME=$((SAME + 1)); continue; fi
    if grep -q '^BUILD_ID="v1.2"$' "$f" && grep -q '^IMAGE_VERSION="V1.2"$' "$f"; then
        SAME=$((SAME + 1)); continue
    fi
    say "  update  $rel (BUILD_ID=\"v1.2\", IMAGE_VERSION=\"V1.2\")"
    CHANGED=$((CHANGED + 1))
    [ "$DRY" -eq 1 ] && continue
    backup "$f"
    sed -i '/^BUILD_ID=/d; /^IMAGE_VERSION=/d' "$f"
    printf 'BUILD_ID="v1.2"\nIMAGE_VERSION="V1.2"\n' >>"$f"
done

# ---- 9. housekeeping + apply now ----------------------------------------------------
if live; then
    systemctl daemon-reload || true
    udevadm control --reload >/dev/null 2>&1 || true
    if command -v restorecon >/dev/null 2>&1; then
        restorecon -R /usr/bin/liberalis-welcome /usr/bin/liberalis-kernel /usr/bin/liberalis-undervolt /usr/bin/liberalis-power \
            /usr/libexec/liberalis /usr/share/liberalis-welcome /usr/share/liberalis /usr/lib/tuned/profiles \
            /usr/lib/udev/rules.d/90-liberalis-power-source.rules /usr/share/polkit-1/actions /usr/lib/systemd \
            /etc/xdg /etc/os-release /etc/tuned /etc/bluetooth /etc/liberalis 2>/dev/null || true
    fi
    systemctl start liberalis-power-source.service || true
fi

say ""
say "Summary: $NEW new, $CHANGED updated, $SAME already up to date."
if [ "$DRY" -eq 1 ]; then
    say "Dry run: nothing was changed. Run again without --dry-run to apply."
elif [ $((NEW + CHANGED)) -gt 0 ]; then
    say "Backups of replaced files: ${BACKUP#"$ROOT"} (undo everything: sudo ./scripts/liberalis-rollback-1.2.sh)"
    say "Next: reboot, then check it with: liberalis-power status   (TESTING-V1.2.md has the numbers to expect)"
else
    say "Nothing to do: this system already has V1.2."
fi
say "Not touched: your files, undervolt setting, repos, audio settings, asusd fan curves and AC/battery profiles."
