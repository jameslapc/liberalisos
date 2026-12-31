
%packages
# install env-group to resolve RhBug:1891500
@^kde-desktop-environment

@firefox
# LIBERALIS V1.1 (2026-11-15): the optional groups @kde-apps, @kde-media,
# @kde-pim and @libreoffice are replaced by explicit package lists, so the
# apps we asked to drop are simply never requested. They are marked
# default="true" in the kde-desktop-environment optionlist, so Anaconda
# installs them with the environment unless the group itself is excluded
# (-@group, same as -@admin-tools below). Excluding single group members with
# "-pkg" is what makes anaconda 45.30 fail with "matches only excluded
# packages" (see PROVENANCE.md). Members from F45 comps
# (comps-Everything.x86_64, fedora 45 release, checked 2026-11-15):
#   kde-apps : kcalc keditbookmarks kmahjongg kmines kmouth kpat krdc krusader
#              ktorrent neochat okular qrca skanpage
#   kde-media: digikam dragon elisa-player gwenview k3b kamera kamoso kolourpaint
#   kde-pim  : akregator kaddressbook kleopatra kmail kontact korganizer
# Dropped: KDE games (kmahjongg kmines kpat), KMouth, Krusader, KTorrent,
# NeoChat, Qrca, digiKam, K3b, Kamoso, all of @kde-pim, and LibreOffice
# (now an opt-in in Liberalis Welcome). Kept: Remote Desktop (krdc here;
# krfb + krdp come from @kde-desktop) and the rest.
-@kde-apps
-@kde-media
-@kde-pim
-@libreoffice
# @kde-apps (kept members)
kcalc
keditbookmarks
krdc
okular
skanpage
# @kde-media (kept members)
dragon
elisa-player
gwenview
kamera
kolourpaint
# LIBERALIS: @kde-spin-initial-setup removed, the group no longer exists on F45

fedora-release-kde

-@admin-tools

# drop tracker stuff pulled in by gtk3 (pagureio:fedora-kde/SIG#124)
-tracker-miners
-tracker

# Not needed on desktops. See: https://pagure.io/fedora-kde/SIG/issue/566
-mariadb-server-utils

### The KDE-Desktop

# fedora-specific packages
# LIBERALIS: plasma-welcome-fedora removed (Fedora intro page, Fedora third-party
# repo page); we ship our own intro-customization.desktop for plasma-welcome

### fixes

# minimal localization support - allows installing the kde-l10n-* packages
kde-l10n

# Additional packages that are not default in kde-* groups, but useful
fuse
mediawriter

### space issues
# LIBERALIS: -ktorrent removed, F45 anaconda fails on "matches only excluded packages"
# LIBERALIS: -digikam removed, F45 anaconda fails on "matches only excluded packages"
-kipi-plugins			# ~8 megs + drags in Marble
# LIBERALIS: -krusader removed, F45 anaconda fails on "matches only excluded packages"
# LIBERALIS: -k3b removed, F45 anaconda fails on "matches only excluded packages"

## avoid serious bugs by omitting broken stuff

%end
