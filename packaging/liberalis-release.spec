# DRAFT, not built or tested. This is the long-term replacement for the
# %post --nochroot file drops in liberalis-v1.ks. With RPMs, every file has an
# owner, updates replace files cleanly, `rpm -V` works, and the kickstart only
# needs `liberalis-release` / `liberalis-logos` in %packages (served from a
# local or COPR repo).
#
# Source0 = tarball of branding/rootfs:
#   tar -C branding -czf liberalis-branding-1.tar.gz --transform 's,^rootfs,liberalis-branding-1,' rootfs
#
# Phase 1 (this draft): ship alongside fedora-release / fedora-logos; keep the
#   /etc/os-release override via liberalis-os-release.path.
# Phase 2 (before any public release, per Fedora's Remix guidelines): make
#   liberalis-release provide system-release / system-release(releasever) and
#   own /etc/os-release itself, conflicting with fedora-release*; make
#   liberalis-logos Provide system-logos and Obsolete fedora-logos (the model is
#   generic-release / generic-logos in Fedora). This needs care: many Fedora
#   packages Require fedora-release-* edition packages.

Name:           liberalis-release
Version:        45
Release:        0.1%{?dist}
Summary:        LiberalisOS release files
License:        GPL-3.0-or-later
URL:            https://liberalislinux.org/
Source0:        liberalis-branding-%{version}.tar.gz
BuildArch:      noarch
BuildRequires:  systemd-rpm-macros
Requires:       liberalis-logos = %{version}-%{release}
Requires:       grub2-tools-extra
# V1.2: TuneD device profiles + Wi-Fi power save (never tuned-ppd here)
Requires:       tuned
Requires:       iw
# V1.2.1: fuser for the dGPU battery cutoff busy check
Requires:       psmisc
Requires:       dejavu-sans-fonts
Requires:       dejavu-sans-mono-fonts
Recommends:     fastfetch

%description
Identity files for LiberalisOS: os-release, system-release, Anaconda
profiles, first-boot GRUB theme service, release notes and trademark notices.

%package -n liberalis-logos
Summary:        LiberalisOS artwork
License:        GPL-3.0-or-later

%description -n liberalis-logos
Logos, icons, wallpapers, Anaconda pixmaps and the GRUB theme for LiberalisOS.

%prep
%autosetup -n liberalis-branding-%{version}

%build
# nothing to build; the art is pre-rendered by scripts/gen-branding.py

%install
cp -a . %{buildroot}/

%post
/usr/libexec/liberalis/liberalis-fix-os-release || :
%systemd_post liberalis-os-release.service liberalis-os-release.path liberalis-grub-theme.service

%preun
%systemd_preun liberalis-os-release.service liberalis-os-release.path liberalis-grub-theme.service

%files
%{_sysconfdir}/anaconda/profile.d/liberalis-*.conf
%config(noreplace) %{_sysconfdir}/xdg/kscreenlockerrc
%{_sysconfdir}/fastfetch/
%{_datadir}/liberalis/os-release
%{_datadir}/liberalis/system-release
%{_datadir}/liberalis/TRADEMARKS
%{_libexecdir}/liberalis/
%{_unitdir}/liberalis-*.service
%{_unitdir}/liberalis-*.path
# V1.2.1 dGPU battery cutoff retry timer
%{_unitdir}/liberalis-*.timer
# V1.2 battery update
%{_bindir}/liberalis-power
%{_datadir}/liberalis/power.conf
%{_prefix}/lib/tuned/profiles/liberalis-battery/
%{_prefix}/lib/tuned/profiles/liberalis-ac/
%{_udevrulesdir}/90-liberalis-power-source.rules
# V1.2.6.1: hide the phantom NVIDIA backlight
%{_udevrulesdir}/99-liberalis-nvidia-backlight.rules
%{_userunitdir}/liberalis-power-session.service
%{_userpresetdir}/80-liberalis.preset
%{_prefix}/lib/systemd/system-sleep/liberalis-power-source
%{_presetdir}/80-liberalis.preset
# V1.2.2 Desktop on Radeon only (login env script + good-login marker)
%{_sysconfdir}/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh
%{_sysconfdir}/xdg/autostart/liberalis-desktop-gpu-ok.desktop
%{_datadir}/glib-2.0/schemas/99_liberalis.gschema.override
%{_datadir}/plasma/shells/org.kde.plasma.desktop/contents/updates/zz-liberalis-wallpaper.js
%doc %{_docdir}/liberalis-release/

%files -n liberalis-logos
%{_datadir}/liberalis/logos/
%{_datadir}/liberalis/fastfetch/
%{_datadir}/liberalis/grub-theme/
%{_datadir}/anaconda/pixmaps/liberalis/
%{_datadir}/cockpit/branding/liberalis/
%{_datadir}/backgrounds/liberalis/
%{_datadir}/wallpapers/Liberalis/
%{_datadir}/gnome-background-properties/liberalis.xml
%{_datadir}/icons/hicolor/*/apps/liberalis-logo.*
%{_datadir}/pixmaps/liberalis-logo*.png

%changelog
* Sat Nov 14 2026 LiberalisOS project - 1-0.1
- Draft spec
