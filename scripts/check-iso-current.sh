#!/bin/bash
# Check that a built Liberalis ISO was resolved against Fedora updates.
#   ./scripts/check-iso-current.sh /var/tmp/liberalis-iso/Liberalis-...iso [45]
# Reads /usr/share/liberalis/build-manifest.txt out of the live squashfs and
# compares its kernel-core with the newest kernel-core in Fedora updates.
# Uses xorriso + unsquashfs (no root, no loop mounts); falls back to loop
# mounts as root when those tools are missing.
# Exit 0 = current, 1 = stale, 2 = cannot check.
set -uo pipefail
ISO=${1:?usage: $0 <iso> [releasever]}
REL=${2:-45}
REL_MAN=usr/share/liberalis/build-manifest.txt
T=$(mktemp -d)
# shellcheck disable=SC2329  # called by the EXIT trap
cleanup() { umount "$T/root" "$T/sq" "$T/iso" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
MAN="$T/manifest.txt"

if command -v xorriso >/dev/null && command -v unsquashfs >/dev/null; then
  xorriso -osirrox on -indev "$ISO" -extract /LiveOS/squashfs.img "$T/squashfs.img" >/dev/null 2>&1 \
    || { echo "cannot read LiveOS/squashfs.img from the ISO"; exit 2; }
  if unsquashfs -cat "$T/squashfs.img" "$REL_MAN" > "$MAN" 2>/dev/null && [ -s "$MAN" ]; then
    :
  elif unsquashfs -d "$T/x" "$T/squashfs.img" LiveOS/rootfs.img >/dev/null 2>&1 && command -v debugfs >/dev/null; then
    debugfs -R "cat /$REL_MAN" "$T/x/LiveOS/rootfs.img" > "$MAN" 2>/dev/null
  fi
else
  [ "$(id -u)" = 0 ] || { echo "install xorriso + squashfs-tools, or run as root (loop mounts)"; exit 2; }
  mkdir -p "$T/iso" "$T/sq" "$T/root"
  mount -o loop,ro "$ISO" "$T/iso" || exit 2
  mount -o loop,ro "$T/iso/LiveOS/squashfs.img" "$T/sq" || exit 2
  if [ -f "$T/sq/LiveOS/rootfs.img" ]; then
    mount -o loop,ro "$T/sq/LiveOS/rootfs.img" "$T/root" || exit 2
  else
    mount --bind "$T/sq" "$T/root" || exit 2
  fi
  cp "$T/root/$REL_MAN" "$MAN" 2>/dev/null
fi
[ -s "$MAN" ] || { echo "no build manifest in the image"; exit 2; }
echo "Packages in image: $(wc -l < "$MAN")"
IMG_K=$(awk -F'\t' '$1=="kernel-core"{print $2}' "$MAN" | sed 's/^[0-9]*://' | sort -V | tail -n 1)
NEW_K=$(dnf5 -q --refresh --releasever="$REL" --repo=updates \
          repoquery --latest-limit=1 --arch=x86_64 --qf '%{version}-%{release}.%{arch}\n' kernel-core 2>/dev/null | tail -n 1)
echo "kernel-core in image:   ${IMG_K:-?}"
echo "kernel-core in updates: ${NEW_K:-?}"
[ -n "$IMG_K" ] && [ -n "$NEW_K" ] || exit 2
if [ "$IMG_K" = "$NEW_K" ]; then echo "OK: the image is current."; exit 0; fi
echo "STALE: the image kernel is not the newest Fedora update."
exit 1
