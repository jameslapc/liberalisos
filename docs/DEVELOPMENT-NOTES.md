# LiberalisOS: kickstart sources (V1.2.6 draft)

> **V1.2.6 (29 Nov 2026):** the G14 battery cut now switches the dGPU's
> power rail off as well (about 11 W less on battery). The firmware ejects
> the GPU itself, with no PCI remove from Liberalis and no PCI rescan on
> plug-in. The rail is read back, and a stuck PCI hot-plug task is
> detected and shown as "Reboot recommended". See `CHANGELOG-V1.2.6.md`
> and `TESTING-V1.2.6.md`. Upgrade with
> `sudo ./scripts/liberalis-upgrade-1.2.6.sh` (`--dry-run` first; undo
> with `sudo ./scripts/liberalis-rollback-1.2.6.sh`).

> **V1.2.5 (29 Nov 2026):** G14 power log fixes, shipped as change files.
> The boot unit no longer fails on AC ("want: unbound variable"). A
> failed firmware write is read back instead of retried. Plug-in restore
> waits for the firmware, then does a root-port-only rescan with a time
> limit. The battery cut waits ~20 s after resume. The login safety net
> works again. The Power app no longer floods cardwired's journal, and
> each log line is written once. See `CHANGELOG-V1.2.5.md` and
> `TESTING-V1.2.5.md`. Upgrade with
> `sudo ./scripts/liberalis-upgrade-1.2.5.sh` (`--dry-run` first; undo
> with `sudo ./scripts/liberalis-rollback-1.2.5.sh`).

> **V1.2.4 (15 Nov 2026):** live G14 fixes on top of V1.2.3. Desktop on
> Radeon only also pins Mesa's EGL vendor so KWin does not keep
> `/dev/nvidia-modeset` open; AC restore polls PCI rescan until the
> 5080 is back; battery TDP is re-applied with `asusctl profile set Quiet`
> after a cut, login or power-source change; status and the Power app
> no longer mis-report a cut-off card as "no NVIDIA GPU" or a mid-restore
> as "switched off". See `CHANGELOG-V1.2.4.md` and `TESTING-V1.2.4.md`.
> Upgrade in place with `sudo ./scripts/liberalis-upgrade-1.2.4.sh`
> (`--dry-run` first; cumulative from V1.1; undo with
> `sudo ./scripts/liberalis-rollback-1.2.4.sh`).

> **V1.2.3 (15 Nov 2026):** the dGPU battery cutoff now stops cardwired
> before it writes `dgpu_disable=1`, so a live unplug after the GPU was
> back on AC actually powers it off (V1.2.2 only did this reliably at
> boot). A stuck half-state (`dgpu_disable=1` but the GPU still on PCI)
> is detected and repaired. Liberalis Power reads Cardwire every 30 s,
> not every 3 s. The upgrade is cumulative from V1.1 and skips ASUS/dGPU/TDP/battery-only parts on a VM. See `CHANGELOG-V1.2.3.md` and `TESTING-V1.2.3.md`.
> Upgrade in place with `sudo ./scripts/liberalis-upgrade-1.2.3.sh`
> (older versions get the earlier upgrades in the same run; try
> `--dry-run` first; undo with `sudo ./scripts/liberalis-rollback-1.2.3.sh`).

> **V1.2.2 (15 Nov 2026):** new **Liberalis Power** app (Status, GPU, Battery,
> CPU), the dGPU battery cutoff now actually fires on Plasma Wayland (KWin and
> cardwired no longer block it; Cardwire goes to Integrated first), and an
> opt-in "Desktop on Radeon only". See `CHANGELOG-V1.2.2.md` and
> `TESTING-V1.2.2.md`. Upgrade in place with
> `sudo ./scripts/liberalis-upgrade-1.2.2.sh` (older versions get the earlier
> upgrades in the same run; try `--dry-run` first; undo with
> `sudo ./scripts/liberalis-rollback-1.2.2.sh`).


> **V1.2.1 (15 Nov 2026):** opt-in dGPU battery cutoff. See `CHANGELOG-V1.2.1.md`
> and `TESTING-V1.2.1.md`. Upgrade in place from V1.2 (or V1.1, which gets V1.2
> in the same run) with `sudo ./scripts/liberalis-upgrade-1.2.1.sh` (try
> `--dry-run` first; undo with `sudo ./scripts/liberalis-rollback-1.2.1.sh`).

> **V1.2 (15 Nov 2026), the battery update:** see `CHANGELOG-V1.2.md` and
> `TESTING-V1.2.md`. Installed V1.1 systems upgrade in place with
> `sudo ./scripts/liberalis-upgrade-1.2.sh` (try `--dry-run` first; undo with
> `sudo ./scripts/liberalis-rollback-1.2.sh`). Status tool: `liberalis-power status`.

> **V1.1 (15 Nov 2026):** see `CHANGELOG-V1.1.md` for what changed and
> `TESTING-V1.1.md` for how to test. Installed V1 systems upgrade in place
> with `sudo ./scripts/liberalis-upgrade-1.1.sh` (try `--dry-run` first);
> fresh installs use the V1.1 ISO. New files: `scripts/liberalis-upgrade-1.1.sh`,
> `scripts/check-iso-current.sh`, `scripts/kernel-gate-test.sh`,
> `docs/browsers.md`, `docs/kernel-staggering.md`,
> `docs/kernel-security-fast-track.md`, `welcome/src/liberalis-kernel`.

V1 is "vanilla Fedora with the stuff we want, no extra repos": a KDE Plasma live
ISO built from Fedora 45 packages only, plus Liberalis branding. An optional
overlay adds the asus-linux.org tools.

> The registered trademark Linux® is used pursuant to a sublicense from the
> Linux Foundation, the exclusive licensee of Linus Torvalds, owner of the mark
> on a world-wide basis.
>
> (Sublicense application pending. The name is always "LiberalisOS".)

Status: **draft.** V1.1 status is in `TESTING-V1.1.md`. Building needs
a Fedora 45 machine (or VM). The drafting box runs Debian.

## Files

| Path | What it is |
|---|---|
| `liberalis-v1.ks` | V1 live ISO kickstart. Fedora repos only. Default base is KDE Plasma; swapping to GNOME is a two-line change. |
| `liberalis-v1-asus.ks` | Optional overlay: `%include liberalis-v1.ks` plus the Terra repo, asusctl and ROG Control Center. |
| `fedora-kickstarts-f43/` | Vendored Fedora base kickstarts (GPL-2.0+), with one documented patch. See its `PROVENANCE.md`. |
| `lorax-templates/99-liberalis/` | Copy of Fedora 45's lorax templates (lorax-templates-generic 45.4) with the live ISO boot menu branded (titles + GRUB theme). Passed with `--lorax-templates` by `build.sh`. See `lorax-templates/PROVENANCE.md`. |
| `branding/rootfs/` | Branding overlay, laid out like the target filesystem. It gets copied into the image. |
| `branding/src/` | SVG sources for the generated art. |
| `scripts/gen-branding.py` | Regenerates every PNG from the logo files and brand colors (cairosvg + Pillow). |
| `scripts/gen-kde-previews.py` | Regenerates the Global Themes preview images for `org.liberalis.desktop` from the wallpaper and lockup (Pillow). |
| `scripts/validate.sh` | Runs `ksflatten` and `ksvalidator -v F45` on both kickstarts and `bash -n` on the helper scripts. |
| `scripts/build.sh` | Stages the branding, flattens, validates and runs `livemedia-creator`. |
| `packaging/liberalis-release.spec` | Draft RPM spec for the long-term branding path. Not built. |
| `packaging/liberalis-welcome.spec` | Draft RPM spec for the first-boot welcome app. Not built. |
| `welcome/` | Source for `liberalis-welcome` (first-boot opt-in app). Canonical copy; `welcome/sync-to-rootfs.sh` installs it into `branding/rootfs/`. See `welcome/README.md`. |
| `RELEASE-NOTES.md` | V1 release notes. Also installed as `/usr/share/doc/liberalis-release/RELEASE-NOTES.md`. |
| `build/` | Flattened kickstarts and `validation.log` from the last validation run. |
| `kiwi/` | KIWI port sketch (how Fedora itself builds live ISOs). See `kiwi/README.md`. |

## Things found while drafting (these change the original plan)

1. **Fedora 45 is the current stable release.** It came out on 2026-11-03,
   after two slips, and reaches end of life on 2027-12-08. Fedora 43 goes EOL on
   2026-12-09. Sources: Fedora's announcement, Phoronix and Wikipedia's release
   history. The build therefore targets `--releasever 45`.
2. **`fedora-kickstarts` is retired.** Fedora moved its live images to kiwi
   (`fedora-kiwi-descriptions`) and retired the project on 2025-12-17. The last
   branch is `f43`, and `/usr/share/spin-kickstarts/` is no longer shipped for
   Fedora 45. I vendored the f43 files instead. A few package and group names
   may have drifted. For example, `fedora-release-kde` is now
   `fedora-release-kde-desktop`, but it still resolves through a Provides. The
   first real build will show any other drift.
3. **asus-linux moved from COPR to Terra.** asus-linux.org's Fedora guide now
   says the lukenukem/asus-linux COPR "is no longer maintained and should not
   be used". The tools ship in Fyra Labs' Terra repo, which has asusctl 6.5.0
   for F45; the COPR is stuck at 6.3.8. **supergfxctl is deprecated.** Its
   replacement, Cardwire, is experimental, and dGPU on/off is now
   `asusctl armoury set dgpu_disable 1|0`. The guide used to recommend
   power-profiles-daemon over Fedora's default tuned-ppd; asusctl 6.5.0's own
   docs now say *any* external profile daemon (ppd or tuned) races asusd, so
   the ASUS overlay masks tuned/tuned-ppd instead (see **Power profiles**
   below). The ASUS overlay follows all of this. **Terra was confirmed on 2026-11-14.**
   The upstream for asusctl (MPL-2.0) and cardwire (GPL-3.0) is now the
   **Open Gaming Collective** (https://github.com/OpenGamingCollective). As of
   2026-11-14, Terra (terra45) packages these OGC projects: asusctl and
   asusctl-rog-gui 6.5.0, cardwire and cardwire-gui 0.12.3, ScopeBuddy
   1.5.0, xonedo 0.5.7 (with akmod and dkms), plasma-applet-tdp-control
   0.2.0, gamescope-session(-steam), and steamos-manager 26.4.1 (Valve
   upstream, plus an OGC `-powerstation` build). The OGC kernel
   (`kernel-packages`, signed OCI images) is noted as an option only.
4. **Fedora's Remix rules.** An image that adds non-Fedora software and is
   *redistributed* must remove `fedora-logos`, `fedora-release` and
   `fedora-release-notes` and replace them with generic or custom packages
   (see the upstream Remix guidelines). That's fine for private testing. It's the
   main reason to build the RPMs described below before any public release.

## Is livemedia-creator still OK on Fedora 45? (checked 2026-11-14)

- **Yes, it's shipped and maintained.** `lorax`, `lorax-lmc-novirt` and
  `lorax-lmc-virt` 45.4-1.fc45 are in Fedora 45; the newest build was in
  updates-testing when I checked (upstream package metadata).
  F44 has 44.7 and Rawhide 46.2.
- **Upstream is active.** weldr/lorax released 46.2 on 2026-11-03. The 45.x
  series fixed livemedia-creator code (`creator:`/`novirt_install:` hardening)
  and handles dnf5's new `/usr/share/dnf5` repo-config location. The spec
  still describes livemedia-creator as the tool "used to create bootable
  livemedia, including live isos". `docs/fedora-livemedia.ks` was updated on
  2026-07-23.
- **No deprecation notice** turned up in lorax's spec, docs or changelog.
- **But it's no longer Fedora's official image tool.** Fedora retired
  fedora-kickstarts on 2025-12-17 ("All images previously defined here have
  been migrated to fedora-kiwi-descriptions, and are now built using the kiwi
  image build tool"). On the upstream discussion forum ("Custom live iso F44?"),
  a reply said livemedia-creator "was the thing we used before kiwi" and that
  kiwi is how the real images are built now.
  Another user reported that the f43 kickstarts built F44 with only minor
  changes (some removed package groups). Expect the same on F45.
- **Kickstart syntax.** Every command we use (lang, keyboard, timezone,
  selinux, firewall, xconfig, zerombr, clearpart, part, services, network,
  rootpw, shutdown, repo, url, %packages, %post / %post --nochroot) is in
  pykickstart's F45 handler. Both flattened files pass
  `ksvalidator -e -v F45`, which stops at the first error *or warning*, so
  there are no deprecation warnings either. Fedora 45 ships pykickstart 3.77
  and Anaconda 45.30; validation here used pykickstart 3.78.
- **Bottom line.** The kickstart path still works for us, but it's a
  community path Fedora no longer exercises in its own composes. `kiwi/` is
  the forward-looking path.

## Build

On Fedora 45 x86_64 (bare metal or a VM with about 30 GB of free disk):

```bash
sudo dnf install lorax-lmc-novirt pykickstart git
# copy this directory over, then:
./scripts/validate.sh                  # optional, no root needed
sudo ./scripts/build.sh                # vanilla V1  -> /var/tmp/liberalis-iso/
sudo ./scripts/build.sh asus           # V1 + ASUS overlay
```

What `build.sh` does, step by step:

```bash
# 1. stage the branding overlay where %post --nochroot expects it
sudo rm -rf /var/tmp/liberalis-build && sudo mkdir -p /var/tmp/liberalis-build
sudo cp -a branding/rootfs /var/tmp/liberalis-build/rootfs
sudo cp -a lorax-templates/99-liberalis /var/tmp/liberalis-build/lorax-templates
# 2. flatten (resolves the %include chain) and validate
ksflatten -v F45 -c liberalis-v1.ks -o /var/tmp/liberalis-build/liberalis-v1-flat.ks
ksvalidator -v F45 /var/tmp/liberalis-build/liberalis-v1-flat.ks
# 3. build the ISO (the result dir must NOT exist yet)
sudo livemedia-creator --ks /var/tmp/liberalis-build/liberalis-v1-flat.ks \
  --no-virt --make-iso --iso-only --resultdir /var/tmp/liberalis-iso \
  --project "LiberalisOS" --releasever 45 \
  --lorax-templates /var/tmp/liberalis-build/lorax-templates \
  --volid Liberalis-45-KDE-x86_64 --iso-name LiberalisOS-45-KDE-x86_64.iso \
  --macboot --logfile /var/tmp/liberalis-iso-logs/livemedia.log
```

Notes:
- `--lorax-templates` points at our copy of Fedora 45's lorax live templates
  (`lorax-templates/99-liberalis/`, see its `PROVENANCE.md`). It gives the ISO
  boot menu the Liberalis GRUB theme. Titles read "Start LiberalisOS 45":
  the OS version tracks Fedora, so `--releasever 45` is both the menu version
  and Anaconda's product version. `build.sh` warns if the host's lorax isn't 45.4.
- `--no-virt` runs Anaconda directly on the build host. If the build fails
  with SELinux AVC denials, run `sudo setenforce 0` for the build and
  `sudo setenforce 1` afterwards. Building inside a disposable Fedora VM keeps
  this off your daily system.
- The build downloads about 3 to 4 GB of packages from Fedora mirrors.
- If it fails, look in the logfile directory: `anaconda/packaging.log` shows
  missing packages and comps names, and `program.log` shows `%post` output.

## Test in a VM (before touching the Zephyrus)

```bash
sudo dnf install @virtualization edk2-ovmf
# UEFI boot (matches the laptop), 8 GB RAM, 4 vCPUs, 40 GB disk:
virt-install --name liberalis-test --memory 8192 --vcpus 4 \
  --cdrom /var/tmp/liberalis-iso/LiberalisOS-45-KDE-x86_64.iso \
  --disk size=40 --os-variant fedora-unknown --boot uefi --graphics spice
```

Or use GNOME Boxes or virt-manager and pick UEFI firmware. Checklist:
1. The live session boots to Plasma with the Liberalis wallpaper.
   `cat /etc/os-release` shows `LiberalisOS`.
2. The installer title says "LiberalisOS". Check the header logo and
   the default storage (Btrfs).
3. Install, reboot, and check that the GRUB menu is themed. On a single-OS
   install the menu is hidden by default, so press Esc or Shift at boot. Then
   check the wallpaper, the lock screen, KDE's *About this System* (logo and
   name), and `hostnamectl`.
4. Run `sudo dnf upgrade --refresh` and reboot. `/etc/os-release` should still
   be Liberalis. If the upgrade touched fedora-release-common, the
   `liberalis-os-release.path` unit should have restored it.
5. Then try it on the Zephyrus from a USB stick in live mode before installing:
   check Wi-Fi, audio (Cirrus amps), suspend and resume, brightness, the
   keyboard backlight, and power profiles.

Secure Boot: the vanilla V1 is all Fedora-signed (shim, GRUB, kernel), so it
boots with Secure Boot on. You can test that in the VM with `--boot uefi`
plus a Secure Boot OVMF variant.

## Branding: what was added and where it applies

All of it lives in `branding/rootfs/` and gets copied into the image by
`%post --nochroot`. The chroot `%post` then wires it up.

| Piece | Files | Notes |
|---|---|---|
| Name and version | `/usr/share/liberalis/os-release`, `system-release` → `/etc/os-release`, `/etc/system-release` | `NAME="LiberalisOS"`, `ID=liberalis`, `ID_LIKE=fedora`, `VERSION="45 (Zephyr)"`, `VERSION_ID=45` (tracks Fedora; "V1" is only the project milestone name), `PLATFORM_ID=platform:f45`, `LOGO=liberalis-logo`, `ANSI_COLOR` magenta, `DEFAULT_HOSTNAME=liberalis`, `HOME_URL`, `SUPPORT_END=2027-12-08` (follows Fedora 45 EOL). |
| Installer product name | derived automatically | `liveinst` reads `/etc/system-release`, which gives product "LiberalisOS", version "45". GRUB menu entries use the same file through `GRUB_DISTRIBUTOR`. |
| Anaconda profile | `/etc/anaconda/profile.d/liberalis-kde.conf` (+ `-workstation.conf`) | **Required.** Anaconda matches profiles on os-release `ID`, so once `ID=liberalis`, Fedora's profile stops matching. Ours inherits `fedora-kde` (Btrfs+zstd default, `efi_dir = fedora`, hidden pages). |
| Anaconda GTK theme | `/usr/share/anaconda/pixmaps/liberalis/{liberalis.css,sidebar-bg.png,sidebar-logo.png,topbar-bg.png}` | Only used by the **GTK** installer UI. |
| Anaconda Web UI | `/usr/share/cockpit/branding/liberalis/{branding.css,webui-header-logo.png,logo.png}`, `/usr/libexec/liberalis/liberalis-brand-anaconda-webui`, `/usr/share/liberalis/anaconda-webui/qr-code-feedback.svg` | **Fedora 45's KDE and Workstation live images use the Web UI** (`anaconda-webui` 90). It ignores `custom_stylesheet` and pixmaps. The title is `PRETTY_NAME` from os-release. Header colors and logo come from `branding.css`, which cockpit-ws looks up as `branding/<ID>-<VARIANT_ID>`, `<ID>-<VERSION_ID>`, `<ID>`, then `ID_LIKE`, then `default`, so `branding/liberalis/` beats Fedora's `fedora-45/`. Fedora-only bits hardcoded in the JS bundle are patched by `liberalis-brand-anaconda-webui` (run from `%post`; exact-match, idempotent, skips anything it doesn't find): the feedback link and QR code point to https://liberalislinux.org/; the "Reinstall Fedora" storage option (keep `/home`, only offered over an existing *Fedora* install) is disabled; "Welcome to Fedora Linux" and the disk-space hint say Liberalis (English only). `branding.css` hides the Red Hat Bugzilla reporting: the "Report Issue" menu item, and the API-key/Bugzilla parts of the "Installation failed" dialog, which keeps the error message and details and adds the log paths plus the project link. The link is a **placeholder** until the GitHub repo exists. |
| GRUB theme | `/usr/share/liberalis/grub-theme/liberalis/` (theme.txt, background.png, 9-slice pngs) → `/boot/grub2/themes/liberalis/` | Fonts are DejaVu Sans / Sans Mono, converted to `.pf2` by `grub2-mkfont` (from `grub2-tools-extra`, which `%packages` installs). Wiring: see caveats below. |
| Wallpaper | `/usr/share/backgrounds/liberalis/liberalis-dark-{3840x2160,1920x1080}.png`, plus the KDE wallpaper package `/usr/share/wallpapers/Liberalis/` | KDE: a Plasma update script (`zz-liberalis-wallpaper.js`) sets it once per user, and `/etc/xdg/kscreenlockerrc` sets it on the lock screen. GNOME: `99_liberalis.gschema.override`. |
| KDE screens | see the rows below | Verified against the F45 packages (plasma-workspace/kscreenlocker/plasma-login-manager/plasma-setup 6.8.3, kde-settings 44.0, plasma-lookandfeel-fedora 6.8.3, desktop-backgrounds-kde 45.0.0). Fedora 45 KDE's comps group installs **plasma-login-manager** (not SDDM) and **plasma-setup** (first-boot user creation, since our Anaconda profile inherits `fedora-kde`, which hides the user page). |
| Global theme | `/usr/share/plasma/look-and-feel/org.liberalis.desktop/` (`defaults`, layout, `plasmoidsetupscripts/`, `previews/` from `scripts/gen-kde-previews.py`, `splash/`), `/etc/xdg/kdeglobals` | Breeze Dark + magenta accent. `defaults` also sets `ksplashrc` and `kscreenlockerrc` so re-applying the theme in System Settings restores them. `liberalis-apply-branding` re-skins Fedora's three look-and-feel packages as Liberalis Light / Light (light panel) / Dark (Breeze panel), because plasma-setup's "Dark Theme" switch hard-codes `org.fedoraproject.fedora(dark).desktop`. |
| Lock screen | `/etc/xdg/kscreenlockerrc`, theme `defaults`, kde-settings profile rewritten | kscreenlocker reads `[Greeter] WallpaperPlugin` + `[Greeter][Wallpaper][org.kde.image][General] Image` (checked in its kcfg and binary). `/etc/xdg` precedes the kde-settings profile in `XDG_CONFIG_DIRS` (`/etc/xdg/plasma-workspace/env/env.sh`). |
| Login screen | `/usr/lib/plasmalogin/plasmalogin.conf.d/10-liberalis.conf`; `liberalis-apply-branding` rewrites kde-settings-plasmalogin's `/usr/lib/plasmalogin/defaults.conf` | Plasma Login Manager config order: `defaults.conf`, `/usr/lib/plasmalogin/plasmalogin.conf.d`, `/etc/plasmalogin.conf.d`, `/etc/plasmalogin.conf` (the KCM writes the last one, so user choices win). Colours follow `LookAndFeelPackage` in `/etc/xdg/kdeglobals` (startplasma-login-wayland). No distro logo on this screen; avatars are KDE's generic `.face.icon`. |
| Default wallpaper alias | `/usr/share/wallpapers/Default` → `Liberalis` (set by `liberalis-apply-branding`) | desktop-backgrounds-kde ships `Default → F45`, and kde-settings ships `Fedora → Default`. plasma-setup draws `wallpapers/Default/contents/images/` behind its wizard. |
| Splash (KSplash) | `org.liberalis.desktop/contents/splash/Splash.qml` + `images/lockup.png`, `/etc/xdg/ksplashrc` | Lockup on `#151515`, three magenta dots, Breeze's stage/fade logic. Checked with `pyside6-qmllint` (clean) and rendered offscreen: `branding/screenshots/ksplash.png`. |
| Launcher icons | hicolor `start-here.*`, `fedora-logo-icon.*` (fedora-logos) replaced with the Liberalis mark | Breeze has no plain `start-here`, so it falls back to hicolor (the Fedora logo). |
| Welcome Center | `/usr/share/plasma/plasma-welcome/intro-customization.desktop` | plasma-welcome-fedora is dropped from `fedora-kde-common.ks` and the KIWI KDE profile; KDE's plasma-welcome stays with a Liberalis intro page. |
| Plymouth | `spinner/watermark.png` replaced | F45 `plymouthd.defaults` sets `Theme=bgrt` (in plymouth-theme-spinner, `ImageDir=…/spinner`): firmware/OEM logo + spinner + our watermark at the bottom. |
| Icons and logos | hicolor `liberalis-logo` 16 to 1024 px plus SVG, `/usr/share/pixmaps/liberalis-logo*.png`, `/usr/share/liberalis/logos/` | Used by `LOGO=` in os-release (KDE's About page, hostnamectl, and so on). |
| Release notes and legend | `/usr/share/doc/liberalis-release/{RELEASE-NOTES.md,TRADEMARKS}` | Includes the exact Linux® sublicense legend, plus Fedora and ASUS trademark notes. |
| Fastfetch | `/etc/fastfetch/config.jsonc` (ASCII mark, default), `/etc/fastfetch/image.jsonc` (PNG for kitty/sixel), assets in `/usr/share/liberalis/fastfetch/` | The `fastfetch` package is in both kickstarts and in the KIWI `Liberalis-Common` profile (Fedora 45 ships 2.68.1). The system config applies until a user writes `~/.config/fastfetch/config.jsonc`. Run `fastfetch -c image` for the PNG logo. Screenshot: `branding/screenshots/fastfetch.png`. |

### Caveats

- **os-release ownership.** `fedora-release-common` owns `/etc/os-release` and
  `/etc/system-release` as plain (non-config) symlinks. V1 replaces them with
  real files and leaves Fedora's `/usr/lib/os-release` and
  `/etc/fedora-release` alone. An update to fedora-release puts the symlinks
  back, so `liberalis-os-release.path` and `liberalis-os-release.service`
  restore our files. Side effects of `ID=liberalis`: tools that check
  `ID=fedora` exactly fall back to `ID_LIKE=fedora`, and Discover/GNOME
  Software won't offer Fedora major-version upgrades. dnf is unaffected,
  because it takes `$releasever` from the `system-release(releasever)` Provides.
- **GRUB theme.** Anaconda **rewrites `/etc/default/grub` during install**
  (`GRUB_TERMINAL_OUTPUT="console"`, no theme), so anything set in the live
  image is lost. The first boot of the installed system therefore runs
  `liberalis-grub-theme.service` once. It sets `GRUB_THEME`,
  `GRUB_TERMINAL_OUTPUT="gfxterm"` and `GRUB_GFXMODE=auto`, then runs
  `grub2-mkconfig -o /boot/grub2/grub.cfg`. Fedora uses BLS entries, and
  `/boot/grub2/grub.cfg` is the real config for both BIOS and UEFI; the
  `EFI/fedora/grub.cfg` file is only a stub. The theme has to live on `/boot`,
  because `/boot` is a separate partition that GRUB can read. Secure Boot
  doesn't affect themes: they are data, not signed code. Fedora hides the menu
  on single-OS systems (`menu_auto_hide`), so the theme only shows when the
  menu does.
- **Live ISO boot menu.** The ISO's own boot menu doesn't come from this
  kickstart. It comes from lorax's live templates (GRUB 2 for both UEFI and
  BIOS on Fedora 45; no isolinux). We ship a patched copy in
  `lorax-templates/99-liberalis/`. Its `x86.tmpl` copies the theme that `%post`
  staged in the image (`/boot/grub2/themes/liberalis`, fonts included) to
  `boot/grub2/themes/liberalis` on the ISO. Both `grub.cfg` files load it after
  `search` finds the ISO, and fall back to the plain menu if anything is missing.
  Fedora's signed shim and GRUB binaries are untouched, so Secure Boot still works.
- **Fedora artwork inside Fedora packages.** fedora-logos, kde-settings,
  kde-settings-plasmalogin, desktop-backgrounds-kde and plasma-lookandfeel-fedora
  stay installed. `liberalis-apply-branding` overwrites their Fedora art in
  place, so `rpm -V` shows those files as modified. It runs in `%post` and at
  every boot, before the login screen and plasma-setup. Still upstream-KDE
  branded: plasma-setup's "Welcome to Plasma Desktop" landing page (hard-coded,
  with the KDE logo) and the Konqi image on its last page. Discover's Fedora
  upgrade offers and KInfoCenter beyond the About page were not checked.

### Long-term: RPMs instead of `%post` file drops

V1 copies files with `%post --nochroot` from a staging dir on the build host
(`/var/tmp/liberalis-build/rootfs`). This works, but the files belong to no
package, need the build directory present at build time, can't be updated with
dnf, and partly overwrite fedora-logos files. The proper path is a
**`liberalis-release`** package (os-release, profiles, units, docs) and a
**`liberalis-logos`** package (art, GRUB theme, wallpapers), modeled on Fedora's
`generic-release` and `generic-logos`. Build them in our own COPR or a local
repo, put them in `%packages`, and eventually have them replace
fedora-release and fedora-logos as Fedora's Remix rules require.
`packaging/liberalis-release.spec` and `packaging/liberalis-welcome.spec`
are first drafts. The `branding/rootfs/` layout is already the package payload.


## First-boot welcome app

`welcome/` is a small Qt 6 (PySide6) app, `liberalis-welcome`, that opens once
on first login and offers optional add-ons. Terra (Fyra Labs) and RPM Fusion
stay disabled unless the user ticks something and clicks Apply. A privileged
helper (`pkexec`, whitelist of IDs only) does the install.

The full write-up, including official RPM Fusion command citations, Terra
package names, Secure Boot / MOK, the NVIDIA howto, and automatic Btrfs
snapshots, is in `welcome/README.md`. Screenshots from an offscreen run
are in `welcome/screenshots/`.

V1 installs the app the same way as the branding: `welcome/sync-to-rootfs.sh`
copies it into `branding/rootfs/`, and `%post --nochroot` lays that into the
image. The kickstart also adds `python3-pyside6`, `polkit`, and `mokutil`.

Daily-driver additions (2026-11-15), all opt-in from the app unless noted:
**Steam** (RPM Fusion nonfree; not on the ISO), codecs now include Cisco
openh264, the NVIDIA driver now includes `xorg-x11-drv-nvidia-power`
(suspend services, nvidia-powerd on laptops), Automatic snapshots are
pre-ticked on Btrfs, ASUS tools also enable `asus-shutdown.service` (no
charge limit preset), TDP Control is only offered and `steamos-manager.service`
only enabled on handhelds steamos-manager supports, and a **CPU undervolt**
page (AMD Strix Point only, off by default, disclaimer required, -5/-10/-15
Curve Optimizer counts, `liberalis-undervolt` CLI + `liberalis-undervolt.service`
+ sleep hook, failed-boot skip, Reset to stock; menu entry
"CPU Undervolt (Liberalis)"). Undervolt CPU support comes from a per-generation
table (`welcome/data/undervolt-generations.tsv`): Strix Point tested, Cezanne,
Rembrandt, Phoenix, Hawk Point, Krackan, Strix Halo and (laptops only) Dragon
Range and Fire Range untested, anything else hidden. `liberalis-undervolt
status`/`verify` show the generation, active-now and the boot-safety state.
On by default in the image: full **Flathub**
(`liberalis-flathub.service`, first boot), Fedora's Flatpak remotes disabled
(`liberalis-flatpak-fedora-off.service`, Flathub only in Discover), RPM Fusion
preferred over Terra on overlapping packages
(`/usr/share/dnf5/repos.override.d/80-liberalis-terra.repo`), **no ABRT** (`-abrt*` in
`%packages`), and `BUG_REPORT_URL`/`SUPPORT_URL` = https://liberalislinux.org/
(placeholder). Details: `welcome/README.md` and `RELEASE-NOTES.md`.

V1 also installs `fastfetch`, with a system-wide config and the Liberalis mark (ASCII by default; `fastfetch -c image` for the PNG). Files live in `branding/rootfs/etc/fastfetch/` and `branding/rootfs/usr/share/liberalis/fastfetch/`.

## Validation (on the drafting box: Debian 13, pykickstart 3.78)

```
./scripts/validate.sh   (full output: build/validation.log)
liberalis-v1.ks       flattened, ksvalidator -v F45: OK | unflattened (%include followed): OK
liberalis-v1-asus.ks  flattened, ksvalidator -v F45: OK | unflattened (%include followed): OK
helper scripts        bash -n: OK
```

The first run failed. Fedora's base file and the KDE file both declare
`part /`, and the flattened output with two of them is rejected by
`-v F45`. I fixed this with a one-line patch to the vendored
`fedora-live-base.ks`, which is documented in `PROVENANCE.md`.

What's **not** validated here:
- Package and group names resolving against the Fedora 45 repos and comps.
  I spot-checked the names I added against Fedora 45 metadata (mdapi), and
  all of them exist.
- The actual ISO build.
- The RPM spec.
- How Anaconda, Plasma and GRUB actually render the branding.

The helper scripts were dry-run in a scratch directory: the os-release swap
is idempotent, and the GRUB defaults edits work.

## OPEN QUESTIONS

1. **Fedora version.** Target Fedora 45 (current stable, EOL 2027-12-08)?
   That's the assumption throughout.
2. **Desktop base.** KDE Plasma (the current default) or GNOME/Workstation?
3. **Default package list.** The hardware, firmware and power set is in. Which
   of the commented candidates do you want: gamemode, mangohud, gamescope,
   vulkan-tools, lutris, htop? Anything else? **Decided 2026-11-15:** Steam
   is NOT on the ISO; it is an opt-in in Liberalis Welcome (RPM Fusion
   nonfree), which also brings GameMode, Gamescope and MangoHud.
4. **ASUS tools / third-party repos in V1?** **Decided:** use Terra as the
   source for the Open Gaming Collective tools, but do **not** enable Terra
   (or RPM Fusion) in the vanilla image. `liberalis-welcome` offers them at
   first login, all unchecked, with a yes/no consent step. Fyra Labs' policy
   on shipping Terra pre-enabled is therefore less urgent for V1, but still
   worth checking before any image that turns it on by default. Also decided:
   a Multimedia codecs option (RPM Fusion, patent-encumbered, opt-in), an
   NVIDIA driver option (RPM Fusion, only listed when an NVIDIA GPU is
   detected, with a Secure Boot / MOK flow), and an Automatic snapshots
   option (snapper, only listed when / is Btrfs).
5. **Power profiles.** Decided 2026-11-14 ("If using ASUS laptop use the CTL
   by default"): vanilla keeps Fedora's tuned + tuned-ppd. The ASUS build
   keeps them installed but masked, and asusd owns profiles. On the vanilla
   image, Liberalis Welcome has a **Power profile manager** choice (ASUS only,
   or Show all) that defaults to asusctl when the ASUS tools are installed,
   and can switch back to tuned-ppd. Details and sources:
   `welcome/README.md`, "Power profile manager".
6. **Disk layout.** Live ISOs install with Anaconda's Fedora default: Btrfs
   with zstd:1, `/boot` (ext4), `/boot/efi`, and `root`/`home` subvolumes.
   Do you want a different default for installs (subvolume layout for
   snapshots, swap or zram size, separate `/home`)?
7. **Secure Boot.** The vanilla V1 is fully signed. Third-party kernels
   (CachyOS) and the proprietary NVIDIA modules need Secure Boot off or MOK
   enrollment. Is that acceptable for the ASUS build, or stay stock-kernel
   only?
8. **Font.** **Decided** 2026-11-14: Exo 2 at weight 500, with the existing
   letter-spacing of 18 (at font-size 130), and Orbitron then DejaVu Sans as
   CSS/web fallbacks. Licensed under the SIL Open Font License 1.1, which is
   fine to redistribute. The wordmark is converted to outlined vector paths,
   so lockups do not depend on the font being installed. See
   `../liberalis-logo-magenta/FONT.md` and `branding/src/FONT.md`.
9. **Codename and version scheme.** Decided 2026-11-14: the OS version tracks
   Fedora (`VERSION_ID=45`, "LiberalisOS 45 (Zephyr)"). "V1" stays the
   name of this project milestone. Is "Zephyr" final?
10. **Hostname and user defaults.** Should `DEFAULT_HOSTNAME` be
    `liberalis`? The live user stays `liveuser`. On install, the user account
    is created by KDE's first-boot setup (the installer's account page is
    hidden, as in Fedora KDE). Want the account page in the installer instead?
11. **Plymouth boot splash.** Keep Fedora's spinner (Fedora watermark), use our
    mark as the watermark (a commented line in `%post`), or a custom theme
    later?
12. **Final art.** The wallpaper, GRUB background and installer pixmaps are
    generated placeholders. Do you want real art? And what license for the art
    (now GPL-3.0-or-later, same as the rest of LiberalisOS)?
13. **GRUB menu visibility.** Always show the themed menu
    (`menu_auto_hide = False` in the Anaconda profile), or keep Fedora's
    hidden-menu behavior?
14. **Live session timezone.** The live session uses `US/Eastern`, inherited
    from Fedora. Switch it to `America/Chicago`?
15. **BUG_REPORT_URL.** Now set (with SUPPORT_URL) to the placeholder
    https://liberalislinux.org/. Point it at the issue tracker once the
    project has one.
16. **Build tool.** Stay on kickstart/livemedia-creator for V1, or move to
    KIWI (`kiwi/`) now, since that's how Fedora builds?
17. **OGC kernel.** Interested in it later? We'd need to learn how its signed
    OCI images get consumed on a dnf-based system and whose key signs them
    for Secure Boot.
18. **Snapshots on by default?** **Decided 2026-11-15:** stay pre-ticked in
    Liberalis Welcome on Btrfs (still opt-in, one click to untick). No boot-to-snapshot menu either
    way (grub-btrfs is not packaged in Fedora/Terra/RPM Fusion).
19. **Flathub.** **Decided 2026-11-15** (laptop-first, one app store): full,
    unfiltered Flathub added on first boot (`liberalis-flathub.service`), and
    Fedora's `fedora`/`fedora-testing` OCI remotes disabled once on first boot
    (`liberalis-flatpak-fedora-off.service`; re-enable with
    `sudo flatpak remote-modify --system --enable fedora`).
20. **Discover auto-updates.** **Decided 2026-11-15:** stay off (Fedora
    default: Discover notifies; offline updates apply on reboot).
21. **Undervolt COPR.** ryzenadj is only available from a COPR
    (`shdwchn10/ryzenadj`, one maintainer; scoped to the `ryzenadj` package
    only, key pinned). **Decided 2026-11-15:** stay on the pinned COPR.
    Offsets stay -5/-10/-15.
22. **DrKonqi.** **Decided 2026-11-15:** keep KDE's crash handler (reports
    KDE crashes to bugs.kde.org, KDE upstream, not Red Hat/Fedora).
23. **Steam: RPM Fusion over Terra.** **Decided 2026-11-15:** Terra builds
    `steam` with a higher release than RPM Fusion. The image ships a dnf5
    override excluding the overlapping Steam, IPU6 webcam, Broadcom wl and
    v4l2loopback packages from `[terra]` (see RELEASE-NOTES), and the helper
    installs Steam with `--from-repo=rpmfusion-nonfree,rpmfusion-nonfree-updates`.
    Fedora-vs-Terra overlaps (e.g. matugen, some python3-* packages where
    Terra is newer) are not pinned.

