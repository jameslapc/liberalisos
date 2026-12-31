#!/bin/bash
# test-v1.2.sh: offline tests for the Liberalis V1.2 battery update.
# Runs on any Linux box (fake /sys, fake /etc, fake tuned-adm); never touches
# the real system. Called by welcome/run-tests.sh; can also run alone:
#   bash scripts/test-v1.2.sh
# ok() always succeeds, so "test && ok || bad" is safe here.
# shellcheck disable=SC2015
set -uo pipefail
export LC_ALL=C
ROOT=$(cd "$(dirname "$0")/.." && pwd)
B="$ROOT/branding/rootfs"
LX="$B/usr/libexec/liberalis"
HELPER="$ROOT/welcome/src/liberalis-welcome-helper"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; fail=1; }
export LIBERALIS_POWER_LIB="$LX/liberalis-power-lib.sh"

# ---------------------------------------------------------------------------
echo "== power source detection + switcher (fake sysfs, fake tuned-adm)"
mk_sys() {  # <dir> <ac online 0|1>
    local s=$1
    rm -rf "$s"; mkdir -p "$s/class/power_supply/ACAD" "$s/class/power_supply/BAT0" \
        "$s/class/power_supply/hidpp_battery_0" "$s/devices/system/cpu/cpufreq"
    echo Mains >"$s/class/power_supply/ACAD/type"; echo "$2" >"$s/class/power_supply/ACAD/online"
    echo Battery >"$s/class/power_supply/BAT0/type"; echo System >"$s/class/power_supply/BAT0/scope"
    echo Battery >"$s/class/power_supply/hidpp_battery_0/type"; echo Device >"$s/class/power_supply/hidpp_battery_0/scope"
    echo 1 >"$s/devices/system/cpu/cpufreq/boost"
}
FS="$T/sys"; FE="$T/etc"; RUN="$T/run"
mkdir -p "$FE/liberalis"; echo asusctl >"$FE/liberalis/power-manager"
cat >"$T/tuned-adm" <<'TA'
#!/bin/bash
st="${FAKE_TUNED_STATE:?}"
case "$1" in
  active) echo "Current active profile: $(cat "$st" 2>/dev/null || echo liberalis-ac)" ;;
  profile) echo "$2" >"$st"; echo "profile $2" >>"$st.log" ;;
esac
TA
chmod +x "$T/tuned-adm"
export FAKE_TUNED_STATE="$T/tuned-active"
PS() { LIBERALIS_DGPU_TOOL=/nonexistent LIBERALIS_POWER_SYSFS="$FS" LIBERALIS_POWER_ETC="$FE" LIBERALIS_POWER_SHARE="$B/usr/share" \
       LIBERALIS_POWER_RUN="$RUN" LIBERALIS_TUNED_ADM="$T/tuned-adm" "$LX/liberalis-power-source" "$@"; }

mk_sys "$FS" 0
out=$(PS)
[ "$(cat "$T/tuned-active")" = liberalis-battery ] && ok "battery -> tuned-adm profile liberalis-battery" || bad "battery profile: $out"
[ "$(cat "$FS/devices/system/cpu/cpufreq/boost")" = 0 ] && ok "battery -> boost 0" || bad "boost not capped"
[ -e "$RUN/boost-capped" ] && ok "boost-cap marker written" || bad "no marker"
PS >/dev/null; [ "$(grep -c profile "$T/tuned-active.log")" = 1 ] && ok "second run on battery: no extra tuned-adm call" || bad "not idempotent"
echo 1 >"$FS/class/power_supply/ACAD/online"
PS >/dev/null
[ "$(cat "$T/tuned-active")" = liberalis-ac ] && ok "AC -> liberalis-ac" || bad "AC profile"
[ "$(cat "$FS/devices/system/cpu/cpufreq/boost")" = 1 ] && [ ! -e "$RUN/boost-capped" ] && ok "AC -> boost 1, marker cleared" || bad "boost not restored"
echo 0 >"$FS/devices/system/cpu/cpufreq/boost"; PS >/dev/null
[ "$(cat "$FS/devices/system/cpu/cpufreq/boost")" = 0 ] && ok "AC: boost set off by hand is left alone" || bad "AC overrode manual boost"
echo 1 >"$FS/devices/system/cpu/cpufreq/boost"
echo 0 >"$FS/class/power_supply/ACAD/online"
out=$(PS --dry-run)
echo "$out" | grep -q "would run .* profile liberalis-battery" && [ "$(cat "$T/tuned-active")" = liberalis-ac ] \
  && [ "$(cat "$FS/devices/system/cpu/cpufreq/boost")" = 1 ] && ok "--dry-run changes nothing" || bad "dry run: $out"
printf 'BATTERY_BOOST_CAP=0\n' >"$FE/liberalis/power.conf"; PS >/dev/null
[ "$(cat "$FS/devices/system/cpu/cpufreq/boost")" = 1 ] && ok "BATTERY_BOOST_CAP=0 in /etc/liberalis/power.conf keeps boost" || bad "cap override ignored"
rm -f "$FE/liberalis/power.conf"
PS >/dev/null; echo tuned-ppd >"$FE/liberalis/power-manager"; echo 1 >"$FS/class/power_supply/ACAD/online"; : >"$T/tuned-active.log"
out=$(PS)
[ ! -s "$T/tuned-active.log" ] && [ "$(cat "$FS/devices/system/cpu/cpufreq/boost")" = 1 ] && echo "$out" | grep -q "not asusctl" \
  && ok "tuned-ppd manager: no tuned-adm call, only own boost cap undone" || bad "tuned-ppd mode: $out"
echo asusctl >"$FE/liberalis/power-manager"
# Desktop / VM: no battery at all counts as AC.
rm -rf "$FS/class/power_supply/BAT0" "$FS/class/power_supply/ACAD"
src=$(LIBERALIS_POWER_SYSFS="$FS" bash -c ". '$LX/liberalis-power-lib.sh'; lp_source")
[ "$src" = ac ] && ok "no system battery (mouse battery only) -> ac" || bad "no-battery source: $src"

# ---------------------------------------------------------------------------
echo "== TuneD device script: USB classification + Wi-Fi power save"
US="$T/usbsys"; mkdir -p "$US/bus/usb/devices"
mkusb() {  # <name> <vendor> <devclass> <intfclass> <control>
    local d="$US/bus/usb/devices/$1"
    mkdir -p "$d/power" "$d/$1:1.0"
    echo "$2" >"$d/idVendor"; echo 0001 >"$d/idProduct"; echo "$3" >"$d/bDeviceClass"
    echo "$4" >"$d/$1:1.0/bInterfaceClass"; echo "$5" >"$d/power/control"; echo "dev $1" >"$d/product"
}
mkusb 1-1 048d 00 ff on      # ITE N-KEY keyboard (vendor class) -> input
mkusb 1-2 046d 00 03 auto    # mouse -> forced on
mkusb 1-3 0bda 00 0e on      # webcam -> auto
mkusb 1-4 8087 e0 e0 on      # Bluetooth -> keep
mkusb 1-5 0d8c 00 01 on      # USB audio -> keep
mkusb 1-6 05e3 09 09 on      # hub -> auto
mkdir -p "$US/bus/usb/devices/usb1/power"; echo on >"$US/bus/usb/devices/usb1/power/control"
cat >"$T/iw" <<'IW'
#!/bin/bash
case "$*" in
  dev) printf 'phy#0\n\tInterface wlp99s0\n' ;;
  *"set power_save"*) echo "$*" >>"${FAKE_IW_LOG:?}" ;;
esac
IW
chmod +x "$T/iw"; export FAKE_IW_LOG="$T/iw.log"
TD() { LIBERALIS_POWER_SYSFS="$US" LIBERALIS_TUNED_STATE="$T/usb-auto" LIBERALIS_IW="$T/iw" "$LX/liberalis-tuned-devices" "$@"; }
TD battery start
c() { cat "$US/bus/usb/devices/$1/power/control"; }
[ "$(c 1-1)" = on ] && [ "$(c 1-2)" = on ] && ok "keyboard (ITE 048d) + mouse (HID 03) kept on" || bad "input devices: $(c 1-1) $(c 1-2)"
[ "$(c 1-3)" = auto ] && [ "$(c 1-6)" = auto ] && ok "webcam + hub -> auto" || bad "auto devices: $(c 1-3) $(c 1-6)"
[ "$(c 1-4)" = on ] && [ "$(c 1-5)" = on ] && ok "Bluetooth + USB audio untouched" || bad "keep devices"
[ "$(c usb1)" = on ] && ok "root hub untouched" || bad "root hub"
grep -q "wlp99s0 set power_save on" "$T/iw.log" && ok "Wi-Fi power save on (battery start)" || bad "wifi on"
TD battery stop
[ "$(c 1-3)" = on ] && [ "$(c 1-6)" = on ] && [ "$(c 1-2)" = on ] && [ ! -e "$T/usb-auto" ] && ok "battery stop restores only what it changed" || bad "restore"
grep -q "wlp99s0 set power_save off" "$T/iw.log" && ok "Wi-Fi power save off (battery stop)" || bad "wifi off"
out=$(TD usb-list); echo "$out" | grep -q "^input" && ok "usb-list works" || bad "usb-list"
TD bogus >/dev/null 2>&1; [ $? -eq 2 ] && ok "bad arguments -> exit 2" || bad "bad args"

# ---------------------------------------------------------------------------
echo "== TuneD profiles"
python3 "$ROOT/scripts/check-tuned-profiles.py" >"$T/tp.txt" 2>&1 && ok "profiles: allowed sections only, no include, scripts executable" || { bad "profiles"; cat "$T/tp.txt"; }
grep -q 'liberalis-tuned-devices battery' "$B/usr/lib/tuned/profiles/liberalis-battery/script.sh" \
  && grep -q 'liberalis-tuned-devices ac' "$B/usr/lib/tuned/profiles/liberalis-ac/script.sh" && ok "script.sh hooks call the right mode" || bad "script hooks"
live_lines=$(grep -hvE '^[[:space:]]*#' "$B/usr/lib/tuned/profiles"/*/tuned.conf)
if echo "$live_lines" | grep -qiE 'snd_hda|\[audio\]|power_save'; then bad "a profile touches audio"; else ok "audio not touched"; fi

# ---------------------------------------------------------------------------
echo "== battery TDP through asusd (fake asusd.ron + fake asus-armoury)"
TS="$T/tdpsys"; mkdir -p "$TS/class/power_supply/ACAD" "$TS/class/power_supply/BAT0" "$TS/class/dmi/id"
echo Mains >"$TS/class/power_supply/ACAD/type"; echo 0 >"$TS/class/power_supply/ACAD/online"; echo Battery >"$TS/class/power_supply/BAT0/type"
echo GA403WW >"$TS/class/dmi/id/board_name"
for a in ppt_pl1_spl:15:35 ppt_pl2_sppt:25:35 ppt_pl3_fppt:35:65; do
  IFS=: read -r n lo hi <<<"$a"; d="$TS/class/firmware-attributes/asus-armoury/attributes/$n"; mkdir -p "$d"
  echo "$lo" >"$d/min_value"; echo "$hi" >"$d/max_value"; echo "$hi" >"$d/current_value"
done
cat >"$T/asusd.ron" <<'RON'
(
    platform_profile_on_battery: Quiet,
    change_platform_profile_on_battery: true,
    platform_profile_on_ac: Performance,
    change_platform_profile_on_ac: true,
    ac_profile_tunings: {
        Performance: (
            enabled: false,
            group: {},
        ),
    },
    dc_profile_tunings: {
        Quiet: (
            enabled: false,
            group: {},
        ),
    },
    armoury_settings: {},
)
RON
cp "$T/asusd.ron" "$T/asusd.orig"
TDP() { LIBERALIS_ASUSD_RON="$T/asusd.ron" LIBERALIS_POWER_SYSFS="$TS" LIBERALIS_TDP_NO_SYSTEMCTL=1 \
        LIBERALIS_TDP_BACKUP_DIR="$T/tdp-bak" LIBERALIS_TDP_DONE_FLAG="$T/tdp-done" "$LX/liberalis-asusd-tdp" "$@"; }
out=$(TDP on)
grep -q 'Quiet: (enabled: true, group: {PptPl1Spl: 18, PptPl2Sppt: 25, PptPl3Fppt: 35})' "$T/asusd.ron" && ok "on: Quiet battery limits 18/25/35 W" || bad "on: $out"
grep -A3 'ac_profile_tunings' "$T/asusd.ron" | grep -q 'enabled: false' && ok "AC tunings untouched" || bad "AC tunings changed"
ls "$T/tdp-bak"/asusd.ron.* >/dev/null 2>&1 && ok "backup written" || bad "no backup"
out=$(TDP on); echo "$out" | grep -q "OK battery TDP already" && ok "on again: already set (idempotent)" || bad "on twice: $out"
TDP status >/dev/null 2>&1 && ok "status runs" || bad "status"
out=$(TDP off); grep -q 'Quiet: (enabled: false, group: {})' "$T/asusd.ron" && ok "off: limits removed" || bad "off: $out"
sed -i 's/Quiet: (enabled: false, group: {})/Quiet: (enabled: true, group: {PptPl1Spl: 22})/' "$T/asusd.ron"
out=$(TDP on); echo "$out" | grep -q "^SKIP .*custom battery limits" && grep -q 'PptPl1Spl: 22}' "$T/asusd.ron" && ok "on: user's own limits kept" || bad "custom: $out"
out=$(TDP off); echo "$out" | grep -q "^SKIP .*not set by Liberalis" && ok "off: user's own limits kept" || bad "off custom: $out"
cp "$T/asusd.orig" "$T/asusd.ron"
echo 1 >"$TS/class/power_supply/ACAD/online"; echo GA402XV >"$TS/class/dmi/id/board_name"
out=$(TDP first-boot); echo "$out" | grep -q "unplug the charger" && [ ! -e "$T/tdp-done" ] && ok "first-boot on AC, unknown board: retries next boot" || bad "first-boot retry: $out"
echo GA403WW >"$TS/class/dmi/id/board_name"
out=$(TDP first-boot); [ -e "$T/tdp-done" ] && grep -q 'PptPl1Spl: 18' "$T/asusd.ron" && ok "first-boot on AC, GA403WW: set once, done flag" || bad "first-boot: $out"
sed -i 's/platform_profile_on_battery: Quiet/platform_profile_on_battery: Performance/' "$T/asusd.ron"
cp "$T/asusd.orig" "$T/asusd.ron"; sed -i 's/platform_profile_on_battery: Quiet/platform_profile_on_battery: Performance/' "$T/asusd.ron"
out=$(TDP on); echo "$out" | grep -q "both use the Performance profile" && ok "same profile on AC and battery: skipped" || bad "same profile: $out"

# ---------------------------------------------------------------------------
echo "== Bluetooth at boot tool"
BE="$T/bt-etc"; mkdir -p "$BE/bluetooth"
printf '[General]\n#Name = BlueZ\n\n[Policy]\n#AutoEnable=true\n' >"$BE/bluetooth/main.conf"
BT() { LIBERALIS_BT_ETC="$BE" "$LX/liberalis-bluetooth-boot" "$@"; }
BT default >/dev/null
grep -q '^AutoEnable=false$' "$BE/bluetooth/main.conf" && grep -q '^launchState=disable$' "$BE/xdg/bluedevilglobalrc" \
  && [ "$(cat "$BE/liberalis/bluetooth-boot")" = off ] && ok "default: off (AutoEnable=false, launchState=disable)" || bad "bt default"
grep -q '^#Name = BlueZ$' "$BE/bluetooth/main.conf" && ok "rest of main.conf kept" || bad "main.conf mangled"
BT on >/dev/null; [ "$(BT status)" = on ] && grep -q '^AutoEnable=true$' "$BE/bluetooth/main.conf" && grep -q '^launchState=enable$' "$BE/xdg/bluedevilglobalrc" && ok "on" || bad "bt on"
BT default >/dev/null; [ "$(BT status)" = on ] && ok "default does not override a choice" || bad "default overrode choice"
BT off >/dev/null; [ "$(BT status)" = off ] && [ "$(grep -c '^AutoEnable=' "$BE/bluetooth/main.conf")" = 1 ] && ok "off, no duplicate keys" || bad "bt off"

# ---------------------------------------------------------------------------
echo "== Welcome helper (dry run)"
out=$(LIBERALIS_WELCOME_BT_TOOL="$LX/liberalis-bluetooth-boot" "$HELPER" --dry-run install bluetooth-boot-on 2>&1)
echo "$out" | grep -q "RESULT_OK bluetooth-boot:on" && ok "bluetooth-boot-on" || bad "bt on: $out"
out=$("$HELPER" --dry-run install bluetooth-boot-off 2>&1)
echo "$out" | grep -q "RESULT_OK bluetooth-boot:off" && ok "bluetooth-boot-off" || bad "bt off: $out"
"$HELPER" --dry-run install bluetooth-boot-on bluetooth-boot-off >/dev/null 2>&1; [ $? -eq 4 ] && ok "on + off together rejected (exit 4)" || bad "bt mutual exclusion"
out=$(LIBERALIS_WELCOME_ASUSCTL_INSTALLED=1 "$HELPER" --dry-run install power-asusctl 2>&1)
for want in "systemctl mask tuned-ppd.service" "systemctl mask power-profiles-daemon.service" \
            "systemctl enable --now tuned.service" "liberalis-ac' to /etc/tuned/active_profile" \
            "systemctl enable liberalis-power-source.service" "systemctl enable liberalis-asusd-tdp.service" "RESULT_OK power:asusctl"; do
  echo "$out" | grep -qF "$want" && ok "power-asusctl: $want" || bad "power-asusctl missing: $want"
done
echo "$out" | grep -qF "systemctl mask tuned.service" && bad "power-asusctl still masks tuned.service" || ok "power-asusctl leaves tuned.service unmasked (hybrid)"
out=$("$HELPER" --dry-run status 2>&1); echo "$out" | grep -q "STATUS bluetooth-boot" && ok "status reports bluetooth-boot" || bad "status: no bluetooth-boot"

# ---------------------------------------------------------------------------
echo "== liberalis-power CLI"
out=$(LIBERALIS_POWER_SYSFS="$FS" "$B/usr/bin/liberalis-power" help 2>&1) && echo "$out" | grep -q status && ok "help" || bad "help: $out"
mk_sys "$FS" 0
out=$(LIBERALIS_POWER_SYSFS="$FS" LIBERALIS_POWER_ETC="$FE" LIBERALIS_POWER_SHARE="$B/usr/share" "$B/usr/bin/liberalis-power" status 2>&1)
echo "$out" | grep -qi "battery" && ok "status runs on fake sysfs" || bad "status: $out"

# ---------------------------------------------------------------------------
echo "== upgrade 1.2 + rollback (fake root)"
UR="$T/root"; mkdir -p "$UR/etc/liberalis" "$UR/etc/bluetooth" "$UR/etc/asusd" "$UR/etc/default" "$UR/boot/grub2" \
    "$UR/usr/lib/systemd/system" "$UR/etc/systemd/system/multi-user.target.wants" "$UR/usr/share/liberalis"
printf 'NAME="LiberalisOS"\nID=liberalis\nBUILD_ID="v1.1"\nIMAGE_VERSION="V1.1"\n' >"$UR/etc/os-release"
echo CO_OFFSET=-10 >"$UR/etc/liberalis/undervolt.conf"
echo asusctl >"$UR/etc/liberalis/power-manager"
printf '[Policy]\n#AutoEnable=true\n' >"$UR/etc/bluetooth/main.conf"
cp "$T/asusd.orig" "$UR/etc/asusd/asusd.ron"
for u in tuned tuned-ppd power-profiles-daemon stratisd asusd; do : >"$UR/usr/lib/systemd/system/$u.service"; done
for u in tuned tuned-ppd power-profiles-daemon; do ln -s /dev/null "$UR/etc/systemd/system/$u.service"; done
ln -s /usr/lib/systemd/system/stratisd.service "$UR/etc/systemd/system/multi-user.target.wants/stratisd.service"
ln -s /usr/lib/systemd/system/asusd.service "$UR/etc/systemd/system/multi-user.target.wants/asusd.service"
UP() { LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_UPGRADE_PKGS="tuned iw" LIBERALIS_POWER_SYSFS="$TS" "$ROOT/scripts/liberalis-upgrade-1.2.sh" "$@"; }
snap() { (cd "$UR" && find . -printf '%p %l\n' | sort; find . -type f -exec md5sum {} + | sort) ; }
snap >"$T/before.txt"
UP --dry-run >"$T/up0.txt" 2>&1 || bad "dry run exit $?"
snap >"$T/after-dry.txt"
cmp -s "$T/before.txt" "$T/after-dry.txt" && ok "dry run wrote nothing" || bad "dry run changed the fake root"
UP >"$T/up1.txt" 2>&1 || { bad "upgrade exit $?"; tail -20 "$T/up1.txt"; }
UP >"$T/up2.txt" 2>&1 || bad "second upgrade exit"
grep -q "Summary: 0 new, 0 updated" "$T/up2.txt" && ok "second run: Summary: 0 new, 0 updated" || { bad "not idempotent"; grep -E "new|update|change" "$T/up2.txt"; }
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" && ok "undervolt.conf untouched" || bad "undervolt touched"
[ "$(readlink "$UR/etc/systemd/system/tuned-ppd.service")" = /dev/null ] && [ "$(readlink "$UR/etc/systemd/system/power-profiles-daemon.service")" = /dev/null ] \
  && ok "tuned-ppd + ppd still masked" || bad "ppd unmasked"
[ ! -L "$UR/etc/systemd/system/tuned.service" ] && [ -L "$UR/etc/systemd/system/multi-user.target.wants/tuned.service" ] && ok "tuned.service unmasked + enabled" || bad "tuned not enabled"
[ "$(cat "$UR/etc/tuned/active_profile")" = liberalis-ac ] && [ "$(cat "$UR/etc/tuned/profile_mode")" = manual ] && ok "active_profile liberalis-ac, manual" || bad "active_profile"
[ -L "$UR/etc/systemd/system/multi-user.target.wants/liberalis-power-source.service" ] && ok "liberalis-power-source enabled" || bad "power-source not enabled"
[ -L "$UR/etc/systemd/user/graphical-session.target.wants/liberalis-power-session.service" ] && ok "session service enabled for all users" || bad "session service"
[ ! -e "$UR/etc/systemd/system/multi-user.target.wants/stratisd.service" ] && ok "stratisd disabled" || bad "stratisd still enabled"
grep -q '^AutoEnable=false$' "$UR/etc/bluetooth/main.conf" && ok "Bluetooth off at boot by default" || bad "bt default"
grep -q 'PptPl1Spl: 18' "$UR/etc/asusd/asusd.ron" && ok "battery TDP set in asusd.ron" || bad "tdp in upgrade"
grep -q '^BUILD_ID="v1.2"$' "$UR/etc/os-release" && grep -q '^IMAGE_VERSION="V1.2"$' "$UR/etc/os-release" && ok "os-release v1.2" || bad "os-release"
[ -x "$UR/usr/libexec/liberalis/liberalis-power-source" ] && [ -f "$UR/usr/lib/tuned/profiles/liberalis-battery/tuned.conf" ] \
  && [ -x "$UR/usr/bin/liberalis-power" ] && [ -f "$UR/usr/lib/udev/rules.d/90-liberalis-power-source.rules" ] && ok "V1.2 files installed" || bad "files missing"
grep -q 'BUILD_LABEL = "V1.2' "$UR/usr/share/liberalis-welcome/catalog.py" && ok "Welcome V1.2+ installed" || bad "welcome not V1.2"
# A Bluetooth choice made later survives a re-run.
echo on >"$UR/etc/liberalis/bluetooth-boot"; UP >"$T/up3.txt" 2>&1; [ "$(cat "$UR/etc/liberalis/bluetooth-boot")" = on ] && ok "re-run keeps a Bluetooth choice" || bad "re-run reset Bluetooth"
echo off >"$UR/etc/liberalis/bluetooth-boot"

RB() { LIBERALIS_UPGRADE_ROOT="$UR" LIBERALIS_POWER_SYSFS="$TS" "$ROOT/scripts/liberalis-rollback-1.2.sh" "$@"; }
snap >"$T/pre-rb.txt"; RB --dry-run >"$T/rb0.txt" 2>&1 || bad "rollback dry run exit"
snap >"$T/post-rb-dry.txt"; cmp -s "$T/pre-rb.txt" "$T/post-rb-dry.txt" && ok "rollback dry run wrote nothing" || bad "rollback dry run changed things"
RB >"$T/rb1.txt" 2>&1 || { bad "rollback exit $?"; tail -20 "$T/rb1.txt"; }
[ "$(readlink "$UR/etc/systemd/system/tuned.service")" = /dev/null ] && ok "rollback: tuned masked again" || bad "rollback tuned"
[ -L "$UR/etc/systemd/system/multi-user.target.wants/stratisd.service" ] && ok "rollback: stratisd enabled again" || bad "rollback stratisd"
[ ! -e "$UR/usr/lib/tuned/profiles/liberalis-battery" ] && [ ! -e "$UR/usr/libexec/liberalis/liberalis-power-source" ] && ok "rollback: V1.2 files removed" || bad "rollback files"
[ ! -e "$UR/etc/systemd/system/multi-user.target.wants/liberalis-power-source.service" ] && ok "rollback: power-source disabled" || bad "rollback unit"
grep -q '^BUILD_ID="v1.1"$' "$UR/etc/os-release" && ok "rollback: os-release v1.1" || bad "rollback os-release"
grep -q '^#AutoEnable=true$' "$UR/etc/bluetooth/main.conf" && ! grep -q '^AutoEnable' "$UR/etc/bluetooth/main.conf" && ok "rollback: main.conf restored" || bad "rollback main.conf"
grep -q 'Quiet: (enabled: false, group: {})' "$UR/etc/asusd/asusd.ron" && ok "rollback: battery TDP removed" || bad "rollback tdp"
[ ! -e "$UR/etc/tuned/active_profile" ] && [ ! -e "$UR/etc/liberalis/bluetooth-boot" ] && ok "rollback: new /etc files removed" || bad "rollback etc files"
grep -q 'BUILD_LABEL = "V1.1"' "$UR/usr/share/liberalis-welcome/catalog.py" 2>/dev/null || [ ! -e "$UR/usr/share/liberalis-welcome/catalog.py" ] \
  && ok "rollback: V1.2 Welcome gone" || bad "rollback welcome"
grep -q '^CO_OFFSET=-10$' "$UR/etc/liberalis/undervolt.conf" && ok "rollback: undervolt.conf untouched" || bad "rollback undervolt"
ls -d "$UR"/var/lib/liberalis/upgrade-1.2.rolled-back-* >/dev/null 2>&1 && ok "rollback: state kept as .rolled-back" || bad "rollback state dir"

echo
[ "$fail" -eq 0 ] && echo "V1.2 tests: all passed" || echo "V1.2 tests: FAILURES"
exit $fail
