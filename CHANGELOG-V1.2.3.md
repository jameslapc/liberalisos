# Liberalis V1.2.3 (15 Nov 2026)

Built on V1.2.2. Upgrade in place with `scripts/liberalis-upgrade-1.2.3.sh`
(V1.1, V1.2, V1.2.1 and V1.2.2 machines all work; older ones get the earlier
steps in the same run). Undo with `scripts/liberalis-rollback-1.2.3.sh`.

## Fixed: live unplug did not power the NVIDIA GPU off

V1.2.2's cutoff worked at boot on battery (about 6.5 W) and restore on AC
was fast, but a live unplug after the GPU had been back on AC failed. The
journal showed Cardwire switching to Integrated, then 16 seconds later
"writing dgpu_disable=1 failed; bringing the GPU back". `fuser` showed
cardwired holding `/dev/nvidia0` and `/dev/nvidiactl`. The firmware will
not take `dgpu_disable=1` while those nodes are open. The end state was
stuck halfway: `dgpu_disable` read 1, the GPU was still on the PCI bus,
Cardwire was in Hybrid, and draw was back around 17 W. The rollback did
not fully restore either.

V1.2.3 now, on battery:

1. switches Cardwire to Integrated (as before);
2. if cardwired still holds `/dev/nvidia*`, stops `cardwired.service` and
   waits until it has released the nodes (real apps still block the cutoff;
   `kwin_wayland`, `nvidia-powerd` and `nvidia-persistenced` stay on the
   ignore list);
3. writes `dgpu_disable=1`, waits until the GPU has left the PCI bus, then
   starts cardwired again.

If the write still fails, it fully restores: write 0, PCI rescan, Cardwire's
previous mode, and start cardwired. An EXIT trap starts cardwired again if
that path is skipped (failure or early return), so the Cardwire app does not
sit on “The name is not activatable”. A systemd drop-in restarts cardwired
on a crash (`Restart=on-failure`). `liberalis-power status` flags it when
cardwired is down.

A stuck half-state (`dgpu_disable=1` but the GPU still on PCI) is flagged
in `liberalis-power status` and repaired: the cutoff is finished on battery,
or the GPU is restored on AC (or with `sudo liberalis-power dgpu-restore`).

Restore always writes 0, rescans, then restarts cardwired and waits until
it is up, so the next unplug is not racing a restart.

## Fixed: two cutoff runs at boot raced asusd and left a black screen

A previous boot journal showed two `liberalis-dgpu-cutoff` processes both
switching Cardwire to Integrated and both failing `dgpu_disable=1` 15
seconds later, at the same moment asusd timed out (`asus_armoury: Failed
to set current_value`, then `asusd.service: Failed with result 'timeout'`
and `asus-shutdown.service` failed on the dependency). There were no
sddm/plasmalogin entries: the display manager never started.

Those two instances were the boot unit (`liberalis-dgpu-cutoff boot`) and
`liberalis-power-source apply`. The udev rule starts power-source with
`--no-block` when a power-supply event is reported at boot; that is a
separate systemd transaction, so `Before=liberalis-power-source.service`
on the cutoff unit does not serialize them. Both wrote `dgpu_disable`
while asusd was still activating (they share the `asus_armoury` firmware
attributes).

V1.2.3:

- takes a flock lock so only one cutoff runs at a time (boot, udev,
  the timer, restore, and the Power app);
- orders the cutoff after `asusd.service` and waits until asusd is
  active, with a timeout, and never writes `dgpu_disable` while asusd
  is activating;
- defers the *battery* cut at boot until about 45 seconds after
  `graphical.target` (`liberalis-dgpu-after-graphical.timer`). A live
  unplug after the desktop is up still cuts right away;
- retries firmware write errors with backoff (1 s, 2 s, 4 s).

On AC, boot still restores the GPU (after asusd), so the next session can
use it. The cutoff unit no longer has `Before=display-manager.service`.

## Fixed: Liberalis Power spammed cardwired's journal

The app was reading Cardwire's D-Bus properties about every 3 seconds
(several `Properties.Get` calls each time, logged at INFO). It now reads
them every 30 seconds, or immediately when you open the GPU section or
after a change, and batches each interface with one `GetAll`.


## Fixed: battery TDP reported a failure when it was already on

Turning the battery power limit on when Quiet already had the Liberalis
values (PL1 18 W, PL2 25 W, PL3 35 W) plus extra `Nv*` fields (temperature
target, dynamic boost) compared the whole group and treated it as a foreign
custom limit. The helper then printed `RESULT_FAIL … rc=3`. It now compares
only the three PPT keys, reports "already on" with `RESULT_OK`, and tags
status as `(Liberalis battery TDP: ON)`. Only differing PL1/PL2/PL3 values
need `--force`. Liberalis Power explains that case instead of showing a
failure.

## Added: boot safety net for the dGPU cutoff

A marker is set at boot on battery and is cleared only after the desktop
session is up (user autostart `liberalis-session-up`) and the deferred
cutoff has finished. If two consecutive boots never clear it — the pattern
of a black screen that never reaches a login — the cutoff turns itself off,
logs why, and Liberalis Power (Status and the GPU tab) shows a notice with
a one-click re-enable.

## Cumulative upgrade, including on a VM

`liberalis-upgrade-1.2.3.sh` is cumulative: it reads `BUILD_ID` and skips
steps already done. A fresh V1.1 install gets V1.2, V1.2.1 and V1.2.2
first, then V1.2.3, in one run. A machine already on V1.2.2 only gets the
V1.2.3 files. A second run changes nothing.

On a VM (systemd-detect-virt) or any machine without ASUS firmware, a
dGPU switch, or a battery, those parts print
`skipped: not applicable on this hardware`. The matching systemd units
have a `ConditionPathExists` so they stay inactive (no failed services).
`liberalis-power status` shows them as not applicable.

## Smaller fixes

- Desktop on Radeon only waits a few seconds for the Radeon by-path node
  at login, and the Plasma env script will not export `KWIN_DRM_DEVICES`
  if that path is missing (a missing path can black the screen).
- Version 1.2.3 everywhere (os-release, Welcome footer, packages).
