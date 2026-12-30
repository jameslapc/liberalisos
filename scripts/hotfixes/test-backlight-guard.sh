#!/bin/bash
# Offline tests for liberalis-backlight-guard and the udev rule.
# No root, no laptop, no PCI.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)/branding/rootfs
GUARD="$ROOT/usr/libexec/liberalis/liberalis-backlight-guard"
RULE="$ROOT/usr/lib/udev/rules.d/99-liberalis-nvidia-backlight.rules"
UNIT="$ROOT/usr/lib/systemd/system/liberalis-backlight-guard.service"
PASS=0
FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok  %s\n' "$*"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$*"; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
SYS="$WORK/sys"
RUN="$WORK/run"
mkdir -p "$SYS/class/backlight" "$RUN"

mock_dev() {  # name type brightness max [device_rel] [enabled]
    local name=$1 typ=$2 cur=$3 max=$4
    local path="$SYS/class/backlight/$name"
    mkdir -p "$path"
    printf '%s\n' "$typ" >"$path/type"
    printf '%s\n' "$cur" >"$path/brightness"
    printf '%s\n' "$max" >"$path/max_brightness"
    printf '0\n' >"$path/actual_brightness"
    if [ -n "${5:-}" ]; then
        mkdir -p "$SYS/devices/$5"
        ln -sfn "$SYS/devices/$5" "$path/device"
        if [ -n "${6:-}" ]; then
            printf '%s\n' "$6" >"$SYS/devices/$5/enabled"
        fi
    fi
}

run_guard() {
    LIBERALIS_BACKLIGHT_SYSFS="$SYS" \
    LIBERALIS_BACKLIGHT_RUNTIME="$RUN" \
    LIBERALIS_BACKLIGHT_GUARD_WAIT_SEC="${WAIT:-0}" \
    LIBERALIS_BACKLIGHT_GUARD_RETRY_SEC="${RETRY:-0}" \
    "$GUARD" "$@"
}

# --- files exist and are sane ---
[ -x "$GUARD" ] && ok "helper is executable" || bad "helper not executable"
[ -f "$RULE" ] && ok "udev rule present" || bad "udev rule missing"
[ -f "$UNIT" ] && ok "oneshot unit present" || bad "oneshot unit missing"
bash -n "$GUARD" && ok "helper bash -n" || bad "helper bash -n failed"

grep -q 'NVreg_EnableBacklightHandler' "$RULE" "$GUARD" "$UNIT" \
    && grep -q 'not present in NVIDIA' "$RULE" && ok "rule documents missing NVreg_EnableBacklightHandler" \
    || bad "rule should mention that the module param is gone"

# Must not ship the missing module parameter as a real option (would risk nvidia.ko load).
if grep -R --include='*.conf' --include='*.rules' -n 'NVreg_EnableBacklightHandler=0' "$ROOT" >/dev/null 2>&1; then
    bad "packet sets NVreg_EnableBacklightHandler=0, which 620.70.06 does not have"
else
    ok "packet does not set NVreg_EnableBacklightHandler=0"
fi
if grep -R -n 'liberalis-dgpu-cutoff' "$ROOT/usr/libexec/liberalis/liberalis-backlight-guard" \
        "$ROOT/usr/lib/udev/rules.d" "$ROOT/usr/lib/systemd/system/liberalis-backlight-guard.service" \
        | grep -v 'Does not\|does not\|Do not\|do not' >/dev/null; then
    bad "backlight files appear to invoke the cutoff"
else
    ok "backlight files do not invoke the dGPU cutoff"
fi

grep -q 'OPTIONS+="ignore_device"' "$RULE" && ok "udev rule uses ignore_device" || bad "udev rule missing ignore_device"
grep -q 'liberalis-backlight-guard.service' "$RULE" && ok "udev rule starts the oneshot" || bad "udev rule does not start the oneshot"
grep -q 'KERNEL=="nvidia_\*"' "$RULE" && ok "udev rule matches nvidia_*" || bad "udev KERNEL match wrong"
grep -q 'Type=oneshot' "$UNIT" && ok "unit is oneshot" || bad "unit is not oneshot"
grep -q 'WantedBy\|RequiredBy' "$UNIT" && bad "oneshot must not be enabled at boot" || ok "oneshot is not enabled at boot"

# --- prefer enabled amdgpu eDP, ignore nvidia_0 ---
rm -rf "$SYS/class/backlight" "$SYS/devices" "$RUN"
mkdir -p "$SYS/class/backlight" "$RUN"
mock_dev nvidia_0 raw 100 100 "pci/0000:64:00.0"
mock_dev amdgpu_bl1 raw 400000 400000 "pci/0000:65:00.0/drm/card1/card1-eDP-1" enabled
WAIT=0 RETRY=0 run_guard
[ -f "$RUN/amdgpu-backlight.saved" ] && [ "$(tr -d '\n' <"$RUN/amdgpu-backlight.saved")" = 400000 ] \
    && ok "snapshots amdgpu_bl1 not nvidia_0" \
    || bad "snapshot was $(cat "$RUN/amdgpu-backlight.saved" 2>/dev/null || echo missing)"

# --- restore if PowerDevil lowered the panel ---
printf '120001\n' >"$SYS/class/backlight/amdgpu_bl1/brightness"
WAIT=0 RETRY=0 run_guard --restore-only
got=$(tr -d '\n' <"$SYS/class/backlight/amdgpu_bl1/brightness")
[ "$got" = 400000 ] && ok "restores amdgpu_bl1 after a drop (120001 -> 400000)" \
    || bad "restore wrote $got, expected 400000"

# nvidia_0 must be untouched
nv=$(tr -d '\n' <"$SYS/class/backlight/nvidia_0/brightness")
[ "$nv" = 100 ] && ok "does not write nvidia_0" || bad "nvidia_0 changed to $nv"

# --- do not lower a higher value (user or a correct 100% apply) ---
printf '400000\n' >"$SYS/class/backlight/amdgpu_bl1/brightness"
printf '240000\n' >"$RUN/amdgpu-backlight.saved"
WAIT=0 RETRY=0 run_guard --restore-only
got=$(tr -d '\n' <"$SYS/class/backlight/amdgpu_bl1/brightness")
[ "$got" = 400000 ] && ok "does not lower brightness when current >= saved" \
    || bad "incorrectly lowered brightness to $got"

# --- skip nvidia-only (no AMD panel) ---
rm -rf "$SYS/class/backlight" "$SYS/devices" "$RUN"
mkdir -p "$SYS/class/backlight" "$RUN"
mock_dev nvidia_0 raw 100 100 "pci/0000:64:00.0"
if WAIT=0 RETRY=0 run_guard --snapshot-only; then
    bad "snapshot should fail when only nvidia_0 exists"
else
    [ ! -f "$RUN/amdgpu-backlight.saved" ] && ok "no snapshot when only nvidia_0 exists" \
        || bad "wrote a snapshot from nvidia_0"
fi

# --- prefer the enabled eDP when two amdgpu devices exist ---
rm -rf "$SYS/class/backlight" "$SYS/devices" "$RUN"
mkdir -p "$SYS/class/backlight" "$RUN"
mock_dev amdgpu_bl0 raw 111 400000 "pci/0000:65:00.0/drm/card1/card1-eDP-1" disabled
mock_dev amdgpu_bl1 raw 222 400000 "pci/0000:65:00.0/drm/card1/card1-eDP-1-live" enabled
WAIT=0 RETRY=0 run_guard --snapshot-only
[ "$(tr -d '\n' <"$RUN/amdgpu-backlight.saved")" = 222 ] \
    && ok "prefers enabled eDP panel over a disabled one" \
    || bad "picked $(cat "$RUN/amdgpu-backlight.saved" 2>/dev/null || echo missing)"

# --- refuse to snapshot 0 ---
rm -rf "$SYS/class/backlight" "$SYS/devices" "$RUN"
mkdir -p "$SYS/class/backlight" "$RUN"
mock_dev amdgpu_bl1 raw 0 400000 "pci/0000:65:00.0/drm/card1/card1-eDP-1" enabled
if WAIT=0 RETRY=0 run_guard --snapshot-only; then
    bad "should refuse to snapshot brightness 0"
else
    [ ! -f "$RUN/amdgpu-backlight.saved" ] && ok "refuses to snapshot brightness 0" \
        || bad "snapshot file exists for brightness 0"
fi

# --- full run with wait=0 restores a drop that happens before the first restore ---
# (simulates PowerDevil writing 30% after snapshot if we lower between; with wait 0
# we snapshot then immediately restore, so we lower first, then run -- not the live
# race. Instead: snapshot at 400000, drop, run with wait 0 which snapshots AGAIN
# at 30% and would not restore up. So test the two-step path above is enough.)
# Timed drop during wait:
rm -rf "$SYS/class/backlight" "$SYS/devices" "$RUN"
mkdir -p "$SYS/class/backlight" "$RUN"
mock_dev nvidia_0 raw 100 100 "pci/0000:64:00.0"
mock_dev amdgpu_bl1 raw 400000 400000 "pci/0000:65:00.0/drm/card1/card1-eDP-1" enabled
# drop after 0.2s while the guard waits 1s
( sleep 0.2; printf '120001\n' >"$SYS/class/backlight/amdgpu_bl1/brightness" ) &
WAIT=1 RETRY=0 run_guard
wait || true
got=$(tr -d '\n' <"$SYS/class/backlight/amdgpu_bl1/brightness")
[ "$got" = 400000 ] && ok "full run restores a drop that happens during the wait" \
    || bad "after waited run, brightness is $got"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
