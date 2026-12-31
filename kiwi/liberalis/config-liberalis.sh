#======================================
# LiberalisOS customizations (appended to Fedora's config.sh by prepare.sh)
# Same steps as the %post in ../liberalis-v1.ks. The branding files themselves
# arrive through root/ (copied from ../branding/rootfs by prepare.sh).
#--------------------------------------
if [[ "$kiwi_profiles" == *"Live"* ]]; then
	echo "Applying LiberalisOS branding for profiles: $kiwi_profiles"

	if [[ "$kiwi_profiles" == *"GNOME"* ]]; then
		LIBERALIS_VARIANT="GNOME"; LIBERALIS_VARIANT_ID=workstation
	else
		LIBERALIS_VARIANT="KDE Plasma"; LIBERALIS_VARIANT_ID=kde
	fi
	sed -i -e "s|^VARIANT=.*|VARIANT=\"${LIBERALIS_VARIANT}\"|" \
	       -e "s|^VARIANT_ID=.*|VARIANT_ID=${LIBERALIS_VARIANT_ID}|" \
	       /usr/share/liberalis/os-release

	# /etc/os-release + /etc/system-release as real files (see ../README.md caveats)
	/usr/libexec/liberalis/liberalis-fix-os-release
	systemctl enable liberalis-os-release.service liberalis-os-release.path
	systemctl enable liberalis-grub-theme.service

	gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
	glib-compile-schemas /usr/share/glib-2.0/schemas

	# Anaconda Web UI: branding.css in /usr/share/cockpit/branding/liberalis (from
	# root/) does header + logo and hides Bugzilla reporting; this patches the
	# Fedora strings in the JS bundle (feedback link/QR, "Reinstall Fedora", titles).
	/usr/libexec/liberalis/liberalis-brand-anaconda-webui

	# Stage GRUB theme on /boot; the installed system applies it on first boot
	/usr/libexec/liberalis/liberalis-apply-grub-theme --no-mkconfig

	# Fedora art inside Fedora-owned packages (look-and-feel, lock/login/plasma-setup
	# wallpaper, start-here icons, Plymouth watermark); re-run on every boot
	systemctl enable liberalis-branding.service
	/usr/libexec/liberalis/liberalis-apply-branding

	# Full Flathub system remote on first boot (see ../liberalis-v1.ks)
	systemctl enable liberalis-flathub.service
	# Flathub only in Discover: disable Fedora's Flatpak remotes on first boot
	systemctl enable liberalis-flatpak-fedora-off.service

	# ASUS profiles (Terra / OGC tools)
	if [[ "$kiwi_profiles" == *"ASUS"* ]]; then
		systemctl enable asusd.service
		# asusd owns power profiles; tuned/tuned-ppd stay installed but masked
		# (asusctl 6.5.0 MANUAL.md + issue #264). Liberalis Welcome can switch back.
		systemctl disable tuned.service tuned-ppd.service || true
		systemctl mask tuned.service tuned-ppd.service power-profiles-daemon.service
		install -d -m 0755 /etc/liberalis
		echo asusctl > /etc/liberalis/power-manager
	fi
fi
