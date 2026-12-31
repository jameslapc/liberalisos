# Testing Liberalis V1.1 (draft, 15 Nov 2026)

Two ways in:

| Machine | Recommended path |
|---|---|
| **G14 (already running V1)** | **In-place upgrade** with `scripts/liberalis-upgrade-1.1.sh` (§1). Keeps your files, your undervolt setting and every installed package. |
| **VM** | **Fresh ISO install** (§2), to test the installer, the smaller app set and first boot. |

## 1. G14: in-place upgrade (recommended)

Copy `liberalis-v1.1-draft-bundle.zip` to the G14, then:

```bash
unzip liberalis-v1.1-draft-bundle.zip
cd liberalis-kickstart
sudo ./scripts/liberalis-upgrade-1.1.sh --dry-run   # lists every file it would add or replace
sudo ./scripts/liberalis-upgrade-1.1.sh             # does it
```

What it installs (Liberalis files only): Welcome V1.1 app, helper, catalog,
polkit policy, desktop files, signing keys; `liberalis-undervolt` CLI, unit,
resume hook and generations data; `liberalis-kernel`; dnf5
`installonly_limit=4`; the staggered-kernel files (inert, nothing in
`/etc/dnf/repos.override.d` and no repo enabled); GRUB menu visible
(`GRUB_TIMEOUT_STYLE=menu`, timeout 5 s if it was 0, `menu_auto_hide`
removed, `grub2-mkconfig`); `BUILD_ID="v1.1"` in os-release.

What it never touches: `/home`, `/etc/liberalis/undervolt.conf` and the
undervolt boot-safety state, the power-manager choice, repo files, and
installed packages (it installs/removes nothing via dnf).

- **Idempotent:** identical files are skipped. A second run prints
  `Summary: 0 new, 0 updated, N already up to date.`
- **Backups:** each replaced or edited file goes to
  `/var/backups/liberalis-upgrade-1.1/<YYYYmmdd-HHMMSS>/<original path>`.
  Undo = copy them back, then `sudo grub2-mkconfig -o /boot/grub2/grub.cfg`.
- **Output:** one `new` / `update` line per change and a summary.
- Refuses to run in a live session or on a non-Liberalis system (`--force`
  overrides the latter).

After it finishes:

1. `sudo dnf upgrade --refresh` (or Welcome > **Update now**), reboot. The GRUB
   menu should show for 5 s.
2. Open **Liberalis Welcome** from the app menu and walk the checklist (§3).
3. Optional: remove apps the V1.1 ISO dropped (games, Kontact, Krusader,
   KTorrent, K3b, digiKam, ...) in Discover. The script leaves them alone on
   purpose.

Will this keep working? Yes: from V1.1 on, every point release ships an
upgrade script like this (and later the `liberalis-welcome` RPM in a repo, so
a plain `dnf upgrade` does it). Reinstalling is only needed for a new
Fedora major or installer-level changes.

## 2. VM: ISO install

ISO built on the box 15 Nov 2026, 4:13 AM CST:
`/workspace/f45-buildroot/var/tmp/liberalis-iso/LiberalisOS-45-KDE-V1.1-x86_64.iso`
(2,794,078,208 bytes = 2.6 GiB; sha256
`6d0e57f93eb546a8f7d409c6282fee09cd5b7722655ff842439ae7b4be0063b3`;
2024 packages; kernel 7.3.3-300.fc45, the newest in Fedora updates at build
time per `scripts/check-iso-current.sh`). Not boot-tested on the box (no
KVM); the VM run is the first boot test.

Boot `LiberalisOS-45-KDE-V1.1-x86_64.iso` (UEFI, 4 GB RAM, 40 GB disk),
install with the defaults, reboot. Check: GRUB menu visible; app menu has no
games/Kontact/Krusader/LibreOffice; Remote Desktop present; `cat
/etc/os-release` shows `BUILD_ID="v1.1"`; `dnf config-manager` / `dnf repolist`
shows `updates` enabled; `dnf5 --dump-main-config | grep installonly_limit`
shows 4.

## 3. Checklist (both machines)

| # | Item | How to test |
|---|---|---|
| 1 | Terra per-package | Add-ons: tick asusctl + Cardwire + xonedo. If one fails the others still install; result page lists each. `rpm -q switcheroo-control` is gone after Cardwire. |
| 2 | Install log | Any install: result page shows first error (if any), Copy log / Open log work; `ls /var/log/liberalis-welcome/`. |
| 3 | dGPU off | `sudo asusctl armoury set dgpu_disable 1`, reboot, open Add-ons: "dGPU is switched off" card; Wake the dGPU; NVIDIA options appear. |
| 4 | Undervolt | Apply: page stays, status card shows Active yes, time, boot safety; Verify shows output. |
| 5 | Update | First page: Update now; snapshot taken (if snapshots on); kernel version shown. "Boot previous kernel once" needs ≥2 kernels. |
| 6 | Staggering | `liberalis-kernel staggering-status` → OFF. `liberalis-kernel list`. |
| 7 | App trim | VM only (see §2). |
| 8 | Browsers | Basics page: pick e.g. Vivaldi + LibreWolf, set default; Remove Firefox only offered when another browser was picked. |
| 9 | NVIDIA labels | Latest / Locked / Legacy with version numbers. |
| 10 | Hostname | Basics: change name; `hostnamectl` shows it. Invalid names rejected. |
| 11 | Aura | Add-ons (ASUS, with asusctl): Keyboard magenta; keyboard turns #BD0067. |
| 12 | OGC kernel | Hidden by default. To test: `sudo mkdir -p /etc/liberalis/experimental && sudo touch /etc/liberalis/experimental/ogc-kernel`, Secure Boot off. Undo: `sudo liberalis-kernel ogc-remove`. |

## 4. Automated tests (run on the box)

`welcome/run-tests.sh` (helper dry runs, Terra per-package failure isolation,
dGPU detection on fake sysfs, log files and first-error extraction, browser
picker selections, hostname validation, undervolt CLI, liberalis-kernel,
**upgrade script on a fake root: dry run writes nothing, apply, second run
0 changes, undervolt.conf untouched, GRUB backup made, staggering not
enabled**, offscreen UI tests and screenshots) and `scripts/validate.sh`
(ksvalidator -v F45). Both pass as of 15 Nov 2026.

Screenshots: `welcome/screenshots/` (00-update … 18-undervolt-verify).
