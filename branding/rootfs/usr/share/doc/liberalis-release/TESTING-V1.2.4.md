# Testing Liberalis V1.2.4

15 November 2026 (America/Chicago). Use this on an installed system
(the G14 GA403WW, or a VM for the upgrade-only checks). This is not a
new live ISO.

V1.2.4 is a normal full bundle, same as V1.2.3. Unzip it and run the
upgrade. Rebuilding the zip yourself (`./build.sh`) is documented in
`BUILDING.md`; a later small change-file workflow starts with V1.2.5
(BUILDING.md steps 11 to 14).

## 1. Upgrade (BUILDING.md steps 8 to 10)

Copy the bundle to the machine (Downloads is typical). In Konsole:

```bash
cd ~/Downloads
unzip -o liberalis-v1.2.4-bundle.zip
cd liberalis-kickstart
sudo ./scripts/liberalis-upgrade-1.2.4.sh --dry-run
sudo ./scripts/liberalis-upgrade-1.2.4.sh
sudo ./scripts/liberalis-upgrade-1.2.4.sh
```

The dry run must change nothing. The first apply should detect your
current version (V1.2.3 only gets the 1.2.4 files; older versions get
the earlier upgrades in the same run). The second apply should end with
`Summary: 0 new, 0 updated`. Close Liberalis Power if it is open, and
open it again.

On a VM (no battery, no ASUS firmware, no NVIDIA) the log must include
`skipped: not applicable on this hardware`, with no errors and no
failing Liberalis services. `liberalis-power status` shows those parts
as not applicable.

Undo, if you need to, is `sudo ./scripts/liberalis-rollback-1.2.4.sh`
(back to V1.2.3). `--dry-run` first.

## 2. Desktop on Radeon only: EGL pin (needed for a live cut)

Desktop on Radeon only must already be on. **Log out and log in** so
the new env script is sourced (a new shell is not enough).

```bash
echo "$KWIN_DRM_DEVICES"
echo "$__EGL_VENDOR_LIBRARY_FILENAMES"
# Expected: the Radeon by-path node (colons escaped as \:), and
# /usr/share/glvnd/egl_vendor.d/50_mesa.json
fuser -v /dev/nvidia-modeset /dev/nvidia0 /dev/nvidiactl 2>&1 || true
# After this login, kwin_wayland must not hold those nodes.
```

If the json path is empty, check that Desktop on Radeon only is on and
that `50_mesa.json` exists, then log in again.

## 3. Live unplug (the V1.2.3 failure)

With the cutoff on, the desktop on Radeon only (after the relogin
above), and the 5080 already back from a previous AC plug-in:

1. Unplug.
2. `liberalis-power status` should show `dgpu_disable=1`, NVIDIA GPU
   not on PCI, last result a successful cut (or "already off"), not
   `waiting: desktop not up yet`.
3. "Desktop on Radeon only" should say **on, card currently off**, not
   "not available: no NVIDIA GPU".
4. The Cardwire tile / "Cardwire service" should show running or
   stopped correctly, never "Not installed" while `cardwired` is
   running.
5. Draw with the card off should be in the high single digits (about
   8.5 to 9.8 W in the V1.2.3 hand test after the EGL pin).

## 4. AC restore (rescan until the 5080 is back)

Plug in.

```bash
liberalis-power status
# dgpu_disable=0, NVIDIA GPU on PCI = yes, not "switched off by Liberalis".
# If the card is slow to return you may briefly see "restoring".
# If it never returns: "restore failed", then:
sudo liberalis-power dgpu-restore
# or, as a last resort: echo 1 | sudo tee /sys/bus/pci/rescan
```

The 5080 must reappear without a reboot. Cardwire should be Hybrid (or
the mode it had before the cut).

## 5. Battery TDP after a cut or relogin

On battery, after a cut or a new login:

```bash
liberalis-power tdp status
# asusd Quiet tuning 18/25/35, and live limits 18/25/35, not 35/35/65.
# If live values are wrong:
liberalis-power tdp reapply
# that runs: asusctl profile set Quiet   (no -P)
```

Also check after an unplug (power-source change).

## 6. Cardwire GUI

After a restore, you can open the Cardwire GUI. If the 5080 goes off or
stays missing, run `sudo liberalis-power dgpu-restore`. A successful
Liberalis restore always sets Hybrid (or the saved mode) again. Leave
Cardwire AutoApply, AC mode, display switch, and NVIDIA block alone.

## 7. What the offline tests already cover

`scripts/test-v1.2.4.sh` (run by `./build.sh`) checks the EGL export
(with and without the json), restore polling until vendor 10de appears,
accurate restore success/failure, TDP `asusctl profile set Quiet` and
live PPT verify, already-off last result, session-up, desktop-gpu
"card currently off", gpu_restore=pending/failed, Cardwire running when
D-Bus props are missing, the cumulative 1.2.4 upgrade (from V1.2.3 and
from V1.1), a second idempotent run, rollback to V1.2.3, and the VM
skip path. V1.2 and V1.2.3 tests still run as well.
