# OLED backlight guard: not shipped

Removed from the image on 30 Dec 2026 because it has not been tested on
hardware. These files are parked here until it is tested. Nothing in the
kickstart, the kiwi preparation or the RPM packages copies this folder into
the image.

The helper, the oneshot unit and the udev rule are stored in the same layout
they would have under `branding/rootfs/`, and are byte-identical to the
1.2.6.1-60hz-backlight bundle (the udev rule was moved from `etc/udev/rules.d`
to `usr/lib/udev/rules.d` when it was folded in).

Offline test: `bash contrib/untested/oled-backlight-guard/test-backlight-guard.sh`
