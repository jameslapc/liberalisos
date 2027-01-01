#!/bin/bash
# Liberalis V1.1 app trim for an existing install: removes the apps V1.1 no
# longer ships. dnf shows the full list and asks before removing anything.
#   sudo ./scripts/liberalis-trim-1.1.sh            # remove (asks first)
#   sudo ./scripts/liberalis-trim-1.1.sh --dry-run  # only list what's installed
# Kept: Remote Desktop (krdc, krfb, krdp), Okular, Gwenview, Elisa, Dragon,
# KCalc, KolourPaint, Skanpage. LibreOffice stays an opt-in in Liberalis Welcome.
set -uo pipefail
APPS=(
  kmahjongg kmines kpat kmouth krusader ktorrent neochat qrca
  digikam k3b kamoso
  akregator kaddressbook kleopatra kmail kontact korganizer
  abrt-desktop abrt-cli abrt-gui abrt gnome-abrt libreport-fedora libreport-plugin-ureport
  akonadi-server akonadi-server-mysql
)
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
FOUND=()
for p in "${APPS[@]}"; do rpm -q "$p" >/dev/null 2>&1 && FOUND+=("$p"); done
LO=$(rpm -qa 'libreoffice*' --qf '%{NAME}\n' | sort -u)
echo "== Installed and not in V1.1:"
for p in "${FOUND[@]}"; do echo "  $p"; done
[ -n "$LO" ] && echo "  libreoffice* ($(echo "$LO" | wc -l) packages)"
[ ${#FOUND[@]} -eq 0 ] && [ -z "$LO" ] && { echo "  nothing, already lean."; exit 0; }
[ "${1:-}" = "--dry-run" ] && { echo "(dry run, nothing removed)"; exit 0; }
# shellcheck disable=SC2086
set -f; dnf remove "${FOUND[@]}" $( [ -n "$LO" ] && echo 'libreoffice*' )
