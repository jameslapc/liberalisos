# Liberalis V1.2.2 (15 Nov 2026)

Built on V1.2.1. Upgrade in place with `scripts/liberalis-upgrade-1.2.2.sh`
(V1.1, V1.2 and V1.2.1 machines all work; older ones get the earlier steps in
the same run). Undo with `scripts/liberalis-rollback-1.2.2.sh`.

## New: the Liberalis Power app

Power, GPU and performance settings now have their own app, **Liberalis
Power** (menu: *Liberalis Power*, or run `liberalis-power-gui`). It uses the
same look as Liberalis Welcome and is built so it can become the Performance
section of a future Liberalis Center.

- **Status** (refreshes every 3 seconds): power source and battery level,
  battery draw (energy-rate, W), TuneD profile, ASUS profile (asusd), CPU
  boost, live power limits (PL1/PL2/PL3), NVIDIA GPU state and `dgpu_disable`,
  Cardwire mode and its battery/AC settings, which GPU runs the desktop, and
  the power profile manager.
- **GPU**: the NVIDIA battery cutoff (with its warning), a **Restore GPU now**
  button, a Cardwire panel showing the same six values the Cardwire app shows,
  and the new **Run the desktop on the Radeon GPU only** option.
- **Battery**: 60 Hz on battery, the battery power limit (TDP) on/off, the
  CPU boost cap, and pausing file indexing (Baloo) on battery.
- **CPU**: the CPU undervolt (opens the same undervolt tool as before).

Changes that need root ask for your password through polkit
(`org.liberalis.power.manage`) and run only a fixed list of
`liberalis-power` commands (`/usr/libexec/liberalis/liberalis-power-helper`).
Per-user settings (60 Hz, Baloo) never ask for a password.

Liberalis Welcome no longer has the dGPU cutoff card or the CPU undervolt
button under Optional add-ons. In their place there is a **Liberalis Power**
card with an **Open Liberalis Power** button.

## Fixed: the dGPU cutoff never fired on the G14

V1.2.1 waited forever with "in use by cardwired kwin_wayland": on Plasma 6
Wayland with the NVIDIA driver loaded, KWin and Cardwire always keep
`/dev/nvidia0` and `/dev/nvidiactl` open. V1.2.2 now:

1. ignores `kwin_wayland`, `cardwired`, `nvidia-powerd` and
   `nvidia-persistenced` as holders (the list is `DGPU_IGNORE_HOLDERS` in
   `/etc/liberalis/power.conf`); games, Steam, CUDA/Python, LM Studio and every
   other app still make it wait;
2. asks Cardwire (over its D-Bus API) to switch to **Integrated**, the same
   step that gave about 5 W earlier (it blocks new opens of the NVIDIA device
   nodes and stops nvidia-powerd);
3. stops nvidia-powerd/persistenced, checks for apps once more, removes the
   GPU from the PCI bus and writes `dgpu_disable=1`.

Plugged in: `dgpu_disable=0`, PCI rescan, restart cardwired, Cardwire back to
Hybrid (or whatever mode it had).

The journal tag is now `liberalis-dgpu-cutoff`, so
`journalctl -t liberalis-dgpu-cutoff` shows the entries.

## Fixed: Cardwire's "Switch mode on battery" stayed on

V1.2.1 read `/etc/cardwire/cardwire.toml` and said "already off", while the
Cardwire app showed it **on**. The file is only read when cardwired starts;
the real value lives in the running cardwired, which the Cardwire app reads
over D-Bus (`org.opengamingcollective.cardwire.Config`, property
`BatteryAutoSwitch`). V1.2.2 reads and writes it there, reads it back to
verify, and only edits the file while cardwired is stopped. If someone turns
it back on in the Cardwire app, Liberalis turns it off again the next time it
runs. The upgrade fixes an affected machine right away (`cardwire-sync`).

Only that one setting is touched. "Switch mode on AC power" (Hybrid),
"External display auto-switch", "Experimental NVIDIA block" and "Auto apply
GPU state" stay as you set them.

**Why Liberalis does the switching instead of Cardwire's own battery switch.**
Cardwire's battery switch only changes its *mode* (Integrated = block the
NVIDIA device nodes for new apps); Cardwire never writes `dgpu_disable`, so
the GPU stays on the PCI bus and its power depends on runtime suspend
working. It also reacts to the same unplug/plug events as Liberalis, so the
two would race (on plug-in Cardwire would switch to Hybrid while the GPU is
still off the bus, before cardwired is restarted). With one owner the order
is fixed and checked at every step: Cardwire Integrated → apps checked → GPU
off; plug in → GPU on → cardwired restarted → Hybrid. Cardwire's NVIDIA block
is still used (it is what Integrated mode turns on), so the ~5 W result is
kept, and the switch is logged and verified.

## New: Run the desktop on the Radeon GPU only (opt-in)

When on, KWin is started with `KWIN_DRM_DEVICES` set to the Radeon's stable
`/dev/dri/by-path/pci-0000:65:00.0-card` node (found again at every login,
colons escaped as KWin needs), so the desktop never opens the NVIDIA GPU.
Games and apps still use the RTX 5080 through PRIME offload ("Launch using
discrete GPU", Steam, Cardwire).

- **Off by default.** It turns HDMI and the right-hand USB-C port dark (on
  the GA403WW those are wired to the NVIDIA GPU; the left-hand USB-C/USB4 port
  is on the Radeon and keeps working), which is too surprising to switch on
  silently.
- It is skipped (no `KWIN_DRM_DEVICES`) when the Radeon node is missing, the
  MUX is in dGPU-only mode, or the Radeon does not drive the built-in screen.
- If two logins in a row do not reach the desktop, the next login skips it
  until the desktop starts once again. From a text console (Ctrl+Alt+F3):
  `sudo liberalis-power desktop-radeon off`.
- Command line: `liberalis-power desktop-radeon status|on|off`. Log:
  `journalctl -t liberalis-desktop-gpu`.

## Smaller fixes

- The dGPU cutoff warning is rewritten in plain sentences; all new text was
  proofread.
- The Welcome helper log now says build V1.2.2 (it said V1.1), prints
  `Package release 45` and no longer names other distributions in the
  grub-btrfs message.
- Version 1.2.2 everywhere (os-release, Welcome footer, packages).
