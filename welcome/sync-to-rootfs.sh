#!/bin/bash
# Copy the welcome app into branding/rootfs so %post --nochroot can install it.
set -euo pipefail
SRC=$(cd "$(dirname "$0")" && pwd)
# DEST can be overridden (scripts/liberalis-upgrade-1.1.sh installs straight to /).
DEST=${DEST:-$(cd "$SRC/.." && pwd)/branding/rootfs}

install -D -m 0755 "$SRC/src/liberalis-welcome"        "$DEST/usr/bin/liberalis-welcome"
install -D -m 0755 "$SRC/src/liberalis-welcome-helper" "$DEST/usr/libexec/liberalis/liberalis-welcome-helper"
install -D -m 0644 "$SRC/src/catalog.py"               "$DEST/usr/share/liberalis-welcome/catalog.py"
install -D -m 0644 "$SRC/data/liberalis-welcome.desktop"            "$DEST/usr/share/applications/liberalis-welcome.desktop"
install -D -m 0644 "$SRC/data/liberalis-welcome-autostart.desktop"  "$DEST/etc/xdg/autostart/liberalis-welcome.desktop"
install -D -m 0644 "$SRC/data/org.liberalis.welcome.policy"         "$DEST/usr/share/polkit-1/actions/org.liberalis.welcome.policy"
install -D -m 0644 "$SRC/data/RPM-GPG-KEY-terra45"                              "$DEST/usr/share/liberalis-welcome/RPM-GPG-KEY-terra45"
install -D -m 0644 "$SRC/data/RPM-GPG-KEY-rpmfusion-free-fedora-2020"            "$DEST/usr/share/liberalis-welcome/RPM-GPG-KEY-rpmfusion-free-fedora-2020"
install -D -m 0644 "$SRC/data/RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020"         "$DEST/usr/share/liberalis-welcome/RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020"
install -D -m 0644 "$SRC/data/checkmark.svg"                                     "$DEST/usr/share/liberalis-welcome/checkmark.svg"
install -D -m 0644 "$SRC/data/radio-dot.svg"                                      "$DEST/usr/share/liberalis-welcome/radio-dot.svg"
install -D -m 0644 "$SRC/data/RPM-GPG-KEY-copr-shdwchn10-ryzenadj"                "$DEST/usr/share/liberalis-welcome/RPM-GPG-KEY-copr-shdwchn10-ryzenadj"
# CPU undervolt (opt-in; inert until `liberalis-undervolt set` writes /etc/liberalis/undervolt.conf)
install -D -m 0755 "$SRC/src/liberalis-undervolt"              "$DEST/usr/bin/liberalis-undervolt"
install -D -m 0644 "$SRC/data/liberalis-undervolt.service"     "$DEST/usr/lib/systemd/system/liberalis-undervolt.service"
install -D -m 0755 "$SRC/data/liberalis-undervolt.sleep"       "$DEST/usr/lib/systemd/system-sleep/liberalis-undervolt"
# Menu entry template: liberalis-undervolt menu-sync (run at boot by
# liberalis-apply-branding) copies it to /usr/local/share/applications only on
# a supported CPU, or while an undervolt is configured.
install -D -m 0644 "$SRC/data/liberalis-undervolt.desktop"     "$DEST/usr/share/liberalis-welcome/liberalis-undervolt.desktop"
rm -f "$DEST/usr/share/applications/liberalis-undervolt.desktop"
install -D -m 0644 "$SRC/data/undervolt-generations.tsv"      "$DEST/usr/share/liberalis-welcome/undervolt-generations.tsv"
# V1.1: kernel helper (boot previous kernel, OGC removal, staggering status)
install -D -m 0755 "$SRC/src/liberalis-kernel"                "$DEST/usr/bin/liberalis-kernel"
# V1.1: browser vendors' signing keys (checked by fingerprint in the helper)
for k in "$SRC"/data/browser-keys/*; do
    install -D -m 0644 "$k" "$DEST/usr/share/liberalis-welcome/browser-keys/$(basename "$k")"
done
# V1.2.2: shared look (liberalis_ui) and the Liberalis Power app
install -D -m 0644 "$SRC/src/liberalis_ui.py"                 "$DEST/usr/share/liberalis-welcome/liberalis_ui.py"
install -D -m 0755 "$SRC/src/liberalis-power-gui"             "$DEST/usr/bin/liberalis-power-gui"
install -D -m 0644 "$SRC/data/liberalis-power.desktop"        "$DEST/usr/share/applications/liberalis-power.desktop"
install -D -m 0644 "$SRC/data/org.liberalis.power.policy"     "$DEST/usr/share/polkit-1/actions/org.liberalis.power.policy"
install -D -m 0644 "$SRC/data/liberalis-power.svg"            "$DEST/usr/share/icons/hicolor/scalable/apps/liberalis-power.svg"
for sz in 16 22 24 32 48 64 128 256 512; do
    install -D -m 0644 "$SRC/data/liberalis-power-icons/$sz.png" "$DEST/usr/share/icons/hicolor/${sz}x${sz}/apps/liberalis-power.png"
done
echo "Synced welcome app into $DEST"
