# =============================================================================
# liberalis-v1-asus.ks: OPTIONAL overlay, LiberalisOS V1 + ASUS tooling
# =============================================================================
# Everything from liberalis-v1.ks, plus the asus-linux.org tools:
#   asusctl          - asusd daemon + CLI: fan curves, keyboard LEDs, charge
#                      limit, platform profiles, dGPU disable (asusctl armoury)
#   asusctl-rog-gui  - "ROG Control Center" GUI (built from the asusctl source)
# Both are MPL-2.0 (file-level copyleft: keep license notices, provide the
# source of the shipped versions, publish changes to MPL files).
#
# UPSTREAM: the Open Gaming Collective (OGC), https://github.com/OpenGamingCollective
#   asusctl (MPL-2.0)  https://github.com/OpenGamingCollective/asusctl
#   cardwire (GPL-3.0) https://github.com/OpenGamingCollective/cardwire  (supergfxctl successor)
# Terra packages OGC's releases for Fedora; we install from Terra, not from source.
# Terra confirmed on 2026-11-14.
#
# !! CHANGE vs. the original plan (checked 2026-11-14 on asus-linux.org/guides/fedora-guide/):
#  * asus-linux packages now live in the TERRA repo (Fyra Labs). The guide says
#    the lukenukem/asus-linux COPR "is no longer maintained and should not be
#    used". (The COPR still serves asusctl 6.3.8; Terra has 6.5.0 for F45.)
#  * supergfxctl/supergfxd is DEPRECATED. Its replacement is "Cardwire"
#    (Terra, marked EXPERIMENTAL). dGPU on/off is now `asusctl armoury set
#    dgpu_disable 1|0` (reboot required).
#  * Power profiles (re-checked 2026-11-14 against asusctl 6.5.0 MANUAL.md and
#    docs/distributions/fedora.md): asusd manages platform_profile + CPU EPP
#    itself, and running power-profiles-daemon OR tuned/tuned-ppd next to it
#    "can cause race conditions" over platform_profile and EPP.
#    V1.2 (2026-11-15): TuneD + asusd HYBRID. tuned-ppd and
#    power-profiles-daemon stay MASKED (PowerDevil D-Bus-activates the PPD
#    service otherwise, asusctl issue #264). Plain tuned.service runs only the
#    Liberalis device profiles liberalis-battery / liberalis-ac
#    (/usr/lib/tuned/profiles), which have no [cpu], [acpi] or [bootloader]
#    section, so TuneD never writes platform_profile or EPP; asusd keeps the
#    profiles, EPP, fans, PPT and Fn+F5. liberalis-power-source.service picks
#    the TuneD profile on plug/unplug and caps CPU boost on battery.
#    Liberalis Welcome > Power profile manager can still switch to tuned-ppd
#    offline (unmask + enable, and asusd's own profile switching turned off).
#
# Terra is the default (confirmed). Still check Fyra Labs'
# redistribution policy before any PUBLIC release that ships Terra enabled.
#
# NOT vanilla: this adds a third-party repo. Per Fedora's Remix guidelines, a
# publicly distributed image with non-Fedora software must replace
# fedora-logos/fedora-release/fedora-release-notes (see README).
#
# ASUS, ROG and Zephyrus are trademarks of ASUSTeK Computer Inc., used here only
# to describe hardware support.
# =============================================================================

%include liberalis-v1.ks

# ---- Build-time repo: Terra (DEFAULT, per asus-linux.org) ------------------
repo --name=terra --baseurl=https://repos.fyralabs.com/terra$releasever
# ---- Legacy COPR (unmaintained, kept only for reference; do not use both) --
#repo --name=copr-lukenukem-asus-linux --baseurl=https://download.copr.fedorainfracloud.org/results/lukenukem/asus-linux/fedora-$releasever-$basearch/

%packages
# terra-release installs the Terra .repo file + signing key on the installed
# system, so it keeps receiving asusctl updates.
terra-release
asusctl
asusctl-rog-gui

# Power profiles: tuned + tuned-ppd stay installed (liberalis-v1.ks). tuned-ppd
# is masked in %post; tuned runs the Liberalis device-only profiles (V1.2
# hybrid) so only asusd writes platform_profile / EPP. Do NOT add
# power-profiles-daemon: upstream asusctl 6.5.0 says it conflicts the same way.

# ---- OPTIONAL OGC tools, all packaged in Terra (checked terra45 on 2026-11-14) ----
# cardwire 0.12.3: GPU manager, supergfxctl successor (GPL-3.0, EXPERIMENTAL).
#cardwire
#cardwire-gui
# ScopeBuddy 1.5.0: gamescope helper for desktop use (Apache-2.0)
#ScopeBuddy
# xonedo 0.5.7: Xbox One/Series controller driver (GPL-2.0). Out-of-tree kernel
# module (akmod/dkms), so under Secure Boot it needs MOK signing (kmodgenca + mokutil).
#xonedo
#akmod-xonedo
# plasma-applet-tdp-control 0.2.0: KDE applet for steamos-manager TDP/profiles (GPL-3.0)
#plasma-applet-tdp-control
#steamos-manager
# gamescope-session / gamescope-session-steam: SteamOS-style session. Steam
# itself is NOT in Fedora or Terra (RPM Fusion), so this is not useful alone.
#gamescope-session
#gamescope-session-steam

# Legacy, deprecated (COPR only; not in Terra):
#supergfxctl
%end

%post --erroronfail
set -e
systemctl enable asusd.service
# asusd owns power profiles on the ASUS image (2026-11-14: "If using
# ASUS laptop use the CTL by default"). Same units the welcome helper's
# power-asusctl action masks; power-tuned-ppd reverses it.
systemctl disable tuned-ppd.service || true
systemctl mask tuned-ppd.service power-profiles-daemon.service
# V1.2 hybrid: TuneD for device power saving only. active_profile is set now
# (profile_mode=manual, so TuneD never falls back to its recommended profile,
# which would set [cpu]/[acpi]); liberalis-power-source.service switches
# between liberalis-battery and liberalis-ac.
systemctl unmask tuned.service >/dev/null 2>&1 || true
systemctl enable tuned.service
install -d -m 0755 /etc/tuned
echo liberalis-ac > /etc/tuned/active_profile
echo manual > /etc/tuned/profile_mode
# Battery TDP limit (PL1 18 W / PL2 25 W / PL3 35 W for asusd's battery
# profile): asusd writes /etc/asusd/asusd.ron on its first start, so this runs
# once on first boot (liberalis-asusd-tdp first-boot).
systemctl enable liberalis-asusd-tdp.service
install -d -m 0755 /etc/liberalis
echo asusctl > /etc/liberalis/power-manager
restorecon -R /etc/tuned /etc/liberalis 2>/dev/null || true
# If you enable cardwire above, check its docs for the service name to enable.
%end

# ---- Kernel notes ------------------------------------------------------------
# * V1 uses Fedora's stock, Secure Boot-signed kernel (Fedora 45 ships 7.2).
#   asus-linux.org recommends kernel 6.19+ for full support, so the stock
#   kernel meets that.
# * OGC kernel (https://github.com/OpenGamingCollective/kernel-packages): an
#   OPTION only, not included. Its README says it provides "signed OCI images of
#   various kernel package formats". How to consume it in a dnf/kickstart build,
#   and which key signs it for Secure Boot, is not verified yet.
# * asus-linux.org suggests the CachyOS kernel for very new models whose fixes
#   are not upstream yet. Not included. Third-party kernels are not signed with
#   Fedora's key, so with Secure Boot on they will not boot unless you disable
#   Secure Boot or enroll your own MOK and sign the kernel.
# * asusctl / asusctl-rog-gui are userspace only and have no Secure Boot impact.
# * The proprietary NVIDIA driver (akmod-nvidia) is in RPM Fusion, not Fedora or
#   Terra. Under Secure Boot its modules need a MOK (kmodgenca + mokutil). Not
#   included. Without it, Fedora uses nouveau/NVK for the NVIDIA dGPU.
