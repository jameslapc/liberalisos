# LiberalisOS 45 (Zephyr) — V1.2.1 changelog (draft, 15 Nov 2026)

Small update on top of V1.2. The build is marked **V1.2.1**
(`BUILD_ID="v1.2.1"`, `IMAGE_VERSION="V1.2.1"` in os-release, footer of
Liberalis Welcome). Everything from V1.2 stays as it was.

Why: on the G14 with V1.2 the battery draw was about **16 W**. With the NVIDIA
GPU switched fully off in firmware (`dgpu_disable=1`) it fell to about **5 W**.
But then the GPU disappeared and only came back after writing
`dgpu_disable=0` and rescanning PCI by hand. V1.2.1 does both halves
automatically and safely.

## What is new

1. **dGPU battery cutoff (opt-in, OFF by default).**
   - Turn on: Liberalis Welcome > Optional add-ons > **Power off the NVIDIA
     GPU on battery** (a warning comes first), or
     `sudo liberalis-power dgpu-cutoff on`. Turn off the same way
     (`sudo liberalis-power dgpu-cutoff off`).
   - **On battery:** the GPU is switched off (`dgpu_disable=1`) only when it
     is idle:
     - no program has an NVIDIA device open (`/dev/nvidia*` or the NVIDIA
       render node, checked with `fuser`);
     - no monitor is lit on a port wired to the NVIDIA GPU;
     - the GPU has gone to sleep on its own (runtime-suspended);
     - the GPU switch (MUX) is not in "dGPU only" mode.
     If it is busy, nothing is switched off. The reason is logged and it
     tries again every 3 minutes and on every plug/unplug.
   - **On AC, at boot while on AC, before sleep while on AC, and at
     shutdown:** `dgpu_disable=0`, then a PCI rescan, then a check that the
     GPU is back. The result is logged. The shutdown step means the next
     boot always starts with the GPU on, whatever happens.
   - Hooks into the V1.2 plug/unplug switch (`liberalis-power-source`), so it
     works with both power managers (ASUS hybrid or TuneD only).
   - **Recovery:** `sudo liberalis-power dgpu-restore` forces `dgpu_disable=0`
     and a PCI rescan. If the GPU still doesn't show, reboot while plugged in.
   - **Cardwire:** while the cutoff is on, Cardwire's own "switch mode on
     battery" is turned off (`cardwire config battery-auto-switch false`,
     or the same setting in `/etc/cardwire/cardwire.toml` if the Cardwire
     service isn't running), so the two don't both act on unplug. Its
     previous value is put back when you turn the cutoff off. After the GPU
     comes back, the Cardwire service is restarted so it sees the GPU again
     (it lists GPUs only when it starts, which is why it refused to switch
     back before).
2. **Liberalis Welcome:**
   - The switch with a warning dialog, matching the existing cards.
   - The "Power profile manager" card now reads **ASUS hybrid (asusctl +
     TuneD)** and **TuneD only (tuned-ppd)**, and describes the V1.2 hybrid.
3. **`liberalis-power status`** shows the cutoff (on/off), `dgpu_disable`,
   whether the NVIDIA GPU is on the PCI bus, Cardwire's battery switch, and
   the last cutoff result.
4. **Upgrade and rollback scripts:** `scripts/liberalis-upgrade-1.2.1.sh`
   upgrades from V1.2. From V1.1 it runs the V1.2 upgrade first in the same
   run. `scripts/liberalis-rollback-1.2.1.sh` turns the GPU back on first,
   then goes back to V1.2.
5. `psmisc` (for `fuser`) is installed if it's missing.

## Files

New:
- `/usr/libexec/liberalis/liberalis-dgpu-cutoff`
- `/usr/lib/systemd/system/liberalis-dgpu-cutoff.service`: boot check, and the GPU back on at shutdown. Enabled, but does nothing while the cutoff is off.
- `/usr/lib/systemd/system/liberalis-dgpu-retry.{service,timer}`
- `scripts/liberalis-upgrade-1.2.1.sh`, `scripts/liberalis-rollback-1.2.1.sh`, `scripts/test-v1.2.1.sh`

State files:
- `/etc/liberalis/dgpu-cutoff`: `on` or `off`.
- `/var/lib/liberalis/dgpu-cutoff-active`: Liberalis switched the GPU off.
- `/var/lib/liberalis/dgpu-cutoff.last`: the last result.

Changed:
- `liberalis-power`, `liberalis-power-source` (plus its unit's timeout) and the sleep hook.
- The system preset, both kickstarts' package and `%post` lists, and Liberalis Welcome.
- Release notes, specs and version strings.
- `scripts/validate.sh` and the test suites.

## Known limits

- **Cardwire never writes `dgpu_disable`.** Its current source only blocks
  the GPU through its own eBPF rules. So the firmware switch on the G14 was
  set by something else: most likely asusd's GPU setting, which waits and
  writes at shutdown, so it survives a reboot. While the cutoff is on, the
  Liberalis shutdown step sets it back to 0. If you also switch the dGPU off
  in ROG Control Center, Liberalis turns it back on at shutdown.
- Only a monitor that is actually showing a picture on an NVIDIA port counts
  as busy (reading the plain "connected" state would wake the GPU). A monitor
  that is plugged in but off doesn't stop the cutoff.
- The GPU's own sound device (HDMI audio) goes away with it on battery.
- Needs the ASUS `dgpu_disable` switch. On other laptops the switch is shown
  greyed out (with Show all) and `dgpu-cutoff on` refuses.
