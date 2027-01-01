# Testing Liberalis V1.2, the battery update (draft, 15 Nov 2026)

For the G14 that already runs V1.1. About 20 minutes, most of it waiting on
battery. Type the commands exactly as shown (copy and paste is easiest). Lines
starting with `#` are notes, you do not type them.

## 1. Upgrade in place

Copy `liberalis-v1.2-bundle.zip` to the G14 (for example into Downloads), open
Konsole there, then:

```bash
unzip liberalis-v1.2-bundle.zip
cd liberalis-kickstart
sudo ./scripts/liberalis-upgrade-1.2.sh --dry-run   # only shows what it would do
sudo ./scripts/liberalis-upgrade-1.2.sh             # does it
```

What you should see:
- The dry run ends with `Dry run: nothing was changed.`
- The real run lists `new` / `update` / `change` lines, then
  `Summary: N new, N updated, ...` and `Next: reboot`.
- It may install two small packages first: `tuned` and `iw` (only if missing).
- Under `== Battery TDP (asusd)` you want a line starting `change  OK battery
  TDP for Quiet`. `skip` with a reason is fine too (it says why).

Run it a second time: it should end with `Summary: 0 new, 0 updated` and
`Nothing to do`. Then **reboot**.

Never touched: your files, the undervolt setting, repos, audio settings, and
your asusd fan curves and AC/battery profiles.

## 2. Quick check: one screen

```bash
liberalis-power status
```

Unplugged (on battery) you should see:

| Line | Expected on battery | Expected on AC |
|---|---|---|
| Power source | `battery` | `ac` |
| Power profile manager | `asusctl  (TuneD + asusd hybrid)` | same |
| asusd profile | Quiet | Performance |
| tuned.service | `active / enabled` | same |
| tuned-ppd / ppd | `masked / masked` | same |
| TuneD profile | `liberalis-battery` | `liberalis-ac` |
| CPU boost | `0` | `1` |
| PCI runtime PM | almost all `auto` (for example `30 auto, 2 on`) | mostly `on` again, except devices whose driver chose auto |
| NMI watchdog | `0` | `1` |
| dirty_writeback_centisecs | `1500` | `500` |
| Wi-Fi power save | `on` | `off` |
| Input devices (USB) | `N kept awake` (no "NOT on") | same |
| stratisd | `disabled / inactive` | same |
| Bluetooth at boot | `off` (unless you switched it on) | same |
| Baloo pause on battery | `on` | same |
| 60 Hz on battery | `off (opt-in ...)` | same |

Plug and unplug a couple of times: the TuneD profile and CPU boost lines
should follow within 2-3 seconds.

## 3. The number that matters: battery draw

Unplug, close heavy apps, screen brightness about 50%, wait 2 minutes, then:

```bash
upower -i $(upower -e | grep BAT) | grep energy-rate
```

Do it 3 times, 30 seconds apart, and note the numbers.

- Before V1.2 (your earlier readings, idle): about **17-20 W**.
- Target with V1.2, same idle desktop: about **9-12 W**. Anything clearly
  under your old number is a win; tell me the three readings either way.

## 4. Individual checks (only if a line in §2 looks wrong)

```bash
tuned-adm active
# battery: Current active profile: liberalis-battery
# AC:      Current active profile: liberalis-ac

cat /sys/bus/pci/devices/*/power/control | sort | uniq -c
# battery: mostly "auto", e.g.  30 auto / 2 on

cat /proc/sys/kernel/nmi_watchdog
# battery: 0   AC: 1

cat /sys/devices/system/cpu/cpufreq/boost
# battery: 0   AC: 1

liberalis-power usb
# every keyboard/mouse/touchpad line starts with "input" and shows now=on
```

**Keyboard lag check:** on battery, leave the laptop alone for 2 minutes,
then type straight away and move the touchpad and an external USB mouse if
you have one. Nothing should be slow to wake. If something lags, run
`liberalis-power usb` and send me the output.

**Apply now without replugging:** `sudo liberalis-power apply`.

## 5. Battery power limit (TDP)

On battery:

```bash
liberalis-power tdp status
```

Good result:
```
asusd profiles: battery=Quiet, AC=Performance
battery tuning: Quiet: (enabled: true, group: {PptPl1Spl: 18, PptPl2Sppt: 25, PptPl3Fppt: 35})  (Liberalis battery TDP: ON)
live limits now (battery): ppt_pl1_spl=18 W, ppt_pl2_sppt=25 W, ppt_pl3_fppt=35 W
```

If `battery tuning` is ON but the **live** numbers are higher (for example
35 W), the kernel is refusing the limit because the Quiet profile has no
custom fan curve. Turn on the (default) fan curve for Quiet, then unplug and
plug once:

```bash
asusctl fan-curve --mod-profile quiet --enable-fan-curves true
```

Check again with `liberalis-power tdp status`. To undo:
`asusctl fan-curve --mod-profile quiet --enable-fan-curves false`.

On AC the live numbers go back up (Performance limits); that is expected.
Remove the Liberalis battery limit: `sudo liberalis-power tdp off`;
set it again: `sudo liberalis-power tdp on`.

## 6. Baloo (file indexing)

On battery:
```bash
balooctl6 status | head -n 2
# Baloo File Indexer is running
# Indexer state: Suspended          <- paused by Liberalis
```
Plug in, wait 5 seconds, run it again: the state is no longer `Suspended`
(usually `Idle`). If you disabled Baloo yourself it says `Baloo is currently
disabled` both times; that is fine.

## 7. 60 Hz on battery (optional)

```bash
liberalis-power refresh on
```
Unplug: the screen blinks once and runs at 60 Hz (System Settings > Display
shows it). Plug in: back to the highest rate. Don't like it:
`liberalis-power refresh off`.

## 8. Bluetooth at boot

1. Open **Liberalis Welcome** > The basics. The card **Turn on Bluetooth at
   boot** is unticked.
2. Reboot: the Bluetooth icon shows Bluetooth off. Switch it on from the panel
   when you need it; that works as normal.
3. Tick the box, Apply, reboot: Bluetooth is on after boot.
4. Untick, Apply, reboot: off again.

Check from the terminal: `cat /etc/liberalis/bluetooth-boot` shows `on` or `off`.

## 9. Stratis

```bash
systemctl is-enabled stratisd
# disabled
```

## 10. Undo everything (rollback)

```bash
cd liberalis-kickstart
sudo ./scripts/liberalis-rollback-1.2.sh --dry-run   # shows what it would undo
sudo ./scripts/liberalis-rollback-1.2.sh
```
Then reboot. It removes the battery TDP limit it added, masks TuneD again,
re-enables stratisd if it was on, puts back the Bluetooth settings and the
V1.1 Welcome app, and deletes the V1.2 files. `cat /etc/os-release | grep
BUILD_ID` shows `v1.1` again.

## What to send back

1. The output of `liberalis-power status` on battery.
2. The three energy-rate readings from §3.
3. Output of `liberalis-power tdp status` on battery.
4. Anything that felt slow or odd (keyboard, mouse, Wi-Fi, screen).

## For whoever builds it (no G14 needed)

```bash
bash scripts/validate.sh        # kickstarts, script syntax, ShellCheck, TuneD profiles
bash scripts/test-v1.2.sh       # V1.2 tools, upgrade and rollback on a fake system
bash welcome/run-tests.sh       # everything, including the Welcome app screenshots
```
