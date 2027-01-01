# Testing Liberalis V1.2.3 (draft, 15 Nov 2026)

The V1.2.3 upgrade is cumulative. It detects the installed version and
skips steps already done: a fresh V1.1 (or V1.2 / V1.2.1) install gets the
earlier upgrades in the same run; a machine already on V1.2.2 only gets the
V1.2.3 files. It is safe to rerun. About 20 minutes on the G14. Type the
commands exactly as shown. Lines starting with `#` are notes, you don't
type them. You can stay plugged in until step 3.

On a VM (Proxmox/QEMU or any machine without ASUS firmware, a dGPU switch
or a battery) the upgrade still runs cleanly: ASUS, dGPU, TDP and
battery-only parts print `skipped: not applicable on this hardware`, the
matching systemd units stay inactive, and Liberalis Power status shows
those items as not applicable. There should be no errors and no failed
services. You can stop after step 1 on a VM.

No reboot is required after the upgrade. On the G14, close and reopen
Liberalis Power so the slower Cardwire polling takes effect.

## 1. Upgrade in place

Copy `liberalis-v1.2.3-bundle.zip` to the machine, open Konsole in that folder:

```bash
unzip liberalis-v1.2.3-bundle.zip
cd liberalis-kickstart
sudo ./scripts/liberalis-upgrade-1.2.3.sh --dry-run   # only shows what it would do
sudo ./scripts/liberalis-upgrade-1.2.3.sh             # does it
```

You should see a `Detected V1.x: …` line (which earlier upgrades it will
apply or skip), then `update` or `new` lines, and `Summary: ...`. On the
G14, also a line about `liberalis-dgpu-after-graphical.timer`. On a VM,
`skipped: not applicable on this hardware` for the dGPU cutoff, ASUS TDP
and battery-only settings. Run it a second time: it ends with
`Detected V1.2.3: skipping V1.2, V1.2.1 and V1.2.2` and
`Summary: 0 new, 0 updated`. Close Liberalis Power if it is open, then
open it again.

## 2. Cardwire is running

Open the **Cardwire** app: it should open normally, not show
`org.freedesktop.DBus.Error.ServiceUnknown` / “The name is not activatable”.
In Liberalis Power > Status, **Cardwire** should say it is running (or
**Stopped** in red if it is not — send that status if so).

```bash
systemctl is-active cardwired.service
# active
liberalis-power status | grep -i cardwire
```

## 3. Live unplug: GPU off, about 6 W (the V1.2.2 bug)

Start **plugged in**, with the cutoff on, Desktop on Radeon only on, and
the 5080 visible (`nvidia-smi` works). Close games and anything using the
NVIDIA GPU. Unplug any monitor.

1. Unplug the charger. Wait **1 minute**.
2. Battery draw should settle near 6 W. Status should show NVIDIA GPU **Off**
   (not **Stuck**), Cardwire running, `dgpu_disable=1`, and the GPU **not**
   on the PCI bus.

```bash
liberalis-power status
sudo fuser -v /dev/nvidia* 2>&1
# no holders, or the nodes are gone
journalctl -t liberalis-dgpu-cutoff -b --no-pager | tail -40
# look for: stopping cardwired, writing dgpu_disable=1,
# NVIDIA GPU has left the PCI bus, starting cardwired again
# there must be only one cutoff at a time (no two "switched to Integrated"
# lines with the same timestamp from two PIDs)
```

If it waits instead, the status shows which app holds the GPU. Close that
app; it retries every 3 minutes. If it says the desktop is not up yet, wait
for the 45-second timer after login.

## 4. Plug in: GPU back, cardwired stays up

Plug the charger in and wait about 30 seconds.

```bash
lspci | grep -i nvidia          # the GPU is listed again
nvidia-smi                      # the 5080 is usable
systemctl is-active cardwired.service
# active
journalctl -t liberalis-dgpu-cutoff -b --no-pager | tail -20
# dgpu_disable=0, PCI rescan, then starting/restarting cardwired
# (cardwired starts only after the GPU is back)
```

The Cardwire app should still open. Status shows NVIDIA GPU **On** and
Cardwire **Hybrid**.

## 5. Live unplug again, no reboot

Unplug once more, wait a minute, and confirm draw drops near 6 W again and
`dgpu_disable=1` with the GPU off the PCI bus. This is the case that failed
in V1.2.2.

## 6. If the screen stays black after the boot splash

This was a race at boot: two cutoff runs wrote `dgpu_disable` while asusd
was still starting, asusd timed out, and the display manager never started.
V1.2.3 defers the battery cut until ~45 s after the desktop is up. If it
still happens:

1. Press Ctrl+Alt+F3, log in, and run:

```bash
sudo liberalis-power dgpu-restore
sudo liberalis-power desktop-radeon off
systemctl is-active asusd.service sddm.service cardwired.service
# or, if the greeter is plasmalogin: systemctl is-active plasmalogin.service
journalctl -t liberalis-dgpu-cutoff -b --no-pager
journalctl -u asusd.service -b --no-pager | tail -40
ls /dev/dri/by-path
printf '%s\n' "$KWIN_DRM_DEVICES"
```

2. Reboot **plugged in**. Send the command output and the two journals.

If this happens on two boots in a row, V1.2.3 turns the cutoff off
automatically. Liberalis Power (Status and the GPU tab) shows why, with
**Turn the cutoff back on**. The journal has a line starting
`dGPU battery cutoff: automatically OFF`.

A stuck half-state (firmware says off, GPU still on PCI) shows as **Stuck**
in Liberalis Power. On battery the next apply finishes the cutoff; plugged
in, or `sudo liberalis-power dgpu-restore`, brings the GPU back.

## 7. Battery TDP already on

In Liberalis Power > Battery, **Battery power limit (TDP)** should already
be checked if Quiet is at 18/25/35 W (extra Nv fields do not matter).
Clicking it on again should say it is already on, not a failure. If the
limits are different, it explains that `--force` is needed, without a red
failure.

```bash
liberalis-asusd-tdp status
# battery tuning: … (Liberalis battery TDP: ON)
sudo liberalis-asusd-tdp on
# OK battery TDP already on for Quiet …
```

## 8. Undo (only if something is wrong)

```bash
sudo ./scripts/liberalis-rollback-1.2.3.sh --dry-run
sudo ./scripts/liberalis-rollback-1.2.3.sh
```

It turns the NVIDIA GPU back on if Liberalis switched it off, restores the
V1.2.2 files, and leaves the cutoff setting and Desktop on Radeon only as
they were. Reopen Liberalis Power afterwards.

## What to send back

- `liberalis-power status` after the first live unplug and after plugging in.
- `journalctl -t liberalis-dgpu-cutoff -b --no-pager`
- `sudo fuser -v /dev/nvidia*` while unplugged.
- Battery draw after a minute idle on battery, then after plugging in.
- Whether the Cardwire app opened without a ServiceUnknown error.
