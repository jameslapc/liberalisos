#!/bin/bash
# Assemble the generated parts of the KIWI description:
#   root/      = upstream root overlay (root-upstream/) + ../branding/rootfs
#   config.sh  = upstream Fedora config.sh (minus its final "exit 0")
#                + liberalis/config-liberalis.sh + "exit 0"
# Re-run after changing branding/ or liberalis/config-liberalis.sh.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf root
mkdir -p root
cp -a root-upstream/. root/
cp -a ../branding/rootfs/. root/
{
	sed '$!b; /^exit 0$/d' upstream/config.sh
	echo
	cat liberalis/config-liberalis.sh
	echo
	echo "exit 0"
} > config.sh
chmod 0755 config.sh
echo "prepared: root/ ($(find root -type f | wc -l) files) and config.sh"
