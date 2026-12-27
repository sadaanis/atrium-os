#!/usr/bin/env python3

# ╭──────────────────────────────────────────────────────────────────────────╮
# │                                                                          │
# │   C O M P O S I T O R                                                    │
# │   live hyprland options, read and set                                    │
# │                                                                          │
# │   github.com/andreumassanet/impasto                                      │
# │                                                                          │
# ╰──────────────────────────────────────────────────────────────────────────╯

"""Read and set Hyprland options, and restore them after a reload.

`hyprctl getoption` answers in a different shape per option (int, float, bool,
string, or a CSS-style four-value string for gaps); they are normalised here.

The Lua config is never written. The shell keeps its values in its own
settings and re-applies them with `apply` at login and after every reload,
since a reload re-reads the config; `hypr/look.lua` holds the defaults.

`hyprctl keyword` does not work with a Lua config (it prints an error and
exits 0), so options are set with `hyprctl eval`, turning an option path into
the nested table the config would contain:

    general:snap:enabled  ->  hl.config({ general = { snap = { enabled = ... } } })

Success is the literal "ok" on stdout, not the exit status.
"""

import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

# The options the settings window exposes, and how to read each answer.
OPTIONS = [
    ("general:gaps_in", "gaps"),
    ("general:gaps_out", "gaps"),
    ("general:border_size", "int"),
    ("general:col.active_border", "str"),
    # dwindle, master or scrolling, for every workspace.
    ("general:layout", "str"),
    ("decoration:rounding", "int"),
    ("decoration:active_opacity", "float"),
    ("decoration:inactive_opacity", "float"),
    ("decoration:blur:enabled", "bool"),
    ("decoration:blur:size", "int"),
    ("decoration:blur:passes", "int"),
    ("decoration:blur:vibrancy", "float"),
    ("decoration:shadow:range", "int"),
    ("input:kb_layout", "str"),
    # The layout-switch key; without one a second layout is unreachable.
    ("input:kb_options", "str"),
    ("input:repeat_rate", "int"),
    ("input:sensitivity", "float"),
    ("input:accel_profile", "str"),
    ("input:touchpad:natural_scroll", "bool"),
    ("input:touchpad:scroll_factor", "float"),
    ("input:touchpad:tap-to-click", "bool"),
    ("input:touchpad:disable_while_typing", "bool"),
]

# The xkb layout list. evdev is what Hyprland uses; base is its older name.
XKB_RULES = (
    "/usr/share/X11/xkb/rules/evdev.lst",
    "/usr/share/X11/xkb/rules/base.lst",
)

# Values are pasted into a Lua chunk, so they are validated first: numbers and
# booleans go unquoted; strings (layouts, and xkb options such as
# `grp:alt_shift_toggle`) are limited to characters that cannot end the string.
NUMBER = re.compile(r"0x[0-9a-fA-F]{6,8}|-?\d+(\.\d+)?|true|false")
STRING = re.compile(r"[A-Za-z0-9_,:+.#-]*")


def lua_chunk(option, literal):
    """`decoration:blur:size` and `4` into `{ decoration = { blur = { size = 4 } } }`."""
    keys = [key for part in option.split(":") for key in part.split(".")]
    body = literal
    for key in reversed(keys):
        if "-" in key:
            body = '{ ["%s"] = %s }' % (key, body)
        else:
            body = "{ %s = %s }" % (key, body)
    return body


def hyprctl(*arguments):
    if not shutil.which("hyprctl"):
        return None
    try:
        result = subprocess.run(
            ["hyprctl", *arguments], capture_output=True, text=True, timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    return result if result.returncode == 0 else None


def literal_for(option, value):
    """The Lua literal for a value, or None if it fails validation.

    This is the only check between the settings window and `hyprctl eval`.
    """
    kinds = dict(OPTIONS)
    if option not in kinds:
        return None
    text = str(value)
    if kinds[option] == "str":
        return f'"{text}"' if STRING.fullmatch(text) else None
    return text if NUMBER.fullmatch(text) else None


def get(option, kind):
    result = hyprctl("getoption", option, "-j")
    if result is None:
        return None
    try:
        payload = json.loads(result.stdout)
    except ValueError:
        return None

    if kind == "gaps":
        # Gaps answer as a CSS-style "3 3 3 3"; the first value is the one the
        # panel edits, and setting one sets all four.
        css = payload.get("css") or ""
        first = css.split()[0] if css.split() else None
        return int(first) if first and first.lstrip("-").isdigit() else payload.get("int")
    if kind == "int":
        return payload.get("int")
    if kind == "bool":
        # Answered as a JSON bool, not an int.
        value = payload.get("bool")
        return int(value) if isinstance(value, bool) else None
    if kind == "float":
        value = payload.get("float")
        return round(value, 3) if isinstance(value, (int, float)) else None
    return payload.get("str")


def layouts():
    """Every keyboard layout xkb knows, as {id, label}, from the rules list."""
    for path in XKB_RULES:
        try:
            with open(path, encoding="utf-8", errors="replace") as handle:
                lines = handle.read().splitlines()
        except OSError:
            continue

        found = []
        inside = False
        for line in lines:
            # The file is sections introduced by "! <name>"; everything until
            # the next "!" belongs to the one before it.
            if line.startswith("!"):
                inside = line.strip() == "! layout"
                continue
            if not inside or not line.strip():
                continue
            parts = line.strip().split(None, 1)
            if len(parts) == 2:
                found.append({"id": parts[0], "label": parts[1]})
        if found:
            return found
    return []


# ── THE CURSOR ──────────────────────────────────────────────────────────────
#
# One vector cursor, recoloured. `./setup cursors` fetches Bibata's SVGs into
# the state directory; this paints every shape's body in one colour, compiles
# it with `hyprcursor-util`, installs it and sets it. The outline stays white,
# or turns black when the colour is light. The busy spinner's four colours are
# not in the body set, so they survive.
#
# Each build gets a new name (`impasto-cursor-<n>`): hypr-dynamic-cursors
# caches the magnified cursor by theme name, so rebuilding under the same name
# leaves the shake cursor in the old colour. `impasto-cursor` itself is the
# seed `env.lua` names for the moment before the shell is up.
#
# Builds are serialised by a lock in the runtime directory, shared by every
# shell this user runs: Hyprland parses the theme inside `setcursor`, and a
# manifest removed or rewritten mid-parse crashes hyprcursor's parser and the
# compositor with it. The next serial is also derived from the icons
# directory, so two state directories cannot collide, and clean-up keeps the
# previous build, which a nested session may still be using.

STATE_DIR = (os.environ.get("XDG_STATE_HOME")
             or os.path.join(os.path.expanduser("~"), ".local", "state"))
CURSOR_SRC = os.path.join(STATE_DIR, "quickshell", "cursor-src")
CURSOR_ICONS = os.path.join(os.path.expanduser("~"), ".local", "share", "icons")
CURSOR_BASE = "impasto-cursor"
CURSOR_SERIAL = os.path.join(STATE_DIR, "quickshell", "cursor-serial")
CURSOR_STATE = os.path.join(STATE_DIR, "quickshell", "cursor-state.json")
CURSOR_LOCK = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir(),
                           "impasto-cursor.lock")
CURSOR_KEEP = 2

# Bibata's body colours (black, and the orange of the arrows) and its white
# outline. The spinner's colours are deliberately absent.
CURSOR_BODY = ("#000000", "#ff8300")
CURSOR_OUTLINE = "#ffffff"


def accent_from_state():
    """The palette accent the shell last wrote to disk, for `./setup cursors`.

    The shell itself resolves "palette" and passes a `#rrggbb`.
    """
    path = os.path.join(STATE_DIR, "quickshell", "dynamic-colors.json")
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle).get("accent") or "#2e509e"
    except (OSError, ValueError):
        return "#2e509e"


def plugin_available(option):
    """Whether the plugin owning an option is loaded, so its toggle can dim.

    A loaded plugin's option answers `getoption` with a JSON object; otherwise
    hyprctl prints "no such option", which is not JSON.
    """
    if not option.startswith("plugin:"):
        return False
    result = hyprctl("getoption", option, "-j")
    if result is None:
        return False
    try:
        return isinstance(json.loads(result.stdout), dict)
    except ValueError:
        return False


def is_light(hexcolour):
    r, g, b = (int(hexcolour[i:i + 2], 16) for i in (1, 3, 5))
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 > 0.6


def recolour_svg(text, body, outline):
    # Through placeholders: replacing directly, a white body would be turned
    # black along with the outline when the outline flips.
    text = re.sub(re.escape(CURSOR_OUTLINE), "__OUTLINE__", text, flags=re.IGNORECASE)
    for source in CURSOR_BODY:
        text = re.sub(re.escape(source), "__BODY__", text, flags=re.IGNORECASE)
    return text.replace("__BODY__", body).replace("__OUTLINE__", outline)


def cursor_builds():
    """The serial builds on disk, newest first, as (serial, name)."""
    found = []
    try:
        for entry in os.listdir(CURSOR_ICONS):
            number = entry[len(CURSOR_BASE) + 1:]
            if entry.startswith(CURSOR_BASE + "-") and number.isdigit():
                found.append((int(number), entry))
    except OSError:
        pass
    return sorted(found, reverse=True)


def next_cursor_name():
    """The next never-before-used theme name, so the plugin reloads (see above)."""
    serial = 0
    try:
        with open(CURSOR_SERIAL, encoding="utf-8") as handle:
            serial = int(handle.read().strip() or "0")
    except (OSError, ValueError):
        serial = 0
    builds = cursor_builds()
    serial = max(serial, builds[0][0] if builds else 0) + 1
    try:
        os.makedirs(os.path.dirname(CURSOR_SERIAL), exist_ok=True)
        with open(CURSOR_SERIAL, "w", encoding="utf-8") as handle:
            handle.write(str(serial))
    except OSError:
        pass
    return "%s-%d" % (CURSOR_BASE, serial)


def build_cursor(hexcolour, size, seed=False):
    """Paint the base SVGs one colour, compile them, install and set them.

    `seed` builds the stable `impasto-cursor` env.lua names, for
    `./setup cursors`; otherwise each build takes the next serial name so the
    plugin reloads.
    """
    if not re.fullmatch(r"#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})", hexcolour):
        sys.stderr.write("cursor takes a #rrggbb colour, got %r\n" % hexcolour)
        return 1
    # QML may pass Qt's #aarrggbb; the last six digits are the colour.
    hexcolour = "#" + hexcolour[-6:]
    if not shutil.which("hyprcursor-util"):
        sys.stderr.write("hyprcursor-util is not installed (package: hyprcursor)\n")
        return 1
    if not os.path.isfile(os.path.join(CURSOR_SRC, "manifest.hl")):
        sys.stderr.write("no cursor source at %s - run `./setup cursors`\n"
                         % CURSOR_SRC)
        return 1

    try:
        os.makedirs(os.path.dirname(CURSOR_LOCK), exist_ok=True)
        lock = open(CURSOR_LOCK, "w")
    except OSError as error:
        sys.stderr.write("cannot open the cursor lock: %s\n" % error)
        return 1
    with lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        return install_cursor(hexcolour, size, seed)


def install_cursor(hexcolour, size, seed):
    """`build_cursor`'s work, run with the lock held."""
    if not seed:
        try:
            with open(CURSOR_STATE, encoding="utf-8") as handle:
                prev = json.load(handle)
        except (OSError, ValueError):
            prev = {}
        prev_name = prev.get("name") or ""
        if (prev.get("color") == hexcolour and str(prev.get("size")) == str(size)
                and prev_name and os.path.isdir(os.path.join(CURSOR_ICONS, prev_name))):
            # CRITICAL: Always assert setcursor on Hyprland even on cache hit so
            # rebooting never falls back to the stale seed theme in env.lua!
            hyprctl("setcursor", prev_name, str(size))
            _sync_cursor_toolkits(prev_name, str(size))
            return 0

    name = CURSOR_BASE if seed else next_cursor_name()
    dest = os.path.join(CURSOR_ICONS, name)
    outline = "#000000" if is_light(hexcolour) else CURSOR_OUTLINE
    with tempfile.TemporaryDirectory() as work:
        src = os.path.join(work, "src")
        shutil.copytree(CURSOR_SRC, src)

        # The theme's name is the directory's, so `setcursor` resolves it.
        manifest = os.path.join(src, "manifest.hl")
        with open(manifest, encoding="utf-8") as handle:
            named = re.sub(r"(?m)^name\s*=.*$", "name = " + name, handle.read())
        with open(manifest, "w", encoding="utf-8") as handle:
            handle.write(named)

        for base, _, files in os.walk(src):
            for svg_name in files:
                if not svg_name.endswith(".svg"):
                    continue
                path = os.path.join(base, svg_name)
                with open(path, encoding="utf-8") as handle:
                    svg = handle.read()
                with open(path, "w", encoding="utf-8") as handle:
                    handle.write(recolour_svg(svg, hexcolour, outline))

        out = os.path.join(work, "out")
        os.makedirs(out, exist_ok=True)
        built = subprocess.run(
            ["hyprcursor-util", "--create", src, "--output", out],
            capture_output=True, text=True)
        theme = os.path.join(out, "theme_" + name)
        if built.returncode != 0 or not os.path.isdir(theme):
            sys.stderr.write("hyprcursor-util failed:\n" + (built.stderr or ""))
            return 1
        os.makedirs(CURSOR_ICONS, exist_ok=True)
        if os.path.isdir(dest):
            shutil.rmtree(dest)
        shutil.move(theme, dest)

    # Best effort: with no session there is nothing to set, but the theme is
    # built either way.
    hyprctl("setcursor", name, str(size))
    _sync_cursor_toolkits(name, str(size))

    if not seed:
        try:
            os.makedirs(os.path.dirname(CURSOR_STATE), exist_ok=True)
            with open(CURSOR_STATE, "w", encoding="utf-8") as handle:
                json.dump({"color": hexcolour, "size": str(size), "name": name}, handle)
        except OSError:
            pass

    # Drop the older serial builds, keeping the seed, the one just set and
    # the one before it.
    if not seed:
        for _, entry in cursor_builds()[CURSOR_KEEP:]:
            if entry != name:
                shutil.rmtree(os.path.join(CURSOR_ICONS, entry), ignore_errors=True)
    return 0


def _sync_cursor_toolkits(theme_name, size_str):
    """Persist cursor theme/size atomically to canonical atrium-cursor, GTK3, GTK4, ~/.icons/default, and gsettings."""
    # 1. Atomically mirror active hyprcursor build into canonical `atrium-cursor` directory
    #    (using temp-dir + symlink/replace so libhyprcursor never reads a half-written tree).
    src_dir = os.path.join(CURSOR_ICONS, theme_name)
    canon_dir = os.path.join(CURSOR_ICONS, "atrium-cursor")
    if os.path.isdir(src_dir) and src_dir != canon_dir:
        try:
            tmp_dir = os.path.join(CURSOR_ICONS, f".atrium-cursor-staging-{os.getpid()}")
            if os.path.exists(tmp_dir):
                shutil.rmtree(tmp_dir, ignore_errors=True)
            shutil.copytree(src_dir, tmp_dir)
            mpath = os.path.join(tmp_dir, "manifest.hl")
            if os.path.isfile(mpath):
                with open(mpath, encoding="utf-8") as mf:
                    mtxt = re.sub(r"(?m)^name\s*=.*$", "name = atrium-cursor", mf.read())
                with open(mpath, "w", encoding="utf-8") as mf:
                    mf.write(mtxt)
            old_dir = os.path.join(CURSOR_ICONS, f".atrium-cursor-old-{os.getpid()}")
            if os.path.lexists(canon_dir):
                os.replace(canon_dir, old_dir)
            os.replace(tmp_dir, canon_dir)
            if os.path.exists(old_dir):
                shutil.rmtree(old_dir, ignore_errors=True)
        except OSError:
            pass

    # 2. Update ~/.icons/default/index.theme so XWayland/Qt/XCursor apps inherit cleanly
    try:
        def_dir = os.path.expanduser("~/.icons/default")
        os.makedirs(def_dir, exist_ok=True)
        with open(os.path.join(def_dir, "index.theme"), "w", encoding="utf-8") as f:
            f.write("[Icon Theme]\nName=Default\nComment=Atrium OS Cursor Theme\nInherits=atrium-cursor,Bibata-Modern-Classic\n")
    except OSError:
        pass

    # 3. Sync gsettings (GTK4/libadwaita live apps)
    for key, val in (("cursor-size", str(size_str)), ("cursor-theme", "atrium-cursor")):
        try:
            subprocess.run(
                ["gsettings", "set", "org.gnome.desktop.interface", key, val],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
        except Exception:
            pass

    # 4. Sync GTK-3.0 and GTK-4.0 settings.ini
    for ini_path in (
        os.path.expanduser("~/.config/gtk-3.0/settings.ini"),
        os.path.expanduser("~/.config/gtk-4.0/settings.ini"),
    ):
        try:
            os.makedirs(os.path.dirname(ini_path), exist_ok=True)
            lines = []
            if os.path.isfile(ini_path):
                with open(ini_path, encoding="utf-8", errors="ignore") as f:
                    lines = f.read().splitlines()
            if not any(l.strip() == "[Settings]" for l in lines):
                lines.insert(0, "[Settings]")
            def _upsert(lst, key, val):
                for idx, ln in enumerate(lst):
                    if ln.strip().startswith(key + "="):
                        lst[idx] = f"{key}={val}"
                        return
                lst.append(f"{key}={val}")
            _upsert(lines, "gtk-cursor-theme-name", "atrium-cursor")
            _upsert(lines, "gtk-cursor-theme-size", str(size_str))
            with open(ini_path, "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
        except OSError:
            pass


def _pick_xcursor_fallback(hexcolour):
    """Pick the closest installed system Bibata XCursor theme for SDDM/Weston."""
    h = (hexcolour or "#000000").lstrip("#")
    try:
        r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    except Exception:
        r, g, b = 0, 0, 0
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    if lum > 170:
        return "Bibata-Modern-Ice"
    if r > 150 and g > 70 and b < 90:
        return "Bibata-Modern-Amber"
    return "Bibata-Modern-Classic"


def _write_xcursor_file(path, images):
    """Write a standard XCursor binary file (magic 'Xcur') from [(size, hotx, hoty, rgba_bytes)]."""
    import struct
    # Header: magic(4) + header_size(4) + version(4) + ntoc(4) = 16
    ntoc = len(images)
    header_size = 16
    toc_size = ntoc * 12
    pos = header_size + toc_size
    toc = bytearray()
    chunks = bytearray()
    for size, hotx, hoty, rgba in images:
        # Image chunk type = 0xfffd0002, subtype = nominal size
        toc += struct.pack("<III", 0xfffd0002, size, pos)
        # Convert straight RGBA -> premultiplied BGRA (XCursor ARGB32 little-endian)
        out_px = bytearray(len(rgba))
        for i in range(0, len(rgba), 4):
            r, g, b, a = rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]
            if a == 255:
                out_px[i], out_px[i + 1], out_px[i + 2], out_px[i + 3] = b, g, r, a
            elif a == 0:
                pass
            else:
                out_px[i] = (b * a + 127) // 255
                out_px[i + 1] = (g * a + 127) // 255
                out_px[i + 2] = (r * a + 127) // 255
                out_px[i + 3] = a
        # Image chunk header: header(36), type, subtype, version(1), w, h, xhot, yhot, delay
        chunk_hdr = struct.pack("<IIIIIIIII", 36, 0xfffd0002, size, 1, size, size, hotx, hoty, 50)
        chunks += chunk_hdr + out_px
        pos += len(chunk_hdr) + len(out_px)
    hdr = struct.pack("<4sIII", b"Xcur", header_size, 0x00010000, ntoc)
    with open(path, "wb") as f:
        f.write(hdr)
        f.write(toc)
        f.write(chunks)


def _export_xcursor_theme(dest_dir, hexcolour, size_int):
    """Build a lightweight XCursor companion theme from CURSOR_SRC SVGs via rsvg-convert + Pillow."""
    if not shutil.which("rsvg-convert"):
        return False
    try:
        from PIL import Image
        import io
    except Exception:
        return False
    hc_dir = os.path.join(CURSOR_SRC, "hyprcursors")
    if not os.path.isdir(hc_dir):
        return False
    cursors_out = os.path.join(dest_dir, "cursors")
    os.makedirs(cursors_out, exist_ok=True)
    outline = "#000000" if (hexcolour or "#000000").lower() in ("#ffffff", "#fff") else "#ffffff"
    aliases = {
        "left_ptr": ["default", "arrow", "top_left_arrow"],
        "xterm": ["text", "ibeam"],
        "hand2": ["pointer", "hand", "pointing_hand"],
        "grab": ["openhand"],
        "grabbing": ["closedhand", "dnd-move"],
        "crosshair": ["cross", "plus", "tcross"],
        "fleur": ["move", "all-scroll"],
        "watch": ["wait"],
        "left_ptr_watch": ["progress", "half-busy"],
        "crossed_circle": ["not-allowed", "no-drop", "forbidden"],
        "sb_h_double_arrow": ["ew-resize", "h_double_arrow", "col-resize"],
        "sb_v_double_arrow": ["ns-resize", "v_double_arrow", "row-resize"],
    }
    written = 0
    render_sizes = sorted({24, 32, max(16, min(64, int(size_int)))})
    for shape in os.listdir(hc_dir):
        sdir = os.path.join(hc_dir, shape)
        if not os.path.isdir(sdir):
            continue
        meta_path = os.path.join(sdir, "meta.hl")
        if not os.path.isfile(meta_path):
            continue
        try:
            with open(meta_path, encoding="utf-8", errors="ignore") as mf:
                mtxt = mf.read()
        except OSError:
            continue
        svg_name = None
        hot_x, hot_y = 0.0, 0.0
        for line in mtxt.splitlines():
            line = line.strip()
            if line.startswith("define_size"):
                parts = line.split("=", 1)[-1].split(",")
                if len(parts) >= 2:
                    svg_name = parts[1].strip()
            elif line.startswith("hotspot_x"):
                try:
                    hot_x = float(line.split("=", 1)[-1].strip())
                except ValueError:
                    pass
            elif line.startswith("hotspot_y"):
                try:
                    hot_y = float(line.split("=", 1)[-1].strip())
                except ValueError:
                    pass
        if not svg_name or not svg_name.endswith(".svg"):
            continue
        svg_path = os.path.join(sdir, svg_name)
        if not os.path.isfile(svg_path):
            continue
        try:
            with open(svg_path, encoding="utf-8", errors="ignore") as sf:
                recolored = recolour_svg(sf.read(), hexcolour, outline)
            imgs = []
            for px in render_sizes:
                res = subprocess.run(
                    ["rsvg-convert", "-w", str(px), "-h", str(px)],
                    input=recolored.encode("utf-8"),
                    capture_output=True,
                    timeout=5,
                )
                if res.returncode != 0 or not res.stdout:
                    continue
                im = Image.open(io.BytesIO(res.stdout)).convert("RGBA")
                hx = max(0, min(px - 1, int(round(hot_x * px))))
                hy = max(0, min(px - 1, int(round(hot_y * px))))
                imgs.append((px, hx, hy, im.tobytes()))
            if not imgs:
                continue
            target_file = os.path.join(cursors_out, shape)
            _write_xcursor_file(target_file, imgs)
            for al in aliases.get(shape, []):
                al_path = os.path.join(cursors_out, al)
                if os.path.lexists(al_path):
                    os.unlink(al_path)
                os.symlink(shape, al_path)
            written += 1
        except Exception:
            continue
    if written == 0:
        return False
    fallback = _pick_xcursor_fallback(hexcolour)
    with open(os.path.join(dest_dir, "index.theme"), "w", encoding="utf-8") as tf:
        tf.write(f"[Icon Theme]\nName=Atrium Cursor\nComment=Atrium OS Cursor Theme\nInherits={fallback}\n")
    return True


def sync_greeter_cursor(use_pkexec=True):
    """Export current cursor as XCursor and sync it to SDDM greeter."""
    color = "#000000"
    size = 24
    try:
        with open(CURSOR_STATE, encoding="utf-8") as f:
            st = json.load(f)
            color = st.get("color", "#000000")
            size = int(str(st.get("size", 24)))
    except Exception:
        pass
    canon_dir = os.path.join(CURSOR_ICONS, "atrium-cursor")
    ok_export = False
    try:
        ok_export = _export_xcursor_theme(canon_dir, color, size)
    except Exception:
        ok_export = False
    arg = canon_dir if ok_export else _pick_xcursor_fallback(color)
    if use_pkexec:
        subprocess.run(
            ["pkexec", "/usr/lib/anid/anidos-helperd", "sync-greeter-cursor", arg, str(size)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30
        )
    return arg, size


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "get"

    if action == "layouts":
        print(json.dumps(layouts()))
    elif action == "sync-greeter-cursor":
        arg, sz = sync_greeter_cursor(use_pkexec=True)
        print(json.dumps({"ok": True, "theme": arg, "size": sz}))
    elif action == "available":
        if len(sys.argv) < 3:
            sys.stderr.write("Usage: compositor.py available plugin:<name>:<option>\n")
            sys.exit(1)
        print("true" if plugin_available(sys.argv[2]) else "false")
    elif action == "cursor":
        rest = sys.argv[2:]
        seed = "--seed" in rest
        rest = [arg for arg in rest if arg != "--seed"]
        if len(rest) >= 2:
            colour = accent_from_state() if rest[0] == "palette" else rest[0]
            sys.exit(build_cursor(colour, rest[1], seed=seed))
        sys.stderr.write("Usage: compositor.py cursor <#rrggbb|palette> <size> [--seed]\n")
        sys.exit(1)
    elif action == "get":
        print(json.dumps({option: get(option, kind) for option, kind in OPTIONS}))
    elif action in ("set", "apply"):
        if action == "set" and len(sys.argv) >= 4:
            wanted = {sys.argv[2]: sys.argv[3]}
        elif action == "apply" and len(sys.argv) >= 3:
            try:
                wanted = json.loads(sys.argv[2])
            except ValueError:
                sys.stderr.write("apply takes a JSON object of option -> value\n")
                sys.exit(1)
            if not isinstance(wanted, dict):
                sys.stderr.write("apply takes a JSON object of option -> value\n")
                sys.exit(1)
        else:
            sys.stderr.write("Usage: compositor.py set <option> <value>\n")
            sys.exit(1)

        chunks = []
        for option, value in wanted.items():
            literal = literal_for(option, value)
            if literal is None:
                sys.stderr.write(f"Refusing to set {option} to {value!r}\n")
                sys.exit(1)
            chunks.append(f"hl.config({lua_chunk(option, literal)})")

        if not chunks:
            sys.exit(0)

        # One eval for all of them: one per option is a process each and a
        # visible re-layout after every one.
        result = hyprctl("eval", " ".join(chunks))
        # hyprctl exits 0 regardless; only its output says whether it worked.
        if result is None or result.stdout.strip() != "ok":
            sys.stderr.write((result.stdout if result else "hyprctl is not here") + "\n")
            sys.exit(1)
        sys.exit(0)
    else:
        sys.stderr.write(
            "Usage: compositor.py get | set <option> <value> | apply <json>"
            " | layouts | cursor <#rrggbb|palette> <size> [--seed]"
            " | available plugin:<name>:<option>\n")
        sys.exit(1)


if __name__ == "__main__":
    main()
