#!/usr/bin/env python3
"""Check the Liberalis TuneD profiles (V1.2).

Two levels:
  1. Always: INI syntax, [main] summary, only allowed sections (never [cpu],
     [acpi], [bootloader], [scheduler], [audio], [video], ...: asusd owns the
     CPU side and audio stays as is), no include=, script hooks executable.
  2. If a TuneD source tree is given (--tuned-src DIR, a checkout of the
     TuneD sources): load each profile with
     TuneD's own profile loader and check every option against the plugin's
     _get_config_options().

    scripts/check-tuned-profiles.py [--tuned-src DIR] [PROFILES_DIR]
"""
import configparser
import importlib
import os
import sys

ALLOWED = {"main", "sysfs", "sysctl", "script", "usb", "net", "disk", "scsi_host"}
FORBIDDEN = {"cpu", "acpi", "bootloader", "scheduler", "audio", "video", "irqbalance",
             "selinux", "modules", "eeepc_she", "uncore", "irq", "rtentsk", "vm"}
PROFILES = ("liberalis-battery", "liberalis-ac")


def basic(pdir):
    rc = 0
    for name in PROFILES:
        path = os.path.join(pdir, name, "tuned.conf")
        cp = configparser.ConfigParser(interpolation=None, strict=True)
        cp.optionxform = str
        try:
            with open(path, encoding="utf-8") as f:
                cp.read_file(f)
        except (OSError, configparser.Error) as e:
            print("FAIL %s: %s" % (path, e))
            rc = 1
            continue
        secs = set(cp.sections())
        bad = secs & FORBIDDEN
        unknown = secs - ALLOWED - FORBIDDEN
        if bad:
            print("FAIL %s: forbidden section(s) %s" % (name, sorted(bad)))
            rc = 1
        if unknown:
            print("FAIL %s: unexpected section(s) %s" % (name, sorted(unknown)))
            rc = 1
        if not cp.has_option("main", "summary"):
            print("FAIL %s: [main] summary missing" % name)
            rc = 1
        if cp.has_option("main", "include"):
            print("FAIL %s: include= would pull a stock profile's [cpu]/[acpi]" % name)
            rc = 1
        if cp.has_section("script"):
            sc = cp.get("script", "script").replace("${i:PROFILE_DIR}", os.path.join(pdir, name))
            if not os.access(sc, os.X_OK):
                print("FAIL %s: script %s not executable" % (name, sc))
                rc = 1
        if cp.has_section("sysfs"):
            for k in cp.options("sysfs"):
                if not k.startswith("/sys/"):
                    print("FAIL %s: sysfs path outside /sys: %s" % (name, k))
                    rc = 1
        if rc == 0:
            print("ok   %s: sections %s" % (name, sorted(secs)))
    return rc


def with_tuned(pdir, src):
    sys.path.insert(0, src)
    from tuned.profiles.loader import Loader
    from tuned.profiles.locator import Locator
    from tuned.profiles.merger import Merger
    from tuned.profiles.factory import Factory
    from tuned.profiles.variables import Variables
    from tuned.utils.global_config import GlobalConfig

    gconf = os.path.join(src, "tuned-main.conf")
    loader = Loader(Locator([pdir]), Factory(), Merger(), GlobalConfig(config_file=gconf), Variables())
    rc = 0
    for name in PROFILES:
        prof = loader.load([name])
        for uname, unit in prof.units.items():
            plugin = unit.type
            mod = importlib.import_module("tuned.plugins.plugin_%s" % plugin)
            classes = [getattr(mod, a) for a in dir(mod)
                       if a.endswith("Plugin") and a != "Plugin" and isinstance(getattr(mod, a), type)]
            opts = dict(unit.options)
            if plugin not in ("sysfs", "sysctl"):   # these take free-form keys
                valid = set(classes[0]._get_config_options().keys())
                for k in opts:
                    if k not in valid:
                        print("FAIL %s [%s]: unknown option %s" % (name, uname, k))
                        rc = 1
            print("ok   %s [%s] (TuneD loader, plugin %s): %s" % (name, uname, plugin, opts))
    return rc


def main(argv):
    src = None
    args = []
    it = iter(argv[1:])
    for a in it:
        if a == "--tuned-src":
            src = next(it)
        else:
            args.append(a)
    here = os.path.dirname(os.path.abspath(__file__))
    pdir = args[0] if args else os.path.join(here, "..", "branding/rootfs/usr/lib/tuned/profiles")
    rc = basic(pdir)
    if src:
        rc |= with_tuned(pdir, src)
    else:
        print("(no --tuned-src: TuneD loader check skipped)")
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv))
