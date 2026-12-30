# OGC kernel for Liberalis V1.1 — research and plan

Researched 15 Nov 2026 (America/Chicago). Research only; nothing was installed or published.

**Verdict: conditional go for an experimental V1.1 welcome-app opt-in, after a G14 test pass.** Fedora 45 RPMs exist and can sit beside the stock kernel, but there is no dnf/COPR/Terra repo, the packages will steal the default kernel unless we reset it, and a raw RPM install is not Secure Boot capable. Do not ship the toggle until the G14 checklist below passes.

## 1. How it is distributed

### Official source (recommended)

The Open Gaming Collective builds Fedora RPMs and publishes them as **signed OCI artifacts**, not as a yum/dnf repository.

- Kernel source / patches: [https://github.com/OpenGamingCollective/linux](https://github.com/OpenGamingCollective/linux)
- Package build system: [https://github.com/OpenGamingCollective/kernel-packages](https://github.com/OpenGamingCollective/kernel-packages) — README describes “signed OCI images of various kernel package formats” and is otherwise empty (no end-user install guide).
- Fedora workflow: [https://github.com/OpenGamingCollective/kernel-packages/blob/main/.github/workflows/fedora.yaml](https://github.com/OpenGamingCollective/kernel-packages/blob/main/.github/workflows/fedora.yaml)
- Registry: `ghcr.io/opengamingcollective/kernel-packages-fedora`
- Package page: [https://github.com/orgs/OpenGamingCollective/packages/container/package/kernel-packages-fedora](https://github.com/orgs/OpenGamingCollective/packages/container/package/kernel-packages-fedora)
- Spec: [https://github.com/OpenGamingCollective/kernel-packages/blob/main/fedora/kernel.spec](https://github.com/OpenGamingCollective/kernel-packages/blob/main/fedora/kernel.spec) — `Name: kernel` (same names as Fedora), `Release: ogc%{ogcver}...%{?dist}`, `Provides: installonlypkg(kernel)` on `kernel-core` / `kernel-devel`.

The Fedora matrix builds **fc43, fc44, fc45, and el10**. Tags are only pushed from git tags (`v*`). Stream tags:

- `latest-fc45` — current non-LTS Fedora 45 build
- `lts-fc45` — OGC LTS stream
- Version tags such as `7.3.4-ogc5.1-fc45`

As of this research, `latest-fc45` and `7.3.4-ogc5.1-fc45` are the **same digest**:

`sha256:a3275a7518e99b4b414d066c67422c77485b65f0011abe8392a2b918b847ba86`

Created 2026-11-14 19:02:28 UTC (1:02 PM America/Chicago on 14 Nov 2026). Latest source tag is [v7.3.4-ogc5](https://github.com/OpenGamingCollective/linux/releases/tag/v7.3.4-ogc5) (14 Nov 2026).

RPM filenames in that artifact:

| Package | Install? | Why |
|---|---|---|
| `kernel-7.3.4-ogc5.1.fc45.x86_64.rpm` | yes | metapackage |
| `kernel-core-7.3.4-ogc5.1.fc45.x86_64.rpm` | yes | vmlinuz, installonly |
| `kernel-modules-7.3.4-ogc5.1.fc45.x86_64.rpm` | yes | modules, installonly; also Provides `kernel-modules-core` / `kernel-modules-extra` |
| `kernel-devel-7.3.4-ogc5.1.fc45.x86_64.rpm` | yes | akmods; `Provides: kernel-devel-uname-r`; `Enhances: akmods` / `dkms` |
| `kernel-devel-matched-7.3.4-ogc5.1.fc45.x86_64.rpm` | yes | pulls matching core+devel |
| `kernel-headers-…` | **no** | `Obsoletes: kernel-headers < %{kverstr}` — would replace Fedora's headers |
| `kernel-tools`, `kernel-tools-libs`, `kernel-tools-libs-devel`, `perf`, `python3-perf`, `libperf`, `libperf-devel`, `rtla`, `rv` | **no** | same names as Fedora; would replace stock userspace tools |

There is **no official dnf repo and no COPR**. Updates are “pull a newer OCI tag and `dnf install` the new RPMs.”

### Terra — not available today

Fyra Labs wrote that OGC components “will be available in Terra” ([announcement](https://blog.fyralabs.com/open-gaming-collective-announcement/)). That is still future tense.

Checked 15 Nov 2026:

- [terrapkg/packages](https://github.com/terrapkg/packages) has no `ogc` matches.
- Terra 45 primary metadata at [https://repos.fyralabs.com/terra45/](https://repos.fyralabs.com/terra45/) has no `kernel` / `kernel-ogc` package. The only “ogc” hits were unrelated `xonedo-nightly` version strings (`0.5.7~ogc1…`).

Do not tell the welcome app to `dnf install` an OGC kernel from Terra.

### Bazzite / Nobara — not a source for us

- **Bazzite** consumes the same GHCR RPMs at image-build time and prebuilds akmods as `ghcr.io/ublue-os/akmods:ogc-…`. Example: [bazzite kernel bump to 6.19.14-ogc4](https://github.com/ublue-os/bazzite/commit/cfeef7b82f9a03f363cfc14f584f4519ea0f6ecd). [ublue-os/akmods](https://github.com/ublue-os/akmods/blob/main/Justfile) inspects `ghcr.io/opengamingcollective/kernel-packages-fedora:latest`. This is an ostree image path, not something a mutable Fedora remix can layer with a one-line `dnf install`.
- **Nobara** is an OGC strategic partner ([opengamingcollective.org](https://opengamingcollective.org/)) and ships OGC components, but GloriousEggroll's COPRs are for Nobara, not a supported Fedora 45 source.

### Version vs Fedora 45 stock

- Fedora 45 latest stable kernel, from Bodhi: **kernel-7.3.3-300.fc45**, pushed 2026-11-10 01:06:09 UTC (7:06 PM America/Chicago on 9 Nov 2026). [FEDORA-2026-655049a906](https://bodhi.fedoraproject.org/updates/FEDORA-2026-655049a906)
- OGC latest-fc45: **kernel-7.3.4-ogc5.1.fc45** (7.3.4 > 7.3.3, so RPM/GRUB treat it as newer)
- OGC LTS-fc45: **kernel-6.18.60-ogc1.2.fc45** — older than stock; not the V1.1 experiment

## 2. Signing / Secure Boot

Two different “signed” claims are easy to mix up.

**What is signed**

- Upstream tarball is verified with kernel.org keys; the OGC `monolithic.patch` is verified with `public.key` in kernel-packages ([fedora.yaml](https://github.com/OpenGamingCollective/kernel-packages/blob/main/.github/workflows/fedora.yaml)).
- The OCI artifact is **Cosign-signed** (keyless, GitHub Actions OIDC issuer `https://token.actions.githubusercontent.com`) and has GitHub build provenance attestations. The workflow's own verify step uses `--certificate-identity-regexp=".*"` (loose). Exact certificate identity for a tighter check was not verified in this pass — treat as unknown until the helper is tested.
- The spec writes Fedora-style `sha512hmac` files for vmlinuz. That is an integrity checksum, not a Secure Boot signature.

**What is not signed (for shim/MOK)**

- Issue [“Setup signing kernels” #3](https://github.com/OpenGamingCollective/kernel-packages/issues/3) is still **open** (opened 19 Jan 2026, last comment 31 Jan 2026) and points at [shim-review](https://github.com/rhboot/shim-review). Fedora/Arch/Ubuntu kernel signing was never finished.
- `pesign` is a leftover `BuildRequires` in `fedora/kernel.spec`. The current `%build` / `%install` does not invoke pesign. A later commit only dropped a manual `sign-file.c` compile ([PR #28](https://github.com/OpenGamingCollective/kernel-packages/commit/ba19e3cd7f8a0a0eff548982a41fe6c02bed9ac8)).
- The RPMs themselves are **not GPG-signed** in the workflow (no `rpmsign`). Trust is Cosign on the OCI wrapper; `dnf` will see local unsigned RPMs.
- Bazzite's Secure Boot story uses **Universal Blue's MOK**, enrolled as `universalblue` ([Bazzite Secure Boot guide](https://docs.bazzite.gg/General/Installation_Guide/secure_boot/)). That key is applied when ublue *rebuilds* images, not when a user `dnf install`s the raw OGC RPMs.

**Implication for Liberalis:** with Secure Boot off (the usual G14 setup), the OGC kernel can boot. With Secure Boot on, a raw OGC RPM is expected to fail shim verification. The welcome-app toggle must refuse (or hard-warn and abort) when `mokutil --sb-state` reports enabled. Do not claim MOK enrollment will make these RPMs boot; we would have to sign the vmlinuz ourselves, which is out of scope for V1.1.

`config/ogc.config.set` enables `CONFIG_IMA`, `CONFIG_IMA_APPRAISE_MODSIG`, and `CONFIG_IMA_SECURE_AND_OR_TRUSTED_BOOT`. How that interacts with unsigned akmods if someone later boots this kernel under SB is unknown and untested. `CONFIG_MODULE_SIG*` is not overridden in the OGC set/unset files; it is inherited from the Fedora base config extracted at build time.

## 3. akmods, NVIDIA, ryzen_smu, asusctl

**kernel-devel is in the artifact**, including `/usr/src/kernels/%{kverstr}` and the `build` / `source` symlinks, modeled on Fedora's kernel.spec. akmods can build against `kernel-devel-uname-r = 7.3.4-ogc5.1.fc45.x86_64` in the same way as a stock kernel, *if* the tree is complete enough. That should be true, but it is untested on the G14.

After install, the helper must run something like:

```bash
sudo akmods --force --kernels 7.3.4-ogc5.1.fc45.x86_64
```

Then confirm `nvidia` and `ryzen_smu` modules exist under `/lib/modules/7.3.4-ogc5.1.fc45.x86_64/`.

**NVIDIA 620 / RPM Fusion akmod:** unknown whether 620 is formally tested on 7.3.4. Circumstantial: Bazzite 45 images have been advertised with a 7.3 kernel and NVIDIA 620, but those use ublue prebuilt akmods, not RPM Fusion akmods on a mutable install. G14 test is the proof.

**ryzen_smu (Terra akmod):** same story — needs kernel-devel and an akmods rebuild. Untested on OGC.

**asusctl / asus-armoury:** OGC explicitly sets `CONFIG_ASUS_ARMOURY=m`, `CONFIG_ASUS_WMI=m`, `CONFIG_ASUS_NB_WMI=m`, and related options in [config/ogc.config.set](https://github.com/OpenGamingCollective/kernel-packages/blob/main/config/ogc.config.set). ASUS Linux is an OGC founding member. `asus-armoury` is also in mainline 6.19+, so Fedora 7.3.3 should already have it. Userspace asusctl should work on both; patch-level differences are unknown until tested.

## 4. Side-by-side install, default kernel, revert

Because the packages use Fedora's `kernel` / `kernel-core` names with `installonlypkg(kernel)`, multiple EVRs can be installed at once (stock `7.3.3-300.fc45` + OGC `7.3.4-ogc5.1.fc45`).

**Default-kernel trap:** `%posttrans` of `kernel-core` always runs:

```spec
/bin/kernel-install add %{kverstr} /lib/modules/%{kverstr}/vmlinuz
grubby --set-default="/boot/vmlinuz-%{kverstr}"
```

([kernel.spec](https://github.com/OpenGamingCollective/kernel-packages/blob/main/fedora/kernel.spec) around the `%posttrans core` section). Combined with 7.3.4 > 7.3.3, installing OGC **will make it the default** unless the helper immediately sets the default back to stock.

Also raise `installonly_limit` (Fedora default is 3). One OGC kernel plus two Fedora kernels fills the slot; the next Fedora update may evict a kernel we wanted to keep.

### Helper steps the welcome app should run

Pin a version tag (and digest) rather than floating on `latest-fc45`. Example current pin: `7.3.4-ogc5.1-fc45` / `sha256:a3275a7518e99b4b414d066c67422c77485b65f0011abe8392a2b918b847ba86`.

`skopeo` is in Fedora 45 ([skopeo-1.24.1-1.fc45](https://packages.fedoraproject.org/pkgs/skopeo/skopeo/fedora-45.html)). A Fedora 45 `oras` / `cosign` binary package was **not confirmed** (package pages for `oras` and `cosign` 404'd; `golang-oras` was listed for F43/F44). Prefer `skopeo` from Fedora repos, or a pinned upstream `oras` binary if we want a one-shot extract. Cosign verification should be included if we vendor `cosign`; otherwise document that the pull is over HTTPS from GHCR only.

```bash
# 0. Preconditions
mokutil --sb-state | grep -qi 'disabled' || { echo "Secure Boot is on; OGC RPMs are not shim-signed. Aborting."; exit 1; }
command -v skopeo >/dev/null || sudo dnf install -y skopeo
command -v grubby >/dev/null || sudo dnf install -y grubby

# 1. Remember the stock default *before* OGC's %posttrans runs
STOCK_DEFAULT=$(grubby --default-kernel)
# Fallback if needed: newest installed kernel-core whose release does not contain "ogc"
# rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | grep -v ogc | sort -V | tail -1

# 2. Optional but recommended: keep more than 3 kernels
sudo tee /etc/dnf/libdnf5.conf.d/99-liberalis-ogc-installonly.conf >/dev/null <<'CONF'
[main]
installonly_limit=5
CONF
# If the box is still on dnf4, the same key lives in /etc/dnf/dnf.conf. Confirm on the G14.

# 3. Pull the OCI artifact (oras is cleaner if present; skopeo is the F45-packaged option)
WORKDIR=$(mktemp -d)
TAG=7.3.4-ogc5.1-fc45
REPO=ghcr.io/opengamingcollective/kernel-packages-fedora
# If oras is available:
#   oras pull -o "$WORKDIR" "${REPO}:${TAG}"
# skopeo path (extract RPM layers from the OCI dir layout):
skopeo copy "docker://${REPO}:${TAG}" "dir:${WORKDIR}/oci"
# Then extract each layer blob whose manifest annotation
# org.opencontainers.image.title ends in the five RPMs listed above.
# (oras pull does this for you and writes the .rpm files in $WORKDIR.)

# 4. Install *only* the installonly kernel set (never headers/tools/perf)
cd "$WORKDIR"   # or wherever the .rpm files were written
sudo dnf install -y --nogpgcheck \
  ./kernel-7.3.4-ogc5.1.fc45.x86_64.rpm \
  ./kernel-core-7.3.4-ogc5.1.fc45.x86_64.rpm \
  ./kernel-modules-7.3.4-ogc5.1.fc45.x86_64.rpm \
  ./kernel-devel-7.3.4-ogc5.1.fc45.x86_64.rpm \
  ./kernel-devel-matched-7.3.4-ogc5.1.fc45.x86_64.rpm

# 5. Immediately restore stock as default (OGC %posttrans just stole it)
sudo grubby --set-default="$STOCK_DEFAULT"
grubby --default-kernel   # must still be the Fedora kernel, not *ogc*

# 6. Build out-of-tree modules for the new uname
sudo akmods --force --kernels 7.3.4-ogc5.1.fc45.x86_64

# 7. Leave OGC in the GRUB menu, but do not switch the default.
# Tell the user: reboot and pick 7.3.4-ogc5.1.fc45 from GRUB once to test.
```

The skopeo layer-extraction details should be implemented and dry-run on the G14 (or a VM) before the welcome app calls them. `oras pull` is the less fragile extract if we vendor that binary.

To boot OGC **once** without changing the default, pick it from the GRUB menu. Do not use `grubby --set-default` for the test boot if we want stock to remain the default.

### Revert

```bash
# If already booted into OGC, pick stock in GRUB first, or set default then reboot
STOCK=$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | grep -v ogc | sort -V | tail -1)
sudo grubby --set-default="/boot/vmlinuz-${STOCK}"

# Remove this OGC EVR only (do not `dnf remove kernel`)
sudo dnf remove -y \
  kernel-7.3.4-ogc5.1.fc45 \
  kernel-core-7.3.4-ogc5.1.fc45 \
  kernel-modules-7.3.4-ogc5.1.fc45 \
  kernel-devel-7.3.4-ogc5.1.fc45 \
  kernel-devel-matched-7.3.4-ogc5.1.fc45

# Confirm
uname -r
grubby --default-kernel
rpm -q kernel-core
```

`%preun` of `kernel-core` runs `kernel-install remove` and `weak-modules --remove-kernel`, so the GRUB entry should go away with the RPM.

## 5. Risks and maintenance

- **No automatic updates.** There is no dnf repo. A Fedora `dnf upgrade` will update the stock kernel but not OGC. A new OGC release requires a re-pull. Upstream is busy: v7.3.4-ogc1 through ogc5 landed between 12 and 14 Nov 2026.
- **Every OGC install/upgrade steals the default kernel** via `%posttrans`. The helper must always reset it.
- **installonly_limit** can evict a stock kernel.
- **kernel-headers / tools name collision** if someone installs the whole artifact.
- **Secure Boot** is unsupported for this install path.
- **akmods must be rebuilt** on every OGC kernel update (NVIDIA 620, ryzen_smu). A failed NVIDIA build means no display on the 5080 after booting OGC.
- **No first-party install docs.** We would be early mutable-Fedora consumers of the OCI RPMs.
- **Trust.** RPMs are unsigned; Cosign is on the image. The workflow's example verify regex is `.*`. Pin tag + digest.
- If Terra later ships a real `kernel` / `kernel-ogc` package, revisit and prefer that over GHCR pulls.

## 6. G14 test plan (ship gate)

Machine: Zephyrus G14, Ryzen AI 9 HX 370 + RTX 5080, Secure Boot off, LUKS on, NVIDIA 620 akmod from RPM Fusion, ryzen_smu from Terra.

1. Confirm stock is healthy first: `uname -r`, `nvidia-smi`, `asusctl --version`, one suspend/resume, `liberalis-undervolt status`.
2. Run the helper. Confirm `grubby --default-kernel` is still the Fedora kernel, and `/boot/vmlinuz-7.3.4-ogc5.1.fc45.x86_64` (or the pinned EVR) exists.
3. Confirm akmods built *before* rebooting into OGC: modules under `/lib/modules/7.3.4-ogc5.1.fc45.x86_64/` for `nvidia` and `ryzen_smu`.
4. Reboot and pick OGC from GRUB (leave default on stock).
5. `uname -r` contains `ogc`. `nvidia-smi` works. `modinfo nvidia` / `modinfo ryzen_smu` load. asusctl profiles / lights work. One suspend/resume. Note anything odd (fans, battery, hid).
6. Reboot without touching GRUB; confirm it comes back on the stock kernel and NVIDIA still works.
7. Run the revert path, confirm the OGC GRUB entry is gone, stock still boots.

If steps 3–6 fail, slip the toggle to V2 (or keep the helper as a manual script only).

## 7. V1.1 go / no-go

**Conditional go.** The packaging question is answered: use OGC's official Fedora 45 RPMs from GHCR (`ghcr.io/opengamingcollective/kernel-packages-fedora:7.3.4-ogc5.1-fc45` as of this research), not Terra, not a COPR, not Nobara, not Bazzite ostree.

Ship it in the welcome app only as an **experimental opt-in**, and only after the G14 test pass:

- Secure Boot off required; abort if SB is on.
- Stock Fedora kernel stays installed and stays the default; OGC is a GRUB menu entry.
- Helper pulls a pinned tag/digest, installs only kernel / kernel-core / kernel-modules / kernel-devel / kernel-devel-matched, resets `grubby`, runs akmods.
- Revert is a documented `dnf remove` of that EVR.
- Copy must say there are no automatic OGC kernel updates and that this is experimental.

Not a go for making OGC the default, for Secure Boot users, or for bundling it on the V1 ISO.

## 8. V1.1 implementation status (15 Nov 2026)

Built, tested in dry-run, **locked by default**. The section 6 G14 test has
not been run, so per section 7 the toggle does not show in the welcome app.

- Helper ID `ogc-kernel` (`liberalis-welcome-helper install ogc-kernel`):
  refuses unless `/etc/liberalis/experimental/ogc-kernel` exists ("locked"),
  refuses unless `mokutil --sb-state` says disabled, remembers
  `grubby --default-kernel`, downloads exactly the five installonly RPMs
  (kernel, kernel-core, kernel-modules, kernel-devel, kernel-devel-matched)
  from `ghcr.io/opengamingcollective/kernel-packages-fedora` by **blob
  digest** (anonymous pull token, plain HTTPS), checks each file's sha256
  against the digests hardcoded in the helper, `dnf install --nogpgcheck`
  of those local files, then `grubby --set-default=<stock>` and checks it
  stuck, then `akmods --force --kernels 7.3.4-ogc5.1.fc45.x86_64`.
- Why blob digests instead of skopeo: the artifact layers are the raw RPM
  files (`org.opencontainers.image.title` = file name, read from manifest
  `sha256:a3275a75...ba86` on 15 Nov 2026), so five HTTPS GETs fetch only
  ~172 MB instead of ~195 MB, need no extra package, and the pinned digests
  give the same integrity guarantee as pinning the manifest. Cosign is still
  not verified (no cosign in F45); the pin is the trust anchor.
- Undo: `sudo liberalis-kernel ogc-remove` (refuses while running OGC; resets
  the default to the newest stock kernel; removes only `*-ogc*` kernel
  packages; deletes the unlock file).
- The welcome app shows the card (with the warnings from section 5) only
  when the unlock file exists; with Show all ticked and the file missing it
  shows one line saying it is locked and why.

To run the section 6 test on the G14:

```bash
sudo mkdir -p /etc/liberalis/experimental
sudo touch /etc/liberalis/experimental/ogc-kernel
liberalis-welcome      # Optional add-ons > EXPERIMENTAL: OGC kernel > Apply
```

To bump the pinned version later: read the new manifest
(`skopeo inspect --raw docker://ghcr.io/opengamingcollective/kernel-packages-fedora:<tag>`),
copy the five layer digests into `OGC_LAYERS` and the EVR into `OGC_EVR` in
the helper, update `OGC_KERNEL["title"]` in catalog.py.
