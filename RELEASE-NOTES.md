# LiberalisOS 45 "Zephyr" (placeholder codename): Release Notes (V1.2.6 draft)

> **Draft / pre-release.** This is the first test build of LiberalisOS.
> It is meant for testing in a virtual machine and on the developer's own
> hardware. It is not a public release.

## V1.2.6 (29 Nov 2026): G14 dGPU power rail

- The battery cut now really powers the RTX 5080 off. Measured on the
  G14 on battery: 16.1 W after a V1.2.5 cut (GPU gone from PCI but its
  power rail still on) and 5.2 W after a V1.2.6 cut, so about 11 W less.
- How: Liberalis no longer removes the GPU from PCI itself before writing
  `dgpu_disable=1`. The firmware ejects it (ACPI `PEGP._EJ0`), and that
  step also switches the rail (`\_SB_.PCI0.GPP9.PG00`) off. Every GPU
  service is stopped first, and the cut waits if anything still has the
  GPU's own device nodes open, since a remove would then hang in the kernel.
- The rail is read back after each cut and shown in Liberalis Power
  ("power rail off").
- Plug-in never rescans the whole PCI bus any more. Liberalis wakes the
  GPU's root port during the firmware switch, so the kernel turns the
  power rail back on (the 23:10 field failure was the port left asleep).
  If the GPU is still missing it power-cycles that port once, then rescans
  that one port once. If it is still not back, the GPU stays off until the
  next reboot and Liberalis Power says "Reboot recommended".
- A kernel task stuck in PCI hot-plug (the V1.2.5 hang) is detected.
  The cut and restore then stop trying, and you are told to reboot.
- A second review pass made the cut safer: Liberalis never removes the
  GPU from PCI itself, a stuck rescan can no longer block sleep or
  shutdown, the firmware write is not retried, plug events during a cut
  are not lost, and the ~15 s pause before the cut is gone.
- A second review made the moment right after the firmware switch safe:
  nothing reopens the GPU while it is being ejected, sleep waits for that
  step, Dynamic Boost (nvidia-powerd) starts only once the GPU is back
  after plug-in, and "Reboot recommended" clears itself when it is no
  longer true.
- See `CHANGELOG-V1.2.6.md` and `TESTING-V1.2.6.md`.

## V1.2.5 (29 Nov 2026): G14 power log fixes

- `liberalis-dgpu-cutoff.service` no longer fails at boot on AC
  ("want: unbound variable"). The same bug also broke restore and
  plug-in when no Cardwire mode was saved.
- Battery cut: a firmware write that reports an error is read back at
  once, so no more ~50 s cuts. The cut also waits about 20 s after resume.
- Plug-in restore waits for the firmware to bring the GPU back, then
  rescans only its PCI root port, in the background with a time limit. A
  stuck rescan no longer hangs the service or shutdown
  (`TimeoutStopSec=20`).
- The login safety net works again. The session flag comes from tmpfiles,
  and `session-up` only acts after you log in.
- Liberalis Power reads Cardwire with one GetAll per poll (cache in
  `$XDG_RUNTIME_DIR`), so cardwired's journal is no longer flooded.
- Each power log line is written once.
- See `CHANGELOG-V1.2.5.md` and `TESTING-V1.2.5.md`.

## V1.2.3 (15 Nov 2026): live dGPU cutoff

- The NVIDIA battery cutoff now works on a live unplug, not only at boot
  on battery. After the GPU had come back on AC, cardwired kept
  `/dev/nvidia*` open and the firmware refused `dgpu_disable=1`, leaving
  a stuck half-state (switch at 1, GPU still on the PCI bus, draw back
  in the teens). The cutoff now stops cardwired, writes the switch,
  waits until the GPU has left the bus, then starts cardwired again. If
  the write fails, it fully restores (write 0, PCI rescan, Cardwire
  mode, start cardwired). A stuck half-state is flagged in
  `liberalis-power status` and repaired on the next apply (finish the
  cut on battery, restore on AC, or `sudo liberalis-power dgpu-restore`).
- Restore order is fixed: write `dgpu_disable=0`, PCI rescan, then
  restart cardwired and wait until it is up, so the next unplug is not
  racing a restart.
- Liberalis Power reads Cardwire settings every 30 seconds (or when you
  open the GPU section, or after a change), not about every 3 seconds,
  and batches the reads with a single D-Bus GetAll per interface.
- Only one cutoff runs at a time (flock). At boot the battery cut waits
  until about 45 seconds after the desktop is up, and it never writes
  `dgpu_disable` while asusd is starting. Two cutoff runs used to race
  asusd at boot (the boot unit and a udev-started power-source apply);
  asusd timed out, the firmware returned an error, and the display
  manager never started (black screen). Firmware write errors are
  retried with backoff.
- If we stopped cardwired, an EXIT trap starts it again even when the
  cutoff fails or returns early. A systemd drop-in restarts cardwired
  on failure. `liberalis-power status` flags it when cardwired is down
  (the Cardwire app showed “name is not activatable”).
- Desktop on Radeon only waits for the by-path node and will not export
  a missing `KWIN_DRM_DEVICES` path.
- The upgrade is cumulative: it detects the installed version and
  skips steps already done (V1.1 through V1.2.2 in one run; safe to
  rerun on V1.2.2 or V1.2.3). On a VM or a machine without ASUS
  firmware, a dGPU switch, or a battery, those parts are skipped
  (`skipped: not applicable on this hardware`), the units stay
  inactive, and Liberalis Power status shows them as not applicable.
- Upgrade in place: `sudo ./scripts/liberalis-upgrade-1.2.3.sh`
  (undo: `sudo ./scripts/liberalis-rollback-1.2.3.sh`). No reboot is
  required; close and reopen Liberalis Power, then test a live unplug.

## V1.2.2 (15 Nov 2026): Liberalis Power

- New app: **Liberalis Power** (app menu, or `liberalis-power-gui`). Status
  (live battery draw, power profiles, CPU boost, power limits, NVIDIA GPU,
  Cardwire), GPU, Battery and CPU sections. Power and performance settings
  moved here from Liberalis Welcome's Optional add-ons, which now has an
  "Open Liberalis Power" button instead.
- The dGPU battery cutoff now works on the Plasma desktop: KWin and Cardwire
  always keep the NVIDIA device files open, so V1.2.1 kept waiting. They no
  longer count as "in use"; games and CUDA apps still do. Before powering the
  GPU off, Liberalis switches Cardwire to Integrated, and back when you plug
  in. Log: `journalctl -t liberalis-dgpu-cutoff`.
- Cardwire's "Switch mode on battery" is now really turned off while the
  cutoff is on: Liberalis reads and sets it in the running Cardwire service
  (the value the Cardwire app shows) and checks it, instead of reading
  Cardwire's config file. Its other settings are left alone.
- New, opt-in: **Run the desktop on the Radeon GPU only** (Liberalis Power >
  GPU, or `sudo liberalis-power desktop-radeon on`). From the next login the
  desktop uses only the Radeon; games still use the NVIDIA GPU. While it is
  on, monitors on the NVIDIA-wired ports stay dark (G14 2025: HDMI and the
  right-hand USB-C port). If the desktop fails to start twice, the setting is
  skipped; from a text console: `sudo liberalis-power desktop-radeon off`.
- Upgrade in place: `sudo ./scripts/liberalis-upgrade-1.2.2.sh`
  (undo: `sudo ./scripts/liberalis-rollback-1.2.2.sh`).

## V1.2.1 (15 Nov 2026): dGPU battery cutoff

- New, opt-in and off by default: **Power off the NVIDIA GPU on battery**
  (Liberalis Welcome > Optional add-ons, or `sudo liberalis-power dgpu-cutoff on`).
  On battery the NVIDIA GPU is switched fully off when nothing is using it
  (much longer battery life); plugging in brings it back without a reboot.
  While unplugged, games, CUDA apps and monitors on the NVIDIA ports don't work.
- If the GPU ever does not come back: `sudo liberalis-power dgpu-restore`,
  then reboot while plugged in.
- `liberalis-power status` shows `dgpu_disable` and the cutoff state.
- The Welcome power profile manager card now describes the V1.2 TuneD +
  asusd hybrid.
- Upgrade in place: `sudo ./scripts/liberalis-upgrade-1.2.1.sh`
  (undo: `sudo ./scripts/liberalis-rollback-1.2.1.sh`).

## V1.2 (15 Nov 2026): the battery update

- TuneD + asusd hybrid on ASUS laptops: asusd keeps the power profiles, CPU
  energy preference, fans and Fn+F5; TuneD now runs again, but only for
  device power saving on battery (SSD, Wi-Fi, Radeon iGPU, chipset, USB
  devices that are not keyboards or mice, NMI watchdog off, longer disk
  write-back). Everything flips back when you plug in.
- CPU boost off on battery; battery power limit through asusd
  (18 W sustained / 25 W / 35 W short bursts).
- KDE file indexing (Baloo) pauses on battery.
- 60 Hz on battery / full refresh on AC, opt-in: `liberalis-power refresh on`.
- Stratis storage daemon disabled (unused).
- Bluetooth stays off at boot unless you turn on "Turn on Bluetooth at boot"
  in Liberalis Welcome (The basics).
- New `liberalis-power status` shows all of it in one screen.
- Upgrade an installed V1.1 in place: `sudo ./scripts/liberalis-upgrade-1.2.sh`
  (undo: `sudo ./scripts/liberalis-rollback-1.2.sh`).

Full list: CHANGELOG-V1.2.md in the source bundle.

## V1.1 (15 Nov 2026)

- Update page in Liberalis Welcome (`dnf upgrade --refresh`), GRUB menu shown
  at boot, 4 kernels kept, "boot previous kernel once".
- Terra add-ons install one by one; full install log with first error,
  Copy log / Open log.
- Wake a dGPU switched off in firmware; undervolt page stays open with a
  status card and Verify.
- Smaller ISO: no KDE games, Kontact/Akonadi, Krusader, KTorrent, K3b,
  digiKam, KMouth, Qrca, NeoChat, Kamoso; LibreOffice is opt-in.
- Browser picker (Mainstream / Privacy-focused), hostname field, NVIDIA
  Latest / Locked / Legacy, ASUS keyboard magenta, experimental OGC kernel
  (locked).
- Staggered kernels designed and shipped switched off.
- Upgrade an installed V1 in place: `sudo ./scripts/liberalis-upgrade-1.1.sh`.

Full list: CHANGELOG-V1.1.md in the source bundle.

## What it is

LiberalisOS is a desktop and gaming oriented operating system built from
Fedora® Linux 45 packages. The ISO is **vanilla**: every RPM on it comes from
the official Fedora repositories (`fedora` and `updates`). The only third-party
source enabled out of the box is the Flathub Flatpak remote. Terra, RPM Fusion
and one COPR (for the CPU undervolt) are enabled only if you opt in to
something in Liberalis Welcome that needs them.

## What's in V1

- **Desktop:** KDE Plasma (from Fedora's KDE Plasma Desktop package set).
- **Installer:** Anaconda, as in Fedora's live images. The default disk layout is
  Anaconda's Fedora default: Btrfs with zstd compression.
- **Laptop and hardware support from the base repos:** firmware packages (Intel,
  AMD, NVIDIA GPU firmware, Wi-Fi, Cirrus audio amplifiers, SOF audio), CPU
  microcode, fwupd firmware updates, tuned/tuned-ppd power profiles,
  switcheroo-control for hybrid graphics, fingerprint, sensor and Thunderbolt
  support, plus basic diagnostics tools.
- **Branding:** LiberalisOS name in `/etc/os-release`, magenta wallpaper,
  icons, GRUB theme (applied on first boot after install) and installer profile.
  The wordmark uses Exo 2 at weight 500 (SIL Open Font License 1.1), converted
  to outlined vector paths so it does not depend on the font being installed.
- **Fastfetch:** installed with a system-wide config that shows the Liberalis
  mark (ASCII by default; `fastfetch -c image` for the PNG logo in Kitty and
  other terminals that speak the kitty or sixel protocols).

## Not on the ISO (opt-in from Liberalis Welcome)

- ASUS tools (asusctl, ROG Control Center; from Terra), Steam, multimedia
  codecs and the proprietary NVIDIA driver (from RPM Fusion), automatic
  snapshots, and the CPU undervolt. See "daily-driver V1" below.
- A custom kernel. V1 uses Fedora's stock kernel.

## Known issues

- Updates to Fedora's `fedora-release` package put the Fedora `/etc/os-release`
  symlink back. A small service (`liberalis-os-release.path`) restores the
  Liberalis identity automatically.
- Fedora artwork is replaced by overwriting files inside Fedora packages
  (fedora-logos, kde-settings, plasma-lookandfeel-fedora, desktop-backgrounds-kde),
  so `rpm -V` reports them as modified. A Fedora update can briefly restore
  them; `liberalis-branding.service` fixes them on the next boot. A
  `liberalis-logos` package will replace this before any public release.
- The first-boot setup (KDE's Plasma Setup) still says "Welcome to Plasma
  Desktop" with KDE's logo and mascot; the product name it shows on the last
  page comes from os-release (LiberalisOS).

## Trademarks

Fedora is a trademark of Red Hat, Inc. LiberalisOS is not affiliated with
or endorsed by the Fedora Project or Red Hat. ASUS, ROG and Zephyrus are
trademarks of ASUSTeK Computer Inc. They are used only to describe hardware
compatibility.

## 2026-11-14 — after first VM boot
- First ISO built and booted on Fedora 45 (livemedia-creator). Fixed F45 build breaks: dropped @kde-spin-initial-setup and five package exclusions, root partition 9000 to 16384 MiB, `rootpw --lock`.
- Branding gaps fixed: Liberalis look-and-feel (org.liberalis.desktop, Breeze Dark, magenta accent) now default; wallpaper set for new users and the lock screen; launcher icon, About this System logo, "Install to Hard Drive" icon, and Plymouth watermark replaced. liberalis-branding.service re-applies on boot after Fedora package updates.
- All five Liberalis wallpapers packaged (Minimal, Slash, Gradient Field, Wind, OLED Geometric) alongside the default; Fedora's wallpapers stay as extra choices.
- Live ISO boot menu now uses the Liberalis GRUB theme and reads "Start LiberalisOS 45" on both UEFI and BIOS. The build ships its own copy of Fedora 45's lorax live templates (`lorax-templates/99-liberalis`). Fedora's signed shim and GRUB are unchanged, so Secure Boot is unaffected.
- Installer (Anaconda Web UI): magenta Liberalis header with a white Liberalis mark, and the post-install feedback link and QR code now point to https://liberalislinux.org/ (placeholder until the project's issue tracker exists).
- GRUB theme font names fixed (`DejaVu Sans Regular`, the names grub2-mkfont actually produces). The installed system's themed menu was silently falling back to the default font.
- Version now tracks Fedora: LiberalisOS 45 (Zephyr). "V1" remains the name of this milestone.
- Installer: Red Hat Bugzilla reporting removed. The "Installation failed" dialog still shows the error and its details, plus where the logs are and the project link. The "Reinstall Fedora" option (keep /home over an existing Fedora install) is removed; "Use free space", "Use entire disk" and mount point assignment remain. The language page now says "Welcome to LiberalisOS".

## 2026-11-14 — KDE screens themed (next build)
- Login screen: Fedora 45 KDE uses Plasma Login Manager (not SDDM). Its wallpaper came from Fedora's own setting (`/usr/lib/plasmalogin/defaults.conf`), separate from the lock screen setting. That is why the Fedora 45 wallpaper still showed. It now shows the Liberalis wallpaper with the dark Liberalis theme. Changes made in System Settings > Login Screen still take priority.
- Lock screen: Liberalis wallpaper set in three places (system default, Fedora's profile, and the Liberalis global theme).
- First-boot setup (Plasma Setup, which creates the first user on an installed system): Liberalis wallpaper background. Its "Dark Theme" switch now gives Liberalis-branded light/dark themes instead of Fedora's.
- Startup splash: new Liberalis splash (Liberalis logo on dark grey with a magenta busy indicator) replaces the Breeze/Plasma splash.
- Global Themes: Liberalis previews; Fedora's three themes renamed to Liberalis Light, Liberalis Light (light panel) and Liberalis Dark (Breeze panel), with the Liberalis wallpaper, splash and launcher icon.
- The "start-here" and "fedora-logo-icon" icons (used by app launchers) now show the Liberalis mark.
- plasma-welcome-fedora removed (Fedora intro page and Fedora third-party repository page). KDE's Welcome Center stays, with a "Welcome to LiberalisOS!" intro page.
- Welcome app opens automatically only until setup has run once (skipped, dismissed, or any install attempt); after that it opens only from the application menu. Offline attempts don't count.
- Installed system opens only Liberalis Welcome on first login; KDE's Welcome Center no longer opens next to it (it still runs on the live ISO, after Plasma upgrades, and from the app menu).

## 2026-11-15 — daily-driver V1 (next build)
- **Flathub, full catalog, on by default.** A first-boot service adds Flathub as a system remote from the official `flathub.flatpakrepo` (no filter). Fedora's own route to Flathub was the third-party page in plasma-welcome-fedora, which we removed, so before this change there was no Flathub at all. Undo with `flatpak remote-delete flathub`; it is not re-added.
- **Flathub only in Discover.** Fedora's own Flatpak remotes (`fedora`, `fedora-testing`) are disabled (not deleted) once on first boot by `liberalis-flatpak-fedora-off.service`, so Discover doesn't offer two builds of the same app. Turn Fedora's back on with `sudo flatpak remote-modify --system --enable fedora`; it stays on.
- **No crash reports to Red Hat or Fedora.** ABRT (abrt-desktop, gnome-abrt, libreport-fedora, the uReport plugin) is no longer installed. KDE's own crash handler (DrKonqi, which reports to bugs.kde.org) stays. `BUG_REPORT_URL` and `SUPPORT_URL` in os-release point to https://liberalislinux.org/ until the project has an issue tracker.
- **Steam** is an opt-in in Liberalis Welcome, next to the codecs. It is not on the ISO. Ticking it enables RPM Fusion (free + nonfree) and installs `steam` from RPM Fusion nonfree only (`--from-repo`), plus GameMode, Gamescope and MangoHud. If the NVIDIA driver is installed it adds the matching 32-bit NVIDIA libraries; if the codecs option swapped Mesa to the freeworld drivers on AMD it also swaps the 32-bit Mesa packages. Enabling RPM Fusion now also installs its AppStream data, so Discover lists RPM Fusion apps.
- **RPM Fusion wins over Terra where both ship a package.** A dnf5 repo override (`/usr/share/dnf5/repos.override.d/80-liberalis-terra.repo`, also used by Discover) excludes from Terra: `steam`, `steam-arch-transition`, the Intel IPU6 webcam stack (`akmod/kmod-intel-ipu6`, `ipu6-camera-bins`, `v4l2-relayd`; the matching camera HAL only exists in RPM Fusion), and the Broadcom `wl` and `v4l2loopback` driver stacks. Nothing the ASUS tools, Cardwire, ScopeBuddy, xonedo, TDP Control or ryzen_smu need is excluded. It only takes effect once Terra is enabled. Undo: `sudo touch /etc/dnf/repos.override.d/80-liberalis-terra.repo`.
- **Codecs:** also replace Fedora's `noopenh264` stub with Cisco's `openh264` (plus the Firefox H.264 plugin) from Fedora's Cisco repository.
- **NVIDIA driver:** now also installs `xorg-x11-drv-nvidia-power`. Before, it was skipped because it is only a weak dependency. That package provides the suspend/resume/hibernate services (Wayland sleep without corruption) and nvidia-powerd (Dynamic Boost). nvidia-powerd is turned off on machines without a battery, since Dynamic Boost is laptop-only. The 615 version lock covers the new package too.
- **Automatic snapshots** are pre-ticked (recommended) in Liberalis Welcome when / is Btrfs. You can still untick them. Snapper keeps 10 numbered snapshots (5 important), makes no hourly snapshots, and runs the cleanup timer. A snapshot is taken before and after every dnf5 transaction, including Discover/PackageKit ones (both use libdnf5). There is no GRUB "boot into snapshot" menu: grub-btrfs isn't packaged in Fedora, Terra or RPM Fusion. Roll back from a running system with Btrfs Assistant.
- **ASUS tools:** also enable `asus-shutdown.service`, as the asusctl 6.5.0 README says. No battery charge limit is preset; it stays at the firmware default (100%) until you change it in ROG Control Center. The card now lists what ROG Control Center covers: fan curves, Aura lighting, AniMe/Slash, GPU mode (Eco/MUX via asus-armoury), charge limit, profiles.
- **TDP Control applet** is only offered on handhelds that steamos-manager supports (ROG Ally, Legion Go, Steam Deck…), and `steamos-manager.service` is only enabled on those. This fixes the failed `steamos-manager.service` in the VM. If an earlier run enabled it on unsupported hardware, re-running the option disables it.
- **CPU undervolt (opt-in, AMD Ryzen laptops):**
  - Liberalis detects your Ryzen generation (CPU family/model) and only offers the undervolt where both RyzenAdj and the ryzen_smu driver support it. **Tested:** Strix Point (Ryzen AI 300, e.g. Ryzen AI 9 HX 370). **Untested, may not work on your CPU** (clear warning on the page): Cezanne (5000H/U), Rembrandt (6000/7035), Phoenix (7040), Hawk Point (8040/200), Krackan Point (Ryzen AI 5/7 300), Strix Halo (Ryzen AI Max), and on laptops only Dragon Range (7045HX) and Fire Range (9000HX). On any other CPU the page, button and menu entry are hidden.
  - Off by default. Open it from Liberalis Welcome (CPU undervolt…) or from the application menu entry "CPU Undervolt (Liberalis)". The menu entry only appears on a supported CPU, or while an undervolt is set. It stays reachable after first-login setup is done.
  - The page and `liberalis-undervolt status` show the detected generation, whether the undervolt is **active right now**, the boot-safety state, and the last write (time, value, ryzenadj exit status). `sudo liberalis-undervolt verify` also asks the SMU (`ryzenadj -i`). The offset itself cannot be read back from the CPU; "active" means the SMU accepted it in this boot (and after the last resume).
  - To apply, you must tick the risk statement and pick -5, -10 or -15. These are all-core Curve Optimizer **counts**, not millivolts, sent as `ryzenadj --set-coall=0xFFFFB / 0xFFFF6 / 0xFFFF1`.
  - Installs `akmod-ryzen_smu` and `ryzen_smu` from Terra, and `ryzenadj` from the COPR `shdwchn10/ryzenadj`. The repo file allows only the `ryzenadj` package from that COPR.
  - With Secure Boot on, the same MOK enrollment as the NVIDIA driver is needed: ryzen_smu is an out-of-tree module, and kernel lockdown blocks RyzenAdj's `/dev/mem` fallback.
  - Applied by `liberalis-undervolt.service` on every boot and by a sleep hook after every resume, until you change it.
  - Failed-boot safety: if a boot that applied the undervolt doesn't shut down cleanly (crash, freeze, forced power-off), the next boot skips it. After two such boots in a row it stays off until you set it again.
  - Revert: **Reset to stock** in the app, or `sudo liberalis-undervolt reset`. Also `liberalis-undervolt status`, `sudo liberalis-undervolt verify` and `sudo liberalis-undervolt set -5|-10|-15`.
  - If you get crashes or freezes, reopen Liberalis Welcome from the app menu and press Reset to stock.
