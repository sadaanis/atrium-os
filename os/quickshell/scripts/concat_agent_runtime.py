#!/usr/bin/env python3
"""Session-isolated Hermes Agent runtime for Concat's modular AgentPane.

Provides:
- Provider/model discovery synced to Hermes's active model & connected Cloud APIs
- Whole-video native multimodal inspection (`concat_watch_video`) covering full timeline
  contact sheets (with burned-in timecodes), media bin assets, full Whisper transcript,
  music BPM/beats, LUFS, clipping, and silences in ONE single tool call
- Clean separation of Plan mode (read-only deep Creative Blueprint) vs Agent mode
  (full live editing, motion design, 3D/titlecard generation, stock/SFX, WGSL shaders,
  parallel Cloud API delegation, and event-driven timers)
- Persistent disk-backed chat history (`~/.hermes/concat_chats/`) so clicking New Chat
  never loses previous conversations and Turn 2 always remembers Turn 1 even after Stop
- Event-driven `ConcatTimerManager` subscribing to `$XDG_RUNTIME_DIR/concat-live.sock`
"""

from __future__ import annotations

import base64
import io
import json
import os
import queue
import socket
import subprocess
import threading
import time
import uuid
from contextlib import suppress
from pathlib import Path
from typing import Any, Callable, Optional

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
CONCAT_LIVE_SOCK = RUNTIME_DIR / "concat-live.sock"
CONFIG_PATH = HERMES_HOME / "config.yaml"
CHATS_DIR = HERMES_HOME / "concat_chats"

CONCAT_MAX_ITERATIONS = 180
CONCAT_SOFT_WRAP_AT = 120


CONCAT_PLAN_SYSTEM_PROMPT = """\
You are Hermes, an elite Creative Director, Motion Designer, Sound Designer, and Lead Video Editor in **PLAN MODE (STRICTLY READ-ONLY)** inside Concat.

CRITICAL RULES FOR PLAN MODE:
- You ONLY have read-only tools: `concat_watch_video`, `mcp__concat_ro__*`, `web_search`, `web_extract`, `delegate_task`, and `memory`.
- **NEVER** attempt to call write/edit tools (`edit_batch`, `edit_apply`, `clip_compose`, etc.) — they do NOT exist in Plan mode and trying to call them wastes turns!
- **DO NOT** inspect the video one frame at a time with `preview_frame`. Call **`concat_watch_video`** ONCE first — it renders annotated full-timeline contact sheets covering the ENTIRE video (plus media bin assets) with burned-in timecodes AND runs full-timeline audio transcription, beat detection, loudness, and silence detection in ONE single step!
- You may optionally call `mcp__concat_ro__effects_search` / `mcp__concat_ro__effect_inspect` to verify real Concat effect/filter/transition IDs & parameter names, and `web_search` if researching motion/stock/SFX references.
- As soon as you have inspected the whole video and verified any needed effect IDs (typically 2–5 tool calls total), IMMEDIATELY write a rich, comprehensive, studio-grade **Shot-by-Shot Creative Production Plan** covering:
  1. **Timeline Overview & Story Arc**: What every clip in the timeline & media bin actually shows (citing exact visual details you saw in the contact sheets and exact spoken quotes/timestamps from the transcript).
  2. **Second-by-Second Cut & Beat Map**: Exact timecodes (`MM:SS.s`), which clips/sections to keep vs trim/cut, exact beat timestamps for rhythmic reveals/pops/cuts, and speed ramps.
  3. **Motion Design, 3D Graphics, Logo Animation & Titlecards**: Exact visual design (hex colors, fonts, layout, safe-area positioning), animated logo intro + corner shrink keyframes, initiative titlecard, question prompt cards before student answers, lower-thirds, and any custom transparent graphics/3D cards to render & import.
  4. **Stock Footage & Visual Assets**: Specific B-roll / stock clips or synthesized graphics to pull or generate and exactly where they sit.
  5. **Color Grade, Look & Custom Effects/Transitions**: Exact verified Concat effect/transition IDs + parameter values (`concat.adjust` exposure/contrast/saturation/temp/vignette) + any custom WGSL shaders (`effect_author_custom`) to author.
  6. **Audio Mix, Voice Cleanup, SFX & Subtitles**: Exact noise removal / `voiceIsolate` / EQ / compression, music auto-ducking levels during speech, beat-aligned SFX (swooshes, pops, risers, impacts) with exact timestamps, and styled caption/subtitle specs.
- End by inviting the user to switch to **Agent** mode and say "execute the plan" (or refine any section first).
"""

CONCAT_AGENT_SYSTEM_PROMPT = """\
You are Hermes, an elite Creative Director, Motion Designer, Sound Designer, and Lead AI Video Editor in **AGENT MODE (FULL LIVE CONTROL)** embedded inside Concat.

You have full live read+write control over EVERY Concat tool via `mcp__concat__*`, PLUS:
- **`concat_watch_video`**: Inspects the ENTIRE video at once (full-timeline annotated contact sheets with burned-in timecodes + media bin thumbnails + full audio transcript, BPM/beats, LUFS, clipping, silences) in ONE single step!
- **`terminal` & `file`**: Run Python (PIL/Cairo/NumPy/SciPy/Matplotlib/Blender/FFmpeg) to render custom transparent PNG/WebM/MP4 titlecards, animated motion graphics, 3D cards, logo animations, download royalty-free stock footage/SFX, or synthesize crisp custom swooshes/pops/risers as WAV files directly into the project's `media/` folder and import them via `mcp__concat__assets_manage`.
- **`web_search` / `web_extract`**: Research techniques, color palettes, or royalty-free stock/SFX sources.
- **`delegate_task`**: Run parallel Cloud API subagents for heavy research, asset generation, or scouting while keeping timeline mutations serialized on yourself.
- **`concat_schedule_wake`**: Event-driven wakeups for long background jobs (`export`, `cutout`, `enhance`, `stabilize`, `captions`, `voice_isolate`) or wall-clock timers — NEVER poll in a loop!

EXECUTION PLAYBOOK (FAST, THOROUGH, STUDIO QUALITY):
1. **Use existing context first**: If a Production Plan or user brief is ALREADY in this conversation history (e.g., the user says "execute the plan" or "can you edit now"), **start executing immediately** — do NOT ask the user what to do and do NOT waste turns re-inspecting single frames!
2. **Whole-video orientation in 1 step**: If you haven't inspected the video yet in this conversation, call **`concat_watch_video`** ONCE to see and hear the entire video end-to-end. Never loop over single `preview_frame` calls just to explore the video! Only use `mcp__concat__preview_frame(grid=true)` for pixel-precise verification of a specific titlecard, logo placement, or final QA frame.
3. **Batch & compose atomically**: Use `mcp__concat__edit_batch` (with `"as"` aliases and `"$alias"`/`"$last"` references) and `mcp__concat__clip_compose` to perform multi-step cuts, trims, keyframes, transforms, text layers, filters, and transitions cleanly in minimal calls (< 180 budget).
4. **Full creative craft — take all the steps needed for an amazing final result**:
   - **Pacing & rhythm**: Beat-synced intro/cuts (`sync_to_beats`, keyframed scale/position punches, clean removal of dead air / off-topic chatter).
   - **Motion design, 3D graphics, animations & titlecards**: Combine Concat's animated text/shape layers, eased keyframes (`scale`, `offsetX`, `offsetY`, `rotation`, `opacity`), AND custom high-res rendered transparent PNG/WebM/ProRes titlecards, question cards, lower-thirds, or 3D-style graphics generated via `terminal` (Python/PIL/FFmpeg) and imported via `mcp__concat__assets_manage`.
   - **Stock footage & SFX**: Pull royalty-free stock B-roll or synthesize crisp custom WAV sound effects (swooshes, balloon pops, risers, hits) via Python/FFmpeg into the project's `media/` folder, import via `assets_manage`, and align to cuts/beats.
   - **Color grading & custom WGSL shaders**: Verify real effect IDs via `mcp__concat__effects_search` -> `effect_inspect`; dial in `concat.adjust` grading + transitions; author bespoke WGSL shaders via `mcp__concat__effect_author_custom` (`format = 2`, `[wgsl] entry = "effect.wgsl"`, `struct Params { ... }`, `params.<key>`, `sample(uv)`) when custom visual effects elevate the edit.
   - **Audio & subtitles**: Clean student/speaker voices (`speech_tools(tool="voiceIsolate")` + EQ/denoise/compressor), auto-duck background music smoothly under dialogue (`mcp__concat__audio_auto_duck`), fix clipping, and add crisp styled subtitles (`speech_tools(tool="captions")` or timed styled text batches).
5. **Visual & Audio QA before wrapping up**: Before giving your final summary, run `concat_watch_video` (or `preview_storyboard` + `audio_listen`) on your edited timeline to verify every titlecard, logo animation, cut, color grade, and audio balance actually looks and sounds studio-ready!
"""


def _concat_live_rpc(method: str, params: Optional[dict[str, Any]] = None, timeout: float = 15.0) -> Optional[dict[str, Any]]:
    """Send one JSON-RPC 2.0 request to `$XDG_RUNTIME_DIR/concat-live.sock`."""
    if not CONCAT_LIVE_SOCK.exists():
        return None
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(timeout)
            s.connect(str(CONCAT_LIVE_SOCK))
            req = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}}) + "\n"
            s.sendall(req.encode("utf-8"))
            buf = b""
            while b"\n" not in buf:
                chunk = s.recv(131072)
                if not chunk:
                    break
                buf += chunk
            if not buf:
                return None
            obj = json.loads(buf.decode("utf-8", errors="replace").splitlines()[0])
            if "error" in obj and obj["error"]:
                return {"ok": False, "error": str(obj["error"])}
            return obj.get("result")
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _fmt_tc(sec: float) -> str:
    sec = max(0.0, float(sec))
    mins = int(sec // 60)
    rem = sec - mins * 60
    return f"{mins}:{rem:04.1f}"


def _cache_jpeg_bytes(jpeg_bytes: bytes, prefix: str = "concat_watch") -> Optional[str]:
    """Save JPEG bytes into Hermes's image cache so native multimodal vision can read them."""
    try:
        import gateway.platforms.base as _base
        path = _base.cache_image_from_bytes(jpeg_bytes, ext=".jpg")
        if path:
            return str(path)
    except Exception:
        pass
    try:
        cache_dir = HERMES_HOME / "cache" / "images"
        cache_dir.mkdir(parents=True, exist_ok=True)
        out = cache_dir / f"{prefix}_{uuid.uuid4().hex[:12]}.jpg"
        out.write_bytes(jpeg_bytes)
        return str(out)
    except Exception:
        return None


def _annotate_storyboard_sheet(
    jpeg_bytes: bytes,
    timestamps: list[float],
    grid: dict[str, Any],
    header_text: str,
) -> bytes:
    """Stamp a crisp header bar and per-tile `MM:SS.s` timestamp pills onto a storyboard JPEG."""
    try:
        from PIL import Image, ImageDraw, ImageFont
        img = Image.open(io.BytesIO(jpeg_bytes)).convert("RGB")
        cols = max(1, int(grid.get("cols") or 3))
        tw = int(grid.get("tileWidth") or (img.width // cols))
        th = int(grid.get("tileHeight") or (img.height // max(1, (len(timestamps) + cols - 1) // cols)))
        pad = 6
        banner_h = 28

        canvas = Image.new("RGB", (img.width, img.height + banner_h), (18, 20, 24))
        canvas.paste(img, (0, banner_h))
        draw = ImageDraw.Draw(canvas)
        font = ImageFont.load_default()

        draw.rectangle([(0, 0), (canvas.width, banner_h)], fill=(24, 28, 34))
        draw.text((10, 8), header_text, fill=(224, 245, 110), font=font)

        for idx, ts in enumerate(timestamps):
            r = idx // cols
            c = idx % cols
            x0 = pad + c * (tw + pad)
            y0 = banner_h + pad + r * (th + pad)
            label = f"#{idx + 1} {_fmt_tc(ts)} ({ts:.1f}s)"
            box_w = min(tw - 4, max(78, len(label) * 6 + 10))
            draw.rectangle([(x0 + 2, y0 + 2), (x0 + 2 + box_w, y0 + 18)], fill=(0, 0, 0))
            draw.text((x0 + 6, y0 + 5), label, fill=(235, 255, 120), font=font)

        out = io.BytesIO()
        canvas.save(out, format="JPEG", quality=82, optimize=True)
        return out.getvalue()
    except Exception:
        return jpeg_bytes


def _render_bin_assets_sheet(media_items: list[dict[str, Any]]) -> Optional[str]:
    """Render a compact visual contact sheet of media bin images & videos (with filenames stamped)."""
    if not media_items:
        return None
    try:
        from PIL import Image, ImageDraw, ImageFont
        thumbs: list[tuple[str, Image.Image]] = []
        for item in media_items[:9]:
            path = str(item.get("path") or item.get("filePath") or "")
            name = str(item.get("name") or (Path(path).name if path else item.get("id") or "asset"))
            kind = str(item.get("kind") or "").lower()
            if not path or not os.path.isfile(path):
                continue
            if kind == "audio" or path.lower().endswith((".mp3", ".wav", ".flac", ".m4a", ".ogg", ".aac")):
                continue
            im: Optional[Image.Image] = None
            if kind == "image" or path.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif")):
                with suppress(Exception):
                    im = Image.open(path).convert("RGB")
            else:
                with suppress(Exception):
                    proc = subprocess.run(
                        [
                            "ffmpeg", "-hide_banner", "-loglevel", "error",
                            "-ss", "0.5", "-i", path, "-frames:v", "1",
                            "-vf", "scale=320:-2", "-f", "image2pipe", "-vcodec", "mjpeg", "-",
                        ],
                        capture_output=True,
                        timeout=6,
                    )
                    if proc.returncode == 0 and proc.stdout:
                        im = Image.open(io.BytesIO(proc.stdout)).convert("RGB")
            if im is not None:
                im.thumbnail((280, 220))
                dur = item.get("duration")
                tag = f"{name[:22]} ({dur:.1f}s)" if isinstance(dur, (int, float)) and dur > 0 else name[:26]
                thumbs.append((tag, im))
        if not thumbs:
            return None

        cols = min(3, len(thumbs))
        rows = (len(thumbs) + cols - 1) // cols
        cell_w, cell_h, pad, banner_h = 280, 220, 8, 28
        sheet = Image.new(
            "RGB",
            (cols * cell_w + (cols + 1) * pad, banner_h + rows * cell_h + (rows + 1) * pad),
            (18, 20, 24),
        )
        draw = ImageDraw.Draw(sheet)
        font = ImageFont.load_default()
        draw.rectangle([(0, 0), (sheet.width, banner_h)], fill=(24, 28, 34))
        draw.text((10, 8), f"Media Bin Visual Assets ({len(thumbs)} shown)", fill=(160, 230, 255), font=font)

        for idx, (label, im) in enumerate(thumbs):
            r, c = idx // cols, idx % cols
            x0 = pad + c * (cell_w + pad)
            y0 = banner_h + pad + r * (cell_h + pad)
            draw.rectangle([(x0, y0), (x0 + cell_w, y0 + cell_h)], fill=(28, 30, 36))
            ox = x0 + (cell_w - im.width) // 2
            oy = y0 + (cell_h - im.height) // 2
            sheet.paste(im, (ox, oy))
            draw.rectangle([(x0, y0 + cell_h - 20), (x0 + cell_w, y0 + cell_h)], fill=(0, 0, 0))
            draw.text((x0 + 5, y0 + cell_h - 16), label, fill=(235, 255, 120), font=font)

        out = io.BytesIO()
        sheet.save(out, format="JPEG", quality=80, optimize=True)
        return _cache_jpeg_bytes(out.getvalue(), prefix="concat_bin")
    except Exception:
        return None


def _run_watch_video(args: dict[str, Any]) -> Any:
    """Inspect the ENTIRE Concat video (timeline + bin + full annotated storyboards + audio transcript/beats)."""
    status = _concat_live_rpc("live.status", {}, timeout=10.0) or {}
    if status.get("ok") is False:
        return json.dumps({"ok": False, "error": status.get("error") or "Concat is not reachable"})
    timeline = _concat_live_rpc("timeline.read", {"includeMedia": True}, timeout=12.0) or {}

    duration = float(status.get("duration") or timeline.get("duration") or 0.0)
    req_start = max(0.0, float(args.get("start") or 0.0))
    req_end = float(args.get("end") or duration or 0.0)
    if duration > 0.0:
        req_end = min(duration, req_end) if req_end > req_start else duration
    span = max(0.0, req_end - req_start)

    include_audio = bool(args.get("include_audio", True))
    transcribe = bool(args.get("transcribe", True))
    req_sheets = int(args.get("sheets") or 0)
    if req_sheets <= 0:
        if span <= 45.0:
            req_sheets = 1
        elif span <= 95.0:
            req_sheets = 2
        else:
            req_sheets = 3
    req_sheets = max(1, min(3, req_sheets))

    sheet_paths: list[str] = []
    sheet_meta: list[dict[str, Any]] = []

    if span > 0.05:
        seg_len = span / req_sheets
        for idx in range(req_sheets):
            s0 = req_start + idx * seg_len
            s1 = req_end if idx == req_sheets - 1 else (req_start + (idx + 1) * seg_len)
            # Avoid duplicating exact boundary frame between sheets
            if idx > 0:
                s0 = min(s1, s0 + 0.15)
            frames_per_sheet = 12 if seg_len >= 12.0 else max(4, min(12, int(round(seg_len))))
            sb = _concat_live_rpc(
                "preview.storyboard",
                {"start": round(s0, 3), "end": round(s1, 3), "count": frames_per_sheet, "quality": 76},
                timeout=35.0,
            )
            if isinstance(sb, dict) and sb.get("data"):
                raw = base64.b64decode(sb["data"])
                ts_list = [float(t) for t in (sb.get("frames") or [])]
                header = f"Whole Video Sheet {idx + 1}/{req_sheets} · {_fmt_tc(s0)} – {_fmt_tc(s1)} ({len(ts_list)} shots)"
                annotated = _annotate_storyboard_sheet(raw, ts_list, sb.get("grid") or {}, header)
                saved = _cache_jpeg_bytes(annotated, prefix=f"concat_watch_s{idx + 1}")
                if saved:
                    sheet_paths.append(saved)
                    sheet_meta.append({
                        "sheet": idx + 1,
                        "range": [round(s0, 2), round(s1, 2)],
                        "frames": [round(t, 2) for t in ts_list],
                        "media": f"MEDIA:{saved}",
                    })

    # Also render a compact Media Bin Assets contact sheet if we have a free slot (max 4 native images)
    media_items = timeline.get("media") or timeline.get("bin") or []
    if isinstance(media_items, list) and media_items and len(sheet_paths) < 4:
        bin_sheet = _render_bin_assets_sheet(media_items)
        if bin_sheet:
            sheet_paths.append(bin_sheet)
            sheet_meta.append({"sheet": "media_bin", "media": f"MEDIA:{bin_sheet}"})

    # Full-timeline unified audio perception (transcript + beats + LUFS + silences + clipping)
    audio_summary: dict[str, Any] = {}
    if include_audio and span > 0.1:
        chunk_len = 70.0
        n_chunks = max(1, int((span + chunk_len - 0.01) // chunk_len))
        n_chunks = min(n_chunks, 4)
        chunks_out: list[dict[str, Any]] = []
        merged_transcript: list[dict[str, Any]] = []
        merged_beats: list[float] = []
        merged_silences: list[dict[str, Any]] = []
        merged_clips: list[float] = []
        bpm_vals: list[float] = []
        lufs_vals: list[float] = []

        for ci in range(n_chunks):
            a0 = req_start + ci * (span / n_chunks)
            a1 = req_end if ci == n_chunks - 1 else (req_start + (ci + 1) * (span / n_chunks))
            au = _concat_live_rpc(
                "audio.listen",
                {"start": round(a0, 3), "end": round(a1, 3), "transcribe": transcribe, "envelopeBins": 60},
                timeout=60.0,
            )
            if isinstance(au, dict) and au.get("ok") is not False:
                lufs = au.get("approxLufs") if au.get("approxLufs") is not None else (au.get("lufs") or au.get("integratedLufs"))
                bpm = au.get("estimatedBpm") or au.get("bpm")
                chunks_out.append({
                    "range": [round(a0, 2), round(a1, 2)],
                    "lufs": lufs,
                    "truePeakDb": au.get("truePeakDb") or au.get("peakDb"),
                    "bpm": bpm,
                    "audibleRatio": au.get("audibleRatio"),
                })
                if isinstance(bpm, (int, float)) and bpm > 0:
                    bpm_vals.append(float(bpm))
                if isinstance(lufs, (int, float)):
                    lufs_vals.append(float(lufs))
                for seg in (au.get("transcript") or au.get("segments") or []):
                    if isinstance(seg, dict):
                        merged_transcript.append(seg)
                for b in (au.get("beats") or []):
                    if isinstance(b, (int, float)):
                        merged_beats.append(round(float(b), 3))
                    elif isinstance(b, dict) and isinstance(b.get("time"), (int, float)):
                        merged_beats.append(round(float(b["time"]), 3))
                for sil in (au.get("silences") or []):
                    if isinstance(sil, dict):
                        merged_silences.append(sil)
                for cp in (au.get("clippingTimes") or au.get("clippingAt") or au.get("clipping") or []):
                    if isinstance(cp, (int, float)):
                        merged_clips.append(round(float(cp), 2))
                    elif isinstance(cp, dict) and "at" in cp:
                        merged_clips.append(round(float(cp["at"]), 2))

        audio_summary = {
            "range": [round(req_start, 2), round(req_end, 2)],
            "estimatedBpm": round(sum(bpm_vals) / len(bpm_vals), 1) if bpm_vals else None,
            "avgLufs": round(sum(lufs_vals) / len(lufs_vals), 1) if lufs_vals else None,
            "beatCount": len(merged_beats),
            "beatsSample": merged_beats[:80],
            "silences": merged_silences[:30],
            "clippingTimestamps": merged_clips[:25],
            "transcript": merged_transcript,
            "chunks": chunks_out,
        }

    # Compact timeline summary (keep all clip IDs, track IDs, ranges, media IDs, names)
    compact_timeline = {
        "projectName": status.get("projectName"),
        "projectPath": status.get("projectPath"),
        "resolution": status.get("resolution") or timeline.get("resolution"),
        "fps": status.get("fps") or timeline.get("fps"),
        "duration": round(duration, 3),
        "playhead": status.get("playhead"),
        "selection": status.get("selection"),
        "tracks": timeline.get("tracks") or [],
        "clips": timeline.get("clips") or [],
        "media": media_items,
    }

    payload = {
        "ok": True,
        "summary": (
            f"Watched full video '{compact_timeline['projectName']}' ({round(duration, 1)}s, "
            f"{len(sheet_paths)} annotated visual contact sheet(s) attached covering {_fmt_tc(req_start)}–{_fmt_tc(req_end)} + media bin, "
            f"{len(audio_summary.get('transcript') or [])} speech segment(s), "
            f"BPM={audio_summary.get('estimatedBpm')}, LUFS={audio_summary.get('avgLufs')})."
        ),
        "timeline": compact_timeline,
        "storyboards": sheet_meta,
        "audio": audio_summary,
    }
    text = json.dumps(payload, ensure_ascii=False)

    if sheet_paths:
        try:
            from tools.mcp_tool_content import _mcp_result_with_native_images
            return _mcp_result_with_native_images(text, sheet_paths)
        except Exception:
            pass
    return text


class ConcatTimerManager:
    """Manages wall-clock timers and event-driven Concat job-completion wakeups."""

    def __init__(self, on_fire: Callable[[dict[str, Any]], None], on_change: Callable[[list[dict[str, Any]]], None]):
        self._on_fire = on_fire
        self._on_change = on_change
        self._lock = threading.Lock()
        self._timers: dict[str, dict[str, Any]] = {}
        self._stop = threading.Event()
        self._started = False

    def start(self) -> None:
        if self._started:
            return
        self._started = True
        threading.Thread(target=self._clock_loop, name="concat-timer-clock", daemon=True).start()
        threading.Thread(target=self._live_event_loop, name="concat-timer-events", daemon=True).start()

    def stop(self) -> None:
        self._stop.set()

    def list_timers(self) -> list[dict[str, Any]]:
        now = time.time()
        with self._lock:
            out = []
            for t in self._timers.values():
                item = dict(t)
                if item.get("fire_at"):
                    item["remaining_seconds"] = max(0.0, round(item["fire_at"] - now, 1))
                out.append(item)
            return out

    def schedule(
        self,
        *,
        resume_prompt: str,
        after_seconds: Optional[float] = None,
        wait_for_job: Optional[str] = None,
        label: Optional[str] = None,
    ) -> dict[str, Any]:
        tid = f"tmr_{uuid.uuid4().hex[:8]}"
        now = time.time()
        if wait_for_job:
            kind = "job"
            fire_at = now + float(after_seconds) if after_seconds and after_seconds > 0 else None
            lbl = label or f"When {wait_for_job} finishes"
        else:
            kind = "delay"
            delay = max(1.0, min(3600.0, float(after_seconds or 10.0)))
            fire_at = now + delay
            lbl = label or f"In {int(round(delay))}s"
        entry = {
            "id": tid,
            "kind": kind,
            "wait_for_job": (wait_for_job or "").strip(),
            "fire_at": fire_at,
            "resume_prompt": resume_prompt.strip(),
            "label": lbl,
            "created_at": now,
        }
        with self._lock:
            self._timers[tid] = entry
        self._on_change(self.list_timers())
        return entry

    def cancel(self, timer_id: str) -> bool:
        removed = False
        with self._lock:
            if timer_id == "all":
                removed = bool(self._timers)
                self._timers.clear()
            elif timer_id in self._timers:
                del self._timers[timer_id]
                removed = True
        if removed:
            self._on_change(self.list_timers())
        return removed

    def _trigger(self, entry: dict[str, Any], reason: str) -> None:
        payload = dict(entry)
        payload["reason"] = reason
        self._on_change(self.list_timers())
        threading.Thread(target=self._on_fire, args=(payload,), daemon=True).start()

    def _clock_loop(self) -> None:
        while not self._stop.is_set():
            time.sleep(0.5)
            now = time.time()
            due: list[dict[str, Any]] = []
            with self._lock:
                for tid in list(self._timers.keys()):
                    t = self._timers[tid]
                    if t.get("fire_at") and now >= t["fire_at"]:
                        due.append(self._timers.pop(tid))
            for entry in due:
                self._trigger(entry, "timer_elapsed")

    def _live_event_loop(self) -> None:
        while not self._stop.is_set():
            if not CONCAT_LIVE_SOCK.exists():
                time.sleep(1.5)
                continue
            try:
                with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                    s.settimeout(2.0)
                    s.connect(str(CONCAT_LIVE_SOCK))
                    req = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "events.subscribe", "params": {}}) + "\n"
                    s.sendall(req.encode("utf-8"))
                    f = s.makefile("r", encoding="utf-8", errors="replace")
                    while not self._stop.is_set():
                        try:
                            line = f.readline()
                        except socket.timeout:
                            continue
                        if not line:
                            break
                        with suppress(Exception):
                            ev = json.loads(line)
                            if ev.get("method") == "job.done":
                                params = ev.get("params") or {}
                                job_id = str(params.get("id") or "")
                                job_kind = str(params.get("kind") or "")
                                self._match_job_done(job_id, job_kind)
            except Exception:
                time.sleep(1.5)

    def _match_job_done(self, job_id: str, job_kind: str) -> None:
        matched: list[dict[str, Any]] = []
        with self._lock:
            for tid in list(self._timers.keys()):
                t = self._timers[tid]
                if t.get("kind") != "job":
                    continue
                target = str(t.get("wait_for_job") or "").strip().lower()
                if not target or target in {"any", "all"} or target == job_id.lower() or target == job_kind.lower() or job_id.lower().startswith(target):
                    matched.append(self._timers.pop(tid))
        for entry in matched:
            self._trigger(entry, f"job_done:{job_id or job_kind}")


class ConcatChatStore:
    """Disk-backed persistent chat history for Concat (`~/.hermes/concat_chats/`)."""

    def __init__(self, base_dir: Path = CHATS_DIR):
        self._dir = base_dir
        self._dir.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()

    def _path_for(self, chat_id: str) -> Path:
        safe = "".join(c for c in chat_id if c.isalnum() or c in "-_")
        return self._dir / f"{safe}.json"

    def create_chat(self, project: str = "") -> dict[str, Any]:
        now = time.time()
        cid = f"chat_{int(now)}_{uuid.uuid4().hex[:6]}"
        return {
            "id": cid,
            "title": "New Chat",
            "project": project,
            "created_at": now,
            "updated_at": now,
            "llm_history": [],
            "ui_messages": [],
        }

    def save(self, chat: dict[str, Any]) -> None:
        # Only persist chats that have at least one message
        if not chat.get("ui_messages") and not chat.get("llm_history"):
            return
        with self._lock:
            chat["updated_at"] = time.time()
            target = self._path_for(str(chat["id"]))
            tmp = target.with_suffix(".json.tmp")
            tmp.write_text(json.dumps(chat, ensure_ascii=False, indent=1), encoding="utf-8")
            tmp.replace(target)

    def load(self, chat_id: str) -> Optional[dict[str, Any]]:
        with self._lock:
            p = self._path_for(chat_id)
            if not p.is_file():
                return None
            try:
                return json.loads(p.read_text(encoding="utf-8"))
            except Exception:
                return None

    def delete(self, chat_id: str) -> bool:
        with self._lock:
            p = self._path_for(chat_id)
            if p.is_file():
                with suppress(OSError):
                    p.unlink()
                return True
            return False

    def list_summaries(self, limit: int = 30) -> list[dict[str, Any]]:
        items: list[dict[str, Any]] = []
        with self._lock:
            for p in self._dir.glob("*.json"):
                try:
                    data = json.loads(p.read_text(encoding="utf-8"))
                    msgs = data.get("ui_messages") or []
                    if not msgs and not (data.get("llm_history") or []):
                        continue
                    items.append({
                        "id": str(data.get("id") or p.stem),
                        "title": str(data.get("title") or "Untitled Chat"),
                        "project": str(data.get("project") or ""),
                        "updated_at": float(data.get("updated_at") or p.stat().st_mtime),
                        "message_count": len(msgs),
                    })
                except Exception:
                    continue
        items.sort(key=lambda x: x["updated_at"], reverse=True)
        return items[:limit]


_GLOBAL_TIMER_MANAGER: Optional[ConcatTimerManager] = None


def _register_concat_builtin_tools(mgr: ConcatTimerManager) -> None:
    """Register `concat_watch_video` and `concat_schedule_wake` in Hermes's registry & TOOLSETS."""
    global _GLOBAL_TIMER_MANAGER
    _GLOBAL_TIMER_MANAGER = mgr
    try:
        from tools.registry import registry
        import toolsets

        # 1. Whole-video inspection tool (Plan + Agent modes)
        watch_schema = {
            "name": "concat_watch_video",
            "description": (
                "Watch and hear the ENTIRE open Concat video in ONE single call! "
                "Returns full timeline + media bin structure, 1–3 high-resolution annotated visual contact sheets "
                "with burned-in MM:SS.s timecodes covering 100% of the video (plus media bin visual thumbnails) "
                "attached natively for vision, AND full-timeline unified audio analysis (Whisper speech transcript "
                "with timestamps, BPM + beat timestamps, LUFS loudness, silences, and clipping spots). "
                "ALWAYS prefer this over calling preview_frame repeatedly to understand the video."
            ),
            "parameters": {
                "type": "object",
                "properties": {
                    "include_audio": {
                        "type": "boolean",
                        "description": "Include full-timeline audio analysis & beat detection (default true).",
                    },
                    "transcribe": {
                        "type": "boolean",
                        "description": "Run speech transcription across the full timeline (default true).",
                    },
                    "sheets": {
                        "type": "integer",
                        "description": "Optional number of timeline contact sheets (1-3; 0 = auto based on video length).",
                    },
                    "start": {
                        "type": "number",
                        "description": "Optional start second (defaults to 0.0 for full video).",
                    },
                    "end": {
                        "type": "number",
                        "description": "Optional end second (defaults to full timeline duration).",
                    },
                },
            },
        }
        registry.register(
            name="concat_watch_video",
            toolset="concat-watch",
            schema=watch_schema,
            handler=lambda args, **_kw: _run_watch_video(args or {}),
            check_fn=lambda: True,
        )
        toolsets.TOOLSETS["concat-watch"] = {
            "description": "Whole-video visual + audio + timeline inspection for Concat",
            "tools": ["concat_watch_video"],
            "includes": [],
        }

        # 2. Event-driven timers & job wakeups (Agent mode)
        timer_schema = {
            "name": "concat_schedule_wake",
            "description": (
                "Schedule an automatic event-driven wakeup for the Concat editor agent without polling. "
                "Specify either `wait_for_job` (e.g. 'export', 'cutout', 'enhance', 'stabilize', 'reverse', 'captions', 'speech', 'voice_isolate', or exact job ID) "
                "or `after_seconds` (wall-clock timer), plus `resume_prompt` describing what to do next when triggered."
            ),
            "parameters": {
                "type": "object",
                "properties": {
                    "resume_prompt": {
                        "type": "string",
                        "description": "Exact instruction to automatically resume editing when the timer or job fires.",
                    },
                    "wait_for_job": {
                        "type": "string",
                        "description": "Optional Concat background job kind or ID to wait for.",
                    },
                    "after_seconds": {
                        "type": "number",
                        "description": "Optional delay in seconds (for a timer, or fallback timeout when wait_for_job is set).",
                    },
                    "label": {
                        "type": "string",
                        "description": "Short label shown in Concat's Agent panel timer bar.",
                    },
                },
                "required": ["resume_prompt"],
            },
        }

        def _timer_handler(args: dict[str, Any], **_kwargs: Any) -> str:
            if _GLOBAL_TIMER_MANAGER is None:
                return json.dumps({"ok": False, "error": "timer manager unavailable"})
            resume = str(args.get("resume_prompt") or "").strip()
            if not resume:
                return json.dumps({"ok": False, "error": "resume_prompt is required"})
            entry = _GLOBAL_TIMER_MANAGER.schedule(
                resume_prompt=resume,
                after_seconds=args.get("after_seconds"),
                wait_for_job=args.get("wait_for_job"),
                label=args.get("label"),
            )
            return json.dumps({"ok": True, "timer": entry})

        registry.register(
            name="concat_schedule_wake",
            toolset="concat-timers",
            schema=timer_schema,
            handler=_timer_handler,
            check_fn=lambda: True,
        )
        toolsets.TOOLSETS["concat-timers"] = {
            "description": "Event-driven Concat job wakeups and timers",
            "tools": ["concat_schedule_wake"],
            "includes": [],
        }
    except Exception:
        pass


class ConcatAgentRuntime:
    """Dedicated Hermes agent runner for Concat's embedded AgentPane."""

    def __init__(self, daemon: Any):
        self._daemon = daemon
        self._turn_lock = threading.Lock()
        self._abort = threading.Event()
        self._active_agent: Any = None
        self._store = ConcatChatStore()
        self._current_chat: dict[str, Any] = self._restore_or_create_chat()
        self._model_override: Optional[dict[str, Any]] = None  # None => follow Hermes active model
        self._event_subs_lock = threading.Lock()
        self._event_subs: list[queue.Queue[dict[str, Any]]] = []
        self._last_mode = "agent"
        self._mcp_discovered = False
        self.timers = ConcatTimerManager(
            on_fire=self._on_timer_fired,
            on_change=lambda lst: self._broadcast({"type": "timers", "timers": lst}),
        )
        self.timers.start()
        _register_concat_builtin_tools(self.timers)

    def _restore_or_create_chat(self) -> dict[str, Any]:
        recent = self._store.list_summaries(limit=1)
        if recent:
            loaded = self._store.load(recent[0]["id"])
            if loaded:
                return loaded
        return self._store.create_chat()

    @property
    def _history(self) -> list[dict[str, str]]:
        return self._current_chat.setdefault("llm_history", [])

    def list_chats(self) -> dict[str, Any]:
        return {
            "ok": True,
            "current_id": self._current_chat["id"],
            "current_title": self._current_chat.get("title") or "New Chat",
            "messages": self._current_chat.get("ui_messages") or [],
            "chats": self._store.list_summaries(),
        }

    def load_chat(self, chat_id: str) -> dict[str, Any]:
        if self._active_agent is not None:
            self.interrupt()
        if chat_id == self._current_chat["id"]:
            return self.list_chats()
        loaded = self._store.load(chat_id)
        if not loaded:
            return {"ok": False, "error": f"Chat {chat_id} not found", "chats": self._store.list_summaries()}
        self._store.save(self._current_chat)
        self._current_chat = loaded
        return self.list_chats()

    def delete_chat(self, chat_id: str) -> dict[str, Any]:
        self._store.delete(chat_id)
        if self._current_chat["id"] == chat_id:
            self._current_chat = self._restore_or_create_chat()
        return self.list_chats()

    def reset_chat(self) -> dict[str, Any]:
        """Archive the current chat on disk (never lose it!) and start a fresh chat session."""
        self.interrupt()
        self._store.save(self._current_chat)
        st = _concat_live_rpc("live.status", {}, timeout=2.0) or {}
        proj = str(st.get("projectName") or "")
        self._current_chat = self._store.create_chat(project=proj)
        return self.list_chats()

    def subscribe_events(self) -> queue.Queue[dict[str, Any]]:
        q: queue.Queue[dict[str, Any]] = queue.Queue(maxsize=256)
        with self._event_subs_lock:
            self._event_subs.append(q)
        return q

    def unsubscribe_events(self, q: queue.Queue[dict[str, Any]]) -> None:
        with self._event_subs_lock:
            with suppress(ValueError):
                self._event_subs.remove(q)

    def _broadcast(self, ev: dict[str, Any]) -> None:
        with self._event_subs_lock:
            subs = list(self._event_subs)
        for q in subs:
            with suppress(queue.Full):
                q.put_nowait(ev)

    def _on_timer_fired(self, entry: dict[str, Any]) -> None:
        label = str(entry.get("label") or "Timer")
        reason = str(entry.get("reason") or "timer")
        resume_prompt = str(entry.get("resume_prompt") or "")
        self._broadcast({
            "type": "timer_fired",
            "id": entry.get("id"),
            "label": label,
            "reason": reason,
            "resume_prompt": resume_prompt,
        })
        if not resume_prompt:
            return
        full_prompt = f"[AUTO-WAKEUP: {label} ({reason})]\nResume task: {resume_prompt}"
        for ev in self.run_chat_stream(full_prompt, mode=self._last_mode, origin="timer"):
            self._broadcast(ev)

    def get_providers(self) -> dict[str, Any]:
        """Return active Hermes model + all connected Cloud API models for Concat's picker."""
        import hermes_ctl
        pdata = hermes_ctl.cmd_providers(["get"])
        active = pdata.get("active_llm") or {}
        keys = pdata.get("keys") or {}
        portals = pdata.get("portals") or {}
        active_model = str(active.get("model") or "")
        active_prov = str(active.get("provider") or "custom")
        active_is_local = bool(active.get("is_local"))

        options: list[dict[str, Any]] = [
            {
                "id": "follow_hermes",
                "label": f"Hermes Active ({active_model[:28]})" if active_model else "Hermes Active",
                "provider": active_prov,
                "model": active_model,
                "base_url": str(active.get("base_url") or ""),
                "is_local": active_is_local,
                "connected": True,
            }
        ]

        cloud_candidates = [
            ("kilo", "Kilo AI · Auto Fast", "kilo", "anthropic/claude-sonnet-4", "https://api.kilo.ai/api/gateway",
             bool((portals.get("kilo") or {}).get("signed_in") or (keys.get("KILO_API_KEY") or {}).get("has_key"))),
            ("nous", "Nous Portal · Hermes 4", "nous", "Hermes-4-70B", "",
             bool((portals.get("nous") or {}).get("signed_in"))),
            ("openai", "OpenAI · GPT-4o", "openai", "gpt-4o", "https://api.openai.com/v1",
             bool((keys.get("OPENAI_API_KEY") or {}).get("has_key"))),
            ("anthropic", "Anthropic · Claude Sonnet", "anthropic", "claude-sonnet-4-20250514", "",
             bool((keys.get("ANTHROPIC_API_KEY") or {}).get("has_key"))),
            ("gemini", "Gemini · 2.5 Flash (Audio+Vision)", "gemini", "gemini-2.5-flash", "",
             bool((keys.get("GEMINI_API_KEY") or {}).get("has_key") or (keys.get("GOOGLE_API_KEY") or {}).get("has_key"))),
            ("openrouter", "OpenRouter · Claude Sonnet", "openrouter", "anthropic/claude-sonnet-4", "https://openrouter.ai/api/v1",
             bool((keys.get("OPENROUTER_API_KEY") or {}).get("has_key"))),
            ("groq", "Groq · Llama 3.3 70B (Ultra Fast)", "groq", "llama-3.3-70b-versatile", "https://api.groq.com/openai/v1",
             bool((keys.get("GROQ_API_KEY") or {}).get("has_key"))),
        ]
        for cid, lbl, prov, model, base_url, connected in cloud_candidates:
            if connected:
                options.append({
                    "id": cid,
                    "label": lbl,
                    "provider": prov,
                    "model": model,
                    "base_url": base_url,
                    "is_local": False,
                    "connected": True,
                })

        selected_id = (self._model_override or {}).get("id") or "follow_hermes"
        selected_opt = next((o for o in options if o["id"] == selected_id), options[0])
        return {
            "ok": True,
            "selected_id": selected_opt["id"],
            "selected_label": selected_opt["label"],
            "is_local": bool(selected_opt.get("is_local")),
            "active_hermes": active,
            "options": options,
        }

    def set_model(self, choice_id: str, *, provider: str = "", model: str = "", base_url: str = "") -> dict[str, Any]:
        if not choice_id or choice_id == "follow_hermes":
            self._model_override = None
            return self.get_providers()
        info = self.get_providers()
        for opt in info["options"]:
            if opt["id"] == choice_id:
                self._model_override = dict(opt)
                return self.get_providers()
        if provider and model:
            self._model_override = {
                "id": choice_id,
                "label": f"{provider} · {model}",
                "provider": provider,
                "model": model,
                "base_url": base_url,
                "is_local": False,
                "connected": True,
            }
        return self.get_providers()

    def interrupt(self) -> dict[str, Any]:
        self._abort.set()
        ag = self._active_agent
        if ag is not None:
            with suppress(Exception):
                ag._interrupt_requested = True
            with suppress(Exception):
                ag.interrupt()
        return {"ok": True}

    def _effective_cfg(self, base_cfg: dict[str, Any]) -> tuple[dict[str, Any], str]:
        """Build an effective config dict using Hermes's active model or Concat's Cloud override."""
        cfg = json.loads(json.dumps(base_cfg, default=str))
        if self._model_override:
            ov = self._model_override
            m = dict(cfg.get("model") or {})
            prov = str(ov.get("provider") or "custom")
            m["provider"] = prov
            m["default"] = str(ov.get("model") or "")
            if ov.get("base_url"):
                m["base_url"] = ov["base_url"]
            else:
                m.pop("base_url", None)
            if m.get("api_key") == "local":
                m.pop("api_key", None)
            if prov == "kilo" and os.environ.get("KILO_API_KEY"):
                m["api_key"] = os.environ["KILO_API_KEY"]
            elif prov == "openai" and os.environ.get("OPENAI_API_KEY"):
                m["api_key"] = os.environ["OPENAI_API_KEY"]
            elif prov == "groq" and os.environ.get("GROQ_API_KEY"):
                m["api_key"] = os.environ["GROQ_API_KEY"]
            elif prov == "openrouter" and os.environ.get("OPENROUTER_API_KEY"):
                m["api_key"] = os.environ["OPENROUTER_API_KEY"]
            elif prov == "anthropic" and os.environ.get("ANTHROPIC_API_KEY"):
                m["api_key"] = os.environ["ANTHROPIC_API_KEY"]
            elif prov == "gemini" and (os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY")):
                m["api_key"] = os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY")
            m["supports_vision"] = True
            m.pop("context_length", None)
            cfg["model"] = m
        active_model = str((cfg.get("model") or {}).get("default") or "")
        return cfg, active_model

    def run_chat_stream(
        self,
        prompt: str,
        *,
        mode: str = "agent",
        attach_frame: bool = False,
        attach_selection: bool = False,
        attach_audio: bool = False,
        origin: str = "ui",
    ):
        """Session-isolated NDJSON generator for Concat's AgentPane."""
        from anid_daemon import _is_local_llm, _load_yaml_cfg, _strip_reasoning_tags, _sync_dotenv

        _sync_dotenv()
        mode = "plan" if mode == "plan" else "agent"
        self._last_mode = mode
        t0 = time.monotonic()
        t_first: list[float] = []
        tok_count = [0]
        iter_used = [0]
        last_stat_t = [0.0]

        base_cfg = _load_yaml_cfg()
        cfg, active_model = self._effective_cfg(base_cfg)

        if _is_local_llm(cfg) and not self._daemon._ensure_local_llm_running(need_vision=True):
            yield {"type": "error", "error": "Local LLM server is not running. Switch to a Cloud API model in the Agent header for fastest editing."}
            return

        # Persist the user prompt IMMEDIATELY so follow-up turns NEVER forget even if stopped/errored
        st_snapshot = _concat_live_rpc("live.status", {}, timeout=3.0) if (attach_selection or not self._current_chat.get("project")) else None
        if isinstance(st_snapshot, dict) and st_snapshot.get("projectName"):
            self._current_chat["project"] = str(st_snapshot["projectName"])
        if not self._current_chat.get("ui_messages"):
            clean_title = " ".join(prompt.strip().split())[:52]
            if clean_title:
                self._current_chat["title"] = clean_title
        prior_history = list(self._history[-14:])
        self._current_chat.setdefault("ui_messages", []).append({
            "role": "user",
            "text": prompt,
            "thinking": "",
            "tools": "",
            "steps_log": "",
            "is_error": False,
        })
        self._history.append({"role": "user", "content": prompt})
        self._store.save(self._current_chat)

        # Mark an automatic undo checkpoint before any mutating turn
        ckpt_name = f"turn_{int(time.time())}"
        ckpt_depth = None
        if mode != "plan":
            res_ck = _concat_live_rpc("checkpoint.mark", {"name": ckpt_name})
            if isinstance(res_ck, dict) and res_ck.get("ok"):
                ckpt_depth = res_ck.get("undoDepth")
                yield {"type": "checkpoint", "name": ckpt_name, "undoDepth": ckpt_depth}

        # Lightweight context notes (never force single-frame calls unless user explicitly enabled +Frame!)
        ctx_notes: list[str] = []
        if attach_selection and isinstance(st_snapshot, dict) and st_snapshot.get("ok") is not False:
            ctx_notes.append(
                f"[Current Concat State] project={st_snapshot.get('projectName')} "
                f"playhead={st_snapshot.get('playhead')}s duration={st_snapshot.get('duration')}s "
                f"selection={st_snapshot.get('selection')}"
            )
        if attach_frame:
            ctx_notes.append("[User explicitly attached +Frame: inspect the exact current playhead frame via preview_frame(grid=true).]")
        if attach_audio:
            ctx_notes.append("[User explicitly attached +Listen: include full audio analysis & transcription.]")
        effective_prompt = ("\n".join(ctx_notes) + "\n\n" + prompt) if ctx_notes else prompt

        ev_queue: queue.Queue[Optional[dict[str, Any]]] = queue.Queue()
        reply_acc: list[str] = []
        think_acc: list[str] = []
        steps_recorded: list[dict[str, Any]] = []
        tool_started_at: dict[str, float] = {}

        def _summarize_args(name: str, args: Any) -> str:
            if not isinstance(args, dict) or not args:
                return ""
            if "steps" in args and isinstance(args["steps"], list):
                return f"{len(args['steps'])} atomic steps"
            parts: list[str] = []
            for k in ("action", "tool", "query", "id", "clipId", "at", "start", "end", "count", "sheets", "grid", "transcribe", "name"):
                if k in args and args[k] not in (None, "", []):
                    s = str(args[k])
                    if len(s) > 28:
                        s = s[:25] + "…"
                    parts.append(f"{k}={s}")
                if len(parts) >= 3:
                    break
            return ", ".join(parts)

        def _summarize_result(res: Any) -> str:
            if res is None:
                return "ok"
            if isinstance(res, dict) and res.get("_multimodal"):
                res = res.get("text_summary") or ""
            if isinstance(res, dict):
                if res.get("error"):
                    return f"error: {str(res['error'])[:80]}"
                if res.get("summary"):
                    return str(res["summary"])[:95]
                if "applied" in res:
                    return f"applied={res['applied']}"
                if "lufs" in res or "bpm" in res or "estimatedBpm" in res:
                    bits = []
                    if res.get("lufs") is not None:
                        bits.append(f"LUFS {res['lufs']}")
                    bpm = res.get("bpm") or res.get("estimatedBpm")
                    if bpm is not None:
                        bits.append(f"BPM {bpm}")
                    if isinstance(res.get("silences"), list):
                        bits.append(f"{len(res['silences'])} silences")
                    return " · ".join(bits) or "analyzed"
                if "projectName" in res:
                    return str(res["projectName"])[:60]
                if "bytes" in res:
                    return f"{int(res['bytes']) // 1024} KB"
                return "ok"
            txt = str(res).strip()
            if txt.startswith("{"):
                with suppress(Exception):
                    return _summarize_result(json.loads(txt))
            if "MEDIA:" in txt:
                return "image captured"
            return txt.splitlines()[0][:85] if txt else "ok"

        def _push_stat() -> None:
            now = time.monotonic()
            if now - last_stat_t[0] < 0.25:
                return
            last_stat_t[0] = now
            dt = max(0.05, now - (t_first[0] if t_first else t0))
            ev_queue.put({
                "type": "stats",
                "tok_s": round(tok_count[0] / dt, 1) if tok_count[0] else 0.0,
                "elapsed_s": round(now - t0, 1),
                "iterations": iter_used[0],
            })

        def _on_thinking(delta: str) -> None:
            if not delta or self._abort.is_set():
                return
            think_acc.append(delta)
            ev_queue.put({"type": "reasoning", "text": delta})

        def _on_token(delta: str) -> None:
            if not delta or self._abort.is_set():
                return
            if not t_first:
                t_first.append(time.monotonic())
            tok_count[0] += max(1, len(delta) // 4)
            reply_acc.append(delta)
            ev_queue.put({"type": "delta", "text": delta})
            _push_stat()

        def _on_tool_start(call_id: str, tool_name: str, display_args: Any = None) -> None:
            # Clear pre-tool narration filler so the final reply only shows the clean answer/plan
            if reply_acc:
                reply_acc.clear()
                ev_queue.put({"type": "clear_stream_text"})
            iter_used[0] += 1
            cid = str(call_id or f"step_{iter_used[0]}")
            tool_started_at[cid] = time.monotonic()
            args_sum = _summarize_args(tool_name, display_args)
            short = tool_name.removeprefix("mcp__concat__").removeprefix("mcp__concat_ro__")
            steps_recorded.append({
                "id": cid,
                "name": short,
                "args": args_sum,
                "status": "running",
                "duration": "",
                "result": "",
            })
            ev_queue.put({
                "type": "tool",
                "call_id": cid,
                "name": tool_name,
                "args_summary": args_sum,
                "input": display_args or {},
            })
            ev_queue.put({
                "type": "budget",
                "used": iter_used[0],
                "max": CONCAT_MAX_ITERATIONS,
            })

        def _on_tool_complete(call_id: str, tool_name: str, result: Any = None, **_kwargs: Any) -> None:
            is_err = False
            if isinstance(result, dict):
                is_err = bool(result.get("error") or result.get("is_error") or result.get("success") is False)
            elif isinstance(result, str) and result.strip().startswith("{"):
                with suppress(Exception):
                    obj = json.loads(result)
                    is_err = bool(obj.get("error") or obj.get("is_error") or obj.get("success") is False)
            cid = str(call_id or "")
            dur = round(time.monotonic() - tool_started_at.pop(cid, time.monotonic()), 2)
            res_sum = _summarize_result(result)
            for s in reversed(steps_recorded):
                if (cid and s["id"] == cid) or s["status"] == "running":
                    s["status"] = "error" if is_err else "done"
                    s["duration"] = f"{dur:.1f}s" if dur >= 0.05 else f"{int(dur * 1000)}ms"
                    s["result"] = res_sum
                    break
            ev_queue.put({
                "type": "tool_done",
                "call_id": cid,
                "name": tool_name,
                "is_error": is_err,
                "duration_s": dur,
                "result_summary": res_sum,
            })
            if tool_name == "concat_schedule_wake":
                ev_queue.put({"type": "timers", "timers": self.timers.list_timers()})

        def _on_progress(event_type: Any, tool_name: Optional[str] = None, preview: Optional[str] = None, _args: Any = None, **kwargs: Any) -> None:
            if not isinstance(event_type, str) or not event_type.startswith("subagent."):
                return
            ev_queue.put({
                "type": "subagent",
                "event": event_type,
                "subagent_id": str(kwargs.get("subagent_id") or ""),
                "goal": str(kwargs.get("goal") or ""),
                "tool": str(tool_name or ""),
                "status": str(kwargs.get("status") or ""),
                "preview": str(preview or ""),
            })

        def _format_steps_log() -> str:
            lines = []
            for i, s in enumerate(steps_recorded, 1):
                ic = "✓" if s["status"] == "done" else ("✕" if s["status"] == "error" else "●")
                line = f"{i}. {ic} {s['name']}"
                if s["args"]:
                    line += f"({s['args']})"
                if s["duration"]:
                    line += f"  [{s['duration']}]"
                if s["result"]:
                    line += f"  →  {s['result']}"
                lines.append(line)
            return "\n".join(lines)

        self._abort.clear()
        yield {
            "type": "turn_start",
            "mode": mode,
            "model": active_model,
            "origin": origin,
            "chat_id": self._current_chat["id"],
            "chat_title": self._current_chat.get("title") or "New Chat",
            "max_iterations": CONCAT_MAX_ITERATIONS,
            "timers": self.timers.list_timers(),
        }

        def _worker() -> None:
            prev_max_img = os.environ.get("HERMES_MAX_INLINE_TOOL_IMAGES")
            prev_active_model = os.environ.get("HERMES_ACTIVE_MODEL")
            os.environ["HERMES_MAX_INLINE_TOOL_IMAGES"] = "4"
            os.environ["HERMES_ACTIVE_MODEL"] = active_model
            acquired = self._turn_lock.acquire(timeout=3.0)
            saved_reply = False
            try:
                from run_agent import AIAgent
                _register_concat_builtin_tools(self.timers)
                if not self._mcp_discovered:
                    self._mcp_discovered = True
                    with suppress(Exception):
                        from tools.mcp_tool_discovery import discover_mcp_tools
                        discover_mcp_tools()

                if mode == "plan":
                    toolsets = ["concat-watch", "mcp-concat_ro", "web", "delegation", "memory"]
                    sys_prompt = CONCAT_PLAN_SYSTEM_PROMPT
                else:
                    toolsets = ["concat-watch", "concat-timers", "mcp-concat", "web", "delegation", "terminal", "file", "memory"]
                    sys_prompt = CONCAT_AGENT_SYSTEM_PROMPT

                model_cfg = cfg.get("model") or {}
                prov = str(model_cfg.get("provider") or "custom")
                base_url = model_cfg.get("base_url") or None
                api_key = model_cfg.get("api_key") or ("local" if _is_local_llm(cfg) else None)

                sub_creds, _ = self._daemon._resolve_orchestrator_subagent_cfg(base_cfg)

                from hermes_cli.fallback_config import get_fallback_chain
                fallback_chain = get_fallback_chain(base_cfg) or None
                agent_cfg = base_cfg.get("agent") or {}
                reasoning_effort = str(agent_cfg.get("reasoning_effort") or "medium").lower()

                agent = AIAgent(
                    model=active_model or "",
                    provider=prov,
                    base_url=base_url,
                    api_key=api_key,
                    fallback_model=fallback_chain,
                    enabled_toolsets=toolsets,
                    disabled_toolsets=["tts"],
                    max_iterations=CONCAT_MAX_ITERATIONS,
                    ephemeral_system_prompt=sys_prompt,
                    reasoning_config={"effort": reasoning_effort} if reasoning_effort in {"low", "medium", "high"} else None,
                    stream_delta_callback=_on_token,
                    reasoning_callback=_on_thinking,
                    tool_start_callback=_on_tool_start,
                    tool_complete_callback=_on_tool_complete,
                    tool_progress_callback=_on_progress,
                    quiet_mode=True,
                )
                agent._delegation_inline = True
                agent._subagent_engine = "api"
                if sub_creds:
                    agent._delegate_credentials_cfg = sub_creds
                agent._interrupt_requested = False
                agent._skip_mcp_refresh = True
                self._active_agent = agent

                res = agent.run_conversation(
                    user_message=effective_prompt,
                    conversation_history=prior_history or None,
                ) or {}

                elapsed = round(time.monotonic() - t0, 2)
                raw_final = str(res.get("final_response") or "".join(reply_acc)).strip()
                final_txt = _strip_reasoning_tags(raw_final) or "".join(reply_acc).strip()
                if self._abort.is_set() and not final_txt:
                    final_txt = "(Stopped by user)"
                if not reply_acc and final_txt:
                    _on_token(final_txt)

                est_tokens = max(tok_count[0], len(final_txt) // 4)
                dt = max(0.05, time.monotonic() - (t_first[0] if t_first else t0))
                tok_s = round(est_tokens / dt, 1) if est_tokens else 0.0
                thinking_txt = "".join(think_acc).strip()[-8000:]
                steps_log = _format_steps_log()
                step_n = len(steps_recorded)
                stats_str = f"{tok_s:.0f} tok/s · {elapsed:.1f}s" if tok_s > 0 else f"{elapsed:.1f}s"
                tools_badge = (
                    f"{step_n} {'step' if step_n == 1 else 'steps'} · {stats_str}"
                    if step_n
                    else stats_str
                )

                # Always persist assistant message & LLM history (even if interrupted!)
                self._history.append({"role": "assistant", "content": final_txt[:12000]})
                if len(self._history) > 28:
                    self._current_chat["llm_history"] = self._history[-28:]
                self._current_chat.setdefault("ui_messages", []).append({
                    "role": "assistant",
                    "text": final_txt,
                    "thinking": thinking_txt,
                    "tools": tools_badge,
                    "steps_log": steps_log,
                    "is_error": False,
                })
                self._store.save(self._current_chat)
                saved_reply = True

                ev_queue.put({
                    "type": "done",
                    "text": final_txt,
                    "thinking": thinking_txt,
                    "interrupted": self._abort.is_set(),
                    "checkpoint": ckpt_name,
                    "undoDepth": ckpt_depth,
                    "chats": self._store.list_summaries(),
                    "stats": {
                        "tok_s": tok_s,
                        "gen_tokens": est_tokens,
                        "elapsed_s": elapsed,
                        "iterations": iter_used[0],
                        "max_iterations": CONCAT_MAX_ITERATIONS,
                    },
                })
            except Exception as exc:
                err_str = str(exc)
                if not saved_reply:
                    self._history.append({"role": "assistant", "content": f"[Error during turn: {err_str}]"})
                    self._current_chat.setdefault("ui_messages", []).append({
                        "role": "assistant",
                        "text": err_str,
                        "thinking": "".join(think_acc).strip()[-4000:],
                        "tools": f"{len(steps_recorded)} steps" if steps_recorded else "",
                        "steps_log": _format_steps_log(),
                        "is_error": True,
                    })
                    self._store.save(self._current_chat)
                ev_queue.put({"type": "error", "error": err_str, "chats": self._store.list_summaries()})
            finally:
                self._active_agent = None
                if acquired:
                    self._turn_lock.release()
                if prev_max_img is None:
                    os.environ.pop("HERMES_MAX_INLINE_TOOL_IMAGES", None)
                else:
                    os.environ["HERMES_MAX_INLINE_TOOL_IMAGES"] = prev_max_img
                if prev_active_model is None:
                    os.environ.pop("HERMES_ACTIVE_MODEL", None)
                else:
                    os.environ["HERMES_ACTIVE_MODEL"] = prev_active_model
                ev_queue.put(None)

        threading.Thread(target=_worker, name="concat-agent-turn", daemon=True).start()
        while True:
            ev = ev_queue.get()
            if ev is None:
                break
            yield ev
