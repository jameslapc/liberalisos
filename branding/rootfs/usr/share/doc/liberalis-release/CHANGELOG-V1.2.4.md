# Liberalis V1.2.4 changelog

15 November 2026 (America/Chicago). Built on the V1.2.3 tree. This is a
normal full bundle (`liberalis-v1.2.4-bundle.zip`), same delivery as
V1.2.3. Upgrade in place; no reinstall and no new live ISO.

These are the fixes from live G14 testing of V1.2.3 (Ryzen AI 9 HX 370,
Radeon 890M, RTX 5080).

## Desktop on Radeon only: pin Mesa's EGL vendor

`kwin_wayland` still held `/dev/nvidia-modeset` even with
`KWIN_DRM_DEVICES` pinned to the Radeon (the `\:` escaping was already
fine). The cause was NVIDIA's EGL vendor library loading in KWin.

When Desktop on Radeon only is on and
`/usr/share/glvnd/egl_vendor.d/50_mesa.json` exists, the Plasma env
script now also exports:

```
__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
```

It does nothing if the pin is off or the json is missing. After a
relogin there were no holders, a live cut worked, and with the card off
the draw was about 8.5 to 9.8 W.

## AC restore: poll PCI rescan until 10de is back

V1.2.3 could report `restore FAILED: dgpu_disable stays 0` and leave the
card missing from PCI. A manual `echo 1 > /sys/bus/pci/rescan` brought
it back. Two bugs:

- The sysfs write can return an error even after `dgpu_disable` is
  already 0, so the restore skipped the rescan.
- A short rescan loop was not always enough.

After writing 0 (or seeing that it is already 0), Liberalis now rescans
every 1 s for up to about 20 s until vendor `10de` appears, then
restarts cardwired and reports success or failure accurately.

## Battery TDP re-applied after cut, login, and power-source change

After a relogin or cut on battery, live limits could stay at 35/35/65 W
even though asusd Quiet tuning was 18/25/35 W. `asusctl profile set
Quiet` (the syntax is `profile set|get|list|next|tuning`, no `-P`)
pushed the stored tunings live. Liberalis now re-applies the battery
profile after a successful or already-off cut, after the session is up,
and on a battery power-source change, then checks the live PPT values.
`liberalis-power tdp reapply` does the same by hand.

## Status and Liberalis Power

- Cut "last result" is updated when the card is already off, so it no
  longer stays on `waiting: desktop not up yet` after login. The
  session-reached path unit now runs `session-up` (finish a deferred
  cut, refresh last result, re-apply TDP).
- "Desktop on Radeon only" stays available when the NVIDIA card is just
  cut off: it shows **on, card currently off**, not "not available: no
  NVIDIA GPU".
- The Cardwire tile uses systemd to see whether `cardwired` is running,
  so a failed D-Bus read while the GPU is gone no longer shows "Not
  installed". Settings may say they could not be read; that is normal
  with the card off.
- On AC with `dgpu_disable=0` but the GPU not on PCI, status shows
  **restoring** or **restore failed**, not "switched off by Liberalis".

## Cardwire GUI / AutoApply

Opening the Cardwire GUI (or AutoApplyGpuState) can fight the cutoff and
leave the 5080 off or unrestored. Liberalis does not change Cardwire's
AutoApply, AC mode, display switch, or NVIDIA block. After a successful
restore it always re-asserts Hybrid (or the mode saved before the cut)
once the card is back on the bus.

## Upgrade

`scripts/liberalis-upgrade-1.2.4.sh` is cumulative and idempotent, with
`--dry-run`. From V1.1 it applies 1.2, 1.2.1, 1.2.2 and 1.2.3 first,
then 1.2.4. From V1.2.3 it only applies the V1.2.4 files. On a VM, or
any machine without ASUS firmware, a dGPU switch, or a battery, those
parts are skipped with `skipped: not applicable on this hardware`.
Undo with `scripts/liberalis-rollback-1.2.4.sh` (back to V1.2.3).

Settings are kept. The script does not touch `/home`, the undervolt
setting, repos, audio, asusd fan curves, or Cardwire settings (except
the cutoff's usual "Switch mode on battery" off, already done in V1.2.2,
and re-asserting the mode after a restore).
