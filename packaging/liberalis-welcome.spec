# Draft RPM spec for liberalis-welcome. V1 copies the same files via
# branding/rootfs and %post --nochroot; this is the longer-term package.
Name:           liberalis-welcome
Version:        1.2.3
Release:        0.1%{?dist}
Summary:        First-boot opt-in setup for LiberalisOS
License:        GPL-3.0-or-later
URL:            https://liberalislinux.org/
# Source is the welcome/ tree in the Liberalis kickstart project.
BuildArch:      noarch

Requires:       python3 >= 3.12
Requires:       python3-pyside6
Requires:       polkit
Recommends:     mokutil

%description
A small Qt 6 (PySide6) first-login app that offers optional add-ons for
LiberalisOS. Terra (Fyra Labs) and RPM Fusion stay disabled unless
the user opts in. A privileged helper, invoked through pkexec, installs
only a hardcoded whitelist of add-on IDs.

%install
# Expected layout when built from the kickstart tree (paths relative to
# the welcome/ directory after %setup, or copied in by the packager).
install -D -m 0755 src/liberalis-welcome        %{buildroot}%{_bindir}/liberalis-welcome
install -D -m 0755 src/liberalis-welcome-helper %{buildroot}%{_libexecdir}/liberalis/liberalis-welcome-helper
install -D -m 0644 src/catalog.py               %{buildroot}%{_datadir}/liberalis-welcome/catalog.py
install -D -m 0644 src/liberalis_ui.py          %{buildroot}%{_datadir}/liberalis-welcome/liberalis_ui.py
# V1.2.2: Liberalis Power app
install -D -m 0755 src/liberalis-power-gui      %{buildroot}%{_bindir}/liberalis-power-gui
install -D -m 0644 data/liberalis-power.desktop %{buildroot}%{_datadir}/applications/liberalis-power.desktop
install -D -m 0644 data/org.liberalis.power.policy %{buildroot}%{_datadir}/polkit-1/actions/org.liberalis.power.policy
install -D -m 0644 data/liberalis-power.svg     %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/liberalis-power.svg
for sz in 16 22 24 32 48 64 128 256 512; do
    install -D -m 0644 data/liberalis-power-icons/$sz.png %{buildroot}%{_datadir}/icons/hicolor/${sz}x${sz}/apps/liberalis-power.png
done
install -D -m 0644 data/liberalis-welcome.desktop           %{buildroot}%{_datadir}/applications/liberalis-welcome.desktop
install -D -m 0644 data/liberalis-welcome-autostart.desktop %{buildroot}%{_sysconfdir}/xdg/autostart/liberalis-welcome.desktop
install -D -m 0644 data/org.liberalis.welcome.policy        %{buildroot}%{_datadir}/polkit-1/actions/org.liberalis.welcome.policy
install -D -m 0644 data/RPM-GPG-KEY-terra45 %{buildroot}%{_datadir}/liberalis-welcome/RPM-GPG-KEY-terra45
install -D -m 0644 data/RPM-GPG-KEY-rpmfusion-free-fedora-2020 \
    %{buildroot}%{_datadir}/liberalis-welcome/RPM-GPG-KEY-rpmfusion-free-fedora-2020
install -D -m 0644 data/RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020 \
    %{buildroot}%{_datadir}/liberalis-welcome/RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020
install -D -m 0644 data/checkmark.svg %{buildroot}%{_datadir}/liberalis-welcome/checkmark.svg
install -D -m 0644 data/radio-dot.svg %{buildroot}%{_datadir}/liberalis-welcome/radio-dot.svg
# V1.1
install -D -m 0755 src/liberalis-kernel %{buildroot}%{_bindir}/liberalis-kernel
for k in data/browser-keys/*; do
    install -D -m 0644 "$k" %{buildroot}%{_datadir}/liberalis-welcome/browser-keys/$(basename "$k")
done
install -d -m 0755 %{buildroot}%{_localstatedir}/log/liberalis-welcome

%files
%{_bindir}/liberalis-welcome
%{_bindir}/liberalis-kernel
%{_bindir}/liberalis-power-gui
%{_datadir}/applications/liberalis-power.desktop
%{_datadir}/polkit-1/actions/org.liberalis.power.policy
%{_datadir}/icons/hicolor/*/apps/liberalis-power.*
%dir %{_localstatedir}/log/liberalis-welcome
%{_libexecdir}/liberalis/liberalis-welcome-helper
%{_datadir}/liberalis-welcome/
%{_datadir}/applications/liberalis-welcome.desktop
%config(noreplace) %{_sysconfdir}/xdg/autostart/liberalis-welcome.desktop
%{_datadir}/polkit-1/actions/org.liberalis.welcome.policy

%changelog
* Sun Nov 15 2026 LiberalisOS project - 1.2.3-0.1
- V1.2.3: dGPU cutoff stops cardwired so a live unplug can power the NVIDIA GPU off; Power app polls Cardwire every 30 s
* Sun Nov 15 2026 LiberalisOS project - 1.2.2-0.1
- V1.2.2: Liberalis Power app (Status, GPU, Battery, CPU); performance items moved out of Optional add-ons; shared liberalis_ui look
* Sun Nov 15 2026 LiberalisOS project - 1.2.1-0.1
- V1.2.1: dGPU battery cutoff switch (with warning); power manager card describes the TuneD + asusd hybrid
* Sun Nov 15 2026 LiberalisOS project - 1.2-0.1
- V1.2: Bluetooth at boot switch; power-asusctl is the TuneD + asusd hybrid
* Sat Nov 14 2026 LiberalisOS project - 1-0.1
- Draft spec: first-boot opt-in app (Terra, RPM Fusion codecs, NVIDIA)
