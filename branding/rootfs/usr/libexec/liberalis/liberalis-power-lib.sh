#!/bin/bash
# liberalis-power-lib.sh: shared helpers for the Liberalis V1.2 battery
# tools (liberalis-power-source, liberalis-power-session, liberalis-power).
# Sourced, never run. Test hooks: LIBERALIS_POWER_SYSFS (fake /sys),
# LIBERALIS_POWER_ETC (fake /etc), LIBERALIS_POWER_SHARE (fake /usr/share).
# shellcheck shell=bash

LP_SYS=${LIBERALIS_POWER_SYSFS:-/sys}
LP_ETC=${LIBERALIS_POWER_ETC:-/etc}
LP_SHARE=${LIBERALIS_POWER_SHARE:-/usr/share}
LP_DEFAULTS="$LP_SHARE/liberalis/power.conf"
LP_OVERRIDE="$LP_ETC/liberalis/power.conf"
LP_MANAGER_FILE="$LP_ETC/liberalis/power-manager"

# lp_conf_get KEY DEFAULT [FILE...]: last KEY=value wins; values are never
# executed. Only [A-Za-z0-9_.,-] survive, so a typo cannot inject anything.
lp_conf_get() {
    local key=$1 val=$2 f line
    shift 2
    [ "$#" -gt 0 ] || set -- "$LP_DEFAULTS" "$LP_OVERRIDE"
    for f in "$@"; do
        [ -r "$f" ] || continue
        while IFS= read -r line || [ -n "$line" ]; do
            case "$line" in
                "$key="*)
                    val=${line#"$key="}
                    val=${val%%#*}
                    val=$(printf '%s' "$val" | tr -cd 'A-Za-z0-9_.,-')
                    ;;
            esac
        done <"$f"
    done
    printf '%s' "$val"
}

# Exit 0 when running on mains power. A machine without a system battery
# (desktop, VM) counts as mains. Peripheral batteries (mice, headsets) have
# scope=Device and are ignored.
lp_on_ac() {
    local d type scope have_battery=0
    for d in "$LP_SYS"/class/power_supply/*; do
        [ -r "$d/type" ] || continue
        type=$(cat "$d/type" 2>/dev/null)
        case "$type" in
            Mains|USB|USB_C|USB_PD|USB_PD_DRP)
                [ "$(cat "$d/online" 2>/dev/null)" = 1 ] && return 0
                ;;
            Battery)
                scope=$(cat "$d/scope" 2>/dev/null || true)
                [ "$scope" = Device ] || have_battery=1
                ;;
        esac
    done
    [ "$have_battery" -eq 0 ]
}

lp_source() {
    if lp_on_ac; then printf ac; else printf battery; fi
}

# asusctl (TuneD + asusd hybrid) or tuned-ppd. Same rule as the welcome
# helper: the state file wins, else "tuned-ppd masked" means asusctl.
lp_power_manager() {
    if [ -r "$LP_MANAGER_FILE" ]; then
        head -n 1 "$LP_MANAGER_FILE" | tr -cd 'a-z-'
        return
    fi
    if command -v systemctl >/dev/null 2>&1 \
        && [ "$(systemctl is-enabled tuned-ppd.service 2>/dev/null || true)" = masked ]; then
        printf asusctl
        return
    fi
    printf tuned-ppd
}

# Global boost switch (amd-pstate and acpi-cpufreq both provide it); fall
# back to the per-policy files on kernels that only have those.
lp_boost_files() {
    if [ -e "$LP_SYS/devices/system/cpu/cpufreq/boost" ]; then
        printf '%s\n' "$LP_SYS/devices/system/cpu/cpufreq/boost"
        return
    fi
    local f
    for f in "$LP_SYS"/devices/system/cpu/cpufreq/policy*/boost; do
        [ -e "$f" ] && printf '%s\n' "$f"
    done
}

lp_boost_get() {
    local f
    f=$(lp_boost_files | head -n 1)
    if [ -n "$f" ]; then cat "$f" 2>/dev/null || printf '?'; else printf 'n/a'; fi
}

# True in a VM/container (systemd-detect-virt). Test hook: LIBERALIS_DETECT_VIRT
# (a type such as qemu, or "none" to force not-a-VM).
lp_is_virt() {
    local v=${LIBERALIS_DETECT_VIRT:-}
    case "$v" in
        none|0|false|no) return 1 ;;
        "") ;;
        *) return 0 ;;
    esac
    command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet
}

lp_has_asus_firmware() {
    [ -d "$LP_SYS/class/firmware-attributes/asus-armoury" ]
}

lp_has_dgpu_switch() {
    [ -e "$LP_SYS/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value" ]         || [ -d "$LP_SYS/class/firmware-attributes/asus-armoury/attributes/dgpu_disable" ]
}

# A system battery (not a mouse/headset). Desktops and most VMs have none.
lp_has_battery() {
    local d type scope
    for d in "$LP_SYS"/class/power_supply/*; do
        [ -r "$d/type" ] || continue
        type=$(cat "$d/type" 2>/dev/null)
        [ "$type" = Battery ] || continue
        scope=$(cat "$d/scope" 2>/dev/null || true)
        [ "$scope" = Device ] || return 0
    done
    return 1
}
