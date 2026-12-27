#!/usr/bin/python3
"""3-Tier Hybrid UI Element Grounder & Evdev Walkthrough Watcher for Hey Clicky.

Combines:
  Tier 1: AT-SPI2 Accessibility Tree + Hyprland `clients -j` exact geometry
  Tier 2: Tesseract `--psm 11 tsv` sparse phrase OCR fallback/enrichment
  Tier 3: Normalized [0..1000] / pixel coordinate snap-to-nearest-UI-box

Commands:
  clicky_grounder.py capture [--ttl SEC] [--ocr] [--target screen|active_window] [--compact]
  clicky_grounder.py snap '<json>'
  clicky_grounder.py walkthrough-watch <state_json_path>
"""

from __future__ import annotations

import difflib
import fcntl
import glob
import io
import json
import os
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
SNAP_PATH = RUNTIME_DIR / "anid-clicky-snap.json"
FRAME_PATH = RUNTIME_DIR / "anid-clicky-frame.png"

ACTIONABLE_ROLES = {
    "push button", "toggle button", "check box", "radio button", "menu item",
    "check menu item", "radio menu item", "page tab", "combo box", "text",
    "entry", "password text", "spin button", "slider", "link", "list item",
    "icon", "tool bar", "menu", "switch", "label",
}

CLICK_EVENT_FMT = "llHHi"
CLICK_EVENT_SIZE = struct.calcsize(CLICK_EVENT_FMT)
EV_KEY = 0x01
BTN_LEFT = 0x110


def _run(cmd: list[str], *, timeout: float = 3.0) -> subprocess.CompletedProcess:
    return subprocess.run(
        cmd, capture_output=True, text=True, encoding="utf-8",
        errors="replace", stdin=subprocess.DEVNULL, timeout=timeout, check=False,
    )


def _atomic_write_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    os.replace(tmp, path)


def _read_json(path: Path) -> dict[str, Any]:
    try:
        obj = json.loads(path.read_text(encoding="utf-8"))
        return obj if isinstance(obj, dict) else {}
    except (OSError, ValueError):
        return {}


def _hypr_json(cmd: str) -> Any:
    if not shutil.which("hyprctl"):
        return None
    res = _run(["hyprctl", cmd, "-j"], timeout=2.5)
    if res.returncode != 0 or not res.stdout.strip():
        return None
    try:
        return json.loads(res.stdout)
    except ValueError:
        return None


def _monitor_geometry() -> dict[str, Any]:
    monitors = _hypr_json("monitors") or []
    mon = next((m for m in monitors if m.get("focused")), monitors[0] if monitors else {})
    scale = float(mon.get("scale", 1.0) or 1.0)
    w = int(round((mon.get("width", 1920) or 1920) / scale))
    h = int(round((mon.get("height", 1080) or 1080) / scale))
    ox = int(mon.get("x", 0) or 0)
    oy = int(mon.get("y", 0) or 0)
    return {"name": mon.get("name", ""), "ox": ox, "oy": oy, "w": max(1, w), "h": max(1, h), "scale": scale}


def _cursor_pos() -> list[int] | None:
    if not shutil.which("hyprctl"):
        return None
    res = _run(["hyprctl", "cursorpos"], timeout=1.5)
    if res.returncode != 0:
        return None
    parts = [p.strip() for p in res.stdout.split(",")]
    if len(parts) == 2:
        try:
            return [int(parts[0]), int(parts[1])]
        except ValueError:
            return None
    return None


def _visible_windows(ox: int, oy: int) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    mon = next((m for m in (_hypr_json("monitors") or []) if m.get("focused")), {})
    active_ws = (mon.get("activeWorkspace") or {}).get("id")
    active = _hypr_json("activewindow") or {}
    clients = _hypr_json("clients") or []
    rows: list[dict[str, Any]] = []
    for c in clients:
        if active_ws is not None and (c.get("workspace") or {}).get("id") != active_ws:
            continue
        at = c.get("at") or [0, 0]
        sz = c.get("size") or [0, 0]
        rows.append({
            "address": c.get("address", ""),
            "pid": int(c.get("pid") or 0),
            "class": str(c.get("class") or ""),
            "title": str(c.get("title") or ""),
            "x": int(at[0]) - ox,
            "y": int(at[1]) - oy,
            "w": max(1, int(sz[0])),
            "h": max(1, int(sz[1])),
            "focused": c.get("address") == active.get("address"),
        })
    return rows, active


def _capture_frame(mon: dict[str, Any], target: str, active: dict[str, Any]) -> tuple[bytes, int, int, int, int]:
    """Capture screenshot bytes using grim; returns (png_bytes, crop_ox, crop_oy, crop_w, crop_h)."""
    if not shutil.which("grim"):
        raise RuntimeError("grim is not installed")
    if target == "active_window" and active.get("size"):
        at = active.get("at") or [mon["ox"], mon["oy"]]
        sz = active.get("size") or [mon["w"], mon["h"]]
        cx, cy = int(at[0]), int(at[1])
        cw, ch = max(1, int(sz[0])), max(1, int(sz[1]))
        cmd = ["grim", "-g", f"{cx},{cy} {cw}x{ch}", "-"]
    else:
        cx, cy, cw, ch = mon["ox"], mon["oy"], mon["w"], mon["h"]
        cmd = ["grim", *(["-o", mon["name"]] if mon["name"] else []), "-"]
    res = subprocess.run(cmd, capture_output=True, stdin=subprocess.DEVNULL, timeout=5.0, check=False)
    if res.returncode != 0 or not res.stdout:
        raise RuntimeError("grim capture failed")
    FRAME_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = FRAME_PATH.with_suffix(".tmp.png")
    tmp.write_bytes(res.stdout)
    os.replace(tmp, FRAME_PATH)
    return res.stdout, cx - mon["ox"], cy - mon["oy"], cw, ch


def _tier1_atspi(mon: dict[str, Any], active_pid: int, deadline_s: float = 0.24) -> list[dict[str, Any]]:
    """Tier 1: Fast bounded walk of AT-SPI2 UI controls in active/visible desktop apps."""
    try:
        import gi
        gi.require_version("Atspi", "2.0")
        from gi.repository import Atspi
    except Exception:
        return []

    t_end = time.monotonic() + deadline_s
    elements: list[dict[str, Any]] = []
    seen_rects: set[tuple[int, int, int, int, str]] = set()
    ox, oy, mw, mh = mon["ox"], mon["oy"], mon["w"], mon["h"]

    try:
        desktop = Atspi.get_desktop(0)
        n_apps = desktop.get_child_count()
    except Exception:
        return []

    apps: list[Any] = []
    other_apps: list[Any] = []
    for i in range(n_apps):
        try:
            app = desktop.get_child_at_index(i)
            if not app:
                continue
            pid = app.get_process_id()
            if active_pid and pid == active_pid:
                apps.insert(0, app)
            else:
                other_apps.append(app)
        except Exception:
            continue
    apps.extend(other_apps[:6])

    # Wayland AT-SPI2 often reports window-relative (0,0) extents; compensate with active window origin
    active_win = _hypr_json("activewindow") or {}
    aw_at = active_win.get("at") or [0, 0]
    aw_x, aw_y = int(aw_at[0] or 0), int(aw_at[1] or 0)
    aw_class = str(active_win.get("class") or "").lower()

    def _walk(node: Any, depth: int, win_dx: int = 0, win_dy: int = 0) -> None:
        if depth > 9 or len(elements) >= 120 or time.monotonic() > t_end:
            return
        try:
            role = (node.get_role_name() or "").lower()
            name = (node.get_name() or "").strip()
            comp = node.get_component_iface() if hasattr(node, "get_component_iface") else None
            if depth == 1 and role in {"frame", "window", "dialog"} and comp is not None:
                fext = comp.get_extents(Atspi.CoordType.SCREEN)
                if int(fext.x) == 0 and int(fext.y) == 0 and (aw_x > 16 or aw_y > 16):
                    win_dx, win_dy = aw_x, aw_y
            if comp is not None and role in ACTIONABLE_ROLES and name:
                states = node.get_state_set()
                visible = states.contains(Atspi.StateType.VISIBLE) and states.contains(Atspi.StateType.SHOWING)
                if visible:
                    ext = comp.get_extents(Atspi.CoordType.SCREEN)
                    lx = int(ext.x) + win_dx - ox
                    ly = int(ext.y) + win_dy - oy
                    bw, bh = int(ext.width), int(ext.height)
                    if 6 <= bw <= int(mw * 0.85) and 6 <= bh <= int(mh * 0.75) and -10 <= lx < mw and -10 <= ly < mh:
                        lx = max(0, lx)
                        ly = max(0, ly)
                        key = (lx // 4, ly // 4, bw // 4, bh // 4, name[:32].lower())
                        if key not in seen_rects:
                            seen_rects.add(key)
                            elements.append({
                                "id": f"a{len(elements) + 1}",
                                "label": name[:80],
                                "role": role,
                                "x": lx, "y": ly, "w": bw, "h": bh,
                                "cx": lx + bw // 2, "cy": ly + bh // 2,
                                "source": "atspi",
                            })
            cnt = node.get_child_count()
            for idx in range(min(cnt, 48)):
                if len(elements) >= 120 or time.monotonic() > t_end:
                    break
                ch = node.get_child_at_index(idx)
                if ch is not None:
                    _walk(ch, depth + 1, win_dx, win_dy)
        except Exception:
            return

    for app in apps:
        if len(elements) >= 120 or time.monotonic() > t_end:
            break
        app_n = ""
        try:
            app_n = (app.get_name() or "").lower()
        except Exception:
            pass
        is_active_app = bool(aw_class and (aw_class in app_n or app_n in aw_class))
        _walk(app, 0, aw_x if is_active_app and (aw_x > 16 or aw_y > 16) else 0, aw_y if is_active_app and (aw_x > 16 or aw_y > 16) else 0)
    return elements


def _iou(a: dict[str, Any], b: dict[str, Any]) -> float:
    ax2, ay2 = a["x"] + a["w"], a["y"] + a["h"]
    bx2, by2 = b["x"] + b["w"], b["y"] + b["h"]
    ix1, iy1 = max(a["x"], b["x"]), max(a["y"], b["y"])
    ix2, iy2 = min(ax2, bx2), min(ay2, by2)
    if ix2 <= ix1 or iy2 <= iy1:
        return 0.0
    inter = (ix2 - ix1) * (iy2 - iy1)
    union = a["w"] * a["h"] + b["w"] * b["h"] - inter
    return inter / max(1, union)


def _tier2_ocr(png_bytes: bytes, mon: dict[str, Any], crop_ox: int, crop_oy: int,
               crop_w: int, crop_h: int, active_win: dict[str, Any],
               existing: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Tier 2: Fast Tesseract `--psm 11 tsv` phrase box detector on active window or screen."""
    if not shutil.which("tesseract"):
        return []
    try:
        from PIL import Image, ImageOps, ImageStat
        img = Image.open(io.BytesIO(png_bytes))
        iw, ih = img.size
        sx = iw / max(1, crop_w)
        sy = ih / max(1, crop_h)
        off_x, off_y = crop_ox, crop_oy

        # Crop to focused window on full-monitor shots for 2-3x faster, higher-signal OCR
        if active_win.get("size") and crop_w == mon["w"] and crop_h == mon["h"]:
            wat = active_win.get("at") or [mon["ox"], mon["oy"]]
            wsz = active_win.get("size") or [mon["w"], mon["h"]]
            wx = max(0, int(wat[0]) - mon["ox"])
            wy = max(0, int(wat[1]) - mon["oy"])
            ww = min(mon["w"] - wx, int(wsz[0]))
            wh = min(mon["h"] - wy, int(wsz[1]))
            if ww > 120 and wh > 120:
                img = img.crop((int(wx * sx), int(wy * sy), int((wx + ww) * sx), int((wy + wh) * sy)))
                off_x, off_y = wx, wy

        # Downscale very large hi-dpi crops slightly so tesseract finishes in ~150-260ms
        cw_px, ch_px = img.size
        ocr_scale = 1.0
        if cw_px > 1600:
            ocr_scale = 1600.0 / cw_px
            img = img.resize((int(cw_px * ocr_scale), max(1, int(ch_px * ocr_scale))), Image.Resampling.BILINEAR)

        # Invert dark-mode UIs to dark-on-light grayscale for higher Tesseract label recall
        gray = img.convert("L")
        if ImageStat.Stat(gray).mean[0] < 118:
            gray = ImageOps.invert(gray)
        gray = ImageOps.autocontrast(gray, cutoff=1)

        with tempfile.NamedTemporaryFile(prefix="anid_ocr_", suffix=".png", delete=False) as tf:
            tmp_png = tf.name
        try:
            gray.save(tmp_png, format="PNG")
            res = _run(["tesseract", tmp_png, "stdout", "--psm", "11", "-l", "eng", "tsv"], timeout=2.5)
        finally:
            try:
                os.unlink(tmp_png)
            except OSError:
                pass
        if res.returncode != 0 or not res.stdout:
            return []

        lines_by_key: dict[tuple[str, str, str], list[dict[str, Any]]] = {}
        inv_sx = 1.0 / (sx * ocr_scale)
        inv_sy = 1.0 / (sy * ocr_scale)
        for row in res.stdout.splitlines()[1:]:
            cols = row.split("\t")
            if len(cols) < 12:
                continue
            txt = cols[11].strip()
            try:
                conf = float(cols[10])
                left, top, bw, bh = int(cols[6]), int(cols[7]), int(cols[8]), int(cols[9])
            except ValueError:
                continue
            if not txt or conf < 38 or bw < 4 or bh < 6:
                continue
            lx = off_x + int(round(left * inv_sx))
            ly = off_y + int(round(top * inv_sy))
            rw = max(6, int(round(bw * inv_sx)))
            rh = max(8, int(round(bh * inv_sy)))
            k = (cols[2], cols[3], cols[4])  # block, par, line
            lines_by_key.setdefault(k, []).append({"txt": txt, "x": lx, "y": ly, "w": rw, "h": rh})

        out: list[dict[str, Any]] = []
        for words in lines_by_key.values():
            # Split wide horizontal gaps (> 36px) on the same line into distinct UI controls
            groups: list[list[dict[str, Any]]] = []
            for w_item in sorted(words, key=lambda d: d["x"]):
                if not groups or (w_item["x"] - (groups[-1][-1]["x"] + groups[-1][-1]["w"])) > 36:
                    groups.append([w_item])
                else:
                    groups[-1].append(w_item)
            for grp in groups:
                phrase = " ".join(g["txt"] for g in grp).strip()
                if len(phrase) < 2:
                    continue
                gx1 = min(g["x"] for g in grp)
                gy1 = min(g["y"] for g in grp)
                gx2 = max(g["x"] + g["w"] for g in grp)
                gy2 = max(g["y"] + g["h"] for g in grp)
                cand = {
                    "id": f"o{len(out) + 1}",
                    "label": phrase[:80],
                    "role": "text",
                    "x": max(0, gx1 - 4),
                    "y": max(0, gy1 - 3),
                    "w": min(mon["w"], gx2 - gx1 + 8),
                    "h": min(mon["h"], gy2 - gy1 + 6),
                    "cx": (gx1 + gx2) // 2,
                    "cy": (gy1 + gy2) // 2,
                    "source": "ocr",
                }
                if any(_iou(cand, ex) > 0.48 for ex in existing):
                    continue
                out.append(cand)
                if len(out) >= 120:
                    return out
        return out
    except Exception:
        return []


def capture_snapshot(*, ttl: float = 0.0, with_ocr: bool = False, target: str = "screen") -> dict[str, Any]:
    """Capture screen + AT-SPI2 + optional OCR UI element map atomically into runtime cache."""
    if ttl > 0:
        cached = _read_json(SNAP_PATH)
        ts = float(cached.get("timestamp") or 0.0)
        if ts and (time.time() - ts) <= ttl and FRAME_PATH.is_file():
            return {**cached, "cached": True}

    t0 = time.monotonic()
    mon = _monitor_geometry()
    windows, active = _visible_windows(mon["ox"], mon["oy"])
    active_pid = int(active.get("pid") or 0)
    cursor = _cursor_pos()

    with ThreadPoolExecutor(max_workers=2) as pool:
        f_frame = pool.submit(_capture_frame, mon, target, active)
        f_atspi = pool.submit(_tier1_atspi, mon, active_pid)
        png_bytes, crop_ox, crop_oy, crop_w, crop_h = f_frame.result()
        elements = f_atspi.result()

    # Auto-engage Tier 2 OCR when AT-SPI2 sees few elements or caller requests OCR
    used_ocr = bool(with_ocr or len(elements) < 4)
    if used_ocr:
        ocr_elems = _tier2_ocr(png_bytes, mon, crop_ox, crop_oy, crop_w, crop_h, active, elements)
        elements.extend(ocr_elems)

    snap = {
        "ok": True,
        "cached": False,
        "has_ocr": used_ocr,
        "timestamp": time.time(),
        "elapsed_ms": round((time.monotonic() - t0) * 1000, 1),
        "monitor": mon,
        "cursor": cursor,
        "frame_path": str(FRAME_PATH),
        "active_window": {
            "title": str(active.get("title") or ""),
            "class": str(active.get("class") or ""),
            "pid": active_pid,
            "x": int((active.get("at") or [mon["ox"], 0])[0]) - mon["ox"] if active else 0,
            "y": int((active.get("at") or [0, mon["oy"]])[1]) - mon["oy"] if active else 0,
            "w": int((active.get("size") or [0, 0])[0]) if active else 0,
            "h": int((active.get("size") or [0, 0])[1]) if active else 0,
        },
        "windows": windows,
        "elements": elements,
    }
    _atomic_write_json(SNAP_PATH, snap)
    return snap


def _scale_coord(val: Any, span: int, *, grid_1000: bool = False) -> int | None:
    if val is None or isinstance(val, bool):
        return None
    try:
        f = float(val)
    except (TypeError, ValueError):
        return None
    if grid_1000:
        return int(round((f / 1000.0) * span))
    if 0.0 < f <= 1.0 and isinstance(val, float):
        return int(round(f * span))
    return int(round(f))


def _score_label_match(query: str, label: str, source: str) -> float:
    q = query.strip().lower()
    lbl = label.strip().lower()
    if not q or not lbl:
        return 0.0
    bonus = 0.06 if source == "atspi" else 0.0
    if q == lbl:
        return 1.0 + bonus
    if q in lbl.split():
        return 0.92 + bonus
    if q in lbl:
        return 0.84 + bonus - min(0.15, (len(lbl) - len(q)) * 0.004)
    ratio = difflib.SequenceMatcher(None, q, lbl).ratio()
    return (ratio + bonus) if ratio >= 0.66 else 0.0


def snap_target(query_obj: dict[str, Any], snap: dict[str, Any] | None = None) -> dict[str, Any]:
    """Resolve a target text, window title, normalized [0..1000] point, or pixel rect to snapped UI bounds."""
    if snap is None:
        snap = capture_snapshot(ttl=4.0)
    mon = snap.get("monitor") or {"ox": 0, "oy": 0, "w": 1920, "h": 1080}
    mw, mh = int(mon.get("w") or 1920), int(mon.get("h") or 1080)
    ox, oy = int(mon.get("ox") or 0), int(mon.get("oy") or 0)
    elements = snap.get("elements") or []
    windows = snap.get("windows") or []

    win_q = str(query_obj.get("window") or "").strip().lower()
    if win_q and not query_obj.get("target") and not query_obj.get("target_text"):
        for w in windows:
            if win_q in (w.get("title") or "").lower() or win_q in (w.get("class") or "").lower():
                return {
                    "ok": True, "snapped": True, "source": "window",
                    "label": w.get("title") or w.get("class") or win_q,
                    "x": w["x"], "y": w["y"], "w": w["w"], "h": w["h"],
                    "cx": w["x"] + w["w"] // 2, "cy": w["y"] + w["h"] // 2,
                }

    target_q = str(query_obj.get("target") or query_obj.get("target_text") or "").strip()
    if target_q:
        best_el: dict[str, Any] | None = None
        best_sc = 0.0
        for el in elements:
            sc = _score_label_match(target_q, str(el.get("label") or ""), str(el.get("source") or ""))
            if sc > best_sc:
                best_sc = sc
                best_el = el
        if best_el and best_sc >= 0.68:
            return {
                "ok": True, "snapped": True, "source": best_el["source"],
                "score": round(best_sc, 3),
                "label": best_el["label"], "role": best_el.get("role", ""),
                "x": best_el["x"], "y": best_el["y"], "w": best_el["w"], "h": best_el["h"],
                "cx": best_el["cx"], "cy": best_el["cy"],
            }
        # Fallback: check windows by title if no UI control matched
        for w in windows:
            if target_q.lower() in (w.get("title") or "").lower() or target_q.lower() in (w.get("class") or "").lower():
                return {
                    "ok": True, "snapped": True, "source": "window",
                    "label": w.get("title") or target_q,
                    "x": w["x"], "y": w["y"], "w": w["w"], "h": w["h"],
                    "cx": w["x"] + w["w"] // 2, "cy": w["y"] + w["h"] // 2,
                }

    grid_1000 = bool(query_obj.get("normalized") or query_obj.get("grid") == 1000)
    raw_x = query_obj.get("x")
    raw_y = query_obj.get("y")
    px = _scale_coord(raw_x, mw, grid_1000=grid_1000)
    py = _scale_coord(raw_y, mh, grid_1000=grid_1000)
    if px is None or py is None:
        return {"ok": False, "error": f"Could not ground target '{target_q or 'missing coords'}'"}

    # Convert global pixels if coordinate came from multi-monitor offset space
    if not grid_1000 and ox > 0 and px >= ox:
        px -= ox
    if not grid_1000 and oy > 0 and py >= oy:
        py -= oy
    px = max(0, min(mw - 4, px))
    py = max(0, min(mh - 4, py))

    # Tier 3 Snap: only snap when explicit (px, py) lies directly INSIDE an indexed element box
    # (never blindly pull explicit [0..1000] coords 52px away to an unrelated element!)
    if query_obj.get("snap", True) and elements:
        containing = [
            el for el in elements
            if el["x"] - 2 <= px <= el["x"] + el["w"] + 2 and el["y"] - 2 <= py <= el["y"] + el["h"] + 2
        ]
        if containing:
            chosen = min(containing, key=lambda el: el["w"] * el["h"])
            return {
                "ok": True, "snapped": True, "source": chosen["source"],
                "label": chosen["label"],
                "x": chosen["x"], "y": chosen["y"], "w": chosen["w"], "h": chosen["h"],
                "cx": chosen["cx"], "cy": chosen["cy"],
            }

    rw = _scale_coord(query_obj.get("w"), mw, grid_1000=grid_1000) or 140
    rh = _scale_coord(query_obj.get("h"), mh, grid_1000=grid_1000) or 46
    return {
        "ok": True, "snapped": False, "source": "raw",
        "label": target_q or "",
        "x": max(0, px), "y": max(0, py),
        "w": max(12, min(mw - px, rw)), "h": max(12, min(mh - py, rh)),
        "cx": px + rw // 2, "cy": py + rh // 2,
    }


def _ipc_overlay(payload: dict[str, Any]) -> None:
    qs_bin = shutil.which("qs") or "/usr/bin/qs"
    if os.path.exists(qs_bin):
        subprocess.run(
            [qs_bin, "ipc", "call", "aiOverlay", "command", json.dumps(payload, ensure_ascii=False)],
            capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=1.5, check=False,
        )


def _open_pointer_fds() -> list[int]:
    """Open readable /dev/input/event* devices that emit BTN_LEFT clicks (requires input group)."""
    fds: list[int] = []
    for path in sorted(glob.glob("/dev/input/event*")):
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            fds.append(fd)
        except OSError:
            continue
    return fds


def walkthrough_watch(state_path: Path, idle_timeout_s: float = 120.0) -> int:
    """Watch hardware BTN_LEFT clicks and advance active walkthrough steps when user clicks target bounds."""
    fds = _open_pointer_fds()
    if not fds:
        return 1
    try:
        mon = _monitor_geometry()
        last_activity = time.monotonic()
        last_click_t = 0.0
        while time.monotonic() - last_activity < idle_timeout_s:
            st = _read_json(state_path)
            if not st or st.get("done") or not st.get("steps"):
                break
            idx = int(st.get("current_step") or 0)
            steps = st.get("steps") or []
            if idx >= len(steps):
                break
            cur_step = steps[idx]

            rlist, _, _ = select.select(fds, [], [], 0.35)
            for fd in rlist:
                try:
                    buf = os.read(fd, CLICK_EVENT_SIZE * 16)
                except BlockingIOError:
                    continue
                except OSError:
                    continue
                for off in range(0, len(buf) - CLICK_EVENT_SIZE + 1, CLICK_EVENT_SIZE):
                    _sec, _usec, ev_type, code, val = struct.unpack(CLICK_EVENT_FMT, buf[off:off + CLICK_EVENT_SIZE])
                    if ev_type == EV_KEY and code == BTN_LEFT and val == 1:
                        now = time.monotonic()
                        if now - last_click_t < 0.22:
                            continue
                        last_click_t = now
                        pos = _cursor_pos()
                        if not pos:
                            continue
                        lx = pos[0] - mon["ox"]
                        ly = pos[1] - mon["oy"]
                        pad = 22
                        bx, by = int(cur_step.get("x") or 0), int(cur_step.get("y") or 0)
                        bw, bh = int(cur_step.get("w") or 80), int(cur_step.get("h") or 40)
                        if (bx - pad) <= lx <= (bx + bw + pad) and (by - pad) <= ly <= (by + bh + pad):
                            last_activity = now
                            next_idx = idx + 1
                            st["current_step"] = next_idx
                            if next_idx >= len(steps):
                                st["done"] = True
                            _atomic_write_json(state_path, st)
                            _ipc_overlay({"action": "ripple", "x": lx, "y": ly, "button": "click"})
                            _ipc_overlay({"action": "walkthrough_next"})
                            if next_idx >= len(steps):
                                return 0
        return 0
    finally:
        for fd in fds:
            try:
                os.close(fd)
            except OSError:
                pass


def main() -> int:
    args = sys.argv[1:]
    cmd = args[0] if args else "capture"
    rest = args[1:]

    if cmd == "capture":
        ttl = 0.0
        with_ocr = "--ocr" in rest
        compact = "--compact" in rest
        target = "active_window" if "--active" in rest else "screen"
        if "--ttl" in rest:
            i = rest.index("--ttl")
            if i + 1 < len(rest):
                try:
                    ttl = float(rest[i + 1])
                except ValueError:
                    ttl = 0.0
        snap = capture_snapshot(ttl=ttl, with_ocr=with_ocr, target=target)
        if compact:
            snap["elements"] = [
                {"id": e["id"], "label": e["label"], "role": e["role"],
                 "box": [e["x"], e["y"], e["w"], e["h"]], "src": e["source"]}
                for e in (snap.get("elements") or [])[:75]
            ]
        print(json.dumps(snap, ensure_ascii=False))
        return 0

    if cmd == "snap":
        raw = sys.stdin.read() if (rest[:1] == ["-"]) else (rest[0] if rest else "{}")
        payload = json.loads(raw)
        if "--ocr" in rest:
            snap = capture_snapshot(ttl=0.0, with_ocr=True)
        else:
            snap = capture_snapshot(ttl=3.5)
        res = snap_target(payload, snap)
        # Retry once with OCR enabled if text search missed AT-SPI elements
        if not res.get("ok") and (payload.get("target") or payload.get("target_text")) and not snap.get("has_ocr"):
            snap_ocr = capture_snapshot(ttl=0.0, with_ocr=True)
            res = snap_target(payload, snap_ocr)
        print(json.dumps(res, ensure_ascii=False))
        return 0

    if cmd == "walkthrough-watch":
        if not rest:
            print(json.dumps({"ok": False, "error": "state_path required"}))
            return 1
        return walkthrough_watch(Path(rest[0]))

    print(json.dumps({"ok": False, "error": f"Unknown subcommand: {cmd}"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
