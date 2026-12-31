# catalog.py — opt-in add-on catalog for liberalis-welcome
#
# Terra (OGC) package names, versions and licenses were read from the Terra
# Fedora 45 (terra45) primary metadata at https://repos.fyralabs.com/terra45/
# on 2026-11-14 (repomd revision 1794690378). Upstream for those add-ons is
# the Open Gaming Collective: https://github.com/OpenGamingCollective
#
# Multimedia and NVIDIA follow RPM Fusion's official howtos (cited in
# welcome/README.md). The privileged helper does NOT load this file to decide
# what to install; it has its own hardcoded whitelist. run-tests.sh checks
# the two lists match. If a package is missing, set available=False and a
# todo= reason; the UI hides it.

import os
from pathlib import Path

TERRA_CHECKED_ON = "2026-11-14"
TERRA_REPO = "https://repos.fyralabs.com/terra45/"
TERRA_DOCS = "https://terra.fyralabs.com/"
OGC = "https://github.com/OpenGamingCollective"
RPMFUSION_MULTIMEDIA = "https://rpmfusion.org/Howto/Multimedia"
RPMFUSION_NVIDIA = "https://rpmfusion.org/Howto/NVIDIA"
RPMFUSION_SECURE_BOOT = "https://rpmfusion.org/Howto/Secure%20Boot"
RPMFUSION_CONFIG = "https://rpmfusion.org/Configuration"

# Logical IDs accepted by liberalis-welcome-helper. Never treat these as
# raw package names — ScopeBuddy's RPM name is mixed-case, and multimedia
# / nvidia / snapshots run a scripted setup rather than a plain dnf install of this list.
ALLOWED_IDS = (
    "asusctl",
    "cardwire",
    "scopebuddy",
    "xonedo",
    "tdp-control",
    "multimedia",
    "steam",
    "nvidia",
    "snapshots",
)

# IDs whose packages come from Terra. Selecting any of these enables Terra.
TERRA_IDS = ("asusctl", "cardwire", "scopebuddy", "xonedo", "tdp-control")
# IDs that need RPM Fusion free+nonfree (shared bootstrap).
RPMFUSION_IDS = ("multimedia", "steam", "nvidia", "nvidia-current", "nvidia-615", "nvidia-580xx")
# IDs the helper accepts, including NVIDIA branch aliases of the nvidia card.
NVIDIA_BRANCH_IDS = ("nvidia-current", "nvidia-615", "nvidia-580xx")
# Power profile manager choice (radio, not an add-on card). Exactly one of
# these may be passed to the helper per run. See POWER_MANAGER below.
POWER_IDS = ("power-asusctl", "power-tuned-ppd")
# CPU undervolt (separate page, not a card). undervolt-N sets an all-core
# Curve Optimizer offset of -N counts; undervolt-reset goes back to stock.
UNDERVOLT_IDS = ("undervolt-5", "undervolt-10", "undervolt-15", "undervolt-reset")
# V1.1 additions. Each is its own helper ID; none is a raw package name.
ASUS_EXTRA_IDS = ("aura-magenta",)
APP_IDS = ("libreoffice",)
BROWSER_IDS = (
    "browser-firefox", "browser-chrome", "browser-edge", "browser-vivaldi",
    "browser-opera", "browser-chromium", "browser-falkon",
    "browser-brave", "browser-librewolf", "browser-mullvad", "browser-tor",
    "browser-waterfox", "browser-zen", "browser-floorp", "browser-ungoogled",
)
BROWSER_EXTRA_IDS = ("remove-firefox",)
EXPERIMENTAL_IDS = ("ogc-kernel",)
# V1.2: "Turn on Bluetooth at boot" switch on the Basics page (one of the two
# is sent only when the user changes it).
BLUETOOTH_IDS = ("bluetooth-boot-on", "bluetooth-boot-off")
DGPU_CUTOFF_IDS = ("dgpu-cutoff-on", "dgpu-cutoff-off")
HELPER_IDS = (ALLOWED_IDS + NVIDIA_BRANCH_IDS + POWER_IDS + UNDERVOLT_IDS
              + ASUS_EXTRA_IDS + APP_IDS + BROWSER_IDS + BROWSER_EXTRA_IDS
              + EXPERIMENTAL_IDS + BLUETOOTH_IDS + DGPU_CUTOFF_IDS)

BUILD_LABEL = "V1.2.6"

ADDONS = {
    "asusctl": {
        "id": "asusctl",
        "title": "ASUS tools (asusctl + ROG Control Center)",
        "description": (
            "Controls fans and fan curves, keyboard lighting (Aura), AniMe/Slash "
            "lid displays, GPU mode (Eco / MUX), the battery charge limit and "
            "platform profiles on ASUS laptops, and installs the ROG Control "
            "Center app. Enables asusd and asus-shutdown. No charge limit is "
            "preset; it stays at the firmware default until you change it."
        ),
        "license": "MPL-2.0",
        "upstream": "https://github.com/OpenGamingCollective/asusctl",
        "packages": ["asusctl", "asusctl-rog-gui"],
        "services": ["asusd.service", "asus-shutdown.service"],
        "section": "asus",
        "available": True,
        "experimental": False,
        "notes": None,
        "terra_versions": {
            "asusctl": "1:6.5.0-1.fc45",
            "asusctl-rog-gui": "1:6.5.0-1.fc45",
        },
    },
    "cardwire": {
        "id": "cardwire",
        "title": "Cardwire (GPU switcher)",
        "description": (
            "Experimental replacement for the deprecated supergfxctl. Manages "
            "hybrid graphics with an eBPF policy and a GUI. Enables cardwired."
        ),
        "license": "GPL-3.0 (upstream)",
        "upstream": "https://github.com/OpenGamingCollective/cardwire",
        "packages": ["cardwire", "cardwire-gui"],
        "replaces": ["switcheroo-control"],
        "services": ["cardwired.service"],
        "section": "asus",
        "available": True,
        "experimental": True,
        "notes": (
            "Cardwire replaces switcheroo-control (the two conflict); "
            "it answers on switcheroo's D-Bus name, so 'Launch using "
            "discrete GPU' keeps working. Installed in its own step, so a "
            "problem here cannot stop the other ASUS tools (V1.1 fix). "
            "Upstream marks this experimental (Wayland only). It needs BPF LSM "
            "on the kernel command line; this app does not change boot options "
            "yet (TODO). With the NVIDIA driver, Cardwire is optional: the "
            "driver's own runtime PM handles offload."
        ),
        "terra_versions": {
            "cardwire": "0:0.12.3-3.fc45",
            "cardwire-gui": "0:0.12.3-3.fc45",
        },
    },
    "scopebuddy": {
        "id": "scopebuddy",
        "title": "ScopeBuddy",
        "description": "A helper script that makes gamescope easier to use on the desktop.",
        "license": "Apache-2.0",
        "upstream": "https://github.com/OpenGamingCollective/ScopeBuddy",
        "packages": ["ScopeBuddy"],
        "services": [],
        "section": "general",
        "available": True,
        "experimental": False,
        "notes": None,
        "terra_versions": {"ScopeBuddy": "0:1.5.0-3.fc45"},
    },
    "xonedo": {
        "id": "xonedo",
        "title": "xonedo (Xbox controller driver)",
        "description": (
            "Linux kernel driver for Xbox One and Xbox Series X|S controllers "
            "and the official wireless dongle."
        ),
        "license": "GPL-2.0-or-later (driver); Proprietary (dongle firmware)",
        "upstream": "https://github.com/OpenGamingCollective/xonedo",
        "packages": ["xonedo"],
        "services": [],
        "section": "general",
        "available": True,
        "experimental": False,
        "notes": (
            "Installing this also pulls xonedo-firmware, which Terra marks "
            "Proprietary (Xbox dongle firmware). The kernel module is built "
            "by akmods; a reboot may be required."
        ),
        "terra_versions": {"xonedo": "2:0.5.7-4.fc45", "akmod-xonedo": "2:0.5.7-5.fc45"},
    },
    "tdp-control": {
        "id": "tdp-control",
        "title": "TDP Control (Plasma applet)",
        "description": (
            "A KDE Plasma applet for performance profiles, TDP limits and GPU "
            "clocks on gaming handhelds (ROG Ally, Legion Go, Steam Deck and "
            "others). Also installs steamos-manager, which it requires."
        ),
        "license": "GPL-3.0-or-later (applet); MIT (steamos-manager, plus crate licenses)",
        "upstream": "https://github.com/OpenGamingCollective/plasma-applet-tdp-control",
        "packages": ["plasma-applet-tdp-control", "steamos-manager"],
        "services": [],
        "section": "handheld",
        "available": True,
        "experimental": False,
        "notes": (
            "Shown only on handhelds that steamos-manager supports. "
            "steamos-manager.service is enabled only when this device is in "
            "its supported list; elsewhere it is left off so it cannot fail "
            "at every boot."
        ),
        "terra_versions": {
            "plasma-applet-tdp-control": "0:0.2.0-1.fc45",
            "steamos-manager": "0:26.4.1-2.fc45",
        },
    },
    "multimedia": {
        "id": "multimedia",
        "title": "Multimedia codecs",
        "description": (
            "Installs patent-encumbered audio and video codecs (H.264, HEVC and "
            "others) from RPM Fusion, a third-party repository. Nothing is "
            "installed unless you opt in."
        ),
        "license": "Various; some codecs are patent-encumbered",
        "upstream": "https://rpmfusion.org/Howto/Multimedia",
        "packages": [],  # scripted howto, not a plain package list
        "services": [],
        "section": "general",
        "available": True,
        "experimental": False,
        "special": "rpmfusion-multimedia",
        "notes": (
            "Enables RPM Fusion free and nonfree, then follows the official "
            "howto: swap ffmpeg-free for ffmpeg, install the @multimedia group "
            "(excluding PackageKit-gstreamer-plugin), add hardware decode "
            "packages for AMD or Intel, and replace the noopenh264 stub with "
            "Cisco's openh264 (plus the Firefox H.264 plugin). Steam and the "
            "NVIDIA driver are separate options below."
        ),
    },
    "steam": {
        "id": "steam",
        "title": "Steam",
        "description": (
            "Installs Valve's Steam client from RPM Fusion nonfree (enabled "
            "for you), plus GameMode, Gamescope and MangoHud from the base repos."
        ),
        "license": "Proprietary (Steam client); free (GameMode, Gamescope, MangoHud)",
        "upstream": "https://github.com/rpmfusion/steam",
        "packages": ["steam"],
        "services": [],
        "section": "general",
        "available": True,
        "experimental": False,
        "special": "rpmfusion-steam",
        "notes": (
            "steam 1.0.0.87 from RPM Fusion nonfree. Adds the 32-bit NVIDIA "
            "libraries if the NVIDIA driver is installed, and the 32-bit Mesa "
            "freeworld drivers if the codecs option swapped them on AMD. "
            "Steam is not part of the ISO; it is only installed if you tick it."
        ),
    },
    "nvidia": {
        "id": "nvidia",
        "title": "NVIDIA driver",
        "description": (
            "Installs the proprietary NVIDIA driver from RPM Fusion, plus CUDA "
            "/ NVDEC / NVENC support. Pick a branch below. All of these come "
            "from RPM Fusion; no second NVIDIA repo is enabled."
        ),
        "license": "NVIDIA proprietary (driver and CUDA user-space)",
        "upstream": "https://rpmfusion.org/Howto/NVIDIA",
        "packages": ["akmod-nvidia", "xorg-x11-drv-nvidia-cuda", "xorg-x11-drv-nvidia-power", "libva-nvidia-driver"],
        "services": [],
        "section": "nvidia",
        "available": True,
        "experimental": False,
        "special": "rpmfusion-nvidia",
        # V1.1: asked for plain Latest / Locked / Legacy names with the
        # live version numbers (RPM Fusion F45, checked 2026-11-15).
        "branches": [
            {
                "id": "nvidia-current",
                "tier": "Latest",
                "version": "620.70.06",
                "label": "Latest — 620.70.06 (recommended)",
                "hint": "Newest driver from RPM Fusion; updates normally.",
                "default": True,
            },
            {
                "id": "nvidia-615",
                "tier": "Locked",
                "version": "615.78.08",
                "label": "Locked — 615.78.08 (stays on 615)",
                "hint": "Version-locked, so a system update will not move you to 620.",
                "default": False,
            },
            {
                "id": "nvidia-580xx",
                "tier": "Legacy",
                "version": "580.196.07",
                "label": "Legacy — 580.196.07 (older GPUs)",
                "hint": "For GPUs that 615/620 no longer support.",
                "default": False,
            },
        ],
        "branch_note": (
            "620.70.06 installs akmod-nvidia, xorg-x11-drv-nvidia-cuda, "
            "xorg-x11-drv-nvidia-power (suspend/resume services; Dynamic Boost "
            "on laptops) and libva-nvidia-driver from RPM Fusion updates. 615.78.08 installs "
            "the same packages pinned at 3:615.78.08-1.fc45 and version-locks "
            "them so a later update does not move you to 620. 580.196.07 "
            "installs the legacy akmod-nvidia-580xx stack, for older GPUs. "
            "The akmod build takes several minutes; do not reboot until it "
            "finishes. If Secure Boot is on, the module is signed with a "
            "local key you must enroll at the next reboot (MOK)."
        ),
        "notes": None,
    },

    "snapshots": {
        "id": "snapshots",
        "title": "Automatic snapshots",
        "description": (
            "Takes Btrfs snapshots of the system before and after package "
            "updates. You can roll back with Btrfs Assistant. "
            "/home is not included."
        ),
        "license": "GPL-2.0 (snapper); GPL-3.0 (Btrfs Assistant)",
        "upstream": "https://github.com/openSUSE/snapper",
        "packages": ["snapper", "libdnf5-plugin-actions", "btrfs-assistant"],
        "services": ["snapper-cleanup.timer"],
        "section": "snapshots",
        "available": True,
        "experimental": False,
        "special": "snapper-btrfs",
        # Recommended: pre-ticked when shown (Btrfs root). Still opt-in; the
        # user can untick it. Open decision: on by default at install?
        "default_checked": True,
        "notes": (
            "Shown only when / is Btrfs. Installs snapper, Btrfs Assistant, "
            "and libdnf5-plugin-actions so dnf5 can snapshot before and after "
            "each transaction (the older python3-dnf-plugin-snapper package "
            "is a DNF4 plugin and dnf5 does not load it). Keeps about 10 "
            "snapshots and leaves hourly timeline snapshots off. grub-btrfs "
            "is not in the package repositories or Terra, so a snapshot submenu is not added "
            "to the boot menu automatically; Btrfs Assistant can still set a "
            "snapshot as the default. A separate /boot is not snapshotted."
        ),
    },
}


# ---------------------------------------------------------------------------
# Power profile manager
#
# asusd (asusctl 6.5.0) and TuneD + tuned-ppd (Fedora 41+ default) both write
# /sys/firmware/acpi/platform_profile and the CPU EPP, both react to AC/battery
# changes, and both watch platform_profile for changes made by the other. Only
# one may own profiles. Sources (checked 2026-11-14):
#   asusctl 6.5.0 MANUAL.md "Profiles" and docs/distributions/fedora.md
#     https://github.com/OpenGamingCollective/asusctl/blob/6.5.0/MANUAL.md
#     https://github.com/OpenGamingCollective/asusctl/blob/6.5.0/docs/distributions/fedora.md
#   asusctl issue #264 (PowerDevil D-Bus-activates the PPD service; mask it)
#     https://github.com/OpenGamingCollective/asusctl/issues/264
#   Fedora 41 change: TuneD replaces power-profiles-daemon (tuned-ppd)
#     https://fedoraproject.org/wiki/Changes/TunedAsTheDefaultPowerProfileManagementDaemon
#   tuned 2.28.0 (F45): tuned/ppd/ppd.conf, tuned-ppd.service, profiles/*
#     https://github.com/redhat-performance/tuned/tree/v2.28.0/tuned/ppd
# ---------------------------------------------------------------------------
POWER_MANAGER = {
    "title": "Power profile manager",
    "description": (
        "Only one program should switch power profiles (fan mode, platform "
        "profile and CPU energy preference). Pick which one owns them. You can "
        "switch back any time from Liberalis Welcome."
    ),
    "choices": [
        {
            "id": "power-asusctl",
            "key": "asusctl",
            "label": "ASUS hybrid (asusctl + TuneD): ROG Control Center, Fn+F5, best battery",
            "requires": "asusctl",
            "detail": (
                "asusd switches the profile, fans and CPU power on AC and "
                "battery. TuneD keeps running only for device power saving "
                "on battery (SSD, Wi-Fi, USB, chipset) and never touches the "
                "CPU; tuned-ppd is masked so it cannot fight asusd. The power "
                "profile slider in Plasma's battery applet goes away; use ROG "
                "Control Center or Fn+F5 instead. Needs the ASUS tools, which "
                "are ticked for you."
            ),
        },
        {
            "id": "power-tuned-ppd",
            "key": "tuned-ppd",
            "label": "TuneD only (tuned-ppd): Plasma's power profile slider",
            "requires": None,
            "detail": (
                "TuneD + tuned-ppd own the power profiles, set from the slider "
                "in Plasma's battery applet. The Liberalis battery profiles, "
                "boost cap and battery TDP of the ASUS hybrid are not used. If "
                "asusctl is installed, its automatic AC/battery profile "
                "switching and EPP linking are turned off; fan curves, "
                "lighting and charge limit still work."
            ),
        },
    ],
    # The state the helper writes after a successful switch.
    "state_file": "/etc/liberalis/power-manager",
    # V1.2 hybrid: tuned.service runs the Liberalis device-only profiles.
    "services_asusctl_masks": ["tuned-ppd.service", "power-profiles-daemon.service"],
    "services_tuned_enable": ["tuned.service", "tuned-ppd.service"],
}


def power_choice_ids():
    return tuple(c["id"] for c in POWER_MANAGER["choices"])


def default_power_key(asus: bool) -> str:
    """ASUS hardware defaults to asusctl (2026-11-14); others to tuned-ppd."""
    return "asusctl" if asus else "tuned-ppd"


def visible_addons(show_asus: bool, show_nvidia: bool, show_snapshots: bool = False,
                   show_handheld: bool = False):
    """Return add-ons the UI should list (available, and section allowed)."""
    out = []
    for addon_id in ALLOWED_IDS:
        item = ADDONS[addon_id]
        if not item.get("available", False):
            continue
        section = item.get("section")
        if section == "asus" and not show_asus:
            continue
        if section == "nvidia" and not show_nvidia:
            continue
        if section == "snapshots" and not show_snapshots:
            continue
        if section == "handheld" and not show_handheld:
            continue
        out.append(item)
    return out


def hidden_todos():
    """Add-ons we would offer if they were packaged (none today)."""
    return [item for item in ADDONS.values() if not item.get("available", False)]


# ---------------------------------------------------------------------------
# Handhelds steamos-manager 26.4.1-2.fc45 (Terra) supports: the [[device]] DMI
# matches from /usr/share/steamos-manager/devices/*.toml in that RPM
# (extracted 2026-11-14). (sys_vendor, board_name, product_name, name); None
# means "not matched on". The helper re-checks against the installed files.
# ---------------------------------------------------------------------------
STEAMOS_MANAGER_DEVICES = (
    ('Anbernic', None, 'Win600', 'Anbernic Win600'),
    ('AOKZOE', None, 'AOKZOE A1 AR07', 'Aokzoe A1'),
    ('AOKZOE', None, 'AOKZOE A1 Pro', 'Aokzoe A1 Pro'),
    ('AOKZOE', None, 'AOKZOE A1X', 'Aokzoe A1X'),
    ('AYANEO', None, 'AYANEO 2', 'AYANEO 2'),
    ('AYANEO', None, 'AYANEO 2S', 'AYANEO 2S'),
    ('AYANEO', None, 'GEEK', 'AYANEO GEEK'),
    ('AYANEO', None, 'GEEK 1S', 'AYANEO GEEK 1S'),
    ('AYANEO', None, 'AYANEO GEEK 1S', 'AYANEO GEEK 1S'),
    ('AYA NEO', None, 'AYA NEO FOUNDER', 'AYANEO'),
    ('AYA NEO', None, 'AYA NEO 2021', 'AYANEO'),
    ('AYANEO', None, 'AYANEO 2021', 'AYANEO'),
    ('AYANEO', None, 'AYANEO 2021 Pro', 'AYANEO'),
    ('AYANEO', None, 'AYANEO 2021 Pro Retro Power', 'AYANEO'),
    ('AYANEO', None, 'AYANEO 3', 'AYANEO 3'),
    ('AYANEO', None, 'AIR', 'AYANEO AIR'),
    ('AYANEO', None, 'AIR Pro', 'AYANEO AIR Pro'),
    ('AYANEO', None, 'AIR 1S', 'AYANEO AIR 1S'),
    ('AYANEO', None, 'AIR 1S Limited', 'AYANEO AIR 1S'),
    ('AYANEO', 'AB05-AMD', 'AIR Plus', 'AYANEO AIR +'),
    ('AYANEO', 'AB05-Mendocino', 'AIR Plus', 'AYANEO AIR +'),
    ('AYANEO', None, 'FLIP DS', 'AYANEO FLIP DS'),
    ('AYANEO', None, 'FLIP 1S DS', 'AYANEO 1S DS'),
    ('AYANEO', None, 'FLIP KB', 'AYANEO FLIP KB'),
    ('AYANEO', None, 'AYANEO KUN', 'AYANEO KUN'),
    ('AYANEO', None, 'AYANEO NEXT', 'AYANEO NEXT'),
    ('AYANEO', None, 'NEXT', 'AYANEO NEXT'),
    ('AYANEO', None, 'AYANEO NEXT Advance', 'AYANEO NEXT'),
    ('AYANEO', None, 'NEXT Advance', 'AYANEO NEXT'),
    ('AYANEO', None, 'AYANEO NEXT Pro', 'AYANEO NEXT'),
    ('AYANEO', None, 'NEXT Pro', 'AYANEO NEXT'),
    ('AYANEO', None, 'NEXT Lite', 'AYANEO NEXT'),
    ('AYANEO', None, 'SLIDE', 'AYANEO SLIDE'),
    ('ayn', None, 'Loki Max', 'AYN Loki'),
    ('ayn', None, 'Loki MiniPro', 'AYN Loki'),
    ('ayn', None, 'Loki Zero', 'AYN Loki'),
    ('Default string', None, 'AMD BC-250', 'AMD BC-250'),
    ('GPD', None, 'G1618-03', 'GPD WIN 3'),
    ('GPD', None, 'G1618-04', 'GPD WIN 4'),
    ('GPD', None, 'G1618-05', 'GPD WIN 5'),
    ('GPD', None, 'G1619-04', 'GPD WIN MAX 2'),
    ('GPD', None, 'G1617-01', 'GPD WIN Mini'),
    ('LENOVO', None, '83L3', 'Legion Go S'),
    ('LENOVO', None, '83N6', 'Legion Go S'),
    ('LENOVO', None, '83Q2', 'Legion Go S'),
    ('LENOVO', None, '83Q3', 'Legion Go S'),
    ('LENOVO', None, '83E1', 'Legion Go'),
    ('LENOVO', None, '83N0', 'Legion Go 2'),
    ('LENOVO', None, '83N1', 'Legion Go 2'),
    ('Micro-Star International Co., Ltd.', 'MS-1T8K', None, 'MSI Claw'),
    ('Micro-Star International Co., Ltd.', 'MS-1T41', None, 'MSI Claw'),
    ('Micro-Star International Co., Ltd.', 'MS-1T42', None, 'MSI Claw'),
    ('Micro-Star International Co., Ltd.', 'MS-1T52', None, 'MSI Claw'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER 2 ARP23', 'ONEXPLAYER 2'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER 2 PRO ARP23', 'ONEXPLAYER 2'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER 2 PRO ARP23P', 'ONEXPLAYER 2'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER 2 PRO ARP23H', 'ONEXPLAYER 2'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER 2 PRO ARP23 EVA-01', 'ONEXPLAYER 2'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER F1', 'ONEXPLAYER F1'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER F1Pro', 'ONEXPLAYER F1'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER F1 EVA-01', 'ONEXPLAYER F1'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER F1 EVA-02', 'ONEXPLAYER F1'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER F1 OLED', 'ONEXPLAYER F1'),
    ('ONE-NETBOOK', None, 'ONEXPLAYER G1 A', 'ONEXPLAYER G1'),
    ('OrangePi', None, 'NEO-01', 'Orange Pi Neo'),
    ('ASUSTeK COMPUTER INC.', 'RC71L', None, 'ROG Ally'),
    ('ASUSTeK COMPUTER INC.', 'RC72LA', None, 'ROG Ally'),
    ('ASUSTeK COMPUTER INC.', 'RC73XA', None, 'ROG Xbox Ally'),
    ('ASUSTeK COMPUTER INC.', 'RC73YA', None, 'ROG Xbox Ally'),
    ('Valve', 'Jupiter', None, 'Steam Deck'),
    ('Valve', 'Galileo', None, 'Steam Deck'),
    ('Valve', 'Fremont', None, 'Steam Machine'),
    ('ZOTAC', 'G0A1W', None, 'Zotac ZONE'),
    ('ZOTAC', 'G1A1W', None, 'Zotac ZONE'),
)


def steamos_manager_device(sys_vendor: str, board_name: str, product_name: str):
    """Friendly name of the matching handheld, or None."""
    for vendor, board, product, name in STEAMOS_MANAGER_DEVICES:
        if vendor != sys_vendor:
            continue
        if board is not None and board != board_name:
            continue
        if product is not None and product != product_name:
            continue
        return name
    return None


# ---------------------------------------------------------------------------
# CPU undervolt (opt-in page). the 2025 G14 has a Ryzen AI 9 HX 370
# (Strix Point) and he undervolts it on Linux with `ryzenadj --set-coall`.
#   ryzenadj: NOT in Fedora 45, Terra 45 or RPM Fusion (metadata checked
#     2026-11-14). From COPR shdwchn10/ryzenadj, fedora-45-x86_64:
#     ryzenadj 0.18.0^20260220.527cacc-1.fc45 (includepkgs=ryzenadj only).
#     RyzenAdj added Strix Point Curve Optimizer on 2025-05-25 (f7f271c);
#     lib/api.c set_coall sends SMU message 0x4C on FAM_STRIXPOINT.
#   ryzen_smu: Terra akmod-ryzen_smu 0.1.7^20260815git.d298366-2.fc45
#     (upstream https://github.com/amkillam/ryzen_smu lists Strix Point).
#   Encoding: value = 0x100000 - N for an offset of -N counts (same as
#     G-Helper app/Pawn/RyzenSmu.cs EncodeCurve). Counts, not mV.
#   Supported CPUs (2026-11-15): data/undervolt-generations.tsv, shared with
#     liberalis-undervolt. Strix Point is "tested"; Cezanne, Rembrandt,
#     Phoenix, Hawk Point, Dragon Range (laptops only), Krackan Point,
#     Strix Halo and Fire Range (laptops only) are "untested". Anything else
#     is hidden.
# ---------------------------------------------------------------------------
UNDERVOLT = {
    "title": "CPU undervolt (Curve Optimizer)",
    # Supported CPUs: undervolt-generations.tsv (see undervolt_generations()).
    "generations": "/usr/share/liberalis-welcome/undervolt-generations.tsv",
    "untested_warning": (
        "Untested: Liberalis has only been tested with this undervolt on Strix "
        "Point (Ryzen AI 9 HX 370). RyzenAdj and ryzen_smu list your CPU "
        "generation, but it may not work on your CPU: the setting may be "
        "ignored or rejected, or behave differently. Start at -5."
    ),
    "readback_note": (
        "The Curve Optimizer offset cannot be read back from the CPU (the SMU "
        "only accepts it; RyzenAdj and ryzen_smu have no way to read it). "
        "\"Active now\" means: the SMU accepted the value this boot (and after "
        "the last resume). Check any time with: sudo liberalis-undervolt verify"
    ),
    "choices": [
        {"id": "undervolt-5", "offset": -5, "hex": "0xFFFFB", "label": "-5 (mild)"},
        {"id": "undervolt-10", "offset": -10, "hex": "0xFFFF6", "label": "-10"},
        {"id": "undervolt-15", "offset": -15, "hex": "0xFFFF1", "label": "-15 (strongest offered)"},
    ],
    "reset_id": "undervolt-reset",
    "conf": "/etc/liberalis/undervolt.conf",
    "run_state": "/run/liberalis-undervolt.state",
    "state_dir": "/var/lib/liberalis/undervolt",
    "packages": ["akmod-ryzen_smu", "ryzen_smu", "ryzenadj"],
    "copr": "https://copr.fedorainfracloud.org/coprs/shdwchn10/ryzenadj/",
    "disclaimer": (
        "Undervolting runs your CPU below AMD's tested voltage. It can make "
        "this computer unstable: random crashes, freezes, failed boots, "
        "corrupted files or lost unsaved work, sometimes only under specific "
        "loads or after hours of use. Every chip is different; a value that "
        "works on someone else's laptop may not work on yours. You use it at "
        "your own risk."
    ),
    "accept_label": (
        "I understand that undervolting can make this computer unstable and "
        "may cause crashes, freezes or data loss, and I accept that risk."
    ),
    "after_apply": (
        "The undervolt is applied on every boot and after every resume until "
        "you change it. If you get crashes or freezes, open Liberalis Welcome "
        "(or CPU Undervolt) from the application menu and press Reset to "
        "stock, or run: sudo liberalis-undervolt reset. If the computer fails "
        "to boot, the next boot skips the undervolt automatically."
    ),
}


def undervolt_encode(offset: int) -> str:
    """-5 -> 0xFFFFB (0x100000 - 5)."""
    if offset >= 0:
        return "0x0"
    return f"0x{0x100000 + offset:X}"



def _undervolt_table_path() -> Path:
    env = os.environ.get("LIBERALIS_UNDERVOLT_GENERATIONS")
    if env:
        return Path(env)
    installed = Path(UNDERVOLT["generations"])
    if installed.exists():
        return installed
    return Path(__file__).resolve().parent.parent / "data" / "undervolt-generations.tsv"


UNDERVOLT_GEN_FIELDS = ("key", "name", "family", "models", "tested", "mailbox",
                        "smu_msg", "encoding", "readback", "laptop_only", "examples")


def undervolt_generations() -> list[dict]:
    """Rows of undervolt-generations.tsv (shared with liberalis-undervolt)."""
    rows: list[dict] = []
    try:
        text = _undervolt_table_path().read_text(encoding="utf-8")
    except OSError:
        return rows
    for line in text.splitlines():
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < len(UNDERVOLT_GEN_FIELDS):
            continue
        row = dict(zip(UNDERVOLT_GEN_FIELDS, parts))
        try:
            row["family"] = int(row["family"])
            row["models"] = tuple(int(m) for m in row["models"].split(","))
        except ValueError:
            continue
        row["tested"] = row["tested"] == "yes"
        row["laptop_only"] = row["laptop_only"] == "yes"
        rows.append(row)
    return rows


def undervolt_generation(family_model: str, has_battery: bool) -> tuple[dict | None, str]:
    """(row, "") if this CPU is offered the undervolt, else (row-or-None, reason).

    Same rules as `liberalis-undervolt detect`.
    """
    fam_s, _, mod_s = family_model.partition(":")
    try:
        fam, mod = int(fam_s), int(mod_s)
    except ValueError:
        return None, f"family:model {family_model} is not in the supported list"
    for row in undervolt_generations():
        if row["family"] == fam and mod in row["models"]:
            if row["laptop_only"] and not has_battery:
                return row, (f"{row['name']} shares its CPU ID with a desktop chip; "
                             "only offered on laptops (no battery found)")
            return row, ""
    return None, f"family:model {family_model} is not in the supported list"


# ---------------------------------------------------------------------------
# V1.1: browsers (first-setup "Basics" page). All opt-in; Firefox is on the
# ISO and is fine for the live session. Sources checked 2026-11-15:
#   fedora  - Fedora 45 repos (firefox 160.0, chromium 156, falkon 26.08.3,
#             torbrowser-launcher 0.3.9)
#   vendor  - the browser maker's official RPM repo, the same .repo the vendor
#             documents; key shipped in browser-keys/ and checked by fingerprint
#   flathub - Flathub, only where Flathub shows the publisher as verified
# Not offered: Chrome/Edge/Vivaldi/Opera/Chromium on Flathub (community
# wrappers, unverified) because the vendor RPM repo is the official source;
# Mullvad's Flathub build is unverified, so we use Mullvad's own RPM repo.
# Full table with links: docs/browsers.md
# ---------------------------------------------------------------------------
BROWSER_GROUPS = (
    ("mainstream", "Mainstream"),
    ("privacy", "Privacy-focused"),
)

BROWSERS = (
    # ---- Mainstream ----
    {"id": "browser-firefox", "name": "Firefox", "group": "mainstream",
     "kind": "fedora", "source": "Liberalis base repos (already installed)",
     "package": "firefox", "license": "MPL-2.0",
     "desktop": ("org.mozilla.firefox.desktop", "firefox.desktop"),
     "blurb": "Mozilla's browser. Already on Liberalis; tick to keep or reinstall it."},
    {"id": "browser-chrome", "name": "Google Chrome", "group": "mainstream",
     "kind": "vendor", "source": "Google's official repo (dl.google.com)",
     "package": "google-chrome-stable", "license": "Proprietary",
     "desktop": ("google-chrome.desktop",),
     "blurb": "Google's browser, with Google account sync."},
    {"id": "browser-edge", "name": "Microsoft Edge", "group": "mainstream",
     "kind": "vendor", "source": "Microsoft's official repo (packages.microsoft.com)",
     "package": "microsoft-edge-stable", "license": "Proprietary",
     "desktop": ("microsoft-edge.desktop",),
     "blurb": "Microsoft's Chromium-based browser, with Microsoft account sync."},
    {"id": "browser-vivaldi", "name": "Vivaldi", "group": "mainstream",
     "kind": "vendor", "source": "Vivaldi's official repo (repo.vivaldi.com)",
     "package": "vivaldi-stable", "license": "Proprietary (Chromium core is open source)",
     "desktop": ("vivaldi-stable.desktop",),
     "blurb": "Highly customisable, with tabs, mail and notes built in."},
    {"id": "browser-opera", "name": "Opera", "group": "mainstream",
     "kind": "vendor", "source": "Opera's official repo (rpm.opera.com)",
     "package": "opera-stable", "license": "Proprietary",
     "desktop": ("opera.desktop",),
     "blurb": "Chromium-based, with a sidebar and built-in browser VPN."},
    {"id": "browser-chromium", "name": "Chromium", "group": "mainstream",
     "kind": "fedora", "source": "Liberalis base repos",
     "package": "chromium", "license": "BSD-3-Clause and others",
     "desktop": ("chromium-browser.desktop", "chromium.desktop"),
     "blurb": "The open-source base of Chrome, from the base repos."},
    {"id": "browser-falkon", "name": "Falkon", "group": "mainstream",
     "kind": "fedora", "source": "Liberalis base repos (KDE project)",
     "package": "falkon", "license": "GPL-3.0-or-later",
     "desktop": ("org.kde.falkon.desktop",),
     "blurb": "KDE's own lightweight browser."},
    # ---- Privacy-focused ----
    {"id": "browser-brave", "name": "Brave", "group": "privacy",
     "kind": "vendor", "source": "Brave's official repo (brave-browser-rpm-release.s3.brave.com)",
     "package": "brave-browser", "license": "MPL-2.0",
     "desktop": ("brave-browser.desktop",),
     "blurb": "Chromium-based, blocks ads and trackers by default."},
    {"id": "browser-librewolf", "name": "LibreWolf", "group": "privacy",
     "kind": "flathub", "source": "Flathub (verified: LibreWolf Community)",
     "package": "io.gitlab.librewolf-community", "license": "MPL-2.0",
     "desktop": ("io.gitlab.librewolf-community.desktop",),
     "blurb": "Firefox with telemetry removed and privacy settings hardened."},
    {"id": "browser-mullvad", "name": "Mullvad Browser", "group": "privacy",
     "kind": "vendor", "source": "Mullvad's official repo (repository.mullvad.net)",
     "package": "mullvad-browser", "license": "MPL-2.0",
     "desktop": ("mullvad-browser.desktop",),
     "blurb": "Tor Browser's anti-fingerprinting without the Tor network; made with the Tor Project."},
    {"id": "browser-tor", "name": "Tor Browser", "group": "privacy",
     "kind": "fedora", "source": "Liberalis base repos (torbrowser-launcher)",
     "package": "torbrowser-launcher", "license": "MIT (launcher); Tor Browser is free software",
     "desktop": ("torbrowser.desktop",), "default_ok": False,
     "blurb": "Browses over the Tor network for strong anonymity. Slower. The launcher downloads Tor Browser from torproject.org and checks its signature."},
    {"id": "browser-waterfox", "name": "Waterfox", "group": "privacy",
     "kind": "flathub", "source": "Flathub (verified: BrowserWorks, waterfox.net)",
     "package": "net.waterfox.waterfox", "license": "MPL-2.0",
     "desktop": ("net.waterfox.waterfox.desktop",),
     "blurb": "Firefox-based, privacy-minded, no telemetry."},
    {"id": "browser-zen", "name": "Zen Browser", "group": "privacy",
     "kind": "flathub", "source": "Flathub (verified: Zen Team, zen-browser.app)",
     "package": "app.zen_browser.zen", "license": "MPL-2.0",
     "desktop": ("app.zen_browser.zen.desktop",),
     "blurb": "Firefox-based, with vertical tabs and a calm, modern layout."},
    {"id": "browser-floorp", "name": "Floorp", "group": "privacy",
     "kind": "flathub", "source": "Flathub (verified: Ablaze, ablaze.one)",
     "package": "one.ablaze.floorp", "license": "MPL-2.0",
     "desktop": ("one.ablaze.floorp.desktop",),
     "blurb": "Firefox-based, with a sidebar, workspaces and lots of layout options."},
    {"id": "browser-ungoogled", "name": "ungoogled-chromium", "group": "privacy",
     "kind": "flathub", "source": "Flathub (verified: ungoogled-software)",
     "package": "io.github.ungoogled_software.ungoogled_chromium",
     "license": "BSD-3-Clause and others",
     "desktop": ("io.github.ungoogled_software.ungoogled_chromium.desktop",),
     "blurb": "Chromium with every Google service and request stripped out."},
)

BROWSER_NOTE = (
    "All optional. Firefox is already installed and works in the live session. "
    "Browsers from a vendor repo get updates from that vendor through normal "
    "system updates; Flathub browsers update through Discover."
)
REMOVE_FIREFOX_LABEL = "Remove Firefox after the browsers above install (your Firefox profile in ~/.mozilla is kept)"


def browser(browser_id):
    for b in BROWSERS:
        if b["id"] == browser_id:
            return b
    raise KeyError(browser_id)


def browsers_in_group(group):
    return [b for b in BROWSERS if b["group"] == group]


def browser_selection_ids(picked, remove_firefox=False):
    """Helper IDs for the browser picker. picked: iterable of browser IDs.

    remove-firefox is only added when another browser is picked and Firefox
    itself is not (the helper refuses other combinations).
    """
    ids = [b["id"] for b in BROWSERS if b["id"] in set(picked)]
    others = [i for i in ids if i != "browser-firefox"]
    if remove_firefox and others and "browser-firefox" not in ids:
        ids.append("remove-firefox")
    return ids


# ---------------------------------------------------------------------------
# V1.1: LibreOffice moved off the ISO to save ~600 MB; opt-in here.
# ---------------------------------------------------------------------------
LIBREOFFICE = {
    "id": "libreoffice",
    "title": "LibreOffice",
    "description": (
        "Office suite: Writer, Calc, Impress, Draw and Math, from the base repos. "
        "Not on the ISO any more, to keep the download small."
    ),
    "license": "MPL-2.0",
    "packages": ["@libreoffice", "libreoffice-draw", "libreoffice-math"],
}

# ---------------------------------------------------------------------------
# V1.2: Bluetooth at boot (Basics page). Default OFF: Bluetooth stays off at
# boot and login until switched on in the tray (2026-11-15). Done with
# BlueZ's AutoEnable and KDE bluedevil's launchState, see
# /usr/libexec/liberalis/liberalis-bluetooth-boot.
BLUETOOTH = {
    "title": "Turn on Bluetooth at boot",
    "description": (
        "Off saves a little battery: Bluetooth stays off after you start the "
        "computer until you switch it on from the Bluetooth icon in the panel. "
        "Turn this on if you use a Bluetooth mouse, keyboard or headphones "
        "every day."
    ),
    "on_id": "bluetooth-boot-on",
    "off_id": "bluetooth-boot-off",
    "state_file": "/etc/liberalis/bluetooth-boot",
    "main_conf": "/etc/bluetooth/main.conf",
}


def bluetooth_change_id(current_on: bool, want_on: bool):
    """Helper ID to send, or None when the switch was not changed."""
    if current_on == want_on:
        return None
    return BLUETOOTH["on_id"] if want_on else BLUETOOTH["off_id"]


# ---------------------------------------------------------------------------
# V1.2.1: dGPU battery cutoff (opt-in, default off). ASUS dgpu_disable=1 on
# battery when the NVIDIA GPU is idle; dgpu_disable=0 + PCI rescan on AC, at
# boot on AC, before sleep on AC and at shutdown. See
# /usr/libexec/liberalis/liberalis-dgpu-cutoff.
# ---------------------------------------------------------------------------
DGPU_CUTOFF = {
    "title": "Power off the NVIDIA GPU on battery",
    "description": (
        "Much longer battery life: on battery, the NVIDIA GPU is switched off "
        "completely when no app is using it, and plugging in brings it back. "
        "The Radeon graphics built into the CPU keep running the screen."
    ),
    "warning_title": "Power off the NVIDIA GPU on battery?",
    "warning": (
        "This fully powers off the NVIDIA GPU on battery for much longer "
        "battery life. While unplugged, games, CUDA apps and monitors "
        "connected to the NVIDIA ports won't work. Plugging in brings the GPU "
        "back automatically. If it ever doesn't come back, run "
        "liberalis-power dgpu-restore and reboot while plugged in."
    ),
    "warning_more": (
        "While this is on, Cardwire's own \"Switch mode on battery\" setting "
        "is turned off so the two don't conflict. Liberalis switches Cardwire "
        "to Integrated before powering the GPU off, and back to Hybrid when "
        "you plug in. You can turn this off at any time here, or by running: "
        "sudo liberalis-power dgpu-cutoff off"
    ),
    "on_id": "dgpu-cutoff-on",
    "off_id": "dgpu-cutoff-off",
    "state_file": "/etc/liberalis/dgpu-cutoff",
    "active_marker": "/var/lib/liberalis/dgpu-cutoff-active",
}

# V1.2.2: "Desktop on Radeon only" (Liberalis Power > GPU). Opt-in.
DESKTOP_RADEON = {
    "title": "Run the desktop on the Radeon GPU only",
    "description": (
        "The KDE desktop uses only the AMD Radeon graphics built into the CPU, "
        "so it never keeps the NVIDIA GPU awake. Games and apps can still use "
        "the NVIDIA GPU (\"Launch using discrete GPU\", Steam or Cardwire). "
        "Takes effect at your next login."
    ),
    "warning_title": "Run the desktop on the Radeon GPU only?",
    "warning": (
        "From your next login, the KDE desktop uses only the AMD Radeon "
        "graphics built into the CPU. Games and apps can still use the NVIDIA "
        "GPU. While this is on, monitors connected to ports wired to the "
        "NVIDIA GPU stay dark. On the ROG Zephyrus G14 (2025), those are the "
        "HDMI port and the right-hand USB-C port; the left-hand USB-C port "
        "keeps working."
    ),
    "warning_more": (
        "If the desktop ever fails to start with this setting, Liberalis "
        "skips it after two failed logins. To turn it off from a text console "
        "(Ctrl+Alt+F3), run: sudo liberalis-power desktop-radeon off"
    ),
    "on_action": "desktop-radeon-on",
    "off_action": "desktop-radeon-off",
}

# V1.2.2: performance and power settings live in the Liberalis Power app.
POWER_APP = {
    "title": "Power, GPU and performance settings",
    "description": (
        "Battery life, the NVIDIA GPU, the battery TDP limit, 60 Hz on battery "
        "and the CPU undervolt are now in their own app, Liberalis Power. You "
        "can open it here, or later from the app menu."
    ),
    "button": "Open Liberalis Power",
    "command": "liberalis-power-gui",
}


def dgpu_cutoff_change_id(current_on: bool, want_on: bool):
    """Helper ID to send, or None when the switch was not changed."""
    if current_on == want_on:
        return None
    return DGPU_CUTOFF["on_id"] if want_on else DGPU_CUTOFF["off_id"]


# V1.1: keyboard lighting in Liberalis magenta, via asusctl 6.5.0
# ("asusctl aura effect static -c bd0067"; checked in asusctl source).
# ---------------------------------------------------------------------------
AURA = {
    "id": "aura-magenta",
    "title": "Keyboard lighting: Liberalis magenta",
    "colour": "#BD0067",
    "description": (
        "Sets the keyboard backlight to a static Liberalis magenta (#BD0067) "
        "with asusctl. Change it any time in ROG Control Center. Needs the "
        "ASUS tools (ticked for you)."
    ),
    "command": ["asusctl", "aura", "effect", "static", "-c", "bd0067"],
}

# ---------------------------------------------------------------------------
# V1.1: experimental OGC kernel. Locked until the G14 test in
# docs/ogc-kernel-plan.md section 6 passes; unlock with
#   sudo mkdir -p /etc/liberalis/experimental && sudo touch /etc/liberalis/experimental/ogc-kernel
# ---------------------------------------------------------------------------
OGC_KERNEL = {
    "id": "ogc-kernel",
    "title": "EXPERIMENTAL: Open Gaming Collective kernel 7.3.4-ogc5.1",
    "gate_file": "/etc/liberalis/experimental/ogc-kernel",
    "description": (
        "Adds the OGC gaming kernel as an extra boot-menu entry. The normal "
        "Liberalis kernel stays installed and stays the default, so a plain "
        "reboot always comes back to it."
    ),
    "warnings": (
        "Not signed for Secure Boot: only works with Secure Boot off (we refuse otherwise).",
        "No automatic updates: there is no OGC package repo yet.",
        "NVIDIA and ryzen_smu modules are rebuilt for it; if that fails, do not boot it.",
        "Experimental: if it misbehaves, pick the normal kernel in the boot menu.",
    ),
    "revert": "sudo liberalis-kernel ogc-remove",
}


def ogc_unlocked(gate_file=None):
    path = gate_file or os.environ.get("LIBERALIS_WELCOME_OGC_GATE") or OGC_KERNEL["gate_file"]
    return Path(path).exists()


# ---------------------------------------------------------------------------
# V1.1: firmware-disabled dGPU (ASUS). Same paths as the helper.
# ---------------------------------------------------------------------------
DGPU_DISABLE_PATHS = (
    "/sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value",
    "/sys/devices/platform/asus-nb-wmi/dgpu_disable",
)


def dgpu_firmware_state(root=None):
    """'disabled', 'enabled', 'unknown' or 'unsupported'."""
    root = root if root is not None else os.environ.get("LIBERALIS_WELCOME_SYSFS_ROOT", "")
    for p in DGPU_DISABLE_PATHS:
        f = Path(root + p)
        if f.exists():
            try:
                v = f.read_text().strip()
            except OSError:
                return "unknown"
            return {"1": "disabled", "0": "enabled"}.get(v, "unknown")
    return "unsupported"


# ---------------------------------------------------------------------------
# V1.1: hostname (same rule as the helper: one lowercase RFC 1123 label)
# ---------------------------------------------------------------------------
import re as _re

HOSTNAME_RE = _re.compile(r"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$")


def normalize_hostname(text):
    """Lowercase, spaces/underscores to '-', drop other characters."""
    t = (text or "").strip().lower().replace(" ", "-").replace("_", "-")
    t = _re.sub(r"[^a-z0-9-]", "", t)
    t = _re.sub(r"-{2,}", "-", t).strip("-")
    return t[:63].rstrip("-")


def valid_hostname(name):
    return bool(HOSTNAME_RE.match(name or ""))
