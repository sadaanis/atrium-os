#!/usr/bin/env python3
"""Persistent low-latency background daemon for Anid (Assistant).

Keeps wakeword spotter, hot Sherpa STT, and hot Sherpa TTS resident in memory,
drives clean 44.1/48kHz -> 16kHz VAD audio capture, streams LLM clauses on
punctuation straight to TTS (skipping Markdown/tables), announces tool calls,
publishes live state to Dynamic Island, and hosts a persistent system tray icon.
"""

from __future__ import annotations

import json
import os
import queue
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from contextlib import suppress
from pathlib import Path
from typing import Any, Optional

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
HERMES_AGENT = HERMES_HOME / "hermes-agent"
if str(Path(__file__).parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).parent))
if str(HERMES_AGENT) not in sys.path:
    sys.path.insert(0, str(HERMES_AGENT))

# Prevent OpenMP / OpenBLAS / ONNX Runtime worker thread spinlocks from pegging CPU cores at idle
os.environ.setdefault("OMP_WAIT_POLICY", "PASSIVE")
os.environ.setdefault("GOMP_SPINCOUNT", "0")
os.environ.setdefault("OMP_NUM_THREADS", "1")
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("MKL_NUM_THREADS", "1")
os.environ.setdefault("ORT_DISABLE_SPIN_CONTROL", "1")
# Keep interactive desktop turns from hanging silently for 15-30m on stalled sockets
os.environ.setdefault("HERMES_STREAM_READ_TIMEOUT", "60")
os.environ.setdefault("HERMES_LOCAL_STREAM_STALE_TIMEOUT", "180")

with suppress(Exception):
    import hermes_bootstrap  # noqa: F401
import importlib.util as _ilu
if _ilu.find_spec("numpy") is None or _ilu.find_spec("sherpa_onnx") is None or _ilu.find_spec("ruamel") is None:
    _candidates = sorted(
        (HERMES_HOME / "installs").glob("*/environments/*/venv/lib/python*/site-packages"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    ) + sorted(Path("/opt/anid-hermes-venv/lib").glob("python*/site-packages"))
    for _sp in _candidates:
        if (_sp / "numpy").is_dir() and (_sp / "sherpa_onnx").is_dir() and str(_sp) not in sys.path:
            sys.path.append(str(_sp))
            break

import numpy as np

# Tag PortAudio/ALSA capture in PipeWire cleanly so privacy mic indicator
# ignores background wakeword monitoring while still warning for real apps.
os.environ.setdefault(
    "PIPEWIRE_PROPS",
    "application.name=AnidWakeword application.id=anid.wakeword node.description=AnidWakeword node.latency=2048/48000",
)

_IPC_POKE_SEM = threading.Semaphore(4)


def _spawn_reaped(cmd: list[str]) -> None:
    if not _IPC_POKE_SEM.acquire(blocking=False):
        return

    def _runner() -> None:
        try:
            with suppress(Exception):
                proc = subprocess.Popen(
                    cmd,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
                proc.wait(timeout=8)
        finally:
            _IPC_POKE_SEM.release()

    threading.Thread(target=_runner, daemon=True).start()

import sounddevice as sd
from ruamel.yaml import YAML

RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
SOCK_PATH = RUNTIME_DIR / "anid-assistant.sock"
PID_FILE = HERMES_HOME / "state" / "anid-daemon.pid"
STATE_FILE = RUNTIME_DIR / "anid-state.json"
ENGINE_META_PATH = HERMES_HOME / "state" / "llm-engine.json"
LLM_CTL_SCRIPT = Path.home() / ".local" / "bin" / "anidos-hermes-llm"
TRAY_SCRIPT = Path(__file__).with_name("anid_tray.py")
CTL_SCRIPT = Path(__file__).with_name("hermes_ctl.py")
CONFIG_PATH = HERMES_HOME / "config.yaml"
LOCAL_ENV_PATH = HERMES_HOME / "local_llm.env"
ENV_FILE_PATH = HERMES_HOME / ".env"


def _sync_dotenv() -> None:
    """Load ~/.hermes/.env credentials into os.environ so cloud LLM/STT/TTS keys apply immediately."""
    if not ENV_FILE_PATH.is_file():
        return
    try:
        for raw in ENV_FILE_PATH.read_text(encoding="utf-8").splitlines():
            s = raw.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            k, v = s.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if v:
                os.environ[k] = v
            elif k in os.environ and v == "":
                os.environ.pop(k, None)
    except Exception:
        pass


_sync_dotenv()

TOOL_ANNOUNCEMENTS = {
    "screen_vision": "I'm looking at your screen now.",
    "screen_control": "I'm controlling the screen.",
    "screen_annotate": "I'm highlighting that on your screen.",
    "clicky_annotate_ui": "I'm pointing that out on your screen.",
    "clicky_walkthrough": "Let's walk through it step by step.",
    "clicky_demo_cursor": "Watch closely, I'll show you.",
    "clicky_inspect_screen": "Checking your screen now.",
    "clicky_desktop_action": "Applying that for you now.",
    "web_search": "I'll search the web.",
    "web_extract": "I'm reading that webpage.",
    "terminal": "Running a command now.",
    "process_manage": "Checking running processes.",
    "memory": "Updating my memory.",
    "anidos_system": "Updating system settings.",
    "anidos_clipboard": "Checking your clipboard.",
    "read_file": "Reading that file.",
    "write_file": "Writing that file.",
    "patch": "Updating the file.",
    "search_files": "Searching files.",
    "mcp__spicetify__spotify_search": "Searching Spotify.",
    "mcp__spicetify__spotify_play_search": "Finding and playing that on Spotify.",
    "mcp__spicetify__spotify_play_uri": "Playing that on Spotify.",
    "mcp__spicetify__spotify_playback": "Controlling Spotify playback.",
    "mcp__spicetify__spotify_status": "Checking Spotify status.",
    "mcp__spicetify__spotify_playlists": "Checking your Spotify playlists.",
    "mcp__spicetify__spotify_liked": "Checking your liked songs.",
    "mcp__spicetify__spotify_queue": "Checking your Spotify queue.",
    "mcp__spicetify__spotify_launch": "Launching Spotify.",
}

_REASONING_TAG_PAIRS = tuple((f"<{t}>", f"</{t}>") for t in ("think", "thought", "thinking", "reasoning"))
_REASONING_STRIP_RE = re.compile(r"<(?:think|thought|thinking|reasoning)>[\s\S]*?(?:</(?:think|thought|thinking|reasoning)>|$)", re.I)
_ANSWER_WRAP_RE = re.compile(r"</?answer>", re.I)


def _strip_reasoning_tags(text: str) -> str:
    """Remove any <think>/<thought>/<thinking>/<reasoning> blocks and <answer> wrappers cleanly."""
    if not text:
        return ""
    s = _REASONING_STRIP_RE.sub("", text)
    s = _ANSWER_WRAP_RE.sub("", s)
    return s.strip()


def _find_earliest_tag(buf: str, tags: tuple[str, ...]) -> tuple[int, int]:
    """Return (index, tag_len) of earliest tag occurrence in buf (case-insensitive), or (-1, 0)."""
    low = buf.lower()
    best_i = -1
    best_len = 0
    for tag in tags:
        idx = low.find(tag)
        if idx != -1 and (best_i == -1 or idx < best_i):
            best_i = idx
            best_len = len(tag)
    return best_i, best_len


def _active_tts_provider_name() -> str:
    try:
        tts_cfg = (_load_yaml_cfg().get("tts") or {})
        return str(tts_cfg.get("provider") or "").strip().lower()
    except Exception:
        return ""


def strip_markdown_for_tts(text: str, preserve_tags: Optional[bool] = None) -> str:
    """Remove Markdown formatting, LaTeX equations, code blocks, tables, and URLs cleanly before speech.

    When ``preserve_tags`` is True (or active TTS provider is ``fish`` / ``omnivoice``),
    standalone ``[tag]`` markers (e.g. ``[laughter]``, ``[happy]``, ``[sigh]``) are preserved.
    """
    if not text:
        return ""
    if preserve_tags is None:
        preserve_tags = _active_tts_provider_name() in ("fish", "omnivoice")
    # Strip complete or unclosed <think>/<thought>/<thinking>/<reasoning> blocks
    s = _REASONING_STRIP_RE.sub(" ", text)
    # Strip fenced code blocks completely
    s = re.sub(r"```[\s\S]*?(?:```|$)", " ", s)
    # Strip LaTeX math delimiters/blocks cleanly so Sherpa/Kokoro never crashes on \[ or a^2
    s = re.sub(r"\$\$[\s\S]*?\$\$", " ", s)
    s = re.sub(r"\\\[[\s\S]*?\\\]", " ", s)
    s = re.sub(r"\\\([\s\S]*?\\\)", " ", s)
    lines: list[str] = []
    for raw in s.splitlines():
        st = raw.strip()
        # Skip Markdown tables & horizontal rules
        if not st or st.startswith("|") or re.match(r"^[:|\-\s]{3,}$", st):
            continue
        # Strip headings, blockquotes, list bullets
        st = re.sub(r"^#{1,6}\s+", "", st)
        st = re.sub(r"^>\s*", "", st)
        st = re.sub(r"^[-*+•]\s+", "", st)
        st = re.sub(r"^\d+\.\s+", "", st)
        lines.append(st)
    s = " ".join(lines)
    # Strip images & links -> keep alt/link label
    s = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", s)
    s = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", s)
    # Strip raw URLs
    s = re.sub(r"https?://\S+", "", s)
    # Strip inline math/code/LaTeX commands and symbol clutter
    s = re.sub(r"\\[A-Za-z]+", " ", s)
    s = re.sub(r"(\d+)\s*%", r"\1 percent", s)
    if preserve_tags:
        saved_tags: list[str] = []

        def _stash_tag(m: re.Match[str]) -> str:
            token = f" XTTSTAG{len(saved_tags)}X "
            saved_tags.append(m.group(0))
            return token

        s = re.sub(r"\[[^\]\n]{1,64}\]", _stash_tag, s)
        s = re.sub(r"[`*_~\\\[\]{}^$]+", " ", s)
        for i, orig in enumerate(saved_tags):
            s = s.replace(f"XTTSTAG{i}X", orig)
    else:
        s = re.sub(r"[`*_~\\\[\]{}^$]+", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    # Must contain pronounceable alphanumeric words
    if not re.search(r"[A-Za-z0-9]", s):
        return ""
    return s


class ClauseStreamer:
    """Buffers streaming tokens, skips <think>/code/tables, and emits natural punctuation clauses."""

    _CLAUSE_RE = re.compile(r"([.!?;\n]|:\s)")

    def __init__(self, emit_cb, preserve_tags: Optional[bool] = None):
        self.emit_cb = emit_cb
        self.preserve_tags = preserve_tags
        self._buf = ""
        self._in_think = False
        self._think_close = "</think>"
        self._in_code = False

    def feed(self, delta: str) -> None:
        if not delta:
            return
        self._buf += delta
        while True:
            # Handle <think>/<thought>/<thinking>/<reasoning> blocks
            if not self._in_think:
                open_tags = tuple(o for o, _ in _REASONING_TAG_PAIRS)
                t_start, t_len = _find_earliest_tag(self._buf, open_tags)
                if t_start != -1:
                    self._process_visible(self._buf[:t_start])
                    matched_open = self._buf[t_start:t_start + t_len].lower()
                    self._think_close = matched_open.replace("<", "</", 1)
                    self._buf = self._buf[t_start + t_len:]
                    self._in_think = True
                    continue
            else:
                t_end = self._buf.lower().find(self._think_close)
                if t_end == -1:
                    if len(self._buf) > 16:
                        self._buf = self._buf[-16:]
                    return
                self._buf = self._buf[t_end + len(self._think_close):]
                self._in_think = False
                continue

            # Hold back trailing partial "<" tag or backticks so "<thought>"/"<think>" or "```" never leaks
            cut = len(self._buf)
            lt = self._buf.rfind("<")
            if lt != -1 and len(self._buf) - lt <= 12:
                cut = min(cut, lt)
            if self._buf.endswith("`") or self._buf.endswith("``"):
                cut = min(cut, len(self._buf) - (2 if self._buf.endswith("``") else 1))
            if cut > 0:
                self._process_visible(self._buf[:cut])
                self._buf = self._buf[cut:]
            return

    def _process_visible(self, chunk: str) -> None:
        if not chunk:
            return
        if not hasattr(self, "_vis_buf"):
            self._vis_buf = ""
        self._vis_buf += chunk

        # Toggle fenced code blocks cleanly
        while True:
            if not self._in_code:
                idx = self._vis_buf.find("```")
                if idx != -1:
                    self._flush_clauses(self._vis_buf[:idx], final=True)
                    self._vis_buf = self._vis_buf[idx + 3:]
                    self._in_code = True
                    continue
                self._vis_buf = self._flush_clauses(self._vis_buf, final=False)
                break
            else:
                idx = self._vis_buf.find("```")
                if idx == -1:
                    self._vis_buf = self._vis_buf[-4:] if len(self._vis_buf) > 4 else self._vis_buf
                    break
                self._vis_buf = self._vis_buf[idx + 3:]
                self._in_code = False

    def _flush_clauses(self, text: str, final: bool = False) -> str:
        rem = text
        while True:
            nl = rem.find("\n")
            if nl != -1:
                line = rem[:nl].strip()
                rem = rem[nl + 1:]
                # Skip table lines immediately
                if line.startswith("|") or re.match(r"^[:|\-\s]{3,}$", line):
                    continue
                clean = strip_markdown_for_tts(line, preserve_tags=self.preserve_tags)
                if clean:
                    self.emit_cb(clean)
                continue

            # Line in progress: wait if starting like a Markdown table row or code fence
            st = rem.lstrip()
            if st.startswith("|"):
                return rem
            m = self._CLAUSE_RE.search(rem)
            if not m:
                break
            end = m.end()
            candidate = rem[:end].strip()
            # Avoid splitting "1." or tiny abbreviations prematurely unless final
            if len(strip_markdown_for_tts(candidate, preserve_tags=self.preserve_tags)) < 18:
                # Look for later punctuation if buffer gets longer
                m2 = self._CLAUSE_RE.search(rem, end)
                if not m2:
                    break
                end = m2.end()
                candidate = rem[:end].strip()
            clean = strip_markdown_for_tts(candidate, preserve_tags=self.preserve_tags)
            rem = rem[end:]
            if clean:
                self.emit_cb(clean)

        if final and rem.strip() and not rem.lstrip().startswith("|"):
            clean = strip_markdown_for_tts(rem, preserve_tags=self.preserve_tags)
            if clean:
                self.emit_cb(clean)
            return ""
        return rem

    def finish(self) -> None:
        if not self._in_think and not self._in_code:
            self._process_visible(self._buf)
            vis = getattr(self, "_vis_buf", "")
            self._flush_clauses(vis, final=True)
        self._buf = ""
        self._vis_buf = ""


def _load_yaml_cfg() -> dict[str, Any]:
    if not CONFIG_PATH.is_file():
        return {}
    try:
        y = YAML()
        with CONFIG_PATH.open("r", encoding="utf-8") as f:
            return dict(y.load(f) or {})
    except Exception:
        return {}


def _read_local_env() -> dict[str, str]:
    vals: dict[str, str] = {}
    if not LOCAL_ENV_PATH.is_file():
        return vals
    for raw in LOCAL_ENV_PATH.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        vals[k.strip()] = v.strip().strip('"').strip("'")
    return vals


def _write_local_env(values: dict[str, str]) -> None:
    LOCAL_ENV_PATH.parent.mkdir(parents=True, exist_ok=True)
    lines = ["# Managed by Atrium AI"] + [
        f'{k}="{v}"' for k, v in values.items() if v is not None
    ]
    tmp = LOCAL_ENV_PATH.with_suffix(".env.tmp")
    tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.replace(tmp, LOCAL_ENV_PATH)


def _read_engine_meta() -> dict[str, Any]:
    if not ENGINE_META_PATH.is_file():
        return {}
    try:
        data = json.loads(ENGINE_META_PATH.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _active_local_engine() -> str:
    meta_eng = str(_read_engine_meta().get("engine") or "").strip().lower()
    if meta_eng in {"prism-llama", "vllm-cpp"}:
        return meta_eng
    env_eng = str(_read_local_env().get("HERMES_LLM_ENGINE") or "prism-llama").strip().lower()
    return env_eng if env_eng in {"prism-llama", "vllm-cpp"} else "prism-llama"


_CLOUD_SUBAGENT_PROVIDERS = {
    "openai-api": ("openai-api", "OPENAI_API_KEY", "https://api.openai.com/v1"),
    "anthropic": ("anthropic", "ANTHROPIC_API_KEY", "https://api.anthropic.com"),
    "gemini": ("gemini", "GEMINI_API_KEY", "https://generativelanguage.googleapis.com/v1beta"),
    "openrouter": ("openrouter", "OPENROUTER_API_KEY", "https://openrouter.ai/api/v1"),
    "xai": ("xai", "XAI_API_KEY", "https://api.x.ai/v1"),
    "groq": ("custom", "GROQ_API_KEY", "https://api.groq.com/openai/v1"),
    "deepseek": ("deepseek", "DEEPSEEK_API_KEY", "https://api.deepseek.com/v1"),
    "mistral": ("custom", "MISTRAL_API_KEY", "https://api.mistral.ai/v1"),
    "custom": ("custom", "CUSTOM_LLM_API_KEY", ""),
}


def _is_local_llm(cfg: Optional[dict[str, Any]] = None) -> bool:
    c = cfg if cfg is not None else _load_yaml_cfg()
    model_cfg = c.get("model") or {}
    prov = str(model_cfg.get("provider") or "custom").strip().lower()
    burl = str(model_cfg.get("base_url") or "http://127.0.0.1:8089/v1").strip().lower()
    return prov == "custom" and bool(re.match(r"^https?://(127\.0\.0\.1|localhost)(:\d+)?(/|$)", burl))


def _llm_base_url() -> str:
    env_url = "http://127.0.0.1:8089/v1"
    cfg = _load_yaml_cfg()
    model_cfg = cfg.get("model") or {}
    return str(model_cfg.get("base_url") or env_url).rstrip("/")


def _llm_healthy() -> bool:
    if not _is_local_llm():
        return True
    base = re.sub(r"/v1/?$", "", _llm_base_url())
    try:
        with urllib.request.urlopen(f"{base}/health", timeout=0.6) as r:
            return r.status == 200
    except Exception:
        return False


class AnidDaemon:
    def __init__(self) -> None:
        self.stop_event = threading.Event()
        self.state_lock = threading.Lock()
        self.state: dict[str, Any] = {
            "running": True,
            "phase": "idle",  # idle | wake | listening | thinking | responding | speaking
            "wake_enabled": True,
            "wake_phrase": "hey atrium",
            "wake_detected_at": 0.0,
            "stt_listening": False,
            "stt_rms": 0.0,
            "tts_speaking": False,
            "tts_rms": 0.0,
            "tts_text": "",
            "reply_text": "",
            "last_prompt": "",
            "thinking_text": "",
            "tool_status": "",
            "last_transcript": "",
            "llm_running": _llm_healthy(),
            "island_widget": True,
            "updated_at": time.time(),
        }

        self._tts_queue: queue.Queue[Any] = queue.Queue()
        self._tts_abort = threading.Event()
        self._tts_last_finished = 0.0
        self._fish_http = None

        self._kws_engine = None
        self._kws_lock = threading.Lock()
        self._stt_lock = threading.Lock()

        self._capture_mode = "kws"  # kws | vad | paused
        self._vad_frames: list[np.ndarray] = []
        self._vad_done = threading.Event()
        self._vad_started_speech = False
        self._vad_last_voice = 0.0
        self._vad_start_time = 0.0
        self._vad_noise_floor = 0.018
        self._vad_speech_streak = 0

        self._audio_lock = threading.Lock()
        self._audio_wake_ev = threading.Event()
        self._ptt_lock = threading.Lock()
        self._ptt_held = False
        self._ptt_gen = 0
        self._ptt_start_time = 0.0
        self._agent_turn_lock = threading.Lock()
        self._speculative_cap_lock = threading.Lock()
        self._last_speculative_cap_t = 0.0
        self._stream: Optional[sd.InputStream] = None
        self._in_sr = 44100
        self._last_audio_chunk_at = 0.0
        self._stream_needs_reopen = False
        self._tray_proc: Optional[subprocess.Popen] = None
        self._idle_revert_timer: Optional[threading.Timer] = None
        self._chat_active = False
        self._chat_abort = threading.Event()
        self._active_agent = None
        self._active_fast_resp = None
        self._agent = None
        self._agent_sig = None
        self._last_busy_mono = time.monotonic()
        self._auto_offloaded = False
        self._mcp_ready = False
        self._last_state_write = 0.0
        self._state_dirty = False

        self._reload_cfg_fields()

    def _reload_cfg_fields(self) -> None:
        cfg = _load_yaml_cfg()
        ww = cfg.get("wake_word") or {}
        with self.state_lock:
            self.state["wake_enabled"] = bool(ww.get("enabled", True))
            self.state["wake_phrase"] = str(ww.get("phrase") or "hey atrium")
        self._write_state()

    def _write_state(self, poke_island: bool = False) -> None:
        now = time.monotonic()
        if not poke_island and (now - self._last_state_write) < 0.055:
            self._state_dirty = True
            return
        self._last_state_write = now
        self._state_dirty = False
        with self.state_lock:
            self.state["updated_at"] = round(time.time(), 3)
            snap = dict(self.state)
        try:
            STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
            tmp = STATE_FILE.with_suffix(".tmp")
            tmp.write_text(json.dumps(snap, ensure_ascii=False), encoding="utf-8")
            os.replace(tmp, STATE_FILE)
        except Exception:
            pass
        if poke_island and shutil.which("qs"):
            _spawn_reaped(["qs", "ipc", "call", "assistant", "syncDaemonState"])

    def set_state(self, poke: bool = False, **kwargs) -> None:
        with self.state_lock:
            self.state.update(kwargs)
        self._write_state(poke_island=poke)

    def _schedule_idle_reset(self, delay: float = 3.2) -> None:
        if self._idle_revert_timer:
            self._idle_revert_timer.cancel()
        def _reset():
            with self.state_lock:
                if self._chat_active or self.state["tts_speaking"] or self.state["stt_listening"] or self.state["phase"] in ("wake", "listening"):
                    return
            self.set_state(poke=True, phase="idle", tts_text="", reply_text="", last_prompt="", tool_status="")
        self._idle_revert_timer = threading.Timer(delay, _reset)
        self._idle_revert_timer.daemon = True
        self._idle_revert_timer.start()

    def _maybe_finish_turn(self, delay: float = 3.2) -> None:
        with self.state_lock:
            still_busy = (
                self._chat_active
                or self.state["tts_speaking"]
                or not self._tts_queue.empty()
                or self.state["stt_listening"]
            )
            has_reply = bool(self.state["reply_text"] or self.state["tts_text"])
            cur_phase = self.state["phase"]
        if not still_busy and cur_phase != "idle":
            if has_reply:
                self.set_state(poke=True, tts_speaking=False, tts_rms=0.0, phase="responding")
                self._schedule_idle_reset(delay)
            else:
                self.set_state(poke=True, tts_speaking=False, tts_rms=0.0, phase="idle", tts_text="", reply_text="", last_prompt="", tool_status="")

    # --- Tray process lifecycle ---
    def start_tray(self) -> None:
        if os.environ.get("ANID_ENABLE_LEGACY_TRAY", "0") != "1":
            return
        if not (os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY")):
            return
        if self._tray_proc and self._tray_proc.poll() is None:
            return
        if TRAY_SCRIPT.is_file():
            with suppress(Exception):
                self._tray_proc = subprocess.Popen(
                    ["/usr/bin/python3", str(TRAY_SCRIPT)],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL,
                )

    @staticmethod
    def _llm_slots_busy() -> bool:
        base = re.sub(r"/v1/?$", "", _llm_base_url())
        try:
            with urllib.request.urlopen(f"{base}/slots", timeout=0.6) as r:
                slots = json.loads(r.read().decode("utf-8"))
            if isinstance(slots, list):
                return any(bool(s.get("is_processing")) for s in slots if isinstance(s, dict))
        except Exception:
            pass
        return False

    # --- Hot Model Warm-Up ---
    def warm_all(self) -> None:
        def _warm_job():
            # Keep idle RAM/VRAM at absolute minimum: only load the 3.3 MB Zipformer wake-word
            # spotter at startup. Local STT, TTS, AIAgent, and mmproj load lazily on demand
            # and auto-offload when idle.
            if self.state.get("wake_enabled"):
                self._load_kws()
            with suppress(Exception):
                cfg = _load_yaml_cfg()
                tts_prov = str(((cfg.get("tts") or {}).get("provider")) or "").strip().lower()
                if tts_prov != "omnivoice":
                    self._stop_omnivoice_server()
                if tts_prov != "zonos3" and "tools.tts_tool_local" in sys.modules:
                    with suppress(Exception):
                        sys.modules["tools.tts_tool_local"]._release_zonos3_worker(force=True)
        threading.Thread(target=_warm_job, name="anid-warm", daemon=True).start()

    def _offload_idle_resources(self, force_tts: bool = True) -> dict[str, Any]:
        """Release cached ONNX STT recognizers, local TTS models, AIAgent, and unused servers."""
        with suppress(Exception):
            with self._stt_lock:
                tl = sys.modules.get("tools.transcription_local")
                if tl is not None:
                    tl._sherpa_qwen3_recognizer = None
                    tl._sherpa_sensevoice_cache.clear()
                    tl._sherpa_whisper_cache.clear()
        with suppress(Exception):
            ttl = sys.modules.get("tools.tts_tool_lifecycle")
            if ttl is not None:
                ttl.release_tts_provider()
        with suppress(Exception):
            self._agent = None
            self._agent_sig = None
            self._active_agent = None
        with suppress(Exception):
            if not self._omnivoice_busy.locked():
                self._stop_omnivoice_server()
        with suppress(Exception):
            tl_local = sys.modules.get("tools.tts_tool_local")
            if tl_local is not None:
                tl_local._release_zonos3_worker(force=force_tts)
        if getattr(self, "_game_mode", False):
            with suppress(Exception):
                self._kws_engine = None
                if getattr(self, "_kws_stream", None) is not None:
                    self._kws_stream.stop()
                    self._kws_stream.close()
                self._kws_stream = None
        self._trim_process_memory()
        self.set_state(llm_running=_llm_healthy())
        return {"ok": True, "offloaded": True}

    def _warm_agent_kv_slot(self) -> None:
        with suppress(Exception):
            cfg = _load_yaml_cfg()
            if not _is_local_llm(cfg):
                return
            # Defer if user is already sending a request so we NEVER cut LLM throughput in half!
            for _ in range(10):
                if not self._chat_active and not self._llm_slots_busy():
                    break
                time.sleep(1.0)
            if self._chat_active or self._llm_slots_busy():
                return
            ag = self._get_or_create_agent(cfg)
            sys_prompt = ag._build_system_prompt()
            reasoning = str((cfg.get("agent") or {}).get("reasoning_effort") or "medium").lower()
            warm_body: dict[str, Any] = {
                "model": (cfg.get("model") or {}).get("default") or "local",
                "messages": [
                    {"role": "system", "content": sys_prompt},
                    {"role": "user", "content": "ready"},
                ],
                "tools": ag.tools,
                "max_tokens": 1,
                "stream": False,
            }
            if _active_local_engine() != "vllm-cpp":
                warm_body.update({
                    "id_slot": 0,
                    "cache_prompt": True,
                    "chat_template_kwargs": {"enable_thinking": reasoning != "low"},
                })
            payload = json.dumps(warm_body).encode("utf-8")
            req = urllib.request.Request(
                f"{_llm_base_url()}/chat/completions",
                data=payload,
                headers={"Content-Type": "application/json", "Authorization": "Bearer local"},
            )
            with urllib.request.urlopen(req, timeout=90):
                pass

    @staticmethod
    def _trim_process_memory() -> None:
        import gc
        gc.collect()
        with suppress(Exception):
            import ctypes
            ctypes.CDLL("libc.so.6").malloc_trim(0)

    def _warm_stt_only(self) -> None:
        from tools.transcription_tools import _load_stt_config
        cfg = _load_stt_config()
        prov = str(cfg.get("provider") or "sherpa_qwen3").lower().strip()
        if not prov.startswith("sherpa_"):
            return
        if prov == "sherpa_sensevoice":
            from tools.transcription_local import _has_sherpa_sensevoice_stt, _transcribe_sherpa_sensevoice
            if _has_sherpa_sensevoice_stt():
                with tempfile.NamedTemporaryFile(suffix=".wav") as f:
                    import soundfile as sf
                    sf.write(f.name, np.zeros(3200, dtype=np.float32), 16000)
                    _transcribe_sherpa_sensevoice(f.name, "sensevoice")
        elif prov == "sherpa_whisper":
            from tools.transcription_local import _has_sherpa_whisper_stt, _transcribe_sherpa_whisper
            if _has_sherpa_whisper_stt():
                with tempfile.NamedTemporaryFile(suffix=".wav") as f:
                    import soundfile as sf
                    sf.write(f.name, np.zeros(3200, dtype=np.float32), 16000)
                    _transcribe_sherpa_whisper(f.name, "whisper")
        else:
            from tools.transcription_local import _has_sherpa_qwen3_stt, _transcribe_sherpa_qwen3
            if _has_sherpa_qwen3_stt():
                with tempfile.NamedTemporaryFile(suffix=".wav") as f:
                    import soundfile as sf
                    sf.write(f.name, np.zeros(3200, dtype=np.float32), 16000)
                    _transcribe_sherpa_qwen3(f.name, "qwen3")

    # --- Audio I/O + KWS + Clean VAD ---
    def _load_kws(self) -> None:
        cfg = _load_yaml_cfg()
        ww_cfg = dict(cfg.get("wake_word") or {})
        ww_cfg["engine"] = "sherpa"
        ww_cfg["provider"] = "sherpa"
        ww_cfg.setdefault("phrase", "hey atrium")
        ww_cfg.setdefault("sensitivity", 0.5)
        enabled = bool(ww_cfg.get("enabled", True))
        with self._kws_lock:
            if self._kws_engine is not None:
                with suppress(Exception):
                    self._kws_engine.close()
                self._kws_engine = None
            if enabled:
                try:
                    from tools.wake_word_engines import _SherpaKwsEngine
                    self._kws_engine = _SherpaKwsEngine(ww_cfg)
                    self._trim_process_memory()
                except Exception as exc:
                    print(f"[anid_daemon] KWS init warning: {exc}", file=sys.stderr)
            else:
                self._trim_process_memory()
        self._audio_wake_ev.set()

    @staticmethod
    def _resample_to_16k(pcm: np.ndarray, src_sr: int) -> np.ndarray:
        if src_sr == 16000 or len(pcm) == 0:
            return pcm.astype(np.float32, copy=False)
        if src_sr == 48000 and len(pcm) >= 3:
            usable = (len(pcm) // 3) * 3
            return pcm[:usable].reshape(-1, 3).mean(axis=1).astype(np.float32)
        n_out = max(1, int(round(len(pcm) * 16000.0 / src_sr)))
        xp = np.linspace(0.0, 1.0, len(pcm), endpoint=False)
        xnew = np.linspace(0.0, 1.0, n_out, endpoint=False)
        return np.interp(xnew, xp, pcm).astype(np.float32)

    def _play_chime(self) -> None:
        def _beep():
            with suppress(Exception):
                sr = 48000
                with suppress(Exception):
                    sr = int(sd.query_devices(kind="output").get("default_samplerate") or 48000)
                t1 = np.linspace(0, 0.055, int(sr * 0.055), False)
                t2 = np.linspace(0, 0.075, int(sr * 0.075), False)
                w1 = 0.14 * np.sin(2 * np.pi * 660 * t1) * np.hanning(len(t1))
                w2 = 0.16 * np.sin(2 * np.pi * 990 * t2) * np.hanning(len(t2))
                sd.play(np.concatenate([w1, w2]).astype(np.float32), sr)
                sd.wait()
        threading.Thread(target=_beep, daemon=True).start()

    def _on_audio_chunk(self, indata, frames, time_info, status) -> None:
        self._last_audio_chunk_at = time.monotonic()
        mono = np.asarray(indata[:, 0], dtype=np.float32)
        pcm16k = self._resample_to_16k(mono, self._in_sr)
        rms = float(np.sqrt(np.mean(np.square(pcm16k))) if len(pcm16k) else 0.0)
        norm_rms = round(min(1.0, rms * 8.0), 3)

        mode = self._capture_mode
        if mode == "ptt":
            self._vad_frames.append(pcm16k.copy())
            self.set_state(stt_rms=norm_rms)
            if (time.monotonic() - self._ptt_start_time) >= 45.0:
                self._vad_done.set()
            return

        if mode == "vad":
            self._vad_frames.append(pcm16k.copy())
            self.set_state(stt_rms=norm_rms)
            now = time.monotonic()
            total_for = now - self._vad_start_time
            # Calibrate initial ambient floor during the first 0.28s before speech starts
            if total_for < 0.28 and not self._vad_started_speech:
                self._vad_noise_floor = max(0.015, min(0.08, 0.7 * self._vad_noise_floor + 0.3 * rms))
            else:
                # Zero-crossing rate separates speech formants (0.015..0.30) from high-freq hiss/clatter
                if len(pcm16k) > 1:
                    zcr = float(np.mean(np.abs(np.diff(np.signbit(pcm16k)))))
                else:
                    zcr = 0.0
                speech_thr = max(0.032, self._vad_noise_floor * 2.8)
                is_voice_chunk = (rms > speech_thr) and (0.015 <= zcr <= 0.30)
                if is_voice_chunk:
                    self._vad_speech_streak += 1
                    # Require >=2 consecutive chunks (~160ms) so coughs/taps/chatter don't keep mic open
                    if self._vad_speech_streak >= 2:
                        if not self._vad_started_speech:
                            self._trigger_speculative_screen_capture()
                        self._vad_started_speech = True
                        self._vad_last_voice = now
                else:
                    self._vad_speech_streak = 0
                    if not self._vad_started_speech:
                        # Slowly track steady background floor without letting impulsive clicks spike it
                        capped = min(rms, self._vad_noise_floor * 1.8)
                        self._vad_noise_floor = max(0.015, min(0.075, 0.92 * self._vad_noise_floor + 0.08 * capped))

            silence_for = now - self._vad_last_voice
            # Stop early at 5.5s if background noise never crossed into real speech
            if (not self._vad_started_speech and total_for >= 5.5) or (
                self._vad_started_speech and silence_for >= 0.78 and total_for >= 0.55
            ) or total_for >= 14.0:
                self._vad_done.set()
            return

        if mode != "kws":
            return

        # Echo suppression: mute KWS during TTS playback and 0.45s tail
        if self.state["tts_speaking"] or (time.monotonic() - self._tts_last_finished) < 0.45:
            return
        if not self.state["wake_enabled"]:
            return
        # Gate out very low background hum before running KWS decoder
        if rms < 0.010:
            return

        with self._kws_lock:
            eng = self._kws_engine
            if eng is None:
                return
            int16_pcm = np.clip(pcm16k * 32767.0, -32768, 32767).astype(np.int16)
            # Process in exact 1280-sample slices
            for start in range(0, len(int16_pcm), 1280):
                sl = int16_pcm[start:start + 1280]
                if len(sl) < 320:
                    continue
                if eng.process(sl):
                    eng.reset()
                    threading.Thread(target=self._handle_wakeword_triggered, args=(eng.last_match,), daemon=True).start()
                    break

    def start_audio_loop(self) -> None:
        def _loop():
            while not self.stop_event.is_set():
                if getattr(self, "_game_mode", False) or (
                    not self.state.get("wake_enabled") and self._capture_mode not in ("vad", "ptt")
                ):
                    self._stream = None
                    self._audio_wake_ev.wait(timeout=1.0)
                    self._audio_wake_ev.clear()
                    continue
                try:
                    info = sd.query_devices(kind="input")
                    pref_sr = int(info.get("default_samplerate") or 48000)
                    if pref_sr != 48000:
                        try:
                            sd.check_input_settings(samplerate=48000, channels=1, dtype="float32")
                            pref_sr = 48000
                        except Exception:
                            pass
                    self._in_sr = pref_sr
                    block = max(2048, int(self._in_sr * 0.08))
                    with sd.InputStream(
                        samplerate=self._in_sr,
                        channels=1,
                        dtype="float32",
                        blocksize=block,
                        latency="high",
                        callback=self._on_audio_chunk,
                    ) as st:
                        self._stream = st
                        self._last_audio_chunk_at = time.monotonic()
                        self._stream_needs_reopen = False
                        while not self.stop_event.is_set() and not getattr(self, "_game_mode", False) and (
                            self.state.get("wake_enabled") or self._capture_mode in ("vad", "ptt")
                        ):
                            time.sleep(0.25)
                            stalled = (time.monotonic() - self._last_audio_chunk_at) > 2.5
                            if not getattr(st, "active", True) or stalled or self._stream_needs_reopen:
                                print(
                                    f"[anid_daemon] Audio InputStream unhealthy (active={getattr(st, 'active', None)}, stalled={stalled}); reopening...",
                                    file=sys.stderr,
                                )
                                self._stream_needs_reopen = False
                                break
                except Exception as exc:
                    print(f"[anid_daemon] Audio stream error: {exc}", file=sys.stderr)
                    time.sleep(1.0)
                finally:
                    self._stream = None
        threading.Thread(target=_loop, name="anid-audio", daemon=True).start()

    def _wait_audio_stream_ready(self, timeout_s: float = 2.0) -> None:
        now = time.monotonic()
        if self._stream is not None and (now - self._last_audio_chunk_at) > 1.5:
            self._stream_needs_reopen = True
            self._audio_wake_ev.set()
        wait_deadline = time.monotonic() + timeout_s
        while (
            (self._stream is None or (time.monotonic() - self._last_audio_chunk_at) > 1.5)
            and time.monotonic() < wait_deadline
            and not self.stop_event.is_set()
        ):
            time.sleep(0.04)

    def _transcribe_captured_pcm(self, frames: list[np.ndarray], *, started_at: float) -> dict[str, Any]:
        """Normalize captured 16kHz PCM chunks, trim silence, and transcribe."""
        self.set_state(poke=True, stt_listening=False, stt_rms=0.0, phase="thinking")
        if not frames:
            self._schedule_idle_reset(1.0)
            return {"ok": False, "error": "No audio captured"}

        pcm = np.concatenate(frames).astype(np.float32)
        if len(pcm) < 3200:
            self._schedule_idle_reset(1.0)
            return {"ok": False, "error": "Recording too short"}

        # DC removal + soft edge + adaptive trim of leading/trailing silence
        pcm = pcm - float(np.mean(pcm))
        abs_p = np.abs(pcm)
        win = 800  # 50 ms
        env = np.convolve(abs_p, np.ones(win) / win, mode="same") if len(pcm) > win else abs_p
        thr = max(0.015, float(np.percentile(env, 30)) * 3.0)
        active = np.where(env > thr)[0]
        if len(active) < 2800:
            self._schedule_idle_reset(1.0)
            return {"ok": False, "transcript": "", "error": "No speech detected"}
        s_idx = max(0, int(active[0]) - 2400)
        e_idx = min(len(pcm), int(active[-1]) + 3200)
        pcm = pcm[s_idx:e_idx]

        peak = float(np.max(np.abs(pcm)))
        if peak < 0.018:
            self._schedule_idle_reset(1.0)
            return {"ok": False, "transcript": "", "error": "Audio too quiet"}
        if peak < 0.5:
            pcm = np.clip(pcm * (0.65 / peak), -0.98, 0.98)

        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
            wav_path = tf.name
        try:
            import soundfile as sf
            sf.write(wav_path, pcm, 16000, subtype="PCM_16")
            with self._stt_lock:
                from tools.transcription_tools import transcribe_audio
                res = transcribe_audio(wav_path)
            transcript = str(res.get("transcript") or "").strip()
            elapsed = round((time.monotonic() - started_at) * 1000)
            self.set_state(last_transcript=transcript)
            if not res.get("success", False):
                self._schedule_idle_reset(2.0)
                return {"ok": False, "error": res.get("error") or "Transcription failed"}
            return {"ok": True, "transcript": transcript, "provider": res.get("provider"), "elapsed_ms": elapsed}
        finally:
            with suppress(OSError):
                os.unlink(wav_path)

    def _fast_clicky_capture(self) -> dict[str, Any]:
        """Run native Rust `anid-sysd clicky-capture` (~50ms, 960px JPEG q=72 + [0..1000] ticks)."""
        try:
            res = subprocess.run(
                ["anid-sysd", "clicky-capture", "--max-width", "960", "--quality", "72"],
                capture_output=True,
                text=True,
                timeout=2.5,
            )
            if res.returncode == 0 and res.stdout.strip():
                data = json.loads(res.stdout.strip())
                if data.get("ok") and data.get("path"):
                    return data
        except Exception:
            pass
        return {}

    def _dispatch_voice_reply(
        self,
        stt_res: dict[str, Any],
        *,
        origin: str = "mic",
        strip_prefix: str = "",
        history: Optional[list[dict[str, str]]] = None,
        mode: str = "agent",
        images: Optional[list[str]] = None,
        screen_meta: Optional[dict[str, Any]] = None,
        _followup_depth: int = 0,
    ) -> None:
        if self._chat_abort.is_set():
            return
        text = str(stt_res.get("transcript") or "").strip()
        if strip_prefix:
            low = text.lower()
            for prefix in (strip_prefix, "hey atrium", "atrium os", "atrium", "hey atrium", "anid os", "hey computer", "hey hermes", "jarvis", "hermes"):
                if low.startswith(prefix):
                    text = text[len(prefix):].lstrip(" ,.!?:")
                    break
        if not text:
            self._schedule_idle_reset(1.5)
            return
        prompt_text = text
        if images and screen_meta:
            sw = screen_meta.get("src_w") or 1920
            sh = screen_meta.get("src_h") or 1200
            cur = screen_meta.get("cursor") or {}
            cx = cur.get("x", 0)
            cy = cur.get("y", 0)
            prompt_text = (
                f"{text}\n\n[Attached current screen ({sw}x{sh}) with subtle [0..1000] normalized coordinate grid ticks "
                f"(every 100 units). Cursor at ({cx},{cy}). Do NOT call screen_vision again unless the screen changes; "
                f"use normalized [0..1000] coordinates directly when annotating or clicking.]"
            )
        for _ev in self.run_chat_stream(
            prompt_text,
            mode=mode,
            images=images or [],
            history=history,
            speak=True,
            origin=origin,
            _followup_depth=_followup_depth,
        ):
            pass

    def capture_vad_stt(self, duration_limit: float = 14.0) -> dict[str, Any]:
        """Record speech using the already-open low-latency audio stream, normalize, and transcribe."""
        t0 = time.monotonic()
        with self._audio_lock:
            self._vad_frames = []
            self._vad_started_speech = False
            self._vad_speech_streak = 0
            self._vad_noise_floor = 0.018
            now = time.monotonic()
            self._vad_start_time = now
            self._vad_last_voice = now
            self._vad_done.clear()
            self._capture_mode = "vad"
            self._audio_wake_ev.set()
            self._wait_audio_stream_ready(2.0)
            self.set_state(poke=True, phase="listening", stt_listening=True, stt_rms=0.0, reply_text="", tts_text="")

            self._vad_done.wait(timeout=duration_limit)
            self._capture_mode = "kws"
            frames = list(self._vad_frames)
            self._vad_frames = []

        return self._transcribe_captured_pcm(frames, started_at=t0)

    def ptt_start(self) -> dict[str, Any]:
        """Begin Push-to-Talk capture (Super+Z held); records continuously until ptt_stop()."""
        with self._ptt_lock:
            self.interrupt_chat()
            self._chat_abort.clear()
            self._ptt_gen += 1
            gen = self._ptt_gen
            t0 = time.monotonic()
            self._ptt_held = True
            self._ptt_start_time = t0
            self._vad_frames = []
            self._vad_done.clear()
            self._capture_mode = "ptt"
            self._audio_wake_ev.set()

        self._play_chime()
        self.set_state(
            poke=True,
            phase="listening",
            stt_listening=True,
            stt_rms=0.0,
            reply_text="",
            last_prompt="",
            tts_text="",
            tool_status="Listening (release Super+Z)...",
        )

        def _ptt_worker() -> None:
            self._wait_audio_stream_ready(2.0)
            self._vad_done.wait(timeout=45.0)
            with self._ptt_lock:
                if self._ptt_gen != gen:
                    return
                self._ptt_held = False
                if self._capture_mode in ("ptt", "vad"):
                    self._capture_mode = "kws"
                frames = list(self._vad_frames)
                self._vad_frames = []
            if self._chat_abort.is_set():
                return
            stt_res = self._transcribe_captured_pcm(frames, started_at=t0)
            spoken = str(stt_res.get("transcript") or stt_res.get("text") or "").strip().lower()
            # Warm Auto-Vision: attach fast screenshot ONLY when the active model supports vision!
            cap_box: dict[str, Any] = {}
            imgs: list[str] = []
            cfg_now = _load_yaml_cfg()
            auto_vis = bool((cfg_now.get("agent") or {}).get("auto_vision", True))
            supports_vis = self._active_model_supports_vision(cfg_now)
            _visual_hints = (
                "screen", "look", "see", "click", "highlight", "point", "circle",
                "draw", "annotate", "show me", "what is this", "what's this",
                "what's on", "whats on", "where is", "read this", "this button",
                "this window", "this page", "this error", "on here", "right here",
            )
            if supports_vis and spoken and (auto_vis or any(h in spoken for h in _visual_hints)):
                cap_box = self._fast_clicky_capture()
                if cap_box.get("path"):
                    imgs = [str(cap_box["path"])]
            self._dispatch_voice_reply(stt_res, origin="ptt", images=imgs, screen_meta=cap_box)

        threading.Thread(target=_ptt_worker, name=f"anid-ptt-{gen}", daemon=True).start()
        return {"ok": True, "gen": gen}

    def ptt_stop(self, tail_s: float = 0.12) -> dict[str, Any]:
        """Finish Push-to-Talk capture on key release (short EC pulse hands off to VAD)."""
        with self._ptt_lock:
            if not self._ptt_held:
                return {"ok": True, "ignored": True}
            gen = self._ptt_gen
            self._ptt_held = False
            held_for = time.monotonic() - self._ptt_start_time
            if held_for < 0.35:
                # Laptop Copilot EC emits press+release almost instantaneously; keep listening via VAD
                now = time.monotonic()
                self._vad_started_speech = False
                self._vad_speech_streak = 0
                self._vad_noise_floor = 0.018
                self._vad_start_time = now
                self._vad_last_voice = now
                self._capture_mode = "vad"
                self.set_state(poke=True, tool_status="Listening (speak now)...")
                return {"ok": True, "gen": gen, "mode": "vad"}

        def _finish() -> None:
            with self._ptt_lock:
                if self._ptt_gen != gen:
                    return
                if self._capture_mode in ("ptt", "vad"):
                    self._capture_mode = "kws"
                self._vad_done.set()

        if tail_s > 0:
            threading.Timer(tail_s, _finish).start()
        else:
            _finish()
        return {"ok": True, "gen": gen}

    def _handle_wakeword_triggered(self, match_info) -> None:
        if self._chat_active or self._ptt_held or self.state["phase"] in ("listening", "thinking", "responding"):
            return
        matched_phrase = match_info[0] if isinstance(match_info, tuple) and match_info else self.state["wake_phrase"]
        self.set_state(poke=True, phase="wake", wake_detected_at=time.time(), reply_text="", last_prompt="", tts_text="", tool_status=f"Heard '{matched_phrase}'")
        self._play_chime()
        self._trigger_speculative_screen_capture()
        time.sleep(0.14)
        self._capture_and_reply(origin="wake", strip_prefix=matched_phrase.lower())

    def _trigger_speculative_screen_capture(self) -> None:
        """Capture active monitor + AT-SPI2/OCR tree in parallel while user speaks (0ms post-STT lag)."""
        grounder = Path(__file__).with_name("clicky_grounder.py")
        if not grounder.is_file():
            return
        with self._speculative_cap_lock:
            now = time.monotonic()
            if now - self._last_speculative_cap_t < 1.5:
                return
            self._last_speculative_cap_t = now

        def _cap() -> None:
            py = "/usr/bin/python3" if os.path.exists("/usr/bin/python3") else sys.executable
            with suppress(Exception):
                subprocess.run(
                    [py, str(grounder), "capture", "--ocr", "--ttl", "1.5"],
                    capture_output=True,
                    stdin=subprocess.DEVNULL,
                    timeout=3.0,
                    check=False,
                )

        threading.Thread(target=_cap, name="anid-spec-capture", daemon=True).start()

    def _capture_and_reply(self, *, origin: str = "mic", strip_prefix: str = "", history: Optional[list[dict[str, str]]] = None, mode: str = "agent", _followup_depth: int = 0) -> None:
        self._chat_abort.clear()
        stt_res = self.capture_vad_stt(duration_limit=12.0)
        self._dispatch_voice_reply(
            stt_res,
            origin=origin,
            strip_prefix=strip_prefix,
            history=history,
            mode=mode,
            _followup_depth=_followup_depth,
        )

    @staticmethod
    def _ends_with_question(text: str) -> bool:
        s = (text or "").strip().rstrip('"\'”’*_`)]')
        return s.endswith("?")

    def _schedule_question_followup(self, prev_prompt: str, prev_reply: str, history: Optional[list[dict[str, str]]], mode: str, depth: int) -> None:
        def _wait_and_listen() -> None:
            deadline = time.monotonic() + 45.0
            # Give _tts_worker a brief moment to dequeue/begin speaking the final clause
            time.sleep(0.18)
            while time.monotonic() < deadline:
                if self.stop_event.is_set() or self._chat_abort.is_set() or self._chat_active:
                    return
                with self.state_lock:
                    busy_tts = bool(self.state["tts_speaking"]) or not self._tts_queue.empty()
                if not busy_tts:
                    break
                time.sleep(0.06)
            if self.stop_event.is_set() or self._chat_abort.is_set() or self._chat_active:
                return
            time.sleep(0.22)  # Echo guard before opening mic
            if self.stop_event.is_set() or self._chat_abort.is_set() or self._chat_active:
                return
            self._play_chime()
            self._trigger_speculative_screen_capture()
            time.sleep(0.12)
            next_hist = list(history or [])[-8:]
            if prev_prompt:
                next_hist.append({"role": "user", "content": prev_prompt})
            if prev_reply:
                next_hist.append({"role": "assistant", "content": prev_reply})
            self._capture_and_reply(origin="follow_up", history=next_hist, mode=mode, _followup_depth=depth)

        threading.Thread(target=_wait_and_listen, name="anid-followup-mic", daemon=True).start()

    def interrupt_chat(self) -> None:
        """Immediately abort active LLM/agent/tool execution, TTS playback, and VAD mic capture."""
        self._chat_abort.set()
        self._vad_done.set()
        if self._idle_revert_timer:
            self._idle_revert_timer.cancel()
        ag = self._active_agent
        if ag is not None:
            with suppress(Exception):
                if hasattr(ag, "interrupt"):
                    ag.interrupt("Interrupted by user.")
                else:
                    ag._interrupt_requested = True
        resp = self._active_fast_resp
        if resp is not None:
            with suppress(Exception):
                resp.close()
        self.stop_tts()
        self._chat_active = False
        self.set_state(
            poke=True,
            phase="idle",
            stt_listening=False,
            stt_rms=0.0,
            tts_speaking=False,
            tts_rms=0.0,
            tts_text="",
            reply_text="",
            last_prompt="",
            tool_status="",
        )

    # --- Hot Streaming TTS Worker ---
    def _tts_worker(self) -> None:
        from concurrent.futures import ThreadPoolExecutor

        prefetch_pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix="anid-tts-pre")
        pending_pre: Optional[tuple[str, str, Any]] = None  # (clean_text, clone_override, Future[str])

        while not self.stop_event.is_set():
            pre_fut = None
            if pending_pre is not None:
                clean, clone_override, pre_fut = pending_pre
                pending_pre = None
                if self._tts_abort.is_set():
                    with suppress(Exception):
                        p = pre_fut.result(timeout=5.0)
                        if p and os.path.exists(p):
                            os.unlink(p)
                    continue
            else:
                item = self._tts_queue.get()
                if item is None:
                    continue
                if self._tts_abort.is_set():
                    continue
                if isinstance(item, tuple):
                    clause, clone_override = item
                else:
                    clause, clone_override = str(item), ""
                clean = None  # resolved below after loading config

            wav_path = ""
            try:
                _sync_dotenv()
                from tools.tts_tool import _load_tts_config, _get_provider
                cfg = _load_tts_config()
                prov = _get_provider(cfg)
                if clean is None:
                    clean = strip_markdown_for_tts(clause, preserve_tags=(prov in ("fish", "omnivoice")))
                if not clean:
                    continue
                self.set_state(poke=True, phase="speaking", tts_speaking=True, tts_text=clean)
                if prov == "fish":
                    self._stream_fish_tts_live(clean, cfg, clone_override=clone_override)
                else:
                    if pre_fut is not None:
                        wav_path = pre_fut.result()
                    else:
                        if prov == "omnivoice":
                            self.set_state(tool_status="Synthesizing OmniVoice...")
                        wav_path = self._synth_clause_wav(clean, clone_override=clone_override, cfg=cfg, prov=prov)
                    self.set_state(tool_status="")

                    # Overlap next queued clause synthesis while current WAV plays
                    if wav_path and not self._tts_abort.is_set() and pending_pre is None:
                        try:
                            nxt = self._tts_queue.get_nowait()
                        except queue.Empty:
                            nxt = None
                        if nxt is not None:
                            n_cl, n_cv = nxt if isinstance(nxt, tuple) else (str(nxt), "")
                            n_clean = strip_markdown_for_tts(n_cl, preserve_tags=(prov in ("fish", "omnivoice")))
                            if n_clean:
                                nf = prefetch_pool.submit(self._synth_clause_wav, n_clean, n_cv, cfg, prov)
                                pending_pre = (n_clean, n_cv, nf)

                    if wav_path and not self._tts_abort.is_set():
                        self._play_wav_with_levels(wav_path)
            except Exception as exc:
                msg = str(exc)
                if "empty audio" not in msg.lower():
                    print(f"[anid_daemon] TTS error: {msg}", file=sys.stderr)
                    self.set_state(tool_status=f"TTS error: {msg[:60]}")
            finally:
                with suppress(Exception):
                    if wav_path and os.path.exists(wav_path):
                        os.unlink(wav_path)
                if self._tts_queue.empty() and pending_pre is None:
                    self._tts_last_finished = time.monotonic()
                    self.set_state(poke=True, tts_speaking=False, tts_rms=0.0)
                    self._maybe_finish_turn(3.2)

    def _stream_fish_tts_live(self, text: str, cfg: dict[str, Any], clone_override: str = "") -> None:
        """Stream raw 24kHz PCM bytes directly from Fish Audio (s2.1-pro-free) into sounddevice OutputStream for instant TTFA."""
        from collections import deque
        import httpx
        from tools.tts_tool_providers import _build_fish_request

        if clone_override and Path(clone_override).expanduser().is_file():
            cfg = {**cfg, "clone_voice": clone_override}
        url, headers, payload = _build_fish_request(text, cfg, fmt="pcm", sample_rate=24000)
        if self._fish_http is None or getattr(self._fish_http, "is_closed", False):
            self._fish_http = httpx.Client(timeout=httpx.Timeout(25.0, connect=8.0))

        src_sr = int(payload.get("sample_rate") or 24000)
        out_sr = src_sr
        with suppress(Exception):
            out_sr = int(sd.query_devices(kind="output").get("default_samplerate") or src_sr)

        buf: deque[np.ndarray] = deque()
        buf_lock = threading.Lock()
        stream_eof = threading.Event()
        played_done = threading.Event()
        partial_buf = np.zeros(0, dtype=np.float32)

        def _out_cb(outdata, frames, time_info, status):
            nonlocal partial_buf
            if self._tts_abort.is_set():
                outdata.fill(0)
                played_done.set()
                raise sd.CallbackStop()
            collected: list[np.ndarray] = []
            need = frames
            if len(partial_buf) > 0:
                take = min(need, len(partial_buf))
                collected.append(partial_buf[:take])
                partial_buf = partial_buf[take:]
                need -= take
            if need > 0:
                with buf_lock:
                    while need > 0 and buf:
                        nxt = buf.popleft()
                        if len(nxt) <= need:
                            collected.append(nxt)
                            need -= len(nxt)
                        else:
                            collected.append(nxt[:need])
                            partial_buf = nxt[need:]
                            need = 0
            if collected:
                block = np.concatenate(collected) if len(collected) > 1 else collected[0]
            else:
                block = np.zeros(0, dtype=np.float32)
            n = len(block)
            if n > 0:
                outdata[:n, 0] = block
                rms = float(np.sqrt(np.mean(np.square(block))))
                self.set_state(tts_rms=round(min(1.0, rms * 5.0), 3))
            if n < frames:
                outdata[n:, 0] = 0.0
                if stream_eof.is_set() and len(partial_buf) == 0:
                    with buf_lock:
                        empty_q = not buf
                    if empty_q:
                        played_done.set()
                        raise sd.CallbackStop()

        carry = b""
        with sd.OutputStream(
            samplerate=out_sr, channels=1, dtype="float32", blocksize=max(512, int(out_sr * 0.03)), callback=_out_cb
        ):
            try:
                with self._fish_http.stream("POST", url, headers=headers, json=payload) as resp:
                    resp.raise_for_status()
                    for raw in resp.iter_bytes(chunk_size=2048):
                        if self._tts_abort.is_set() or self.stop_event.is_set():
                            break
                        if not raw:
                            continue
                        data = carry + raw
                        even = len(data) & ~1
                        carry = data[even:]
                        if even == 0:
                            continue
                        pcm = np.frombuffer(data[:even], dtype=np.int16).astype(np.float32) / 32768.0
                        if out_sr != src_sr and len(pcm) > 1:
                            n_out = max(1, int(round(len(pcm) * out_sr / src_sr)))
                            xp = np.linspace(0.0, 1.0, len(pcm), endpoint=False)
                            xnew = np.linspace(0.0, 1.0, n_out, endpoint=False)
                            pcm = np.interp(xnew, xp, pcm).astype(np.float32)
                        with buf_lock:
                            buf.append(pcm)
            finally:
                stream_eof.set()
            while not played_done.is_set() and not self._tts_abort.is_set() and not self.stop_event.is_set():
                played_done.wait(timeout=0.04)

    def _synth_clause_wav(self, text: str, clone_override: str = "", cfg: Optional[dict[str, Any]] = None, prov: Optional[str] = None) -> str:
        _sync_dotenv()
        from tools.tts_tool import _load_tts_config, _get_provider, _BUILTIN_DISPATCH
        import tools.tts_tool as tts_mod
        cfg = cfg or _load_tts_config()
        fd, wav_out = tempfile.mkstemp(prefix="anid-tts-", suffix=".wav")
        os.close(fd)
        prov = prov or _get_provider(cfg)
        clone_ref = str(clone_override or "").strip()
        if clone_ref and Path(clone_ref).is_file():
            cfg = {**cfg, "clone_voice": clone_ref}
            if prov not in ("omnivoice", "zonos3", "pocket", "fish"):
                from tools.tts_tool_local import _generate_pocket
                return _generate_pocket(text, wav_out, cfg)
        entry = _BUILTIN_DISPATCH.get(prov)
        if entry:
            avail, _lbl, gen_name, _err = entry
            if avail is None or avail():
                fn = getattr(tts_mod, gen_name)
                return fn(text, wav_out, cfg)
        res = tts_mod.text_to_speech_tool(text=text, output_path=wav_out)
        data = json.loads(res)
        return str(data.get("file_path") or "")

    def _play_wav_with_levels(self, wav_path: str) -> None:
        import soundfile as sf
        try:
            samples, sr = sf.read(wav_path, dtype="float32")
        except Exception:
            if shutil.which("ffmpeg"):
                fd, conv_wav = tempfile.mkstemp(prefix="anid-conv-", suffix=".wav")
                os.close(fd)
                try:
                    subprocess.run(
                        ["ffmpeg", "-y", "-i", wav_path, "-ac", "1", "-ar", "24000", "-sample_fmt", "s16", conv_wav],
                        capture_output=True, stdin=subprocess.DEVNULL, timeout=10.0, check=False,
                    )
                    samples, sr = sf.read(conv_wav, dtype="float32")
                finally:
                    with suppress(OSError):
                        os.unlink(conv_wav)
            else:
                raise
        if getattr(samples, "ndim", 1) > 1:
            samples = samples[:, 0]
        # Resample to 48000 Hz (PipeWire native rate) if supported so zero resyncs occur
        out_sr = sr
        with suppress(Exception):
            def_sr = int(sd.query_devices(kind="output").get("default_samplerate") or sr)
            try:
                sd.check_output_settings(samplerate=48000, channels=1, dtype="float32")
                def_sr = 48000
            except Exception:
                pass
            if def_sr != sr and sr > 0:
                n_out = max(1, int(round(len(samples) * def_sr / sr)))
                xp = np.linspace(0.0, 1.0, len(samples), endpoint=False)
                xnew = np.linspace(0.0, 1.0, n_out, endpoint=False)
                samples = np.interp(xnew, xp, samples).astype(np.float32)
                out_sr = def_sr

        block = max(512, int(out_sr * 0.04))
        idx = [0]
        done = threading.Event()

        def _out_cb(outdata, frames, time_info, status):
            if self._tts_abort.is_set():
                outdata.fill(0)
                done.set()
                raise sd.CallbackStop()
            pos = idx[0]
            chunk = samples[pos:pos + frames]
            n = len(chunk)
            outdata[:n, 0] = chunk
            if n < frames:
                outdata[n:, 0] = 0.0
                done.set()
                raise sd.CallbackStop()
            idx[0] = pos + n
            rms = float(np.sqrt(np.mean(np.square(chunk))))
            self.set_state(tts_rms=round(min(1.0, rms * 5.0), 3))

        try:
            with sd.OutputStream(samplerate=out_sr, channels=1, dtype="float32", blocksize=block, callback=_out_cb):
                while not done.is_set() and not self._tts_abort.is_set() and not self.stop_event.is_set():
                    done.wait(timeout=0.05)
        except Exception:
            # PipeWire/ALSA sample-rate or backend fallback (prevents paInvalidSampleRate from killing audio loop)
            player = shutil.which("pw-play") or shutil.which("aplay")
            if not player:
                raise
            proc = subprocess.Popen(
                [player, wav_path],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                stdin=subprocess.DEVNULL,
            )
            while proc.poll() is None:
                if self._tts_abort.is_set() or self.stop_event.is_set():
                    proc.terminate()
                    break
                time.sleep(0.05)

    def enqueue_tts(self, text: str, clear_previous: bool = False, clone_voice: str = "") -> None:
        if clear_previous:
            self.stop_tts()
        self._tts_abort.clear()
        clean = strip_markdown_for_tts(text)
        if clean:
            self._tts_queue.put((clean, str(clone_voice or "").strip()))

    def stop_tts(self) -> None:
        self._tts_abort.set()
        while not self._tts_queue.empty():
            with suppress(queue.Empty):
                self._tts_queue.get_nowait()
        self._tts_last_finished = time.monotonic()
        self.set_state(poke=True, tts_speaking=False, tts_rms=0.0, tts_text="")

    # --- Persistent Agent & Streaming Chat ---
    def _active_model_supports_vision(self, cfg: Optional[dict[str, Any]] = None) -> bool:
        """Return False for text-only local GGUFs (e.g. Nanbeige4.3-3B without mmproj)."""
        cfg = cfg if cfg is not None else _load_yaml_cfg()
        if not _is_local_llm(cfg):
            return True
        mmproj = ""
        env_path = HERMES_HOME / "local_llm.env"
        if env_path.is_file():
            try:
                for line in env_path.read_text(encoding="utf-8", errors="ignore").splitlines():
                    s = line.strip()
                    if s.startswith("HERMES_BONSAI_MMPROJ="):
                        mmproj = s.split("=", 1)[1].strip().strip('"').strip("'")
                        break
            except OSError:
                pass
        return bool(mmproj and os.path.isfile(mmproj))

    def _ensure_local_llm_running(self, *, need_vision: bool = False) -> bool:
        if need_vision and not self._active_model_supports_vision():
            need_vision = False
        if _llm_healthy():
            if not need_vision:
                self.set_state(llm_running=True)
                return True
            meta = _read_engine_meta()
            if meta.get("vision_loaded"):
                self.set_state(llm_running=True)
                return True
        llm_ctl = Path.home() / ".local" / "bin" / "anidos-hermes-llm"
        if llm_ctl.is_file():
            sub_cmd = "ensure-vision" if need_vision else "ensure"
            r = subprocess.run([str(llm_ctl), sub_cmd], capture_output=True, text=True, timeout=120, check=False)
            ok = r.returncode == 0
            self.set_state(llm_running=ok)
            return ok
        return False

    def _ensure_orchestrator_vllm_server(self, orch_cfg: dict[str, Any]) -> tuple[bool, str, str]:
        """Ensure vllm.cpp serves a compatible non-ternary GGUF on :8089 for local worker subagents."""
        from backend_manager import inspect_gguf_quant, vllm_status

        vst = vllm_status()
        if not vst.get("ready"):
            return False, "", "vllm.cpp binary not installed yet (install it in Models & HF or Orchestrator setup)."

        model_path = str(orch_cfg.get("subagent_local_model_path") or "").strip()
        if not model_path or not os.path.isfile(model_path):
            llm_root = HERMES_HOME / ".models" / "llm"
            if llm_root.is_dir():
                for cand in sorted(llm_root.rglob("*.gguf")):
                    low = cand.name.lower()
                    if any(tok in low for tok in ("mmproj", "mtp", "dflash")):
                        continue
                    qi = inspect_gguf_quant(str(cand))
                    if qi.get("supports_vllm_cpp") and not qi.get("is_ternary"):
                        model_path = str(cand)
                        break
        if not model_path or not os.path.isfile(model_path):
            return (
                False,
                "",
                "No non-ternary local GGUF found for vllm.cpp subagents. Download/select a standard GGUF (e.g. Qwen3.5-9B UD-IQ2_M) in Models & HF or Orchestrator settings.",
            )
        qi = inspect_gguf_quant(model_path)
        if qi.get("is_ternary"):
            return (
                False,
                "",
                f"vllm.cpp does not support ternary GGUF '{Path(model_path).name}'. Pick a standard non-ternary GGUF.",
            )

        mmproj_path = str(orch_cfg.get("subagent_local_mmproj_path") or "").strip()
        if not mmproj_path and Path(model_path).parent.is_dir():
            mm = next(iter(sorted(Path(model_path).parent.glob("*mmproj*.gguf"))), None)
            if mm:
                mmproj_path = str(mm)
        alias = Path(model_path).stem
        backend = str(orch_cfg.get("subagent_local_backend") or "vulkan").strip() or "vulkan"
        ctx_size = int(orch_cfg.get("subagent_local_ctx") or 32768)
        kv = str(orch_cfg.get("subagent_local_kv") or "auto").strip().lower() or "auto"
        max_sub = max(1, min(12, int(orch_cfg.get("max_subagents") or 3)))

        meta = _read_engine_meta()
        if meta.get("engine") == "vllm-cpp" and meta.get("model_path") == model_path and _llm_healthy():
            return True, alias, ""

        env_vals = _read_local_env()
        env_vals["HERMES_LLM_ENGINE"] = "vllm-cpp"
        env_vals["HERMES_BONSAI_MODEL"] = model_path
        env_vals["HERMES_BONSAI_MMPROJ"] = mmproj_path
        env_vals["HERMES_LLM_ALIAS"] = alias
        env_vals["HERMES_LLM_BACKEND"] = backend
        env_vals["HERMES_LLM_CTX"] = str(ctx_size)
        env_vals["HERMES_LLM_KV_CACHE"] = kv
        env_vals["HERMES_LLM_USE_MTP"] = "0"
        env_vals["HERMES_VLLM_MAX_SEQS"] = str(max(2, max_sub))
        _write_local_env(env_vals)

        if not LLM_CTL_SCRIPT.is_file():
            return False, "", f"Missing {LLM_CTL_SCRIPT}"
        res = subprocess.run([str(LLM_CTL_SCRIPT), "restart"], capture_output=True, text=True, check=False)
        if res.returncode != 0 or not _llm_healthy():
            return False, "", (res.stderr.strip() or "Failed to launch vllm.cpp server for Orchestrator subagents.")
        self.set_state(llm_running=True)
        return True, alias, ""

    def _resolve_orchestrator_subagent_cfg(
        self, cfg: dict[str, Any], sub_alias: str = ""
    ) -> tuple[Optional[dict[str, Any]], str]:
        orch = cfg.get("orchestrator") or {}
        sub_mode = str(orch.get("subagent_mode") or "api").strip().lower()
        if sub_mode == "local_vllm":
            return (
                {
                    "provider": "custom",
                    "base_url": "http://127.0.0.1:8089/v1",
                    "api_key": "local",
                    "model": sub_alias or "local",
                },
                "vllm-cpp",
            )
        api_prov_id = str(orch.get("subagent_api_provider") or "").strip().lower()
        api_model = str(orch.get("subagent_api_model") or "").strip()
        api_base = str(orch.get("subagent_api_base_url") or "").strip()
        api_key_env = str(orch.get("subagent_api_key_env") or "").strip()

        if api_prov_id in _CLOUD_SUBAGENT_PROVIDERS:
            rt_prov, default_env, default_url = _CLOUD_SUBAGENT_PROVIDERS[api_prov_id]
            key_val = (
                (os.environ.get(api_key_env) if api_key_env else None)
                or os.environ.get(default_env)
                or os.environ.get("CUSTOM_LLM_API_KEY")
                or ""
            ).strip()
            out: dict[str, Any] = {
                "provider": rt_prov,
                "base_url": api_base or default_url or None,
                "api_key": key_val or None,
                "model": api_model or None,
            }
            return {k: v for k, v in out.items() if v is not None}, "api"

        if api_model or api_base:
            out = {
                "provider": "custom" if api_base else None,
                "base_url": api_base or None,
                "api_key": (os.environ.get(api_key_env).strip() if api_key_env and os.environ.get(api_key_env) else None),
                "model": api_model or None,
            }
            return {k: v for k, v in out.items() if v is not None}, "api"

        return None, "api"

    def _get_or_create_agent(
        self,
        cfg: dict[str, Any],
        on_token=None,
        on_thinking=None,
        on_tool_start=None,
        on_tool_complete=None,
        on_progress=None,
        no_tools: bool = False,
        mode: str = "agent",
        subagent_creds_cfg: Optional[dict[str, Any]] = None,
        subagent_engine: str = "api",
        ephemeral_system_prompt: Optional[str] = None,
        local_model_override: str = "",
        allow_cached: bool = True,
    ):
        _sync_dotenv()
        model_cfg = dict(cfg.get("model") or {})
        agent_cfg = cfg.get("agent") or {}
        orch_cfg = cfg.get("orchestrator") or {}
        from run_agent import AIAgent

        reasoning_effort = str(agent_cfg.get("reasoning_effort") or "medium").lower()
        prov = str(model_cfg.get("provider") or "custom").strip()
        is_local = _is_local_llm(cfg)
        if is_local and local_model_override:
            model_cfg["default"] = local_model_override
        if not is_local and isinstance(model_cfg.get("context_length"), int) and model_cfg["context_length"] < 65536:
            # Drop leftover local 32K override on disk so AIAgent probes/uses full cloud context (e.g. 131K+)
            with suppress(Exception):
                disk_cfg = _load_yaml_cfg()
                dm = disk_cfg.get("model") or {}
                if "context_length" in dm and isinstance(dm.get("context_length"), int) and dm["context_length"] < 65536:
                    dm.pop("context_length", None)
                    y = YAML()
                    tmp = CONFIG_PATH.with_suffix(".yaml.tmp")
                    with tmp.open("w", encoding="utf-8") as out:
                        y.dump(disk_cfg, out)
                    os.replace(tmp, CONFIG_PATH)
        base_url = model_cfg.get("base_url") or ("http://127.0.0.1:8089/v1" if prov == "custom" else None)
        api_key = model_cfg.get("api_key") or ("local" if is_local else None)
        if not api_key and not is_local and prov == "custom" and "kilo.ai" in str(base_url or "").lower():
            api_key = os.environ.get("KILO_API_KEY") or None
        local_reasoning = str(_read_local_env().get("HERMES_LLM_REASONING") or "on").strip().lower()
        think_on = (reasoning_effort != "low") and (local_reasoning != "off")
        req_over = (
            {
                "extra_body": {
                    "id_slot": 0,
                    "cache_prompt": True,
                    "chat_template_kwargs": {"enable_thinking": think_on},
                }
            }
            if (is_local and _active_local_engine() != "vllm-cpp")
            else None
        )
        base_toolsets = list((cfg.get("platform_toolsets") or {}).get("cli") or ["hermes-cli"])
        mcps = cfg.get("mcp_servers") or {}
        if isinstance(mcps, dict):
            has_enabled_mcp = any(isinstance(v, dict) and v.get("enabled", True) for v in mcps.values())
            if has_enabled_mcp and not self._mcp_ready:
                self._mcp_ready = True
                with suppress(Exception):
                    from tools.mcp_tool_discovery import discover_mcp_tools
                    discover_mcp_tools()
            for srv_name, srv_cfg in mcps.items():
                if isinstance(srv_cfg, dict) and srv_cfg.get("enabled", True):
                    ts_name = f"mcp-{srv_name}"
                    if ts_name not in base_toolsets:
                        base_toolsets.append(ts_name)
        if mode == "orchestrator" and "delegation" not in base_toolsets:
            base_toolsets.append("delegation")
        from hermes_cli.fallback_config import get_fallback_chain
        fallback_chain = get_fallback_chain(cfg) or None
        try:
            cfg_mtime = CONFIG_PATH.stat().st_mtime if CONFIG_PATH.is_file() else 0.0
        except OSError:
            cfg_mtime = 0.0
        tts_prov = str(((cfg.get("tts") or {}).get("provider")) or "")
        agent_sig = (
            model_cfg.get("default") or "Ternary-Bonsai-2-4B-PQ2_0",
            prov,
            base_url,
            mode,
            think_on,
            tuple(base_toolsets),
            no_tools,
            tts_prov,
            subagent_engine,
            cfg_mtime,
        )
        def _configure_interactive_agent(ag_obj):
            ag_obj._interrupt_requested = False
            ag_obj._skip_mcp_refresh = True
            ag_obj._auto_recovery_cycles = 0
            ag_obj._api_max_retries = min(int(getattr(ag_obj, "_api_max_retries", 2) or 2), 2)
            ag_obj._ephemeral_max_output_tokens = None
            ag_obj._consecutive_stale_streams = 0
            ag_obj.request_overrides = req_over
            ag_obj.stream_delta_callback = on_token
            ag_obj.reasoning_callback = on_thinking
            ag_obj.tool_start_callback = on_tool_start
            ag_obj.tool_complete_callback = on_tool_complete
            ag_obj.tool_progress_callback = on_progress
            ag_obj.clarify_callback = (
                lambda q, choices=None: "Proceed autonomously with your best judgment without blocking on user clarification."
            )
            return ag_obj

        if (
            allow_cached
            and self._agent is not None
            and self._agent_sig == agent_sig
            and mode != "orchestrator"
            and not ephemeral_system_prompt
        ):
            return _configure_interactive_agent(self._agent)

        ag = AIAgent(
            model=model_cfg.get("default") or "Ternary-Bonsai-2-4B-PQ2_0",
            provider=prov,
            base_url=base_url,
            api_key=api_key,
            fallback_model=fallback_chain,
            enabled_toolsets=[] if no_tools else base_toolsets,
            disabled_toolsets=["tts"],  # Daemon owns clause-streaming TTS directly!
            quiet_mode=True,
            skip_memory=no_tools,
            load_soul_identity=not no_tools,
            ephemeral_system_prompt=ephemeral_system_prompt,
            reasoning_config={"effort": reasoning_effort} if reasoning_effort in {"low", "medium", "high"} else None,
            request_overrides=req_over,
            stream_delta_callback=on_token,
            reasoning_callback=on_thinking,
            tool_start_callback=on_tool_start,
            tool_complete_callback=on_tool_complete,
            tool_progress_callback=on_progress,
        )
        _configure_interactive_agent(ag)
        if allow_cached and mode != "orchestrator" and not ephemeral_system_prompt:
            self._agent = ag
            self._agent_sig = agent_sig
        if mode == "orchestrator":
            ag._delegation_inline = True
            ag._delegate_inherit_all_tools = bool(orch_cfg.get("inherit_all_tools", True))
            ag._delegate_last_reporter = bool(orch_cfg.get("last_reporter", True))
            ag._subagent_engine = subagent_engine
            if subagent_creds_cfg:
                ag._delegate_credentials_cfg = subagent_creds_cfg
            # Guarantee direct visibility of joined `delegate_task` even when tool_search deferred it.
            with suppress(Exception):
                import model_tools
                from tools.delegate_tool import oneshot_delegate_function

                visible_names = {(t.get("function") or {}).get("name") for t in (ag.tools or [])}
                if "delegate_task" not in visible_names:
                    defs = model_tools.get_tool_definitions(
                        enabled_toolsets=getattr(ag, "enabled_toolsets", base_toolsets),
                        disabled_toolsets=getattr(ag, "disabled_toolsets", ["tts"]),
                        quiet_mode=True,
                    )
                    d_def = next((d for d in defs if (d.get("function") or {}).get("name") == "delegate_task"), None)
                    if d_def is not None:
                        ag.tools = list(ag.tools or []) + [
                            {"type": "function", "function": oneshot_delegate_function(d_def["function"])}
                        ]
                        if isinstance(getattr(ag, "valid_tool_names", None), set):
                            ag.valid_tool_names.add("delegate_task")
                        elif isinstance(getattr(ag, "valid_tool_names", None), list):
                            ag.valid_tool_names.append("delegate_task")
                else:
                    # Rewrite existing delegate_task schema to the inline joined variant since _delegation_inline=True.
                    ag.tools = [
                        (
                            {"type": "function", "function": oneshot_delegate_function(t["function"])}
                            if (t.get("function") or {}).get("name") == "delegate_task"
                            else t
                        )
                        for t in (ag.tools or [])
                    ]
        return ag

    def _local_model_has_native_think(self, model_name: str = "") -> bool:
        """Check whether the active local llama-server chat template auto-opens <think>."""
        cache = getattr(self, "_native_think_cache", None)
        if cache is None:
            cache = {}
            self._native_think_cache = cache
        key = (model_name or "").strip() or "_default"
        if key in cache:
            return cache[key]
        base = re.sub(r"/v1/?$", "", _llm_base_url())
        native = False
        try:
            with urllib.request.urlopen(f"{base}/props", timeout=1.5) as r:
                props = json.loads(r.read().decode("utf-8", errors="ignore") or "{}")
            tpl = str(props.get("chat_template") or "")
            idx = tpl.rfind("add_generation_prompt")
            tail = tpl[idx:] if idx != -1 else tpl[-220:]
            native = ("<think" in tail) or ("<|start|>thought" in tail)
        except Exception:
            native = False
        cache[key] = native
        return native

    def _stream_local_deliberation(
        self,
        cfg: dict[str, Any],
        prompt: str,
        history: Optional[list[dict[str, Any]]],
        images: Optional[list[str]],
        reasoning_effort: str,
        on_thinking,
    ) -> str:
        """Force thorough step-by-step deliberation for small local models before tool calling."""
        model_id = str((cfg.get("model") or {}).get("default") or "local")
        max_think_toks = 768 if reasoning_effort == "high" else 448
        delib_sys = (
            "Analyze the user request carefully step by step before any tool executes. "
            "Write numbered analytical notes ONLY:\n"
            "1. Intent & Scope: What exact result or action is requested (read/search vs modify/play)?\n"
            "2. Edge Cases & Constraints: Any specific limits, filters, wording traps, or ambiguities?\n"
            "3. Best Tool Choice:\n"
            "   - Search Spotify catalog without playing: `mcp__spicetify__spotify_search`\n"
            "   - Search Spotify and immediately play: `mcp__spicetify__spotify_play_search`\n"
            "   - Play/pause/next/prev/volume/like/shuffle only: `mcp__spicetify__spotify_playback`\n"
            "   - Playlists/liked/queue/status: `mcp__spicetify__spotify_playlists`, `spotify_liked`, `spotify_queue`, `spotify_status`\n"
            "   - GUI/Screen: `screen_vision` first, then `screen_control` / `clicky_annotate_ui`\n"
            "   - OS/Files/Web: `anidos_system`, `anidos_clipboard`, `terminal`, `read_file`, `web_search`\n"
            "4. Step-by-Step Verification: Double-check why this tool/logic fits and how to verify the result."
        )
        api_msgs: list[dict[str, Any]] = [{"role": "system", "content": delib_sys}]
        for m in (history or [])[-4:]:
            if m.get("role") in {"user", "assistant"} and m.get("content"):
                api_msgs.append({"role": m["role"], "content": str(m["content"])[:500]})
        user_txt = f"Analyze deeply what is needed for this request:\n{prompt}"
        if images:
            import base64
            parts: list[dict[str, Any]] = [{"type": "text", "text": user_txt}]
            for ip in images:
                p = Path(ip).expanduser()
                if p.is_file():
                    ext = p.suffix.lower().lstrip(".") or "png"
                    mime = "jpeg" if ext in {"jpg", "jpeg"} else ext
                    b64 = base64.b64encode(p.read_bytes()).decode("ascii")
                    parts.append({"type": "image_url", "image_url": {"url": f"data:image/{mime};base64,{b64}"}})
            api_msgs.append({"role": "user", "content": parts if len(parts) > 1 else user_txt})
        else:
            api_msgs.append({"role": "user", "content": user_txt})

        body: dict[str, Any] = {
            "model": model_id,
            "messages": api_msgs,
            "stream": True,
            "max_tokens": max_think_toks,
            "temperature": 0.45,
        }
        if _active_local_engine() != "vllm-cpp":
            body.update({
                "id_slot": 0,
                "cache_prompt": True,
                "chat_template_kwargs": {"enable_thinking": True},
            })

        acc: list[str] = []
        try:
            req = urllib.request.Request(
                f"{_llm_base_url()}/chat/completions",
                data=json.dumps(body).encode("utf-8"),
                headers={"Content-Type": "application/json", "Authorization": "Bearer local"},
            )
            with urllib.request.urlopen(req, timeout=45) as r:
                self._active_fast_resp = r
                for raw_line in r:
                    if self._chat_abort.is_set():
                        break
                    line = raw_line.decode("utf-8", errors="ignore").strip()
                    if not line.startswith("data:"):
                        continue
                    data_str = line[5:].strip()
                    if data_str == "[DONE]":
                        break
                    try:
                        obj = json.loads(data_str)
                    except ValueError:
                        continue
                    delta = ((obj.get("choices") or [{}])[0]).get("delta") or {}
                    piece = delta.get("reasoning_content") or delta.get("content") or ""
                    if piece:
                        acc.append(piece)
                        on_thinking(piece)
        except Exception:
            pass
        finally:
            self._active_fast_resp = None
        plan = _strip_reasoning_tags("".join(acc)).strip()
        if plan:
            on_thinking("\n")
        return plan[:2200]

    def run_chat_stream(self, prompt: str, *, mode: str = "agent", images: Optional[list[str]] = None,
                        history: Optional[list[dict[str, str]]] = None, speak: bool = True, origin: str = "ui",
                        session_id: str = "", _followup_depth: int = 0):
        """Generator yielding UI-compatible NDJSON event dicts while feeding Dynamic Island & clause TTS."""
        _sync_dotenv()
        t0 = time.monotonic()
        t_first: list[float] = []
        tok_count = [0]
        last_stat_t = [0.0]

        cfg = _load_yaml_cfg()
        if images and _is_local_llm(cfg) and not self._active_model_supports_vision(cfg):
            # Never send raw image_url payloads to text-only local GGUFs (causes HTTP 500)
            images = []
        orch_cfg = cfg.get("orchestrator") or {}
        sub_alias = ""
        sub_creds_cfg: Optional[dict[str, Any]] = None
        sub_engine = "api"
        orch_sys_prompt: Optional[str] = None

        if mode == "orchestrator":
            if str(orch_cfg.get("subagent_mode") or "api").strip().lower() == "local_vllm":
                yield {"type": "status", "text": "Switching local engine to vllm.cpp for subagents..."}
                ok_v, sub_alias, v_err = self._ensure_orchestrator_vllm_server(orch_cfg)
                if not ok_v:
                    yield {"type": "error", "error": v_err}
                    return
            sub_creds_cfg, sub_engine = self._resolve_orchestrator_subagent_cfg(cfg, sub_alias=sub_alias)
            try:
                max_sub = max(1, min(12, int(orch_cfg.get("max_subagents") or (cfg.get("delegation") or {}).get("max_concurrent_children") or 3)))
            except (TypeError, ValueError):
                max_sub = 3
            orch_sys_prompt = (
                f"ORCHESTRATOR MODE ACTIVE (subagent deployment limit: max {max_sub} concurrent subagents).\n"
                "You are the lead Orchestrator starting this conversation:\n"
                "1. Inspect the user's request and decompose independent work into focused tasks using `delegate_task`.\n"
                f"2. Never spawn more than {max_sub} subagents per batch; all subagents inherit your full toolset.\n"
                "3. Subagents automatically record milestones, tool calls, modified files, and summaries into a shared atomic `.json` progress ledger.\n"
                "4. There is NO separate reporter subagent — the LAST subagent to finish automatically synthesizes `final_report` from the `.json` ledger.\n"
                "5. Present the synthesized `final_report` clearly to the user."
            )
        elif _is_local_llm(cfg) and not self._ensure_local_llm_running(need_vision=bool(images)):
            yield {"type": "error", "error": "Local LLM server failed to start."}
            return

        if mode == "orchestrator" and _is_local_llm(cfg) and str(orch_cfg.get("subagent_mode") or "api").strip().lower() != "local_vllm":
            if not self._ensure_local_llm_running():
                yield {"type": "error", "error": "Local LLM server failed to start."}
                return

        if speak:
            self.stop_tts()
            self._tts_abort.clear()

        ev_queue: queue.Queue[Optional[dict[str, Any]]] = queue.Queue()
        _tts_prov_cur = str(((cfg.get("tts") or {}).get("provider")) or "").strip().lower()
        clause_buf = ClauseStreamer(
            lambda cl: (
                self.enqueue_tts(cl, clear_previous=False),
                ev_queue.put({"type": "tts_clause", "text": cl}),
            ) if speak else None,
            preserve_tags=(_tts_prov_cur in ("fish", "omnivoice")),
        )
        last_ledger_path = [""]
        reply_acc: list[str] = []
        think_acc: list[str] = []
        announced_tools: set[str] = set()
        used_annotate = [False]
        in_tag_think = [False]
        tag_think_close = ["</think>"]
        tag_buf = [""]

        def _push_stat(force: bool = False):
            now = time.monotonic()
            if not force and now - last_stat_t[0] < 0.25:
                return
            last_stat_t[0] = now
            dt = max(0.05, now - (t_first[0] if t_first else t0))
            ev_queue.put({
                "type": "stats",
                "tok_s": round(tok_count[0] / dt, 1) if tok_count[0] else 0.0,
                "gen_tokens": tok_count[0],
                "prompt_tokens": 0,
                "elapsed_s": round(now - t0, 2),
            })

        def _on_thinking(delta: str) -> None:
            if not delta:
                return
            think_acc.append(delta)
            self.set_state(phase="thinking", thinking_text="".join(think_acc)[-600:])
            ev_queue.put({"type": "reasoning", "text": delta})

        def _on_token(delta: Any) -> None:
            if delta is None or not isinstance(delta, str) or not delta:
                return
            if not t_first:
                t_first.append(time.monotonic())
            tok_count[0] += 1

            # Separate inline <think>/<thought>/<thinking>/<reasoning> cleanly and strip stray <answer> wrappers
            tag_buf[0] += delta
            open_tags = tuple(o for o, _ in _REASONING_TAG_PAIRS)
            def _emit_visible(vis_chunk: str) -> None:
                cleaned = _ANSWER_WRAP_RE.sub("", vis_chunk)
                if not cleaned:
                    return
                reply_acc.append(cleaned)
                self.set_state(phase="responding", reply_text="".join(reply_acc))
                clause_buf.feed(cleaned)
                ev_queue.put({"type": "delta", "text": cleaned})

            while tag_buf[0]:
                if not in_tag_think[0]:
                    idx, t_len = _find_earliest_tag(tag_buf[0], open_tags)
                    if idx != -1:
                        vis = tag_buf[0][:idx]
                        if vis:
                            _emit_visible(vis)
                        matched_open = tag_buf[0][idx:idx + t_len].lower()
                        tag_think_close[0] = matched_open.replace("<", "</", 1)
                        tag_buf[0] = tag_buf[0][idx + t_len:]
                        in_tag_think[0] = True
                        continue
                    lt = tag_buf[0].rfind("<")
                    if lt != -1 and len(tag_buf[0]) - lt <= 12:
                        vis = tag_buf[0][:lt]
                        tag_buf[0] = tag_buf[0][lt:]
                    else:
                        vis = tag_buf[0]
                        tag_buf[0] = ""
                    if vis:
                        _emit_visible(vis)
                    break
                else:
                    close_tag = tag_think_close[0]
                    idx = tag_buf[0].lower().find(close_tag)
                    if idx != -1:
                        _on_thinking(tag_buf[0][:idx])
                        tag_buf[0] = tag_buf[0][idx + len(close_tag):]
                        in_tag_think[0] = False
                        continue
                    lt = tag_buf[0].rfind("<")
                    if lt != -1 and len(tag_buf[0]) - lt <= 13:
                        _on_thinking(tag_buf[0][:lt])
                        tag_buf[0] = tag_buf[0][lt:]
                    else:
                        _on_thinking(tag_buf[0])
                        tag_buf[0] = ""
                    break
            _push_stat()

        def _on_tool_start(call_id: str, tool_name: str, display_args: Any = None) -> None:
            if tool_name in {"screen_annotate", "clicky_annotate_ui", "clicky_walkthrough", "clicky_demo_cursor"}:
                used_annotate[0] = True
            ev_queue.put({"type": "tool", "name": tool_name, "input": display_args or {}})
            self.set_state(poke=True, phase="thinking", tool_status=f"{tool_name}")
            if speak and tool_name not in announced_tools:
                announced_tools.add(tool_name)
                phrase = TOOL_ANNOUNCEMENTS.get(tool_name)
                if phrase:
                    self.enqueue_tts(phrase, clear_previous=False)

        def _on_tool_complete(call_id: str, tool_name: str, display_args: Any = None, result: Any = None, *_rest) -> None:
            is_err = False
            if isinstance(result, dict):
                is_err = bool(result.get("error") or result.get("is_error") or result.get("success") is False)
            elif isinstance(result, str):
                low = result.strip()
                if low.startswith("{"):
                    with suppress(Exception):
                        obj = json.loads(low)
                        is_err = bool(obj.get("error") or obj.get("is_error") or obj.get("success") is False)
                        if tool_name == "delegate_task" and obj.get("ledger_path"):
                            last_ledger_path[0] = str(obj["ledger_path"])
            ev_queue.put({"type": "tool_done", "name": tool_name, "is_error": is_err})
            self.set_state(phase="thinking", tool_status=f"Thinking after {tool_name}...")

        def _on_progress(event_type: Any, tool_name: Optional[str] = None, preview: Optional[str] = None, _args: Any = None, **kwargs: Any) -> None:
            if not isinstance(event_type, str) or not event_type.startswith("subagent."):
                return
            did = str(kwargs.get("delegation_id") or "")
            lpath = str(kwargs.get("ledger_path") or "")
            if not lpath and did:
                lpath = str(HERMES_HOME / "cache" / "delegation" / "ledgers" / f"{did}.json")
            if lpath:
                last_ledger_path[0] = lpath
            ev_queue.put({
                "type": "subagent",
                "event": event_type,
                "task_index": kwargs.get("task_index"),
                "task_count": kwargs.get("task_count"),
                "goal": str(kwargs.get("goal") or ""),
                "subagent_id": str(kwargs.get("subagent_id") or ""),
                "model": str(kwargs.get("model") or ""),
                "tool": str(tool_name or ""),
                "preview": str(preview or ""),
                "status": str(kwargs.get("status") or ""),
                "duration_seconds": kwargs.get("duration_seconds"),
                "tool_count": kwargs.get("tool_count"),
                "delegation_id": did,
                "ledger_path": lpath,
                "report": str(kwargs.get("report") or ""),
            })
            if event_type == "subagent.tool" and tool_name:
                self.set_state(poke=True, phase="thinking", tool_status=f"Subagent: {tool_name}")
            elif event_type == "subagent.start":
                self.set_state(poke=True, phase="thinking", tool_status="Subagent running")
            elif event_type == "subagent.final_report":
                self.set_state(poke=True, phase="responding", tool_status="Final report ready")

        cfg = _load_yaml_cfg()
        if self._chat_active:
            self.interrupt_chat()
        self._chat_abort.clear()
        self._chat_active = True
        self.set_state(poke=True, phase="thinking", last_prompt=prompt, reply_text="", thinking_text="", tool_status="")

        def _build_mm_content(text_prompt: str, img_paths: list[str]):
            import base64
            parts: list[dict[str, Any]] = [{"type": "text", "text": text_prompt or "Inspect this image."}]
            for ip in img_paths:
                p = Path(ip).expanduser()
                if p.is_file():
                    raw_bytes = p.read_bytes()
                    ext = p.suffix.lower().lstrip(".") or "png"
                    mime = "jpeg" if ext in {"jpg", "jpeg"} else ext
                    # Auto-compress oversized PNG/images (>220 KB) down to <=960px JPEG q=74 for fast VLM processing
                    if len(raw_bytes) > 220_000:
                        with suppress(Exception):
                            from PIL import Image
                            import io as _io
                            im = Image.open(_io.BytesIO(raw_bytes)).convert("RGB")
                            if im.width > 960:
                                nh = max(1, int(im.height * (960.0 / im.width)))
                                im = im.resize((960, nh), Image.Resampling.BILINEAR)
                            buf = _io.BytesIO()
                            im.save(buf, format="JPEG", quality=74, optimize=False)
                            raw_bytes = buf.getvalue()
                            mime = "jpeg"
                    b64 = base64.b64encode(raw_bytes).decode("ascii")
                    parts.append({"type": "image_url", "image_url": {"url": f"data:image/{mime};base64,{b64}"}})
            return parts if len(parts) > 1 else text_prompt

        def _worker() -> None:
            try:
                # 0. Ultra-fast <50ms deterministic Rust OS router (open/close apps, settings, presets, Spotify, volume/brightness)
                if prompt and len(prompt.strip()) <= 96 and (not images or origin in {"ptt", "wake", "mic"}):
                    try:
                        fr_bin = os.path.expanduser("~/.local/bin/anid-sysd")
                        if os.path.isfile(fr_bin):
                            fr_res = subprocess.run(
                                [fr_bin, "fast-route", prompt.strip()],
                                capture_output=True, text=True, timeout=22.0,
                            )
                            if fr_res.returncode == 0 and fr_res.stdout.strip():
                                fr_obj = json.loads(fr_res.stdout.strip().splitlines()[-1])
                                if fr_obj.get("handled") and fr_obj.get("reply"):
                                    reply = str(fr_obj["reply"])
                                    _on_token(reply)
                                    clause_buf.finish()
                                    self.set_state(poke=True, phase="responding", reply_text=reply)
                                    ev_queue.put({
                                        "type": "done",
                                        "text": reply,
                                        "thinking": "",
                                        "stats": {"tok_s": 0.0, "gen_tokens": len(reply.split()), "prompt_tokens": 0, "elapsed_s": round(time.monotonic() - t0, 3)},
                                        "origin": origin,
                                    })
                                    return
                    except Exception:
                        pass

                if mode == "fast" and _is_local_llm(cfg):
                    reasoning = str((cfg.get("agent") or {}).get("reasoning_effort") or "low").lower()
                    model_id = str((cfg.get("model") or {}).get("default") or "local")
                    fast_sys = "You are Atrium Assistant, the fast native OS assistant on Atrium OS. Answer directly, accurately, and concisely in Markdown without unnecessary filler."
                    api_msgs: list[dict[str, Any]] = [
                        {"role": "system", "content": fast_sys}
                    ]
                    for m in (history or [])[-8:]:
                        if m.get("role") in {"user", "assistant"} and m.get("content"):
                            api_msgs.append({"role": m["role"], "content": str(m["content"])})
                    user_content = _build_mm_content(prompt, images or []) if images else prompt
                    api_msgs.append({"role": "user", "content": user_content})

                    fast_body: dict[str, Any] = {
                        "model": model_id,
                        "messages": api_msgs,
                        "stream": True,
                        "stream_options": {"include_usage": True},
                        "max_tokens": 4096 if reasoning == "high" else (3072 if reasoning == "medium" else 2048),
                        "temperature": 0.65 if reasoning != "low" else 0.7,
                    }
                    if _active_local_engine() != "vllm-cpp":
                        fast_body.update({
                            "timings_per_token": True,
                            "id_slot": 0,
                            "cache_prompt": True,
                            "chat_template_kwargs": {"enable_thinking": reasoning != "low"},
                        })
                    payload = json.dumps(fast_body).encode("utf-8")
                    req = urllib.request.Request(
                        f"{_llm_base_url()}/chat/completions",
                        data=payload,
                        headers={"Content-Type": "application/json", "Authorization": "Bearer local"},
                    )
                    final_stats: dict[str, Any] = {}
                    with urllib.request.urlopen(req, timeout=240) as r:
                        self._active_fast_resp = r
                        for raw_line in r:
                            if self._chat_abort.is_set():
                                break
                            line = raw_line.decode("utf-8", errors="ignore").strip()
                            if not line.startswith("data:"):
                                continue
                            data_str = line[5:].strip()
                            if data_str == "[DONE]":
                                break
                            try:
                                obj = json.loads(data_str)
                            except ValueError:
                                continue
                            ch = (obj.get("choices") or [{}])[0]
                            delta = ch.get("delta") or {}
                            if delta.get("reasoning_content"):
                                _on_thinking(delta["reasoning_content"])
                            txt = delta.get("content") or ""
                            if txt:
                                _on_token(txt)
                            timings = obj.get("timings")
                            if isinstance(timings, dict) and timings.get("predicted_n") is not None:
                                final_stats = {
                                    "tok_s": round(float(timings.get("predicted_per_second") or 0.0), 1),
                                    "gen_tokens": int(timings.get("predicted_n") or tok_count[0]),
                                    "prompt_tokens": int(timings.get("prompt_n") or 0),
                                    "prompt_tok_s": round(float(timings.get("prompt_per_second") or 0.0), 1),
                                    "elapsed_s": round(time.monotonic() - t0, 2),
                                }
                                ev_queue.put({"type": "stats", **final_stats})
                    self._active_fast_resp = None
                    if self._chat_abort.is_set():
                        return
                    if tag_buf[0] and not in_tag_think[0]:
                        rem_clean = _ANSWER_WRAP_RE.sub("", tag_buf[0])
                        if rem_clean:
                            reply_acc.append(rem_clean)
                            clause_buf.feed(rem_clean)
                            ev_queue.put({"type": "delta", "text": rem_clean})
                    clause_buf.finish()
                    final_txt = _strip_reasoning_tags("".join(reply_acc))
                    self.set_state(poke=True, phase="responding", reply_text=final_txt)
                    if not final_stats:
                        dt = max(0.05, time.monotonic() - (t_first[0] if t_first else t0))
                        final_stats = {"tok_s": round(tok_count[0] / dt, 1), "gen_tokens": tok_count[0], "prompt_tokens": 0, "elapsed_s": round(time.monotonic() - t0, 2)}
                    ev_queue.put({"type": "done", "text": final_txt, "thinking": "".join(think_acc).strip(), "stats": final_stats, "origin": origin})
                    if speak and final_txt and not self._chat_abort.is_set() and self._ends_with_question(final_txt) and _followup_depth < 6:
                        self._schedule_question_followup(prompt, final_txt, history, mode, _followup_depth + 1)
                else:
                    # Single-pass streaming execution (skip redundant double-LLM local deliberation)
                    delib_plan = ""

                    acquired = self._agent_turn_lock.acquire(timeout=2.5)
                    try:
                        agent = self._get_or_create_agent(
                            cfg,
                            on_token=_on_token,
                            on_thinking=_on_thinking,
                            on_tool_start=_on_tool_start,
                            on_tool_complete=_on_tool_complete,
                            on_progress=_on_progress if mode == "orchestrator" else None,
                            no_tools=(mode == "fast"),
                            mode=mode,
                            subagent_creds_cfg=sub_creds_cfg,
                            subagent_engine=sub_engine,
                            ephemeral_system_prompt=orch_sys_prompt,
                            local_model_override=sub_alias,
                            allow_cached=acquired,
                        )
                        self._active_agent = agent
                        effective_prompt = (
                            f"[INTERNAL REASONING PLAN]\n{delib_plan}\n[/INTERNAL REASONING PLAN]\n\n"
                            f"Use the verified plan above to choose the exact tool/parameters or answer concisely.\n\n"
                            f"User request: {prompt}"
                            if delib_plan
                            else prompt
                        )
                        msg_in = _build_mm_content(effective_prompt, images or []) if images else effective_prompt
                        res = agent.run_conversation(
                            user_message=msg_in,
                            conversation_history=list(history or [])[-10:] or None,
                        ) or {}
                    finally:
                        if acquired:
                            self._agent_turn_lock.release()
                    if self._chat_abort.is_set():
                        return
                    raw_final = str(res.get("final_response") or "".join(reply_acc)).strip()
                    final_txt = _strip_reasoning_tags(raw_final) or "".join(reply_acc).strip()
                    if not reply_acc and final_txt:
                        _on_token(final_txt)
                    clause_buf.finish()
                    self.set_state(poke=True, phase="responding", reply_text=final_txt)
                    elapsed = round(time.monotonic() - t0, 2)
                    dt = max(0.05, time.monotonic() - (t_first[0] if t_first else t0))
                    usage = res.get("usage") or {}
                    out_n = int(usage.get("output_tokens") or usage.get("completion_tokens") or tok_count[0])
                    in_n = int(usage.get("input_tokens") or usage.get("prompt_tokens") or 0)
                    final_stats = {"tok_s": round(out_n / dt, 1) if out_n else 0.0, "gen_tokens": out_n, "prompt_tokens": in_n, "elapsed_s": elapsed}
                    ev_queue.put({"type": "stats", **final_stats})
                    done_ev: dict[str, Any] = {
                        "type": "done",
                        "text": final_txt,
                        "thinking": "".join(think_acc).strip(),
                        "stats": final_stats,
                        "origin": origin,
                        "session_id": session_id,
                    }
                    if last_ledger_path[0]:
                        done_ev["ledger_path"] = last_ledger_path[0]
                    ev_queue.put(done_ev)
                    if speak and final_txt and not self._chat_abort.is_set() and self._ends_with_question(final_txt) and _followup_depth < 6:
                        self._schedule_question_followup(prompt, final_txt, history, mode, _followup_depth + 1)
            except Exception as exc:
                clause_buf.finish()
                self.set_state(poke=True, phase="responding", reply_text=f"⚠️ {exc}", tool_status="Error")
                ev_queue.put({"type": "error", "error": str(exc)})
            finally:
                self._active_agent = None
                self._active_fast_resp = None
                self._chat_active = False
                ev_queue.put(None)
                if used_annotate[0] and shutil.which("qs"):
                    with suppress(Exception):
                        subprocess.Popen(
                            ["qs", "ipc", "call", "aiOverlay", "command", '{"action":"extend","duration_ms":14000}'],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                        )
                self._maybe_finish_turn(3.2)

        threading.Thread(target=_worker, name="anid-chat", daemon=True).start()
        while True:
            item = ev_queue.get()
            if item is None:
                break
            yield item

    # --- Unix Socket Handler ---
    @staticmethod
    def _send_json(conn: socket.socket, payload: dict[str, Any]) -> None:
        with suppress(BrokenPipeError, OSError):
            conn.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))

    def _get_concat_runtime(self):
        rt = getattr(self, "_concat_runtime", None)
        if rt is None:
            from concat_agent_runtime import ConcatAgentRuntime
            rt = ConcatAgentRuntime(self)
            self._concat_runtime = rt
        return rt

    def _handle_client(self, conn: socket.socket) -> None:
        with conn:
            f = conn.makefile("r", encoding="utf-8", errors="replace")
            line = f.readline()
            if not line:
                return
            try:
                req = json.loads(line)
            except Exception as exc:
                self._send_json(conn, {"ok": False, "error": str(exc)})
                return

            cmd = str(req.get("cmd") or "")
            if cmd == "ping":
                self._send_json(conn, {"ok": True, "pid": os.getpid()})
            elif cmd == "state":
                self.set_state(llm_running=_llm_healthy())
                with self.state_lock:
                    snap = dict(self.state)
                self._send_json(conn, {"ok": True, **snap})
            elif cmd == "stt_once":
                res = self.capture_vad_stt(duration_limit=float(req.get("duration") or 12.0))
                self._send_json(conn, res)
            elif cmd == "tts_enqueue":
                self.enqueue_tts(
                    str(req.get("text") or ""),
                    clear_previous=bool(req.get("clear_previous", False)),
                    clone_voice=str(req.get("clone_voice") or ""),
                )
                self._send_json(conn, {"ok": True})
            elif cmd == "tts_stop":
                self.stop_tts()
                self._send_json(conn, {"ok": True})
            elif cmd == "tts_reload":
                with suppress(Exception):
                    from tools.tts_tool_lifecycle import release_tts_provider, warm_tts_provider
                    release_tts_provider()
                    self._trim_process_memory()
                    tts_prov = str(((_load_yaml_cfg().get("tts") or {}).get("provider")) or "").strip().lower()
                    if tts_prov in ("supertonic", "pocket", "piper", "piper_sherpa", "kokoro"):
                        warm_tts_provider()
                self._send_json(conn, {"ok": True})
            elif cmd == "chat_interrupt":
                self.interrupt_chat()
                self._send_json(conn, {"ok": True})
            elif cmd == "mic_turn":
                self.interrupt_chat()
                self._play_chime()
                self._trigger_speculative_screen_capture()
                threading.Thread(target=self._capture_and_reply, kwargs={"origin": "mic"}, daemon=True).start()
                self._send_json(conn, {"ok": True})
            elif cmd == "ptt_start":
                self._send_json(conn, self.ptt_start())
            elif cmd == "ptt_stop":
                self._send_json(conn, self.ptt_stop())
            elif cmd == "stt_reload":
                with self._stt_lock:
                    from tools import transcription_local as tl
                    tl._sherpa_qwen3_recognizer = None
                    tl._sherpa_sensevoice_cache.clear()
                    tl._sherpa_whisper_cache.clear()
                    self._trim_process_memory()
                    with suppress(Exception):
                        self._warm_stt_only()
                self._send_json(conn, {"ok": True})
            elif cmd == "wake_reload":
                self._reload_cfg_fields()
                self._load_kws()
                self._send_json(conn, {"ok": True, "phrase": self.state["wake_phrase"]})
            elif cmd == "wake_toggle":
                cfg = _load_yaml_cfg()
                ww = cfg.setdefault("wake_word", {})
                ww["enabled"] = not bool(ww.get("enabled", True))
                y = YAML()
                tmp = CONFIG_PATH.with_suffix(".yaml.tmp")
                with tmp.open("w", encoding="utf-8") as out:
                    y.dump(cfg, out)
                os.replace(tmp, CONFIG_PATH)
                self._reload_cfg_fields()
                self._load_kws()
                self._send_json(conn, {"ok": True, "enabled": self.state["wake_enabled"]})
            elif cmd == "wake_calibrate":
                from tools.wake_word_engines import calibrate_wakeword_with_tts
                res = calibrate_wakeword_with_tts(str(req.get("phrase") or ""))
                self._reload_cfg_fields()
                self._load_kws()
                self._send_json(conn, res)
            elif cmd == "dismiss_island":
                if self._idle_revert_timer:
                    self._idle_revert_timer.cancel()
                self.set_state(poke=True, phase="idle", tts_text="", reply_text="", last_prompt="", tool_status="")
                self._send_json(conn, {"ok": True})
            elif cmd == "rewarm":
                threading.Thread(target=self._warm_agent_kv_slot, daemon=True).start()
                self._send_json(conn, {"ok": True})
            elif cmd == "reload_env":
                _sync_dotenv()
                self._reload_cfg_fields()
                self._agent = None
                self._agent_sig = None
                self.set_state(llm_running=_llm_healthy())
                self._send_json(conn, {"ok": True})
            elif cmd == "offload_idle":
                self._send_json(conn, self._offload_idle_resources())
            elif cmd == "game_mode":
                enabled = bool(req.get("enabled", False))
                self._game_mode = enabled
                if enabled:
                    with suppress(Exception):
                        self.interrupt_chat()
                    with suppress(Exception):
                        self.stop_tts()
                    res = self._offload_idle_resources(force_tts=True)
                    self.set_state(phase="idle", game_mode=True)
                    self._send_json(conn, {"ok": True, "game_mode": True, **res})
                else:
                    if self.state.get("wake_enabled") and getattr(self, "_kws_engine", None) is None:
                        with suppress(Exception):
                            self._load_kws()
                    self._audio_wake_ev.set()
                    self.set_state(game_mode=False)
                    self._send_json(conn, {"ok": True, "game_mode": False})
            elif cmd == "chat_stream":
                try:
                    for ev in self.run_chat_stream(
                        str(req.get("prompt") or ""),
                        mode=str(req.get("mode") or "agent"),
                        images=req.get("images") or [],
                        history=req.get("history") or [],
                        speak=bool(req.get("speak", True)),
                        session_id=str(req.get("session_id") or ""),
                    ):
                        self._send_json(conn, ev)
                except (BrokenPipeError, OSError):
                    pass
            elif cmd == "concat_providers":
                try:
                    self._send_json(conn, self._get_concat_runtime().get_providers())
                except Exception as exc:
                    self._send_json(conn, {"ok": False, "error": str(exc)})
            elif cmd == "concat_set_model":
                try:
                    res = self._get_concat_runtime().set_model(
                        str(req.get("id") or "follow_hermes"),
                        provider=str(req.get("provider") or ""),
                        model=str(req.get("model") or ""),
                        base_url=str(req.get("base_url") or ""),
                    )
                    self._send_json(conn, res)
                except Exception as exc:
                    self._send_json(conn, {"ok": False, "error": str(exc)})
            elif cmd == "concat_chat_stream":
                try:
                    rt = self._get_concat_runtime()
                    for ev in rt.run_chat_stream(
                        str(req.get("prompt") or ""),
                        mode=str(req.get("mode") or "edit"),
                        attach_frame=bool(req.get("attach_frame", False)),
                        attach_selection=bool(req.get("attach_selection", False)),
                        attach_audio=bool(req.get("attach_audio", False)),
                        origin=str(req.get("origin") or "ui"),
                    ):
                        self._send_json(conn, ev)
                except (BrokenPipeError, OSError):
                    pass
            elif cmd == "concat_chat_interrupt":
                self._send_json(conn, self._get_concat_runtime().interrupt())
            elif cmd == "concat_chat_reset":
                self._send_json(conn, self._get_concat_runtime().reset_chat())
            elif cmd == "concat_chats_list":
                self._send_json(conn, self._get_concat_runtime().list_chats())
            elif cmd == "concat_chat_load":
                self._send_json(conn, self._get_concat_runtime().load_chat(str(req.get("id") or "")))
            elif cmd == "concat_chat_delete":
                self._send_json(conn, self._get_concat_runtime().delete_chat(str(req.get("id") or "")))
            elif cmd == "concat_timer_list":
                rt = self._get_concat_runtime()
                self._send_json(conn, {"ok": True, "timers": rt.timers.list_timers()})
            elif cmd == "concat_timer_cancel":
                rt = self._get_concat_runtime()
                ok = rt.timers.cancel(str(req.get("id") or ""))
                self._send_json(conn, {"ok": ok, "timers": rt.timers.list_timers()})
            elif cmd == "concat_events_stream":
                rt = self._get_concat_runtime()
                sub_q = rt.subscribe_events()
                try:
                    self._send_json(conn, {"type": "subscribed", "timers": rt.timers.list_timers()})
                    while not self.stop_event.is_set():
                        try:
                            ev = sub_q.get(timeout=1.5)
                        except queue.Empty:
                            continue
                        self._send_json(conn, ev)
                except (BrokenPipeError, OSError):
                    pass
                finally:
                    rt.unsubscribe_events(sub_q)
            elif cmd == "shutdown":
                self._send_json(conn, {"ok": True})
                self.stop_event.set()
            else:
                self._send_json(conn, {"ok": False, "error": f"Unknown cmd: {cmd}"})

    def serve(self) -> int:
        PID_FILE.parent.mkdir(parents=True, exist_ok=True)
        PID_FILE.write_text(str(os.getpid()), encoding="utf-8")
        if SOCK_PATH.exists():
            with suppress(OSError):
                SOCK_PATH.unlink()

        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(str(SOCK_PATH))
        srv.listen(16)
        srv.settimeout(0.5)

        threading.Thread(target=self._tts_worker, name="anid-tts", daemon=True).start()
        self.start_audio_loop()
        self.warm_all()
        self.start_tray()
        watchdog_bin = Path.home() / ".local" / "bin" / "anid-ai-engine"
        if watchdog_bin.is_file():
            with suppress(Exception):
                subprocess.Popen(
                    [str(watchdog_bin), "--watchdog"],
                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )

        def _sig(_s, _f):
            self.stop_event.set()

        signal.signal(signal.SIGTERM, _sig)
        signal.signal(signal.SIGINT, _sig)

        try:
            while not self.stop_event.is_set():
                try:
                    conn, _ = srv.accept()
                    self._last_busy_mono = time.monotonic()
                    self._auto_offloaded = False
                    threading.Thread(target=self._handle_client, args=(conn,), daemon=True).start()
                except TimeoutError:
                    busy_now = (
                        self._chat_active
                        or bool(self.state.get("tts_speaking"))
                        or bool(self.state.get("stt_listening"))
                        or not self._tts_queue.empty()
                    )
                    now_m = time.monotonic()
                    if busy_now:
                        self._last_busy_mono = now_m
                        self._auto_offloaded = False
                    elif not self._auto_offloaded and (now_m - self._last_busy_mono) >= 120.0:
                        self._auto_offloaded = True
                        threading.Thread(
                            target=lambda: self._offload_idle_resources(force_tts=False),
                            name="anid-auto-trim",
                            daemon=True,
                        ).start()
                    continue
                except OSError:
                    break
        finally:
            self.stop_tts()
            if self._tray_proc and self._tray_proc.poll() is None:
                with suppress(Exception):
                    self._tray_proc.terminate()
            with suppress(OSError):
                srv.close()
                SOCK_PATH.unlink()
                PID_FILE.unlink()
        return 0


def main() -> int:
    daemon = AnidDaemon()
    return daemon.serve()


if __name__ == "__main__":
    raise SystemExit(main())
