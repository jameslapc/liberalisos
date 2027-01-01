# Testing Liberalis V1.2.5

29 November 2026 (America/Chicago). Use this on the installed G14.

## 1. Apply

Either rebuild and upgrade (BUILDING.md steps 11 to 14):

```bash
cd ~/Downloads/liberalis-kickstart
./build.sh
sudo ./scripts/liberalis-upgrade-1.2.5.sh --dry-run
sudo ./scripts/liberalis-upgrade-1.2.5.sh
sudo ./scripts/liberalis-upgrade-1.2.5.sh      # second run: Summary: 0 new, 0 updated
```

Or use the quick `apply-on-laptop.sh` from the change zip (see its README).

## 2. The boot unit is fixed

```bash
systemctl status liberalis-dgpu-cutoff.service --no-pager
```

It should say `active (exited)`, not `failed`. Reboot once while plugged
in and check again. Then:

```bash
journalctl -b -t liberalis-dgpu-cutoff --no-pager
```

There should be no `unbound variable` line, and every message should
appear only once.

## 3. Unplug (battery cut)

Unplug, wait about a minute, then run `liberalis-power status`. Expect
`dgpu_disable=1` and the GPU off the PCI bus. In
`journalctl -b -t liberalis-dgpu-cutoff`, a "Failed to set
dgpu_disable=1" line may still appear, but it is followed straight away by
"treating the write as successful", with no "retrying" lines.

## 4. Plug back in (restore)

Plug in and wait about 15 s. `liberalis-power status` should show the
NVIDIA GPU back. The log normally shows the GPU back with no
"PCI rescan" line. If a rescan was needed, it names
`root port 0000:00:03.1`. If you ever see "stuck in the kernel", reboot
while plugged in and send the log.

## 5. Resume on battery

Plug in, close the lid (sleep), unplug, then open the lid. The log should
say `just resumed: delaying the dGPU cutoff ~20s`, and the cut should
follow about 20 s later.

## 6. Login safety net

After a reboot, `journalctl -b -u liberalis-dgpu-session-reached.service`
should show it doing real work only after you log in. A run at boot, if
any, only says "has not written the session flag yet".

## 7. Power app

Open Liberalis Power for a few minutes, then:

```bash
journalctl -b -u cardwired --since "-5 min" --no-pager | grep -c dispatch_call
```

Expect a handful of lines, not hundreds.
