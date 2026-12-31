#!/bin/bash
# Box-side tests for liberalis-welcome. Does not need Fedora or root.
set -euo pipefail
SRC=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SRC/.." && pwd)
rc=0

echo "== python syntax"
python3 -m py_compile "$SRC/src/catalog.py" || rc=1
if [ -x /tmp/liberalis-welcome-venv/bin/python ]; then
  PY=/tmp/liberalis-welcome-venv/bin/python
else
  PY=python3
fi
"$PY" -m py_compile "$SRC/src/liberalis-welcome" || rc=1

echo "== helper bash -n"
bash -n "$SRC/src/liberalis-welcome-helper" || rc=1

echo "== catalog / helper whitelist match"
python3 - <<PY || rc=1
import ast, pathlib, re
cat = (pathlib.Path("$SRC")/"src/catalog.py").read_text()
# ALLOWED_IDS = ( "a", "b", ... )
mod = ast.parse(cat)
ids = None
for node in mod.body:
    if isinstance(node, ast.Assign):
        for t in node.targets:
            if getattr(t, "id", None) == "ALLOWED_IDS":
                pass
ns = {}
exec(compile(mod, "catalog.py", "exec"), ns)
ids = list(ns["HELPER_IDS"])
card_ids = list(ns["ALLOWED_IDS"])
text = pathlib.Path("$SRC/src/liberalis-welcome-helper").read_text()
m = re.search(r'^ALLOWED_IDS="([^"]+)"', text, re.M)
if not m:
    raise SystemExit("could not parse ALLOWED_IDS from helper")
hids = m.group(1).split()
if set(ids) != set(hids) or len(ids) != len(set(hids)):
    raise SystemExit(f"ID mismatch catalog HELPER_IDS={ids} helper={hids}")
print("HELPER_IDS:", " ".join(hids))
print("card ALLOWED_IDS:", " ".join(card_ids))
PY

echo "== desktop-file-validate"
desktop-file-validate "$SRC/data/liberalis-welcome.desktop" || rc=1
desktop-file-validate "$SRC/data/liberalis-welcome-autostart.desktop" || rc=1
desktop-file-validate "$SRC/data/liberalis-undervolt.desktop" || rc=1

echo "== shellcheck (helper, undervolt CLI, kernel CLI, sleep hook)"
SC=$(command -v shellcheck || echo /tmp/venv/bin/shellcheck)
if [ -x "$SC" ]; then
  # Temporary: only shellcheck errors fail validation; warnings and notes are ignored.
  echo "   temporary: failing only on shellcheck errors (--severity=error)"
  if "$SC" --severity=error -x "$SRC/src/liberalis-welcome-helper" "$SRC/src/liberalis-undervolt" "$SRC/src/liberalis-kernel" "$SRC/data/liberalis-undervolt.sleep"; then
    sc_notes=$("$SC" -f gcc -x "$SRC/src/liberalis-welcome-helper" "$SRC/src/liberalis-undervolt" "$SRC/src/liberalis-kernel" "$SRC/data/liberalis-undervolt.sleep" 2>/dev/null | grep -c . || true)
    echo "   ${sc_notes} warnings/notes, not failing"
  else
    rc=1
  fi
else
  echo "shellcheck not available; skipped"
fi

echo "== polkit XML"
python3 - <<PY || rc=1
import xml.etree.ElementTree as ET
ET.parse("$SRC/data/org.liberalis.welcome.policy")
print("policy well-formed")
PY
if command -v xmllint >/dev/null 2>&1; then
  xmllint --noout "$SRC/data/org.liberalis.welcome.policy" || true
fi

echo "== helper dry-run (all IDs) + rejection"
export LIBERALIS_WELCOME_TERRA_KEY="$SRC/data/RPM-GPG-KEY-terra45"
export LIBERALIS_WELCOME_RF_FREE_KEY="$SRC/data/RPM-GPG-KEY-rpmfusion-free-fedora-2020"
export LIBERALIS_WELCOME_RF_NONFREE_KEY="$SRC/data/RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020"
export LIBERALIS_WELCOME_PCI_VENDORS="10de,1002"
export LIBERALIS_WELCOME_SECURE_BOOT=enabled
export LIBERALIS_WELCOME_ROOT_FSTYPE=btrfs
if ! "$SRC/src/liberalis-welcome-helper" --dry-run install \
      asusctl cardwire scopebuddy xonedo tdp-control multimedia nvidia snapshots \
      | tail -n 8; then
  echo "dry-run of all IDs failed"; rc=1
fi
echo "== helper dry-run (NVIDIA branches)"
for branch in nvidia-current nvidia-615 nvidia-580xx; do
  if ! "$SRC/src/liberalis-welcome-helper" --dry-run install "$branch" | tee /tmp/lw-nv-$branch.txt | tail -n 12; then
    echo "dry-run of $branch failed"; rc=1
  fi
done
if ! grep -q "620.70.06" /tmp/lw-nv-nvidia-current.txt; then
  echo "nvidia-current dry-run did not mention 620.70.06"; rc=1
fi
if ! grep -q "615.78.08" /tmp/lw-nv-nvidia-615.txt || ! grep -q "versionlock" /tmp/lw-nv-nvidia-615.txt; then
  echo "nvidia-615 dry-run missing pin/versionlock"; rc=1
fi
if ! grep -q "akmod-nvidia-580xx" /tmp/lw-nv-nvidia-580xx.txt; then
  echo "nvidia-580xx dry-run did not mention akmod-nvidia-580xx"; rc=1
fi
set +e
"$SRC/src/liberalis-welcome-helper" --dry-run install nvidia-595 >/tmp/lw-nv-595.txt 2>&1
rej595=$?
set -e
if [ "$rej595" -ne 4 ]; then
  echo "expected exit 4 for nvidia-595, got $rej595"; rc=1
else
  echo "nvidia-595 correctly rejected (not packaged)"
fi
echo "== helper dry-run (snapshots only)"
if ! "$SRC/src/liberalis-welcome-helper" --dry-run install snapshots | tee /tmp/lw-snap-dry.txt | tail -n 20; then
  echo "snapshots dry-run failed"; rc=1
fi
if ! grep -q "libdnf5-plugin-actions" /tmp/lw-snap-dry.txt; then
  echo "snapshots dry-run did not mention libdnf5-plugin-actions"; rc=1
fi
if ! grep -q "Skipping grub-btrfs" /tmp/lw-snap-dry.txt; then
  echo "snapshots dry-run did not skip grub-btrfs"; rc=1
fi
echo "== snapshots refused on non-Btrfs root"
set +e
( unset LIBERALIS_WELCOME_ROOT_FSTYPE; "$SRC/src/liberalis-welcome-helper" --dry-run install snapshots >/tmp/lw-snap-ext4.txt 2>&1 )
srej=$?
set -e
if [ "$srej" -ne 3 ] || ! grep -q "not-btrfs" /tmp/lw-snap-ext4.txt; then
  echo "expected exit 3 not-btrfs without override, got $srej"; rc=1
else
  echo "non-Btrfs refusal OK"
fi
export LIBERALIS_WELCOME_ROOT_FSTYPE=btrfs
set +e
"$SRC/src/liberalis-welcome-helper" --dry-run install evildnf >/tmp/lw-rej.txt 2>&1
rej=$?
set -e
if [ "$rej" -ne 4 ]; then echo "expected exit 4 for evildnf, got $rej"; rc=1; fi
set +e
"$SRC/src/liberalis-welcome-helper" --dry-run install 'asusctl;rm -rf /' >/tmp/lw-rej2.txt 2>&1
rej=$?
set -e
if [ "$rej" -ne 4 ]; then echo "expected exit 4 for injection, got $rej"; rc=1; fi
echo "rejections OK"

echo "== helper dry-run (power profile manager)"
if ! LIBERALIS_WELCOME_ASUSCTL_INSTALLED=0 "$SRC/src/liberalis-welcome-helper" --dry-run install power-asusctl >/tmp/lw-pw-asus.txt 2>&1; then
  echo "power-asusctl dry-run failed"; rc=1
fi
for want in "adding the asusctl add-on" "Would install packages: asusctl asusctl-rog-gui" \
            "systemctl enable --now tuned.service" "systemctl mask tuned-ppd.service" \
            "systemctl mask power-profiles-daemon.service" "ChangePlatformProfileOnAc b true" \
            "RESULT_OK power:asusctl"; do
  grep -qF "$want" /tmp/lw-pw-asus.txt || { echo "power-asusctl dry-run missing: $want"; rc=1; }
done
# Mask must come after asusctl is installed (Terra step first).
if [ "$(grep -n 'Would install packages: asusctl' /tmp/lw-pw-asus.txt | cut -d: -f1)" -gt \
     "$(grep -n 'systemctl mask tuned-ppd.service' /tmp/lw-pw-asus.txt | cut -d: -f1)" ]; then
  echo "power-asusctl masks tuned before installing asusctl"; rc=1
fi
# V1.2 hybrid: tuned.service runs the Liberalis device profiles, never masked.
if grep -qF "systemctl mask tuned.service" /tmp/lw-pw-asus.txt; then echo "power-asusctl masks tuned.service (V1.2 hybrid keeps it)"; rc=1; fi
if ! LIBERALIS_WELCOME_ASUSCTL_INSTALLED=1 "$SRC/src/liberalis-welcome-helper" --dry-run install power-asusctl >/tmp/lw-pw-asus2.txt 2>&1 \
   || grep -q "Terra packages" /tmp/lw-pw-asus2.txt; then
  echo "power-asusctl with asusctl installed should not touch Terra"; rc=1
fi
if ! LIBERALIS_WELCOME_ASUSCTL_INSTALLED=1 "$SRC/src/liberalis-welcome-helper" --dry-run install power-tuned-ppd >/tmp/lw-pw-tuned.txt 2>&1; then
  echo "power-tuned-ppd dry-run failed"; rc=1
fi
for want in "systemctl unmask tuned.service tuned-ppd.service power-profiles-daemon.service" \
            "systemctl enable --now tuned.service tuned-ppd.service" \
            "ChangePlatformProfileOnAc b false" "PlatformProfileLinkedEpp b false" \
            "RESULT_OK power:tuned-ppd"; do
  grep -qF "$want" /tmp/lw-pw-tuned.txt || { echo "power-tuned-ppd dry-run missing: $want"; rc=1; }
done
if grep -q "Terra" /tmp/lw-pw-tuned.txt; then echo "power-tuned-ppd should not enable Terra"; rc=1; fi
set +e
"$SRC/src/liberalis-welcome-helper" --dry-run install power-asusctl power-tuned-ppd >/tmp/lw-pw-both.txt 2>&1
prej=$?
set -e
if [ "$prej" -ne 4 ]; then echo "expected exit 4 for both power IDs, got $prej"; rc=1; else echo "power IDs mutually exclusive OK"; fi
tail -n 3 /tmp/lw-pw-asus.txt /tmp/lw-pw-tuned.txt

echo "== helper dry-run (Steam, codecs, NVIDIA power)"
"$SRC/src/liberalis-welcome-helper" --dry-run install steam >/tmp/lw-steam.txt 2>&1 || { echo "steam dry-run failed"; rc=1; }
for want in "rpmfusion-nonfree-release" "Would: dnf install --from-repo=rpmfusion-nonfree,rpmfusion-nonfree-updates steam" "RESULT_OK package:steam"; do
  grep -qF "$want" /tmp/lw-steam.txt || { echo "steam dry-run missing: $want"; rc=1; }
done
if grep -q "terra" /tmp/lw-steam.txt; then echo "steam must not enable Terra"; rc=1; fi
"$SRC/src/liberalis-welcome-helper" --dry-run install multimedia >/tmp/lw-mm.txt 2>&1 || { echo "multimedia dry-run failed"; rc=1; }
grep -qF "fedora-cisco-openh264" /tmp/lw-mm.txt || { echo "multimedia dry-run missing openh264"; rc=1; }
grep -qF "xorg-x11-drv-nvidia-power" /tmp/lw-nv-nvidia-current.txt || { echo "nvidia dry-run missing -power"; rc=1; }
grep -qF "xorg-x11-drv-nvidia-580xx-power" /tmp/lw-nv-nvidia-580xx.txt || { echo "580xx dry-run missing -power"; rc=1; }
LIBERALIS_WELCOME_HAS_BATTERY=0 "$SRC/src/liberalis-welcome-helper" --dry-run install nvidia >/tmp/lw-nv-desk.txt 2>&1 || true
grep -qF "Would disable nvidia-powerd.service" /tmp/lw-nv-desk.txt || { echo "nvidia-powerd not disabled without battery"; rc=1; }
LIBERALIS_WELCOME_HAS_BATTERY=1 "$SRC/src/liberalis-welcome-helper" --dry-run install nvidia >/tmp/lw-nv-lap.txt 2>&1 || true
grep -qF "Would keep nvidia-powerd.service" /tmp/lw-nv-lap.txt || { echo "nvidia-powerd not kept on laptop"; rc=1; }
grep -qF "asus-shutdown.service" <("$SRC/src/liberalis-welcome-helper" --dry-run install asusctl 2>&1) || { echo "asusctl dry-run missing asus-shutdown"; rc=1; }

echo "== steamos-manager only enabled on supported handhelds"
SMDIR=$(mktemp -d)
cat > "$SMDIR/rog-ally-series.toml" <<'TOML'
[[device]]
dmi.sys_vendor = "ASUSTeK COMPUTER INC."
dmi.board_name = "RC71L"
device = "rog_ally"
variant = "RC71L"
friendly_name = "ROG Ally"
TOML
LIBERALIS_WELCOME_STEAMOS_DEVICES_DIR="$SMDIR" LIBERALIS_WELCOME_SYS_VENDOR=QEMU LIBERALIS_WELCOME_BOARD_NAME="" LIBERALIS_WELCOME_PRODUCT_NAME="Standard PC (Q35 + ICH9, 2009)" \
  "$SRC/src/liberalis-welcome-helper" --dry-run install tdp-control >/tmp/lw-tdp-vm.txt 2>&1 || { echo "tdp-control VM dry-run failed"; rc=1; }
if grep -qF "Would enable steamos-manager.service" /tmp/lw-tdp-vm.txt || ! grep -qF "not in steamos-manager's supported list" /tmp/lw-tdp-vm.txt; then
  echo "steamos-manager.service would be enabled in a VM"; rc=1
else
  echo "VM: steamos-manager.service left disabled OK"
fi
LIBERALIS_WELCOME_STEAMOS_DEVICES_DIR="$SMDIR" LIBERALIS_WELCOME_SYS_VENDOR="ASUSTeK COMPUTER INC." LIBERALIS_WELCOME_BOARD_NAME=RC71L LIBERALIS_WELCOME_PRODUCT_NAME="ROG Ally RC71L" \
  "$SRC/src/liberalis-welcome-helper" --dry-run install tdp-control >/tmp/lw-tdp-ally.txt 2>&1 || { echo "tdp-control Ally dry-run failed"; rc=1; }
grep -qF "Would enable steamos-manager.service" /tmp/lw-tdp-ally.txt || { echo "ROG Ally: steamos-manager.service not enabled"; rc=1; }
rm -rf "$SMDIR"

echo "== Terra override (prefer RPM Fusion) + Flatpak remotes unit"
TOV="$SRC/../branding/rootfs/usr/share/dnf5/repos.override.d/80-liberalis-terra.repo"
grep -qx '\[terra\]' "$TOV" || { echo "terra override: no [terra] section"; rc=1; }
grep -q '^excludepkgs=.*\bsteam\b' "$TOV" || { echo "terra override: steam not excluded"; rc=1; }
for keep in asusctl asusctl-rog-gui cardwire ScopeBuddy xonedo plasma-applet-tdp-control steamos-manager akmod-ryzen_smu ryzen_smu; do
  if sed -n 's/^excludepkgs=//p' "$TOV" | tr ',' '\n' | grep -qx -- "$keep"; then echo "terra override excludes $keep"; rc=1; fi
done
FOFF="$SRC/../branding/rootfs/usr/lib/systemd/system/liberalis-flatpak-fedora-off.service"
grep -q -- '--disable "\$\$r"' "$FOFF" || { echo "flatpak fedora-off unit: missing remote-modify --disable"; rc=1; }
grep -q 'liberalis-flatpak-fedora-off.service' "$SRC/../liberalis-v1.ks" || { echo "flatpak fedora-off unit not enabled in the kickstart"; rc=1; }

echo "== helper dry-run (CPU undervolt)"
export LIBERALIS_WELCOME_COPR_RYZENADJ_KEY="$SRC/data/RPM-GPG-KEY-copr-shdwchn10-ryzenadj"
export LIBERALIS_WELCOME_UNDERVOLT_CLI="$SRC/src/liberalis-undervolt"
export LIBERALIS_UNDERVOLT_GENERATIONS="$SRC/data/undervolt-generations.tsv"
LIBERALIS_WELCOME_CPU=26:36 "$SRC/src/liberalis-welcome-helper" --dry-run install undervolt-10 >/tmp/lw-uv.txt 2>&1 || { echo "undervolt-10 dry-run failed"; rc=1; }
for want in "includepkgs=ryzenadj" "akmod-ryzen_smu ryzen_smu ryzenadj" "mokutil --import" "liberalis-undervolt set -10" "RESULT_OK undervolt:-10" "terra-release"; do
  grep -qF -- "$want" /tmp/lw-uv.txt || { echo "undervolt dry-run missing: $want"; rc=1; }
done
set +e
LIBERALIS_WELCOME_CPU=23:96 "$SRC/src/liberalis-welcome-helper" --dry-run install undervolt-5 >/tmp/lw-uv-bad.txt 2>&1; uvbad=$?
LIBERALIS_WELCOME_CPU=25:97 LIBERALIS_WELCOME_HAS_BATTERY=0 "$SRC/src/liberalis-welcome-helper" --dry-run install undervolt-5 >/tmp/lw-uv-desk.txt 2>&1; uvdesk=$?
LIBERALIS_WELCOME_CPU=25:116 "$SRC/src/liberalis-welcome-helper" --dry-run install undervolt-5 >/tmp/lw-uv-phx.txt 2>&1; uvphx=$?
LIBERALIS_WELCOME_CPU=26:36 "$SRC/src/liberalis-welcome-helper" --dry-run install undervolt-5 undervolt-10 >/tmp/lw-uv-two.txt 2>&1; uvtwo=$?
set -e
grep -q "unsupported-cpu" /tmp/lw-uv-bad.txt && [ "$uvbad" -eq 3 ] || { echo "undervolt on unsupported CPU (Renoir) not refused ($uvbad)"; rc=1; }
grep -q "unsupported-cpu" /tmp/lw-uv-desk.txt && [ "$uvdesk" -eq 3 ] || { echo "Dragon Range ID without battery (desktop Raphael) not refused ($uvdesk)"; rc=1; }
[ "$uvphx" -eq 0 ] && grep -qF "Phoenix (Ryzen 7040) (untested, may not work on your CPU)" /tmp/lw-uv-phx.txt || { echo "Phoenix not accepted as untested ($uvphx)"; rc=1; }
grep -qF "Strix Point (Ryzen AI 300) (tested)" /tmp/lw-uv.txt || { echo "Strix Point not labelled tested"; rc=1; }
[ "$uvtwo" -eq 4 ] || { echo "two undervolt IDs not rejected ($uvtwo)"; rc=1; }
"$SRC/src/liberalis-welcome-helper" --dry-run install undervolt-reset >/tmp/lw-uv-reset.txt 2>&1 || { echo "undervolt-reset dry-run failed"; rc=1; }
if grep -qiE "terra|copr|Checking network" /tmp/lw-uv-reset.txt; then echo "undervolt-reset must not need network/Terra/COPR"; rc=1; fi
grep -qF "liberalis-undervolt reset" /tmp/lw-uv-reset.txt || { echo "undervolt-reset dry-run missing reset"; rc=1; }
unset LIBERALIS_WELCOME_COPR_RYZENADJ_KEY

echo "== liberalis-undervolt CLI (fake ryzenadj, boot-failure safety)"
# Written to a separate script: `set -e` is ignored inside ( ... ) || ...,
# so failures in a subshell block like that would not be caught.
cat > /tmp/lw-cli-test.sh <<'CLITEST'
  set -e
  nok() { if "$@"; then echo "unexpected success: $*"; exit 1; fi; }
  T=$(mktemp -d)
  cat > "$T/ryzenadj" <<FAKE
#!/bin/bash
echo "\$*" >> "$T/calls"
[ -e "$T/fail" ] && { echo "set_coall is rejected by SMU"; exit 1; }
case "\$1" in
  -i) printf 'CPU Family: Strix Point\nSMU BIOS Interface Version: 25\nVersion: v0.18.0 \nPM Table Version: 5d0008\n' ;;
  *) echo "Successfully set coall to \$((\${1#--set-coall=}))" ;;
esac
FAKE
  chmod +x "$T/ryzenadj"
  export LIBERALIS_UNDERVOLT_ALLOW_NONROOT=1 LIBERALIS_UNDERVOLT_NO_SYSTEMD=1 \
         LIBERALIS_UNDERVOLT_CONF="$T/undervolt.conf" LIBERALIS_UNDERVOLT_STATE_DIR="$T/state" \
         LIBERALIS_UNDERVOLT_RUN_STATE="$T/run.state" LIBERALIS_UNDERVOLT_RYZENADJ="$T/ryzenadj" \
         LIBERALIS_UNDERVOLT_CPU=26:36 LIBERALIS_UNDERVOLT_BOOT_ID=boot1 \
         LIBERALIS_UNDERVOLT_MENU_SRC="$SRC/data/liberalis-undervolt.desktop" LIBERALIS_UNDERVOLT_MENU_DEST="$T/apps/liberalis-undervolt.desktop"
  U="$SRC/src/liberalis-undervolt"
  # generation table: every listed row detected, tested only on Strix Point
  "$U" detect | grep -qP '^strixpoint\tStrix Point \(Ryzen AI 300\)\ttested\tpm-table$'
  for fm in 25:80 25:64 25:68 25:116 25:117 26:96 26:112; do
    LIBERALIS_UNDERVOLT_CPU=$fm "$U" detect | grep -q 'untested, may not work on your CPU'
  done
  for fm in 25:97 26:68; do
    LIBERALIS_UNDERVOLT_CPU=$fm LIBERALIS_UNDERVOLT_HAS_BATTERY=1 "$U" detect | grep -q 'untested'
    nok env LIBERALIS_UNDERVOLT_CPU=$fm LIBERALIS_UNDERVOLT_HAS_BATTERY=0 "$U" detect >/dev/null
  done
  for fm in 23:96 23:104 23:144 25:120 26:32 25:33 other; do
    nok env LIBERALIS_UNDERVOLT_CPU=$fm "$U" detect >/dev/null
  done
  "$U" status | grep -q '^Generation:     Strix Point (Ryzen AI 300) (tested)'
  "$U" status | grep -q '^Active now:     no, stock'
  "$U" status --machine | grep -qx 'active=stock'
  [ "$("$U" encode -5)" = 0xFFFFB ] && [ "$("$U" encode -10)" = 0xFFFF6 ] && [ "$("$U" encode -15)" = 0xFFFF1 ]
  "$U" set -10 >/dev/null; grep -q '^applied -10 (0xFFFF6)' "$T/run.state"
  tail -n1 "$T/calls" | grep -qx -- '--set-coall=0xFFFF6'
  [ -e "$T/apps/liberalis-undervolt.desktop" ]                                           # menu entry installed
  "$U" status | grep -q '^Active now:     YES: the SMU accepted --set-coall=0xFFFF6'
  "$U" status | grep -q '^Boot safety:    armed'
  "$U" status --machine | grep -qx 'last_rc=0'
  "$U" verify | grep -q '^CO read-back:   not possible'
  "$U" verify | grep -q '^PM table:       readable'
  "$U" verify >/dev/null
  # a different boot id with no new write: not active (stale record)
  LIBERALIS_UNDERVOLT_BOOT_ID=boot2 "$U" status --machine | grep -qx 'active=no'
  "$U" mark-clean; "$U" apply --boot >/dev/null; grep -q '^applied' "$T/run.state"     # clean boot: applies
  "$U" apply --boot >/dev/null; grep -q 'skipped: previous boot' "$T/run.state"       # crash: skip once
  "$U" status | grep -q '^Boot safety:    ENGAGED'
  "$U" status --machine | grep -qx 'active=no'
  set +e; "$U" verify >/dev/null; vrc=$?; set -e; [ "$vrc" -eq 1 ]                     # configured but not active
  "$U" apply --boot >/dev/null; grep -q '^applied' "$T/run.state"                      # next boot: applies again
  "$U" apply --boot >/dev/null; grep -q 'suspended' "$T/run.state"                     # 2nd crash in a row: suspended
  "$U" apply --boot >/dev/null; grep -q 'suspended' "$T/run.state"
  "$U" status --machine | grep -qx 'safety=suspended'
  : > "$T/fail"; "$U" mark-clean; "$U" set -15 >/dev/null; grep -q '^failed -15' "$T/run.state"   # SMU rejects
  "$U" status --machine | grep -qx 'last_rc=1'; "$U" status | grep -q '^Active now:     NO: ryzenadj failed (exit 1)'
  rm -f "$T/fail"
  "$U" set -5 >/dev/null; grep -q '^applied -5 (0xFFFFB)' "$T/run.state"               # set clears suspension
  "$U" apply --resume >/dev/null; tail -n1 "$T/calls" | grep -qx -- '--set-coall=0xFFFFB'
  "$U" reset >/dev/null; [ ! -e "$T/undervolt.conf" ]; tail -n1 "$T/calls" | grep -qx -- '--set-coall=0'
  [ -e "$T/apps/liberalis-undervolt.desktop" ]                                           # still a supported CPU
  LIBERALIS_UNDERVOLT_CPU=23:96 "$U" menu-sync; [ ! -e "$T/apps/liberalis-undervolt.desktop" ]   # unsupported: hidden
  "$U" apply --boot >/dev/null; grep -q '^stock' "$T/run.state"
  nok "$U" set -7 >/dev/null 2>&1
  nok env LIBERALIS_UNDERVOLT_CPU=23:96 "$U" set -5 >/dev/null 2>&1
  LIBERALIS_UNDERVOLT_CPU=25:117 "$U" set -5 2>&1 | grep -q 'untested'                   # Hawk Point: allowed, warned
  "$U" reset >/dev/null
  rm -rf "$T"
  echo "liberalis-undervolt CLI OK"
CLITEST
SRC="$SRC" LIBERALIS_UNDERVOLT_GENERATIONS="$SRC/data/undervolt-generations.tsv" bash /tmp/lw-cli-test.sh || { echo "liberalis-undervolt CLI tests failed"; rc=1; }

echo "== V1.1 helper tests (Terra per option, logs, browsers, hostname, dGPU, OGC gate, kernel CLI)"
cat > /tmp/lw-v11-test.sh <<'V11'
#!/bin/bash
set -uo pipefail
H="$SRC/src/liberalis-welcome-helper"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
T=$(mktemp -d)
export LIBERALIS_WELCOME_LOG_DIR="$T/logs"
export LIBERALIS_WELCOME_BROWSER_KEY_DIR="$SRC/data/browser-keys"

# 1. Terra: each option is its own transaction; a Cardwire failure does not
#    stop asusctl or xonedo (the V1 bug), and Cardwire swaps switcheroo-control.
LIBERALIS_WELCOME_FAKE_FAIL_PKGS="cardwire" "$H" --dry-run install asusctl cardwire xonedo >"$T/terra.txt" 2>&1; r=$?
[ "$r" -eq 3 ] && ok "cardwire failure -> exit 3 (partial)" || bad "cardwire failure exit $r"
grep -q "RESULT_OK package:asusctl " "$T/terra.txt" && grep -q "RESULT_OK package:xonedo" "$T/terra.txt" \
  && ok "asusctl and xonedo still installed when cardwire fails" || bad "other Terra options sank with cardwire"
grep -q "RESULT_FAIL package:cardwire-gui (skipped" "$T/terra.txt" && ok "cardwire-gui skipped, not claimed" || bad "cardwire-gui reporting"
[ "$(grep -c 'Would install packages\|dnf swap' "$T/terra.txt")" -ge 3 ] && ok "separate dnf transactions per option" || bad "transactions not split"
"$H" --dry-run install cardwire >"$T/cw.txt" 2>&1
grep -q "Would: dnf swap switcheroo-control cardwire" "$T/cw.txt" && grep -q "Would install packages: cardwire-gui" "$T/cw.txt" \
  && grep -q "Would enable cardwired.service" "$T/cw.txt" && ok "cardwire: swap + cardwire-gui + cardwired" || bad "cardwire plan"
LIBERALIS_WELCOME_FAKE_INSTALLED="" "$H" --dry-run install cardwire >"$T/cw2.txt" 2>&1
grep -q "Would install packages: cardwire$" "$T/cw2.txt" && ! grep -q "dnf swap" "$T/cw2.txt" \
  && ok "cardwire without switcheroo-control: plain install" || bad "cardwire no-switcheroo plan"
"$H" --dry-run install asusctl >"$T/asus.txt" 2>&1
grep -q "Would start asusd.service (static unit" "$T/asus.txt" && grep -q "Would enable asus-shutdown.service" "$T/asus.txt" \
  && ok "asusd treated as static (started, not enabled); asus-shutdown enabled" || bad "asusd/asus-shutdown handling"

# 2. Log file.
ls "$T"/logs/install-*.log >/dev/null 2>&1 && ok "log file written" || bad "no log file"
f=$(ls -t "$T"/logs/install-*.log | head -n 1)
head -n 1 "$T/asus.txt" | grep -q "^LOGFILE $T/logs/install-" && ok "LOGFILE line first" || bad "LOGFILE line"
grep -q "RESULT_OK package:asusctl" "$f" && ok "log file has the full output" || bad "log file content"
[ "$(stat -c %a "$f")" = 644 ] && ok "log file mode 0644" || bad "log mode $(stat -c %a "$f")"

# 3. Aura magenta (asusctl 6.5.0 syntax) and auto-adding asusctl.
LIBERALIS_WELCOME_ASUSCTL_INSTALLED=0 "$H" --dry-run install aura-magenta >"$T/aura.txt" 2>&1
grep -q "asusctl aura effect static -c bd0067" "$T/aura.txt" && ok "aura: asusctl aura effect static -c bd0067" || bad "aura syntax"
grep -q "adding the asusctl add-on" "$T/aura.txt" && ok "aura adds asusctl" || bad "aura did not add asusctl"

# 4. Browsers: every one plans from its documented source; pinned keys match.
all="browser-firefox browser-chrome browser-edge browser-vivaldi browser-opera browser-chromium browser-falkon browser-brave browser-librewolf browser-mullvad browser-tor browser-waterfox browser-zen browser-floorp browser-ungoogled"
# shellcheck disable=SC2086
"$H" --dry-run install $all >"$T/br.txt" 2>&1; r=$?
[ "$r" -eq 0 ] && ok "all 15 browsers plan cleanly" || bad "browsers exit $r"
[ "$(grep -c '^RESULT_OK browser:' "$T/br.txt")" -eq 15 ] && ok "15 RESULT_OK browser lines" || bad "browser results"
for want in "google-chrome.repo" "microsoft-edge.repo" "vivaldi.repo" "opera.repo" "brave-browser.repo" "mullvad.repo" \
            "flathub net.waterfox.waterfox" "flathub io.gitlab.librewolf-community" "flathub app.zen_browser.zen" \
            "flathub one.ablaze.floorp" "flathub io.github.ungoogled_software.ungoogled_chromium" \
            "packages: chromium" "packages: falkon" "packages: torbrowser-launcher"; do
  grep -q "$want" "$T/br.txt" && ok "browser source: $want" || bad "browser source missing: $want"
done
grep -q "key fingerprint" "$T/br.txt" && bad "a browser key fingerprint mismatched" || ok "browser key fingerprints match"
"$H" --dry-run install remove-firefox >/dev/null 2>&1; r=$?
[ "$r" -eq 4 ] && ok "remove-firefox alone refused" || bad "remove-firefox alone exit $r"
"$H" --dry-run install browser-firefox browser-zen remove-firefox >/dev/null 2>&1; r=$?
[ "$r" -eq 4 ] && ok "remove-firefox + browser-firefox refused" || bad "remove-firefox+firefox exit $r"
LIBERALIS_WELCOME_FAKE_FAIL_PKGS=app.zen_browser.zen "$H" --dry-run install browser-zen remove-firefox >"$T/rf.txt" 2>&1
grep -q "RESULT_FAIL removed:firefox (kept)" "$T/rf.txt" && ok "Firefox kept when the other browser failed" || bad "firefox removed after failure"
"$H" --dry-run install browser-brave remove-firefox >"$T/rf2.txt" 2>&1
grep -q "RESULT_OK removed:firefox" "$T/rf2.txt" && ok "Firefox removed after Brave installs" || bad "remove-firefox success path"

# 5. LibreOffice opt-in.
"$H" --dry-run install libreoffice >"$T/lo.txt" 2>&1
grep -q "@libreoffice libreoffice-draw libreoffice-math" "$T/lo.txt" && ok "libreoffice group + draw + math" || bad "libreoffice plan"

# 6. Hostname validation.
"$H" --dry-run set-hostname zephyrus-g14 >"$T/hn.txt" 2>&1; r=$?
[ "$r" -eq 0 ] && grep -q "hostnamectl set-hostname zephyrus-g14" "$T/hn.txt" && ok "hostname ok" || bad "hostname ok case"
for badname in "G14" "-x" "x-" "a;b" "a b" "$(printf 'a%.0s' $(seq 64))" ""; do
  "$H" --dry-run set-hostname "$badname" >/dev/null 2>&1; r=$?
  [ "$r" -eq 4 ] && ok "hostname rejected: '${badname:0:12}'" || bad "hostname accepted: '$badname' ($r)"
done
"$H" --dry-run set-hostname a b >/dev/null 2>&1; r=$?
[ "$r" -eq 4 ] && ok "set-hostname with two args refused" || bad "two-arg hostname"

# 7. dGPU detection + wake against a fake sysfs.
F="$T/sys1"; A="$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable"
mkdir -p "$A"; echo 1 > "$A/current_value"
LIBERALIS_WELCOME_SYSFS_ROOT="$F" "$H" dgpu-status | grep -q "dgpu-firmware=disabled" && ok "asus-armoury dgpu_disable=1 detected" || bad "dgpu detect armoury"
LIBERALIS_WELCOME_SYSFS_ROOT="$F" LIBERALIS_WELCOME_DGPU_SETTLE=0 "$H" wake-dgpu >"$T/wake.txt" 2>&1; r=$?
[ "$r" -eq 0 ] && [ "$(cat "$A/current_value")" = 0 ] && [ "$(cat "$F/sys/bus/pci/rescan")" = 1 ] \
  && ok "wake-dgpu wrote 0 and rescanned PCI" || bad "wake-dgpu ($r)"
F2="$T/sys2"; mkdir -p "$F2/sys/devices/platform/asus-nb-wmi"; echo 1 > "$F2/sys/devices/platform/asus-nb-wmi/dgpu_disable"
LIBERALIS_WELCOME_SYSFS_ROOT="$F2" "$H" dgpu-status | grep -q "dgpu-firmware=disabled" && ok "legacy asus-nb-wmi path detected" || bad "legacy dgpu path"
LIBERALIS_WELCOME_SYSFS_ROOT="$T/none" "$H" dgpu-status | grep -q "dgpu-firmware=unsupported" && ok "no switch -> unsupported" || bad "dgpu unsupported"

# 8. Upgrade / verify / boot-previous plans; unknown actions refused.
"$H" --dry-run upgrade | grep -q "dnf upgrade --refresh" && ok "upgrade plan" || bad "upgrade plan"
"$H" --dry-run verify-undervolt | grep -q "liberalis-undervolt verify" && ok "verify-undervolt plan" || bad "verify plan"
"$H" --dry-run boot-previous-kernel | grep -q "boot-previous --once" && ok "boot-previous plan" || bad "boot-previous plan"
"$H" --dry-run upgrade --something >/dev/null 2>&1; r=$?; [ "$r" -eq 4 ] && ok "upgrade with args refused" || bad "upgrade args ($r)"
"$H" --dry-run rm-rf >/dev/null 2>&1; r=$?; [ "$r" -eq 4 ] && ok "unknown action refused" || bad "unknown action ($r)"

# 9. OGC kernel: locked by default; refuses with Secure Boot; plan pins digests.
"$H" --dry-run install ogc-kernel >"$T/ogc1.txt" 2>&1
grep -q "RESULT_FAIL ogc-kernel (locked)" "$T/ogc1.txt" && ok "OGC locked by default" || bad "OGC gate"
touch "$T/gate"
LIBERALIS_WELCOME_OGC_GATE="$T/gate" LIBERALIS_WELCOME_SECURE_BOOT=enabled "$H" --dry-run install ogc-kernel >"$T/ogc2.txt" 2>&1
grep -q "needs Secure Boot off" "$T/ogc2.txt" && ok "OGC refused with Secure Boot on" || bad "OGC SB check"
LIBERALIS_WELCOME_OGC_GATE="$T/gate" LIBERALIS_WELCOME_SECURE_BOOT=disabled "$H" --dry-run install ogc-kernel >"$T/ogc3.txt" 2>&1
[ "$(grep -c 'Would download kernel' "$T/ogc3.txt")" -eq 5 ] && ! grep -q "kernel-headers\|kernel-tools\|perf" "$T/ogc3.txt" \
  && grep -q "reset the default kernel to the stock one" "$T/ogc3.txt" && ok "OGC plan: 5 pinned RPMs, no headers/tools, stock stays default" || bad "OGC plan"

# 10. liberalis-kernel: previous-kernel logic (never picks OGC).
K="$SRC/src/liberalis-kernel"
out=$(LIBERALIS_KERNEL_LIST="7.3.3-300.fc45.x86_64 7.2.9-200.fc45.x86_64 7.3.4-ogc5.1.fc45.x86_64" \
      LIBERALIS_KERNEL_RUNNING=7.3.3-300.fc45.x86_64 LIBERALIS_KERNEL_DEFAULT=7.3.3-300.fc45.x86_64 \
      LIBERALIS_KERNEL_DRY_RUN=1 "$K" boot-previous --once)
echo "$out" | grep -q "previous=7.2.9-200.fc45.x86_64" && echo "$out" | grep -q grub2-reboot && ok "boot-previous --once -> 7.2.9 via grub2-reboot" || bad "boot-previous: $out"
out=$(LIBERALIS_KERNEL_LIST="7.3.4-ogc5.1.fc45.x86_64 7.3.3-300.fc45.x86_64 7.2.9-200.fc45.x86_64" \
      LIBERALIS_KERNEL_RUNNING=7.3.4-ogc5.1.fc45.x86_64 LIBERALIS_KERNEL_DRY_RUN=1 "$K" restore-default)
echo "$out" | grep -q "vmlinuz-7.3.3-300.fc45.x86_64" && ok "restore-default picks newest stock, not OGC" || bad "restore-default: $out"
LIBERALIS_KERNEL_LIST="7.3.3-300.fc45.x86_64" LIBERALIS_KERNEL_RUNNING=7.3.3-300.fc45.x86_64 LIBERALIS_KERNEL_DRY_RUN=1 "$K" boot-previous >/dev/null 2>&1; r=$?
[ "$r" -ne 0 ] && ok "single kernel: boot-previous refuses" || bad "single kernel boot-previous"

rm -rf "$T"
exit $fail
V11
SRC="$SRC" LIBERALIS_WELCOME_UNDERVOLT_CLI="$SRC/src/liberalis-undervolt" bash /tmp/lw-v11-test.sh || { echo "V1.1 helper tests failed"; rc=1; }

echo "== in-place upgrade script (fake root: dry run, apply, idempotent, undervolt untouched)"
UR=$(mktemp -d); mkdir -p "$UR/etc/default" "$UR/etc/liberalis" "$UR/boot/grub2"
printf 'ID=liberalis\n' > "$UR/etc/os-release"; echo CO_OFFSET=-10 > "$UR/etc/liberalis/undervolt.conf"
printf 'GRUB_TIMEOUT="0"\n' > "$UR/etc/default/grub"; printf 'menu_auto_hide=1\n' > "$UR/boot/grub2/grubenv"
LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.1.sh" --dry-run >/tmp/lw-up0.txt 2>&1 || rc=1
[ ! -e "$UR/usr/bin/liberalis-welcome" ] || { echo "dry run wrote files"; rc=1; }
LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.1.sh" >/tmp/lw-up1.txt 2>&1 || rc=1
LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.1.sh" >/tmp/lw-up2.txt 2>&1 || rc=1
grep -q "Summary: 0 new, 0 updated" /tmp/lw-up2.txt || { echo "upgrade script not idempotent"; rc=1; }
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" || { echo "upgrade touched undervolt.conf"; rc=1; }
grep -q 'GRUB_TIMEOUT_STYLE="menu"' "$UR/etc/default/grub" && ! grep -q menu_auto_hide "$UR/boot/grub2/grubenv" || { echo "GRUB menu not made visible"; rc=1; }
ls "$UR"/var/backups/liberalis-upgrade-1.1/*/etc/default/grub >/dev/null 2>&1 || { echo "no backup of /etc/default/grub"; rc=1; }
[ -x "$UR/usr/bin/liberalis-kernel" ] && [ -f "$UR/usr/share/dnf5/libdnf.conf.d/30-liberalis-installonly.conf" ] || { echo "upgrade missed files"; rc=1; }
[ ! -e "$UR/etc/dnf/repos.override.d/80-liberalis-kernel-staggering.repo" ] || { echo "staggering enabled by upgrade!"; rc=1; }
grep "Summary" /tmp/lw-up1.txt /tmp/lw-up2.txt
rm -rf "$UR"

echo "== V1.2 battery update (scripts/test-v1.2.sh)"
bash "$ROOT/scripts/test-v1.2.sh" >/tmp/lw-v12.txt 2>&1 || { cat /tmp/lw-v12.txt; echo "V1.2 tests failed"; rc=1; }
tail -n 1 /tmp/lw-v12.txt
echo "== V1.2.1 dGPU battery cutoff (scripts/test-v1.2.1.sh)"
bash "$ROOT/scripts/test-v1.2.1.sh" >/tmp/lw-v121.txt 2>&1 || { cat /tmp/lw-v121.txt; echo "V1.2.1 tests failed"; rc=1; }
tail -n 1 /tmp/lw-v121.txt
echo "== V1.2.2 Liberalis Power, Cardwire, Desktop on Radeon only (scripts/test-v1.2.2.sh)"
bash "$ROOT/scripts/test-v1.2.2.sh" >/tmp/lw-v122.txt 2>&1 || { cat /tmp/lw-v122.txt; echo "V1.2.2 tests failed"; rc=1; }
tail -n 1 /tmp/lw-v122.txt
echo "== V1.2.3 live unplug, stuck state, boot defer, flock (scripts/test-v1.2.3.sh)"
bash "$ROOT/scripts/test-v1.2.3.sh" >/tmp/lw-v123.txt 2>&1 || { cat /tmp/lw-v123.txt; echo "V1.2.3 tests failed"; rc=1; }
echo "== V1.2.4 EGL pin, restore rescan, TDP reapply, status (scripts/test-v1.2.4.sh)"
bash "$ROOT/scripts/test-v1.2.4.sh" >/tmp/lw-v124.txt 2>&1 || { cat /tmp/lw-v124.txt; echo "V1.2.4 tests failed"; rc=1; }
echo "== V1.2.5 G14 log fixes (scripts/test-v1.2.5.sh)"
bash "$ROOT/scripts/test-v1.2.5.sh" >/tmp/lw-v125.txt 2>&1 || { cat /tmp/lw-v125.txt; echo "V1.2.5 tests failed"; rc=1; }
echo "== V1.2.6 G14 dGPU power rail (scripts/test-v1.2.6.sh)"
bash "$ROOT/scripts/test-v1.2.6.sh" >/tmp/lw-v126.txt 2>&1 || { cat /tmp/lw-v126.txt; echo "V1.2.6 tests failed"; rc=1; }
tail -n 1 /tmp/lw-v123.txt

echo "== offscreen screenshots"
export QT_QPA_PLATFORM=offscreen
export LIBERALIS_WELCOME_SYS_VENDOR="ASUSTeK COMPUTER INC."
export LIBERALIS_WELCOME_PCI_VENDORS="10de,1002"
export LIBERALIS_WELCOME_ROOT_FSTYPE=btrfs
export LIBERALIS_WELCOME_LOGO_DIR="$ROOT/branding/rootfs/usr/share/liberalis/logos"
export LIBERALIS_WELCOME_CONFIG_HOME=/tmp/liberalis-welcome-test-config
export LIBERALIS_WELCOME_POWER_MANAGER=tuned-ppd
export LIBERALIS_WELCOME_ASUSCTL_INSTALLED=0
export LIBERALIS_WELCOME_CPU=26:36
export LIBERALIS_WELCOME_CPU_NAME="AMD Ryzen AI 9 HX 370 w/ Radeon 890M"
export LIBERALIS_WELCOME_UNDERVOLT_CONF=/tmp/liberalis-welcome-test-undervolt.conf
export LIBERALIS_WELCOME_HOSTNAME=localhost-live
export LIBERALIS_WELCOME_FIREFOX_INSTALLED=1
export LIBERALIS_WELCOME_KERNEL=7.2.4-300.fc45.x86_64
export LIBERALIS_WELCOME_STATE_HOME=/tmp/liberalis-welcome-test-state
export LIBERALIS_WELCOME_BLUETOOTH_BOOT=off
export LIBERALIS_WELCOME_DGPU_CUTOFF=off
unset LIBERALIS_WELCOME_OGC_GATE LIBERALIS_WELCOME_SYSFS_ROOT
rm -f "$LIBERALIS_WELCOME_UNDERVOLT_CONF"
rm -rf "$LIBERALIS_WELCOME_CONFIG_HOME"
SHOTS="$SRC/screenshots"
if ! "$PY" "$SRC/src/liberalis-welcome" --screenshot-dir "$SHOTS"; then
  echo "screenshot run failed"; rc=1
fi
ls -l "$SHOTS"/*.png 2>/dev/null || echo "no screenshots"
if [ ! -f "$SRC/data/checkmark.svg" ] || [ ! -f "$SRC/data/radio-dot.svg" ]; then
  echo "missing checkbox/radio SVG assets"; rc=1
fi
if [ ! -f "$SHOTS/04d-addons-nvidia-branches.png" ]; then
  echo "missing 04d NVIDIA branches screenshot"; rc=1
fi
for shot in 00-update 00b-update-done 02b-basics 02c-basics-browsers 02d-basics-one-browser-default 02e-basics-bluetooth 03b-addons-dgpu-off 04g-addons-aura 04h-addons-ogc-unlocked 04i-addons-liberalis-power 09b-partial-first-error 17-undervolt-after-apply 18-undervolt-verify 04e-power-manager-asusctl 04f-power-manager-tuned-ppd 12-undervolt 13-undervolt-accepted 14-undervolt-done 15-undervolt-untested 16-undervolt-active; do
  if [ ! -f "$SHOTS/$shot.png" ]; then
    echo "missing $shot screenshot"; rc=1
  fi
done

echo "== Liberalis Power screenshots (fake G14 on battery)"
PSHOTS="$SRC/screenshots/power"
PF=$(mktemp -d)
(
  eval "$("$ROOT/scripts/fake-g14.sh" "$PF/g14")"
  mkdir -p "$PF/libexec"
  ln -s "$ROOT/branding/rootfs/usr/libexec/liberalis/liberalis-dgpu-cutoff" "$PF/libexec/"
  ln -s "$ROOT/branding/rootfs/usr/libexec/liberalis/liberalis-desktop-gpu" "$PF/libexec/"
  printf '#!/bin/sh\necho "Liberalis battery TDP: ON (Quiet on battery: 18/25/35 W)"\necho "live limits now (battery): ppt_pl1_spl=18 W, ppt_pl2_sppt=25 W, ppt_pl3_fppt=35 W"\n' >"$PF/libexec/liberalis-asusd-tdp"
  printf '#!/bin/sh\nprintf "supported=yes\\nenabled=yes\\noffset=-10\\napplied=-10\\n"\n' >"$PF/undervolt"
  chmod +x "$PF/libexec/liberalis-asusd-tdp" "$PF/undervolt"
  export LIBERALIS_POWER_LIB="$ROOT/branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh"
  export LIBERALIS_POWER_GUI_LIBEXEC="$PF/libexec" LIBERALIS_POWER_GUI_UNDERVOLT_CLI="$PF/undervolt"
  export LIBERALIS_POWER_GUI_CLI="$ROOT/branding/rootfs/usr/bin/liberalis-power" LIBERALIS_POWER_GUI_PKEXEC=/bin/false
  "$PY" "$SRC/src/liberalis-power-gui" --screenshot-dir "$PSHOTS"
) || { echo "Liberalis Power screenshot run failed"; rc=1; }
rm -rf "$PF"
for shot in p1-status p2-gpu p2b-gpu-lower p3-battery p4-cpu p5-gpu-cutoff-warning p6-desktop-radeon-warning p7-gpu-restored; do
  [ -s "$PSHOTS/$shot.png" ] || { echo "missing Liberalis Power $shot screenshot"; rc=1; }
done
ls "$PSHOTS"/*.png 2>/dev/null | wc -l | xargs -I{} echo "  {} Liberalis Power screenshots in $PSHOTS"

echo "== power manager UI logic"
"$PY" - "$SRC/src/liberalis-welcome" <<'PY' || rc=1
import importlib.machinery, importlib.util, os, sys, types
os.environ["QT_QPA_PLATFORM"] = "offscreen"
loader = importlib.machinery.SourceFileLoader("lw", sys.argv[1])
spec = importlib.util.spec_from_loader("lw", loader)
lw = importlib.util.module_from_spec(spec)
loader.exec_module(lw)
from PySide6.QtWidgets import QApplication
app = QApplication.instance() or QApplication([])
args = types.SimpleNamespace(dry_run=True, screenshot_dir=None, autostart=False, force=False, undervolt=False)
# Power-manager checks below expect nothing pre-ticked: use a non-Btrfs root.
os.environ["LIBERALIS_WELCOME_ROOT_FSTYPE"] = "ext4"

def make(vendor, installed, current):
    os.environ["LIBERALIS_WELCOME_SYS_VENDOR"] = vendor
    os.environ["LIBERALIS_WELCOME_ASUSCTL_INSTALLED"] = installed
    os.environ["LIBERALIS_WELCOME_POWER_MANAGER"] = current
    return lw.WelcomeWindow(args)

fails = []
def check(name, cond):
    print(("ok   " if cond else "FAIL ") + name)
    if not cond:
        fails.append(name)

w = make("LENOVO", "0", "tuned-ppd")
check("non-ASUS: power choice hidden", w.power_card is None and w.selected_ids() == [])
w.show_all.setChecked(True); w._rebuild_cards()
check("non-ASUS + Show all: defaults to tuned-ppd", w.power_card.selected_key() == "tuned-ppd")

w = make("ASUSTeK COMPUTER INC.", "0", "tuned-ppd")
check("ASUS, nothing ticked: asusctl preselected, nothing sent", w.power_card.selected_key() == "asusctl" and w.selected_ids() == [])
check("ASUS, nothing ticked: Apply disabled", not w.apply_btn.isEnabled())
w.cards["asusctl"].set_checked(True)
check("ASUS tools ticked: sends power-asusctl", w.selected_ids() == ["asusctl", "power-asusctl"])
w.cards["asusctl"].set_checked(False)
w.power_card.buttons["tuned-ppd"].click(); w.power_card.buttons["asusctl"].click()
check("clicking asusctl ticks ASUS tools", w.cards["asusctl"].is_checked())

w = make("ASUSTeK COMPUTER INC.", "1", "asusctl")
check("installed + asusctl current: preselects asusctl, no change", w.power_card.selected_key() == "asusctl" and w.selected_ids() == [])
w.power_card.buttons["tuned-ppd"].click()
check("switch back to tuned-ppd: sends only power-tuned-ppd", w.selected_ids() == ["power-tuned-ppd"] and w.apply_btn.isEnabled())

w = make("ASUSTeK COMPUTER INC.", "1", "tuned-ppd")
check("installed + tuned current: preselects tuned-ppd", w.power_card.selected_key() == "tuned-ppd" and w.selected_ids() == [])
w.power_card.buttons["asusctl"].click()
check("switch to asusctl without reinstall", w.selected_ids() == ["power-asusctl"])

# Snapshots pre-ticked on Btrfs (recommended), still untickable.
os.environ["LIBERALIS_WELCOME_ROOT_FSTYPE"] = "btrfs"
w = make("LENOVO", "0", "tuned-ppd")
check("Btrfs: snapshots pre-ticked", w.cards.get("snapshots") is not None and w.cards["snapshots"].is_checked()
      and w.selected_ids() == ["snapshots"])
w.cards["snapshots"].set_checked(False); w._rebuild_cards()
check("unticked snapshots stays unticked after rebuild", not w.cards["snapshots"].is_checked())
os.environ["LIBERALIS_WELCOME_ROOT_FSTYPE"] = "ext4"

# TDP Control only on steamos-manager handhelds.
os.environ.update(LIBERALIS_WELCOME_BOARD_NAME="", LIBERALIS_WELCOME_PRODUCT_NAME="Standard PC (Q35 + ICH9, 2009)")
w = make("QEMU", "0", "tuned-ppd")
check("VM: TDP Control hidden", "tdp-control" not in w.cards)
os.environ.update(LIBERALIS_WELCOME_BOARD_NAME="RC71L", LIBERALIS_WELCOME_PRODUCT_NAME="ROG Ally RC71L")
w = make("ASUSTeK COMPUTER INC.", "0", "tuned-ppd")
check("ROG Ally: TDP Control shown", "tdp-control" in w.cards)
check("Steam card offered", "steam" in w.cards)

# Undervolt page: off by default, needs disclaimer + a choice.
os.environ["LIBERALIS_WELCOME_CPU"] = "26:36"
os.environ["LIBERALIS_WELCOME_UNDERVOLT_CONF"] = "/nonexistent/undervolt.conf"
w = make("ASUSTeK COMPUTER INC.", "0", "tuned-ppd")
check("Strix Point: undervolt button visible", w.undervolt_available())
w._open_undervolt(standalone=False)
check("undervolt: nothing chosen, disclaimer unticked, Apply disabled",
      w._undervolt_selected_id() is None and not w.uv_accept.isChecked() and not w.uv_apply_btn.isEnabled())
w.uv_buttons["undervolt-10"].setChecked(True); w._sync_undervolt()
check("undervolt: choice without disclaimer keeps Apply disabled", not w.uv_apply_btn.isEnabled())
w.uv_accept.setChecked(True)
check("undervolt: disclaimer + choice enables Apply", w.uv_apply_btn.isEnabled())
check("undervolt: Reset disabled when nothing configured", not w.uv_reset_btn.isEnabled())
check("Strix Point: generation shown as tested, no untested warning",
      "Strix Point (Ryzen AI 300)</b> (tested)" in w.uv_cpu.text() and w.uv_untested.isHidden())
check("undervolt page shows live status from the CLI (Active now + boot safety)",
      "Active now: no, CPU at stock" in w.uv_status.text() and "Boot safety" in w.uv_status.text())
check("undervolt never in add-on selection", not any(i.startswith("undervolt") for i in w.selected_ids()))
check("akmod key needed for undervolt-10 only", lw.selected_needs_akmod_key(["undervolt-10"]) and not lw.selected_needs_akmod_key(["undervolt-reset"]))
import tempfile, pathlib
conf = pathlib.Path(tempfile.mkdtemp()) / "undervolt.conf"
conf.write_text("CO_OFFSET=-15\n")
os.environ["LIBERALIS_WELCOME_UNDERVOLT_CONF"] = str(conf)
w._refresh_undervolt()
check("undervolt: Reset enabled when configured", w.uv_reset_btn.isEnabled() and "-15" in w.uv_status.text())
os.environ["LIBERALIS_WELCOME_CPU"] = "25:116"
os.environ["LIBERALIS_WELCOME_UNDERVOLT_CONF"] = "/nonexistent/undervolt.conf"
w = make("LENOVO", "0", "tuned-ppd")
check("Phoenix: undervolt button visible", w.undervolt_available())
w._open_undervolt(standalone=False)
check("Phoenix: untested warning shown, controls enabled",
      not w.uv_untested.isHidden() and "untested, may not work on your CPU" in w.uv_cpu.text()
      and w.uv_accept.isEnabled())
os.environ["LIBERALIS_WELCOME_CPU"] = "25:97"
os.environ["LIBERALIS_WELCOME_HAS_BATTERY"] = "0"
w = make("LENOVO", "0", "tuned-ppd")
check("Dragon Range ID without a battery (desktop Raphael): button hidden", not w.undervolt_available())
os.environ["LIBERALIS_WELCOME_HAS_BATTERY"] = "1"
w = make("LENOVO", "0", "tuned-ppd")
check("Dragon Range laptop: button visible", w.undervolt_available())
del os.environ["LIBERALIS_WELCOME_HAS_BATTERY"]
os.environ["LIBERALIS_WELCOME_CPU"] = "23:96"
w = make("LENOVO", "0", "tuned-ppd")
check("unsupported CPU (Renoir): undervolt button hidden", not w.undervolt_available())
w.show_all.setChecked(True); w._rebuild_cards()
check("unsupported CPU: Show all does not reveal the undervolt", not w.undervolt_available())
os.environ["LIBERALIS_WELCOME_UNDERVOLT_CONF"] = str(conf)
w._rebuild_cards()
check("unsupported CPU but configured: button visible for Reset", w.undervolt_available())
os.environ["LIBERALIS_WELCOME_UNDERVOLT_CONF"] = "/nonexistent/undervolt.conf"
args2 = types.SimpleNamespace(dry_run=True, screenshot_dir=None, autostart=False, force=False, undervolt=True)
w2 = lw.WelcomeWindow(args2)
check("--undervolt opens the undervolt page", w2.stack.currentWidget() is w2.page_undervolt)
check("unsupported CPU: undervolt controls disabled", not w2.uv_accept.isEnabled()
      and "Not available on this CPU" in w2.uv_cpu.text())
sys.exit(1 if fails else 0)
PY

echo "== V1.1 UI logic (log handling, browser picker, hostname, dGPU card, undervolt stays open)"
"$PY" - "$SRC/src/liberalis-welcome" <<'PY' || rc=1
import importlib.machinery, importlib.util, os, sys, types, tempfile, pathlib
os.environ["QT_QPA_PLATFORM"] = "offscreen"
os.environ["LIBERALIS_WELCOME_ROOT_FSTYPE"] = "ext4"
os.environ["LIBERALIS_WELCOME_SYS_VENDOR"] = "ASUSTeK COMPUTER INC."
os.environ["LIBERALIS_WELCOME_ASUSCTL_INSTALLED"] = "0"
os.environ["LIBERALIS_WELCOME_POWER_MANAGER"] = "tuned-ppd"
os.environ["LIBERALIS_WELCOME_HOSTNAME"] = "localhost-live"
os.environ["LIBERALIS_WELCOME_FIREFOX_INSTALLED"] = "1"
os.environ["LIBERALIS_WELCOME_STATE_HOME"] = tempfile.mkdtemp()
os.environ["LIBERALIS_WELCOME_CONFIG_HOME"] = tempfile.mkdtemp()
os.environ.pop("LIBERALIS_WELCOME_OGC_GATE", None)
os.environ["LIBERALIS_WELCOME_BLUETOOTH_BOOT"] = "off"
os.environ["LIBERALIS_WELCOME_DGPU_CUTOFF"] = "off"
loader = importlib.machinery.SourceFileLoader("lw", sys.argv[1])
spec = importlib.util.spec_from_loader("lw", loader)
lw = importlib.util.module_from_spec(spec)
loader.exec_module(lw)
from PySide6.QtWidgets import QApplication
app = QApplication.instance() or QApplication([])
args = types.SimpleNamespace(dry_run=True, screenshot_dir=None, autostart=False, force=False, undervolt=False)
fails = []
def check(name, cond):
    print(("ok   " if cond else "FAIL ") + name)
    if not cond:
        fails.append(name)

# log helpers
check("ANSI + carriage returns cleaned", lw.clean_log_line("\x1b[1mfoo\x1b[0m\r 50%\r100% done") == "100% done")
log = "STATUS a\nRESULT_OK package:x\nError: Transaction failed\nRESULT_FAIL package:y\n"
check("first error = first real error line", lw.first_error(log) == "Error: Transaction failed")
check("no error -> None", lw.first_error("STATUS ok\nRESULT_OK a\n") is None)
w = lw.WelcomeWindow(args)
w._mode = "install"
w.feed_output("STATUS one\nRESULT_OK pack")
check("partial line held back", w._results_ok == [] and w._partial == "RESULT_OK pack")
w.feed_output("age:asusctl\nLOGFILE /var/log/liberalis-welcome/install-1.log\n")
check("partial line joined across reads", w._results_ok == ["package:asusctl"])
check("LOGFILE parsed", w._helper_logfile == "/var/log/liberalis-welcome/install-1.log")
p = lw.save_user_log("install", "hello\n")
check("user log copy saved", p is not None and p.read_text() == "hello\n")

# page order: welcome -> update -> consent -> basics -> addons
check("footer shows V1.2.6", "V1.2.6" in [c.text() for c in w.findChildren(lw.QLabel) if c.objectName() == "footer"][0])

# V1.2: Bluetooth at boot switch (default off, sends an ID only on change)
check("Bluetooth at boot: unticked by default", not w.bt_boot_check.isChecked())
check("Bluetooth at boot: no change -> no ID", w.bluetooth_change_id() is None)
w.bt_boot_check.setChecked(True)
check("Bluetooth at boot: ticked -> bluetooth-boot-on", w.bluetooth_change_id() == "bluetooth-boot-on")
w.bt_boot_check.setChecked(False)
check("Bluetooth at boot: back to off -> no ID", w.bluetooth_change_id() is None)

# V1.2.1: power manager card wording, dGPU battery cutoff switch + warning
labels = " ".join(c["label"] + " " + c["detail"] for c in lw.POWER_MANAGER["choices"])
check("power manager card: no 'Fedora', names the hybrid", "Fedora" not in labels and "hybrid" in labels)
# V1.2.2: performance items moved to Liberalis Power; Welcome links to it.
_fk = tempfile.mkdtemp()
os.makedirs(_fk + "/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable")
open(_fk + "/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value", "w").write("0\n")
os.environ["LIBERALIS_WELCOME_SYSFS_ROOT"] = _fk
os.environ["LIBERALIS_WELCOME_POWER_APP_NOLAUNCH"] = "1"
w.show_all.setChecked(True)
w._rebuild_cards()
check("no dGPU cutoff switch left in Optional add-ons", not hasattr(w, "dgpu_cut_check")
      and not any(i.startswith("dgpu-cutoff") for i in w.selected_ids()))
check("no CPU undervolt button in add-ons", not hasattr(w, "undervolt_btn"))
check("Liberalis Power card + button in add-ons", w.power_app_card_btn.text() == "Open Liberalis Power"
      and w.power_app_btn.text() == "Liberalis Power…")
w.power_app_card_btn.click()
check("Open Liberalis Power launches liberalis-power-gui (dry run passes --dry-run)",
      w.power_app_launches[-1] == ["liberalis-power-gui", "--dry-run"])
w.power_app_btn.click()
check("button row launches it too", len(w.power_app_launches) == 2)
check("helper still accepts the dgpu-cutoff IDs (CLI compatibility)", "dgpu-cutoff-on" in lw.ALLOWED_IDS or "dgpu-cutoff-on" in __import__("catalog").HELPER_IDS)
os.environ.pop("LIBERALIS_WELCOME_SYSFS_ROOT", None)
w.show_all.setChecked(False)
w._rebuild_cards()
check("update page exists, update button primary", w.update_btn.objectName() == "primary")

# hostname
check("hostname prefilled", w.hostname_edit.text() == "localhost-live")
w.hostname_edit.setText("My G14!")
check("hostname normalized", w._hostname_value() == "my-g14" and w.basics_continue.isEnabled())
w.hostname_edit.setText("---")
check("invalid hostname blocks Continue", not w.basics_continue.isEnabled())
w.hostname_edit.setText("localhost-live")
check("unchanged hostname: Continue goes straight on", w.basics_continue.isEnabled())

# browser picker
groups = {lw.browser(b)["group"] for b in w.browser_checks}
check("browser groups: mainstream + privacy", groups == {"mainstream", "privacy"})
check("15 browsers offered", len(w.browser_checks) == 15)
check("installed Firefox not re-offered", not w.browser_checks["browser-firefox"].isEnabled())
check("nothing picked: no browser IDs, remove-Firefox disabled", w.basics_ids() == [] and not w.remove_firefox.isEnabled())
w.browser_checks["browser-brave"].setChecked(True)
check("one picked: remove-Firefox + make-default enabled", w.remove_firefox.isEnabled() and w.default_browser.isEnabled())
w.remove_firefox.setChecked(True)
w.browser_checks["browser-chrome"].setChecked(True)
check("two picked: default disabled, ids ordered", not w.default_browser.isEnabled()
      and w.basics_ids() == ["browser-chrome", "browser-brave", "remove-firefox"])
w.browser_checks["browser-brave"].setChecked(False); w.browser_checks["browser-chrome"].setChecked(False)
check("unpicking all clears remove-Firefox", not w.remove_firefox.isChecked() and w.basics_ids() == [])
w.libreoffice_check.setChecked(True)
check("LibreOffice opt-in in selection + enables Apply", "libreoffice" in w.selected_ids() and w.apply_btn.isEnabled())
w.libreoffice_check.setChecked(False)

# NVIDIA labels
os.environ["LIBERALIS_WELCOME_PCI_VENDORS"] = "10de,1002"
w = lw.WelcomeWindow(args)
labels = [rb.text() for rb in w.cards["nvidia"]._branch_buttons.values()]
check("NVIDIA labels Latest/Locked/Legacy with versions",
      labels[0].startswith("Latest") and "620.70.06" in labels[0] and labels[1].startswith("Locked")
      and "615.78.08" in labels[1] and labels[2].startswith("Legacy") and "580.196.07" in labels[2])

# Aura card ticks ASUS tools
check("aura card present on ASUS", w.aura_check is not None)
w.aura_check.setChecked(True)
check("aura ticks asusctl + sends aura-magenta", w.cards["asusctl"].is_checked() and "aura-magenta" in w.selected_ids())

# OGC locked: no card
check("OGC card hidden while locked", w.ogc_check is None and "ogc-kernel" not in w.selected_ids())

# dGPU off card
d = pathlib.Path(tempfile.mkdtemp())
a = d / "sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable"; a.mkdir(parents=True)
(a / "current_value").write_text("1\n")
os.environ["LIBERALIS_WELCOME_SYSFS_ROOT"] = str(d)
os.environ["LIBERALIS_WELCOME_PCI_VENDORS"] = "1002"
check("dgpu_firmware_state disabled", lw.dgpu_firmware_state() == "disabled")
w = lw.WelcomeWindow(args)
check("dGPU-off card shown, NVIDIA hidden", hasattr(w, "dgpu_status") and "nvidia" not in w.cards
      and "switched off in firmware" in w.hw_note.text())
del os.environ["LIBERALIS_WELCOME_SYSFS_ROOT"]

# Undervolt: after Apply, stay on the undervolt page with a status banner.
os.environ["LIBERALIS_WELCOME_CPU"] = "26:36"
w = lw.WelcomeWindow(args)
w._open_undervolt(standalone=False)
w._return_page = w.page_undervolt
w._pending_ids = ["undervolt-10"]
w._mode = "install"
w.feed_output("LOGFILE /tmp/x.log\nRESULT_OK undervolt:-10\nDONE\n")
w.finish_mode(0)
check("after undervolt apply: still on undervolt page", w.stack.currentWidget() is w.page_undervolt)
check("after undervolt apply: banner says Applied -10", not w.uv_banner.isHidden() and "Applied -10" in w.uv_banner.text())
w._mode = "verify"; w._log_buf = ""
w.feed_output("SMU interface:  0x4c\nDONE\n")
w.finish_mode(0)
check("verify output shown on undervolt page", w.stack.currentWidget() is w.page_undervolt
      and "SMU interface" in w.uv_verify_out.toPlainText())

# Install failure: first error at the top of the results.
w._return_page = w.page_addons; w._pending_ids = ["asusctl", "cardwire"]; w._mode = "install"
w._log_buf = ""; w._results_ok.clear(); w._results_fail.clear()
w.feed_output("RESULT_OK package:asusctl\nProblem: cardwire conflicts with switcheroo-control\nRESULT_FAIL package:cardwire\nDONE\n")
w.finish_mode(3)
check("partial result shows first error", w.stack.currentWidget() is w.page_result
      and w.result_first_error.text().startswith("First error: Problem: cardwire"))
check("Copy/Open log row visible", not w.result_log_row.isHidden())
sys.exit(1 if fails else 0)
PY

echo "== ksvalidator"
if [ -x "$ROOT/scripts/validate.sh" ]; then
  (cd "$ROOT" && ./scripts/validate.sh) || rc=1
else
  echo "validate.sh missing"
fi

exit $rc
