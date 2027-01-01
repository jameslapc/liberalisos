#!/bin/bash
# Build the LiberalisOS live ISO (build V1.2.2). Run on a Fedora 45 x86_64 host as root.
#
#   sudo ./scripts/build.sh            # vanilla V1 (liberalis-v1.ks)
#   sudo ./scripts/build.sh asus       # V1 + ASUS overlay (liberalis-v1-asus.ks)
#
# Needs: sudo dnf install lorax-lmc-novirt pykickstart
set -euo pipefail
cd "$(dirname "$0")/.."
FLAVOR=${1:-vanilla}
RELEASEVER=${RELEASEVER:-45}
# Project milestone in the ISO file name. The volume ID stays
# Liberalis-45-<TAG>-x86_64 (ISO9660 labels are kept short and dot-free).
BUILD=${BUILD:-V1.2.2}
case "$FLAVOR" in
  vanilla) KS=liberalis-v1.ks;      TAG=KDE ;;
  asus)    KS=liberalis-v1-asus.ks; TAG=KDE-ASUS ;;
  *) echo "usage: $0 [vanilla|asus]"; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
grep -q '^ID=fedora' /etc/os-release || echo "WARNING: not a Fedora host; livemedia-creator needs Fedora."

# Keep branding/rootfs in sync with the canonical welcome/ source.
if [ -x ./welcome/sync-to-rootfs.sh ]; then
  ./welcome/sync-to-rootfs.sh
fi

STAGE=/var/tmp/liberalis-build
OUT=${OUT:-/var/tmp/liberalis-iso}
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -a branding/rootfs "$STAGE/rootfs"
# Liberalis lorax templates (F45 lorax-templates-generic 45.4 + boot menu titles
# and GRUB theme; see lorax-templates/PROVENANCE.md)
cp -a lorax-templates/99-liberalis "$STAGE/lorax-templates"
LORAX_VENDORED=45.4
LORAX_HOST=$(rpm -q --qf '%{VERSION}' lorax 2>/dev/null || true)
if [ -n "$LORAX_HOST" ] && [ "$LORAX_HOST" != "$LORAX_VENDORED" ]; then
  echo "WARNING: host lorax is $LORAX_HOST, lorax-templates/99-liberalis was copied from $LORAX_VENDORED."
  echo "         If the ISO step fails, diff it against /usr/share/lorax/templates.d/99-generic."
fi
chown -R root:root "$STAGE"

FLAT="$STAGE/${KS%.ks}-flat.ks"
ksflatten -v F45 -c "$KS" -o "$FLAT"
ksvalidator -v F45 "$FLAT"

# livemedia-creator --no-virt refuses to run if $OUT already exists
rm -rf "$OUT"
# The Liberalis version tracks Fedora: --releasever (45) is both the boot-menu
# version ("Start LiberalisOS 45") and Anaconda's ANACONDA_PRODUCTVERSION,
# and matches VERSION_ID in branding/rootfs/usr/share/liberalis/os-release.
# --no-virt runs Anaconda directly on this host. SELinux enforcing on the host
# can break it: use `setenforce 0` for the build if it fails with AVC denials.
livemedia-creator \
  --ks "$FLAT" \
  --no-virt \
  --make-iso --iso-only \
  --resultdir "$OUT" \
  --project "LiberalisOS" \
  --releasever "$RELEASEVER" \
  --lorax-templates "$STAGE/lorax-templates" \
  --volid "Liberalis-${RELEASEVER}-${TAG}-x86_64" \
  --iso-name "LiberalisOS-${RELEASEVER}-${TAG}-${BUILD}-x86_64.iso" \
  --macboot \
  --logfile "$OUT-logs/livemedia.log"
ISO="$OUT/LiberalisOS-${RELEASEVER}-${TAG}-${BUILD}-x86_64.iso"
echo "ISO: $ISO ($(du -h "$ISO" | cut -f1))"

# ---- Ship current (V1.1): did the image pick up Fedora updates? -------------
# The kickstart writes /usr/share/liberalis/build-manifest.txt; the newest
# kernel-core in Fedora 45 updates should match the image's kernel-core.
./scripts/check-iso-current.sh "$ISO" "$RELEASEVER"; crc=$?
case $crc in
  0) ;;
  1) echo "WARNING: the ISO is not current (see above). Do not ship it." ;;
  *) echo "NOTE: could not check whether the ISO is current (see above)." ;;
esac
