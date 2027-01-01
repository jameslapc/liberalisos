# Testing Liberalis V1.2.6

29 November 2026 (America/Chicago). Use this on the installed G14.

## 1. Apply

Either rebuild and upgrade (BUILDING.md steps 11 to 14):

```bash
cd ~/Downloads/liberalis-kickstart
./build.sh
sudo ./scripts/liberalis-upgrade-1.2.6.sh --dry-run
sudo ./scripts/liberalis-upgrade-1.2.6.sh
sudo ./scripts/liberalis-upgrade-1.2.6.sh      # second run: Summary: 0 new, 0 updated
```

Or use the quick `apply-on-laptop.sh` from the change zip (see its README).
Undo with `sudo ./scripts/liberalis-rollback-1.2.6.sh`.

## 2. Unplug: the rail goes off

Log out and back in once after the upgrade, then unplug the charger and wait
about 30 s.

```bash
liberalis-power status                # dGPU: switched off; dGPU power rail: off
liberalis-dgpu-cutoff status | grep -E 'dgpu_rail|reboot'
journalctl -t liberalis-dgpu-cutoff -b | tail -20
```

You want to see `the firmware ejects the GPU`, then `dGPU power rail
\_SB_.PCI0.GPP9.PG00 is off`. There should be no `removing NVIDIA GPU` line.

Battery draw at an idle desktop should be about 5 to 6 W (V1.2.5: about
16 W):

```bash
for i in $(seq 60); do echo "$(cat /sys/class/power_supply/BAT1/current_now) $(cat /sys/class/power_supply/BAT1/voltage_now)"; sleep 1; done \
  | awk '{s+=$1*$2/1e12} END {printf "%.2f W\n", s/NR}'
```

If the log says `still open by kwin_wayland`, log out and back in. (An
external display on the NVIDIA port also keeps KWin on the GPU, and that is
expected.)

## 3. Plug in: the GPU comes back without a rescan

Plug the charger in and wait about 5 s.

```bash
liberalis-power status                # dGPU: on; no REBOOT RECOMMENDED
nvidia-smi -L
journalctl -t liberalis-dgpu-cutoff -b | grep -E 'back at|rescan|reboot'
```

You want `NVIDIA GPU is back at 0000:64:00.0 (power rail on)`, and no
`PCI rescan` line. Start a game or `nvidia-smi` to confirm the GPU works.

## 4. Unplug and plug again, three times

Every cut should reach `rail ... is off`, and every plug-in should report the
GPU back within a few seconds.

## 5. Suspend and resume

- On battery, with the GPU cut: suspend, resume, check that the rail is
  still off and the draw is still low.
- On AC: suspend, resume, check `nvidia-smi -L`.
- Suspend on battery, plug in while asleep, then resume: the GPU should be
  back within about 30 s.
- 1.2.6.4 second-sleep test: start on battery, cutoff enabled, GPU on.
  Sleep and wake. Within about 15 s close the lid again. Leave it asleep
  for at least 5 minutes. Wake. Expect no `marker is still there` warning,
  a fresh ~20 s wait, then a normal cut.
- 1.2.6.4 unplug-while-asleep. Save open work first: the old behaviour was
  a hard hang.
  1. Plugged in, cutoff enabled, GPU on, suspend.
  2. Pull the charger while asleep and wait at least 5 minutes.
  3. Wake. Expect a normal screen, then `resume-settle: deferring cut` and
     `settled after Ns` lines, then a normal cut about 20 s after waking.
  4. Run this at least three times (timing race).

## 6. If Liberalis Power says "Reboot recommended"

A kernel task is stuck in PCI hot-plug, or the GPU did not come back.
Save the log first, then reboot:

```bash
journalctl -b -t liberalis-dgpu-cutoff -t kernel > ~/dgpu-v126.log
sudo cat /proc/*/stack 2>/dev/null | grep -E 'nv_pci_remove|acpiphp|rescan_store' | sort | uniq -c
```

After the reboot the GPU is back (`dgpu_disable=0` was already written).

## 7. Second-pass checks (review fixes)

- Unplug: the log should go from `NVIDIA device nodes released` to
  `writing dgpu_disable=1` in about a second (it used to take ~15 s).
- Unplug and plug back in within ~10 s: the GPU must be back on AC
  (`the power source changed during this run` in the log, or a normal
  restore).
- Suspend on battery, plug in while asleep, resume: about 20 s later
  `NVIDIA GPU is back`.
- `liberalis-power status` while the cut waits for a holder: Cardwire stays
  in Hybrid (nothing is switched for a blocked cut).

## 8. Second-review checks

- After a plug-in: `systemctl is-active nvidia-powerd` says `active`, and
  in `journalctl -u nvidia-powerd` there is no
  `Failed to get attached GPU ID's` after the replug time.
- Unplug, wait ~5 s, close the lid: the laptop suspends normally;
  `journalctl -b -u systemd-suspend` shows no freezer errors.
- After any "reboot recommended" that turns out to be a slow eject, the
  next unplug or plug clears it (`reboot no longer needed` in the log).

## 9. Third-review checks

- Plug in and unplug ten times in a row (wait for each cut and restore to
  finish). After each plug-in, `journalctl -u nvidia-powerd -b | tail`
  shows no new `Failed to get attached GPU ID's`, and
  `systemctl is-active nvidia-powerd` says `active`.
- Two failed cuts: open the NVIDIA GPU right after the final holder check
  (for example start `nvidia-smi -l 1` about a second after unplugging), so
  the cut fails twice. (`scripts/test-v1.2.6.sh` covers the same case on the
  fake G14 with `LIBERALIS_DGPU_TEST_EJECT_SLOW=finish`.) The second failure logs `the cut
  failed twice this boot`; no third `writing dgpu_disable=1` follows on
  later retries. Plug in and unplug again: the cut is tried again.

## 10. Fourth-review check (nvidia-powerd after plug-in)

Plug in and unplug 5-10 times (let each cut and restore finish), then:

```bash
journalctl -b -u nvidia-powerd | grep -c "Failed to get attached GPU"
journalctl -b -t liberalis-dgpu-cutoff | grep -E "driver is not ready|starting it once more"
```

Expect no "not ready" lines on a healthy plug-in. For the first command,
count only lines logged right after a plug-in: just after an unplug,
cardwired falls back to Hybrid with no NVIDIA GPU and starts nvidia-powerd,
which logs that line once and exits. That is harmless, since there is no
GPU to boost. To count only from now on, use `--since` with the time you
start the test.

## 11. Plug-in restore with the root-port wake (23:10 field failure)

On battery, after a cut, wait at least 30 s, then check that the port is asleep:

```bash
cat /sys/bus/pci/devices/0000:00:03.1/power/runtime_status   # expect: suspended
cat /sys/bus/pci/devices/0000:00:03.1/power/control          # expect: auto
```

Do not run `lspci` or open Steam during this test: either one wakes the port
and hides the problem. Plug in, then:

```bash
journalctl -b -t liberalis-dgpu-cutoff --since -2min | grep -E "waking root port|root port 0000:00:03.1|fallback|GPU is back|did not come back"
ls /proc/driver/nvidia/gpus/
cat /sys/bus/pci/devices/0000:00:03.1/power/control           # expect: auto again
```

Expect `waking root port ... 1s into the write`, then `root port 0000:00:03.1:
active, power rail on`, then `NVIDIA GPU is back`, all within a few seconds,
with no "Failed to set" line and no fallback. Repeat 10 times, waiting at
least 2 minutes after each cut. If "fallback 1" or "fallback 2" ever shows up,
save `journalctl -b -k | grep -E "pciehp|03.1"` and the lines above.

Control check (optional, it reproduces the failure): set `DGPU_PORT_WAKE=0` in
`/etc/liberalis/power.conf` and repeat one cycle without touching the PCI
bus. Expect the 20 s write error and "did not come back". Then remove that
line and plug out and in again: this time the GPU should come back with no
reboot.

## 12. Shutdown and boot on battery after a cut (sixth review)

1. Before the test, `systemctl is-active liberalis-dgpu-pre-shutdown.service`
   must say `active`. If it does not, stop.
2. On battery, let the cut finish (`liberalis-dgpu-cutoff status` shows
   `dgpu_disable=1`), then shut down with the charger unplugged.
3. Boot on battery. Expect the GPU to stay off (the cut runs again after the
   desktop is up) and no "Reboot recommended":

   ```bash
   journalctl -b -1 -t liberalis-dgpu-cutoff -o short-precise
   liberalis-dgpu-cutoff status | grep -E "dgpu_disable|reboot"
   ```

   The previous boot's shutdown lines should show, in order,
   `pre-shutdown: persisting dgpu_disable=0 with wake`, the
   `waking root port` line, then `pre-shutdown: dgpu_disable=0`. There
   should be no later `writing dgpu_disable=0` from the late shutdown step.
   The write takes about 7 s, not about 20 s, and nothing says `Timed out`.
4. Plug in, or shut down and boot on AC. Expect the GPU to be back:

   ```bash
   ls /proc/driver/nvidia/gpus/                      # one 0000:64:00.0 directory
   cat /sys/bus/pci/devices/0000:00:03.1/power/control   # auto
   ```

## 13. After a repeated restore write (seventh review)

On any run in section 11 that logs "writing dgpu_disable=0 once more":

```bash
journalctl -b -t liberalis-dgpu-cutoff | grep -E "once more|holding the NVIDIA GPU awake"
journalctl -k -b --since "<time of that line>" --until "<that time + 30 s>" | grep -iE "xid|pcieport|acpiphp|nvidia"
nvidia-smi
```

Expect "holding the NVIDIA GPU awake 10s more" right after it. In the kernel
log, around 6 s after the repeat (the firmware's second bus check), expect no
Xid line, no pcieport error and no "Card not present". `nvidia-smi` should
list the GPU.
