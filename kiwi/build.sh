#!/bin/bash
# Build a LiberalisOS live ISO with KIWI, the way Fedora builds its own.
# Run on Fedora 45 x86_64 as root.
#   sudo dnf install kiwi kiwi-systemdeps distribution-gpg-keys
#   sudo ./build.sh                 # KDE-Live (vanilla)
#   sudo ./build.sh KDE-ASUS-Live   # + Terra/OGC ASUS tools
#   sudo ./build.sh GNOME-Live
# Add --isolated as 2nd arg to build inside a kiwi "boxbuild" VM (needs kiwi-boxed-plugin).
set -euo pipefail
cd "$(dirname "$0")"
PROFILE=${1:-KDE-Live}
ISOLATED=${2:-}
./prepare.sh
OUT=${OUT:-/var/tmp/liberalis-kiwi/${PROFILE}}
rm -rf "$OUT" "$OUT-build"
./kiwi-build ${ISOLATED:+--isolated} \
	--kiwi-file=Liberalis.kiwi \
	--image-type=iso \
	--image-profile="$PROFILE" \
	--image-release=0 \
	--output-dir="$OUT"
ls -l "$OUT"
