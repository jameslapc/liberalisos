#!/bin/bash
# test-v1.2.6.sh: offline tests for Liberalis V1.2.6 (G14 dGPU power rail):
# the cut lets the firmware eject the GPU (no PCI remove from Liberalis),
# every GPU service is stopped first, nothing may keep the GPU's own nodes
# open, the power rail (ACPI power resource PG00) is read back, plug-in
# never rescans PCI (wait, else "reboot recommended"), tasks stuck in the
# kernel's PCI hot-plug path are detected, status/CLI/GUI show it, no debug
# file in /tmp, docs, and upgrade/rollback 1.2.6 in a fake root.
# Uses the fake G14 from fake-g14.sh; never touches the real system.
#   bash scripts/test-v1.2.6.sh
# shellcheck disable=SC2015,SC2016
set -uo pipefail
export LC_ALL=C
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B="$ROOT/branding/rootfs"
LX="$B/usr/libexec/liberalis"
T=$(mktemp -d)
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; fail=1; }
export LIBERALIS_POWER_LIB="$LX/liberalis-power-lib.sh"
F="$T/g14"
ATTRF() { echo "$F/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"; }
ATTR() { cat "$(ATTRF)"; }
PROP() { cat "$F/cardwire-bus/$1"; }
unplug() { echo 0 >"$F/sys/class/power_supply/ACAD/online"; }
plug()   { echo 1 >"$F/sys/class/power_supply/ACAD/online"; }
GPUDIR="$F/sys/bus/pci/devices/0000:64:00.0"
RAIL="$F/sys/bus/acpi/devices/LNXPOWER:07"
holder() { mkdir -p "$T/proc/$1"; echo "$2" >"$T/proc/$1/comm"; }  # <pid> <comm>
stuck()  { holder "$1" "$2"; printf '%s\n' "$3" >"$T/proc/$1/stack"; echo "$1 ($2) D 2 0 0" >"$T/proc/$1/stat"; }  # <pid> <comm> <stack> (state D)
cat >"$T/fuser" <<'FU'
#!/bin/bash
# FAKE_FUSER_WHEN=<file>: the hooks below act only once that file exists
# (e.g. the cardwired-stopped marker = in the middle of a cut).
if [ -n "${FAKE_FUSER_WHEN:-}" ] && [ -e "$FAKE_FUSER_WHEN" ]; then
    [ -n "${FAKE_FUSER_HANG:-}" ] && sleep "$FAKE_FUSER_HANG"
    [ -n "${FAKE_FUSER_PLUG:-}" ] && echo 1 >"$FAKE_FUSER_PLUG"
fi
[ -n "${FAKE_FUSER_PIDS:-}" ] || exit 1
echo " $FAKE_FUSER_PIDS"
FU
# The rescan stand-in logs every call; the firmware hot-add stand-in calls it
# with port "hotadd". A real rescan names a root port.
cat >"$T/rescan" <<'RS'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
echo "${LIBERALIS_DGPU_RESCAN_PORT:-none}" >>"$(dirname "$0")/rescan.log"
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$g/driver"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"; echo auto >"$g/power/control"
RS
chmod +x "$T/fuser" "$T/rescan"
fresh() {
    eval "$("$ROOT/scripts/fake-g14.sh" "$F")"
    export LIBERALIS_DGPU_FUSER="$T/fuser" LIBERALIS_DGPU_PROC="$T/proc" LIBERALIS_DGPU_TEST_RESCAN="$T/rescan"
    export LIBERALIS_POWER_RUN="$F/run" LIBERALIS_DGPU_GRAPHICAL=1 LIBERALIS_DGPU_RESCAN_SLEEP=0
    unset LIBERALIS_ASUSD_STATE LIBERALIS_DGPU_PASSIVE_WAIT LIBERALIS_DGPU_RESCAN_TIMEOUT LIBERALIS_DGPU_ROOT_PORT \
          LIBERALIS_DGPU_RESUME_DELAY LIBERALIS_DGPU_RESCAN_TRIES FAKE_FUSER_PIDS LIBERALIS_DGPU_RETURN_WAIT \
          LIBERALIS_DGPU_TEST_NO_EJECT LIBERALIS_DGPU_TEST_NO_HOTADD
    rm -rf "$T/proc"; mkdir -p "$T/proc" "$F/run"
    rm -f "$T/rescan.log"
    # The G14's dGPU power resource, on (sysfs "status" is its live _STA).
    mkdir -p "$RAIL"; printf '\\_SB_.PCI0.GPP9.PG00\n' >"$RAIL/path"; echo 1 >"$RAIL/status"
    mkdir -p "$F/sys/bus/acpi/devices/LNXPOWER:01"; printf '\\_SB_.PRWL\n' >"$F/sys/bus/acpi/devices/LNXPOWER:01/path"
    echo 1 >"$F/sys/bus/acpi/devices/LNXPOWER:01/status"
    plug
}
DG() { "$LX/liberalis-dgpu-cutoff" "$@"; }
ST() { DG status 2>/dev/null | sed -n "s/^$1=//p"; }

echo "== 1. battery cut: no PCI remove from Liberalis; the firmware ejects; rail read back off"
fresh; DG enable >/dev/null 2>&1; unplug
out=$(DG apply 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$(ATTR)" = 1 ] && [ ! -d "$GPUDIR" ] && ok "cut: dgpu_disable=1 and the GPU left the PCI bus" || bad "cut: rc=$rc $out"
! echo "$out" | grep -q 'removing NVIDIA GPU' && echo "$out" | grep -q 'the firmware ejects the GPU' \
  && ok "no PCI remove before the firmware write" || bad "pre-remove: $out"
echo "$out" | grep -q 'dGPU power rail _SB_.PCI0.GPP9.PG00 is off' && ok "rail read back off" || bad "rail log: $out"
[ "$(ST dgpu_rail)" = off ] && [ "$(ST reboot_recommended)" = no ] && ok "status: dgpu_rail=off, no reboot needed" || bad "status: $(DG status)"
grep -q 'rail off' "$F/state/dgpu-cutoff.last" && ok "last result names the rail" || bad "last: $(cat "$F/state/dgpu-cutoff.last")"
[ "$(cat "$F/sys/bus/acpi/devices/LNXPOWER:01/status")" = 1 ] && ok "other power resources untouched" || bad "other rail"

echo "== 2. cardwired is always stopped for the cut, then started again"
fresh; DG enable >/dev/null 2>&1; unplug
out=$(DG apply 2>&1)
echo "$out" | grep -q 'stopping cardwired.service for the cut' && echo "$out" | grep -q 'starting cardwired.service again' \
  && [ ! -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "stopped although it held nothing, started again" || bad "cardwired: $out"

echo "== 3. anything left on the GPU's own nodes blocks the cut (a remove would hang in the kernel)"
fresh; DG enable >/dev/null 2>&1; unplug
holder 2823 kwin_wayland
out=$(FAKE_FUSER_PIDS="2823" DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'still open by kwin_wayland(2823)' \
  && echo "$out" | grep -q 'log out and back in' && ok "kwin_wayland on the GPU: no cut, says why" || bad "kwin: $out"
[ "$(PROP Mode.Mode)" = "u 1" ] && [ ! -e "$F/state/cardwired.stopped-by-cutoff" ] \
  && ok "Cardwire back to Hybrid and cardwired running after the blocked cut" || bad "not restored: mode $(PROP Mode.Mode)"
[ "$(cat "$RAIL/status")" = 1 ] && ok "rail left on" || bad "rail"
holder 1758 cardwired; holder 1500 nvidia-powerd
out=$(FAKE_FUSER_PIDS="1758 1500" DG apply 2>&1)
[ "$(ATTR)" = 1 ] && ok "services the cut stopped itself do not block" || bad "own services blocked: $out"
fresh; DG enable >/dev/null 2>&1; unplug; holder 2823 kwin_wayland
printf 'DGPU_STRICT_HOLDERS=0\n' >"$F/etc/liberalis/power.conf"
out=$(FAKE_FUSER_PIDS="2823" DG apply 2>&1)
[ "$(ATTR)" = 1 ] && ok "DGPU_STRICT_HOLDERS=0 restores the V1.2.5 rule" || bad "strict=0: $out"

echo "== 4. a kernel task stuck in PCI hot-plug: reboot recommended, nothing tried"
fresh; DG enable >/dev/null 2>&1; unplug
stuck 2700 kworker/u96:3+kacpi_hotplug "[<0>] os_delay+0x6c/0x160 [nvidia]
[<0>] nv_pci_remove_helper+0x344/0x510 [nvidia]
[<0>] acpiphp_disable_and_eject_slot+0x18/0xa0"
out=$(DG apply 2>&1); rc=$?
echo "$out" | grep -q 'kernel task stuck in PCI hot-plug' && echo "$out" | grep -q 'dGPU cutoff skipped' \
  && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && ok "stuck task found before the cut: nothing is tried" || bad "stuck gate: rc=$rc $out"
[ "$(ST reboot_recommended)" = yes ] && ST reboot_recommended_detail | grep -q 'kacpi_hotplug(2700) nv_pci_remove' \
  && ok "status: reboot_recommended=yes names the task" || bad "status: $(DG status)"
rm -rf "$T/proc/2700"
out=$(DG apply 2>&1)
# V1.2.6 pass 2 (M-B): once nothing is stuck and the GPU matches dgpu_disable, the flag clears itself.
echo "$out" | grep -q 'reboot no longer needed' && [ "$(ATTR)" = 1 ] && [ "$(ST reboot_recommended)" = no ] \
  && ok "M-B: flag clears once nothing is stuck (then the cut runs)" || bad "flag: $out"
echo "== 4b. the GPU leaves but the rail stays on (kacpi_hotplug stuck): warned, reboot recommended"
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_RAIL_STUCK=1 DG apply 2>&1)
echo "$out" | grep -q 'WARNING dGPU power rail _SB_.PCI0.GPP9.PG00 is still on after the cut' \
  && [ "$(ST reboot_recommended)" = yes ] && [ "$(ST dgpu_rail)" = on ] && ok "rail on after the cut: warning + reboot recommended" || bad "rail stuck: $out"
grep -q 'power rail stayed on; reboot recommended' "$F/state/dgpu-cutoff.last" && ok "last result says so" || bad "last: $(cat "$F/state/dgpu-cutoff.last")"
echo "== 4c. the firmware never ejects: cut undone without a rescan"
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_NO_EJECT=1 DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'stayed on the PCI bus; bringing the GPU back' \
  && ok "firmware never ejects: cut undone, GPU on" || bad "no eject: $out"
! echo "$out" | grep -q 'PCI rescan [0-9]' && ok "undoing the cut does not rescan" || bad "rescan on undo: $out"

echo "== 5. plug-in: the firmware brings the GPU back; never a PCI rescan"
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
out=$(DG apply 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ -d "$GPUDIR" ] && [ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'NVIDIA GPU is back at 0000:64:00.0 (power rail on)' \
  && ok "GPU back, rail on" || bad "plug: rc=$rc $out"
! grep -qv '^hotadd$' "$T/rescan.log" 2>/dev/null && ! echo "$out" | grep -q 'PCI rescan [0-9]' \
  && ok "no PCI rescan on plug-in" || bad "rescan: $(cat "$T/rescan.log")"
echo "$out" | grep -q 'waiting up to 0s for the firmware' && ok "waits for the firmware (DGPU_RETURN_WAIT)" || bad "wait log: $out"
grep -q '^#DGPU_RETURN_WAIT=30$' "$B/usr/share/liberalis/power.conf" && ok "default wait 30 s documented in power.conf" || bad "power.conf"

echo "== 6. plug-in: GPU does not come back -> leave it off, reboot recommended, no rescan"
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
out=$(LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_RETURN_WAIT=1 DG apply 2>&1); rc=$?
[ "$rc" -ne 0 ] && [ ! -d "$GPUDIR" ] && [ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'leaving it off until the next reboot' \
  && ok "not back in 1 s: left off until reboot" || bad "no return: rc=$rc $out"
[ ! -s "$T/rescan.log" ] && ok "still no rescan" || bad "rescanned: $(cat "$T/rescan.log")"
[ "$(ST reboot_recommended)" = yes ] && [ "$(ST gpu_restore)" = reboot ] && ok "status: reboot recommended, gpu_restore=reboot" || bad "status: $(DG status)"
cli=$(LIBERALIS_POWER_LIBEXEC="$LX" LIBERALIS_POWER_ETC="$F/etc" "$B/usr/bin/liberalis-power" status 2>/dev/null || true)
echo "$cli" | grep -q 'REBOOT RECOMMENDED' && ok "liberalis-power status shows REBOOT RECOMMENDED" || bad "cli: $cli"
out=$(DG apply 2>&1)
[ ! -s "$T/rescan.log" ] && [ "$(ST reboot_recommended)" = yes ] && ok "later plug events do not rescan while a reboot is pending" || bad "retry: $out"
rm -rf "$F/run/reboot-recommended"
out=$(LIBERALIS_DGPU_PASSIVE_WAIT=0 DG restore 2>&1)
[ -d "$GPUDIR" ] && grep -q '0000:00:03.1' "$T/rescan.log" && ok "manual restore (after reboot flag cleared) may still rescan the root port" || bad "manual restore: $out"

echo "== 7. manual restore while a rescan is stuck in the kernel: no rescan, reboot recommended"
fresh; DG enable >/dev/null 2>&1
echo 1 >"$(ATTRF)"; rm -rf "$F/sys/bus/pci/devices/0000:64:00."*; : >"$F/state/dgpu-cutoff-active"
stuck 45936 liberalis-dgpu- "[<0>] rescan_store+0x6e/0xb0
[<0>] kernfs_fop_write_iter+0x178/0x200"
out=$(LIBERALIS_DGPU_PASSIVE_WAIT=0 DG restore 2>&1); rc=$?
[ "$rc" -ne 0 ] && [ "$(ATTR)" = 0 ] && [ ! -s "$T/rescan.log" ] && echo "$out" | grep -q 'not bringing the GPU back now' \
  && ok "stuck rescan: dgpu_disable=0 for the next boot, no new rescan" || bad "stuck restore: rc=$rc $out"
grep -q 'restore pending: reboot recommended' "$F/state/dgpu-cutoff.last" && ok "last result says reboot" || bad "last"

echo "== 8. status/GUI/CLI, no debug file, docs, versions"
! grep -q 'holders.debug' "$LX/liberalis-dgpu-cutoff" && ok "no /tmp/holders.debug writes" || bad "debug output left in"
fresh
[ "$(ST dgpu_rail)" = on ] && [ "$(ST dgpu_rail_resource)" = _SB_.PCI0.GPP9.PG00 ] && ok "status: rail on before a cut" || bad "status rail"
rm -rf "$F/sys/bus/acpi"
[ "$(ST dgpu_rail)" = unknown ] && ok "no power resource: dgpu_rail=unknown" || bad "unknown rail"
for g in "$B/usr/bin/liberalis-power-gui" "$ROOT/welcome/src/liberalis-power-gui"; do
    grep -q '"Reboot recommended"' "$g" && grep -q 'power rail still ON' "$g" && ok "${g#"$ROOT"/}: reboot + rail" || bad "gui $g"
done
cmp -s "$B/usr/bin/liberalis-power-gui" "$ROOT/welcome/src/liberalis-power-gui" && ok "GUI copies match" || bad "GUI copies differ"
grep -q 'REBOOT RECOMMENDED' "$B/usr/bin/liberalis-power" && grep -q 'dGPU power rail' "$B/usr/bin/liberalis-power" && ok "CLI rows" || bad "cli rows"
grep -q 'BUILD_LABEL = "V1.2.6"' "$ROOT/welcome/src/catalog.py" && ok "Welcome BUILD_LABEL V1.2.6" || bad "catalog label"
cmp -s "$ROOT/welcome/src/catalog.py" "$B/usr/share/liberalis-welcome/catalog.py" && ok "catalog.py synced to rootfs" || bad "catalog not synced"
grep -q '^BUILD_ID="v1.2.6.4"$' "$B/usr/share/liberalis/os-release" && ok "os-release v1.2.6.4" || bad "os-release"
for d in CHANGELOG-V1.2.6.md TESTING-V1.2.6.md; do
    [ -f "$ROOT/$d" ] && cmp -s "$ROOT/$d" "$B/usr/share/doc/liberalis-release/$d" && ok "$d in tree and rootfs doc" || bad "$d"
done
grep -q 'V1.2.6' "$ROOT/RELEASE-NOTES.md" && grep -q 'V1.2.6' "$B/usr/share/doc/liberalis-release/RELEASE-NOTES.md" && ok "release notes mention V1.2.6" || bad "release notes"
if grep -rIl -iE 'fedoraproject|bugzilla\.redhat|redhat\.com' "$LX/liberalis-dgpu-cutoff" "$ROOT/CHANGELOG-V1.2.6.md" "$ROOT/TESTING-V1.2.6.md" \
    "$ROOT/BUILDING.md" "$ROOT/RELEASE-NOTES.md" "$ROOT/scripts/liberalis-upgrade-1.2.6.sh" >/dev/null 2>&1; then
    bad "a V1.2.6 file points at Fedora/Red Hat"
else
    ok "no V1.2.6 file points users at Fedora/Red Hat"
fi
python3 - "$ROOT/welcome/src/catalog.py" <<'PY' && ok "Welcome texts do not send users to Fedora" || bad "catalog still says Fedora in a user text"
import ast, sys
src = open(sys.argv[1]).read()
bad = [n.value for n in ast.walk(ast.parse(src)) if isinstance(n, ast.Constant) and isinstance(n.value, str)
       and "Fedora" in n.value and not n.value.startswith(("http", "/"))]
sys.exit(1 if bad else 0)
PY
grep -q 'Tailscale' "$ROOT/CHANGELOG-V1.2.6.md" && ok "Tailscale ID=liberalis note in the changelog" || bad "tailscale note"

echo "== 9. upgrade 1.2.6 from V1.2.5 (fake root), idempotent, rollback"
mk_root() {
    local r=$1
    rm -rf "$r"
    mkdir -p "$r/etc/liberalis" "$r/etc/bluetooth" "$r/etc/asusd" "$r/usr/lib/systemd/system" \
        "$r/etc/systemd/system/multi-user.target.wants" "$r/usr/share/liberalis"
    printf 'NAME="LiberalisOS"\nID=liberalis\nBUILD_ID="%s"\nIMAGE_VERSION="%s"\n' "$2" "${2^^}" >"$r/etc/os-release"
    echo CO_OFFSET=-10 >"$r/etc/liberalis/undervolt.conf"
    echo asusctl >"$r/etc/liberalis/power-manager"
    printf '[Policy]\n#AutoEnable=true\n' >"$r/etc/bluetooth/main.conf"
    for u in tuned tuned-ppd power-profiles-daemon stratisd asusd; do : >"$r/usr/lib/systemd/system/$u.service"; done
    for u in tuned tuned-ppd power-profiles-daemon; do ln -s /dev/null "$r/etc/systemd/system/$u.service"; done
}
unset LIBERALIS_POWER_SYSFS LIBERALIS_POWER_ETC LIBERALIS_POWER_SHARE LIBERALIS_DGPU_TEST LIBERALIS_DGPU_STATE \
      LIBERALIS_DESKTOP_GPU_TEST LIBERALIS_DESKTOP_GPU_STATE LIBERALIS_DESKTOP_GPU_DEV LIBERALIS_CARDWIRE_BUSCTL \
      LIBERALIS_CARDWIRE_ACTIVE LIBERALIS_POWER_RUN LIBERALIS_ASUSD_STATE LIBERALIS_DGPU_GRAPHICAL LIBERALIS_DGPU_SETTLE \
      LIBERALIS_DGPU_RESCAN_SLEEP LIBERALIS_DGPU_TEST_RESCAN
UPENV=(LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/nosys")
mkdir -p "$T/nosys"
snap() { (cd "$1" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort); }
UR="$T/root"
UP() { env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.6.sh" "$@"; }
RB() { env LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/nosys" "$ROOT/scripts/liberalis-rollback-1.2.6.sh" "$@"; }
mk_root "$UR" v1.1
env "${UPENV[@]}" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.5.sh" >"$T/s.txt" 2>&1 \
  || { bad "V1.2.5 setup"; tail "$T/s.txt"; }
# Make it look like the shipped V1.2.5: the old cutoff (debug lines, pre-remove).
sed -i 's/^STRICT_HOLDERS=.*/STRICT_HOLDERS=1  # v1.2.5-stand-in/' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff"
echo on >"$UR/etc/liberalis/dgpu-cutoff"
grep -q '^BUILD_ID="v1.2.5"$' "$UR/etc/os-release" && ok "fake root is V1.2.5" || bad "setup os-release: $(grep BUILD_ID "$UR/etc/os-release")"
snap "$UR" >"$T/b.txt"; UP --dry-run >"$T/d.txt" 2>&1 || bad "dry run exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
grep -q 'liberalis-dgpu-cutoff' "$T/d.txt" && grep -q 'CHANGELOG-V1.2.6.md' "$T/d.txt" && ok "dry run lists the V1.2.6 files" || bad "dry list: $(cat "$T/d.txt")"
UP >"$T/u1.txt" 2>&1 || { bad "upgrade exit"; tail -20 "$T/u1.txt"; }
grep -q "Detected V1.2.5: skipping V1.2 through V1.2.5 (already applied). Applying V1.2.6." "$T/u1.txt" \
  && ok "from V1.2.5: earlier upgrades skipped" || bad "detect: $(head "$T/u1.txt")"
cmp -s "$LX/liberalis-dgpu-cutoff" "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" \
  && cmp -s "$B/usr/bin/liberalis-power-gui" "$UR/usr/bin/liberalis-power-gui" \
  && ok "V1.2.6 cutoff and Power app installed" || bad "files not installed"
grep -q '^BUILD_ID="v1.2.6.4"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2.6"$' "$UR/etc/os-release" && ok "os-release v1.2.6.4" || bad "os-release after upgrade"
[ "$(cat "$UR/etc/liberalis/dgpu-cutoff")" = on ] && grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" \
  && ok "cutoff setting and undervolt kept" || bad "settings changed"
UP >"$T/u2.txt" 2>&1 || bad "second run exit"
grep -q "Summary: 0 new, 0 updated" "$T/u2.txt" && ok "second run: nothing to do" || { bad "not idempotent"; grep -E "new     |update  |Summary" "$T/u2.txt"; }
snap "$UR" >"$T/b.txt"; RB --dry-run >"$T/r0.txt" 2>&1 || bad "rollback dry exit"
snap "$UR" >"$T/a.txt"; cmp -s "$T/b.txt" "$T/a.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry changed things"
RB >"$T/r1.txt" 2>&1 || { bad "rollback exit"; tail -20 "$T/r1.txt"; }
grep -q '^BUILD_ID="v1.2.5"$' "$UR/etc/os-release" && grep -q 'v1.2.5-stand-in' "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" \
  && [ ! -f "$UR/usr/share/doc/liberalis-release/CHANGELOG-V1.2.6.md" ] \
  && ok "rollback: back to V1.2.5 files, new docs removed" || bad "rollback: $(grep BUILD_ID "$UR/etc/os-release") $(cat "$T/r1.txt")"
echo "== 9a. upgrade from v1.2.6 installs hotfix files and enables pre-shutdown"
mk_root "$UR" v1.2.6
mkdir -p "$T/dgpu/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable"
echo 0 >"$T/dgpu/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value"
UP126() { env LIBERALIS_UPGRADE_PKGS="tuned iw psmisc" LIBERALIS_POWER_SYSFS="$T/dgpu/sys" LIBERALIS_UPGRADE_ROOT="$UR" "$ROOT/scripts/liberalis-upgrade-1.2.6.sh" "$@"; }
RB126() { env LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$T/dgpu/sys" "$ROOT/scripts/liberalis-rollback-1.2.6.sh" "$@"; }
UP126 >"$T/h1.txt" 2>&1 || { bad "v1.2.6 upgrade exit"; tail -20 "$T/h1.txt"; }
missing=""
for f in \
    usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service \
    usr/lib/systemd/system/liberalis-dgpu-resume-settle.service \
    usr/libexec/liberalis/liberalis-power-session \
    usr/lib/systemd/user/liberalis-power-session.service \
    usr/lib/liberalis/included-hotfixes \
    usr/lib/systemd/system-preset/80-liberalis.preset \
    usr/lib/systemd/user-preset/80-liberalis.preset \
    usr/lib/systemd/system-sleep/liberalis-power-source \
    usr/libexec/liberalis/liberalis-dgpu-cutoff \
    usr/bin/liberalis-power
do
    [ -e "$UR/$f" ] || missing="$missing $f"
done
[ -z "$missing" ] && ok "v1.2.6 upgrade installed every 1.2.6.1-1.2.6.4 file" || bad "missing after upgrade:$missing"
grep -q 'systemctl enable --now liberalis-dgpu-pre-shutdown.service' "$T/h1.txt" \
  && ok "v1.2.6 upgrade attempts enable --now of pre-shutdown" || bad "enable not attempted: $(cat "$T/h1.txt")"
RB126 >"$T/h2.txt" 2>&1 || { bad "v1.2.6 rollback exit"; tail -20 "$T/h2.txt"; }
dis_l=$(grep -n 'disable --now liberalis-dgpu-pre-shutdown.service' "$T/h2.txt" | head -n1 | cut -d: -f1)
rm_l=$(grep -n 'remove  /usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service' "$T/h2.txt" | head -n1 | cut -d: -f1)
[ -n "$dis_l" ] && [ -n "$rm_l" ] && [ "$dis_l" -lt "$rm_l" ] \
  && [ ! -e "$UR/usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service" ] \
  && ok "rollback disables pre-shutdown before removing the unit" || bad "rollback order dis=$dis_l rm=$rm_l: $(cat "$T/h2.txt")"
[ ! -L "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service" ] \
  && [ ! -e "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service" ] \
  && grep -q 'PRE_SHUTDOWN_ENABLED=disabled' "$UR/var/lib/liberalis/upgrade-1.2.6.rolled-back-"*/pre-upgrade.env \
  && ok "rollback disables pre-shutdown when it was not enabled before the upgrade" \
  || bad "not-previously-enabled rollback: $(grep PRE_SHUTDOWN "$UR"/var/lib/liberalis/upgrade-1.2.6*/pre-upgrade.env 2>/dev/null; ls "$UR/etc/systemd/system/multi-user.target.wants" 2>/dev/null)"

echo "== 9a2. pre-enabled pre-shutdown unit stays enabled across upgrade and rollback"
mk_root "$UR" v1.2.6
mkdir -p "$UR/usr/lib/systemd/system" "$UR/etc/systemd/system/multi-user.target.wants"
cp "$B/usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service" "$UR/usr/lib/systemd/system/"
ln -sfn /usr/lib/systemd/system/liberalis-dgpu-pre-shutdown.service \
  "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service"
UP126 >"$T/h3.txt" 2>&1 || { bad "pre-enabled upgrade exit"; tail -20 "$T/h3.txt"; }
grep -q 'PRE_SHUTDOWN_ENABLED=enabled' "$UR/var/lib/liberalis/upgrade-1.2.6/pre-upgrade.env" \
  && ok "upgrade saved pre-shutdown is-enabled=enabled" || bad "saved enable state: $(cat "$UR/var/lib/liberalis/upgrade-1.2.6/pre-upgrade.env" 2>/dev/null)"
RB126 >"$T/h4.txt" 2>&1 || { bad "pre-enabled rollback exit"; tail -20 "$T/h4.txt"; }
[ -L "$UR/etc/systemd/system/multi-user.target.wants/liberalis-dgpu-pre-shutdown.service" ] \
  && grep -q 'systemctl enable --now liberalis-dgpu-pre-shutdown.service' "$T/h4.txt" \
  && ok "rollback re-enables pre-shutdown when it was enabled before the upgrade" \
  || bad "pre-enabled rollback: $(cat "$T/h4.txt")"

echo "== 9b. upgrade 1.2.6 straight from V1.1 (chains through 1.2.5)"
mk_root "$UR" v1.1
UP >"$T/c1.txt" 2>&1 || { bad "chained exit"; tail -20 "$T/c1.txt"; }
grep -q 'Detected V1.1: applying earlier upgrades through V1.2.5 first, then V1.2.6.' "$T/c1.txt" \
  && grep -q '^BUILD_ID="v1.2.6.4"$' "$UR/etc/os-release" && [ -x "$UR/usr/libexec/liberalis/liberalis-dgpu-cutoff" ] \
  && ok "V1.1 -> V1.2.6 in one run" || bad "chain: $(grep -E 'Detected|BUILD' "$T/c1.txt" "$UR/etc/os-release")"
UP >"$T/c2.txt" 2>&1
grep -q "Summary: 0 new, 0 updated" "$T/c2.txt" && ok "chained second run: nothing to do" || bad "chained second run: $(grep -E 'new     |update  |Summary' "$T/c2.txt")"

echo "== 10. review fixes (C1, C2, H1-H4, M1-M6, L3-L6)"
CO="$LX/liberalis-dgpu-cutoff"
# C1: Liberalis never writes a PCI remove; the cut only polls for the firmware eject.
! grep -qE '^pci_remove\(\)|pci_remove "|/remove"' "$CO" && ok "C1: no PCI remove left in the cutoff" || bad "C1: a PCI remove is still there"
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_NO_EJECT=1 DG apply 2>&1)
[ -d "$GPUDIR" ] && echo "$out" | grep -q 'waiting for the firmware to eject' && ok "C1: GPU not ejected: it is left on the bus (not removed by us)" || bad "C1 behaviour: $out"
# C2: a rescan child never inherits the lock fd; a hung rescan does not keep the lock.
fresh; DG enable >/dev/null 2>&1
echo 1 >"$(ATTRF)"; rm -rf "$F/sys/bus/pci/devices/0000:64:00."*; : >"$F/state/dgpu-cutoff-active"
cat >"$T/rescan-hang" <<'RH'
#!/bin/bash
[ -e /proc/self/fd/9 ] && echo has-fd9 >>"$(dirname "$0")/fd9.log"
ls -l /proc/$$/fd 2>/dev/null | grep -q 'dgpu-cutoff.lock' && echo has-lock >>"$(dirname "$0")/fd9.log"
sleep 20
RH
chmod +x "$T/rescan-hang"; rm -f "$T/fd9.log"
t0=$(date +%s)
LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-hang" LIBERALIS_DGPU_RESCAN_TIMEOUT=1 LIBERALIS_DGPU_RESCAN_TRIES=1 LIBERALIS_DGPU_PASSIVE_WAIT=0 DG restore >/dev/null 2>&1
out=$(LIBERALIS_DGPU_LOCK_WAIT=2 DG apply 2>&1); t1=$(date +%s)
[ ! -s "$T/fd9.log" ] && ok "C2: the rescan child has no lock fd" || bad "C2: child inherited the lock: $(cat "$T/fd9.log")"
! echo "$out" | grep -q 'lock is still busy' && [ $((t1 - t0)) -lt 8 ] && ok "C2: the next run gets the lock while the rescan still hangs" || bad "C2 lock kept: $out"
pkill -f "$T/rescan-hang" 2>/dev/null || true
fresh; DG enable >/dev/null 2>&1
( flock 8; sleep 6 ) 8>"$F/run/dgpu-cutoff.lock" &
hp=$!; sleep 0.5
t0=$(date +%s); out=$(LIBERALIS_DGPU_LOCK_WAIT=1 DG sleep-pre 2>&1); rc=$?; t1=$(date +%s)
[ "$rc" -eq 0 ] && [ $((t1 - t0)) -lt 4 ] && echo "$out" | grep -q 'lock is still busy; skipping this run (sleep-pre)' \
  && ok "C2: a busy lock is waited for a bounded time, then skipped" || bad "C2 bounded: rc=$rc $((t1 - t0))s $out"
grep -q 'dgpu_lock 20 25' "$CO" && ok "C2: sleep-pre and shutdown wait at most 20 s" || bad "C2: no short wait"
wait "$hp" 2>/dev/null
# H1: a cardwired that fuser still reports (started again by someone) blocks the cut.
fresh; DG enable >/dev/null 2>&1; unplug; holder 1758 cardwired
out=$(LIBERALIS_DGPU_TEST_RESPAWN=1 FAKE_FUSER_PIDS="1758" DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'still open by cardwired(1758)' && ok "H1: a live cardwired on the GPU blocks the cut" || bad "H1: $out"
# H2/L5: no 15 s wait for runtime suspend between the holder check and the write.
fresh; DG enable >/dev/null 2>&1; unplug; echo active >"$GPUDIR/power/runtime_status"
t0=$(date +%s); out=$(LIBERALIS_DGPU_SETTLE=15 DG apply 2>&1); t1=$(date +%s)
[ "$(ATTR)" = 1 ] && [ $((t1 - t0)) -lt 6 ] && ok "H2/L5: awake GPU: cut without waiting ($((t1 - t0))s)" || bad "H2: $((t1 - t0))s $out"
# H3: the eject hangs in the kernel: no retry, no 0 write, no services, reboot recommended.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_EJECT_STUCK=1 DG apply 2>&1); rc=$?
[ "$rc" -ne 0 ] && [ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'eject is stuck in the kernel' \
  && ! echo "$out" | grep -qE 'retrying the firmware write|fully restoring|writing dgpu_disable=0' \
  && ok "H3: stuck eject: GPU left alone (dgpu_disable stays 1, no retry, no restore)" || bad "H3: rc=$rc $out"
echo "$out" | grep -q 'not starting cardwired.service: a kernel task is stuck' && [ "$(ST reboot_recommended)" = yes ] \
  && ok "H3: cardwired not started on a half-removed GPU; reboot recommended" || bad "H3 cardwired: $out"
grep -q 'cutoff stuck: reboot recommended' "$F/state/dgpu-cutoff.last" && ok "H3: last result says reboot" || bad "H3 last"
# H4: time limits on D-Bus/CLI, longer unit timeouts, SIGTERM undoes a half-done cut.
grep -q '^BUS_TMO=(--timeout=2)$' "$CO" && grep -q 'cw_cli() { timeout 5 ' "$CO" && ! grep -qE '^\s+"\$CW_CLI" ' "$CO" \
  && ok "H4: every busctl/CLI call is time-limited" || bad "H4 timeouts"
for u in liberalis-power-source liberalis-dgpu-retry liberalis-dgpu-after-graphical; do
    grep -q '^TimeoutStartSec=300$' "$B/usr/lib/systemd/system/$u.service" && ok "H4/M-D: $u.service TimeoutStartSec=300" || bad "H4 $u"
done
fresh; DG enable >/dev/null 2>&1; unplug
FAKE_FUSER_WHEN="$F/state/cardwired.stopped-by-cutoff" FAKE_FUSER_HANG=30 setsid "$LX/liberalis-dgpu-cutoff" apply >"$T/term.log" 2>&1 &
ap=$!
for _ in $(seq 50); do [ -e "$F/state/cardwired.stopped-by-cutoff" ] && break; sleep 0.1; done
sleep 0.5; kill -TERM -- -"$ap" 2>/dev/null; wait "$ap" 2>/dev/null
grep -q 'the cut did not finish; putting the GPU services and Cardwire back' "$T/term.log" && [ "$(PROP Mode.Mode)" = "u 1" ] \
  && [ ! -e "$F/state/cardwired.stopped-by-cutoff" ] && [ "$(ATTR)" = 0 ] \
  && ok "H4: killed mid-cut (SIGTERM): Cardwire back to Hybrid, cardwired started" || bad "H4 trap: mode $(PROP Mode.Mode) $(cat "$T/term.log")"
# M1: plugged in while the cut runs: the run acts again for AC.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(FAKE_FUSER_WHEN="$F/state/cardwired.stopped-by-cutoff" FAKE_FUSER_PLUG="$F/sys/class/power_supply/ACAD/online" DG apply 2>&1)
echo "$out" | grep -q 'the power source changed during this run (now AC); acting again' && [ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] \
  && ok "M1: plug-in during a cut is not lost: GPU back on AC" || bad "M1: $out"
# M2: a holder that will not go away blocks before anything is touched.
fresh; DG enable >/dev/null 2>&1; unplug; holder 2823 kwin_wayland
out=$(FAKE_FUSER_PIDS="2823" DG apply 2>&1)
! echo "$out" | grep -qE 'switched to Integrated|stopping cardwired' && echo "$out" | grep -q 'still open by kwin_wayland(2823)' \
  && ok "M2: KWin on the GPU: retry later without touching Cardwire or services" || bad "M2: $out"
# M3: a kernel framebuffer on the NVIDIA GPU blocks the cut.
fresh; DG enable >/dev/null 2>&1; unplug
mkdir -p "$F/sys/class/graphics/fb0"; ln -s "$GPUDIR" "$F/sys/class/graphics/fb0/device"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'kernel-fbdev(fb0)' && ok "M3: NVIDIA fbdev blocks the cut" || bad "M3: $out"
# M4: the already-off branch reads the rail.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1
out=$(DG apply 2>&1)
echo "$out" | grep -q 'dGPU already off (dgpu_disable=1, power rail off)' && ok "M4: already off: rail read back" || bad "M4: $out"
# M5: asusd enabled but not started yet during boot: no write.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_ASUSD_STATE=pending DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'waiting for asusd.service to finish starting' && ok "M5: asusd not started yet: no firmware write" || bad "M5: $out"
# M6: plugged in while asleep: the restore also waits ~20 s after resume.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
date +%s >"$F/run/resumed-at"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && echo "$out" | grep -q 'just resumed: bringing the GPU back in ~20s' && ok "M6: restore right after resume is delayed" || bad "M6: $out"
echo $(( $(date +%s) - 25 )) >"$F/run/resumed-at"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ -d "$GPUDIR" ] && ok "M6: after the delay the GPU comes back" || bad "M6 later: $out"
# A bare "return" inside a function called from the EXIT trap returns the
# trap's status (143), not the test's: none may be left.
! grep -qE '^\s*return\s*$' "$CO" && ok "no bare return (trap-safe exit codes)" || bad "bare return left"
# L3: root status uses its own cache folder per run.
grep -q 'mktemp -d "$RUN_DIR/cw-prop-cache.XXXXXX"' "$CO" && ok "L3: per-run Cardwire cache folder" || bad "L3"
# L4: a failed 1 write (value still 0): no 0 write.
fresh; DG enable >/dev/null 2>&1; unplug; : >"$F/state/fail-attr-set"
out=$(DG apply 2>&1)
echo "$out" | grep -q 'dgpu_disable is already 0' && ! echo "$out" | grep -q 'writing dgpu_disable=0' && ok "L4: nothing written when dgpu_disable is already 0" || bad "L4: $out"
# L6: rescan_store/remove_store only count in D state.
fresh; DG enable >/dev/null 2>&1; unplug
holder 3100 udisksd; printf '[<0>] remove_store+0x20/0x40\n[<0>] kernfs_fop_write_iter+0x178/0x200\n' >"$T/proc/3100/stack"; echo "3100 (udisksd) S 1 0 0" >"$T/proc/3100/stat"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && [ "$(ST reboot_recommended)" = no ] && ok "L6: remove_store in a sleeping (S) task is not 'stuck'" || bad "L6 S: $out"
fresh; DG enable >/dev/null 2>&1; unplug
stuck 3100 bash "[<0>] remove_store+0x20/0x40
[<0>] kernfs_fop_write_iter+0x178/0x200"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ "$(ST reboot_recommended)" = yes ] && ok "L6: remove_store in D state is stuck" || bad "L6 D: $out"

echo "== 11. second-pass review fixes (H-A..H-C, M-A..M-D, L1-L9)"
# H-A: the 1 write took, the eject is still running (not stuck yet): nothing reopens the GPU.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_EJECT_SLOW=1 DG apply 2>&1); rc=$?
[ "$rc" -ne 0 ] && echo "$out" | grep -q 'not starting the GPU services or cardwired: the eject is still running' \
  && ! echo "$out" | grep -qE 'starting cardwired.service again|restarting cardwired|Cardwire: back to' \
  && [ -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "H-A: eject still running: cardwired and services stay stopped" || bad "H-A: rc=$rc $out"
[ "$(ST reboot_recommended)" = yes ] && ST reboot_recommended_detail | grep -q 'kacpi_hotplug(2701)' && ok "H-A: still in hot-plug after the wait: reboot recommended" || bad "H-A flag: $(DG status)"
# H-A: the eject finished on its own (GPU stayed, nothing in hot-plug): normal restore.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_EJECT_SLOW=finish DG apply 2>&1)
echo "$out" | grep -q 'restarting cardwired.service now that the NVIDIA GPU is back' && [ ! -e "$F/state/cardwired.stopped-by-cutoff" ] \
  && [ "$(ATTR)" = 0 ] && [ "$(ST reboot_recommended)" = no ] && ok "H-A: eject settled: GPU back, cardwired started, no reboot flag" || bad "H-A finish: $out"
# H-B: killed after the write (state 2): the trap starts nothing.
cat >"$T/rescan-slow" <<'RH'
#!/bin/bash
[ "${LIBERALIS_DGPU_RESCAN_PORT:-}" = hotadd ] && sleep 30
exit 0
RH
chmod +x "$T/rescan-slow"
fresh; DG enable >/dev/null 2>&1; unplug
LIBERALIS_DGPU_TEST_EJECT_SLOW=finish LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-slow" setsid "$LX/liberalis-dgpu-cutoff" apply >"$T/term2.log" 2>&1 &
ap=$!
for _ in $(seq 50); do grep -q 'fully restoring' "$T/term2.log" 2>/dev/null && break; sleep 0.1; done
sleep 0.5; [ -e "$F/run/cut-critical" ] && crit=yes || crit=no
kill -TERM -- -"$ap" 2>/dev/null; wait "$ap" 2>/dev/null
grep -q 'the cut was interrupted after dgpu_disable=1' "$T/term2.log" && ! grep -qE 'putting the GPU services|starting cardwired' "$T/term2.log" \
  && [ -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "H-B: killed during the eject: nothing restarted" || bad "H-B: $(cat "$T/term2.log")"
[ "$crit" = yes ] && [ ! -e "$F/run/cut-critical" ] && ok "H-C: critical marker set during the eject, removed by the trap" || bad "H-C marker: crit=$crit"
# H-C: sleep-pre waits longer while a cut is in the eject.
fresh; DG enable >/dev/null 2>&1; : >"$F/run/cut-critical"
( flock 8; sleep 3 ) 8>"$F/run/dgpu-cutoff.lock" &
hp=$!; sleep 0.5
out=$(LIBERALIS_DGPU_LOCK_WAIT=1 LIBERALIS_DGPU_LOCK_EXTRA=5 DG sleep-pre 2>&1)
echo "$out" | grep -q 'a cut is in the firmware eject right now; waiting up to 5s more' && echo "$out" | grep -q 'acquired the dGPU cutoff lock' \
  && [ ! -e "$F/run/cut-critical" ] && ok "H-C: sleep-pre waits for a cut in the eject" || bad "H-C: $out"
wait "$hp" 2>/dev/null
grep -n 'set_cut_state 2' "$CO" | head -n 1 | grep -q . && awk '/set_cut_state 2$/{a=NR} /attr_set 1 && wrote=1/{b=NR} END{exit !(a && b && a < b)}' "$CO" \
  && ok "H-C: critical section starts before the write" || bad "H-C order"
# M-A: GPU services only once the GPU is back.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
echo nvidia-powerd.service >"$F/run/dgpu-stopped-services"
LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply >/dev/null 2>&1
[ -s "$F/run/dgpu-stopped-services" ] && ok "M-A: GPU not back: services not started (kept for later)" || bad "M-A: started with no GPU"
# The GPU shows up late; a restore then clears the flag (M-B) and starts them.
LIBERALIS_POWER_SYSFS="$F/sys" "$T/rescan"
out=$(DG restore 2>&1)
[ ! -e "$F/run/dgpu-stopped-services" ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'reboot no longer needed' \
  && ok "M-A/M-B: GPU back late: flag cleared, services started then" || bad "M-A later: $out"
awk '/gpu=\$\(wait_gpu_back\)/{w=NR} /start_nv_services/{if(w && !s && NR>w) s=NR} END{exit !(w && s && s-w < 9)}' "$CO" \
  && ok "M-A: start_nv_services follows wait_gpu_back" || bad "M-A order"
# M-B: a flag with a GPU that does not match dgpu_disable stays.
fresh; DG enable >/dev/null 2>&1; unplug; echo 1 >"$(ATTRF)"
printf 'kernel task stuck in PCI hot-plug: x\n' >"$F/run/reboot-recommended"
DG apply >/dev/null 2>&1
[ "$(ST reboot_recommended)" = yes ] && ok "M-B: half state (1 + GPU on the bus): flag kept" || bad "M-B kept"
# M-C: what to do if the reboot hangs.
grep -q 'hold the power button for 10 s' "$CO" && ok "M-C: reboot text says what to do if the screen stays black" || bad "M-C"
# M-D: the trap never blocks; lock wait + cut fit the unit limits.
grep -q 'systemctl start --no-block cardwired.service' "$CO" && grep -q '^TimeoutStopSec=45$' "$B/usr/lib/systemd/system/liberalis-power-source.service" \
  && grep -q 'dgpu_lock 30$' "$CO" && ok "M-D: fast trap starts, TimeoutStopSec=45, apply lock wait 30 s" || bad "M-D"
# L1: asusd is settled before the final check; a restart in between writes nothing.
awk '/^cut_off\(\)/{c=1} c && /^}/{c=0} c && /if ! wait_asusd; then/{w=NR} c && /why=\$\(strict_holders\); case/{s=NR} END{exit !(w && s && w < s)}' "$CO" \
  && grep -q 'asusd.service restarted right before the write' "$CO" && ok "L1: asusd checked before the final holder check" || bad "L1"
# L2: "cannot check" at the pre-check touches nothing.
grep -A2 'strict_holders "cardwired nvidia-powerd nvidia-persiste"); case' "$CO" | grep -q 'cannot check' && ok "L2: pre-check handles exit 2" || bad "L2"
# L3: fbdev counts even with no NVIDIA device nodes.
fresh; DG enable >/dev/null 2>&1; unplug
rm -f "$F/dev/nvidia"[0-9]*; for c in "$F"/sys/class/drm/card*; do [ -e "$F/dev/dri/${c##*/}" ] && rm -f "$F/dev/dri/${c##*/}"; done; rm -f "$F/dev/dri/renderD"*
mkdir -p "$F/sys/class/graphics/fb0"; ln -s "$GPUDIR" "$F/sys/class/graphics/fb0/device"
out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && echo "$out" | grep -q 'kernel-fbdev(fb0)' && ok "L3: fbdev blocks with no device nodes" || bad "L3: $out"
# L4, L5, L7, L8, L9 (source checks)
grep -q 'recorded first: a stop that times out' "$CO" && ok "L4: a service is recorded before it is stopped" || bad "L4"
grep -q 'timeout 20 "$tdp" reapply 9>&-' "$CO" && grep -q 'cw_cli() { timeout 5 "$CW_CLI" "$@" 9>&-; }' "$CO" && ok "L5: TDP reapply and Cardwire CLI drop the lock fd" || bad "L5"
! grep -qE 'Restore always writes 0|Firmware write errors are retried with backoff' "$CO" && ok "L7: header matches the code" || bad "L7"
! grep -q 'stuck=1' "$CO" && ok "L8: unused variable gone" || bad "L8"
grep -q "trap 'exit 143' TERM INT HUP" "$CO" && ok "L9: plain TERM trap" || bad "L9"
# L6: apply that cannot get the lock re-arms the retry.
fresh; DG enable >/dev/null 2>&1
( flock 8; sleep 3 ) 8>"$F/run/dgpu-cutoff.lock" &
hp=$!; sleep 0.5
out=$(LIBERALIS_DGPU_LOCK_WAIT=1 DG apply 2>&1)
echo "$out" | grep -q 'dGPU cutoff waiting: another dGPU cutoff run held the lock' && ok "L6: a skipped apply re-arms the retry" || bad "L6: $out"
wait "$hp" 2>/dev/null

echo "== 12. third- and fourth-pass review fixes (M1-M3, L1-L4; M-1, M-2, L-1..L-5)"
# M1: the GPU services wait for the NVIDIA driver (bound + /dev/nvidia0), then nvidia-powerd is checked.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
echo nvidia-powerd.service >"$F/run/dgpu-stopped-services"
out=$(DG apply 2>&1)
[ ! -e "$F/run/dgpu-stopped-services" ] && ! echo "$out" | grep -q 'driver is not ready' && ! echo "$out" | grep -q 'starting it once more' \
  && ok "M1: driver ready: services started, nvidia-powerd still running" || bad "M1 ready: $out"
# The firmware hot-add stand-in brings the GPU back bound to nvidia (a real
# symlink); NV_PROBED=1 also creates /proc/driver/nvidia/gpus/<addr>.
cat >"$T/rescan-nv" <<'RN'
#!/bin/bash
s=$LIBERALIS_POWER_SYSFS
[ "$(cat "$s/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value")" = 0 ] || exit 0
g="$s/bus/pci/devices/0000:64:00.0"; mkdir -p "$g/power" "$s/bus/pci/drivers/nvidia"
echo 0x10de >"$g/vendor"; echo 0x030000 >"$g/class"; echo suspended >"$g/power/runtime_status"
ln -sfn "$s/bus/pci/drivers/nvidia" "$g/driver"
[ "${NV_PROBED:-}" = 1 ] && mkdir -p "$LIBERALIS_DGPU_PROC/driver/nvidia/gpus/0000:64:00.0"
exit 0
RN
chmod +x "$T/rescan-nv"
# (pass 4, L-2) bound to nvidia but not probed yet (no /proc entry): not ready, bounded, then on.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
echo nvidia-powerd.service >"$F/run/dgpu-stopped-services"
out=$(LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-nv" LIBERALIS_DGPU_TEST_POWERD=inactive DG apply 2>&1)
echo "$out" | grep -q 'the NVIDIA driver is not ready after 0s (driver: .*/nvidia, /proc/driver/nvidia/gpus/0000:64:00.0: no); going on anyway' \
  && [ ! -e "$F/run/dgpu-stopped-services" ] && ok "L-2: nvidia bound but not probed: waited (bounded), then started" || bad "L-2 not probed: $out"
echo "$out" | grep -q 'nvidia-powerd exited right after the start; starting it once more' && ok "M1: nvidia-powerd that exited is started once more" || bad "M1 recheck: $out"
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
out=$(NV_PROBED=1 LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-nv" DG apply 2>&1)
[ -d "$GPUDIR" ] && ! echo "$out" | grep -q 'driver is not ready' && ok "L-2: nvidia bound and probed (/proc entry): ready" || bad "L-2 probed: $out"
! grep -q 'DEV/nvidia0' "$CO" && ok "L-2: /dev/nvidia0 is no longer a readiness signal" || bad "L-2 dev check left"
# (pass 4, M-1) nothing stopped by us (Cardwire stopped nvidia-powerd): still waits, still rechecks.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug; rm -f "$F/run/dgpu-stopped-services"
out=$(LIBERALIS_DGPU_TEST_RESCAN="$T/rescan-nv" LIBERALIS_DGPU_TEST_POWERD=inactive DG apply 2>&1)
echo "$out" | grep -q 'driver is not ready' && echo "$out" | grep -q 'starting it once more' \
  && ok "M-1: empty stopped list: driver wait and powerd recheck still run" || bad "M-1 empty: $out"
awk '/driver is not ready/{w=NR} /restarting cardwired.service now that/{if(!r) r=NR} END{exit !(w && r && w < r)}' <<<"$out" \
  && ok "M-1: driver wait comes before cardwired is restarted" || bad "M-1 order: $out"
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
out=$(LIBERALIS_DGPU_TEST_POWERD_ENABLED=0 LIBERALIS_DGPU_TEST_POWERD=inactive DG apply 2>&1)
! echo "$out" | grep -q 'starting it once more' && ok "M-1: nvidia-powerd not enabled: no recheck" || bad "M-1 not enabled: $out"
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
out=$(LIBERALIS_DGPU_TEST_POWERD=inactive DG sleep-pre 2>&1)
[ "$(ATTR)" = 0 ] && ! echo "$out" | grep -q 'starting it once more' && ok "M-1: no powerd recheck right before a suspend" || bad "M-1 sleep-pre: $out"
# M1: a real driver symlink must point at nvidia.
fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; plug
LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply >/dev/null 2>&1
mkdir -p "$F/sys/bus/pci/drivers/nouveau" "$F/sys/bus/pci/drivers/nvidia" "$GPUDIR/power"
echo 0x10de >"$GPUDIR/vendor"; echo 0x030000 >"$GPUDIR/class"; ln -sfn "$F/sys/bus/pci/drivers/nouveau" "$GPUDIR/driver"
echo nvidia-powerd.service >"$F/run/dgpu-stopped-services"
out=$(DG restore 2>&1)
echo "$out" | grep -q 'the NVIDIA driver is not ready after 0s (driver: .*nouveau' && ok "M1: GPU bound to another driver is not 'ready'" || bad "M1 nouveau: $out"
grep -q 'start_nv_services_when_ready "$gpu"' "$CO" && [ "$(grep -c 'start_nv_services_when_ready "$gpu"' "$CO")" -ge 3 ] \
  && ok "M1: every after-the-GPU-is-back start waits for the driver" || bad "M1 sites"
# M2: two failed cuts after the write per boot, then no more automatic writes until a plug cycle.
fresh; DG enable >/dev/null 2>&1; unplug
LIBERALIS_DGPU_TEST_EJECT_SLOW=finish DG apply >/dev/null 2>&1
out=$(LIBERALIS_DGPU_TEST_EJECT_SLOW=finish DG apply 2>&1)
echo "$out" | grep -q 'the cut failed twice this boot' && grep -q 'the cut failed twice this boot; retried after next reboot or plug cycle' "$F/state/dgpu-cutoff.last" \
  && ok "M2: second failure stops automatic retries" || bad "M2 second: $out"
out=$(DG apply 2>&1)
echo "$out" | grep -q 'dGPU cutoff skipped: the cut failed twice this boot' && ! echo "$out" | grep -q 'writing dgpu_disable=1' && [ "$(ATTR)" = 0 ] \
  && ok "M2: no third firmware write" || bad "M2 third: $out"
plug; DG apply >/dev/null 2>&1; unplug
out=$(DG apply 2>&1)
[ ! -e "$F/run/dgpu-cut-failures" ] && [ "$(ATTR)" = 1 ] && ok "M2: a plug cycle resets the count; the next cut runs" || bad "M2 reset: $out"
fresh; DG enable >/dev/null 2>&1; unplug
LIBERALIS_DGPU_TEST_EJECT_SLOW=finish DG apply >/dev/null 2>&1; DG apply >/dev/null 2>&1
[ ! -e "$F/run/dgpu-cut-failures" ] && [ "$(ATTR)" = 1 ] && ok "M2: a successful cut resets the count" || bad "M2 success reset: $(cat "$F/run/dgpu-cut-failures" 2>/dev/null)"
# M3: the eject is still running: no 0 write at all.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_EJECT_SLOW=1 DG apply 2>&1)
echo "$out" | grep -q 'not writing dgpu_disable=0 and not starting' && ! echo "$out" | grep -q 'writing dgpu_disable=0$' && [ "$(ATTR)" = 1 ] \
  && ok "M3: hot-plug never went quiet: nothing written (dgpu_disable stays 1)" || bad "M3: $out"
# L1 + L2: the 0 write failed (GPU on the bus, dgpu_disable 1): cardwired stays down, message says so.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_TEST_NO_EJECT=1 LIBERALIS_DGPU_TEST_FAIL_ZERO=1 DG apply 2>&1)
echo "$out" | grep -q 'dgpu_disable is still 1 (the 0 write failed); leaving cardwired' && echo "$out" | grep -q 'not starting cardwired.service: the firmware still has the GPU switched off' \
  && [ -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "L1: dgpu_disable still 1: cardwired kept down" || bad "L1: $out"
grep -q 'dgpu_disable=0 could not be written' "$F/state/dgpu-cutoff.last" && ! grep -q 'eject is still running' "$F/state/dgpu-cutoff.last" \
  && ok "L2: the last result names the real failure" || bad "L2: $(cat "$F/state/dgpu-cutoff.last")"
# (pass 4, M-2) a failure that sets "reboot recommended" counts too.
fresh; DG enable >/dev/null 2>&1; unplug
LIBERALIS_DGPU_TEST_EJECT_SLOW=1 DG apply >/dev/null 2>&1
[ "$(cat "$F/run/dgpu-cut-failures" 2>/dev/null)" = 1 ] && ok "M-2: flagged failure (eject still running) is counted" || bad "M-2 count: $(cat "$F/run/dgpu-cut-failures" 2>/dev/null)"
# The eject finishes late, the flag clears itself; the next failure hits the limit.
rm -rf "$T/proc/2701"; echo 0 >"$(ATTRF)"
out=$(LIBERALIS_DGPU_TEST_EJECT_SLOW=finish DG apply 2>&1)
echo "$out" | grep -q 'reboot no longer needed' && echo "$out" | grep -q 'the cut failed twice this boot' \
  && ok "M-2: flag cleared later does not reset the limit" || bad "M-2 limit: $out"
out=$(DG apply 2>&1)
! echo "$out" | grep -q 'writing dgpu_disable=1' && ok "M-2: no further write after the limit" || bad "M-2 third: $out"
# (pass 4, L-4) enable resets the count.
DG enable >/dev/null 2>&1
[ ! -e "$F/run/dgpu-cut-failures" ] && ok "L-4: enable clears the failed-cut count" || bad "L-4 enable"
# (pass 4, L-3) the limit text follows LIBERALIS_DGPU_MAX_FAILS.
fresh; DG enable >/dev/null 2>&1; unplug
out=$(LIBERALIS_DGPU_MAX_FAILS=1 LIBERALIS_DGPU_TEST_EJECT_SLOW=finish DG apply 2>&1)
echo "$out" | grep -q 'the cut failed once this boot' && ok "L-3: message uses the configured limit" || bad "L-3: $out"
# (pass 4, L-1) state-based: the next run still keeps cardwired down while dgpu_disable=1 and the GPU is on the bus.
fresh; DG enable >/dev/null 2>&1; unplug
LIBERALIS_DGPU_TEST_NO_EJECT=1 LIBERALIS_DGPU_TEST_FAIL_ZERO=1 DG apply >/dev/null 2>&1
out=$(DG apply 2>&1)
[ "$(ATTR)" = 1 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'not starting cardwired.service: the firmware still has the GPU switched off' \
  && [ -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "L-1: next run: cardwired still kept down (half state)" || bad "L-1 next run: $out"
plug; out=$(DG apply 2>&1)
[ "$(ATTR)" = 0 ] && [ ! -e "$F/state/cardwired.stopped-by-cutoff" ] && ok "L-1: once the 0 write works, cardwired starts again" || bad "L-1 release: $out"
! grep -q 'HOLD_CARDWIRED' "$CO" && ok "L-1: no run-local hold left" || bad "L-1 hold left"
grep -q 'FCR_MSG=""   # (pass 4, L-5)' "$CO" && ok "L-5: FCR_MSG reset first" || bad "L-5"
# L3, L4 (source checks)
grep -q 'timeout 10 systemctl try-restart --no-block cardwired.service' "$CO" && ! grep -q 'sysctl_ try-restart cardwired' "$CO" \
  && ok "L3: Cardwire file fallback never blocks" || bad "L3"
for u in liberalis-dgpu-retry liberalis-dgpu-after-graphical; do
    grep -qE '^After=.*liberalis-dgpu-cutoff\.service' "$B/usr/lib/systemd/system/$u.service" && ok "L4: $u.service ordered after the cutoff unit" || bad "L4 $u"
done

echo "== 13. restore fallback: root-port wake (field failure 23:10), pass-5 L-A..L-C"
PORTD="$F/sys/bus/pci/devices/0000:00:03.1"
port() {  # fake GPP9 root port: <control> <runtime_status>
    mkdir -p "$PORTD/power"; echo "$1" >"$PORTD/power/control"; echo "$2" >"$PORTD/power/runtime_status"
}
cutnow() { fresh; DG enable >/dev/null 2>&1; unplug; DG apply >/dev/null 2>&1; port auto suspended; }
# 23:10 as it happened: the firmware's Bus Check is not serviced (no hot-add), the 0 write times out.
cutnow; [ "$(ATTR)" = 1 ] && [ ! -d "$GPUDIR" ] && ok "fallback setup: cut done, port suspended" || bad "fallback setup"
plug; printf 'DGPU_PORT_WAKE=0\n' >>"$F/etc/liberalis/power.conf"
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_ZERO_ERR=1 DG apply 2>&1)
[ ! -d "$GPUDIR" ] && [ "$(cat "$PORTD/power/control")" = auto ] && ! echo "$out" | grep -q 'fallback 1' \
  && ok "DGPU_PORT_WAKE=0: old behaviour (GPU stays off, port untouched)" || bad "wake off: $out"
echo "$out" | grep -q 'restarting cardwired.service (the NVIDIA GPU is not on the PCI bus' && ! echo "$out" | grep -q 'now that the NVIDIA GPU is back' \
  && ok "field 23:10: no 'GPU is back' cardwired line after a failed restore" || bad "cw_why: $out"
# Same, with the wake (default): the port is resumed after the 0 write, the kernel runs PG00._ON.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_ZERO_ERR=1 DG apply 2>&1); rc=$?
[ "$rc" = 0 ] && [ -d "$GPUDIR" ] && [ "$(cat "$RAIL/status")" = 1 ] && echo "$out" | grep -q 'root port 0000:00:03.1: active, power rail on' \
  && ok "wake: GPU back with no firmware hot-add (root port woken after the 0 write)" || bad "wake: rc=$rc $out"
[ "$(cat "$PORTD/power/control")" = auto ] && [ ! -e "$F/run/dgpu-port-control.saved" ] && ok "wake: power/control back to auto" || bad "wake control"
! grep -qv '^hotadd$' "$T/rescan.log" 2>/dev/null && ok "wake: no PCI rescan" || bad "wake rescan: $(cat "$T/rescan.log")"
! echo "$out" | grep -q 'fallback 1' && ! [ -e "$F/run/reboot-recommended" ] && ok "wake: no fallback, no reboot flag" || bad "wake flag: $out"
# The wake came too early (still UMFG=1): fallback 1 power-cycles the port.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_ZERO_ERR=1 LIBERALIS_DGPU_TEST_PORT_FIRST_NOOP=1 DG apply 2>&1); rc=$?
[ "$rc" = 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'fallback 1: the NVIDIA GPU is back' \
  && ok "fallback 1: runtime-PM power cycle brings the GPU back" || bad "fallback 1: rc=$rc $out"
echo "$out" | grep -q 'writing dgpu_disable=0 once more so the firmware finishes' && ok "fallback: the timed-out 0 write is repeated once with the GPU back" || bad "finish fw: $out"
! grep -qv '^hotadd$' "$T/rescan.log" 2>/dev/null && [ "$(cat "$PORTD/power/control")" = auto ] && ok "fallback 1: no rescan, control restored" || bad "fallback 1 rescan/control"
# Rail on but no link-up: fallback 2, one rescan of the root port only.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_PORT_NO_LINKUP=1 DG apply 2>&1); rc=$?
[ "$rc" = 0 ] && [ -d "$GPUDIR" ] && echo "$out" | grep -q 'fallback 2: the NVIDIA GPU is back' && [ "$(grep -c . "$T/rescan.log")" = 1 ] \
  && [ "$(cat "$T/rescan.log")" = 0000:00:03.1 ] && ok "fallback 2: exactly one rescan, of root port 0000:00:03.1 only" || bad "fallback 2: rc=$rc $(cat "$T/rescan.log" 2>/dev/null) $out"
# The rail never comes on: no rescan, reboot recommended, control restored.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_PORT_NO_POWER=1 DG apply 2>&1); rc=$?
[ "$rc" != 0 ] && [ ! -d "$GPUDIR" ] && echo "$out" | grep -q 'fallback 2 skipped: root port active, power rail off' && [ ! -s "$T/rescan.log" ] \
  && [ -e "$F/run/reboot-recommended" ] && [ "$(cat "$PORTD/power/control")" = auto ] \
  && ok "rail stays off: no rescan, reboot recommended, control restored" || bad "no power: rc=$rc $out"
# A user setting power/control=on is kept.
cutnow; echo on >"$PORTD/power/control"; plug
LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply >/dev/null 2>&1
[ -d "$GPUDIR" ] && [ "$(cat "$PORTD/power/control")" = on ] && ok "saved power/control=on is put back" || bad "control on kept"
# Source checks: bounded writes outside the lock; no fallback with a stuck hot-plug task; wake after the write.
sed -n '/^port_control_write()/,/^}/p' "$CO" | grep -q '9>&-' && grep -q 'PORT_HUNG=1' "$CO" && ok "port writes are bounded and drop the lock" || bad "bounded"
sed -n '/^restore_fallback()/,/^}/p' "$CO" | grep -q 'stuck_kernel_tasks' && ok "fallback refuses with a stuck hot-plug task" || bad "fallback stuck"
grep -q '( sleep "$d"; echo on >"$c" ) 9>&-' "$CO" && ok "real wake runs in the background, during the 0 write" || bad "wake bg"
grep -q '^#DGPU_PORT_WAKE=1' "$B/usr/share/liberalis/power.conf" && ok "DGPU_PORT_WAKE documented in power.conf" || bad "conf doc"
# (pass 5, L-A) at the limit with --no-retry the real reason stays in the last line.
fresh; DG enable >/dev/null 2>&1; unplug
LIBERALIS_DGPU_MAX_FAILS=1 LIBERALIS_DGPU_TEST_EJECT_STUCK=1 DG apply >/dev/null 2>&1
l=$(cat "$F/state/dgpu-cutoff.last" 2>/dev/null)
echo "$l" | grep -q 'the cut failed once this boot' && echo "$l" | grep -q 'cutoff stuck: reboot recommended' && [ "$(echo "$l" | grep -o 'the cut failed' | wc -l)" = 1 ] \
  && ok "L-A: last line keeps the reason and adds the limit" || bad "L-A: $l"
# (pass 5, L-B / L-C)
sed -n '/^nv_powerd_recheck()/,/^}/p' "$CO" | grep -q 'NV_STARTED_AT ))' && bad "L-B: still counts from NV_STARTED_AT" || ok "L-B: recheck waits from cardwire_back"
grep -q 'CMD=boot   # (pass 5, L-C)' "$CO" && sed -n '/^nv_powerd_recheck()/,/^}/p' "$CO" | grep -q '"${CMD:-}" = boot' && ok "L-C: no powerd recheck at boot" || bad "L-C"

echo "== 14. pass-6 review: M-1 (firmware tail), M-2 (shutdown), L-1..L-4"
# M-2: shutdown while the system is stopping: 0 is saved, the port is not woken, no hot-add.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_STOPPING=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG shutdown 2>&1)
[ "$(ATTR)" = 0 ] && [ ! -d "$GPUDIR" ] && [ "$(cat "$PORTD/power/control")" = auto ] && [ "$(cat "$PORTD/power/runtime_status")" = suspended ] \
  && ! echo "$out" | grep -q 'root port 0000:00:03.1' && [ ! -s "$T/rescan.log" ] \
  && ok "M-2: shutdown (stopping): dgpu_disable=0 saved, port not woken, no hot-add" || bad "M-2 stopping: $out"
# Shutdown before "stopping" (bring_back --auto) still wakes the port.
cutnow; plug
LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG shutdown >/dev/null 2>&1
[ -d "$GPUDIR" ] && ok "M-2: early shutdown (--auto) still brings the GPU back" || bad "M-2 auto"
# M-1: the wake worked but the first write timed out: the repeat runs on the normal path too.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_ZERO_ERR=1 DG apply 2>&1)
[ -d "$GPUDIR" ] && ! echo "$out" | grep -q 'fallback 1' && echo "$out" | grep -q 'writing dgpu_disable=0 once more' \
  && [ "$(cat "$GPUDIR/power/control")" = auto ] && ok "M-1: repeat write on the normal path; GPU power/control put back" || bad "M-1 normal: $out"
[ "$(echo "$out" | grep -c 'writing dgpu_disable=0 once more')" = 1 ] && ok "M-1: repeated exactly once" || bad "M-1 once"
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply 2>&1)
[ -d "$GPUDIR" ] && ! echo "$out" | grep -q 'once more' && ok "M-1: no repeat when the first write did not time out" || bad "M-1 none: $out"
awk '/^fb_finish_firmware\(\)/{f=1} f&&/printf .on/{o=NR} f&&/attr_write_once 0/{a=NR} f&&/^}/{exit !(o && a && o<a)}' "$CO" \
  && ok "M-1: GPU held awake before the repeat write" || bad "M-1 pin order"
grep -q 'No PERST# (REST), PWEN, link' "$CO" && ok "M-1: DSDT finding recorded in the source" || bad "M-1 comment"
# L-1: a power/control write stuck in D (earlier run) blocks every port write; outside D it is ignored.
cutnow; plug
stuck 2950 bash '[<0>] acpi_power_on+0x40/0x90
[<0>] rpm_resume+0x2a0/0x6f0
[<0>] control_store+0x5c/0xb0'
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply 2>&1)
[ ! -d "$GPUDIR" ] && [ "$(cat "$PORTD/power/control")" = auto ] && [ "$(cat "$PORTD/power/runtime_status")" = suspended ] \
  && [ "$(ST reboot_recommended)" = yes ] && ok "L-1: stuck control_store (D): port left alone, reboot recommended" || bad "L-1 D: $out"
cutnow; plug
holder 2951 bash; printf '[<0>] control_store+0x5c/0xb0\n' >"$T/proc/2951/stack"; echo "2951 (bash) S 2 0 0" >"$T/proc/2951/stat"
LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply >/dev/null 2>&1
[ -d "$GPUDIR" ] && ok "L-1: control_store outside state D is not 'stuck'" || bad "L-1 S"
grep -q "pciehp_configure_device|pciehp_unconfigure_device'" "$CO" && ok "L-1: pciehp frames in STUCK_PATTERN" || bad "L-1 pciehp"
# L-2: a restore killed with the port held "on": the next cut puts it back first.
fresh; DG enable >/dev/null 2>&1; port on active; printf 'auto\n' >"$F/run/dgpu-port-control.saved"; unplug
DG apply >/dev/null 2>&1
[ "$(cat "$PORTD/power/control")" = auto ] && [ ! -e "$F/run/dgpu-port-control.saved" ] && [ "$(ATTR)" = 1 ] \
  && ok "L-2: cut puts a leftover power/control=on back to auto" || bad "L-2"
# L-3 / L-4 (source)
sed -n '/^restore_fallback()/,/^}/p' "$CO" | grep -q 'no fallback needed' && ok "L-3: fallback re-checks the bus first" || bad "L-3"
grep -q 'checked against the DSDT and acpiphp_glue.c' "$CO" && ok "L-4: header states the confirmed eject path" || bad "L-4"

echo "== 15. pass-7 review: M-1 (hold over _QA9), M-2 (persistent gates), L-1, L-3"
# M-2: a TuneD power/control write in D that is gone by the second scan does not block the wake.
cutnow; plug
stuck 2960 tuned '[<0>] acpi_power_on+0x40/0x90
[<0>] rpm_resume+0x2a0/0x6f0
[<0>] control_store+0x5c/0xb0'
out=$(LIBERALIS_DGPU_TEST_TRANSIENT_PID=2960 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 DG apply 2>&1); rc=$?
[ "$rc" = 0 ] && [ -d "$GPUDIR" ] && [ "$(ST reboot_recommended)" != yes ] && ! echo "$out" | grep -q 'not waking root port' \
  && ok "M-2: transient tuned control_store (D) does not block the wake" || bad "M-2 transient: rc=$rc $out"
n=$(sed -n '/^restore_write0()/,/^}/p;/^restore_fallback()/,/^}/p' "$CO" | grep -c 'stuck_kernel_tasks')
m=$(sed -n '/^restore_write0()/,/^}/p;/^restore_fallback()/,/^}/p' "$CO" | grep -c '"$(stuck_scan)"')
[ "$n" = 3 ] && [ "$m" = 0 ] && ok "M-2: wake and fallback gates use the two-scan check" || bad "M-2 gates n=$n m=$m"
# M-1: the hold covers _QA9 (10 s by default, after the write, before the old value goes back).
awk '/^fb_finish_firmware\(\)/{f=1} f&&/attr_write_once 0/{a=NR} f&&/fb_hold_wait/{h=NR} f&&/bounded_write "\$c" "\$old"/{r=NR} f&&/^}/{exit !(a && h && r && a<h && h<r)}' "$CO" \
  && ok "M-1: write, then hold, then put power/control back" || bad "M-1 order"
sed -n '/^fb_hold_wait()/,/^}/p' "$CO" | grep -q 'w=10' && ok "M-1: hold is 10 s outside tests" || bad "M-1 10s"
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_ZERO_ERR=1 DG apply 2>&1)
echo "$out" | grep -q 'holding the NVIDIA GPU awake 0s more' && [ "$(cat "$GPUDIR/power/control")" = auto ] && ok "M-1: hold logged, control put back" || bad "M-1 hold: $out"
grep -q "We rely on that; no hold needed" "$CO" && ok "M-1: normal-path _QA9 note in the source" || bad "M-1 note"
# L-1: the repeat is written once even when it errors.
cutnow; plug
out=$(LIBERALIS_DGPU_TEST_REPEAT_ERR=1 LIBERALIS_DGPU_TEST_PORT_KERNEL=1 LIBERALIS_DGPU_TEST_NO_HOTADD=1 LIBERALIS_DGPU_TEST_ZERO_ERR=1 DG apply 2>&1)
[ -d "$GPUDIR" ] && echo "$out" | grep -q 'the repeat dgpu_disable=0 write reported an error' && ! echo "$out" | grep -q 'retrying the firmware write' \
  && ok "L-1: repeat write once, no retry loop" || bad "L-1: $out"
grep -q 'wrc=$?   # (pass 7, L-3)' "$CO" && ! grep -q '^        i=\$?$' "$CO" && ok "L-3: own variable for the write status" || bad "L-3"

echo ""
if [ "$fail" -eq 0 ]; then echo "V1.2.6 tests: all passed"; else echo "V1.2.6 tests: FAILURES"; fi
exit "$fail"
