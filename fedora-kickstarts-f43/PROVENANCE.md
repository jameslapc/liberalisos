# Vendored Fedora kickstarts (one documented patch, see bottom)

These files are a copy of a subset of Fedora's `fedora-kickstarts`
(`spin-kickstarts`) project, licensed GPL-2.0-or-later (see COPYING).

- Source: https://pagure.io/fedora-kickstarts (archived; history now at
  https://forge.fedoraproject.org/releng/spin-kickstarts)
- Branch: `f43` (the last maintained branch; the project was retired on
  2025-12-17 when Fedora moved its live images to kiwi / fedora-kiwi-descriptions)
- Commit: `d1bbfe1211ead018371627991c529b4910f1bbd1` (2025-09-30)
- Fetched: 2026-11-14 00:37 CST

Why vendored: there is no f44/f45 branch and the `fedora-kickstarts` RPM is not
in the Fedora 45 repos, so `/usr/share/spin-kickstarts/` will not exist on a
Fedora 45 build host. Package and group names here were written for Fedora 43
and may drift on Fedora 45 (e.g. `fedora-release-kde` is now
`fedora-release-kde-desktop`, still resolvable through a Provides).

## Local patch (the only change)

`fedora-live-base.ks`: the line `part / --size 5120 --fstype ext4` is commented
out. Every live spin file (`fedora-live-kde.ks`: `part / --size=9000`,
`fedora-live-workstation.ks`: `part / --size 8576`) re-declares `part /`, and
when `ksflatten` writes both lines into one file, `ksvalidator -v F45` (and
Anaconda's parser) reject the duplicate mount point. The spin's size wins either
way. This matches what Fedora's own unflattened builds did: pykickstart lets the
later `part /` replace the earlier one entirely, so the 5120/ext4 line never
took effect there either.

## Local changes (2026-11-14, after first real build on F45)
- fedora-kde-common.ks: removed `@kde-spin-initial-setup` (group no longer exists on F45), the `-ktorrent -digikam -krusader -k3b` exclusions, and `plasma-welcome-fedora` (Fedora-branded plasma-welcome pages).
- fedora-live-minimization.ks: removed `-hplip`.
Reason: anaconda 45.30 treats "No match" and "matches only excluded packages" as a fatal NonCriticalInstallationError in automated installs.
- fedora-live-kde.ks: `part /` raised from 9000 to 16384 MiB; the second build failed with "Not enough space in file systems for the current software selection".
- fedora-live-base.ks: `rootpw --lock --iscrypted locked` changed to `rootpw --lock`; the third build failed at "Creating users" with "Unable to set password for new user: status=1".

## Related vendored files (2026-11-14)
- The live ISO boot menu templates are vendored separately: `../lorax-templates/99-liberalis/`
  (from F45 lorax-templates-generic 45.4). See `../lorax-templates/PROVENANCE.md`.
  No kickstart files changed for the Anaconda Web UI / boot-menu branding fixes.

## Local changes (2026-11-15, V1.1 app trim)
- fedora-kde-common.ks: `@kde-apps`, `@kde-media`, `@kde-pim`, `@libreoffice`,
  `libreoffice-draw` and `libreoffice-math` replaced by an explicit list of the
  group members we keep (kcalc, keditbookmarks, krdc, okular, skanpage, dragon,
  elisa-player, gwenview, kamera, kolourpaint). Dropped: KDE games, KMouth,
  Krusader, KTorrent, NeoChat, Qrca, digiKam, K3b, Kamoso, KDE PIM and
  LibreOffice (LibreOffice is an opt-in in Liberalis Welcome). Not requesting a
  package avoids anaconda 45.30's fatal "matches only excluded packages".
  Akonadi (`akonadi-server`, `akonadi-server-mysql`) is a default member of the
  mandatory `@kde-desktop` group, so it is removed in liberalis-v1.ks `%post`
  instead (see the comment there).
