# lorax-templates/ provenance

`99-liberalis/` is a copy of Fedora 45's `/usr/share/lorax/templates.d/99-generic/`
from **lorax-templates-generic-45.4-1.fc45.x86_64.rpm** (Fedora 45 Everything,
`releases/45/.../Packages/l/`, fetched 2026-11-14). Upstream: https://github.com/weldr/lorax
(`share/templates.d/99-generic/`). License: GPL-2.0-or-later, same as lorax
(`/usr/share/licenses/lorax/COPYING` on any Fedora host).

`scripts/build.sh` passes it to livemedia-creator with `--lorax-templates`.
livemedia-creator uses `<dir>/live/*.tmpl` and `<dir>/live/config_files/` for
`--make-iso` (pylorax/creator.py `make_livecd`). Everything else in the copy
is unchanged and unused by our build, kept so the tree diffs cleanly against upstream.

## Local changes (2026-11-14), full diff in `liberalis-changes.diff`

- `live/config_files/x86/grub2-efi.cfg`, `grub2-bios.cfg`: after the
  `search --set=root -l <ISOLABEL>` line, load the Liberalis GRUB theme from
  `/boot/grub2/themes/liberalis/` on the ISO (gfxterm, gfxmenu, png, font,
  the four DejaVu `.pf2` fonts, `gfxmode=auto`). Everything is guarded by
  `if [ -f ... ]` / `if terminal_output gfxterm`, so a failure leaves GRUB's plain
  text menu. `--class fedora` changed to `--class liberalis`. Menu titles are unchanged
  templates (`Start @PRODUCT@ @VERSION@`).
- `live/x86.tmpl`: copies `unicode.pf2` to `boot/grub2/fonts/` (BIOS GRUB
  has no fonts on the ISO otherwise) and, if `/boot/grub2/themes/liberalis/theme.txt`
  exists in the image, the whole theme directory to `boot/grub2/themes/liberalis/`
  in the ISO tree. That tree is grafted into the ISO as `boot/grub2`; UEFI GRUB
  reads it there too after `search`. Menu titles stay `Start @PRODUCT@ @VERSION@`
  = "Start LiberalisOS 45" (`--project` / `--releasever`; the Liberalis
  version tracks Fedora).
- `live/efi.tmpl`: unchanged.

Not changed: shim / GRUB / mm binaries. `efi.tmpl` still installs Fedora's signed
`shimx64.efi`, `mmx64.efi` and `gcdx64.efi` unchanged, so Secure Boot is
unaffected. Only `grub.cfg` (not signed or measured by shim) and data files differ.

Checked on the box (not on a real build): rendered `live/x86.tmpl` with
F45 pylorax 45.4's `LoraxTemplateRunner` against a mock image root (external
commands stubbed), and checked both generated `grub.cfg` files with F45
`grub2-script-check` (grub2-tools-2.12-83.fc45): OK.

When updating the build host's lorax: `diff -ru /usr/share/lorax/templates.d/99-generic 99-liberalis`
and re-apply the changes above to a fresh copy if upstream changed `live/`.
