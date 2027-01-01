# LiberalisOS 45 (Zephyr) — V1.1 changelog (draft, 15 Nov 2026)

Name and version stay **LiberalisOS 45 (Zephyr)**; the build is marked
**V1.1** (`BUILD_ID="v1.1"`, `IMAGE_VERSION="V1.1"` in os-release, footer of
Liberalis Welcome, ISO file name `LiberalisOS-45-KDE-V1.1-x86_64.iso`).
Kernel: Fedora's stock kernel, unchanged. Battery charge limit default:
unchanged (none). Steam: still opt-in. Undervolt values: unchanged.

## Fixes

1. **Terra install fix.** Each Terra add-on (asusctl + ROG Control Center,
   Cardwire, xonedo, ryzen_smu) is installed on its own, so one failure no
   longer takes the others down. Cardwire conflicts with Fedora's
   `switcheroo-control`, so it is installed with `dnf swap switcheroo-control
   cardwire` (Cardwire provides the same D-Bus service). `asusd` is a static
   unit started by udev; the helper now starts it instead of trying to enable
   it. The "checked by default" Terra items were dropped.
2. **Install log.** Every helper run writes a full log to
   `/var/log/liberalis-welcome/<action>-<time>.log` and a copy to
   `~/.local/state/liberalis-welcome/`. The result page shows the **first
   error** at the top, with **Copy log** and **Open log** buttons. ANSI colour
   codes and progress-bar carriage returns are cleaned out.
3. **dGPU switched off in firmware.** The add-ons page detects
   `dgpu_disable=1` (asus-armoury and the older asus-nb-wmi path) and shows a
   card with **Wake the dGPU**: writes 0, rescans PCI, re-detects, then shows
   the NVIDIA options.
4. **Undervolt page stays open** after Apply/Reset and shows a status card:
   active yes/no, applied time, boot-safety state, failed boots, plus a
   **Verify** button (confirms the SMU responds and accepted the setting; the
   CPU cannot report the exact offset back).

## Current out of the box

5. Fedora `updates` repo enabled on the ISO and installed system. New first
   page in Welcome: **Update now** runs `dnf upgrade --refresh` (snapper
   snapshot first when snapshots are on). GRUB menu shown at every boot
   (5 s). `installonly_limit=4` (dnf5 drop-in). New `scripts/check-iso-current.sh`
   compares an ISO's kernel with Fedora updates.
6. **Staggered kernels, prepared but OFF**: `docs/kernel-staggering.md`,
   `docs/kernel-security-fast-track.md`, `scripts/kernel-gate-test.sh`,
   inert files in `/usr/share/liberalis/kernel-staggering/` (repo template
   with placeholder URL, `enabled=0`). New `liberalis-kernel` helper:
   `list`, `boot-previous [--once]`, `restore-default`, `ogc-remove`,
   `staggering-status`; "Boot previous kernel once" button on the Update page.

## Smaller ISO

7. Removed from the ISO: KDE games, Kontact/PIM/Akonadi, Krusader, KTorrent,
   K3b, digiKam, KMouth, Qrca, NeoChat, Kamoso, ABRT, LibreOffice (now an
   opt-in on the Basics page). KRDC/KRFB (remote desktop) kept.

## New in Liberalis Welcome

8. **Browser picker** (Basics page, opt-in, nothing preselected), grouped:
   - Mainstream: Firefox (already installed), Google Chrome, Microsoft Edge,
     Vivaldi, Opera (vendor repos), Chromium, Falkon (Fedora).
   - Privacy-focused: Brave, Mullvad Browser (vendor repos), Tor Browser
     (Fedora torbrowser-launcher), LibreWolf, Waterfox, Zen, Floorp,
     ungoogled-chromium (Flathub, verified publishers).
   Vendor signing keys are shipped in the image with pinned fingerprints.
   Optional "Remove Firefox" (only after another browser installed OK) and
   "make it the default". Sources: `docs/browsers.md`.
9. NVIDIA options labelled **Latest — 620.70.06**, **Locked — 615.78.08**,
   **Legacy — 580.196.07** (versions read live from RPM Fusion when online).
10. **Hostname** field (current name prefilled, validated, set via
    `hostnamectl` in the helper).
11. **Keyboard RGB**: ASUS section offers Aura magenta `#BD0067`
    (`asusctl aura effect static -c BD0067`).
12. **Experimental OGC kernel**: implemented but **locked** (card hidden
    unless `/etc/liberalis/experimental/ogc-kernel` exists, Secure Boot must
    be off, stock kernel stays installed and default). See
    `docs/ogc-kernel-plan.md` §8 for why it is gated.

## Upgrading without reinstalling

13. `scripts/liberalis-upgrade-1.1.sh` upgrades an installed V1 system in
    place (dry run, backups, idempotent). See TESTING-V1.1.md §1.

## Build

- Kickstart uses `-@kde-apps -@kde-media -@kde-pim -@libreoffice` group
  exclusions; ABRT/Akonadi removed in `%post` (Anaconda refuses `-pkg` for
  packages a mandatory group pulls in).
- `build-in-chroot.sh` clears a stale `/run/anaconda.pid`.
