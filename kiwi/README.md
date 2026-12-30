# LiberalisOS: KIWI description (sketch)

Fedora builds its official live ISOs with KIWI (`kiwi-ng`) from
`releng/kiwi-descriptions`, not with kickstarts any more. This directory is
a minimal fork of the f45 branch with Liberalis on top. The kickstart and
livemedia-creator path in `../` still works (see ../README.md). This is the
path that matches how Fedora itself builds.

## Layout

| Path | What |
|---|---|
| `Liberalis.kiwi` | Top-level description: name `Liberalis`, displayname "LiberalisOS", version 45 (tracks Fedora), release-version 45, dnf5 |
| `liberalis/liberalis.xml` | Buildable profiles + Liberalis package sets (hardware set = `liberalis-v1.ks`) |
| `liberalis/terra.xml` | Terra repo, only active for `Liberalis-ASUS` (signing key in `keys/`) |
| `liberalis/config-liberalis.sh` | Branding steps, same as the kickstart `%post` |
| `prepare.sh` | Builds `root/` (= `root-upstream/` + `../branding/rootfs`) and `config.sh` (= upstream + ours). Both are generated and git-ignored |
| `build.sh` | Wrapper around Fedora's `kiwi-build` |
| `repositories/`, `components/`, `kiwi-build`, `scripts/`, `upstream/`, ... | Vendored Fedora files; see PROVENANCE.md |

## Profiles

| Profile | Contents |
|---|---|
| `KDE-Live` (default) | KDE Plasma + Liberalis hardware set + fastfetch + tuned-ppd. Fedora repos only |
| `KDE-ASUS-Live` | Same + Terra: terra-release, asusctl, asusctl-rog-gui (ROG Control Center); tuned + tuned-ppd installed but masked so asusd owns power profiles (no power-profiles-daemon) |
| `GNOME-Live`, `GNOME-ASUS-Live` | Same on the GNOME/Workstation package set |

Verified with kiwi-ng 11.1.16 (pip) on this box: the description loads and passes
schema validation for all four profiles. Profiles resolve as expected (e.g.
KDE-Live → KDE-Desktop, DesktopCommon, BaseCommon, HardwareCommon, LiveInstall,
BootCoreLive, Liberalis-*). Terra and its key show up only for the ASUS
profiles. (2026-11-14: the ASUS profiles no longer swap in power-profiles-daemon;
they keep tuned + tuned-ppd and mask them. Re-checked with kiwi-ng 11.1.16: all four
profiles load; every profile has tuned + tuned-ppd and ignores power-profiles-daemon.)

## Build (Fedora 45 x86_64, as root)

```bash
sudo dnf install kiwi kiwi-systemdeps distribution-gpg-keys
cd kiwi
sudo ./build.sh KDE-Live          # or KDE-ASUS-Live, GNOME-Live, GNOME-ASUS-Live
# which runs:
#   ./prepare.sh
#   ./kiwi-build --kiwi-file=Liberalis.kiwi --image-type=iso \
#       --image-profile=KDE-Live --image-release=0 --output-dir=/var/tmp/liberalis-kiwi/KDE-Live
# kiwi-build calls: kiwi-ng --type=iso --profile=KDE-Live --kiwi-file=Liberalis.kiwi \
#       system build --description . --target-dir <out>-build \
#       --set-type-attr=application_id=Liberalis-KDE-Live-1 --set-type-attr=volid=Liberalis-KDE-Live-1
```

Isolated build (kiwi boxbuild runs the build in a throwaway VM, so the host's
SELinux and packages don't matter): `sudo dnf install kiwi-boxed-plugin`, then
`sudo ./build.sh KDE-Live --isolated`. Koji uses mock + kiwi for official builds;
for us, `kiwi-build` on a Fedora 45 VM is the simplest equivalent.

## Branding in the KIWI build

Same files as the kickstart (`../branding/rootfs`, copied into `root/`). Same
`config.sh` steps: os-release, services, schemas, Web UI logo, cockpit branding,
GRUB theme staging, plus asusd enablement and tuned/tuned-ppd masking for ASUS profiles.
The overlay also ships `/etc/fastfetch/config.jsonc` and the Liberalis mark in
`/usr/share/liberalis/fastfetch/`; the `fastfetch` package is in `Liberalis-Common`.

One advantage of KIWI: the live ISO's boot menu comes from
`grub-x86.cfg.iso-template` in this directory, and its title from `displayname`
("Start LiberalisOS"). Theming the ISO boot menu means editing that file
(add `set theme=...`, ship the theme on the ISO). That's easier than lorax
templates, but not done yet.

## Not tested

- An actual `kiwi-build` run (needs Fedora; the box is Debian). Package
  resolution, Terra key import, and `config.sh` in the chroot haven't run.
- `--resolve-package-list` (needs dnf5 on the host).
- Whether Fedora's `config.sh` + the vendored components need further changes
  for a non-Fedora `os-release` ID.
