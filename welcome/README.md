# liberalis-welcome

First-boot opt-in setup app for LiberalisOS. Python 3 + PySide6 (Qt 6),
styled magenta (`#E0218A`) on near-black (`#151515`).

It opens once on first login via `/etc/xdg/autostart/liberalis-welcome.desktop`
(`--autostart`). That mode exits quietly if `~/.config/liberalis-welcome/done`
already exists, or if this is a live session (`rd.live` / `/run/initramfs/live`).
A menu entry (`liberalis-welcome.desktop`) always opens the app. **Later**
closes without writing the flag; **Don't show again** / **No thanks** writes it.

Nothing is installed, and no third-party repository is enabled, unless the user
ticks an item and clicks Apply. Apply asks for an admin password once (polkit /
`pkexec`) and runs `liberalis-welcome-helper`, which accepts only a hardcoded
whitelist of add-on IDs — never package names, paths, or shell.

## Add-ons

| ID | What | Repo | Shown when |
|---|---|---|---|
| `asusctl` | asusctl + ROG Control Center (`asusctl-rog-gui`), enables `asusd` | Terra | ASUS `sys_vendor`, or Show all |
| `cardwire` | GPU switcher + GUI (`cardwired`). Marked **experimental**. | Terra | same as asusctl |
| `scopebuddy` | ScopeBuddy (gamescope helper). RPM name is mixed-case `ScopeBuddy`. | Terra | always |
| `xonedo` | Xbox controller driver (pulls Proprietary dongle firmware) | Terra | always |
| `tdp-control` | `plasma-applet-tdp-control` + `steamos-manager`. `steamos-manager.service` is enabled only when DMI matches a `[[device]]` in `/usr/share/steamos-manager/devices/*.toml` (74 handheld entries in 26.4.1), otherwise left disabled (fixes the failed unit in VMs/laptops) | Terra | handheld listed by steamos-manager, or Show all |
| `multimedia` | Patent-encumbered codecs, opt-in; also swaps `noopenh264` for Cisco `openh264` + `mozilla-openh264` (`fedora-cisco-openh264`) | RPM Fusion | always |
| `steam` | `steam` from rpmfusion-nonfree, installed with `--from-repo=rpmfusion-nonfree,rpmfusion-nonfree-updates` (Terra's newer `steam` is also excluded by `/usr/share/dnf5/repos.override.d/80-liberalis-terra.repo`) (+ weak deps gamemode, gamescope, mangohud; 32-bit NVIDIA libs / i686 Mesa freeworld when those are installed). Not on the ISO. | RPM Fusion nonfree | always |
| `nvidia` | Proprietary NVIDIA driver, with a branch picker: 620.70.06 (recommended), 615.78.08 (previous, version-locked), 580.196.07 (legacy, older GPUs) | RPM Fusion | NVIDIA display GPU (PCI vendor `0x10de`, class `0x03xxxx`), or Show all |
| `snapshots` | Automatic Btrfs snapshots (snapper) before and after updates. **Pre-ticked** (recommended). | Fedora | only when `findmnt -no FSTYPE /` is `btrfs` |
| `undervolt-5` / `-10` / `-15` / `undervolt-reset` | CPU undervolt page (not a card): all-core Curve Optimizer. See "CPU undervolt" below. | Terra (ryzen_smu) + COPR shdwchn10/ryzenadj | button on the add-ons page when the CPU is in `data/undervolt-generations.tsv` (Show all does **not** reveal it), or when configured; menu entry `liberalis-undervolt.desktop`, installed to `/usr/local/share/applications` by `liberalis-undervolt menu-sync` under the same rule |
| `power-asusctl` / `power-tuned-ppd` | **Power profile manager** radio (not a checkbox): who owns platform_profile + CPU EPP. See below. | none (asusctl via Terra if not installed) | ASUS `sys_vendor`, or Show all; sits under the ASUS tools card |

Terra (Fyra Labs) package names were read from
`https://repos.fyralabs.com/terra45/` primary metadata on **2026-11-14**
(repomd revision 1794690378):

- `asusctl` / `asusctl-rog-gui` 1:6.5.0-1.fc45 (MPL-2.0; OGC)
- `cardwire` / `cardwire-gui` 0:0.12.3-3.fc45 (upstream GPL-3.0)
- `ScopeBuddy` 0:1.5.0-3.fc45 (Apache-2.0)
- `xonedo` 2:0.5.7-4.fc45 (GPL-2.0-or-later; requires `xonedo-firmware`, Proprietary)
- `plasma-applet-tdp-control` 0:0.2.0-1.fc45 (GPL-3.0-or-later; requires `steamos-manager` 0:26.4.1-2.fc45)

All of those were packaged in terra45, so none are hidden as unavailable.

## RPM Fusion: multimedia codecs

Official howto: <https://rpmfusion.org/Howto/Multimedia>
(last edited **2026-08-26** by NicolasChauvet; text taken from a Wayback
snapshot of 2026-08-31, because the live wiki is behind Anubis). The current
commands, quoted from that page, are:

```
sudo dnf swap ffmpeg-free ffmpeg --allowerasing
sudo dnf install @multimedia --setopt="install_weak_deps=False" --exclude=PackageKit-gstreamer-plugin
```

Hardware decode (same page):

```
# Intel (recent), rpmfusion-nonfree:
sudo dnf install intel-media-driver
# Intel (older), rpmfusion-free:
sudo dnf install libva-intel-driver
# AMD (mesa), "needed since Fedora 37 and later":
sudo dnf install mesa-va-drivers-freeworld
sudo dnf swap mesa-vulkan-drivers{,-freeworld}
```

The older `dnf swap mesa-va-drivers mesa-va-drivers-freeworld` and
`mesa-vdpau-drivers` swap is **no longer on the F45-era howto**. The helper
follows the current commands: mesa freeworld on AMD display GPUs, and
`intel-media-driver` on Intel (recent). Pre-Broadwell Intel (`libva-intel-driver`)
is noted, not auto-selected. NVIDIA decode is left to the NVIDIA option
(`libva-nvidia-driver`).

The helper enables RPM Fusion **free and nonfree** first, because
`intel-media-driver` lives in nonfree. Release RPMs come from
`download1.rpmfusion.org`, with the "2020" signing keys shipped in this tree
and imported before the install:

```
https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm
https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm
```

F45 packages `rpmfusion-*-release-45.noarch.rpm` are on that host (dated
2026-11-03). Liberalis `VERSION_ID` tracks Fedora (45), but the helper still prefers
`rpm -E %fedora` or `LIBERALIS_FEDORA_VERSION_ID`, never `VERSION_ID`.

Key fingerprints (from the files on download1, 2026-11-14):

- Free: `E9A4 91A3 DE24 7814 E7E0 67EA E06F 8ECD D651 FF2E`
- Nonfree: `79BD B88F 9BBF 7391 0FD4 095B 6A2A F961 9484 3C65`

Steam and the NVIDIA driver also come from RPM Fusion; they are **not**
installed by the codecs option. The NVIDIA driver is a separate opt-in.

## RPM Fusion: NVIDIA driver

Official howto: <https://rpmfusion.org/Howto/NVIDIA>
(last edited **2026-10-05** by NicolasChauvet; text taken from a Wayback
snapshot of 2026-10-28). Prerequisite: RPM Fusion nonfree (we also enable
free, shared with the codecs option).

The NVIDIA card offers a branch picker. Options are those present in RPM
Fusion's Fedora 45 repos (checked **2026-11-14**). All of them are installed
from RPM Fusion only; no second NVIDIA repo is enabled.

RPM Fusion `rpmfusion-nonfree-updates` for F45 has `akmod-nvidia`
**3:620.70.06-1.fc45**. The F45 *release* repo still has `akmod-nvidia`
**3:615.78.08-1.fc45** and `akmod-nvidia-580xx` **3:580.196.07-1.fc45**.

The picker maps to:

| UI / helper ID | What gets installed | Notes |
|---|---|---|
| `nvidia-current` (default; `nvidia` is an alias) | unversioned `akmod-nvidia`, `xorg-x11-drv-nvidia-cuda`, `libva-nvidia-driver` | **620.70.06** (recommended), from updates. |
| `nvidia-615` | the **3:615.78.08-1.fc45** NEVRs of `akmod-nvidia`, `xorg-x11-drv-nvidia`, and `xorg-x11-drv-nvidia-cuda`, plus `libva-nvidia-driver` | **615.78.08** (previous, version-locked) so a later update does not move you to 620. |
| `nvidia-580xx` | `akmod-nvidia-580xx`, `xorg-x11-drv-nvidia-580xx-cuda`, `libva-nvidia-driver` | **580.196.07** (legacy, older GPUs). |

Official howto commands for the unversioned current package:

```
sudo dnf update -y # and reboot if you are not on the latest kernel
sudo dnf install akmod-nvidia # rhel/centos users can use kmod-nvidia instead
sudo dnf install xorg-x11-drv-nvidia-cuda #optional for cuda/nvdec/nvenc support
```

The helper does **not** run a full `dnf update -y`. It installs `kernel-devel`
for the running kernel if needed, then the packages for the chosen branch.
The cuda package is optional on the official page; we include it so CUDA /
NVDEC / NVENC work. The VA-API package the howto names (under "VDPAU/VAAPI")
is `libva-nvidia-driver` (the packaged name of nvidia-vaapi-driver), plus
optional `libva-utils` / `vdpauinfo` which we do not pull in automatically.

After the transaction, the howto says to wait until the kmod is built (up to
five minutes) and then check:

```
modinfo -F version nvidia
```

which should print a version such as `620.70.06`, not "Module nvidia not
found". The helper runs `akmods --force` and polls that command, and the UI
tells the user not to reboot until it succeeds. It also runs
`dnf mark user akmod-nvidia` (or `akmod-nvidia-580xx`), as the howto
recommends, so `dnf autoremove` will not drop the driver.

### Secure Boot

The NVIDIA howto: "If you have secure boot enabled in BIOS/EFI, you must sign
the nvidia kmod. Either disable secure boot, or follow the Secure Boot HowTo
to create and import your own generated secure boot key. Once done, kmod will
be automatically signed with key. It is critical this is done before
installing the kmod." The linked page is
<https://rpmfusion.org/Howto/Secure%20Boot>. (The live wiki was behind Anubis
on 2026-11-14; the flow below is the standard akmods/kmodgenca + mokutil
import described there and quoted by current Fedora 45 guides.)

Detected with `mokutil --sb-state`. If enabled, the helper:

1. Installs `kmodtool akmods mokutil openssl` if needed.
2. Runs `kmodgenca -a` only if `/etc/pki/akmods/certs/public_key.der` is missing.
3. Skips import if `mokutil --test-key` says the key is already enrolled.
4. Otherwise prints `READY_FOR_MOK_PASSWORD`, reads the one-time password from
   stdin (the UI collects it in a dialog; it is never logged or put in argv),
   and runs `mokutil --import /etc/pki/akmods/certs/public_key.der` via a pty
   (`getpass()` does not read a plain pipe).

After install, the user reboots and at the blue MOK Manager screen chooses
**Enroll MOK → Continue → Yes** and enters the same password.

### Hybrid laptops

The official NVIDIA howto says Optimus is supported automatically on Fedora 25
and later (see their Optimus howto). With the proprietary driver, power
management and offload use the driver's own runtime PM. Cardwire and asusctl
GPU modes remain optional; they are not required for the NVIDIA driver to work.


## Automatic snapshots (Btrfs)

Shown only when `/` is Btrfs (`findmnt -no FSTYPE /`). Opt-in, unchecked.
Packages checked against Fedora 45 metadata on 2026-11-14:

- `snapper` 0.13.0-5.fc45 (Fedora release) — creates and manages snapshots
- `btrfs-assistant` 2.2-7.fc45 (Fedora release) — GUI to browse snapshots and set a default subvolume
- `libdnf5-plugin-actions` 5.4.6.0-3.fc45 (subpackage of dnf5) — dnf5 hook runner

`python3-dnf-plugin-snapper` 4.1.2-13.fc45 is still in Fedora 45, but it is a
**DNF4** plugin (`dnf-plugins/snapper.py`) and **dnf5 does not load it**. The
helper therefore installs `libdnf5-plugin-actions` and writes:

- `/usr/libexec/liberalis/dnf-snapper-pre`
- `/usr/libexec/liberalis/dnf-snapper-post`
- `/etc/dnf/libdnf5-plugins/actions.d/snapper.actions`

so every dnf5 transaction gets a matching pre/post snapper snapshot.

`grub-btrfs` (and `grub-btrfsd`) are **not** in Fedora 45 or Terra 45, so they
are skipped with a log note. The helper does not enable a COPR. Rollback is
still possible from Btrfs Assistant by setting a snapshot as the default
subvolume; a GRUB snapshot submenu is not installed automatically. If
`grub-btrfsd.service` happens to be present, it is enabled.

Setup: `snapper -c root create-config /`, with a fallback that keeps an
existing `/.snapshots` subvolume if create-config refuses it. Then
`NUMBER_LIMIT=10`, `NUMBER_LIMIT_IMPORTANT=5`, `TIMELINE_CREATE=no`, and
`systemctl enable --now snapper-cleanup.timer` (the timeline timer stays off).
On a default install `/home` is a separate subvolume and is not included.

**Fedora caveat:** `/boot` is typically a separate ext4 filesystem (and
`/boot/efi` is vfat). Those are not in the root snapshot, so a rollback of `/`
does not roll back the kernel or initramfs. Kernel rollbacks need testing
before we rely on them.

## Power profile manager

**The conflict.** Fedora 41+ (including F45) uses TuneD + `tuned-ppd` as the
power-profiles service. `tuned-ppd` takes the `power-profiles-daemon` D-Bus
names (`net.hadess.PowerProfiles`, `org.freedesktop.UPower.PowerProfiles`), so
Plasma's battery applet (PowerDevil talks to `org.freedesktop.UPower.PowerProfiles`)
drives TuneD. asusd (asusctl 6.5.0) does the same job itself. Both:

- write `/sys/firmware/acpi/platform_profile` (TuneD's `balanced`,
  `powersave`, `throughput-performance` profiles each set `[acpi] platform_profile`;
  asusd sets it from `platform_profile_on_ac` = Performance /
  `platform_profile_on_battery` = Quiet by default),
- write the CPU `energy_performance_preference` (TuneD per profile; asusd when
  `platform_profile_linked_epp` is true, the default),
- react to plugging/unplugging AC (tuned-ppd `battery_detection=true` swaps
  balanced→balanced-battery; asusd `change_platform_profile_on_ac/battery`),
- watch `platform_profile` and react to *the other one's* writes (tuned-ppd
  `sysfs_acpi_monitor=true`; asusd's platform_profile watcher re-applies EPP,
  fan curves and PPT).

So on every AC change they race, last writer wins, and each can bounce the
other. asusctl does **not** need tuned-ppd or ppd: it has its own D-Bus API
(`xyz.ljones.Asusd`, used by ROG Control Center and `asusctl profile`) and
works alongside one only if one side's profile switching is off. Upstream's
own docs say to run only one, and to **mask** the other daemon because
PowerDevil D-Bus-activates it again after a plain `disable`.

**What the helper does** (no packages removed, so both directions work offline):

| Action | Steps |
|---|---|
| `power-asusctl` | If asusctl is not installed, adds the `asusctl` add-on (Terra). Then `systemctl disable --now tuned.service tuned-ppd.service`, `systemctl mask tuned.service tuned-ppd.service power-profiles-daemon.service`, `systemctl enable --now asusd.service`, sets asusd `ChangePlatformProfileOnAc`, `ChangePlatformProfileOnBattery`, `PlatformProfileLinkedEpp` = true over D-Bus (`busctl set-property xyz.ljones.Asusd /xyz/ljones xyz.ljones.Platform …`; fallback: edit `/etc/asusd/asusd.ron` with asusd stopped), `try-restart asusd`, writes `asusctl` to `/etc/liberalis/power-manager`. Refuses (RESULT_FAIL power:asusctl, tuned left alone) if asusctl did not install. |
| `power-tuned-ppd` | If `power-profiles-daemon` is installed, `dnf swap power-profiles-daemon tuned-ppd`; if tuned/tuned-ppd are missing, install them (Fedora repo). `systemctl unmask` the three units, `systemctl enable --now tuned.service tuned-ppd.service`, and if asusctl is installed set the same three asusd properties to **false** (asusd still applies fan curves, PPT, lighting and charge limit; its watcher applies fan curves whenever TuneD changes the profile). Writes `tuned-ppd` to the state file. |

Only one of the two may be passed per run (exit 4 otherwise). It runs after
the Terra step.

**UI rules.** The card is shown only where the ASUS section is (ASUS
`sys_vendor`, or Show all), under the ASUS tools card. Defaults: if asusctl is
installed, the current owner (state file, else "tuned-ppd masked" = asusctl);
otherwise **asusctl on ASUS hardware** (2026-11-14) and tuned-ppd
elsewhere. To keep everything opt-in, the preselected asusctl radio does
nothing until the ASUS tools card is ticked; *clicking* the asusctl radio
ticks ASUS tools automatically. Ticking ASUS tools always sends a power ID so
a fresh asusctl install never runs next to tuned-ppd. With asusctl already
installed, a power ID is sent only when the choice differs from the current
owner. Reopen Liberalis Welcome to switch back.

**Images.** The vanilla kickstart keeps tuned + tuned-ppd (Fedora default).
The ASUS kickstart and KIWI ASUS profiles keep them installed but masked and
write `asusctl` to `/etc/liberalis/power-manager`; they no longer swap in
power-profiles-daemon.

**By hand** (same as the helper):

```
# asusd owns profiles
sudo systemctl disable --now tuned.service tuned-ppd.service
sudo systemctl mask tuned.service tuned-ppd.service power-profiles-daemon.service
# back to Fedora's default
sudo systemctl unmask tuned.service tuned-ppd.service power-profiles-daemon.service
sudo systemctl enable --now tuned.service tuned-ppd.service
for p in ChangePlatformProfileOnAc ChangePlatformProfileOnBattery PlatformProfileLinkedEpp; do
  sudo busctl set-property xyz.ljones.Asusd /xyz/ljones xyz.ljones.Platform $p b false
done
```

Sources (checked 2026-11-14):

- asusctl 6.5.0 `MANUAL.md`, "Profiles":
  https://github.com/OpenGamingCollective/asusctl/blob/6.5.0/MANUAL.md
- asusctl 6.5.0 Fedora guide (mask tuned + tuned-ppd, or turn off asusd's switching):
  https://github.com/OpenGamingCollective/asusctl/blob/6.5.0/docs/distributions/fedora.md
- asusctl issue #264 (PowerDevil re-activates the PPD service; use mask):
  https://github.com/OpenGamingCollective/asusctl/issues/264
- asusd code: `asusd/src/config.rs` defaults, `asusd/src/ctrl_platform.rs`
  (AC/battery switching, platform_profile watcher, D-Bus properties on
  `xyz.ljones.Platform` at `/xyz/ljones`)
- Fedora 41 change, TuneD replaces power-profiles-daemon:
  https://fedoraproject.org/wiki/Changes/TunedAsTheDefaultPowerProfileManagementDaemon
- TuneD 2.28.0 (the F45 build is tuned-ppd 2.28.0-1.fc45): `tuned/ppd/ppd.conf`,
  `tuned-ppd.service` (BusName net.hadess.PowerProfiles +
  org.freedesktop.UPower.PowerProfiles), `tuned-ppd.dbus.service`
  (SystemdService=tuned-ppd.service), `profiles/*/tuned.conf`:
  https://github.com/redhat-performance/tuned/tree/v2.28.0
- KDE PowerDevil (`daemon/actions/bundled/powerprofile.cpp`, battery applet
  `powerprofilescontrol.cpp`): https://invent.kde.org/plasma/powerdevil
- Fedora 45 metadata (mdapi): powerdevil 6.8.3 *Recommends* `ppd-service`;
  tuned-ppd and power-profiles-daemon both *Conflict* on `ppd-service`.

## CPU undervolt

### Supported CPUs (per-generation table)

`data/undervolt-generations.tsv` (installed to
`/usr/share/liberalis-welcome/`) is the only list. `liberalis-undervolt`
(bash), the helper (via `liberalis-undervolt detect`) and the app (`catalog.py`)
all read it. The generation is detected from `/proc/cpuinfo` (vendor
AuthenticAMD, `cpu family`, `model`). A row needs both RyzenAdj `set_coall`
(527cacc, `lib/cpuid.c` + `lib/api.c`) and ryzen_smu (d298366, `smu.c`)
support:

| Generation | family:model | Label | SMU write | Read-back |
|---|---|---|---|---|
| Strix Point (Ryzen AI 300) | 26:36 | **tested** | MP1 0x4C | PM table |
| Cezanne (5000H/U) | 25:80 | untested | MP1 0x55 | PM table |
| Rembrandt (6000 / 7035) | 25:64, 25:68 | untested | MP1 0x4C | PM table |
| Phoenix (7040) | 25:116 | untested | MP1 0x4C | PM table |
| Hawk Point (8040 / 200) | 25:117 | untested | MP1 0x4C | PM table |
| Krackan Point (Ryzen AI 5/7 300) | 26:96 | untested | MP1 0x4C | PM table |
| Strix Halo (Ryzen AI Max) | 26:112 | untested | MP1 0x4C | PM table |
| Dragon Range (7045HX) | 25:97 | untested, laptops only | PSMU 0x7 | none |
| Fire Range (9000HX) | 26:68 | untested, laptops only | PSMU 0x7 | none |

"Laptops only" means a battery must be present: those family/model IDs are
shared with desktop Raphael / Granite Ridge chips. Left out on purpose:

- Renoir and Lucienne: Zen 2, no Curve Optimizer.
- Van Gogh: Steam Deck APU.
- Phoenix 2 (25:120) and Strix Point 26:32: ryzen_smu d298366 doesn't know them.

Every other CPU, Intel included, gets no button, no menu entry, and only Reset
on the page (`--undervolt`). The page shows the detected generation. Untested
generations get an orange "untested, may not work on your CPU" warning. All
rows use the same encoding today (`co20`, see below).

### Verification / read-back

The CO offset is write-only: there is no SMU getter in RyzenAdj or
ryzen_smu, and `ryzenadj -i` doesn't print it. What is shown instead
(`liberalis-undervolt status`, `status --machine` for the app, and the page):

- **Active now:** yes only if an undervolt is configured, this boot applied it
  (same `/proc/sys/kernel/random/boot_id` as the last write record), and the
  SMU accepted the write (ryzenadj exit 0 plus "Successfully set coall").
- **Boot safety:** `off`, `armed` (pending marker set this boot), `engaged`
  (this boot skipped because the previous one did not shut down cleanly) or
  `suspended`.
- **Last write:** time, boot/resume/reset, value, ryzenadj exit status and
  output, from `/var/lib/liberalis/undervolt/last-apply`.
- Service state, and whether ryzen_smu is loaded.

`sudo liberalis-undervolt verify` also runs `ryzenadj -i`, which makes no
writes. It reports the family RyzenAdj sees, the SMU interface version and
whether the PM table is readable. Exit codes: 0 = consistent, 1 = configured
but not active, 2 = SMU not reachable.

### Behaviour

Off by default. The page shows a disclaimer; Apply stays disabled until
"I accept this risk" is ticked and one of -5 / -10 / -15 is picked (nothing
preselected). These are Curve Optimizer **counts**, not mV, encoded as
`0x100000 + N` (two's complement in 20 bits, same as G-Helper's
`EncodeCurve`): -5 = `0xFFFFB`, -10 = `0xFFFF6`, -15 = `0xFFFF1`, applied with
`ryzenadj --set-coall=<hex>` (RyzenAdj sends SMU message 0x4C on
FAM_STRIXPOINT since commit f7f271c, 2025-05-25).

Packages: `ryzenadj` is not in Fedora, Terra or RPM Fusion. It comes from COPR
`shdwchn10/ryzenadj` (`ryzenadj-0.18.0^20260220.527cacc-1.fc45`). The helper
writes `/etc/yum.repos.d/liberalis-copr-ryzenadj.repo` with `includepkgs=ryzenadj`,
`gpgcheck=1` and the COPR key shipped in this app
(`RPM-GPG-KEY-copr-shdwchn10-ryzenadj`, fingerprint
`4D8F 5017 545E 3756 742B 193B 0953 1E62 A665 DFEE`). The `ryzen_smu` kernel
module comes from Terra (`akmod-ryzen_smu`, `ryzen_smu`). It is built by akmods
and, with Secure Boot on, signed with the akmods MOK (same enrollment page as
NVIDIA). RyzenAdj's `/dev/mem` fallback does not work under lockdown/STRICT_DEVMEM.

Runtime: `/usr/bin/liberalis-undervolt` (`status`, `set -5|-10|-15`, `reset`,
`apply --boot|--resume`, `mark-clean`, `encode`, `status [--machine]`,
`verify`, `detect`, `menu-sync`). The config is
`/etc/liberalis/undervolt.conf` (`CO_OFFSET=-N`).
`liberalis-undervolt.service` (oneshot, `ConditionPathExists` on the conf,
enabled by `set`, disabled by `reset`) applies at boot. Its ExecStop marks a
clean shutdown. `/usr/lib/systemd/system-sleep/liberalis-undervolt` reapplies on resume.

Failed-boot safety: a boot that applies the undervolt leaves a pending marker
in `/var/lib/liberalis/undervolt/`. A clean shutdown removes it. If the marker
is still there at the next boot, that boot skips the undervolt. After two such
boots in a row the undervolt is suspended until `set` or `reset`. `reset`
removes the conf, disables the service and sends `--set-coall=0` (no network
needed).

Not handled: firmware/EC events other than boot and resume that may reset the
CO (e.g. platform profile switches). Not tested on real hardware from here.

## Packaging / V1 install

Canonical source is this `welcome/` directory. `./sync-to-rootfs.sh` copies
the files into `branding/rootfs/` (the layout `%post --nochroot` already
uses). `packaging/liberalis-welcome.spec` is a draft RPM for later.

The kickstart adds `python3-pyside6`, `polkit`, and `mokutil` to `%packages`.

## Tests

```
./welcome/run-tests.sh
```

Runs syntax checks, desktop-file-validate, polkit XML well-formedness, helper
`--dry-run` (including ID rejection and both power-manager actions), the
power-manager UI selection rules, offscreen UI screenshots (power manager:
`screenshots/04e-power-manager-asusctl.png`,
`screenshots/04f-power-manager-tuned-ppd.png`), and `ksvalidator` on the
kickstarts.

## V1.1 additions

- Pages: Welcome → **Update** → Consent → **Basics** (hostname, browsers,
  LibreOffice) → Add-ons → result. Footer shows the build (V1.1).
- Helper actions added: `upgrade`, `set-hostname NAME`, `wake-dgpu`,
  `dgpu-status`, `verify-undervolt`, `boot-previous-kernel`, plus install IDs
  `browser-*`, `remove-firefox`, `libreoffice`, `aura-magenta`, `ogc-kernel`
  (locked). Each run logs to `/var/log/liberalis-welcome/`.
- `liberalis-kernel`: kernel list / boot previous / restore default /
  OGC removal / staggering status.
- `sync-to-rootfs.sh` takes `DEST=...`; `scripts/liberalis-upgrade-1.1.sh`
  uses it to stage files and installs them on a running V1 system.
