#!/bin/bash
# fake-g14.sh DIR: build a fake ROG Zephyrus G14 (GA403WW) for the V1.2.2 / V1.2.3 tests
# and the Liberalis Power screenshots: sysfs (battery, AMD 65:00.0 with eDP,
# NVIDIA 64:00.0 + HDMI, ASUS firmware attributes), /dev nodes and /etc.
# Prints the environment to use (eval "$(scripts/fake-g14.sh DIR)").
set -euo pipefail
D=$1
rm -rf "$D"; mkdir -p "$D"
S="$D/sys"; E="$D/etc"; V="$D/dev"; SH="$D/share"
mkdir -p "$S/class/power_supply/BAT0" "$S/class/power_supply/ACAD" "$S/bus/pci/devices" "$S/class/drm" \
         "$S/firmware/acpi" "$S/devices/system/cpu/cpufreq" "$E/liberalis" "$E/tuned" "$V/dri/by-path" "$SH/liberalis"
P="$S/class/power_supply"
echo Battery >"$P/BAT0/type"; echo System >"$P/BAT0/scope"; echo 78 >"$P/BAT0/capacity"; echo 5120000 >"$P/BAT0/power_now"
echo Mains >"$P/ACAD/type"; echo 0 >"$P/ACAD/online"
for a in 0000:65:00.0:0x1002:0x030000 0000:64:00.0:0x10de:0x030000 0000:64:00.1:0x10de:0x040300; do
    addr=${a%:*:*}; rest=${a#"$addr":}; ven=${rest%%:*}; cls=${rest#*:}
    mkdir -p "$S/bus/pci/devices/$addr/power"
    echo "$ven" >"$S/bus/pci/devices/$addr/vendor"; echo "$cls" >"$S/bus/pci/devices/$addr/class"
    echo suspended >"$S/bus/pci/devices/$addr/power/runtime_status"
done
echo 1 >"$S/bus/pci/devices/0000:65:00.0/boot_vga"
ln -s ../../bus/pci/devices/0000:65:00.0 "$S/class/drm/card1-device-target"
mkdir -p "$S/class/drm/card1" "$S/class/drm/card0" "$S/class/drm/card1-eDP-1" "$S/class/drm/card0-HDMI-A-1"
ln -s "$S/bus/pci/devices/0000:65:00.0" "$S/class/drm/card1/device"
ln -s "$S/bus/pci/devices/0000:64:00.0" "$S/class/drm/card0/device"
rm -f "$S/class/drm/card1-device-target"
echo enabled >"$S/class/drm/card1-eDP-1/enabled"; echo disabled >"$S/class/drm/card0-HDMI-A-1/enabled"
A="$S/class/firmware-attributes/asus-armoury/attributes"
for n in dgpu_disable:0 gpu_mux_mode:1 ppt_pl1_spl:18 ppt_pl2_sppt:25 ppt_pl3_fppt:35; do
    mkdir -p "$A/${n%%:*}"; echo "${n#*:}" >"$A/${n%%:*}/current_value"
done
echo quiet >"$S/firmware/acpi/platform_profile"
echo 0 >"$S/devices/system/cpu/cpufreq/boost"
: >"$V/dri/by-path/pci-0000:65:00.0-card"; : >"$V/dri/by-path/pci-0000:64:00.0-card"
: >"$V/nvidia0"; : >"$V/nvidiactl"; : >"$V/nvidia-modeset"
echo asusctl >"$E/liberalis/power-manager"; echo liberalis-battery >"$E/tuned/active_profile"
printf 'BATTERY_BOOST_CAP=1\n' >"$SH/liberalis/power.conf"
# Fake cardwired on D-Bus with the test G14's settings (Cardwire GUI, V1.2.1 on the
# G14): NVIDIA block on, auto apply on, switch on battery ON, AC Hybrid,
# external display switch on, mode Hybrid. The config file says the opposite
# for "switch on battery", like the stale file V1.2.1 read.
B="$D/cardwire-bus"; mkdir -p "$B" "$E/cardwire"
for n in Config.BatteryAutoSwitch:"b true" Config.BatteryAutoSwitchMode:"u 1" Config.ExperimentalNvidiaBlock:"b true" \
         Config.AutoApplyGpuState:"b true" Config.ExternalDisplayAutoSwitch:"b true" Mode.Mode:"u 1"; do
    printf '%s\n' "${n#*:}" >"$B/${n%%:*}"
done
printf '[global_settings.battery_switch]\nenabled = false\nac_mode = "Hybrid"\nbat_mode = "Integrated"\n' >"$E/cardwire/cardwire.toml"
cat >"$D/busctl" <<'BUS'
#!/bin/bash
# busctl stand-in: --system [--json=short] get-property|set-property|call ...
B=$(dirname "$0")/cardwire-bus
json=0
while [ "${1:-}" = --system ] || [ "${1:-}" = --json=short ] || [ "${1:-}" = --json=pretty ]; do
    [ "$1" = --json=short ] || [ "$1" = --json=pretty ] && json=1
    shift
done
op=$1
case $op in
    get-property)
        iface=${4##*.} prop=$5
        [ "$3" = /org/opengamingcollective/cardwire ] || exit 1
        f="$B/$iface.$prop"
        [ -r "$f" ] && cat "$f" ;;
    set-property)
        iface=${4##*.} prop=$5
        [ "$3" = /org/opengamingcollective/cardwire ] || exit 1
        f="$B/$iface.$prop"
        [ -e "$B/refuse.$prop" ] && exit 1
        [ -r "$f" ] || exit 1
        [ "$prop" = ExternalDisplayAutoSwitch ] && exit 0   # a no-op in cardwired
        printf '%s %s\n' "$6" "$7" >"$f"; echo "$op $prop $6 $7" >>"$B/log" ;;
    call)
        # call BUS OBJ org.freedesktop.DBus.Properties GetAll s IFACE
        [ "$5" = GetAll ] || exit 1
        [ "$3" = /org/opengamingcollective/cardwire ] || exit 1
        iface=${7##*.}
        echo "GetAll $iface" >>"$B/log"
        if [ "$json" -eq 1 ]; then
            python3 - "$B" "$iface" <<'PY'
import json, sys, pathlib
bus, iface = pathlib.Path(sys.argv[1]), sys.argv[2]
data = {}
for f in sorted(bus.glob(iface + ".*")):
    name = f.name[len(iface)+1:]
    parts = f.read_text().split()
    if len(parts) < 2:
        continue
    typ, val = parts[0], parts[1]
    if typ == "b":
        data[name] = {"type": "b", "data": val == "true"}
    elif typ in ("u", "i", "t", "n", "q"):
        data[name] = {"type": typ, "data": int(val)}
    else:
        data[name] = {"type": typ, "data": " ".join(parts[1:])}
print(json.dumps({"type": "a{sv}", "data": data}))
PY
        else
            exit 1
        fi
        ;;
    *) exit 1 ;;
esac
BUS
chmod +x "$D/busctl"
cat <<ENV
export LIBERALIS_POWER_SYSFS='$S' LIBERALIS_POWER_ETC='$E' LIBERALIS_POWER_SHARE='$SH'
export LIBERALIS_DESKTOP_GPU_DEV='$V' LIBERALIS_DESKTOP_GPU_STATE='$D/state-user' LIBERALIS_DESKTOP_GPU_TEST=1
export LIBERALIS_DGPU_STATE='$D/state' LIBERALIS_DGPU_DEV='$V' LIBERALIS_DGPU_TEST=1 LIBERALIS_DGPU_SETTLE=0
export LIBERALIS_CARDWIRE_TOML='$E/cardwire/cardwire.toml' LIBERALIS_CARDWIRE_CLI=/nonexistent
export LIBERALIS_CARDWIRE_BUSCTL='$D/busctl' LIBERALIS_CARDWIRE_ACTIVE=1
ENV
