#!/bin/bash
# kernel-gate-test.sh — gate a Fedora kernel build before it goes into the
# (future) Liberalis staggered-kernel repo. See docs/kernel-staggering.md.
#
#   scripts/kernel-gate-test.sh [--run] [--fast-track] <kernel EVR>
#       e.g. scripts/kernel-gate-test.sh 7.3.3-300.fc45
#
# Default is a dry run: it prints every step and command. --run executes the
# automated steps inside a throwaway Fedora container/VM you point it at with
# GATE_SHELL (a command prefix that runs a shell in the test system, e.g.
#   GATE_SHELL="sudo systemd-nspawn -D /var/lib/machines/f45-gate"
# ). It never touches the machine it runs on and never publishes anything.
set -euo pipefail
RUN=0; FAST=0
while [ $# -gt 0 ]; do
    case "$1" in
        --run) RUN=1; shift ;;
        --fast-track) FAST=1; shift ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        *) break ;;
    esac
done
EVR=${1:?usage: kernel-gate-test.sh [--run] [--fast-track] <kernel EVR, e.g. 7.3.3-300.fc45>}
case "$EVR" in *[!A-Za-z0-9._-]*) echo "bad EVR" >&2; exit 2 ;; esac
UNAME="$EVR.x86_64"
REPORT="kernel-gate-$EVR-$(date +%Y%m%d-%H%M).txt"
GATE_SHELL=${GATE_SHELL:-}

step() { printf '\n== %s\n' "$*" | tee -a "$REPORT"; }
cmd() {
    printf '   $ %s\n' "$*" | tee -a "$REPORT"
    if [ "$RUN" -eq 1 ]; then
        [ -n "$GATE_SHELL" ] || { echo "GATE_SHELL is not set" >&2; exit 2; }
        if $GATE_SHELL bash -lc "$*" >>"$REPORT" 2>&1; then
            echo "   -> ok" | tee -a "$REPORT"
        else
            echo "   -> FAILED" | tee -a "$REPORT"; FAILED=1
        fi
    fi
}
FAILED=0
: > "$REPORT"
echo "Kernel gate for $EVR ($([ "$FAST" -eq 1 ] && echo fast-track || echo normal)), $(date)" | tee -a "$REPORT"

step "1. Fedora's signed RPMs (must be unmodified Fedora builds)"
cmd "dnf -y install koji rpm && cd /tmp && koji download-build --arch=x86_64 --arch=noarch kernel-$EVR"
cmd "cd /tmp && rpm -K kernel-core-$EVR.x86_64.rpm kernel-modules-$EVR.x86_64.rpm kernel-devel-$EVR.x86_64.rpm | grep -v 'digests signatures OK' && exit 1 || true"

step "2. Install the kernel and kernel-devel in the test system"
cmd "cd /tmp && dnf -y install ./kernel-*$EVR*.rpm --exclude='kernel-*debug*'"

step "3. Out-of-tree modules build (akmods)"
cmd "dnf -y install https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-45.noarch.rpm https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-45.noarch.rpm"
cmd "dnf -y install akmod-nvidia && akmods --force --kernels $UNAME && modinfo -k $UNAME nvidia | head -3"
if [ "$FAST" -eq 0 ]; then
    cmd "dnf -y swap akmod-nvidia akmod-nvidia-580xx --allowerasing && akmods --force --kernels $UNAME && modinfo -k $UNAME nvidia | head -3"
fi
cmd "dnf -y install --repofrompath terra,https://repos.fyralabs.com/terra45/ --setopt=terra.gpgcheck=1 --setopt=terra.gpgkey=https://repos.fyralabs.com/terra45/key.asc akmod-ryzen_smu && akmods --force --kernels $UNAME && modinfo -k $UNAME ryzen_smu | head -3"
if [ "$FAST" -eq 0 ]; then
    cmd "dnf -y install --repofrompath terra,https://repos.fyralabs.com/terra45/ --setopt=terra.gpgcheck=1 --setopt=terra.gpgkey=https://repos.fyralabs.com/terra45/key.asc akmod-xonedo && akmods --force --kernels $UNAME && modinfo -k $UNAME xone_wired 2>/dev/null | head -3 || modinfo -k $UNAME xone-wired | head -3"
fi

step "4. VM boot (manual unless your GATE_SHELL is a VM): boot $UNAME to the Plasma login"
echo "   check: systemctl --failed (empty), journalctl -b -p err (no new errors), plasma login shows" | tee -a "$REPORT"

if [ "$FAST" -eq 0 ]; then
    step "5. G14 checklist (manual)"
    cat <<'LIST' | tee -a "$REPORT"
   [ ] nvidia-smi shows the RTX 5080; a game/benchmark runs on it
   [ ] suspend + resume twice (lid and menu); Wi-Fi and audio come back
   [ ] asusctl profile switching (Fn+F5) and Aura colour work
   [ ] sudo liberalis-undervolt verify -> SMU answers; Active now yes
   [ ] external display on USB-C / HDMI
   [ ] battery drain in s2idle over 1 hour is no worse than the previous kernel
   [ ] Secure Boot on: NVIDIA module still loads (MOK key)
LIST
fi

step "Result"
if [ "$RUN" -eq 0 ]; then
    echo "   dry run only; nothing was executed. Report: $REPORT" | tee -a "$REPORT"
elif [ "$FAILED" -eq 0 ]; then
    echo "   automated steps PASSED. Do the manual steps, then publish. Report: $REPORT" | tee -a "$REPORT"
else
    echo "   automated steps FAILED: hold this kernel. Report: $REPORT" | tee -a "$REPORT"
    exit 1
fi
