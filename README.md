# LiberalisOS

**A gaming and privacy oriented Linux distro, tuned for laptops.**

LiberalisOS is a laptop-first Linux distribution built from Fedora 45 packages, with the KDE Plasma desktop. It is aimed at gaming and everyday use on laptops, starting with ASUS ROG and TUF machines, and it keeps third-party software opt-in. Its companion app is **Liberalis Control Center**.

> **Status: pre-release (V1.2.6 test builds).** LiberalisOS is tested in virtual machines and on the developer's own laptop. It is not a public release yet.

## What's tuned

- **Hybrid graphics on battery.** On supported ASUS laptops, unplugging the charger can power the NVIDIA dGPU off completely, including its power rail, and plugging back in brings it back safely. Sleep, resume and shutdown are handled so the switch does not hang the machine.
- **Power profiles.** TuneD profiles for battery and AC, with asusctl integration on ASUS hardware. **Liberalis Power** puts battery, GPU and performance settings in one window.
- **Refresh rate on battery.** An optional hook drops the internal panel to 60 Hz on battery and restores the highest rate on AC.
- **CPU undervolt.** Optional, off by default, with a stability disclaimer.
- **Kernels.** Four kernels are kept instead of three, so an older kernel is always one GRUB entry away. An optional staggered-kernel setup is included but switched off.
- **Privacy defaults.** Flathub is the only Flatpak source shown in Discover. Crash reporting to third parties (ABRT) is not installed. Nothing is sent anywhere without the user choosing it.
- **Vanilla base.** The default image installs packages from the base Fedora 45 repositories only. Terra (ASUS tooling), RPM Fusion (codecs, NVIDIA driver, Steam) and one COPR (ryzenadj) are enabled only if the user opts in from **Liberalis Welcome**, the first-login setup app.
- **Desktop on the iGPU.** An option keeps the desktop on the integrated Radeon GPU.

## Branding

- Name: **LiberalisOS**. `os-release` keeps the machine-readable `ID=liberalis`.
- Colors: magenta `#E0218A`, purple `#7B2FF7`, cyan `#00C2E0`, on `#151515`.
- Wordmark: Exo 2, weight 500 (SIL Open Font License 1.1), stored as outlined paths.
- The logo is the magenta slash with three wind streaks. ASUS and ROG names and logos are not part of the LiberalisOS name or logo.

## Repository layout

| Path | What it is |
|---|---|
| `liberalis-v1.ks` | Kickstart for the default live image (KDE Plasma, base repositories only). |
| `liberalis-v1-asus.ks` | Optional overlay that adds the ASUS tooling from Terra. |
| `branding/rootfs/` | Files installed onto the image: identity, branding, power and GPU services, Welcome app. |
| `branding/src/` | Logo sources, outlined wordmark paths and generated SVG sources. |
| `scripts/gen-branding.py` | Regenerates the logos, splash, boot watermark, GRUB background and wallpapers. |
| `scripts/build.sh` | Builds the live image with livemedia-creator. |
| `scripts/validate.sh` | Checks the kickstarts and scripts without building. |
| `lorax-templates/` | Boot-menu templates (LiberalisOS GRUB theme and titles). |
| `kiwi/` | Sketch of a KIWI-based build (untested). |
| `packaging/` | Draft RPM specs for `liberalis-release`, `liberalis-logos` and `liberalis-welcome`. |
| `welcome/` | Source of Liberalis Welcome and Liberalis Power, with tests. |
| `docs/` | Design notes and `DEVELOPMENT-NOTES.md`, the detailed engineering notes. |
| `RELEASE-NOTES.md`, `CHANGELOG-*.md`, `TESTING-*.md` | Release notes, per-version changelogs and test checklists. |

## How to build

Building needs a Fedora 45 machine or VM, and root for the image build itself.

```bash
sudo dnf install lorax-lmc-novirt pykickstart
./scripts/validate.sh          # optional checks, no root needed
sudo ./scripts/build.sh        # default image, written under /var/tmp/liberalis-iso/
sudo ./scripts/build.sh asus   # image with the ASUS overlay
```

To regenerate the artwork (needs Python 3, cairosvg and Pillow):

```bash
python3 scripts/gen-branding.py
python3 scripts/gen-kde-previews.py
```

More detail is in `docs/DEVELOPMENT-NOTES.md` and `BUILDING.md`.

## Credits

- **jameslapc**: creator and maintainer of LiberalisOS.
- **Grok (xAI)**: development assistance.
- **Claude (Anthropic)**: code review.

LiberalisOS builds on the work of the Fedora Project, KDE, the Linux kernel community, the Open Gaming Collective, Fyra Labs (Terra), RPM Fusion and many others.

## Disclaimer

LiberalisOS is pre-release software provided as is, without warranty. Power, GPU and undervolt features change firmware and hardware settings; use them at your own risk and test in a virtual machine first. ASUS, ROG and Zephyrus are trademarks of ASUSTeK Computer Inc. and are used only to describe hardware compatibility. LiberalisOS is not affiliated with or endorsed by ASUSTeK, the Fedora Project or Red Hat.

## Contact

- X: [@LiberalisOS](https://x.com/LiberalisOS)
- Email: hello@liberalislinux.org

## License

LiberalisOS is free software under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later); see LICENSE. This covers the source and the artwork. The Exo 2 font is under the SIL Open Font License 1.1 (branding/src/OFL.txt). Files copied from Fedora keep their original license (fedora-kickstarts-f43/COPYING, kiwi/COPYING, lorax-templates/PROVENANCE.md).

Copyright (C) 2026-2027 jameslapc
