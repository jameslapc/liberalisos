# Staggered kernels for Liberalis (design, V1.1: shipped OFF)

Written 15 Nov 2026 (America/Chicago). Nothing in this document is active in
V1.1. No repository, COPR project or account was created.

## Why

Fedora pushes a new kernel to `updates` every week or two. Most are fine, but
a laptop like the Zephyrus G14 (RTX 5080 + Ryzen AI 9 HX 370) depends on three
out-of-tree modules that are rebuilt by akmods for every kernel:

- NVIDIA (RPM Fusion `akmod-nvidia`, 620.70.06 / 615.78.08 / 580.196.07)
- `ryzen_smu` (Terra, for the opt-in undervolt)
- `xonedo` (Terra, Xbox controllers)

When one of those fails to build against a brand-new kernel, the user boots
to a black screen (NVIDIA) or loses a feature. Nobara avoids this by shipping
kernels a little later than Fedora, after testing. Liberalis wants the same
safety without forking the kernel.

## Rules

1. **The kernel stays vanilla Fedora.** We never rebuild or patch it. The
   Liberalis kernel repo only holds byte-identical copies of Fedora's own
   signed RPMs (from Koji/Bodhi). `gpgcheck=1` against Fedora's key proves it.
2. **Only the timing changes.** A kernel enters the Liberalis repo after it
   passes the gate (below), normally 3 to 7 days after Fedora stable.
3. **Security fixes skip the queue.** See
   [kernel-security-fast-track.md](kernel-security-fast-track.md).
4. **Users can always opt out** by deleting two files; dnf then uses Fedora's
   kernels again.
5. **Everything else still comes from Fedora on the same day.**

## How it works on a user's machine

Two files (both shipped inert in V1.1 under
`/usr/share/liberalis/kernel-staggering/`):

| File | Goes to | Effect |
|---|---|---|
| `80-liberalis-kernel-staggering.repo` | `/etc/dnf/repos.override.d/` | dnf5 override: `excludepkgs=kernel,kernel-core,...` on the `fedora`, `updates`, `updates-testing` repos. Verified on Fedora 45 dnf5: with it active, `dnf repoquery kernel-core` stops listing Fedora's kernel. `kernel-headers` / `kernel-tools` stay on Fedora. |
| `liberalis-kernel.repo.template` | `/etc/yum.repos.d/liberalis-kernel.repo` | the Liberalis kernel repo, `includepkgs=` kernel packages only, Fedora's GPG key, placeholder URL (`example.invalid`, TODO). |

`liberalis-kernel staggering-status` reports whether the override is active.

Turning on the override without a working Liberalis repo would stop kernel
updates entirely, so a future version should only install the override from
a package (`liberalis-kernel-staggering`) that also requires the repo file,
and the welcome app should check the repo answers before enabling it.

## Maintainer pipeline (future)

```
Fedora Bodhi: kernel-X pushed to stable
        |
        v
scripts/kernel-gate-test.sh X   (VM + G14; see below)
        |  pass                       | fail
        v                             v
copy Fedora's signed RPMs       hold; file an issue upstream
into the Liberalis repo,        (RPM Fusion / Terra / Fedora);
createrepo_c, publish           re-test on the next kernel
```

Hold time: the gate runs on day 0 to 3; a kernel is published when it passes
and has been in Fedora stable for at least 3 days with no regression reports
in Bodhi karma or the Fedora kernel tracker. Maximum hold: 14 days. After
that, publish anyway unless the gate shows a black-screen-class failure.

## The gate (scripts/kernel-gate-test.sh)

The script is an outline with real commands, safe by default (`--dry-run`).
For a kernel EVR it:

1. Downloads the Fedora RPMs from Koji and checks the Fedora signature.
2. In a throwaway Fedora 45 VM / container: installs `kernel-devel` for the
   EVR and runs `akmods --force --kernels <uname>` with `akmod-nvidia`
   (each branch: latest/locked/legacy), `akmod-ryzen_smu`, `akmod-xonedo`;
   all must produce a `.ko`.
3. Boots the kernel in a VM (KVM) to multi-user + Plasma login, checks
   `systemctl --failed` is empty.
4. On the G14 (manual, checklist printed by the script): NVIDIA `nvidia-smi`,
   suspend/resume x2, asusctl profiles + Aura, undervolt `verify`, Wi-Fi,
   audio, external display, battery drain in s2idle.
5. Writes a pass/fail report.

## Escape hatches already in V1.1

- GRUB menu shows at every boot (5 s), so an older kernel can be picked.
- `installonly_limit=4` keeps four kernels.
- `liberalis-kernel boot-previous --once` (and the button on the welcome app's
  update page) boots the previous kernel once without changing the default.
- Snapshots (opt-in) take a snapper pre/post snapshot around every dnf run.

## Open questions for V2

- Host the repo where? (A COPR cannot hold Fedora-signed binaries as-is; a
  static mirror on our own host can.) Not decided, nothing created.
- Ship the override as a package with a hard dependency on the repo file.
- Whether to stagger `linux-firmware` with the kernel (probably yes, same gate).
