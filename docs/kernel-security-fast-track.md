# Kernel security fast-track policy (design, V1.1: staggering shipped OFF)

Applies only once staggered kernels (docs/kernel-staggering.md) are turned on.
Until then Liberalis users get Fedora's kernels the same day Fedora ships
them, which is the fastest possible security path.

## Rule

A Fedora kernel update that fixes a security issue is **published to the
Liberalis kernel repo within 24 hours of reaching Fedora stable**, after a
shortened gate. It never waits the normal 3 days.

## What counts as a security update

Any of:

- The Bodhi update type is `security`.
- The update or its changelog references a CVE rated High or Critical
  (CVSS >= 7.0) by the kernel CNA / NVD.
- A CVE in the update is in CISA's Known Exploited Vulnerabilities list, or
  there is a public exploit for a local privilege escalation or remote issue.
- Fedora's kernel maintainers or the Fedora security team call it urgent on
  the kernel mailing list / Bodhi.

## Shortened gate (target: under 6 hours of work)

1. Signature check of Fedora's RPMs (always).
2. akmods build of NVIDIA (latest branch) and ryzen_smu in the VM. If NVIDIA
   fails to build, publish anyway **only if** the CVE is Critical or known
   exploited, and put a warning on the welcome app update page and release
   notes telling NVIDIA users to keep the previous kernel selected in GRUB
   until RPM Fusion catches up. Otherwise hold for at most 72 hours.
3. VM boot to Plasma login.
4. Skip the full G14 checklist; do it within the next week.

## If no maintainer is available

Turn staggering off for everyone (ship an update that removes the override),
rather than hold a security kernel. Being behind Fedora on a security kernel
is worse than taking an untested one, because GRUB and
`liberalis-kernel boot-previous --once` still let users go back.

## Record keeping

Every fast-tracked kernel gets a line in the release notes: EVR, CVEs, time
from Fedora stable to Liberalis publish, which gate steps ran.
