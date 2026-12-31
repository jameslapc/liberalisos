# Liberalis V1.2.5 changelog

29 November 2026 (America/Chicago). Built on the V1.2.4 tree. This is the
first **change-file** release: you get only the changed files plus
`build.sh`, and you rebuild the bundle yourself (`BUILDING.md`, steps 11
to 14). Upgrade in place; no reinstall.

All fixes come from three days of journal logs on the G14 GA403WW
(Ryzen AI 9 HX 370, Radeon 890M, RTX 5080), 26 to 29 November 2026.

## liberalis-dgpu-cutoff.service failed on every boot on AC

```
liberalis-dgpu-cutoff: line 1032: want: unbound variable
liberalis-dgpu-cutoff.service: Failed with result 'exit-code'.
```

`cardwire_back` declared `local want` without a value. The script runs
under `set -u`. The value only gets set when a battery cut saved
Cardwire's old mode (`/var/lib/liberalis/cardwire-mode.prev`). So any boot
on AC without that file died, and so did restore, plug-in and disable.
While the unit was failed, its shutdown step ("GPU back on before
power-off") did not run either. Fix: `local want="" i=0`. New tests cover
boot, restore, plug-in and disable with no saved mode.

## A battery cut took about 50 seconds

When the firmware switch is written, it reports an error after about 16 s
even though the value took. The script retried twice with backoff and only
checked at the end. Now it reads `dgpu_disable` back right after a failed
write and stops if the value is already right. A write that really failed
is still retried, then the GPU is fully restored.

## Plug-in restore hung in the kernel

After `dgpu_disable=0`, a global `echo 1 > /sys/bus/pci/rescan` hung
inside the kernel. Even SIGKILL could not stop it. The GPU never came back
and shutdown waited minutes. In the good case the firmware brings the GPU
back by itself in about 3 s. Now:

- Restore waits up to 12 s (`DGPU_PASSIVE_WAIT`) for that hot-add before
  any rescan.
- Only the GPU's PCI root port is rescanned. Liberalis learns the port
  when it cuts the GPU; it is `0000:00:03.1` on the G14 (`DGPU_ROOT_PORT`).
- Each rescan runs in the background with a 10 s limit. If it is stuck,
  Liberalis stops trying, says "reboot while plugged in", and moves on.
- `liberalis-power-source.service` gets `TimeoutStopSec=20`, so a stuck
  restore cannot hold up shutdown for minutes.

## Battery cut waits about 20 s after resume

The cut used to start 1 s after resume, while asusd was still re-applying
settings and the firmware was sending GPU events. The sleep hook now
writes `/run/liberalis-power/resumed-at`. A cut that is due within 20 s
of that (`DGPU_RESUME_DELAY`) is handed to the new
`liberalis-dgpu-resume.timer` (20 s, runs the existing retry service).

## Black-screen safety net fired at boot instead of at login

The boot step created the session flag, which triggered
`liberalis-dgpu-session-reached.path` straight away. `session-up` then
wrote the flag itself. That cleared the "two boots without a desktop,
turn the cutoff off" guard before anyone had logged in. Now:

- tmpfiles creates the empty flag at boot (`0666`).
- Boot only creates the flag if it is missing and never rewrites it.
- `session-up` does nothing until the user session has written the flag,
  and it never writes the flag itself.

## Liberalis Power flooded cardwired's journal

`cardwired` logged about 900 D-Bus `Get` calls an hour while the Power app
was open, most of a 5.9 MB log. Two bugs stopped the single-GetAll cache
from ever working:

- The GetAll JSON was piped into `python3` while the script came from a
  heredoc, so python read an empty stdin.
- The cache folder lived in root-owned `/run/liberalis-power`, which the
  app (running as you) cannot write.

The JSON now goes in through the environment. A non-root run caches in
`$XDG_RUNTIME_DIR`, and the cache is removed after each status call.

## Each log line once

Under systemd every message went to the journal twice: stdout plus
`logger`. Both `liberalis-dgpu-cutoff` and `liberalis-power-source` now
use only `logger` when their stdout is the journal. In a terminal they
still print and log. `journalctl -t liberalis-dgpu-cutoff` and
`journalctl -t liberalis-power` still show everything.

## Version

- `BUILD_ID="v1.2.5"`, `IMAGE_VERSION="V1.2.5"`, Welcome footer V1.2.5.
- New: `scripts/liberalis-upgrade-1.2.5.sh`,
  `scripts/liberalis-rollback-1.2.5.sh`, `scripts/test-v1.2.5.sh`.

Not in V1.2.5: the first suspend attempt that aborts with "early wake"
(a harmless Wi-Fi wake; the retry works) and an undervolt retry
(ryzen_smu is loaded).
