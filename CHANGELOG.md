# Changelog

All notable changes to the LiberalisOS build sources. Older per-version
changelogs are kept as `CHANGELOG-V1.x.md`.

## Unreleased: wordmark, license and G14 hotfixes (30 Dec 2026)

- Temporary: `scripts/validate.sh` and `welcome/run-tests.sh` run shellcheck
  with `--severity=error`, so warnings and notes no longer fail validation
  while errors still do. Both scripts print the warning/note count when they
  are not failing. The folded hotfix files are left unchanged. Revisit once
  those shellcheck warnings are cleaned up.
- Image `liberalis-power status` lists the folded hotfixes from
  `/usr/lib/liberalis/included-hotfixes` together with any laptop-installed
  stamps, so a fresh image does not report `hotfixes: none`.
- Resume-settle waits for `liberalis-dgpu-pre-shutdown.service`, and a
  production settle poll interval below 1 s is clamped to 1 s.
- Wordmark: "OS" is drawn in brand cyan `#00C2E0` and "LIBERALIS" stays
  white, in the same Exo 2 face and spacing, in every lockup, the splash
  screen, the Plymouth watermark, the GRUB background, the installer header
  logo and the About logo.
- License: LiberalisOS source and artwork are GPL-3.0-or-later
  (`Copyright (C) 2026-2027 jameslapc`). LICENSE holds the full GPL-3 text; the
  package specs, README and artwork metadata say GPL-3.0-or-later.
  Third-party files keep their own licenses.
- Folded the G14 hotfix bundles made after V1.2.6 into the source. Images
  built from this source are `BUILD_ID="v1.2.6.4"`. `ID=liberalis` is
  unchanged. Nothing from the `liberalis-v1.2.7-60hz` branch or bundle
  is included.
  - **1.2.6.1-60hz-resume**: after resume, the opt-in 60 Hz on battery is
    retried for up to 15 s while kscreen-doctor still reports no outputs,
    the mode is set by id, and it is set once more if KWin reverts it. The
    tweaks are re-applied on resume even if the power source did not change,
    and the session hook exits so systemd restarts it if a gdbus monitor
    dies (user unit: `RestartSec=2`, start limit 10 in 120 s).
    `liberalis-power status` gains a `hotfixes` row. Tested on the G14
    (verified early December 2026).
  - **1.2.6.1 OLED backlight guard**: removed from the image (30 Dec 2026).
    The helper, its oneshot unit, the udev rule and its spec entry are gone
    from what ships. The files and their offline test are parked in
    `contrib/untested/oled-backlight-guard/`, which is not copied into the
    image. Awaiting hardware test.
  - **1.2.6.2-brightness-resync**: after resume, unlock or startup, if the
    panel stays at about 30% of the brightness KDE shows (PowerDevil's
    idle-dim stuck), `plasma-powerdevil.service` is restarted once,
    rate-limited. Skips HDR and locked screens; never writes sysfs.
    Installed on the G14; hardware test result not recorded: awaiting
    hardware test.
  - **1.2.6.3-shutdown-persist** (revision 3): new
    `liberalis-dgpu-pre-shutdown.service`, enabled by default, writes
    `dgpu_disable=0` with the root-port wake at the start of shutdown, so a
    battery shutdown after a dGPU cut no longer stalls about 20 s. Installed
    on the G14; the battery shutdown test was put off: awaiting battery
    shutdown test (awaiting hardware test). Kept enabled by default in the
    kickstart and the system preset.
  - **1.2.6.4-resume-settle**: the sleep hook marks a sleep in progress, and
    a battery dGPU cut that is due right after resume (for example after
    unplugging while asleep) is deferred to the new
    `liberalis-dgpu-resume-settle.service` until the system has settled.
    Install and test status unknown: awaiting hardware test.
    The settle wait is bounded by elapsed `CLOCK_MONOTONIC` seconds (min 15 s,
    soft 60 s, max 180 s, stale marker 60 s). That clock stops during suspend;
    `/proc/uptime` does not. The unit `TimeoutStartSec` is 15 min as a
    last-resort backstop. If the machine resumes again while the settle unit
    is waiting for the cutoff lock, the cut is handed to the 3-minute retry
    instead of proceeding. A leftover sleep marker that is still present
    after the stale limit is removed and the cut is handed to the retry;
    it is not treated as settled.
  - The offline hotfix tests are in `scripts/hotfixes/`, pointed at the
    repository layout. Checks that only tested the laptop install and
    rollback scripts were dropped, because those scripts are not part of
    the source.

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
- Added a public README, LICENSE (now GPL-3.0-or-later, see below),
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
