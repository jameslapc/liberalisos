# Testing Liberalis V1.2.1, dGPU battery cutoff (draft, 15 Nov 2026)

For the G14 running V1.2 (V1.1 works too: it gets V1.2 in the same run).
About 15 minutes. Type the commands exactly as shown. Lines starting with
`#` are notes, you don't type them.

## 1. Upgrade in place

Copy `liberalis-v1.2.1-bundle.zip` to the G14, open Konsole in that folder:

```bash
unzip liberalis-v1.2.1-bundle.zip
cd liberalis-kickstart
sudo ./scripts/liberalis-upgrade-1.2.1.sh --dry-run   # only shows what it would do
sudo ./scripts/liberalis-upgrade-1.2.1.sh             # does it
```

You should see `new` / `update` lines, `enable liberalis-dgpu-cutoff.service`,
a note that the cutoff stays OFF, and `Summary: ...`. Run it again: it ends
with `Summary: 0 new, 0 updated`. Then **reboot (plugged in)**.

Before you start, if the NVIDIA GPU is still missing from the earlier test,
bring it back once:

```bash
sudo liberalis-power dgpu-restore
```

## 2. Turn it on in Liberalis Welcome

1. Open **Liberalis Welcome** and go to **Optional add-ons**.
2. Under the ASUS cards, tick **Power off the NVIDIA GPU on battery**.
3. A warning appears ("This fully powers off the NVIDIA GPU on battery…").
   Click **Turn it on**. (Cancel leaves it unticked.)
4. Click **Apply**, enter your password. The result shows `dgpu-cutoff:on`.

Check:
```bash
liberalis-power dgpu-cutoff status
# cutoff=on
# dgpu_disable=0            (still plugged in, so the GPU is on)
# nvidia_on_pci=yes
# cardwire_battery_switch=false   (Cardwire's own switch turned off)
```

## 3. Unplug: GPU off, about 5 W

1. Close games and anything using the NVIDIA GPU. Unplug any monitor on the
   HDMI port.
2. Unplug the charger. Wait **1 minute** (the GPU has to go idle first).
3. Check:

```bash
cat /sys/class/firmware-attributes/*/attributes/dgpu_disable/current_value
# 1
lspci | grep -i nvidia
# (no output: the GPU is off the bus)
liberalis-power status
# dGPU battery cutoff   on
# dgpu_disable          1  (1 = NVIDIA GPU powered off)
# NVIDIA GPU on PCI     no
```

4. Wait 2 more minutes with the desktop idle, then 3 readings, 30 s apart:

```bash
upower -i $(upower -e | grep BAT) | grep energy-rate
```

Expected: about **5 W** (it was ~16 W with V1.2 alone). Note the three numbers.

If `dgpu_disable` is still `0`, see why:
```bash
liberalis-power dgpu-cutoff status | grep last
# e.g. last=... waiting: in use by steam(4211)
```
Close that program; it tries again within 3 minutes (or unplug/plug once).

## 4. Plug in: GPU back without a reboot

Plug the charger in, wait 10 seconds:

```bash
lspci | grep -i nvidia
# 64:00.0 VGA compatible controller: NVIDIA Corporation ... (the 5080 is back)
cat /sys/class/firmware-attributes/*/attributes/dgpu_disable/current_value
# 0
liberalis-power dgpu-cutoff status | grep last
# last=... GPU back at 0000:64:00.0 (dgpu_disable=0)
```

(The bus number may differ; what matters is that an NVIDIA line is there.)
Optional: `cardwire get` works again and `nvidia-smi` shows the card.

## 5. Recovery (if it ever doesn't come back)

```bash
sudo liberalis-power dgpu-restore
lspci | grep -i nvidia
```
Still nothing? Reboot **while plugged in**. At boot on AC Liberalis sets
`dgpu_disable=0` and rescans again.

## 6. Also check

- **Sleep:** on battery, close the lid for a minute, open it: desktop fine,
  GPU still off. Plug in: GPU back.
- **Shutdown:** on battery with the GPU off, shut down, unplug, power on.
  `lspci | grep -i nvidia` shows the GPU at first, then within a few minutes it goes
  off again (the shutdown step always leaves the GPU on for the next boot).
- **Busy:** on battery, start something on the NVIDIA GPU *before*
  unplugging (for example `nvidia-smi -l 1` in a terminal), unplug: the GPU
  stays on, `last=` says `waiting: in use by ...`. Stop it (Ctrl+C): within 3
  minutes the GPU goes off.
- **Turn it off:** `sudo liberalis-power dgpu-cutoff off`, or untick it in
  Welcome. On battery the GPU comes back immediately and Cardwire's own
  switch is put back the way it was.
- **Power profile manager card** (Optional add-ons): reads "ASUS hybrid
  (asusctl + TuneD)" and "TuneD only (tuned-ppd)".

## 7. Undo (rollback)

```bash
cd liberalis-kickstart
sudo ./scripts/liberalis-rollback-1.2.1.sh --dry-run
sudo ./scripts/liberalis-rollback-1.2.1.sh
```
It turns the GPU back on first, then goes back to V1.2. Reboot plugged in.

## What to send back

1. The three energy-rate readings from §3.
2. Output of `liberalis-power status` on battery and on AC.
3. Whether `lspci | grep -i nvidia` showed the card in §4 without a reboot.

## For whoever builds it (no G14 needed)

```bash
bash scripts/validate.sh        # kickstarts, syntax, ShellCheck, TuneD profiles
bash scripts/test-v1.2.1.sh     # dGPU cutoff, upgrade + rollback on a fake system
bash welcome/run-tests.sh       # everything, including screenshots
```
