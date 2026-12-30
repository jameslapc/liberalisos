# Changelog

All notable changes to the LiberalisOS build sources. Older per-version
changelogs are kept as `CHANGELOG-V1.x.md`.

## Unreleased: LiberalisOS rebrand (30 Dec 2026)

- Renamed the distro from "Liberalis Linux OS" to **LiberalisOS** everywhere
  users see it: `os-release` (`NAME`, `PRETTY_NAME`), `system-release` (boot
  menu and installer titles), installer strings, login and splash screens,
  Welcome and Power apps, polkit dialogs, desktop entries, package
  descriptions, release notes and docs.
- `ID=liberalis`, `DEFAULT_HOSTNAME=liberalis`, file and package names, and
  `BUILD_ID` / `IMAGE_VERSION` are unchanged, so upgrades and detection keep
  working.
- New wordmark "LIBERALISOS" in the same face (Exo 2 weight 500, same
  letter-spacing), regenerated with `scripts/gen-branding.py` for the lockups,
  splash screen, Plymouth watermark, GRUB background, installer header and
  About logo. The slash-and-streaks mark is unchanged.
- Welcome and Power apps, the KDE Welcome Center intro and theme descriptions
  no longer show "Fedora" in text users see.
- Removed the Linux trademark sublicense legend, since the name no longer
  contains "Linux" and the application was never answered.
- Added a public README, LICENSE (MIT, matching the package specs),
  `.gitignore` and this changelog.
- Removed an internal personal planning document and personal names from
  comments.

## V1.2.6 (29 Nov 2026)

- G14 dGPU battery cut also switches the GPU power rail off. See `CHANGELOG-V1.2.6.md`.

## V1.2.5 (29 Nov 2026)

- G14 power log fixes. See `CHANGELOG-V1.2.5.md`.

## V1.2.4 (15 Nov 2026)

- Live G14 fixes on top of V1.2.3. See `CHANGELOG-V1.2.4.md`.

## V1.2.3, V1.2.2, V1.2.1, V1.2, V1.1 (15 Nov 2026)

- See `CHANGELOG-V1.2.3.md`, `CHANGELOG-V1.2.2.md`, `CHANGELOG-V1.2.1.md`,
  `CHANGELOG-V1.2.md` and `CHANGELOG-V1.1.md`.
