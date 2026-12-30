# shellcheck shell=sh
# Liberalis V1.2.4: "Desktop on Radeon only" (off unless turned on in
# Liberalis Power or with: sudo liberalis-power desktop-radeon on).
# Sourced by Plasma at login, before KWin starts. Sets KWIN_DRM_DEVICES to the
# Radeon iGPU's /dev/dri/by-path node, found again at every login. Prints
# nothing (and the setting is ignored) when that node is missing, the MUX is in
# dGPU-only mode, or two logins in a row did not reach the desktop.
if [ -x /usr/libexec/liberalis/liberalis-desktop-gpu ] && [ -z "${KWIN_DRM_DEVICES:-}" ]; then
    _liberalis_kwin_gpu=$(/usr/libexec/liberalis/liberalis-desktop-gpu login 2>/dev/null)
    if [ -n "$_liberalis_kwin_gpu" ]; then
        # login already refused a missing node; check again (unescape \:).
        _liberalis_kwin_path=$(printf '%s' "$_liberalis_kwin_gpu" | tr -d '\\')
        if [ -e "$_liberalis_kwin_path" ]; then
            KWIN_DRM_DEVICES=$_liberalis_kwin_gpu
            export KWIN_DRM_DEVICES
            # Keep KWin from loading NVIDIA's EGL vendor (that left
            # kwin_wayland holding /dev/nvidia-modeset even with the pin).
            _liberalis_egl=${LIBERALIS_EGL_VENDOR:-/usr/share/glvnd/egl_vendor.d/50_mesa.json}
            if [ -e "$_liberalis_egl" ]; then
                __EGL_VENDOR_LIBRARY_FILENAMES=$_liberalis_egl
                export __EGL_VENDOR_LIBRARY_FILENAMES
            fi
            unset _liberalis_egl
        fi
        unset _liberalis_kwin_path
    fi
    unset _liberalis_kwin_gpu
fi
