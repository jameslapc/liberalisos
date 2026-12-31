# =============================================================================
# liberalis-v1.ks: LiberalisOS, V1 "vanilla" live ISO kickstart
#                  (build V1.2.3, 2026-11-15; file name kept so paths stay stable)
# =============================================================================
# Fedora repos only (fedora + updates). No COPR, no RPM Fusion, no Terra.
# Target: Fedora 45 (current stable since 2026-11-03), x86_64.
#
# Build (on a Fedora 45 host, as root): see README.md, or just run
#     sudo ./scripts/build.sh
# which stages branding/, flattens this file with ksflatten, validates it with
# ksvalidator, and runs livemedia-creator --no-virt --make-iso.
#
# The Fedora base kickstarts are vendored in ./fedora-kickstarts-f43/ because
# Fedora retired fedora-kickstarts (images moved to kiwi) and the
# /usr/share/spin-kickstarts/ files are no longer shipped for Fedora 45.
# %include paths are resolved relative to this file.
#
# Name: always "LiberalisOS".
# ASUS / ROG / Zephyrus are used only descriptively. ASUS tooling lives in the
# optional overlay liberalis-v1-asus.ks, not here.
# Optional Terra / RPM Fusion tools are offered at first login by
# liberalis-welcome (branding/rootfs); they are not pre-installed here.
# =============================================================================

# ---- Ship current (V1.1) ------------------------------------------------------
# V1 came out 656 packages behind Fedora 45 updates (stock 7.2 kernel; the
# first `dnf upgrade` pulled 7.3.3 and Wi-Fi/audio broke until everything else
# was upgraded too). The vendored fedora-repo-not-rawhide.ks already declares
# `repo --name=updates`, but a repo whose name matches one already configured
# on the build host (Fedora hosts ship fedora.repo/fedora-updates.repo with ids
# "fedora" and "updates") can be skipped by Anaconda as a duplicate. A uniquely
# named copy makes sure the build always resolves against Fedora 45 updates.
# scripts/build.sh checks the result (newest kernel-core in updates vs. the
# image's kernel, from /usr/share/liberalis/build-manifest.txt).
repo --name=liberalis-f45-updates --mirrorlist=https://mirrors.fedoraproject.org/mirrorlist?repo=updates-released-f$releasever&arch=$basearch

# ---- DESKTOP BASE: pick exactly ONE include --------------------------------
# DEFAULT: KDE Plasma live (Fedora KDE Plasma Desktop package set)
%include fedora-kickstarts-f43/fedora-live-kde.ks
# To use GNOME (Fedora Workstation) instead, comment the line above, uncomment
# the next line, AND set LIBERALIS_VARIANT_ID=workstation in the %post below.
#%include fedora-kickstarts-f43/fedora-live-workstation.ks
# -----------------------------------------------------------------------------

# Live-image defaults inherited from fedora-live-base.ks: en_US.UTF-8, US
# keyboard, US/Eastern timezone, SELinux enforcing, firewall on. These only
# affect the live session; the installer asks the user on install.
# OPEN QUESTION: different live-session timezone? e.g.
#timezone America/Chicago

%packages
# ---- Laptop / hardware support (all from Fedora repos) ----------------------
# Firmware (most are already pulled in by linux-firmware; listed explicitly so
# a comps change cannot silently drop them)
linux-firmware
amd-gpu-firmware
amd-ucode-firmware
intel-gpu-firmware
nvidia-gpu-firmware
microcode_ctl
iwlwifi-mvm-firmware
mt7xxx-firmware
realtek-firmware
atheros-firmware
brcmfmac-firmware
alsa-sof-firmware
# Cirrus Logic CS35L41 speaker amps, used in many ASUS ROG/Zephyrus laptops
cirrus-audio-firmware

# Firmware updates (LVFS) and power management
fwupd
# Fedora 41+ ships tuned + tuned-ppd as the power-profiles service.
# tuned-ppd provides the power-profiles-daemon D-Bus API, so KDE/GNOME power
# profile switching works. Do not install both.
tuned
tuned-ppd
-power-profiles-daemon
# Intel-only thermal daemon; exits on AMD systems
thermald
upower
powertop
# V1.2: `iw` sets Wi-Fi power save in the liberalis-battery TuneD profile
# (/usr/libexec/liberalis/liberalis-tuned-devices).
iw
# V1.2.1: fuser, so the dGPU battery cutoff can check nothing uses the GPU.
psmisc

# Hybrid graphics: "launch with dedicated GPU" in KDE/GNOME
switcheroo-control
# Thunderbolt/USB4, fingerprint reader, ambient-light/rotation sensors
bolt
fprintd
fprintd-pam
iio-sensor-proxy

# Diagnostics
lm_sensors
nvtop
nvme-cli
smartmontools
pciutils
usbutils
dmidecode

# ---- Installer --------------------------------------------------------------
# Fedora 45's KDE live image uses the Anaconda Web UI (see fedora-kde.conf).
anaconda-webui

# ---- Branding build-time helpers (used by %post) ----------------------------
# grub2-mkfont builds the GRUB theme's .pf2 fonts from DejaVu
grub2-tools-extra
dejavu-sans-fonts
dejavu-sans-mono-fonts

# ---- VM test helpers (fine to drop later) -----------------------------------
qemu-guest-agent
spice-vdagent

# ---- First-boot welcome app (opt-in Terra / RPM Fusion add-ons) -------------
# The app itself is copied from branding/rootfs (see welcome/). These packages
# are needed to run it: PySide6 for the Qt UI, polkit/pkexec for the helper,
# mokutil so the UI can tell whether Secure Boot is on (NVIDIA option).
python3-pyside6
polkit
mokutil

# ---- Fastfetch (branded system-wide config in branding/rootfs) --------------
# /etc/fastfetch/config.jsonc uses the ASCII mark; -c image uses the PNG mark.
fastfetch


# ---- Crash reporting: nothing goes to Red Hat / Fedora ----------------------
# Fedora KDE's kde-desktop group installs abrt-desktop by default (F45 comps),
# which pulls the ABRT daemon, gnome-abrt and libreport-fedora /
# libreport-plugin-bugzilla / -ureport (reports to Red Hat Bugzilla and
# retrace.fedoraproject.org). Liberalis is not Fedora, so drop that stack.
# Reverse deps checked in F45 fedora+updates metadata (2026-11-14): nothing
# outside abrt-* requires or recommends these. KDE's own crash handler
# (plasma-drkonqi, reports go to bugs.kde.org, i.e. KDE upstream) stays.
# libreport-plugin-bugzilla stays only because anaconda-core ->
# libreport-anaconda requires it; the installer's bug-report UI is already
# removed (liberalis-brand-anaconda-webui). Bug reports for Liberalis:
# BUG_REPORT_URL in /usr/share/liberalis/os-release.
# V1.1: abrt-desktop is a default member of the mandatory @kde-desktop group,
# so "-abrt-desktop" here stops anaconda 45.30 ("Argument 'abrt-desktop'
# matches only excluded packages", found in the 2026-11-15 test build). The
# ABRT stack is removed in %post instead ("Group-default packages we drop").
# abrt-desktop hard-requires abrt-gui, gnome-abrt, libreport-fedora and
# libreport-plugin-ureport, so those cannot be excluded here either (second
# test build, same day); the %post block removes them all. Only abrt-cli is
# not needed by anything and stays excluded.
-abrt-cli

# ---- App trim (V1.1, 2026-11-15) ----------------------------------------
# The optional KDE groups are now explicit lists in
# fedora-kickstarts-f43/fedora-kde-common.ks (games, KMouth, Qrca, NeoChat,
# Krusader, KTorrent, K3b, digiKam, Kamoso, KDE PIM and LibreOffice dropped).
# Akonadi is a default member of the mandatory @kde-desktop group; with KDE PIM
# gone nothing on the image needs it (F45 reverse deps checked 2026-11-15: only
# PIM apps/libs require akonadi-server), and akonadi-server-mysql drags in
# MariaDB server. It cannot be excluded here ("-akonadi-server" makes anaconda
# 45.30 stop with "matches only excluded packages", because the group asks for
# it), so %post removes it. See "Group-default packages we drop" in %post.
# LibreOffice: opt-in in Liberalis Welcome (helper ID "libreoffice").
# Firefox stays on the ISO (live session browser); Welcome offers Waterfox,
# Brave or Chromium and can remove Firefox if the user asks.

# ---- Gaming: NOT preinstalled (2026-11-14) -----------------------------
# Steam is an opt-in in Liberalis Welcome (RPM Fusion nonfree, enabled only
# when ticked); it pulls GameMode, Gamescope and MangoHud as weak deps.
# Do not add steam here.

# ---- CANDIDATES, not enabled (to decide; all are in Fedora repos) -----
#gamemode
#mangohud
#gamescope
#vulkan-tools
#lutris
#htop

# ---- PUBLIC RELEASE ONLY (untested) -----------------------------------------
# Fedora's Remix rules: a redistributed remix that adds non-Fedora software
# must remove fedora-logos / fedora-release / fedora-release-notes and use
# generic-* or its own packages. For private V1 testing we keep Fedora's.
# The proper fix is our own liberalis-logos / liberalis-release RPMs (README).
#-fedora-logos
#generic-logos
%end


# =============================================================================
# %post --nochroot: copy the branding overlay from the build host into the image
# =============================================================================
# scripts/build.sh stages ./branding/rootfs to /var/tmp/liberalis-build/rootfs
# before calling livemedia-creator. Files dropped this way are NOT owned by any
# RPM. That is acceptable for V1; the long-term fix is liberalis-release /
# liberalis-logos RPMs (see packaging/ and README).
%post --nochroot --erroronfail
set -e
STAGE=/var/tmp/liberalis-build/rootfs
ROOT="${ANA_INSTALL_PATH:-${INSTALL_ROOT:-/mnt/sysroot}}"
if [ ! -d "$STAGE" ]; then
    echo "ERROR: branding stage $STAGE missing. Run scripts/build.sh (or copy branding/rootfs there)." >&2
    exit 1
fi
echo "Copying Liberalis branding overlay into $ROOT"
# Copy contents (files end up owned by root because the build runs as root)
cp -r --preserve=mode,timestamps "$STAGE/." "$ROOT/"
%end


# =============================================================================
# %post (chroot): apply branding inside the image
# =============================================================================
%post --erroronfail
set -e

# ---- Variant: must match the %include chosen at the top ---------------------
LIBERALIS_VARIANT_ID=kde
LIBERALIS_VARIANT="KDE Plasma"
#LIBERALIS_VARIANT_ID=workstation
#LIBERALIS_VARIANT="GNOME"

# Identity source files ship in /usr/share/liberalis/ (from branding/rootfs).
# Edit NAME / VERSION / codename there, not here.
sed -i -e "s|^VARIANT=.*|VARIANT=\"${LIBERALIS_VARIANT}\"|" \
       -e "s|^VARIANT_ID=.*|VARIANT_ID=${LIBERALIS_VARIANT_ID}|" \
       /usr/share/liberalis/os-release

# ---- /etc/os-release and /etc/system-release ---------------------------------
# fedora-release-common owns both as symlinks into /usr/lib. We replace them with
# real files (systemd reads /etc/os-release first) and leave Fedora's
# /usr/lib/os-release and /etc/fedora-release alone. A fedora-release update
# puts the symlinks back; liberalis-os-release.path re-applies ours.
# Anaconda derives the installer product name from /etc/system-release
# ("LiberalisOS" / "1") and GRUB_DISTRIBUTOR from the same file.
# Hostname: DEFAULT_HOSTNAME in os-release (systemd uses it when /etc/hostname
# is absent), so we do not write /etc/hostname here.
/usr/libexec/liberalis/liberalis-fix-os-release
systemctl enable liberalis-os-release.service liberalis-os-release.path
systemctl enable liberalis-grub-theme.service
systemctl enable liberalis-branding.service
# Full (unfiltered) Flathub as a system remote on first boot. Fedora's
# fedora-flathub-remote only adds Flathub after the third-party opt-in, which
# lived in plasma-welcome-fedora (removed). Undo: flatpak remote-delete flathub
systemctl enable liberalis-flathub.service
# Laptop-first, one store: disable (not delete) Fedora's OCI Flatpak remotes
# (fedora, fedora-testing) on first boot so Discover shows Flathub only.
# Undo: sudo flatpak remote-modify --system --enable fedora
systemctl enable liberalis-flatpak-fedora-off.service

# ---- V1.2 battery update ---------------------------------------------------------
# liberalis-power-source.service: picks the TuneD device profile
# (liberalis-battery / liberalis-ac) and caps CPU boost on battery, at boot,
# on plug/unplug (90-liberalis-power-source.rules) and after resume. It only
# acts while asusctl manages power (the ASUS overlay); with tuned-ppd in
# charge it does nothing. Per-user liberalis-power-session.service pauses
# Baloo on battery (60 Hz on battery is opt-in: liberalis-power refresh on).
systemctl enable liberalis-power-source.service
# V1.2.1 dGPU battery cutoff: opt-in and OFF (Liberalis Power > GPU or
# `sudo liberalis-power dgpu-cutoff on`). The unit is enabled so that, once
# switched on, the GPU is brought back at boot on AC and at every shutdown;
# while off it does nothing.
systemctl enable liberalis-dgpu-cutoff.service
# V1.2.6.3: persist dgpu_disable=0 early at shutdown (with root-port wake), so a
# battery shutdown after a cut does not stall ~20 s. No-op unless the system is stopping.
systemctl enable liberalis-dgpu-pre-shutdown.service
systemctl --global enable liberalis-power-session.service
# V1.2.2 "Desktop on Radeon only" ships OFF: /etc/xdg/plasma-workspace/env/
# liberalis-desktop-radeon.sh does nothing until /etc/liberalis/desktop-radeon
# says "on" (Liberalis Power > GPU or `sudo liberalis-power desktop-radeon on`).
# Stratis storage daemon: unused (Btrfs default); disabled, not masked, so the
# installer or a user can still start it through D-Bus if they ever need it.
systemctl disable stratisd.service >/dev/null 2>&1 || true
# Bluetooth off at boot by default (BlueZ AutoEnable=false + KDE bluedevil
# launchState=disable); "Turn on Bluetooth at boot" in Liberalis Welcome.
/usr/libexec/liberalis/liberalis-bluetooth-boot default

# ---- Icons, GSettings defaults (GNOME wallpaper; harmless on KDE) ------------
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
glib-compile-schemas /usr/share/glib-2.0/schemas

# ---- Anaconda branding --------------------------------------------------------
# GTK UI: /etc/anaconda/profile.d/liberalis-*.conf -> liberalis.css + pixmaps.
# Web UI (what the F45 KDE live image runs): title = os-release PRETTY_NAME;
# header colors + logo = /usr/share/cockpit/branding/liberalis/branding.css
# (cockpit-ws picks branding/<os-release ID> before Fedora's dirs; it is a
# complete file, nothing is copied from branding/fedora any more). It also
# hides the Red Hat Bugzilla "Report issue" UI. Fedora-hardcoded strings in the
# JS bundle are patched by this script: feedback link/QR -> liberalislinux.org,
# "Reinstall Fedora" option disabled, "Welcome to Fedora Linux" and the disk
# space hint renamed (exact-match, idempotent, skips anything it doesn't find).
# Only the live image matters: the installer never runs on the installed system.
/usr/libexec/liberalis/liberalis-brand-anaconda-webui

# ---- GRUB theme -----------------------------------------------------------------
# Stage the theme + .pf2 fonts in the image's /boot/grub2/themes/liberalis.
# Anaconda rewrites /etc/default/grub at install time, so GRUB_THEME and
# GRUB_TERMINAL_OUTPUT=gfxterm are (re)applied by liberalis-grub-theme.service
# on the installed system's first boot (it also runs grub2-mkconfig).
# The live ISO's own boot menu reuses this staged copy: scripts/build.sh passes
# --lorax-templates lorax-templates/99-liberalis, whose live/x86.tmpl copies
# /boot/grub2/themes/liberalis into the ISO (BIOS and UEFI both read it there).
/usr/libexec/liberalis/liberalis-apply-grub-theme --no-mkconfig

# ---- Replace Fedora logos/defaults inside Fedora-owned packages -----------------
# Look-and-feel (+ Fedora's re-skinned as Liberalis variants), lock/login/
# plasma-setup wallpaper (Default symlink, plasmalogin defaults), start-here
# icons, About-this-System logo, installer icon, Plymouth watermark. The same
# script re-runs on every boot (liberalis-branding.service, before the login
# screen and plasma-setup) so a Fedora package update gets re-branded.
# Long-term: liberalis-logos RPM.
/usr/libexec/liberalis/liberalis-apply-branding

# ---- Group-default packages we drop (V1.1) ----------------------------------------
# Default members of mandatory comps groups cannot be excluded in %packages
# (anaconda 45.30 treats that as fatal), so remove them here, offline
# (--disablerepo='*': nothing is downloaded). dnf also removes anything that
# depends on them and their now-unused dependencies (MariaDB server for
# akonadi-server-mysql). Reverse deps checked in F45 metadata (2026-11-15):
# only abrt-* / KDE PIM packages, none of which are on the image.
#   abrt stack: nothing goes to Red Hat / Fedora (see %packages)
#   akonadi:    KDE PIM storage; KDE PIM is not on the image (app trim)
LIBERALIS_DROP=""
# (Removing "abrt" also removes the abrt-addon-* / abrt-dbus packages that
# require it; abrt-libs etc. go as unused dependencies.)
for p in abrt-desktop abrt-cli abrt-gui abrt gnome-abrt libreport-fedora libreport-plugin-ureport \
         akonadi-server akonadi-server-mysql; do
    rpm -q "$p" >/dev/null 2>&1 && LIBERALIS_DROP="$LIBERALIS_DROP $p"
done
if [ -n "$LIBERALIS_DROP" ]; then
    echo "Removing group-default packages:$LIBERALIS_DROP"
    # shellcheck disable=SC2086
    dnf5 -y --disablerepo='*' remove $LIBERALIS_DROP || echo "WARNING: could not remove:$LIBERALIS_DROP"
fi

# ---- Build manifest (V1.1): lets scripts/build.sh prove the ISO is current ----
install -d -m 0755 /usr/share/liberalis
rpm -qa --qf '%{NAME}\t%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /usr/share/liberalis/build-manifest.txt
echo "Liberalis build manifest: $(wc -l < /usr/share/liberalis/build-manifest.txt) packages, kernel-core $(rpm -q --qf '%{VERSION}-%{RELEASE}' kernel-core | tail -n 1)"

# ---- Kernel staggering (V1.1 prep): shipped INERT ----------------------------------
# /usr/share/liberalis/kernel-staggering/ holds the draft repo + dnf override
# (disabled, placeholder URL, see docs/kernel-staggering.md). Nothing here
# changes where kernels come from: Fedora updates stay the kernel source.

# ---- SELinux labels for everything copied from the build host --------------------
restorecon -R /etc/anaconda /etc/xdg/kscreenlockerrc /etc/xdg/autostart /etc/os-release /etc/system-release \
    /usr/share/liberalis /usr/share/liberalis-welcome /usr/share/anaconda/pixmaps /usr/share/cockpit/branding/liberalis /usr/share/cockpit/anaconda-webui \
    /usr/share/backgrounds/liberalis /usr/share/wallpapers /usr/share/icons/hicolor /usr/lib/plasmalogin \
    /usr/share/applications /usr/share/polkit-1 /usr/share/plasma /usr/share/plymouth /usr/share/pixmaps /etc/xdg /usr/share/doc/liberalis-release \
    /usr/libexec/liberalis /usr/bin/liberalis-welcome /usr/bin/liberalis-power-gui /usr/bin/liberalis-undervolt /usr/bin/liberalis-kernel /usr/lib/systemd/system \
    /usr/lib/systemd/system-sleep /usr/share/dnf5/repos.override.d /usr/share/dnf5/libdnf.conf.d \
    /usr/bin/liberalis-power /usr/lib/tuned/profiles /usr/lib/udev/rules.d /usr/lib/systemd/user /usr/lib/systemd/user-preset \
    /usr/lib/systemd/system-preset /etc/bluetooth /etc/liberalis /etc/systemd/user \
    /boot/grub2/themes 2>/dev/null || true

echo "LiberalisOS branding applied:"
cat /etc/os-release
%end
