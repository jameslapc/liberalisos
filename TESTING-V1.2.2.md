# Testing Liberalis V1.2.2 (draft, 15 Nov 2026)

For the G14 running V1.2.1 (older versions work too: the earlier steps run
first). About 20 minutes. Type the commands exactly as shown. Lines starting
with `#` are notes, you don't type them. Keep the charger plugged in until
step 4.

## 1. Upgrade in place

Copy `liberalis-v1.2.2-bundle.zip` to the G14, open Konsole in that folder:

```bash
unzip liberalis-v1.2.2-bundle.zip
cd liberalis-kickstart
sudo ./scripts/liberalis-upgrade-1.2.2.sh --dry-run   # only shows what it would do
sudo ./scripts/liberalis-upgrade-1.2.2.sh             # does it
```

You should see `new` / `update` lines, a line about Cardwire's
"Switch mode on battery", and `Summary: ...`. Run it a second time: it ends
with `Summary: 0 new, 0 updated`. Then **reboot (plugged in)**.

## 2. Liberalis Power opens

1. Open the app menu and start **Liberalis Power** (magenta lightning icon).
2. **Status** shows tiles for power source, battery draw, TuneD, asusd, CPU
   boost, power limits, NVIDIA GPU, Cardwire, desktop GPU and the profile
   manager. The "Updated" time at the bottom changes every few seconds.
3. Open **Liberalis Welcome** > **Optional add-ons**: the dGPU cutoff and the
   undervolt button are gone; there is a **Liberalis Power** card. Its
   **Open Liberalis Power** button opens the app.

## 3. Cardwire settings are right

In Liberalis Power > **GPU**, the Cardwire panel should read:

```
Switch mode on battery: off
Switch mode on AC power: Hybrid
Experimental NVIDIA block: on
Auto apply GPU state: on
External display auto-switch: on
```

Open the **Cardwire** app > Cardwire Settings: it must show the same values
(Switch mode on battery **off**). From Konsole:

```bash
liberalis-power dgpu-cutoff status | grep cardwire
# cardwire_battery_switch=false
# cardwire_source=cardwired      (read from the running Cardwire, not a file)
```

If it still says `true`: `sudo /usr/libexec/liberalis/liberalis-dgpu-cutoff cardwire-sync`
and send the output.

## 4. Unplug: GPU off, about 5 W

1. Close games and anything using the NVIDIA GPU. Unplug any monitor.
2. Unplug the charger. Wait **1 minute**.
3. In Liberalis Power > Status, **NVIDIA GPU** should say **Off** and the
   Cardwire tile **Integrated**. Battery draw should settle near 5 W.

```bash
cat /sys/class/firmware-attributes/*/attributes/dgpu_disable/current_value
# 1
journalctl -t liberalis-dgpu-cutoff -b --no-pager | tail
# ... Cardwire: switched to Integrated (was hybrid)
# ... dGPU cut off for battery (dgpu_disable=1)
```

If it waits instead, the status shows which app holds the GPU, e.g.
`waiting: in use by steam(4242)`. kwin_wayland and cardwired are no longer
named there. Close that app; it retries every 3 minutes.

## 5. Plug in: GPU back

Plug the charger in and wait about 20 seconds.

```bash
lspci | grep -i nvidia          # the GPU is listed again
cardwire get                    # Current Mode: Hybrid
```

Status shows NVIDIA GPU **On** and Cardwire **Hybrid**. Start a game with
"Launch using discrete GPU" to confirm the RTX 5080 works.

If the GPU is missing while plugged in: Liberalis Power > GPU >
**Restore GPU now**, or `sudo liberalis-power dgpu-restore`; if it is still
missing, reboot while plugged in.

## 6. Desktop on Radeon only (optional)

Unplug any HDMI or right-hand USB-C monitor first: those ports stay dark
while this is on (the left-hand USB-C port keeps working).

1. Liberalis Power > GPU > tick **Run the desktop on the Radeon GPU only**,
   read the warning, click **Turn it on**, enter your password.
2. Log out and back in.
3. Check:

```bash
liberalis-power desktop-radeon status
# desktop_radeon=on
# this_session=/dev/dri/by-path/pci-0000\:65\:00.0-card
sudo fuser -v /dev/nvidia* 2>&1 | grep kwin     # no output: KWin left the NVIDIA GPU
```

**If the desktop does not start** after logging in: try logging in once more
(after two failed logins it is skipped automatically), or press
Ctrl+Alt+F3, log in and run `sudo liberalis-power desktop-radeon off`, then
Ctrl+Alt+F1 (or F2) and log in again.

To turn it off: untick it in Liberalis Power and log out and in.

## 7. Welcome helper log

Run any Welcome install (or look at the last log): the first lines say
`build V1.2.2` and `Package release 45`.

## 8. Undo (only if something is wrong)

```bash
sudo ./scripts/liberalis-rollback-1.2.2.sh --dry-run
sudo ./scripts/liberalis-rollback-1.2.2.sh
```

It turns the NVIDIA GPU back on, turns Desktop on Radeon only off, puts
Cardwire back in Hybrid and restores the V1.2.1 files. Reboot afterwards.

## What to send back

- Screenshots of Liberalis Power > Status on battery and plugged in.
- `liberalis-power status` (plugged in and unplugged).
- `journalctl -t liberalis-dgpu-cutoff -b --no-pager`
- Battery draw after 5 minutes unplugged and idle.
