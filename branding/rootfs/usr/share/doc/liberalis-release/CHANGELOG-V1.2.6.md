# Liberalis V1.2.6 changelog

29 November 2026 (America/Chicago). Built on V1.2.5 and shipped as change
files, like V1.2.5: you get the changed files plus `build.sh`, and you
rebuild the bundle yourself (`BUILDING.md`, steps 11 to 14). Upgrade in
place with no reinstall.

Measured on the G14 GA403WW (Ryzen AI 9 HX 370, RTX 5080, kernel 7.3.6,
NVIDIA 620.70.06 open), on battery, idle desktop, 60 s average of
`BAT1 current_now x voltage_now`:

| State | Battery draw |
|---|---|
| GPU on (no cut) | 16.9 W |
| V1.2.5 cut (GPU off the PCI bus, power rail still on) | 16.1 W |
| **V1.2.6 cut (firmware eject, power rail off)** | **5.2 W** |

## The V1.2.5 cut left the dGPU's power rail on

The ACPI tables (SSDT, `\_SB_.PCI0.GPP9`) show how the firmware does it.
Writing `dgpu_disable=1` (ASUS WMI `0x00090020`) sends an eject request to
the GPU (`Notify(PEGP, 3)`) and waits up to 15 s. The power rail, which is
the ACPI power resource `\_SB_.PCI0.GPP9.PG00` (GPIO reset + power enable),
is only switched off in `PEGP._EJ0`. Linux runs `_EJ0` from acpiphp
after it has removed the GPU from PCI.

V1.2.5 removed the GPU from PCI itself, before the write. So the firmware's
eject request found no device, and `_EJ0` never ran. When anything still
had the GPU open, the NVIDIA driver's remove also waited forever in the
kernel (`nv_pci_remove_helper`). That kernel task held the PCI
rescan/remove lock, and so later plug-in rescans hung (state D, unkillable)
until a reboot. That is the V1.2.5 "restore hangs" report.

## What V1.2.6 does

- **No PCI remove from Liberalis.** After the busy checks, the cut writes
  `dgpu_disable=1` and lets the firmware eject the GPU. On the G14 this
  takes about 1 s, and `PG00` then reads off.
- **Every GPU service is stopped first.** cardwired is always stopped for
  the cut, even when it held nothing, and started again afterwards.
  nvidia-powerd and nvidia-persistenced are stopped as before.
- **Strict holder check.** If any process still has the GPU's own nodes
  open (`/dev/nvidiaN`, the NVIDIA `cardN` / `renderD*`), the cut waits and
  says who has them. If that is KWin (an external display on the dGPU, or
  KWin without the V1.2.4 EGL pin), it asks you to log out and back in, or
  to plug in. `DGPU_STRICT_HOLDERS=0` in `/etc/liberalis/power.conf`
  restores the V1.2.5 rule.
- **Rail read-back.** After the cut the script reads `PG00` from
  `/sys/bus/acpi/devices/LNXPOWER:*/status` (the kernel evaluates `_STA`)
  and logs `dGPU power rail \_SB_.PCI0.GPP9.PG00 is off`. If the rail is
  still on, it logs a WARNING and checks for stuck kernel tasks.
  `liberalis-dgpu-cutoff status` has `dgpu_rail=on|off|unknown`.
  Liberalis Power shows "power rail off" or "power rail still ON".
- **No bus-wide PCI rescan on plug-in, boot, resume or shutdown** (see
  "Field fix" below for the one rescan of the GPU's root port). After
  `dgpu_disable=0` the firmware brings the GPU back by itself (about
  0.5 s on the G14, with the rail on and nvidia bound). Liberalis waits up
  to `DGPU_RETURN_WAIT` seconds (30 by default). If the GPU is not back by
  then, it stays off until the next reboot, and Liberalis Power shows
  **Reboot recommended**. Only a manual `liberalis-dgpu-cutoff restore`
  may still rescan the GPU's root port, and never while a reboot is
  recommended.
- **Stuck hot-plug detection.** A kernel task whose stack shows
  `nv_pci_remove`, `acpiphp_disable_and_eject_slot`, `rescan_store`,
  `remove_store` or `pci_stop_and_remove_bus_device`, and still does
  3 s later, sets a flag in `/run/liberalis` until reboot. While the flag is
  set the cut is skipped, and a restore only writes `dgpu_disable=0`, so the
  GPU comes back at the next boot. The CLI shows `REBOOT RECOMMENDED` and
  the Power app shows "Reboot recommended".
- The `/tmp/holders.debug` lines left in the V1.2.5 script are removed.
- New `power.conf` keys (commented, with their defaults):
  `DGPU_RETURN_WAIT=30`, `DGPU_POWER_RESOURCE=_SB_.PCI0.GPP9.PG00`,
  `DGPU_STRICT_HOLDERS=1`.
- The upgrade script never restarts a running power unit. It only resets
  and starts a failed one, so applying it on battery does not cut or
  restore the GPU under you.

## Review fixes (second pass, 29 Nov 2026 evening)

A static review of the 1.2.6 cutoff found these. Each fix has a test in
`scripts/test-v1.2.6.sh` (section 10).

- **No PCI remove left (C1).** While it waited for the GPU to leave,
  the cut still wrote `remove` itself, racing the firmware's eject. It now
  only polls. `pci_remove` is gone.
- **A hung rescan no longer keeps the lock (C2).** Background rescans
  close the lock fd. The lock wait is time-limited: 90 s, or 20 s for
  sleep and shutdown. After that, the run is skipped and logged.
- **A live process on the GPU always blocks (H1).** A process that
  `fuser` still reports blocks the cut, even if it is cardwired. Only a
  process that has already exited is ignored.
- **No 15 s gap before the write (H2, L5).** The cut no longer waits up
  to 15 s for the GPU to runtime-suspend. The last holder check is right
  before the write. This was the ~15 s pause in the 9:42 PM log.
- **`dgpu_disable=1` is never retried (H3).** If the GPU does not leave and
  a kernel hot-plug task is stuck, nothing more is touched: no `0` write, no
  services, no cardwired. The result is "reboot recommended".
- **Time limits (H4).** Every D-Bus call to cardwired has a 2 s limit, and
  every Cardwire CLI call has 5 s. `systemctl stop/start` gets 30 s. The
  apply units now allow 240 s. If systemd stops a run mid-cut (SIGTERM), it
  puts Cardwire, the NVIDIA services and cardwired back. A bash quirk was
  fixed too: a bare `return` inside the exit handler returned the signal's
  status, not the test's.
- **Plug events during a run are not lost (M1).** A plug event during a run
  joins the running job, so `apply` checks the power source again at the end
  and acts once more if it changed.
- **Blocked cuts cost nothing (M2).** A holder that will not go away (KWin on
  an external NVIDIA display) is found before Cardwire or any service is
  touched.
- **Kernel framebuffer on the NVIDIA GPU (M3).** It now blocks the cut. The
  G14 has none today.
- **Rail in the "already off" case (M4).** The rail is read back there too, and
  the root port's runtime state is logged with the rail.
- **asusd at boot (M5).** If asusd is enabled but not started yet during boot,
  the script waits for it.
- **Plug-in while asleep (M6).** The GPU comes back ~20 s after resume, as
  the cut already did.
- **Smaller fixes (L3, L4, L6).** Root `status` uses its own Cardwire cache
  folder per run (L3). A failed cut with `dgpu_disable` still 0 writes
  nothing (L4). `rescan_store`/`remove_store` only count as stuck for a task
  in D state (L6).
- **Not changed (L1, L2).** The test hooks in the environment only matter
  to someone who already controls root's environment, which `sudo`,
  pkexec and systemd all reset. The session flag stays writable by the
  user: it only means "the desktop is up", and the worst a local user can
  do with it is what logging in does.

## Review fixes (second review, 29 Nov 2026 night)

The second review looked at the moment just after `dgpu_disable=1` is
written, while the firmware may still be ejecting the GPU.

- **Nothing reopens the GPU mid-eject (H-A).** After any `dgpu_disable=1`
  attempt that did not end with the GPU gone, the GPU services and
  cardwired start again only when no task is in PCI hot-plug and the GPU
  has been back on the bus with `dgpu_disable=0` for 3 s (up to 20 s).
  Otherwise "reboot recommended" and nothing is started.
- **A killed cut starts nothing after the write (H-B).** The cut has a
  third state once `dgpu_disable=1` is written; if the run is stopped then,
  the exit trap only checks for a stuck task and leaves services and
  cardwired for the next run.
- **No suspend in the middle of an eject (H-C).** While the eject may be
  running, `/run/liberalis-power/cut-critical` exists; sleep-pre and
  shutdown then wait up to 25 s more for the lock.
- **Dynamic Boost after plug-in (M-A).** nvidia-powerd and
  nvidia-persistenced are started only once the GPU is back; started
  earlier, nvidia-powerd exits cleanly with no GPU and systemd does not
  retry it. On the G14 Cardwire happened to start it again.
- **"Reboot recommended" clears itself (M-B)** when nothing is in PCI
  hot-plug and the GPU matches `dgpu_disable`.
- **Reboot text (M-C)** adds: if the screen stays black at the end of the
  reboot, hold the power button for 10 s.
- **Time limits (M-D).** The exit trap never blocks on starts; apply waits
  at most 30 s for the lock (and re-arms the retry if it gives up, L6);
  `TimeoutStartSec=300`, `TimeoutStopSec=45`.
- **Small fixes:** asusd is checked before the final holder check and a
  restart in between writes nothing (L1); a "cannot check" at the
  pre-check touches nothing (L2); a framebuffer on the NVIDIA GPU counts
  even with no device nodes (L3); a service is recorded before it is
  stopped (L4); TDP reapply and the Cardwire CLI never hold the lock (L5);
  header text, an unused variable and the TERM trap tidied (L7-L9).

## Review fixes (third review, 29 Nov 2026 late night)

No High findings. Fixed:

- **nvidia-powerd only once the driver is ready (M1).** The PCI device
  appears a moment before the NVIDIA driver has bound and set the GPU up;
  nvidia-powerd started in that gap exits cleanly ("Failed to get attached
  GPU ID's") and is not restarted. After the GPU is back, the GPU services
  now wait (up to 10 s) until the GPU's driver is `nvidia` and
  `/dev/nvidia0` exists. About 5 s after the start, if nvidia-powerd has
  exited, it is started once more. This applies to every path that brings
  the GPU back.
- **At most two failed cuts per boot (M2).** A cut that fails after
  `dgpu_disable=1` was written is counted in
  `/run/liberalis-power/dgpu-cut-failures`. After two, automatic retries
  stop ("the cut failed twice this boot; retried after next reboot or plug
  cycle"). A successful cut or a plug-in resets the count.
- **No 0 write on top of a running eject (M3).** After a failed eject,
  Liberalis waits up to 20 s for PCI hot-plug to go quiet before writing
  `dgpu_disable=0`. If it never does, nothing is written or started and
  "reboot recommended" is shown.
- **Small fixes:** if the 0 write fails and the firmware still has the GPU
  off, cardwired stays down and the message says so (L1); the last result
  names the real failure (L2); the Cardwire file fallback restarts
  cardwired without blocking, with a 10 s limit (L3); the retry and
  after-graphical units are ordered after `liberalis-dgpu-cutoff.service`,
  so at shutdown they are stopped first (L4); a comment notes that the
  "critical" marker covers more than the eject (L5).

## Review fixes (fourth review, 29 Nov 2026 late night)

- **The driver wait always runs (M-1).** Cardwire's Integrated mode stops
  nvidia-powerd itself, so Liberalis often stopped nothing, skipped the
  driver wait, and restarted cardwired at once; cardwired then started
  nvidia-powerd before the driver was ready. Now every "GPU is back" path
  waits for the driver before cardwired is restarted; only the start of
  services Liberalis stopped depends on the stopped list. The nvidia-powerd
  check ~5 s later runs whenever `nvidia-powerd.service` is enabled (not
  right before a suspend).
- **Driver readiness (L-2)** is the `driver` link pointing at `nvidia` plus
  `/proc/driver/nvidia/gpus/<PCI address>` (created when the driver has
  probed the GPU). `/dev/nvidia0` is no longer used: it is a static node
  that survives the eject.
- **Every failure after the write counts (M-2)**, also the ones that show
  "reboot recommended" (that flag can clear itself later).
- **cardwired and a half-off GPU (L-1).** cardwired is not started while
  `dgpu_disable=1` and the GPU is still on the bus, in any run; this ends
  by itself once a 0 write works. (Replaces the one-run hold.)
- **Small fixes:** the limit message follows `LIBERALIS_DGPU_MAX_FAILS`
  (L-3); `enable` clears the failed-cut count (L-4); the failure message is
  reset at the start of each restore (L-5).

## Wording

The README, release notes, BUILDING and the Welcome app no longer send you to
Fedora or Red Hat for help. Packages are described as "from the base
repos". The legal trademark notice stays.

## Tailscale's install script does not know ID=liberalis (note only)

`curl -fsSL https://tailscale.com/install.sh | sh` stops with
"liberalis isn't supported by this script yet". The script matches
`/etc/os-release` `ID` against a fixed list of distro names that use its
Fedora repo, and it does not read `ID_LIKE`. This is upstream; Liberalis
does not change anything for it. Until Tailscale adds `liberalis` to that
list (or falls back to `ID_LIKE=fedora`), add the repo by hand:

```bash
sudo dnf config-manager addrepo --from-repofile=https://pkgs.tailscale.com/stable/fedora/tailscale.repo
sudo dnf install tailscale
sudo systemctl enable --now tailscaled
```

## Field fix: GPU not back after plug-in (23:10 failure)

On the G14 the kernel owns the GPU slot (native PCIe hot-plug), so nothing
answers the firmware's "bus check" after `dgpu_disable=0`. With the GPU cut,
the empty root port (00:03.1) sleeps in D3cold and the kernel counts the
GPU's power rail (PG00) as off. The rail only comes back when something wakes
the port; at 21:39 and 21:44 something did (Steam's GPU probe), at 23:10
nothing did, so the firmware's 20 s wait ran out and the GPU stayed off.

- Plug-in: about 1 s into the `dgpu_disable=0` write, the root port is woken
  through runtime power management (`power/control=on`), and the kernel turns
  the rail on. Afterwards `power/control` is set back to what it was (normally
  `auto`). It is never set before the write: the firmware ignores the rail
  request until the write has started.
- If the GPU is still missing: the port is power-cycled once (`auto`, then
  `on`). If the rail is on but the GPU still does not show up, there is one
  rescan of that root port only (never the whole bus). Neither runs while a
  kernel task is stuck in PCI hot-plug. Each port write is bounded (10 s); if
  one hangs, you get "reboot recommended" and nothing more is touched.
- If the first write timed out and the GPU came back by this route, the 0
  write is repeated once so the firmware finishes its own steps.
- `DGPU_PORT_WAKE=0` in power.conf turns this off (wait for the firmware only);
  `DGPU_PORT_RESCAN=0` drops the one port rescan.
- The cardwired line no longer says "now that the NVIDIA GPU is back" when it
  is not back.
- Review fixes (fifth review): at the failed-cut limit the last result keeps
  the real reason (L-A); the nvidia-powerd recheck waits from when Cardwire is
  back (L-B) and is skipped at boot (L-C).
- Sixth review:
  - The firmware's restore steps were checked in the DSDT. When the first 0
    write times out, the firmware skips only state steps: a 2 s wait, a wait
    for the GPU's own power-up flag, and the EC power-mode bit. It never
    resets the GPU, takes the link down or switches power there. So the
    repeat write is kept, and it now runs whenever the first write timed
    out (not only after a fallback), with the GPU held awake.
  - At shutdown the port is not woken: 0 is only saved for the next boot.
  - A port write stuck in the kernel (in state D) now counts as "stuck", so
    later runs do not touch the port either.
  - A cut first puts back a port setting that a killed restore left behind.
  - The fallback checks the bus once more before it power-cycles the port.
- Seventh review:
  - After the repeat 0 write the GPU stays held awake for 10 s more. The
    firmware sends a second bus check about 6 s after the write; the hold
    keeps the GPU powered up through the driver until that has passed.
  - The checks that stop the port wake and the fallback now count a task
    only if it is still stuck 3 s later. TuneD's own power/control writes
    on the profile switch (right before plug-in handling) no longer block
    them.
  - The repeat write is a single write, with no retries.
  - Planned for 1.2.7 (not in 1.2.6): run every `dgpu_disable` write in a
    bounded background step, as the port writes already are. The firmware
    has an unbounded wait in its restore path; it has never hung in
    practice.

## Tests

`scripts/test-v1.2.6.sh` (fake G14 with a fake `PG00` power resource) covers:
the native cut with no pre-remove and the rail read-back; cardwired always
stopped and started again; the strict holder check and its opt-out; a
stuck hot-plug task and a rail that stays on, both giving "reboot
recommended"; plug-in with no rescan; a GPU that does not come back; a
manual restore while a rescan is stuck; status, CLI and GUI strings; docs
and versions; and upgrade and rollback in a fake root from V1.2.5 and from
V1.1. The older suites were updated where V1.2.6 changes a rule on purpose
(KWin holding the GPU now blocks the cut, and plug-in no longer rescans).
