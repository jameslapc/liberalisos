# Provenance of vendored Fedora KIWI files

Source: https://forge.fedoraproject.org/releng/kiwi-descriptions (Fedora Forge;
the old pagure.io/fedora-kiwi-descriptions mirror stops at f44/May 2026)
Branch: `f45`, commit `daf359394913068f4fc18a8b7aafc404caeb8257` (2026-09-18)
License: GPL-3.0-or-later (COPYING). Fetched 2026-11-14.

Vendored unmodified:
- repositories/core.xml
- components/common.xml, components/boot.xml, components/users.xml
- components/desktops/common.xml, components/desktops/kde.xml, components/desktops/gnome.xml
- grub-x86.cfg.iso-template, iso-esp-excludes.yaml, editbootinstall_rpilegacy.sh
- kiwi-build, scripts/fedora-live-iso-label-generator, scripts/fedora-kiwi-bundle-format-generator
- upstream/config.sh (prepare.sh appends liberalis/config-liberalis.sh)
- root-upstream/etc/fstab.script

Patched:
- components/liveinstall.xml: `publisher`, `volid`, `application_id` changed from
  "Fedora Project"/"Fedora_Linux" to "LiberalisOS"/"LiberalisOS"
  (kiwi-build overrides volid/application_id per profile anyway, e.g.
  `Liberalis-KDE-Live-1`).

Not vendored: Fedora.kiwi (replaced by Liberalis.kiwi), teams/* (the KDE and
Workstation release-package bits were moved into liberalis/liberalis.xml).
