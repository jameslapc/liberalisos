#!/bin/bash
# build.sh: rebuild liberalis-v1.2.6-bundle.zip from this source tree.
# Run on Liberalis (or any Linux with bash, python3 and zip). No root.
#
#   ./build.sh                 # sync welcome → rootfs, validate, test, then pack
#   ./build.sh --skip-tests    # pack only (not recommended)
#   OUT=/tmp/liberalis-v1.2.6-bundle.zip ./build.sh
#
# V1.2.5: also runs scripts/test-v1.2.1.sh, test-v1.2.2.sh and test-v1.2.5.sh.
# V1.2.6: also runs scripts/test-v1.2.6.sh.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$(cd "$HERE/.." && pwd)/liberalis-v1.2.6-bundle.zip}
SKIP=0
for a in "$@"; do
    case "$a" in
        --skip-tests) SKIP=1 ;;
        -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
    esac
done

cd "$HERE"
if [ -x ./welcome/sync-to-rootfs.sh ]; then
    echo "== sync welcome app into branding/rootfs"
    ./welcome/sync-to-rootfs.sh
fi

if [ "$SKIP" -eq 0 ]; then
    echo "== validate.sh"
    ./scripts/validate.sh
    echo "== tests (V1.2 regression + V1.2.1 - V1.2.6)"
    bash ./scripts/test-v1.2.sh
    bash ./scripts/test-v1.2.1.sh
    bash ./scripts/test-v1.2.2.sh
    bash ./scripts/test-v1.2.3.sh
    bash ./scripts/test-v1.2.4.sh
    bash ./scripts/test-v1.2.5.sh
    bash ./scripts/test-v1.2.6.sh
fi

echo "== pack $OUT"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/liberalis-kickstart"
# Follow the same tree as earlier version bundles; skip VCS and bytecode.
if command -v rsync >/dev/null 2>&1; then
    rsync -a \
        --exclude '.git/' \
        --exclude '.gitignore' \
        --exclude '__pycache__/' \
        --exclude '*.pyc' \
        --exclude '.pytest_cache/' \
        --exclude 'liberalis-v1.2.6-bundle.zip' \
        "$HERE/" "$STAGE/liberalis-kickstart/"
else
    cp -a "$HERE"/. "$STAGE/liberalis-kickstart/"
    rm -rf "$STAGE/liberalis-kickstart/.git" \
           "$STAGE/liberalis-kickstart/__pycache__"
    find "$STAGE/liberalis-kickstart" -name '*.pyc' -delete
fi
rm -f "$OUT"
if command -v zip >/dev/null 2>&1; then
    (cd "$STAGE" && zip -r -q "$OUT" liberalis-kickstart)
else
    # Fedora has zip after the dnf step in BUILDING.md; fallback for hosts without it.
    python3 - "$STAGE" "$OUT" <<"PY"
import pathlib, sys, zipfile
root, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in sorted(root.rglob("*")):
        if p.is_file():
            z.write(p, p.relative_to(root).as_posix())
PY
fi
echo "Wrote $OUT ($(wc -c <"$OUT") bytes)"
