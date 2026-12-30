# LiberalisOS 45 (Zephyr) — V1.2 changelog, the battery update (draft, 15 Nov 2026)

Name stays **LiberalisOS 45 (Zephyr)**; the build is marked **V1.2**
(`BUILD_ID="v1.2"`, `IMAGE_VERSION="V1.2"` in os-release, footer of Liberalis
Welcome). Kernel, apps, undervolt values, audio settings and your asusd fan
curves: unchanged.

Goal: longer battery life on the ROG Zephyrus G14 (GA403WW) without giving up
what asusctl does well. Every change below flips back automatically when you
plug in the charger.

## What is new

1. **TuneD + asusd hybrid (ASUS laptops).** Until V1.1, asusd ran alone and
   TuneD was switched off (masked) so the two could not fight. In V1.2 they
   split the job:
   - **asusd keeps:** the power profile (Quiet on battery, Performance on AC),
     the CPU energy preference, fan curves, power limits, Fn+F5, keyboard.
   - **TuneD now does device power saving only**, with two new Liberalis
     profiles: `liberalis-battery` and `liberalis-ac`. They contain no CPU,
     ACPI, boot or audio section, so they cannot touch anything asusd owns.
   - On battery, `liberalis-battery` turns on: runtime power management for
     every PCI device (SSD, Wi-Fi card, Radeon iGPU, chipset), Wi-Fi power
     save, NMI watchdog off, disk write-back every 15 s instead of 5 s, and
     USB autosuspend for USB devices that are **not** keyboards, mice or
     touchpads (the internal keyboard is always kept awake, so typing never
     lags; Bluetooth and USB audio are left alone).
   - On AC, `liberalis-ac` puts it all back.
   - The switch happens on its own when you plug in or unplug (a udev rule),
     at boot and after waking from sleep (`liberalis-power-source.service`).
   - `tuned-ppd` and `power-profiles-daemon` stay masked, exactly as before.
   - Laptops where Liberalis Welcome is set to the other power manager
     (`tuned-ppd`) are not changed by this item.
2. **CPU boost off on battery.** Boost lets the CPU sprint above its base
   clock, which costs a lot of power for little gain on battery. It goes back
   on when you plug in. Don't want it? Put `BATTERY_BOOST_CAP=0` in
   `/etc/liberalis/power.conf`.
   **Battery power limit (TDP)** through asusd's own per-profile settings:
   the battery profile (Quiet) gets PL1 18 W sustained, PL2 25 W, PL3 35 W
   short bursts. asusd applies it every time you unplug; on AC the firmware
   uses its normal Performance limits. If you have already set your own
   battery limits in asusctl or ROG Control Center, they are kept.
   On new installs this runs once at first boot
   (`liberalis-asusd-tdp.service`), because asusd only creates its settings
   file when it first starts.
3. **Keyboard backlight timeout: not included (skipped).** Neither KDE's
   power management nor asusctl has a "keyboard light off after 15 s idle"
   setting, and a home-made timer that watches the keyboard would need to
   read every key press. What already works: KDE turns the keyboard light
   off when the screen dims, and you can set a lower keyboard brightness for
   battery in System Settings > Power Management > On Battery.
4. **File indexing (Baloo) pauses on battery** and resumes on AC. It only
   resumes what Liberalis paused, so if you suspended or disabled Baloo
   yourself it stays that way. Turn the pause off: `liberalis-power baloo off`.
5. **Stratis storage daemon disabled.** Liberalis uses Btrfs; `stratisd` was
   running for nothing. Disabled, not removed or masked, so it can still be
   started if you ever create a Stratis pool.
6. **60 Hz on battery / full refresh rate on AC: opt-in.** Off by default,
   because every switch makes the screen go black for a moment. Turn it on
   with `liberalis-power refresh on` (and off with `liberalis-power refresh off`).
7. **"Turn on Bluetooth at boot" switch in Liberalis Welcome** (The basics
   page), **off by default.** With it off, Bluetooth stays off after you start
   the computer until you switch it on from the Bluetooth icon in the panel.
   Uses the standard settings: BlueZ `AutoEnable` and KDE's Bluetooth
   `launchState`. On an upgraded system the default only applies if you have
   never chosen.

Also new:
- **`liberalis-power status`**: every battery setting above in one screen,
  no sudo needed. Other commands: `liberalis-power help`.
- **Audio left as is** (you asked): the audio codec power saving setting is
  not touched by anything in V1.2.

## Files

New: `scripts/liberalis-upgrade-1.2.sh`, `scripts/liberalis-rollback-1.2.sh`,
`scripts/test-v1.2.sh`, `scripts/check-tuned-profiles.py`,
`/usr/bin/liberalis-power`,
`/usr/lib/tuned/profiles/liberalis-{battery,ac}/` (`tuned.conf` + `script.sh`),
`/usr/libexec/liberalis/liberalis-{power-lib.sh,power-source,power-session,tuned-devices,asusd-tdp,bluetooth-boot}`,
`/usr/lib/systemd/system/liberalis-{power-source,asusd-tdp}.service`,
`/usr/lib/systemd/system-sleep/liberalis-power-source`,
`/usr/lib/systemd/user/liberalis-power-session.service`,
`/usr/lib/systemd/user-preset/80-liberalis.preset`,
`/usr/lib/udev/rules.d/90-liberalis-power-source.rules`,
`/usr/share/liberalis/power.conf`.

Changed: `liberalis-v1.ks` (adds `iw`, enables the power services, disables
stratisd, Bluetooth default), `liberalis-v1-asus.ks` (hybrid instead of
masking TuneD, battery TDP at first boot), Liberalis Welcome (Bluetooth switch;
"asusctl" power choice now sets up the hybrid), system preset, os-release,
release notes, package specs, `scripts/validate.sh` (checks Python and shell
scripts separately, runs ShellCheck and the TuneD profile check).

Not changed: the `kiwi/` folder (still the V1 draft, as in V1.1).

## Known limits

- **Battery TDP may not take effect on some kernels.** On the GA403WW the
  kernel only accepts power-limit changes while a custom fan curve is active
  for that profile. `liberalis-power tdp status` shows the real live numbers;
  TESTING-V1.2.md §5 has the one-line fix if they do not drop to 18/25/35.
- The battery numbers are estimates until measured on the G14 (TESTING-V1.2.md §3).
- The Welcome "power profile manager" card still uses its V1.1 wording for
  the tuned-ppd option.
