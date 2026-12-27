#!/usr/bin/env python3
# ╭──────────────────────────────────────────────────────────────────────────╮
# │                                                                          │
# │   H Y P R B A R S   M A N A G E R                                        │
# │   manages window titlebars presets, palette colors and window controls   │
# │                                                                          │
# │   AnidOS                                                                 │
# │                                                                          │
# ╰──────────────────────────────────────────────────────────────────────────╯

import fcntl
import glob
import json
import os
import re
import subprocess
import sys
import time

STATE_DIR = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
QUICKSHELL_STATE = os.path.join(STATE_DIR, "quickshell")
HYPRBARS_LUA = os.path.join(QUICKSHELL_STATE, "hyprbars.lua")
HYPRBARS_STATE = os.path.join(QUICKSHELL_STATE, "hyprbars-state.json")
WINDOW_HELPER = os.path.expanduser("~/.local/bin/anidos-window")

PRESETS = {
    "macos": {
        "font": "Inter",
        "text_size": 11,
        "text_align": "center",
        "buttons_align": "left",
        "btn_padding": 7,
        "bar_padding": 9,
        "icon_on_hover": True,
        "default_color": "rgba(000000ff)",
        "text_color": "rgba(ffffffff)",
        "buttons": [
            {"bg": "rgba(ff5f56ff)", "fg": "rgba(4c0002ff)", "size": 16, "icon": "", "action": f"{WINDOW_HELPER} close"},
            {"bg": "rgba(ffbd2eff)", "fg": "rgba(4c3000ff)", "size": 16, "icon": "", "action": f"{WINDOW_HELPER} minimize"},
            {"bg": "rgba(27c93fff)", "fg": "rgba(004c0cff)", "size": 16, "icon": "", "action": f"{WINDOW_HELPER} maximize"}
        ]
    },
    "nord": {
        "font": "Inter",
        "text_size": 11,
        "text_align": "left",
        "buttons_align": "right",
        "btn_padding": 7,
        "bar_padding": 9,
        "default_color": "rgba(242933ee)",
        "text_color": "rgba(eceff4ff)",
        "buttons": [
            {"bg": "rgba(bf616aff)", "size": 15, "icon": "", "action": f"{WINDOW_HELPER} close"},
            {"bg": "rgba(81a1c1ff)", "size": 15, "icon": "", "action": f"{WINDOW_HELPER} maximize"},
            {"bg": "rgba(88c0d0ff)", "size": 15, "icon": "", "action": f"{WINDOW_HELPER} minimize"}
        ]
    },
    "cyber": {
        "font": "JetBrainsMono Nerd Font",
        "text_size": 11,
        "text_align": "center",
        "buttons_align": "right",
        "btn_padding": 8,
        "bar_padding": 8,
        "default_color": "rgba(141726ee)",
        "text_color": "rgba(00e5ffff)",
        "buttons": [
            {"bg": "rgba(ff007fff)", "size": 15, "icon": "", "action": f"{WINDOW_HELPER} close"},
            {"bg": "rgba(ffea00ff)", "size": 15, "icon": "", "action": f"{WINDOW_HELPER} maximize"},
            {"bg": "rgba(00e5ffff)", "size": 15, "icon": "", "action": f"{WINDOW_HELPER} minimize"}
        ]
    },
    "compact": {
        "font": "Inter",
        "text_size": 10,
        "text_align": "left",
        "buttons_align": "right",
        "btn_padding": 6,
        "bar_padding": 6,
        "default_color": "rgba(202024ee)",
        "text_color": "rgba(e0e0e0ff)",
        "buttons": [
            {"bg": "rgba(ff5555ff)", "size": 14, "icon": "", "action": f"{WINDOW_HELPER} close"},
            {"bg": "rgba(888888ff)", "size": 14, "icon": "", "action": f"{WINDOW_HELPER} maximize"},
            {"bg": "rgba(bbbbbbff)", "size": 14, "icon": "", "action": f"{WINDOW_HELPER} minimize"}
        ]
    },
    "windows": {
        "font": "Segoe UI, Inter",
        "text_size": 11,
        "text_align": "left",
        "buttons_align": "right",
        "btn_padding": 10,
        "bar_padding": 10,
        "icon_on_hover": False,
        "default_color": "rgba(f4f5f7ff)",
        "text_color": "rgba(141418ff)",
        "buttons": [
            {"bg": "rgba(00000000)", "fg": "rgba(18181bff)", "size": 18, "icon": "✕", "action": f"{WINDOW_HELPER} close"},
            {"bg": "rgba(00000000)", "fg": "rgba(18181bff)", "size": 18, "icon": "□", "action": f"{WINDOW_HELPER} maximize"},
            {"bg": "rgba(00000000)", "fg": "rgba(18181bff)", "size": 18, "icon": "─", "action": f"{WINDOW_HELPER} minimize"}
        ]
    },
    "anidos": {
        "font": "Inter",
        "text_size": 11,
        "text_align": "center",
        "buttons_align": "right",
        "btn_padding": 10,
        "bar_padding": 10,
        "icon_on_hover": False,
        "default_color": "rgba(000000ff)",
        "text_color": "rgba(ffffffff)",
        "buttons": [
            {"bg": "rgba(00000000)", "fg": "rgba(f4f4f6ff)", "size": 18, "icon": "✕", "action": f"{WINDOW_HELPER} close"},
            {"bg": "rgba(00000000)", "fg": "rgba(f4f4f6ff)", "size": 18, "icon": "□", "action": f"{WINDOW_HELPER} maximize"},
            {"bg": "rgba(00000000)", "fg": "rgba(f4f4f6ff)", "size": 18, "icon": "─", "action": f"{WINDOW_HELPER} minimize"}
        ]
    }
}

def hex_to_rgba(hex_code, alpha="ee"):
    if not hex_code:
        return "rgba(1a1b26ee)"
    c = str(hex_code).strip().lstrip("#")
    if len(c) == 3:
        c = "".join([x * 2 for x in c])
    if len(c) == 6:
        return f"rgba({c}{alpha})"
    if len(c) == 8:
        return f"rgba({c})"
    return "rgba(1a1b26ee)"

def find_hyprbars_so():
    import getpass
    user = os.environ.get("USER") or getpass.getuser()
    candidates = [
        f"/var/cache/hyprpm/{user}/hyprland-plugins/hyprbars.so",
        os.path.expanduser("~/.local/share/hyprpm/hyprland-plugins/hyprbars.so")
    ]
    for p in candidates:
        if os.path.isfile(p):
            return p
    globs = glob.glob("/var/cache/hyprpm/*/hyprland-plugins/hyprbars.so")
    if globs:
        return globs[0]
    return None

def plugin_is_loaded():
    try:
        res = subprocess.run(
            ["hyprctl", "getoption", "plugin:hyprbars:bar_height", "-j"],
            capture_output=True, text=True, timeout=5
        )
        data = json.loads(res.stdout)
        return isinstance(data, dict) and bool(data.get("set", False)), isinstance(data, dict)
    except Exception:
        return False, False


def is_light_rgba(rgba_str):
    m = re.match(r"rgba\(([0-9a-fA-F]{6})([0-9a-fA-F]{2})?\)", str(rgba_str or "").strip())
    if not m:
        return False
    h = m.group(1)
    r, g, b = int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) > 0.48


def read_applied_state():
    try:
        with open(HYPRBARS_STATE, encoding="utf-8") as f:
            data = json.load(f)
            return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def write_applied_state(preset_name, white_icons, excluded_classes=None, height=26):
    os.makedirs(QUICKSHELL_STATE, exist_ok=True)
    with open(HYPRBARS_STATE, "w", encoding="utf-8") as f:
        json.dump({
            "preset": preset_name,
            "white_icons": bool(white_icons),
            "height": int(height),
            "excluded_classes": list(excluded_classes or []),
        }, f)


def reload_plugin():
    so = find_hyprbars_so()
    if not so:
        return False
    # Unload and reload to cleanly reset the internal g_vButtons vector in hyprbars.so
    subprocess.run(["hyprctl", "plugin", "unload", so], capture_output=True, timeout=5)
    res = subprocess.run(["hyprctl", "plugin", "load", so], capture_output=True, timeout=5)
    time.sleep(0.05)
    return res.returncode == 0

BUILTIN_EXCLUDED_CLASSES = (
    "com.gabm.satty",
    "ONLYOFFICE",
    "Waydroid",
    r"waydroid\..*",
    "zapzap",
    "com.rtosta.zapzap",
    "dev.rtosta.zapzap",
    "gamescope",
    "steam_app_.*",
    r".*\.exe",
)


def _format_class_regex(pattern):
    pat = str(pattern or "").strip()
    if not pat:
        return ""
    # Treat plain app names/IDs as exact matches; keep explicit regexes intact.
    if any(ch in pat for ch in ("^", "$", "*", "+", "?", "[", "(", "|", "\\")):
        return pat
    return "^(" + re.escape(pat) + ")$"


def generate_lua_config(enabled=True, preset_name="macos", height=26, bar_color=None, text_color=None, add_buttons=True, bar_blur=False, excluded_classes=None):
    preset = PRESETS.get(preset_name, PRESETS["macos"])
    color = bar_color or preset["default_color"]
    txt_col = text_color or preset["text_color"]
    white_icons = not is_light_rgba(color)

    icon_on_hover = bool(preset.get("icon_on_hover", False))

    merged_excluded = []
    seen = set()
    for raw in list(excluded_classes or []) + list(BUILTIN_EXCLUDED_CLASSES):
        item = str(raw or "").strip()
        if item and item not in seen:
            seen.add(item)
            merged_excluded.append(item)

    lines = [
        "-- Generated by AnidOS hyprbars_manager.py",
        "if hl.plugin.hyprbars ~= nil then",
        "    hl.config({",
        "        plugin = {",
        "            hyprbars = {",
        f"                enabled = {str(enabled).lower()},",
        f"                bar_height = {int(height)},",
        f'                bar_color = "{color}",',
        f'                ["col.text"] = "{txt_col}",',
        f"                bar_blur = {str(bool(bar_blur)).lower()},",
        f'                bar_text_font = "{preset["font"]}",',
        f"                bar_text_size = {int(preset['text_size'])},",
        f'                bar_text_align = "{preset["text_align"]}",',
        f'                bar_buttons_alignment = "{preset["buttons_align"]}",',
        f"                bar_button_padding = {int(preset['btn_padding'])},",
        f"                bar_padding = {int(preset['bar_padding'])},",
        f"                icon_on_hover = {str(icon_on_hover).lower()},",
        "                bar_part_of_window = true,",
        "                bar_precedence_over_border = true,",
        "            }",
        "        }",
        "    })",
    ]

    if enabled and add_buttons:
        # Scale proportionally to bar height: filled dots keep balanced top/bottom margin (~62% height),
        # while borderless glyph buttons (✕ □ ─) can sit taller (~70% height) cleanly.
        h_int = int(height)
        for btn in preset["buttons"]:
            is_glyph = (btn["bg"] == "rgba(00000000)" and bool(btn.get("icon")))
            if is_glyph:
                fg = "rgba(ffffffff)" if white_icons else "rgba(18181bff)"
                max_sz = max(12, h_int - 4)
                scaled = round(int(btn["size"]) * (h_int / 26.0))
                btn_size = max(12, min(max_sz, scaled))
            else:
                fg = btn.get("fg", "rgba(ffffffff)")
                max_sz = max(10, h_int - 6)
                scaled = round(int(btn["size"]) * (h_int / 26.0))
                btn_size = max(10, min(max_sz, scaled))
            lines.append(
                f'    pcall(hl.plugin.hyprbars.add_button, {{ bg_color = "{btn["bg"]}", fg_color = "{fg}", size = {btn_size}, icon = "{btn["icon"]}", action = "{btn["action"]}" }})'
            )

    for idx, cls_pat in enumerate(merged_excluded):
        rx = _format_class_regex(cls_pat).replace("\\", "\\\\").replace('"', '\\"')
        if rx:
            lines.append(
                f'    pcall(hl.window_rule, {{ name = "hyprbars-exclude-{idx}", match = {{ class = "{rx}" }}, ["hyprbars:no_bar"] = true }})'
            )

    lines.append("end\n")
    return "\n".join(lines), white_icons

def write_and_eval(lua_code):
    os.makedirs(QUICKSHELL_STATE, exist_ok=True)
    with open(HYPRBARS_LUA, "w", encoding="utf-8") as f:
        f.write(lua_code)
    try:
        subprocess.run(["hyprctl", "eval", f'dofile("{HYPRBARS_LUA}")'], capture_output=True, timeout=5)
    except Exception as e:
        print(f"Error evaluating hyprbars lua: {e}", file=sys.stderr)

def main():
    args = sys.argv[1:]
    if not args:
        print("Usage: hyprbars_manager.py <apply|set-color|enable|disable> ...")
        sys.exit(1)

    os.makedirs(QUICKSHELL_STATE, exist_ok=True)
    lock_path = os.path.join(QUICKSHELL_STATE, "hyprbars.lock")
    with open(lock_path, "w", encoding="utf-8") as lock_f:
        fcntl.flock(lock_f.fileno(), fcntl.LOCK_EX)
        _run_command(args)


def _run_command(args):
    cmd = args[0]
    if cmd == "apply":
        # args: preset, height, match_palette(bool), bar_color_hex, text_color_hex, excluded_apps_csv, translucent(bool)
        preset = args[1] if len(args) > 1 else "macos"
        height = int(args[2]) if len(args) > 2 else 26
        match_palette = args[3].lower() in ("true", "1", "yes") if len(args) > 3 else True
        bar_hex = args[4] if len(args) > 4 else ""
        text_hex = args[5] if len(args) > 5 else ""
        excluded_csv = args[6] if len(args) > 6 else "com.gabm.satty,ONLYOFFICE,zapzap"
        translucent = args[7].lower() in ("true", "1", "yes") if len(args) > 7 else False
        alpha_override = args[8].strip().lower() if len(args) > 8 and args[8].strip() else ""

        excluded_list = [x.strip() for x in excluded_csv.split(",") if x.strip()]

        preset_data = PRESETS.get(preset, PRESETS["macos"])
        opaque_presets = ("macos", "anidos", "windows")
        if alpha_override and re.match(r"^[0-9a-f]{2}$", alpha_override):
            alpha = alpha_override
        elif translucent:
            alpha = "b8"
        else:
            alpha = "ff" if preset in opaque_presets else "ee"
        if match_palette and bar_hex:
            color = hex_to_rgba(bar_hex, alpha=alpha)
            txt_col = hex_to_rgba(text_hex, alpha="ff") if text_hex else preset_data["text_color"]
        else:
            base_def = preset_data["default_color"]
            if translucent and base_def.startswith("rgba(") and len(base_def) == 14:
                color = base_def[:-3] + "b8)"
            else:
                color = base_def
            txt_col = preset_data["text_color"]

        prev_state = read_applied_state()
        is_set, is_loaded = plugin_is_loaded()
        want_white = not is_light_rgba(color)
        need_reload = (
            (not is_loaded)
            or (not is_set)
            or (prev_state.get("preset") != preset)
            or (prev_state.get("white_icons") != want_white)
            or (prev_state.get("height") != int(height))
        )
        if need_reload:
            # Reset button list cleanly when loading, switching preset, resizing bar, or flipping icon ink
            reload_plugin()

        lua_code, white_icons = generate_lua_config(
            enabled=True,
            preset_name=preset,
            height=height,
            bar_color=color,
            text_color=txt_col,
            add_buttons=need_reload,
            bar_blur=translucent,
            excluded_classes=excluded_list,
        )
        write_and_eval(lua_code)
        write_applied_state(preset, white_icons, excluded_list, height=height)
        print(json.dumps({"ok": True, "preset": preset, "height": height, "color": color, "text_color": txt_col, "translucent": translucent, "white_icons": white_icons, "reloaded": need_reload, "excluded": excluded_list}))

    elif cmd == "set-color":
        # args: bar_color_hex, text_color_hex, translucent(bool), [preset], [height]
        bar_hex = args[1] if len(args) > 1 else "#181825"
        text_hex = args[2] if len(args) > 2 else "#ffffff"
        translucent = args[3].lower() in ("true", "1", "yes") if len(args) > 3 else False
        prev_state = read_applied_state()
        preset = args[4] if len(args) > 4 else (prev_state.get("preset") or "macos")
        height = int(args[5]) if len(args) > 5 else 26
        alpha_override = args[6].strip().lower() if len(args) > 6 and args[6].strip() else ""
        excluded_list = prev_state.get("excluded_classes") or ["com.gabm.satty", "ONLYOFFICE", "zapzap", "com.rtosta.zapzap", "dev.rtosta.zapzap"]
        if alpha_override and re.match(r"^[0-9a-f]{2}$", alpha_override):
            alpha = alpha_override
        else:
            alpha = "b8" if translucent else "ff"
        color = hex_to_rgba(bar_hex, alpha=alpha)
        txt_col = hex_to_rgba(text_hex, alpha="ff")
        want_white = not is_light_rgba(color)
        is_set, is_loaded = plugin_is_loaded()
        if (not is_loaded) or (not is_set) or (prev_state.get("white_icons") != want_white) or (prev_state.get("height") != int(height)):
            reload_plugin()
            lua_code, white_icons = generate_lua_config(
                enabled=True,
                preset_name=preset,
                height=height,
                bar_color=color,
                text_color=txt_col,
                add_buttons=True,
                bar_blur=translucent,
                excluded_classes=excluded_list,
            )
            write_and_eval(lua_code)
            write_applied_state(preset, white_icons, excluded_list, height=height)
        else:
            blur_lua = "true" if translucent else "false"
            eval_chunk = f'if hl.plugin.hyprbars ~= nil then hl.config({{ plugin = {{ hyprbars = {{ bar_color = "{color}", ["col.text"] = "{txt_col}", bar_blur = {blur_lua} }} }} }}) end'
            subprocess.run(["hyprctl", "eval", eval_chunk], capture_output=True, timeout=5)
        print(json.dumps({"ok": True, "color": color, "text_color": txt_col, "white_icons": want_white}))

    elif cmd == "disable":
        eval_chunk = 'if hl.plugin.hyprbars ~= nil then hl.config({ plugin = { hyprbars = { enabled = false } } }) end'
        subprocess.run(["hyprctl", "eval", eval_chunk], capture_output=True, timeout=5)
        print(json.dumps({"ok": True, "enabled": False}))

    elif cmd == "enable":
        is_set, is_loaded = plugin_is_loaded()
        if not is_loaded or not is_set:
            reload_plugin()
        lua_code, white_icons = generate_lua_config(enabled=True, preset_name="macos", height=26, add_buttons=(not is_loaded or not is_set))
        write_and_eval(lua_code)
        write_applied_state("macos", white_icons)
        print(json.dumps({"ok": True, "enabled": True}))

if __name__ == "__main__":
    main()
