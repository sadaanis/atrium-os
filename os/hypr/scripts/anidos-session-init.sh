#!/usr/bin/env bash
# Atrium OS session initializer & watchdog

# 0. Wait briefly for a live XWayland socket (preferring one owned by this user),
#    export full GUI environment to systemd --user & D-Bus, and grant local root
#    access to XWayland so pkexec GUI apps (gparted, ventoygui, etc.) open cleanly!
find_live_xdisplay() {
    local my_uid sock owner num fallback=""
    my_uid="$(id -u)"
    if [ -n "${DISPLAY:-}" ]; then
        num="${DISPLAY#:}"
        num="${num%%.*}"
        if [ -n "$num" ] && [[ "$num" =~ ^[0-9]+$ ]] && [ -S "/tmp/.X11-unix/X${num}" ]; then
            owner="$(stat -c %u "/tmp/.X11-unix/X${num}" 2>/dev/null || echo -1)"
            if [ "$owner" = "$my_uid" ]; then
                echo ":$num"
                return 0
            fi
        fi
    fi
    for sock in /tmp/.X11-unix/X*; do
        [ -S "$sock" ] || continue
        num="${sock##*/X}"
        [[ "$num" =~ ^[0-9]+$ ]] || continue
        owner="$(stat -c %u "$sock" 2>/dev/null || echo -1)"
        if [ "$owner" = "$my_uid" ]; then
            echo ":$num"
            return 0
        fi
        [ -z "$fallback" ] && fallback=":$num"
    done
    if [ -n "$fallback" ]; then
        echo "$fallback"
        return 0
    fi
    return 1
}

RESOLVED_DISPLAY=""
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if RESOLVED_DISPLAY="$(find_live_xdisplay)" && [ -n "$RESOLVED_DISPLAY" ]; then
        export DISPLAY="$RESOLVED_DISPLAY"
        break
    fi
    sleep 0.25
done
if [ -n "${DISPLAY:-}" ]; then
    dnum="${DISPLAY#:}"; dnum="${dnum%%.*}"
    [ -S "/tmp/.X11-unix/X${dnum}" ] || unset DISPLAY
fi
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland;xcb}"
dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XAUTHORITY XDG_RUNTIME_DIR HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP QT_QPA_PLATFORM >/dev/null 2>&1 || true
systemctl --user import-environment DISPLAY WAYLAND_DISPLAY XAUTHORITY XDG_RUNTIME_DIR HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP QT_QPA_PLATFORM >/dev/null 2>&1 || true
(
    for _ in 1 2 3 4 5 6; do
        if [ -z "${DISPLAY:-}" ]; then
            d="$(find_live_xdisplay 2>/dev/null || true)"
            [ -n "$d" ] && export DISPLAY="$d"
        fi
        if [ -n "${DISPLAY:-}" ] && command -v xhost >/dev/null 2>&1; then
            xhost +SI:localuser:root >/dev/null 2>&1 && break
        fi
        sleep 0.5
    done
) &

# 0b. Persist Wayland clipboard selections even after the source app closes
if command -v wl-clip-persist >/dev/null 2>&1 && ! pgrep -x wl-clip-persist >/dev/null 2>&1; then
    setsid -f wl-clip-persist --clipboard regular </dev/null >/dev/null 2>&1
fi

# 1. Ensure Bluetooth radio is unblocked and controller powered on
rfkill unblock bluetooth >/dev/null 2>&1
(sleep 0.5 && bluetoothctl power on >/dev/null 2>&1) &

# 2. Restore saved cursor theme & size immediately on login (so reboot never resets cursor!)
CURSOR_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/cursor-state.json"
if [ -r "$CURSOR_STATE" ]; then
    (
        sleep 0.3
        CNAME="$(sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$CURSOR_STATE" | head -n1)"
        CSIZE="$(sed -n 's/.*"size"[[:space:]]*:[[:space:]]*"\?\([0-9]*\)"\?.*/\1/p' "$CURSOR_STATE" | head -n1)"
        [ -n "$CNAME" ] && hyprctl setcursor "$CNAME" "${CSIZE:-24}" >/dev/null 2>&1 || true
    ) &
fi

# 3. Start Quickshell supervisor/watchdog (auto-restarts on any unexpected crash)
WATCHDOG="$HOME/.local/bin/anidos-qs-watchdog"
if [[ -x "$WATCHDOG" ]]; then
    setsid -f "$WATCHDOG" >/dev/null 2>&1 < /dev/null
elif ! pgrep -x "qs" >/dev/null 2>&1 && ! pgrep -x "quickshell" >/dev/null 2>&1; then
    qs -d || quickshell -d || true
fi

# 4. Start wallpaper daemon and immediately fade in saved wallpaper from pure black
if ! pgrep -x "awww-daemon" >/dev/null 2>&1; then
    awww-daemon --no-cache &
fi
(
    WP=""
    STATE_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/state.json"
    LEGACY_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/theme-manager.json"
    for sf in "$STATE_FILE" "$LEGACY_STATE"; do
        [ -r "$sf" ] || continue
        if command -v jq >/dev/null 2>&1; then
            WP="$(jq -r '.currentWallpaper // empty' "$sf" 2>/dev/null || true)"
        else
            WP="$(sed -n 's/.*"currentWallpaper"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$sf" | head -n1)"
        fi
        [ -n "$WP" ] && [ -f "$WP" ] && break
        WP=""
    done
    [ -z "$WP" ] || [ ! -f "$WP" ] && WP="$HOME/.local/share/wallpapers/atrium-main-dark.jpg"
    if [ -f "$WP" ]; then
        for _ in 1 2 3 4 5 6 7 8; do
            awww img "$WP" --transition-type fade --transition-duration 0.35 >/dev/null 2>&1 && break
            sleep 0.15
        done
    fi
) &

# 5. Apply Hyprbars styling reliably when enabled (lightweight grep — zero boot Python!)
HYPRBARS_SCRIPT="$HOME/.config/quickshell/scripts/hyprbars_manager.py"
SETTINGS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/settings.json"
if [[ -f "$HYPRBARS_SCRIPT" && -f "$SETTINGS_FILE" ]] && grep -q '"hyprbarsEnabled":[[:space:]]*true' "$SETTINGS_FILE" 2>/dev/null; then
    PRESET="$(sed -n 's/.*"hyprbarsPreset"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SETTINGS_FILE" | head -n1)"
    HEIGHT="$(sed -n 's/.*"hyprbarsHeight"[[:space:]]*:[[:space:]]*\([0-9]*\).*/\1/p' "$SETTINGS_FILE" | head -n1)"
    (sleep 0.8 && python3 "$HYPRBARS_SCRIPT" apply "${PRESET:-macos}" "${HEIGHT:-26}" true) &
fi
