#!/bin/bash
# Flatten + validate both kickstarts without building (works on any OS with pykickstart).
#   pip install pykickstart     (or: sudo dnf install pykickstart)
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
rc=0
for ks in liberalis-v1.ks liberalis-v1-asus.ks; do
  flat="build/${ks%.ks}-flat.ks"
  echo "== $ks"
  ksflatten -v F45 -c "$ks" -o "$flat" || { echo "   ksflatten FAILED"; rc=1; }
  if ksvalidator -v F45 "$flat"; then echo "   flattened, -v F45: OK"; else echo "   flattened, -v F45: FAILED"; rc=1; fi
  if ksvalidator -v F45 "$ks"; then echo "   unflattened (%include followed), -v F45: OK"; else echo "   unflattened: FAILED"; rc=1; fi
done
# Syntax-check every shipped script by its shebang (V1.2 adds a Python tool,
# liberalis-asusd-tdp, so bash -n is no longer right for all of libexec).
echo "== script syntax"
while IFS= read -r -d '' f; do
  first=$(head -n1 "$f" 2>/dev/null)
  case "$first" in
    '#!'*python*) python3 -m py_compile "$f" 2>&1 && rm -rf "$(dirname "$f")/__pycache__" || { echo "   python FAILED: $f"; rc=1; } ;;
    '#!'*sh*)     bash -n "$f" || { echo "   bash -n FAILED: $f"; rc=1; } ;;
  esac
done < <(find branding/rootfs/usr/libexec/liberalis branding/rootfs/usr/bin \
              branding/rootfs/usr/lib/tuned/profiles branding/rootfs/usr/lib/systemd/system-sleep \
              scripts -type f -print0)
# Sourced library (no shebang, mode 0644).
bash -n branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh || rc=1
echo "   done"
# ShellCheck, when installed (pip install shellcheck-py, or dnf install ShellCheck).
if command -v shellcheck >/dev/null 2>&1; then
  echo "== shellcheck (V1.2 - V1.2.6 power scripts)"
  # Temporary: only shellcheck errors fail validation; warnings and notes are ignored.
  echo "   temporary: failing only on shellcheck errors (--severity=error)"
  sc_files=(
      branding/rootfs/usr/bin/liberalis-power
      branding/rootfs/usr/libexec/liberalis/liberalis-power-lib.sh
      branding/rootfs/usr/libexec/liberalis/liberalis-power-source
      branding/rootfs/usr/libexec/liberalis/liberalis-power-session
      branding/rootfs/usr/libexec/liberalis/liberalis-tuned-devices
      branding/rootfs/usr/libexec/liberalis/liberalis-bluetooth-boot
      branding/rootfs/usr/lib/systemd/system-sleep/liberalis-power-source
      branding/rootfs/usr/lib/tuned/profiles/liberalis-*/script.sh
      welcome/src/liberalis-welcome-helper
      branding/rootfs/usr/libexec/liberalis/liberalis-dgpu-cutoff
      branding/rootfs/usr/libexec/liberalis/liberalis-desktop-gpu
      branding/rootfs/usr/libexec/liberalis/liberalis-power-helper
      branding/rootfs/usr/libexec/liberalis/liberalis-session-up
      branding/rootfs/usr/bin/liberalis-power
      branding/rootfs/etc/xdg/plasma-workspace/env/liberalis-desktop-radeon.sh
      scripts/liberalis-upgrade-1.2.5.sh scripts/liberalis-rollback-1.2.5.sh
      scripts/liberalis-upgrade-1.2.3.sh scripts/liberalis-rollback-1.2.3.sh
      scripts/liberalis-upgrade-1.2.2.sh scripts/liberalis-rollback-1.2.2.sh
      scripts/liberalis-upgrade-1.2.sh scripts/liberalis-rollback-1.2.sh
      scripts/liberalis-upgrade-1.2.1.sh scripts/liberalis-rollback-1.2.1.sh
      scripts/test-v1.2.sh scripts/test-v1.2.1.sh scripts/test-v1.2.2.sh scripts/test-v1.2.3.sh scripts/test-v1.2.4.sh scripts/test-v1.2.5.sh scripts/test-v1.2.6.sh scripts/fake-g14.sh
  )
  if shellcheck --severity=error -x "${sc_files[@]}"; then
    sc_notes=$(shellcheck -f gcc -x "${sc_files[@]}" 2>/dev/null | grep -c . || true)
    echo "   ${sc_notes} warnings/notes, not failing"
  else
    rc=1
  fi
else
  echo "== shellcheck not installed: skipped"
fi
echo "== TuneD profiles"
python3 scripts/check-tuned-profiles.py ${TUNED_SRC:+--tuned-src "$TUNED_SRC"} || rc=1
exit $rc
