#!/usr/bin/env python3
"""Unified backend bridge between Quickshell HermesWindow and local Hermes Agent."""

from __future__ import annotations

import base64
import importlib.util as _ilu
import json
import os
import re
import shutil
import socket
import sqlite3
import subprocess
import sys
import time
import urllib.error
import urllib.request
from contextlib import suppress
from pathlib import Path
from typing import Any

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
if _ilu.find_spec("ruamel") is None:
    for _sp in (
        sorted((HERMES_HOME / "installs").glob("*/environments/*/venv/lib/python*/site-packages"), key=lambda p: p.stat().st_mtime, reverse=True)
        + sorted(Path("/opt/anid-hermes-venv/lib").glob("python*/site-packages"))
    ):
        if (_sp / "ruamel").is_dir() and str(_sp) not in sys.path:
            sys.path.append(str(_sp))
            break

from ruamel.yaml import YAML

HERMES_AGENT = HERMES_HOME / "hermes-agent"
CONFIG_PATH = HERMES_HOME / "config.yaml"
LOCAL_ENV_PATH = HERMES_HOME / "local_llm.env"
ENV_FILE_PATH = HERMES_HOME / ".env"
PID_FILE = HERMES_HOME / "state" / "llama-server.pid"
LOG_FILE = HERMES_HOME / "logs" / "llama-server.log"
VOICES_DIR = HERMES_HOME / "voices"
MODELS_DIR = HERMES_HOME / ".models"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
DAEMON_SOCK = RUNTIME_DIR / "anid-assistant.sock"
DAEMON_SCRIPT = Path(__file__).with_name("anid_daemon.py")
ENGINE_META_PATH = HERMES_HOME / "state" / "llm-engine.json"
LLM_CTL = Path.home() / ".local" / "bin" / "anidos-hermes-llm"
HERMES_BIN = Path.home() / ".local" / "bin" / "hermes"

if str(Path(__file__).parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).parent))
if str(HERMES_AGENT) not in sys.path:
    sys.path.insert(0, str(HERMES_AGENT))


def _daemon_alive() -> bool:
    if not DAEMON_SOCK.exists():
        return False
    return bool(_daemon_rpc({"cmd": "ping"}, timeout=0.6).get("ok"))


def _ensure_daemon() -> bool:
    if _daemon_alive():
        return True
    if not DAEMON_SCRIPT.is_file():
        return False
    log_dir = HERMES_HOME / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    log_f = (log_dir / "anid-daemon.log").open("a", encoding="utf-8")
    subprocess.Popen(
        [sys.executable, str(DAEMON_SCRIPT)],
        stdout=log_f, stderr=log_f, stdin=subprocess.DEVNULL,
        start_new_session=True,
    )
    for _ in range(30):
        time.sleep(0.15)
        if _daemon_alive():
            return True
    return False


def _daemon_rpc(payload: dict[str, Any], timeout: float = 15.0) -> dict[str, Any]:
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(timeout)
            s.connect(str(DAEMON_SOCK))
            s.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
            buf = b""
            while not buf.endswith(b"\n"):
                chunk = s.recv(65536)
                if not chunk:
                    break
                buf += chunk
            return json.loads(buf.decode("utf-8")) if buf else {}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _daemon_stream(payload: dict[str, Any]):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(240.0)
        s.connect(str(DAEMON_SOCK))
        s.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
        with s.makefile("r", encoding="utf-8", errors="replace") as f:
            for line in f:
                raw = line.strip()
                if not raw:
                    continue
                print(raw, flush=True)


def _yaml() -> YAML:
    y = YAML()
    y.preserve_quotes = True
    return y


def load_config() -> Any:
    if not CONFIG_PATH.is_file():
        return {}
    with CONFIG_PATH.open("r", encoding="utf-8") as f:
        return _yaml().load(f) or {}


def save_config(cfg: Any) -> None:
    tmp = CONFIG_PATH.with_suffix(".yaml.tmp")
    with tmp.open("w", encoding="utf-8") as f:
        _yaml().dump(cfg, f)
    os.replace(tmp, CONFIG_PATH)


def read_local_env() -> dict[str, str]:
    out: dict[str, str] = {}
    if not LOCAL_ENV_PATH.is_file():
        return out
    for raw in LOCAL_ENV_PATH.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def write_local_env(values: dict[str, str]) -> None:
    LOCAL_ENV_PATH.parent.mkdir(parents=True, exist_ok=True)
    lines = ["# Managed by Atrium AI"]
    for k, v in values.items():
        safe = str(v).replace('"', '\\"')
        lines.append(f'{k}="{safe}"')
    LOCAL_ENV_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")


def _http_json(url: str, timeout: float = 1.5) -> Any | None:
    try:
        req = urllib.request.Request(url)
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except Exception:
        return None


def _http_ok(url: str, timeout: float = 0.8) -> bool:
    """Return True for any HTTP 200 response (supports empty 200 from vllm-server /health)."""
    try:
        req = urllib.request.Request(url)
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return 200 <= getattr(resp, "status", 200) < 300
    except Exception:
        return False


def _read_engine_meta() -> dict[str, Any]:
    if not ENGINE_META_PATH.is_file():
        return {}
    try:
        data = json.loads(ENGINE_META_PATH.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _default_orchestrator_cfg(cfg: dict[str, Any]) -> dict[str, Any]:
    orch = cfg.get("orchestrator") or {}
    deleg = cfg.get("delegation") or {}
    try:
        max_sub = int(orch.get("max_subagents") or deleg.get("max_concurrent_children") or 3)
    except (TypeError, ValueError):
        max_sub = 3
    max_sub = max(1, min(12, max_sub))
    return {
        "subagent_mode": str(orch.get("subagent_mode") or "api").strip() or "api",
        "subagent_api_provider": str(orch.get("subagent_api_provider") or "").strip(),
        "subagent_api_model": str(orch.get("subagent_api_model") or "").strip(),
        "subagent_api_base_url": str(orch.get("subagent_api_base_url") or "").strip(),
        "subagent_api_key_env": str(orch.get("subagent_api_key_env") or "").strip(),
        "subagent_local_model_path": str(orch.get("subagent_local_model_path") or "").strip(),
        "subagent_local_mmproj_path": str(orch.get("subagent_local_mmproj_path") or "").strip(),
        "subagent_local_backend": str(orch.get("subagent_local_backend") or "vulkan").strip() or "vulkan",
        "subagent_local_ctx": int(orch.get("subagent_local_ctx") or 32768),
        "subagent_local_kv": str(orch.get("subagent_local_kv") or "auto").strip() or "auto",
        "max_subagents": max_sub,
        "inherit_all_tools": bool(orch.get("inherit_all_tools", True)),
        "last_reporter": bool(orch.get("last_reporter", True)),
    }


def _llama_rss_mb() -> int:
    if not PID_FILE.is_file():
        return 0
    try:
        pid = int(PID_FILE.read_text().strip())
        os.kill(pid, 0)
        status = Path(f"/proc/{pid}/status").read_text(encoding="utf-8", errors="ignore")
        for line in status.splitlines():
            if line.startswith("VmRSS:"):
                kb = int(line.split()[1])
                return round(kb / 1024)
    except Exception:
        return 0
    return 0


def _gateway_status() -> str:
    res = subprocess.run(
        ["systemctl", "--user", "is-active", "hermes-gateway.service"],
        capture_output=True, text=True, check=False,
    )
    return (res.stdout or res.stderr or "unknown").strip()


def discover_models() -> dict[str, Any]:
    llm_root = MODELS_DIR / "llm"
    lora_root = MODELS_DIR / "lora"
    roots = [
        llm_root,
        lora_root,
    ]
    seen_real: set[str] = set()
    llms: list[dict[str, Any]] = []
    mmprojs: list[dict[str, Any]] = []
    mtps: list[dict[str, Any]] = []
    loras: list[dict[str, Any]] = []

    try:
        from backend_manager import inspect_gguf_quant, is_abliterated_lora, is_lora_gguf, read_gguf_dims
    except Exception:
        inspect_gguf_quant = None
        is_abliterated_lora = None
        is_lora_gguf = None
        read_gguf_dims = None

    for root in roots:
        if not root.is_dir():
            continue
        for p in sorted(root.rglob("*.gguf")):
            try:
                real = str(p.resolve())
            except OSError:
                continue
            if not os.path.isfile(real):
                continue
            # Prefer ~/.hermes/.models/{llm,lora}/<slug> entries if symlink points elsewhere
            if real in seen_real:
                continue
            seen_real.add(real)
            size_mb = round(os.path.getsize(real) / (1024 ** 2), 1)
            size_gb = round(size_mb / 1024.0, 2)
            folder = str(p.parent)
            managed_root = str(llm_root) in str(p) or str(lora_root) in str(p)
            item = {
                "name": p.stem,
                "filename": p.name,
                "folder": folder,
                "folder_name": p.parent.name,
                "path": str(p) if managed_root else real,
                "real_path": real,
                "size_mb": size_mb,
                "size_gb": size_gb,
            }
            low = p.name.lower()
            if "mmproj" in low:
                mmprojs.append(item)
            elif "mtp" in low or "dflash" in low:
                mtps.append(item)
            elif is_lora_gguf and is_lora_gguf(p):
                dims = read_gguf_dims(real) if read_gguf_dims else {}
                item["is_lora"] = True
                item["is_abliterated"] = bool(is_abliterated_lora and is_abliterated_lora(real, dims))
                item["architecture"] = str(dims.get("general.architecture") or "")
                item["base_model"] = str(dims.get("general.base_model.0.name") or dims.get("prism.abliterate.base_gguf") or "")
                loras.append(item)
            else:
                llms.append(item)

    for m in llms:
        # Auto-apply mmproj/MTP inside same folder first, then stem fallback
        same_mm = next((mm["path"] for mm in mmprojs if mm["folder"] == m["folder"]), "")
        if not same_mm:
            stem = re.sub(r"[-_](?:PQ|Q|IQ|F|BF)[0-9].*$", "", m["name"], flags=re.IGNORECASE)
            same_mm = next((mm["path"] for mm in mmprojs if stem.lower() in mm["name"].lower()), "")
        same_mtp = next((mt["path"] for mt in mtps if mt["folder"] == m["folder"]), "")
        m["suggested_mmproj"] = same_mm
        m["suggested_mtp"] = same_mtp
        m["has_mtp"] = bool(same_mtp)
        try:
            from backend_manager import inspect_gguf_quant
            qinfo = inspect_gguf_quant(m["real_path"])
        except Exception:
            qinfo = {"quant": "unknown", "quant_family": "binary", "is_ternary": False, "supports_vllm_cpp": True, "supports_prism": True}
        m["quant"] = qinfo.get("quant", "unknown")
        m["is_ternary"] = bool(qinfo.get("is_ternary", False))
        m["quant_family"] = qinfo.get("quant_family", "ternary" if m["is_ternary"] else "binary")
        m["supports_vllm_cpp"] = bool(qinfo.get("supports_vllm_cpp", True))
        m["supports_prism_llama"] = bool(qinfo.get("supports_prism", True))

    # Also list installed STT and TTS sherpa dirs inside ~/.hermes/.models/{stt,tts}
    stt_dirs = []
    if (MODELS_DIR / "stt").is_dir():
        for d in sorted((MODELS_DIR / "stt").iterdir()):
            if not d.is_dir():
                continue
            low = d.name.lower()
            prov = "sherpa_qwen3" if "qwen3" in low else ("sherpa_sensevoice" if "sense-voice" in low else ("sherpa_whisper" if "whisper" in low else "local"))
            stt_dirs.append({"name": d.name, "provider": prov, "path": str(d)})

    tts_dirs = []
    if (MODELS_DIR / "tts").is_dir():
        for d in sorted((MODELS_DIR / "tts").iterdir()):
            if not d.is_dir():
                continue
            low = d.name.lower()
            if "pocket" in low:
                prov = "pocket"
                valid = (d / "lm_flow.int8.onnx").is_file() and (d / "lm_main.int8.onnx").is_file()
                tts_dirs.append({"name": d.name, "provider": prov, "path": str(d), "valid": valid, "is_ncnn": False})
                continue
            if "omnivoice" in low or "zonos3" in low:
                continue
            prov = "kokoro" if "kokoro" in low else ("piper_sherpa" if ("piper" in low or "vits" in low) else "supertonic")
            is_ncnn = any(d.glob("*.ncnn.bin")) and not any(d.glob("*.onnx"))
            valid = bool(any(d.glob("*.onnx")) or (prov == "supertonic" and any(d.glob("duration*.onnx"))))
            tts_dirs.append({"name": d.name, "provider": prov, "path": str(d), "valid": valid, "is_ncnn": is_ncnn})

    return {"llms": llms, "mmprojs": mmprojs, "mtps": mtps, "loras": loras, "stt_models": stt_dirs, "tts_models": tts_dirs}


def import_lora(src_path: str) -> dict[str, Any]:
    """Import/register a local LoRA GGUF file into ~/.hermes/.models/lora/<stem>/."""
    src = Path(src_path).expanduser().resolve()
    if not src.is_file() or src.suffix.lower() != ".gguf":
        return {"ok": False, "error": "Select a valid .gguf LoRA adapter file."}
    lora_dir = MODELS_DIR / "lora" / src.stem
    lora_dir.mkdir(parents=True, exist_ok=True)
    dest = lora_dir / src.name
    if not dest.exists():
        try:
            dest.symlink_to(src)
        except OSError:
            shutil.copy2(src, dest)
    return {"ok": True, "path": str(dest), **discover_models()}


def delete_model(raw: str) -> dict[str, Any]:
    """Delete an installed model folder under ~/.hermes/.models/{llm,stt,tts} safely."""
    try:
        payload = json.loads(raw)
    except Exception as exc:
        return {"ok": False, "error": str(exc)}
    kind = str(payload.get("kind") or "").strip().lower()
    raw_path = str(payload.get("path") or "").strip()
    if kind not in ("llm", "lora", "stt", "tts") or not raw_path:
        return {"ok": False, "error": "Invalid model delete request"}

    kind_root = (MODELS_DIR / kind).resolve()
    target = Path(raw_path).expanduser()
    # Keep symlinks intact conceptually: resolve only the parent/directory inside ~/.hermes/.models/<kind>/
    if target.is_file():
        target = target.parent
    # Verify target is a direct child directory of ~/.hermes/.models/<kind>/
    try:
        target_parent_resolved = target.parent.resolve()
    except Exception:
        return {"ok": False, "error": "Invalid target path"}
    if target_parent_resolved != kind_root or not target.is_dir():
        return {"ok": False, "error": f"Refusing to delete outside {kind_root}"}
    if "pocket-tts" in target.name.lower():
        return {"ok": False, "error": "Cannot delete built-in Pocket Voice Cloner"}

    cfg = load_config()
    if kind == "llm":
        env = read_local_env()
        active_p = str(env.get("HERMES_BONSAI_MODEL") or "")
        was_active = bool(active_p) and (str(target) in active_p or active_p.startswith(str(target) + "/"))
        if was_active:
            subprocess.run([str(LLM_CTL), "stop"], capture_output=True, text=True, check=False)
        shutil.rmtree(target)
        inv = discover_models()
        if was_active:
            if inv["llms"]:
                nxt = inv["llms"][0]
                env["HERMES_BONSAI_MODEL"] = nxt["path"]
                env["HERMES_LLM_ALIAS"] = nxt["name"]
                env["HERMES_BONSAI_MMPROJ"] = nxt.get("suggested_mmproj") or ""
            else:
                env["HERMES_BONSAI_MODEL"] = ""
                env["HERMES_LLM_ALIAS"] = ""
                env["HERMES_BONSAI_MMPROJ"] = ""
            write_local_env(env)
    elif kind == "lora":
        env = read_local_env()
        active_lora = str(env.get("HERMES_BONSAI_LORA") or "")
        if active_lora and (str(target) in active_lora or active_lora.startswith(str(target) + "/")):
            env["HERMES_BONSAI_LORA"] = ""
            write_local_env(env)
        shutil.rmtree(target)
    elif kind == "stt":
        stt_cfg = cfg.setdefault("stt", {})
        cur_prov = str(stt_cfg.get("provider") or "sherpa_qwen3")
        cur_dir = str(((stt_cfg.get(cur_prov) or {}).get("model_dir")) or "")
        shutil.rmtree(target)
        inv = discover_models()
        if cur_dir == str(target) or target.name in cur_dir:
            if inv["stt_models"]:
                nxt = inv["stt_models"][0]
                stt_cfg["provider"] = nxt["provider"]
                stt_cfg.setdefault(nxt["provider"], {})["model_dir"] = nxt["path"]
            else:
                stt_cfg.setdefault(cur_prov, {})["model_dir"] = ""
            save_config(cfg)
            if _daemon_alive():
                _daemon_rpc({"cmd": "stt_reload"})
    else:
        tts_cfg = cfg.setdefault("tts", {})
        cur_prov = str(tts_cfg.get("provider") or "supertonic")
        cur_dir = str(((tts_cfg.get(cur_prov) or {}).get("model_dir")) or "")
        shutil.rmtree(target)
        inv = discover_models()
        if cur_dir == str(target) or target.name in cur_dir:
            nxt = next((m for m in inv["tts_models"] if m.get("valid", True)), None)
            if nxt:
                tts_cfg["provider"] = nxt["provider"]
                tts_cfg.setdefault(nxt["provider"], {})["model_dir"] = nxt["path"]
                tts_cfg.setdefault(nxt["provider"], {})["sid"] = 0
            else:
                tts_cfg.setdefault(cur_prov, {})["model_dir"] = ""
            save_config(cfg)
            if _daemon_alive():
                _daemon_rpc({"cmd": "tts_reload"})

    return {"ok": True, "deleted": target.name, **discover_models(), **get_status()}


def get_status() -> dict[str, Any]:
    cfg = load_config()
    env = read_local_env()
    running = _http_ok("http://127.0.0.1:8089/health", timeout=0.8)
    models_resp = _http_json("http://127.0.0.1:8089/v1/models", timeout=0.8) if running else None
    served_alias = ""
    if isinstance(models_resp, dict) and models_resp.get("data"):
        served_alias = models_resp["data"][0].get("id", "")

    model_cfg = cfg.get("model") or {}
    tts_cfg = cfg.get("tts") or {}
    tts_prov = str(tts_cfg.get("provider") or "supertonic")
    tts_sub = tts_cfg.get(tts_prov) or tts_cfg.get("supertonic") or {}
    super_cfg = tts_cfg.get("supertonic") or {}
    stt_cfg = cfg.get("stt") or {}
    stt_prov = str(stt_cfg.get("provider") or "sherpa_qwen3")
    stt_sub = stt_cfg.get(stt_prov) or {}
    ww_cfg = cfg.get("wake_word") or {}
    agent_cfg = cfg.get("agent") or {}
    mem_cfg = cfg.get("memory") or {}

    default_model = str(MODELS_DIR / "llm" / "Ternary-Bonsai-2-4B-PQ2_0" / "Ternary-Bonsai-2-4B-PQ2_0.gguf")
    active_model_path = env.get("HERMES_BONSAI_MODEL", default_model)
    active_mmproj_path = env.get("HERMES_BONSAI_MMPROJ", "")
    if not active_mmproj_path and active_model_path and Path(active_model_path).parent.is_dir():
        mm = next(iter(sorted(Path(active_model_path).parent.glob("*mmproj*.gguf"))), None)
        if mm:
            active_mmproj_path = str(mm)

    llm_prov = str(model_cfg.get("provider") or "custom").strip().lower()
    base_url = str(model_cfg.get("base_url") or "http://127.0.0.1:8089/v1").strip()
    is_local_llm = (llm_prov == "custom") and bool(re.match(r"^https?://(127\.0\.0\.1|localhost)(:\d+)?(/|$)", base_url))
    configured_engine = (env.get("HERMES_LLM_ENGINE") or "prism-llama").strip() or "prism-llama"
    meta = _read_engine_meta() if running else {}
    active_engine = str(meta.get("engine") or configured_engine)
    orch_cfg = _default_orchestrator_cfg(cfg)
    try:
        from backend_manager import inspect_gguf_quant, omnivoice_status, vllm_status
        vllm_info = vllm_status()
        ov_info = omnivoice_status()
        ov_info = omnivoice_status()
        from backend_manager import zonos3_status
        z3_info = zonos3_status()
        active_q = inspect_gguf_quant(active_model_path) if active_model_path else {"is_ternary": False, "quant": "unknown", "quant_family": "binary"}
    except Exception:
        vllm_info = {"installed": False, "ready": False}
        ov_info = {"installed": False, "ready": False, "gpu_supported": False}
        z3_info = {"installed": False, "ready": False, "gpu_supported": False, "gpu_backend": "none", "error": ""}
        active_q = {"is_ternary": False, "quant": "unknown", "quant_family": "binary"}

    pocket_cfg = tts_cfg.get("pocket") or {}
    zonos3_cfg = tts_cfg.get("zonos3") or {}
    return {
        "ok": True,
        "daemon_running": _daemon_alive(),
        "llm": {
            "running": running if is_local_llm else True,
            "local_server_running": running,
            "is_local": is_local_llm,
            "provider": llm_prov,
            "rss_mb": _llama_rss_mb() if running else 0,
            "alias": str(model_cfg.get("default") or "") if not is_local_llm else (served_alias or model_cfg.get("default", "")),
            "model_path": active_model_path,
            "mmproj_path": active_mmproj_path,
            "lora_path": env.get("HERMES_BONSAI_LORA", ""),
            "lora_scale": float(env.get("HERMES_BONSAI_LORA_SCALE", "1.0") or 1.0),
            "engine": configured_engine,
            "active_engine": active_engine,
            "is_ternary": bool(active_q.get("is_ternary", False)),
            "quant": active_q.get("quant", "unknown"),
            "vllm": vllm_info,
            "backend": env.get("HERMES_LLM_BACKEND", "auto"),
            "use_mtp": env.get("HERMES_LLM_USE_MTP", "0") == "1",
            "kv_cache": env.get("HERMES_LLM_KV_CACHE", "q4_0"),
            "ctx_size": int(env.get("HERMES_LLM_CTX", model_cfg.get("context_length", 8192))),
            "supports_vision": bool(model_cfg.get("supports_vision", (not is_local_llm and any(k in str(model_cfg.get("default") or "").lower() for k in ("gpt-4", "gpt-5", "claude", "gemini", "vision", "vl", "qwen3.5", "qwen3-vl", "pixtral", "llava"))) or (bool(active_mmproj_path) if is_local_llm else False))),
            "endpoint": base_url,
        },
        "tts": {
            "provider": tts_prov,
            "model_dir": str(tts_sub.get("model_dir", "")),
            "sid": int(tts_sub.get("sid", super_cfg.get("sid", 0))),
            "speed": float(tts_sub.get("speed", super_cfg.get("speed", 1.1))),
            "num_steps": int(super_cfg.get("num_steps", 8)),
            "clone_steps": int(pocket_cfg.get("clone_steps", super_cfg.get("clone_steps", 12))),
            "ref_audio": str(
                (tts_cfg.get("fish") or {}).get("ref_audio", "")
                if tts_prov == "fish"
                else (
                    (tts_cfg.get("omnivoice") or {}).get("ref_audio", "")
                    if tts_prov == "omnivoice"
                    else (
                        zonos3_cfg.get("ref_audio", "")
                        if tts_prov == "zonos3"
                        else (pocket_cfg.get("ref_audio", "") or super_cfg.get("ref_audio", "") if tts_prov == "pocket" else super_cfg.get("ref_audio", ""))
                    )
                )
            ),
            "omnivoice": ov_info,
            "zonos3": z3_info,
        },
        "stt": {
            "provider": stt_prov,
            "model_dir": str(stt_sub.get("model_dir", "")),
            "language": str(stt_sub.get("language") or stt_cfg.get("language") or "en"),
        },
        "wakeword": {
            "enabled": bool(ww_cfg.get("enabled", True)),
            "provider": ww_cfg.get("provider", "sherpa"),
            "phrase": str(ww_cfg.get("phrase", "hey atrium")),
            "sensitivity": float(ww_cfg.get("sensitivity", 0.5)),
        },
        "settings": {
            "reasoning_effort": str(agent_cfg.get("reasoning_effort", "medium")),
            "verbose": bool(agent_cfg.get("verbose", False)),
            "show_thinking": bool(agent_cfg.get("show_thinking", True)),
            "max_turns": int(agent_cfg.get("max_turns", 150)),
            "max_subagents": orch_cfg["max_subagents"],
            "idle_offload_minutes": int(agent_cfg.get("idle_offload_minutes", 10)),
            "memory_enabled": bool(mem_cfg.get("memory_enabled", True)),
            "user_profile_enabled": bool(mem_cfg.get("user_profile_enabled", True)),
            "tool_search": str(((cfg.get("tools") or {}).get("tool_search") or {}).get("enabled", "off")),
        },
        "orchestrator": orch_cfg,
        "gateway": _gateway_status(),
    }


def cmd_llm(args: list[str]) -> dict[str, Any]:
    action = args[0] if args else "status"
    if action == "engine":
        req_engine = str(args[1] if len(args) > 1 else "prism-llama").strip().lower()
        if req_engine not in {"prism-llama", "vllm-cpp"}:
            return {"ok": False, "error": f"Unsupported local engine: {req_engine}"}
        env_vals = read_local_env()
        env_vals["HERMES_LLM_ENGINE"] = req_engine
        write_local_env(env_vals)
        model_path = env_vals.get("HERMES_BONSAI_MODEL", "")
        if req_engine == "vllm-cpp":
            try:
                from backend_manager import inspect_gguf_quant, vllm_status
                vst = vllm_status()
                if not vst.get("ready"):
                    st = get_status()
                    st["error"] = "vllm.cpp binary not installed yet (click Install vllm.cpp)."
                    return st
                if model_path and inspect_gguf_quant(model_path).get("is_ternary"):
                    # Stop incompatible ternary server if running so state stays honest.
                    if _http_ok("http://127.0.0.1:8089/health", timeout=0.6):
                        subprocess.run([str(LLM_CTL), "stop"], capture_output=True, text=True, check=False)
                    st = get_status()
                    st["needs_model_switch"] = True
                    st["error"] = "Switched engine to vllm.cpp. Current model is ternary (PQ2_0); select or download a non-ternary GGUF (e.g. Q2_K / IQ2_M / Q4_K_M) and click Apply & Load."
                    return st
            except Exception:
                pass
        if _http_ok("http://127.0.0.1:8089/health", timeout=0.6):
            res = subprocess.run([str(LLM_CTL), "restart"], capture_output=True, text=True, check=False)
            st = get_status()
            st["cmd_rc"] = res.returncode
            if res.returncode != 0:
                st["error"] = res.stderr.strip() or "Failed to switch local engine"
            elif _daemon_alive():
                _daemon_rpc({"cmd": "reload_env"}, timeout=1.5)
            return st
        return get_status()

    if action == "apply":
        payload = json.loads(args[1])
        model_path = str(payload.get("model_path", "")).strip()
        mmproj_path = str(payload.get("mmproj_path", "")).strip()
        if not mmproj_path and model_path and Path(model_path).parent.is_dir():
            mm = next(iter(sorted(Path(model_path).parent.glob("*mmproj*.gguf"))), None)
            if mm:
                mmproj_path = str(mm)
        env_vals = read_local_env()
        engine = str(payload.get("engine") or env_vals.get("HERMES_LLM_ENGINE") or "prism-llama").strip().lower()
        if engine not in {"prism-llama", "vllm-cpp"}:
            engine = "prism-llama"
        backend = str(payload.get("backend", "auto")).strip() or "auto"
        use_mtp = bool(payload.get("use_mtp", False))
        kv_cache = str(payload.get("kv_cache", "q8_0")).strip().lower() or "q8_0"
        if kv_cache not in {"auto", "f32", "f16", "bf16", "bfloat16", "fp8", "fp8_e4m3", "turboquant_k8v4", "q8_0", "q5_1", "q5_0", "q4_1", "q4_0", "iq4_nl"}:
            kv_cache = "q8_0"
        ctx_size = int(payload.get("ctx_size", 32768))
        reasoning = str(payload.get("reasoning_effort", "")).strip()
        lora_path = str(payload.get("lora_path", "")).strip()
        try:
            lora_scale = max(0.0, min(2.0, float(payload.get("lora_scale", 1.0))))
        except (TypeError, ValueError):
            lora_scale = 1.0

        if lora_path:
            missing_lora = [lp.strip() for lp in lora_path.split(",") if lp.strip() and not Path(lp.strip()).expanduser().is_file()]
            if missing_lora:
                return {"ok": False, "error": f"LoRA GGUF file not found: {missing_lora[0]}"}
            if engine == "vllm-cpp":
                return {
                    "ok": False,
                    "error": "LoRA GGUF adapters require PrismML llama.cpp engine (not supported in vllm.cpp).",
                }

        target_model = model_path or env_vals.get("HERMES_BONSAI_MODEL", "")
        if engine == "vllm-cpp":
            try:
                from backend_manager import inspect_gguf_quant, vllm_status
                if not vllm_status().get("ready"):
                    return {"ok": False, "error": "vllm.cpp binary not found. Install vllm.cpp first."}
                if target_model and inspect_gguf_quant(target_model).get("is_ternary"):
                    return {
                        "ok": False,
                        "error": (
                            f"vllm.cpp does not support ternary GGUF ({Path(target_model).name}). "
                            "Select a non-ternary GGUF (e.g. Qwen3.5-9B Q2_K / IQ2_M / Q4_K_M) or switch Local Engine to PrismML llama.cpp."
                        ),
                    }
            except Exception as exc:
                return {"ok": False, "error": str(exc)}

        alias = Path(model_path).stem if model_path else "Ternary-Bonsai-2-4B-PQ2_0"
        if model_path:
            env_vals["HERMES_BONSAI_MODEL"] = model_path
            env_vals["HERMES_LLM_ALIAS"] = alias
        env_vals["HERMES_BONSAI_MMPROJ"] = mmproj_path
        env_vals["HERMES_BONSAI_LORA"] = lora_path
        env_vals["HERMES_BONSAI_LORA_SCALE"] = f"{lora_scale:.2f}"
        env_vals["HERMES_LLM_ENGINE"] = engine
        env_vals["HERMES_LLM_BACKEND"] = backend
        env_vals["HERMES_LLM_USE_MTP"] = "1" if (use_mtp and engine == "prism-llama") else "0"
        env_vals["HERMES_LLM_KV_CACHE"] = kv_cache
        env_vals["HERMES_LLM_CTX"] = str(ctx_size)
        disable_think = bool(payload.get("disable_thinking", False))
        if reasoning in {"low", "medium", "high"}:
            env_vals["HERMES_LLM_REASONING"] = "off" if (disable_think or reasoning == "low") else "on"
        elif disable_think:
            env_vals["HERMES_LLM_REASONING"] = "off"
        write_local_env(env_vals)

        cfg = load_config()
        cfg.setdefault("model", {})
        cfg["model"]["provider"] = "custom"
        cfg["model"]["base_url"] = "http://127.0.0.1:8089/v1"
        cfg["model"]["api_key"] = "local"
        cfg["model"]["default"] = alias
        cfg["model"]["context_length"] = max(4096, ctx_size)
        cfg["model"]["supports_vision"] = bool(mmproj_path and os.path.isfile(mmproj_path))
        if disable_think:
            cfg.setdefault("agent", {})["reasoning_effort"] = "low"
            cfg["agent"]["show_thinking"] = False
        elif reasoning in {"low", "medium", "high"}:
            cfg.setdefault("agent", {})["reasoning_effort"] = reasoning
            if reasoning == "low":
                cfg["agent"]["show_thinking"] = False
        save_config(cfg)

        res = subprocess.run([str(LLM_CTL), "restart"], capture_output=True, text=True, check=False)
        st = get_status()
        st["cmd_rc"] = res.returncode
        if res.returncode != 0:
            st["error"] = res.stderr.strip() or "Model server failed to start (check server log)"
        elif _daemon_alive():
            _daemon_rpc({"cmd": "reload_env"}, timeout=1.5)
        return st

    if action == "offload":
        action = "stop"
    if action == "toggle":
        action = "stop" if _http_ok("http://127.0.0.1:8089/health", timeout=0.6) else "ensure"
    if action == "lora-scale":
        try:
            scale_val = max(0.0, min(2.0, float(args[1] if len(args) > 1 else 1.0)))
        except (TypeError, ValueError):
            scale_val = 1.0
        env_vals = read_local_env()
        env_vals["HERMES_BONSAI_LORA_SCALE"] = f"{scale_val:.2f}"
        write_local_env(env_vals)
        hot_ok = False
        if _http_ok("http://127.0.0.1:8089/health", timeout=0.5):
            try:
                req = urllib.request.Request(
                    "http://127.0.0.1:8089/lora-adapters",
                    data=json.dumps([{"id": 0, "scale": scale_val}]).encode("utf-8"),
                    headers={"Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=2.0) as resp:
                    hot_ok = resp.status == 200
            except Exception:
                hot_ok = False
        st = get_status()
        st["lora_hot_updated"] = hot_ok
        return st

    if action in {"start", "stop", "restart", "ensure"}:
        res = subprocess.run([str(LLM_CTL), action], capture_output=True, text=True, check=False)
        st = get_status()
        st["cmd_rc"] = res.returncode
        st["cmd_stderr"] = res.stderr.strip()
        return st

    return {"error": f"unknown llm action: {action}"}


_BENCH_PROMPT = "Explain in three concise numbered points how ternary quantization reduces memory bandwidth in local LLM inference."


def cmd_benchmark(payload_raw: str) -> dict[str, Any]:
    """Quietly reload the selected model on a target runtime, run fixed prompt, and measure timings."""
    try:
        payload = json.loads(payload_raw) if payload_raw else {}
    except Exception:
        payload = {}

    env_vals = read_local_env()
    prev_env = dict(env_vals)

    target_engine = str(payload.get("engine") or env_vals.get("HERMES_LLM_ENGINE") or "prism-llama").strip().lower()
    if target_engine not in {"prism-llama", "vllm-cpp"}:
        target_engine = "prism-llama"
    target_backend = str(payload.get("backend") or env_vals.get("HERMES_LLM_BACKEND") or "vulkan").strip().lower()
    model_path = str(payload.get("model_path") or env_vals.get("HERMES_BONSAI_MODEL") or "").strip()
    mmproj_path = str(payload.get("mmproj_path") if "mmproj_path" in payload else env_vals.get("HERMES_BONSAI_MMPROJ", "")).strip()
    ctx_size = int(payload.get("ctx_size") or env_vals.get("HERMES_LLM_CTX") or 32768)
    kv_cache = str(payload.get("kv_cache") or env_vals.get("HERMES_LLM_KV_CACHE") or "q8_0").strip().lower()
    use_mtp = bool(payload.get("use_mtp")) if "use_mtp" in payload else (env_vals.get("HERMES_LLM_USE_MTP", "0") == "1")
    lora_path = str(payload.get("lora_path") if "lora_path" in payload else env_vals.get("HERMES_BONSAI_LORA", "")).strip()
    try:
        lora_scale = max(0.0, min(2.0, float(payload.get("lora_scale", env_vals.get("HERMES_BONSAI_LORA_SCALE", "1.0")) or 1.0)))
    except (TypeError, ValueError):
        lora_scale = 1.0

    if not model_path or not os.path.isfile(model_path):
        return {"ok": False, "error": "Select an installed local GGUF model first."}

    if target_engine == "vllm-cpp" and lora_path:
        return {"ok": False, "backend": target_backend, "engine": target_engine, "error": "LoRA GGUF adapters require PrismML llama.cpp engine (not supported in vllm.cpp)."}

    if target_engine == "vllm-cpp":
        try:
            from backend_manager import inspect_gguf_quant, vllm_status
            if not vllm_status().get("ready"):
                return {"ok": False, "backend": target_backend, "engine": target_engine, "error": "vllm.cpp binary not installed yet."}
            qinfo = inspect_gguf_quant(model_path)
            if qinfo.get("is_ternary"):
                return {"ok": False, "backend": target_backend, "engine": target_engine, "error": f"vllm.cpp does not support ternary {qinfo.get('quant')} GGUFs. Select a non-ternary GGUF."}
        except Exception as exc:
            return {"ok": False, "backend": target_backend, "engine": target_engine, "error": str(exc)}

    # Check runtime availability and PQ2_0 compatibility before touching active server
    hw_script = Path(__file__).with_name("backend_manager.py")
    try:
        hw = json.loads(subprocess.check_output([str(hw_script), "hardware"], text=True, timeout=6.0))
        binfo = next((b for b in hw.get("backends", []) if b.get("id") == target_backend), None)
        is_pq2 = "pq2" in Path(model_path).name.lower()
        if target_engine == "prism-llama" and binfo and is_pq2 and not binfo.get("supports_pq2", False):
            extra_note = f"\nNote: {binfo.get('notes')}" if (not binfo.get("ready") and binfo.get("notes")) else ""
            return {
                "ok": False,
                "backend": target_backend,
                "error": (
                    f"{binfo.get('label', target_backend)} uses Arch upstream llama-cpp, which only supports standard GGUFs (Q4_K_M/Q5_K_M/Q8_0).\n"
                    "PrismML PQ2_0 ternary models require the Vulkan GPU or CPU Only runtime."
                    + extra_note
                ),
            }
        if binfo and not binfo.get("ready") and target_engine == "prism-llama":
            return {
                "ok": False,
                "backend": target_backend,
                "error": f"{binfo.get('label', target_backend)} runtime not ready ({binfo.get('notes', 'install runtime first')}).",
            }
    except Exception:
        pass

    alias = Path(model_path).stem
    env_vals["HERMES_BONSAI_MODEL"] = model_path
    env_vals["HERMES_LLM_ALIAS"] = alias
    env_vals["HERMES_BONSAI_MMPROJ"] = mmproj_path
    env_vals["HERMES_BONSAI_LORA"] = lora_path
    env_vals["HERMES_BONSAI_LORA_SCALE"] = f"{lora_scale:.2f}"
    env_vals["HERMES_LLM_ENGINE"] = target_engine
    env_vals["HERMES_LLM_BACKEND"] = target_backend
    env_vals["HERMES_LLM_CTX"] = str(ctx_size)
    env_vals["HERMES_LLM_KV_CACHE"] = kv_cache
    env_vals["HERMES_LLM_USE_MTP"] = "1" if (use_mtp and target_engine == "prism-llama") else "0"
    write_local_env(env_vals)

    sub_env = os.environ.copy()
    sub_env["HERMES_BENCH_STRICT"] = "1"

    subprocess.run([str(LLM_CTL), "stop"], env=sub_env, capture_output=True, text=True, check=False)
    t_load0 = time.monotonic()
    res = subprocess.run([str(LLM_CTL), "start"], env=sub_env, capture_output=True, text=True, check=False)
    startup_s = round(time.monotonic() - t_load0, 2)

    if res.returncode != 0 or not _http_ok("http://127.0.0.1:8089/health", timeout=1.0):
        # Capture the failed backend log BEFORE rollback overwrites llama-server.log
        err_tail = "\n".join((LOG_FILE.read_text(encoding="utf-8", errors="replace").splitlines() if LOG_FILE.is_file() else [])[-10:])
        write_local_env(prev_env)
        subprocess.run([str(LLM_CTL), "restart"], capture_output=True, text=True, check=False)
        return {
            "ok": False,
            "backend": target_backend,
            "error": (res.stderr.strip() or f"{target_backend.upper()} failed to load model.") + (f"\n{err_tail}" if err_tail else ""),
        }

    # Silent fixed-prompt generation benchmark (does NOT wake Dynamic Island or TTS!)
    bench_payload: dict[str, Any] = {
        "model": alias,
        "messages": [
            {"role": "system", "content": "Answer accurately and concisely."},
            {"role": "user", "content": _BENCH_PROMPT},
        ],
        "max_tokens": 140,
        "temperature": 0.0,
        "seed": 42,
        "stream": False,
    }
    if target_engine == "prism-llama":
        bench_payload.update({
            "cache_prompt": False,
            "id_slot": 0,
            "timings": True,
            "chat_template_kwargs": {"enable_thinking": False},
        })
    body = json.dumps(bench_payload).encode("utf-8")

    req = urllib.request.Request(
        "http://127.0.0.1:8089/v1/chat/completions",
        data=body,
        headers={"Content-Type": "application/json", "Authorization": "Bearer local"},
    )
    t_gen0 = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            resp = json.loads(r.read().decode("utf-8"))
    except Exception as exc:
        return {"ok": False, "backend": target_backend, "startup_s": startup_s, "error": f"Benchmark inference failed: {exc}"}
    wall_s = round(time.monotonic() - t_gen0, 2)

    timings = resp.get("timings") or {}
    usage = resp.get("usage") or {}
    prompt_n = int(timings.get("prompt_n") or usage.get("prompt_tokens") or 0)
    prompt_ms = float(timings.get("prompt_ms") or 0.0)
    prompt_tok_s = round(float(timings.get("prompt_per_second") or (prompt_n / max(0.01, prompt_ms / 1000.0) if prompt_ms else 0.0)), 1)
    gen_n = int(timings.get("predicted_n") or usage.get("completion_tokens") or 0)
    gen_ms = float(timings.get("predicted_ms") or 0.0)
    tok_s = round(float(timings.get("predicted_per_second") or (gen_n / max(0.01, wall_s - prompt_ms / 1000.0))), 1)
    draft_n = int(timings.get("draft_n") or 0)
    draft_acc = int(timings.get("draft_n_accepted") or 0)
    draft_pct = round(100.0 * draft_acc / draft_n, 1) if draft_n > 0 else 0.0

    # Keep config YAML aligned with loaded model
    cfg = load_config()
    cfg.setdefault("model", {})
    cfg["model"]["default"] = alias
    cfg["model"]["context_length"] = max(4096, ctx_size)
    save_config(cfg)

    return {
        "ok": True,
        "engine": target_engine,
        "backend": target_backend,
        "model_name": alias,
        "kv_cache": kv_cache,
        "ctx_size": ctx_size,
        "use_mtp": use_mtp,
        "startup_s": startup_s,
        "ttft_ms": round(prompt_ms, 1),
        "prompt_tokens": prompt_n,
        "prompt_tok_s": prompt_tok_s,
        "gen_tokens": gen_n,
        "gen_s": round(gen_ms / 1000.0, 2) if gen_ms else wall_s,
        "tok_s": tok_s,
        "total_s": wall_s,
        "rss_mb": _llama_rss_mb(),
        "draft_n": draft_n,
        "draft_accepted": draft_acc,
        "draft_accept_pct": draft_pct,
        "status": get_status(),
    }


def cmd_log(lines: int = 80) -> dict[str, Any]:
    if not LOG_FILE.is_file():
        return {"ok": True, "text": "(no llama-server.log yet)"}
    content = LOG_FILE.read_text(encoding="utf-8", errors="replace").splitlines()
    return {"ok": True, "text": "\n".join(content[-lines:])}


def _active_clone_ref(cfg: dict[str, Any]) -> str:
    tts = cfg.get("tts") or {}
    prov = str(tts.get("provider") or "").strip().lower()
    if prov == "fish":
        return str((tts.get("fish") or {}).get("ref_audio") or "")
    if prov == "omnivoice":
        return str((tts.get("omnivoice") or {}).get("ref_audio") or "")
    if prov == "zonos3":
        return str((tts.get("zonos3") or {}).get("ref_audio") or "")
    if prov == "pocket":
        return str((tts.get("pocket") or {}).get("ref_audio") or (tts.get("supertonic") or {}).get("ref_audio") or "")
    return str((tts.get("supertonic") or {}).get("ref_audio") or "")


def _maybe_prewarm_fish_clone(ref_path: str) -> str:
    """If FISH_AUDIO_API_KEY is present, upload & cache *ref_path* once so speech starts with 0ms upload lag."""
    if not ref_path or not Path(ref_path).is_file():
        return ""
    env = _read_dotenv()
    api_key = str(env.get("FISH_AUDIO_API_KEY") or env.get("FISH_API_KEY") or "").strip()
    if not api_key:
        return ""
    try:
        from tools.tts_tool_providers import _fish_resolve_reference_id
        return _fish_resolve_reference_id(api_key, "https://api.fish.audio/v1", ref_path, title=Path(ref_path).stem)
    except Exception:
        return ""


def list_voices() -> dict[str, Any]:
    VOICES_DIR.mkdir(parents=True, exist_ok=True)
    cfg = load_config()
    active_ref = _active_clone_ref(cfg)
    voices: list[dict[str, Any]] = []
    for p in sorted(VOICES_DIR.iterdir()):
        if p.suffix.lower() in {".wav", ".mp3", ".ogg", ".flac", ".m4a"} and p.is_file():
            txt_p = p.with_suffix(".txt")
            rvq_p = p.with_suffix(".rvq")
            emb_p = p.with_suffix(".emb.npy")
            transcript = txt_p.read_text(encoding="utf-8", errors="ignore").strip() if txt_p.is_file() else ""
            voices.append({
                "name": p.stem,
                "filename": p.name,
                "path": str(p),
                "size_kb": round(p.stat().st_size / 1024, 1),
                "active": str(p) == active_ref,
                "builtin": False,
                "transcript": transcript,
                "has_rvq": rvq_p.is_file() and rvq_p.stat().st_size > 32,
                "has_emb": emb_p.is_file() and emb_p.stat().st_size > 128,
            })
    sample_bria = MODELS_DIR / "tts" / "sherpa-onnx-pocket-tts-int8-2026-01-26" / "test_wavs" / "bria.wav"
    if sample_bria.is_file():
        voices.append({
            "name": "Bria (Sample)",
            "filename": sample_bria.name,
            "path": str(sample_bria),
            "size_kb": round(sample_bria.stat().st_size / 1024, 1),
            "active": str(sample_bria) == active_ref,
            "builtin": True,
            "transcript": "",
            "has_rvq": False,
        })
    return {"ok": True, "voices": voices, "active_ref": active_ref}


def _clone_build_hq(src_wav: Path, dst_wav: Path, transcript: str) -> dict[str, Any]:
    """Build a max-quality scripted voice clone: trim silence cleanly, pair exact transcript, & bake .rvq codes."""
    _to_mono_wav(src_wav, dst_wav)
    try:
        import soundfile as sf
        import numpy as np

        data, sr = sf.read(str(dst_wav), dtype="float32")
        if getattr(data, "ndim", 1) > 1:
            data = data[:, 0]
        if sr != 24000 and sr > 0 and len(data) > 1:
            n_out = max(1, int(round(len(data) * 24000.0 / sr)))
            xp = np.linspace(0.0, 1.0, len(data), endpoint=False)
            xnew = np.linspace(0.0, 1.0, n_out, endpoint=False)
            data = np.interp(xnew, xp, data).astype(np.float32)
            sr = 24000
        # Trim leading/trailing silence (< 0.01 RMS) while preserving full speech up to 10.5s
        hop = max(1, int(0.05 * sr))
        active_idx = [i for i in range(0, len(data), hop) if float(np.sqrt(np.mean(np.square(data[i:i + hop])))) >= 0.010]
        if active_idx:
            start = max(0, active_idx[0] - int(0.12 * sr))
            end = min(len(data), active_idx[-1] + hop + int(0.18 * sr))
            data = data[start:end]
        if len(data) > int(10.5 * sr):
            win = int(9.5 * sr)
            step = max(1, int(0.25 * sr))
            best_i, best_r = 0, -1.0
            for i in range(0, max(1, len(data) - win + 1), step):
                r = float(np.sqrt(np.mean(np.square(data[i:i + win]))))
                if r > best_r:
                    best_r, best_i = r, i
            data = data[best_i:best_i + win]
        sf.write(str(dst_wav), data, sr, subtype="PCM_16")
    except Exception:
        pass

    txt_p = dst_wav.with_suffix(".txt")
    clean_txt = str(transcript or "").strip()
    if not clean_txt:
        try:
            from tools.transcription_tools import transcribe_audio
            tr = transcribe_audio(str(dst_wav))
            clean_txt = str((tr or {}).get("transcript") or (tr or {}).get("text") or "").strip()
        except Exception:
            clean_txt = ""
    if clean_txt:
        txt_p.write_text(clean_txt + "\n", encoding="utf-8")

    # Pre-encode full RVQ latents with omnivoice-codec if OmniVoice C++ is installed
    rvq_p = dst_wav.with_suffix(".rvq")
    rvq_ok = False
    codec_err = ""
    codec_bin = HERMES_HOME / ".tools" / "omnivoice-cpp" / "build" / "omnivoice-codec"
    from backend_manager import omnivoice_status
    ov = omnivoice_status()
    tok_model = str(ov.get("codec_model") or "")
    dev_flag = str(ov.get("device") or "")
    if codec_bin.is_file() and tok_model and Path(tok_model).is_file():
        env = os.environ.copy()
        ld_prev = env.get("LD_LIBRARY_PATH", "")
        env["LD_LIBRARY_PATH"] = f"{codec_bin.parent}:{ld_prev}" if ld_prev else str(codec_bin.parent)
        cmd = [str(codec_bin), "--model", tok_model, "-i", str(dst_wav)]
        if dev_flag:
            cmd += ["--device", dev_flag]
        res = subprocess.run(cmd, env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120, check=False)
        rvq_ok = res.returncode == 0 and rvq_p.is_file() and rvq_p.stat().st_size > 32
        if not rvq_ok:
            codec_err = (res.stderr or res.stdout or "").strip()[-160:]

    # Pre-encode 192-d speaker embedding via spk-encoder-cli if ZONOS3-Mini is installed
    emb_p = dst_wav.with_suffix(".emb.npy")
    emb_ok = False
    try:
        from backend_manager import zonos3_status
        z3 = zonos3_status()
        spk_cli = Path(str(z3.get("spk_encoder_cli") or ""))
        spk_gguf = Path(str(z3.get("spk_encoder") or ""))
        if spk_cli.is_file() and spk_gguf.is_file():
            env = os.environ.copy()
            ld_prev = env.get("LD_LIBRARY_PATH", "")
            env["LD_LIBRARY_PATH"] = f"{spk_cli.parent}:{ld_prev}" if ld_prev else str(spk_cli.parent)
            res = subprocess.run(
                [str(spk_cli), str(spk_gguf), "--audio", str(dst_wav), str(emb_p), "--cpu"],
                env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=90, check=False,
            )
            emb_ok = res.returncode == 0 and emb_p.is_file() and emb_p.stat().st_size > 128
    except Exception:
        pass

    return {"transcript": clean_txt, "has_rvq": rvq_ok, "has_emb": emb_ok, "codec_error": codec_err}


def _to_mono_wav(src: Path, dst: Path) -> None:
    if shutil.which("ffmpeg"):
        # Clean studio speech preprocessing: remove sub-75Hz mic rumble, light spectral denoise, loudness normalization
        res = subprocess.run(
            [
                "ffmpeg", "-y", "-i", str(src), "-vn",
                "-af", "highpass=f=75,afftdn=nf=-22:tn=1,loudnorm=I=-16:TP=-1.5:LRA=7",
                "-ac", "1", "-ar", "24000", "-sample_fmt", "s16", str(dst),
            ],
            capture_output=True, text=True, check=False,
        )
        if res.returncode == 0 and dst.is_file():
            return
        res = subprocess.run(
            ["ffmpeg", "-y", "-i", str(src), "-ac", "1", "-ar", "24000", "-sample_fmt", "s16", str(dst)],
            capture_output=True, text=True, check=False,
        )
        if res.returncode == 0 and dst.is_file():
            return
    shutil.copy2(src, dst)


def cmd_voices(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "list"
    if sub == "list":
        return list_voices()

    if sub == "builtin":
        from tools.tts_tool_local import list_tts_speakers
        cfg = load_config()
        tts_cfg = cfg.get("tts") or {}
        prov = args[1] if len(args) > 1 and args[1] else str(tts_cfg.get("provider") or "supertonic")
        mdir = args[2] if len(args) > 2 else str(((tts_cfg.get(prov) or {}).get("model_dir")) or "")
        return {"ok": True, "provider": prov, "model_dir": mdir, "speakers": list_tts_speakers(prov, mdir)}

    if sub == "set_model":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        cfg = load_config()
        tts = cfg.setdefault("tts", {})
        prov = str(payload.get("provider") or tts.get("provider") or "supertonic").strip()
        tts["provider"] = prov
        sec = tts.setdefault(prov, {})
        if "model_dir" in payload:
            sec["model_dir"] = str(payload["model_dir"])
        if "sid" in payload:
            sec["sid"] = int(payload["sid"])
        if "speed" in payload:
            sec["speed"] = float(payload["speed"])
        if payload.get("clear_clone"):
            tts.setdefault("supertonic", {})["ref_audio"] = ""
        save_config(cfg)
        if _daemon_alive():
            _daemon_rpc({"cmd": "tts_reload"})
        from tools.tts_tool_local import list_tts_speakers
        return {"ok": True, "provider": prov, "speakers": list_tts_speakers(prov, str(sec.get("model_dir") or "")), **get_status()}

    if sub == "set_active":
        ref_path = args[1] if len(args) > 1 else ""
        cfg = load_config()
        tts = cfg.setdefault("tts", {})
        cur_prov = str(tts.get("provider") or "supertonic").strip().lower()
        if not ref_path:
            tts.setdefault("supertonic", {})["ref_audio"] = ""
            if "pocket" in tts:
                tts["pocket"]["ref_audio"] = ""
            if "zonos3" in tts:
                tts["zonos3"]["ref_audio"] = ""
            if "fish" in tts:
                tts["fish"]["ref_audio"] = ""
                tts["fish"]["reference_id"] = ""
            if "omnivoice" in tts:
                tts["omnivoice"]["ref_audio"] = ""
        elif cur_prov == "fish":
            fsec = tts.setdefault("fish", {})
            fsec["ref_audio"] = ref_path
            fsec["model"] = str(fsec.get("model") or "s2.1-pro-free")
            ref_id = _maybe_prewarm_fish_clone(ref_path)
            if ref_id:
                fsec["reference_id"] = ref_id
        elif cur_prov == "omnivoice":
            osec = tts.setdefault("omnivoice", {})
            osec["ref_audio"] = ref_path
            tts["provider"] = "omnivoice"
        elif cur_prov == "zonos3":
            zsec = tts.setdefault("zonos3", {})
            zsec["ref_audio"] = ref_path
            tts["provider"] = "zonos3"
        elif cur_prov == "pocket":
            psec = tts.setdefault("pocket", {})
            psec["ref_audio"] = ref_path
            tts.setdefault("supertonic", {})["ref_audio"] = ref_path
            tts["provider"] = "pocket"
        else:
            tts.setdefault("pocket", {})["ref_audio"] = ref_path
            tts.setdefault("supertonic", {})["ref_audio"] = ref_path
            tts["provider"] = "pocket"
        save_config(cfg)
        if _daemon_alive():
            _daemon_rpc({"cmd": "tts_reload"})
        return {**list_voices(), **get_status()}

    if sub == "delete" and len(args) > 1:
        target = Path(args[1]).resolve()
        if VOICES_DIR.resolve() in target.parents and target.is_file():
            target.unlink()
            for side in (target.with_suffix(".txt"), target.with_suffix(".rvq"), target.with_suffix(".emb.npy")):
                with suppress(OSError):
                    if side.is_file():
                        side.unlink()
        cfg = load_config()
        changed = False
        for sec_name in ("supertonic", "pocket", "zonos3", "fish", "omnivoice"):
            sec = (cfg.get("tts") or {}).get(sec_name)
            if isinstance(sec, dict) and str(sec.get("ref_audio") or "") == str(target):
                sec["ref_audio"] = ""
                if sec_name == "omnivoice":
                    sec["ref_text"] = ""
                changed = True
        if changed:
            save_config(cfg)
            if _daemon_alive():
                _daemon_rpc({"cmd": "tts_reload"})
        return list_voices()

    if sub in ("import", "clone_build"):
        if sub == "clone_build":
            payload = json.loads(args[1]) if len(args) > 1 else {}
            src = Path(str(payload.get("path") or "")).expanduser()
            raw_name = str(payload.get("name") or "")
            script_text = str(payload.get("transcript") or "")
        else:
            if len(args) < 2:
                return {"error": "Audio file path is required"}
            src = Path(args[1]).expanduser()
            raw_name = args[2] if len(args) > 2 else ""
            script_text = args[3] if len(args) > 3 else ""

        if not src.is_file():
            return {"error": f"Audio file not found: {src}"}
        safe = re.sub(r"[^A-Za-z0-9_-]+", "_", raw_name or src.stem).strip("_") or f"voice_{int(time.time())}"
        VOICES_DIR.mkdir(parents=True, exist_ok=True)
        dst = VOICES_DIR / f"{safe}.wav"
        build_meta = _clone_build_hq(src, dst, script_text)

        cfg = load_config()
        tts = cfg.setdefault("tts", {})
        cur_prov = str(tts.get("provider") or "supertonic").strip().lower()
        if cur_prov == "fish":
            fsec = tts.setdefault("fish", {})
            fsec["ref_audio"] = str(dst)
            fsec["model"] = str(fsec.get("model") or "s2.1-pro-free")
            ref_id = _maybe_prewarm_fish_clone(str(dst))
            if ref_id:
                fsec["reference_id"] = ref_id
        elif cur_prov == "omnivoice":
            osec = tts.setdefault("omnivoice", {})
            osec["ref_audio"] = str(dst)
            if build_meta.get("transcript"):
                osec["ref_text"] = build_meta["transcript"]
            tts["provider"] = "omnivoice"
        elif cur_prov == "zonos3":
            zsec = tts.setdefault("zonos3", {})
            zsec["ref_audio"] = str(dst)
            tts["provider"] = "zonos3"
        else:
            psec = tts.setdefault("pocket", {})
            psec["ref_audio"] = str(dst)
            psec["clone_steps"] = max(12, int(psec.get("clone_steps") or 12))
            tts.setdefault("supertonic", {})["ref_audio"] = str(dst)
            tts["provider"] = "pocket"
        save_config(cfg)
        if _daemon_alive():
            _daemon_rpc({"cmd": "tts_reload"})
        res = {**list_voices(), **get_status()}
        res["imported"] = str(dst)
        res["clone_meta"] = build_meta
        return res

    if sub == "speak":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        text = str(payload.get("text") or "").strip()
        if not text:
            return {"error": "Text is required"}
        ref_audio = str(payload.get("clone_voice") or "").strip() or None
        cur_prov = str((load_config().get("tts") or {}).get("provider") or "supertonic")
        if payload.get("play", True) and _daemon_alive():
            rpc = _daemon_rpc({
                "cmd": "tts_enqueue",
                "text": text,
                "clear_previous": bool(payload.get("clear_previous", True)),
                "clone_voice": ref_audio or "",
            })
            if rpc.get("ok"):
                lbl = (
                    f"{cur_prov} (clone)"
                    if (ref_audio and cur_prov in ("fish", "omnivoice", "zonos3"))
                    else ("pocket (HQ clone)" if (ref_audio or cur_prov == "pocket") else cur_prov)
                )
                return {"success": True, "provider": lbl}
        speed = payload.get("speed")
        out_dir = HERMES_HOME / "audio_cache"
        out_dir.mkdir(parents=True, exist_ok=True)
        out_wav = out_dir / f"ui_{int(time.time() * 1000)}.wav"
        from tools.tts_tool import text_to_speech_tool
        raw = json.loads(text_to_speech_tool(
            text=text,
            output_path=str(out_wav),
            speed=float(speed) if speed is not None else None,
            clone_voice=ref_audio,
        ))
        if raw.get("success") and Path(raw.get("file_path", "")).is_file():
            if payload.get("play", True) and shutil.which("pw-play"):
                subprocess.Popen(["pw-play", raw["file_path"]], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return raw

    return {"error": f"unknown voices subcommand: {sub}"}


def cmd_stt(args: list[str]) -> dict[str, Any]:
    if not args:
        return {"error": "audio path or subcommand required"}
    sub = args[0]
    if sub == "list":
        return {"ok": True, "stt": get_status()["stt"], "models": discover_models()["stt_models"]}
    if sub == "set_model":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        cfg = load_config()
        stt = cfg.setdefault("stt", {})
        prov = str(payload.get("provider") or stt.get("provider") or "sherpa_qwen3").strip()
        stt["provider"] = prov
        sec = stt.setdefault(prov, {})
        if payload.get("model_dir"):
            sec["model_dir"] = str(payload["model_dir"])
        if payload.get("language"):
            sec["language"] = str(payload["language"])
            stt["language"] = str(payload["language"])
        save_config(cfg)
        if _daemon_alive():
            _daemon_rpc({"cmd": "stt_reload"})
        return {"ok": True, **get_status()}
    if sub == "record":
        _ensure_daemon()
        return _daemon_rpc({"cmd": "stt_once", "duration": float(args[1]) if len(args) > 1 else 12.0}, timeout=20.0)
    from tools.transcription_tools import transcribe_audio
    return transcribe_audio(args[0])


def cmd_wakeword(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "status"
    kw_dir = HERMES_HOME / "cache" / "wakewords" / "sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01"

    def _compile_phrase(phrase: str) -> list[str]:
        import sentencepiece as spm
        sp = spm.SentencePieceProcessor(model_file=str(kw_dir / "bpe.model"))
        return sp.encode(phrase.upper().strip(), out_type=str)

    if sub == "compile":
        phrase = " ".join(args[1:]).strip() or "hey hermes"
        toks = _compile_phrase(phrase)
        return {"ok": bool(toks), "phrase": phrase, "tokens": toks}

    if sub == "set":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        cfg = load_config()
        ww = cfg.setdefault("wake_word", {})
        if "enabled" in payload:
            ww["enabled"] = bool(payload["enabled"])
        if "phrase" in payload and str(payload["phrase"]).strip():
            ww["phrase"] = str(payload["phrase"]).strip().lower()
        if "sensitivity" in payload:
            ww["sensitivity"] = max(0.05, min(0.95, float(payload["sensitivity"])))
        ww["provider"] = "sherpa"
        save_config(cfg)
        if _daemon_alive():
            _daemon_rpc({"cmd": "wake_reload"})
        toks = _compile_phrase(ww.get("phrase", "hey atrium"))
        return {"ok": True, "phrase": ww.get("phrase"), "enabled": ww.get("enabled"), "sensitivity": ww.get("sensitivity"), "tokens": toks}

    if sub == "calibrate":
        phrase = " ".join(args[1:]).strip() or get_status()["wakeword"]["phrase"]
        from tools.wake_word_engines import calibrate_wakeword_with_tts
        res = calibrate_wakeword_with_tts(phrase)
        if _daemon_alive():
            _daemon_rpc({"cmd": "wake_reload"})
        return res

    if sub == "listen":
        import numpy as np
        import sounddevice as sd
        from tools.wake_word import load_wake_word_config
        from tools.wake_word_engines import _SherpaKwsEngine

        cfg = load_wake_word_config()
        engine = _SherpaKwsEngine(cfg)
        phrase = str(cfg.get("phrase", "hey hermes"))
        print(json.dumps({"type": "ready", "phrase": phrase}), flush=True)
        with sd.InputStream(samplerate=16000, channels=1, dtype="int16", blocksize=engine.frame_length) as stream:
            while True:
                data, _ = stream.read(engine.frame_length)
                frame = np.asarray(data[:, 0], dtype=np.int16)
                if engine.process(frame):
                    print(json.dumps({"type": "wakeword", "phrase": phrase, "ts": time.time()}), flush=True)

    return {"error": f"unknown wakeword subcommand: {sub}"}


def cmd_config(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "get"
    if sub == "get":
        return get_status()
    if sub == "set":
        patch = json.loads(args[1])
        cfg = load_config()
        if "reasoning_effort" in patch:
            eff = str(patch["reasoning_effort"]).strip().lower()
            cfg.setdefault("agent", {})["reasoning_effort"] = eff
            env_vals = read_local_env()
            env_vals["HERMES_LLM_REASONING"] = "off" if eff == "low" else "on"
            write_local_env(env_vals)
        if "verbose" in patch:
            cfg.setdefault("agent", {})["verbose"] = bool(patch["verbose"])
        if "show_thinking" in patch:
            cfg.setdefault("agent", {})["show_thinking"] = bool(patch["show_thinking"])
        if "max_turns" in patch:
            cfg.setdefault("agent", {})["max_turns"] = max(1, int(patch["max_turns"]))
        if "idle_offload_minutes" in patch:
            try:
                cfg.setdefault("agent", {})["idle_offload_minutes"] = max(0, min(240, int(patch["idle_offload_minutes"])))
            except (TypeError, ValueError):
                cfg.setdefault("agent", {})["idle_offload_minutes"] = 10
        if "max_subagents" in patch:
            try:
                max_sub = max(1, min(12, int(patch["max_subagents"])))
            except (TypeError, ValueError):
                max_sub = 3
            cfg.setdefault("delegation", {})["max_concurrent_children"] = max_sub
            cfg.setdefault("orchestrator", {})["max_subagents"] = max_sub
        if "memory_enabled" in patch:
            cfg.setdefault("memory", {})["memory_enabled"] = bool(patch["memory_enabled"])
        if "user_profile_enabled" in patch:
            cfg.setdefault("memory", {})["user_profile_enabled"] = bool(patch["user_profile_enabled"])
        if "tts_sid" in patch:
            cfg.setdefault("tts", {}).setdefault("supertonic", {})["sid"] = int(patch["tts_sid"])
        if "tts_speed" in patch:
            cfg.setdefault("tts", {}).setdefault("supertonic", {})["speed"] = float(patch["tts_speed"])
        if "tts_steps" in patch:
            cfg.setdefault("tts", {}).setdefault("supertonic", {})["num_steps"] = max(2, int(patch["tts_steps"]))
        if "clone_steps" in patch:
            steps = max(4, min(24, int(patch["clone_steps"])))
            cfg.setdefault("tts", {}).setdefault("supertonic", {})["clone_steps"] = steps
            cfg.setdefault("tts", {}).setdefault("pocket", {})["clone_steps"] = steps
        save_config(cfg)
        if _daemon_alive() and (
            "reasoning_effort" in patch
            or "memory_enabled" in patch
            or "user_profile_enabled" in patch
            or "max_subagents" in patch
        ):
            _daemon_rpc({"cmd": "rewarm"}, timeout=2.0)
        return get_status()
    return {"error": f"unknown config subcommand: {sub}"}


def cmd_orchestrator(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "get"
    if sub == "get":
        cfg = load_config()
        try:
            from backend_manager import vllm_status
            vinfo = vllm_status()
        except Exception:
            vinfo = {"installed": False, "ready": False}
        return {"ok": True, "orchestrator": _default_orchestrator_cfg(cfg), "vllm": vinfo}
    if sub == "install-vllm":
        try:
            from backend_manager import install_vllm_cpp
            return install_vllm_cpp()
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
    if sub == "set":
        patch = json.loads(args[1]) if len(args) > 1 else {}
        cfg = load_config()
        orch = cfg.setdefault("orchestrator", {})
        if "subagent_mode" in patch:
            sm = str(patch["subagent_mode"] or "api").strip().lower()
            if sm not in {"api", "local_vllm"}:
                return {"ok": False, "error": f"Invalid subagent_mode: {sm}"}
            orch["subagent_mode"] = sm
        for k in (
            "subagent_api_provider",
            "subagent_api_model",
            "subagent_api_base_url",
            "subagent_api_key_env",
            "subagent_local_mmproj_path",
            "subagent_local_backend",
            "subagent_local_kv",
        ):
            if k in patch:
                orch[k] = str(patch[k] or "").strip()
        if "subagent_local_model_path" in patch:
            mpath = str(patch["subagent_local_model_path"] or "").strip()
            if mpath:
                try:
                    from backend_manager import inspect_gguf_quant
                    qi = inspect_gguf_quant(mpath)
                    if qi.get("is_ternary"):
                        return {
                            "ok": False,
                            "error": f"Orchestrator Local Engine (vllm.cpp) requires non-ternary GGUF; '{Path(mpath).name}' is {qi.get('quant')}.",
                        }
                except Exception:
                    pass
            orch["subagent_local_model_path"] = mpath
        if "subagent_local_ctx" in patch:
            try:
                orch["subagent_local_ctx"] = max(4096, int(patch["subagent_local_ctx"]))
            except (TypeError, ValueError):
                pass
        if "max_subagents" in patch:
            try:
                max_sub = max(1, min(12, int(patch["max_subagents"])))
            except (TypeError, ValueError):
                max_sub = 3
            orch["max_subagents"] = max_sub
            cfg.setdefault("delegation", {})["max_concurrent_children"] = max_sub
        if "inherit_all_tools" in patch:
            orch["inherit_all_tools"] = bool(patch["inherit_all_tools"])
        if "last_reporter" in patch:
            orch["last_reporter"] = bool(patch["last_reporter"])
        save_config(cfg)
        if _daemon_alive():
            _daemon_rpc({"cmd": "reload_env"}, timeout=2.0)
        return {"ok": True, "orchestrator": _default_orchestrator_cfg(cfg), "status": get_status()}
    return {"error": f"unknown orchestrator subcommand: {sub}"}


def cmd_gateway(args: list[str]) -> dict[str, Any]:
    action = args[0] if args else "status"
    if action in {"start", "stop", "restart"}:
        subprocess.run(["systemctl", "--user", action, "hermes-gateway.service"], capture_output=True, text=True, check=False)
    return {"ok": True, "gateway": _gateway_status()}


def _encode_image_data_url(path: str) -> str | None:
    p = Path(path).expanduser()
    if not p.is_file():
        return None
    ext = p.suffix.lower().lstrip(".") or "png"
    mime = "jpeg" if ext in {"jpg", "jpeg"} else ext
    b64 = base64.b64encode(p.read_bytes()).decode("ascii")
    return f"data:image/{mime};base64,{b64}"


def cmd_chat(payload_raw: str) -> int:
    payload = json.loads(payload_raw)
    agent_mode = bool(payload.get("agent_mode", False))
    mode = str(payload.get("mode") or ("agent" if agent_mode else "fast")).strip().lower()
    if mode not in {"fast", "agent", "orchestrator"}:
        mode = "agent" if agent_mode else "fast"
    prompt = str(payload.get("prompt") or "").strip()
    image_path = str(payload.get("image_path") or "").strip()
    messages = payload.get("messages") or []
    speak = bool(payload.get("speak", False))
    session_id = str(payload.get("session_id") or "").strip()

    # Route through persistent low-latency anid_daemon so STT/TTS/Agent stay hot in RAM!
    if _ensure_daemon():
        history = [{"role": m.get("role", "user"), "content": str(m.get("content") or "")} for m in messages[:-1] if m.get("content")]
        images = [image_path] if image_path and os.path.isfile(image_path) else []
        _daemon_stream({
            "cmd": "chat_stream",
            "prompt": prompt,
            "mode": mode,
            "images": images,
            "history": history,
            "speak": speak,
            "session_id": session_id,
        })
        return 0

    # Fallback if daemon fails to start
    if not _http_ok("http://127.0.0.1:8089/health", timeout=0.6):
        print(json.dumps({"type": "status", "text": "Starting local LLM server..."}), flush=True)
        res = subprocess.run([str(LLM_CTL), "ensure"], capture_output=True, text=True, check=False)
        if res.returncode != 0:
            print(json.dumps({"type": "error", "error": res.stderr.strip() or "Failed to start local LLM"}), flush=True)
            return 1

    if mode in {"agent", "orchestrator"}:
        t_start = time.monotonic()
        t_first_tok: float | None = None
        last_stat_t = 0.0
        streamed_chunks = 0
        cmd = [str(HERMES_BIN), "chat", "-q", prompt, "--oneshot", "--format", "stream-json", "--yolo"]
        if image_path and os.path.isfile(image_path):
            cmd.extend(["--image", image_path])
        if session_id:
            cmd.extend(["--resume", session_id])
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
        assert proc.stdout is not None
        got_result = False
        for raw_line in proc.stdout:
            line = raw_line.strip()
            if not line.startswith("{"):
                continue
            try:
                ev = json.loads(line)
            except ValueError:
                continue
            etype = ev.get("type")
            if etype == "text":
                now = time.monotonic()
                if t_first_tok is None:
                    t_first_tok = now
                streamed_chunks += 1
                print(json.dumps({"type": "delta", "text": ev.get("text", "")}), flush=True)
                if now - last_stat_t >= 0.25:
                    last_stat_t = now
                    dt = max(0.05, now - t_first_tok)
                    print(json.dumps({"type": "stats", "tok_s": round(streamed_chunks / dt, 1), "gen_tokens": streamed_chunks, "prompt_tokens": 0, "elapsed_s": round(now - t_start, 1)}), flush=True)
            elif etype == "tool_use":
                print(json.dumps({"type": "tool", "name": ev.get("name", ""), "input": ev.get("input", {})}), flush=True)
            elif etype == "tool_result":
                print(json.dumps({"type": "tool_done", "name": ev.get("name", ""), "is_error": bool(ev.get("is_error"))}), flush=True)
            elif etype == "result":
                got_result = True
                toks = ev.get("tokens") or {}
                out_n = int(toks.get("output") or streamed_chunks)
                in_n = int(toks.get("input") or 0)
                dur_s = round((ev.get("duration_ms") or ((time.monotonic() - t_start) * 1000)) / 1000.0, 2)
                gen_dt = max(0.05, time.monotonic() - (t_first_tok or t_start))
                tok_s = round(out_n / gen_dt, 1) if out_n > 0 else 0.0
                final_stats = {"tok_s": tok_s, "gen_tokens": out_n, "prompt_tokens": in_n, "elapsed_s": dur_s}
                print(json.dumps({"type": "stats", **final_stats}), flush=True)
                print(json.dumps({"type": "done", "text": ev.get("text", ""), "session_id": ev.get("session_id", ""), "tokens": toks, "stats": final_stats}), flush=True)
        rc = proc.wait()
        if not got_result and rc != 0:
            err = (proc.stderr.read() if proc.stderr else "").strip()
            print(json.dumps({"type": "error", "error": err or f"hermes exited {rc}"}), flush=True)
        return 0

    # Fast Direct Streaming Mode via local OpenAI-compatible llama-server.
    cfg = load_config()
    model_id = (cfg.get("model") or {}).get("default", "Ternary-Bonsai-2-9B-PQ2_0")
    reasoning = str((cfg.get("agent") or {}).get("reasoning_effort", "medium")).lower()
    if reasoning == "low":
        fast_sys = "You are Atrium AI on Atrium OS, running locally on the user's machine. Be concise, clear, and helpful."
    else:
        fast_sys = (
            "You are Atrium AI on Atrium OS, running locally on the user's machine. For EVERY reply, ALWAYS think deeply and "
            "thoroughly inside <thought>...</thought> tags FIRST before writing any answer: break down constraints and edge cases, "
            "work out every intermediate calculation/step explicitly, verify your logic, close </thought>, and ONLY THEN write "
            "your clear Markdown final answer (never use <answer> tags)."
        )
    api_msgs: list[dict[str, Any]] = [
        {"role": "system", "content": fast_sys}
    ]
    for m in messages[:-1]:
        role = m.get("role", "user")
        content = str(m.get("content") or "")
        if role in {"user", "assistant"} and content:
            api_msgs.append({"role": role, "content": content})

    if image_path and os.path.isfile(image_path):
        data_url = _encode_image_data_url(image_path)
        if data_url:
            api_msgs.append({
                "role": "user",
                "content": [
                    {"type": "text", "text": prompt or "Inspect this image."},
                    {"type": "image_url", "image_url": {"url": data_url}},
                ],
            })
        else:
            api_msgs.append({"role": "user", "content": prompt})
    else:
        api_msgs.append({"role": "user", "content": prompt})

    eng = str(_read_engine_meta().get("engine") or read_local_env().get("HERMES_LLM_ENGINE") or "prism-llama").strip().lower()
    req_payload: dict[str, Any] = {
        "model": model_id,
        "messages": api_msgs,
        "stream": True,
        "stream_options": {"include_usage": True},
        "max_tokens": 4096 if reasoning == "high" else (3072 if reasoning == "medium" else 2048),
        "temperature": 0.65 if reasoning != "low" else 0.7,
    }
    if eng != "vllm-cpp":
        req_payload["timings_per_token"] = True
        req_payload["chat_template_kwargs"] = {"enable_thinking": reasoning != "low"}
    body = json.dumps(req_payload).encode("utf-8")

    req = urllib.request.Request(
        "http://127.0.0.1:8089/v1/chat/completions",
        data=body,
        headers={"Content-Type": "application/json", "Authorization": "Bearer local"},
    )
    full_text: list[str] = []
    tag_buf = ""
    in_tag_think = False
    tag_close = "</think>"
    _think_open_tags = ("<think>", "<thought>", "<thinking>", "<reasoning>")
    t_start = time.monotonic()
    t_first_tok: float | None = None
    last_stat_t = 0.0
    streamed_toks = 0
    final_stats: dict[str, Any] = {"tok_s": 0.0, "gen_tokens": 0, "prompt_tokens": 0, "elapsed_s": 0.0}
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            for raw in resp:
                line = raw.decode("utf-8", errors="replace").strip()
                if not line.startswith("data:"):
                    continue
                data_str = line[5:].strip()
                if data_str == "[DONE]":
                    break
                try:
                    chunk = json.loads(data_str)
                except ValueError:
                    continue
                delta = ((chunk.get("choices") or [{}])[0]).get("delta") or {}
                got_piece = False
                if delta.get("reasoning_content"):
                    got_piece = True
                    print(json.dumps({"type": "reasoning", "text": delta["reasoning_content"]}), flush=True)
                if delta.get("content"):
                    got_piece = True
                    tag_buf += delta["content"]
                    while tag_buf:
                        if not in_tag_think:
                            low = tag_buf.lower()
                            best_i, best_len = -1, 0
                            for ot in _think_open_tags:
                                i = low.find(ot)
                                if i != -1 and (best_i == -1 or i < best_i):
                                    best_i, best_len = i, len(ot)
                            if best_i != -1:
                                vis = tag_buf[:best_i]
                                if vis:
                                    full_text.append(vis)
                                    print(json.dumps({"type": "delta", "text": vis}), flush=True)
                                tag_close = tag_buf[best_i:best_i + best_len].lower().replace("<", "</", 1)
                                tag_buf = tag_buf[best_i + best_len:]
                                in_tag_think = True
                                continue
                            lt = tag_buf.rfind("<")
                            if lt != -1 and len(tag_buf) - lt <= 12:
                                vis = tag_buf[:lt]
                                tag_buf = tag_buf[lt:]
                            else:
                                vis = tag_buf
                                tag_buf = ""
                            if vis:
                                vis_clean = re.sub(r"</?answer>", "", vis, flags=re.I)
                                if vis_clean:
                                    full_text.append(vis_clean)
                                    print(json.dumps({"type": "delta", "text": vis_clean}), flush=True)
                            break
                        else:
                            idx = tag_buf.lower().find(tag_close)
                            if idx != -1:
                                piece = tag_buf[:idx]
                                if piece:
                                    print(json.dumps({"type": "reasoning", "text": piece}), flush=True)
                                tag_buf = tag_buf[idx + len(tag_close):]
                                in_tag_think = False
                                continue
                            lt = tag_buf.rfind("<")
                            if lt != -1 and len(tag_buf) - lt <= 13:
                                piece = tag_buf[:lt]
                                tag_buf = tag_buf[lt:]
                            else:
                                piece = tag_buf
                                tag_buf = ""
                            if piece:
                                print(json.dumps({"type": "reasoning", "text": piece}), flush=True)
                            break

                now = time.monotonic()
                if got_piece:
                    if t_first_tok is None:
                        t_first_tok = now
                    streamed_toks += 1
                timings = chunk.get("timings")
                usage = chunk.get("usage")
                if isinstance(timings, dict) and timings.get("predicted_n") is not None:
                    final_stats = {
                        "tok_s": round(float(timings.get("predicted_per_second") or 0.0), 1),
                        "gen_tokens": int(timings.get("predicted_n") or streamed_toks),
                        "prompt_tokens": int(timings.get("prompt_n") or 0),
                        "prompt_tok_s": round(float(timings.get("prompt_per_second") or 0.0), 1),
                        "elapsed_s": round(now - t_start, 2),
                    }
                    print(json.dumps({"type": "stats", **final_stats}), flush=True)
                elif got_piece and (now - last_stat_t >= 0.2):
                    last_stat_t = now
                    gen_dt = max(0.05, now - (t_first_tok or now))
                    final_stats = {
                        "tok_s": round(streamed_toks / gen_dt, 1),
                        "gen_tokens": int((usage or {}).get("completion_tokens") or streamed_toks),
                        "prompt_tokens": int((usage or {}).get("prompt_tokens") or 0),
                        "elapsed_s": round(now - t_start, 1),
                    }
                    print(json.dumps({"type": "stats", **final_stats}), flush=True)
    except Exception as exc:
        print(json.dumps({"type": "error", "error": str(exc)}), flush=True)
        return 1

    if tag_buf and not in_tag_think:
        tail_clean = re.sub(r"</?answer>", "", tag_buf, flags=re.I)
        if tail_clean:
            full_text.append(tail_clean)
            print(json.dumps({"type": "delta", "text": tail_clean}), flush=True)

    if final_stats["gen_tokens"] == 0 and streamed_toks > 0:
        now = time.monotonic()
        gen_dt = max(0.05, now - (t_first_tok or t_start))
        final_stats = {"tok_s": round(streamed_toks / gen_dt, 1), "gen_tokens": streamed_toks, "prompt_tokens": final_stats.get("prompt_tokens", 0), "elapsed_s": round(now - t_start, 2)}
    print(json.dumps({"type": "done", "text": "".join(full_text), "session_id": session_id, "stats": final_stats}), flush=True)
    return 0


def _clean_session_title(raw: str, fallback: str = "New Chat") -> str:
    txt = (raw or "").strip()
    if not txt:
        return fallback
    txt = re.sub(r"<[^>]+>", " ", txt)
    txt = re.sub(r"\s+", " ", txt).strip()
    if not txt or re.match(r"^local-[0-9a-f]{24,}$", txt, re.IGNORECASE):
        return fallback
    if len(txt) > 44:
        return txt[:43].rstrip() + "…"
    return txt


def _is_synthetic_probe(text: str) -> bool:
    low = (text or "").strip().lower()
    if not low:
        return False
    return (
        low.startswith("reply with exactly:")
        or low.startswith("call the screen_vision tool right now")
        or low == "say hi in 5 words."
    )


def cmd_sessions() -> dict[str, Any]:
    db = HERMES_HOME / "state.db"
    if not db.is_file():
        return {"ok": True, "sessions": []}
    rows = []
    try:
        con = sqlite3.connect(str(db), timeout=5.0)
        cur = con.execute(
            """
            SELECT s.id,
                   COALESCE(s.title, '') AS title,
                   COALESCE(s.last_activity_at, s.started_at) AS ts,
                   COALESCE(s.message_count, 0) AS msg_count,
                   COALESCE(s.model, '') AS model,
                   (
                       SELECT m.content FROM messages m
                       WHERE m.session_id = s.id AND m.role = 'user'
                         AND TRIM(COALESCE(m.content, '')) != ''
                       ORDER BY m.id ASC LIMIT 1
                   ) AS first_user
            FROM sessions s
            WHERE COALESCE(s.hidden, 0) = 0
              AND COALESCE(s.archived, 0) = 0
              AND COALESCE(s.source, '') NOT IN ('cron', 'subagent')
            ORDER BY COALESCE(s.last_activity_at, s.started_at) DESC
            LIMIT 60
            """
        )
        for sid, title, ts, msg_count, model, first_user in cur.fetchall():
            first_user_str = str(first_user or "").strip()
            if int(msg_count or 0) == 0 and not first_user_str:
                continue
            if _is_synthetic_probe(first_user_str):
                continue
            clean = _clean_session_title(title, "")
            if not clean:
                clean = _clean_session_title(first_user_str, "New Chat")
            rows.append({
                "id": sid,
                "title": clean,
                "updated_at": ts,
                "message_count": int(msg_count or 0),
                "model": model or "",
            })
            if len(rows) >= 40:
                break
        con.close()
    except Exception as exc:
        return {"ok": False, "sessions": [], "error": str(exc)}
    return {"ok": True, "sessions": rows}


def cmd_session_messages(session_id: str) -> dict[str, Any]:
    db = HERMES_HOME / "state.db"
    if not session_id or not db.is_file():
        return {"ok": True, "messages": []}
    msgs = []
    try:
        con = sqlite3.connect(str(db), timeout=5.0)
        cur = con.execute(
            """
            SELECT role, COALESCE(content, ''), COALESCE(timestamp, 0), COALESCE(reasoning, '')
            FROM messages
            WHERE session_id = ? AND role IN ('user', 'assistant')
            ORDER BY id ASC
            """,
            (session_id,),
        )
        for role, content, ts, reasoning in cur.fetchall():
            if not content and not reasoning:
                continue
            msgs.append({
                "role": role,
                "text": content,
                "timestamp": ts,
                "thinking": reasoning or "",
            })
        con.close()
    except Exception as exc:
        return {"ok": False, "messages": [], "error": str(exc)}
    return {"ok": True, "session_id": session_id, "messages": msgs}


def cmd_delete_session(session_id: str) -> dict[str, Any]:
    db = HERMES_HOME / "state.db"
    if not session_id or not db.is_file():
        return {"ok": False, "error": "missing session"}
    try:
        con = sqlite3.connect(str(db), timeout=5.0)
        # Soft-hide so sessions_runtime_ledger_delete_guard trigger is never violated
        con.execute("UPDATE sessions SET hidden = 1, archived = 1 WHERE id = ?", (session_id,))
        con.commit()
        con.close()
    except Exception as exc:
        return {"ok": False, "error": str(exc)}
    return {"ok": True, "deleted": session_id}


def cmd_rename_session(session_id: str, title: str) -> dict[str, Any]:
    db = HERMES_HOME / "state.db"
    if not session_id or not db.is_file():
        return {"ok": False, "error": "missing session"}
    clean = (title or "").strip()[:72]
    try:
        con = sqlite3.connect(str(db), timeout=5.0)
        con.execute("UPDATE sessions SET title = ? WHERE id = ?", (clean, session_id))
        con.commit()
        con.close()
    except Exception as exc:
        return {"ok": False, "error": str(exc)}
    return {"ok": True, "id": session_id, "title": clean}


def cmd_save_turn(raw_json: str) -> dict[str, Any]:
    db = HERMES_HOME / "state.db"
    try:
        p = json.loads(raw_json)
        sid = str(p.get("session_id") or "").strip()
        user_msg = str(p.get("user") or "").strip()
        asst_msg = str(p.get("assistant") or "").strip()
        model = str(p.get("model") or "").strip()
        if not sid or (not user_msg and not asst_msg):
            return {"ok": False, "error": "missing fields"}
        now = time.time()
        con = sqlite3.connect(str(db), timeout=5.0)
        con.execute("PRAGMA journal_mode=WAL")
        row = con.execute("SELECT id, title, message_count FROM sessions WHERE id = ?", (sid,)).fetchone()
        if row is None:
            raw_title = (user_msg.splitlines()[0] if user_msg else "New Chat")[:48].strip()
            # Ensure unique title index compliance
            try:
                con.execute(
                    "INSERT INTO sessions (id, source, created_source, model, started_at, last_activity_at, message_count, title) VALUES (?, 'atrium', 'atrium', ?, ?, ?, ?, ?)",
                    (sid, model, now, now, 2 if (user_msg and asst_msg) else 1, raw_title),
                )
            except sqlite3.IntegrityError:
                con.execute(
                    "INSERT INTO sessions (id, source, created_source, model, started_at, last_activity_at, message_count, title) VALUES (?, 'atrium', 'atrium', ?, ?, ?, ?, ?)",
                    (sid, model, now, now, 2 if (user_msg and asst_msg) else 1, f"{raw_title} ({sid[-4:]})"),
                )
        else:
            cnt = int(row[2] or 0) + (1 if user_msg else 0) + (1 if asst_msg else 0)
            con.execute(
                "UPDATE sessions SET last_activity_at = ?, message_count = ?, model = COALESCE(NULLIF(?, ''), model) WHERE id = ?",
                (now, cnt, model, sid),
            )
        if user_msg:
            con.execute(
                "INSERT INTO messages (session_id, role, content, timestamp) VALUES (?, 'user', ?, ?)",
                (sid, user_msg, now),
            )
        if asst_msg:
            con.execute(
                "INSERT INTO messages (session_id, role, content, timestamp) VALUES (?, 'assistant', ?, ?)",
                (sid, asst_msg, now + 0.001),
            )
        con.commit()
        con.close()
        return {"ok": True, "session_id": sid}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def cmd_memory(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "get"
    mem_dir = HERMES_HOME / "memories"
    mem_file = mem_dir / "MEMORY.md"
    user_file = mem_dir / "USER.md"
    soul_file = HERMES_HOME / "SOUL.md"
    delim = "\n§\n"

    def _split_entries(p: Path) -> list[str]:
        if not p.is_file():
            return []
        txt = p.read_text(encoding="utf-8").strip()
        if not txt:
            return []
        return [e.strip() for e in txt.split("§") if e.strip()]

    if sub == "get":
        mem_entries = _split_entries(mem_file)
        user_entries = _split_entries(user_file)
        soul_text = soul_file.read_text(encoding="utf-8") if soul_file.is_file() else ""
        artifacts = []
        for root_dir in (HERMES_HOME / "memories", HERMES_HOME / "audio_cache", HERMES_HOME / "notes"):
            if not root_dir.is_dir():
                continue
            for fp in sorted(root_dir.iterdir()):
                if fp.is_file():
                    artifacts.append({
                        "name": fp.name,
                        "path": str(fp),
                        "size_kb": round(fp.stat().st_size / 1024, 1),
                        "mtime": int(fp.stat().st_mtime),
                    })
        return {
            "ok": True,
            "memory_entries": mem_entries,
            "user_entries": user_entries,
            "soul_text": soul_text,
            "artifacts": artifacts,
            "sessions": cmd_sessions().get("sessions", []),
        }

    if sub == "save":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        mem_dir.mkdir(parents=True, exist_ok=True)
        if "memory_entries" in payload:
            clean = [str(x).strip() for x in payload["memory_entries"] if str(x).strip()]
            mem_file.write_text((delim.join(clean) + "\n") if clean else "", encoding="utf-8")
        if "user_entries" in payload:
            clean = [str(x).strip() for x in payload["user_entries"] if str(x).strip()]
            user_file.write_text((delim.join(clean) + "\n") if clean else "", encoding="utf-8")
        if "soul_text" in payload:
            soul_file.write_text(str(payload["soul_text"]), encoding="utf-8")
        return cmd_memory(["get"])

    if sub == "add":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        target = str(payload.get("target") or "memory")
        entry = str(payload.get("entry") or "").strip()
        if not entry:
            return {"ok": False, "error": "Entry text required"}
        p = user_file if target == "user" else mem_file
        items = _split_entries(p)
        items.append(entry)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(delim.join(items) + "\n", encoding="utf-8")
        return cmd_memory(["get"])

    return {"ok": False, "error": f"Unknown memory action: {sub}"}


def _read_dotenv() -> dict[str, str]:
    out: dict[str, str] = {}
    if not ENV_FILE_PATH.is_file():
        return out
    for raw in ENV_FILE_PATH.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def _write_dotenv(updates: dict[str, str]) -> None:
    lines = []
    seen: set[str] = set()
    if ENV_FILE_PATH.is_file():
        for raw in ENV_FILE_PATH.read_text(encoding="utf-8").splitlines():
            s = raw.strip()
            if s and not s.startswith("#") and "=" in s:
                k = s.split("=", 1)[0].strip()
                if k in updates:
                    lines.append(f'{k}="{updates[k]}"')
                    seen.add(k)
                    continue
            lines.append(raw)
    for k, v in updates.items():
        if k not in seen:
            lines.append(f'{k}="{v}"')
    ENV_FILE_PATH.parent.mkdir(parents=True, exist_ok=True)
    ENV_FILE_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")


def _mask(s: str) -> str:
    if not s:
        return ""
    return (s[:4] + "••••" + s[-4:]) if len(s) > 10 else "••••"


_LLM_API_CATALOG = [
    {"id": "local", "label": "Local Offline (GGUF)", "provider": "custom", "env_key": "", "base_url": "http://127.0.0.1:8089/v1", "default_model": "Ternary-Bonsai-2-4B-PQ2_0", "models": []},
    {"id": "openai-api", "label": "OpenAI", "provider": "openai-api", "env_key": "OPENAI_API_KEY", "base_url": "https://api.openai.com/v1", "default_model": "gpt-4o", "models": ["gpt-4o", "gpt-4.1", "o4-mini", "gpt-4o-mini"]},
    {"id": "anthropic", "label": "Anthropic", "provider": "anthropic", "env_key": "ANTHROPIC_API_KEY", "base_url": "https://api.anthropic.com", "default_model": "claude-sonnet-4-20250514", "models": ["claude-sonnet-4-20250514", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]},
    {"id": "gemini", "label": "Google Gemini", "provider": "gemini", "env_key": "GEMINI_API_KEY", "base_url": "https://generativelanguage.googleapis.com/v1beta", "default_model": "gemini-2.5-flash", "models": ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]},
    {"id": "openrouter", "label": "OpenRouter", "provider": "openrouter", "env_key": "OPENROUTER_API_KEY", "base_url": "https://openrouter.ai/api/v1", "default_model": "anthropic/claude-sonnet-4", "models": ["anthropic/claude-sonnet-4", "openai/gpt-4o", "google/gemini-2.5-pro", "deepseek/deepseek-chat-v3-0324"]},
    {"id": "xai", "label": "xAI (Grok)", "provider": "xai", "env_key": "XAI_API_KEY", "base_url": "https://api.x.ai/v1", "default_model": "grok-3", "models": ["grok-3", "grok-3-mini"]},
    {"id": "groq", "label": "Groq", "provider": "custom", "env_key": "GROQ_API_KEY", "base_url": "https://api.groq.com/openai/v1", "default_model": "llama-3.3-70b-versatile", "models": ["llama-3.3-70b-versatile", "qwen/qwen3-32b", "openai/gpt-oss-120b"]},
    {"id": "deepseek", "label": "DeepSeek", "provider": "deepseek", "env_key": "DEEPSEEK_API_KEY", "base_url": "https://api.deepseek.com/v1", "default_model": "deepseek-chat", "models": ["deepseek-chat", "deepseek-reasoner"]},
    {"id": "kilo", "label": "Kilo AI Gateway", "provider": "custom", "env_key": "KILO_API_KEY", "base_url": "https://api.kilo.ai/api/gateway/v1", "default_model": "kilo-auto/free", "models": ["kilo-auto/free", "nvidia/nemotron-3.5-super-vl:free", "particle-ai/particle-1:free", "nvidia/nemotron-3-ultra-550b-a55b:free"]},
    {"id": "mistral", "label": "Mistral AI", "provider": "custom", "env_key": "MISTRAL_API_KEY", "base_url": "https://api.mistral.ai/v1", "default_model": "mistral-large-latest", "models": ["mistral-large-latest", "mistral-small-latest"]},
    {"id": "custom", "label": "Custom OpenAI URL", "provider": "custom", "env_key": "CUSTOM_LLM_API_KEY", "base_url": "", "default_model": "", "models": []},
]

_STT_API_CATALOG = [
    {"id": "openai", "label": "OpenAI Whisper", "env_key": "STT_OPENAI_API_KEY"},
    {"id": "groq", "label": "Groq Whisper", "env_key": "STT_GROQ_API_KEY"},
    {"id": "mistral", "label": "Mistral Voxtral", "env_key": "STT_MISTRAL_API_KEY"},
    {"id": "elevenlabs", "label": "ElevenLabs Scribe", "env_key": "STT_ELEVENLABS_API_KEY"},
    {"id": "xai", "label": "xAI Grok STT", "env_key": "STT_XAI_API_KEY"},
    {"id": "deepinfra", "label": "DeepInfra Whisper", "env_key": "STT_DEEPINFRA_API_KEY"},
]

_TTS_API_CATALOG = [
    {"id": "openai", "label": "OpenAI TTS", "env_key": "TTS_OPENAI_API_KEY", "voices": ["alloy", "ash", "ballad", "coral", "echo", "fable", "onyx", "nova", "sage", "shimmer"]},
    {"id": "elevenlabs", "label": "ElevenLabs", "env_key": "ELEVENLABS_API_KEY", "voices": []},
    {"id": "fish", "label": "Fish Audio (s2.1-pro-free)", "env_key": "FISH_AUDIO_API_KEY", "voices": []},
    {"id": "gemini", "label": "Google Gemini TTS", "env_key": "TTS_GEMINI_API_KEY", "voices": ["Kore", "Puck", "Charon", "Fenrir", "Aoede"]},
    {"id": "xai", "label": "xAI TTS", "env_key": "TTS_XAI_API_KEY", "voices": ["eve", "ara", "rex", "sal", "leo"]},
    {"id": "mistral", "label": "Mistral TTS", "env_key": "TTS_MISTRAL_API_KEY", "voices": []},
    {"id": "minimax", "label": "MiniMax TTS", "env_key": "MINIMAX_API_KEY", "voices": []},
    {"id": "deepinfra", "label": "DeepInfra TTS", "env_key": "TTS_DEEPINFRA_API_KEY", "voices": []},
    {"id": "edge", "label": "Edge Neural (Free)", "env_key": "", "voices": ["en-US-AriaNeural", "en-US-GuyNeural", "en-GB-SoniaNeural"]},
]

_ALL_KEY_ENVS = sorted({
    *(x["env_key"] for x in _LLM_API_CATALOG if x["env_key"]),
    *(x["env_key"] for x in _STT_API_CATALOG if x["env_key"]),
    *(x["env_key"] for x in _TTS_API_CATALOG if x["env_key"]),
    "FISH_API_KEY",
    "GOOGLE_API_KEY",
    "VOICE_TOOLS_OPENAI_KEY",
})


def _detect_active_llm_id(model_cfg: dict[str, Any]) -> str:
    prov = str(model_cfg.get("provider") or "custom").strip().lower()
    if prov == "local":
        return "local"
    url = str(model_cfg.get("base_url") or "http://127.0.0.1:8089/v1").strip().lower()
    if prov == "custom":
        if "127.0.0.1:8089" in url or "localhost:8089" in url or not url:
            return "local"
        if "groq.com" in url:
            return "groq"
        if "mistral.ai" in url:
            return "mistral"
        if "deepseek.com" in url:
            return "deepseek"
        if "openai.com" in url:
            return "openai-api"
        if "openrouter.ai" in url:
            return "openrouter"
        if "kilo.ai" in url:
            return "kilo"
        return "custom"
    return prov


def _init_portals():
    import portals
    portals.CTX.load_config = load_config
    portals.CTX.save_config = save_config
    portals.CTX.read_dotenv = _read_dotenv
    portals.CTX.write_dotenv = _write_dotenv
    portals.CTX.daemon_alive = _daemon_alive
    portals.CTX.daemon_rpc = _daemon_rpc
    portals.CTX.llm_ctl = LLM_CTL
    return portals


def _serialize_fallback_providers(cfg: dict[str, Any], env: dict[str, str]) -> list[dict[str, Any]]:
    raw = cfg.get("fallback_providers") or []
    out: list[dict[str, Any]] = []
    for i, item in enumerate(raw):
        if not isinstance(item, dict):
            continue
        cid = _detect_active_llm_id(item)
        raw_key = str(item.get("api_key") or "").strip()
        key_env = str(item.get("key_env") or "").strip()
        if not key_env:
            cat = next((c for c in _LLM_API_CATALOG if c["id"] == cid), None)
            default_env = str(cat["env_key"]) if cat else ""
        else:
            default_env = key_env
        if cid == "local":
            mask = "local"
            has_key = True
        elif raw_key and raw_key != "local":
            mask = _mask(raw_key)
            has_key = True
        elif default_env and env.get(default_env):
            mask = f"{_mask(env[default_env])} ({default_env})"
            has_key = True
        else:
            mask = ""
            has_key = False
        out.append({
            "index": i,
            "id": cid,
            "provider": str(item.get("provider") or ""),
            "model": str(item.get("model") or ""),
            "base_url": str(item.get("base_url") or ""),
            "key_env": key_env,
            "has_key": has_key,
            "api_key_mask": mask,
            "is_local": cid == "local",
        })
    return out


def _save_fallback_providers(cfg: dict[str, Any], raw_list: list[Any]) -> None:
    old_chain = [x for x in (cfg.get("fallback_providers") or []) if isinstance(x, dict)]
    env_local = read_local_env()
    local_alias = env_local.get("HERMES_LLM_ALIAS") or (
        Path(env_local["HERMES_BONSAI_MODEL"]).stem
        if env_local.get("HERMES_BONSAI_MODEL")
        else "Ternary-Bonsai-2-4B-PQ2_0"
    )
    cleaned: list[dict[str, Any]] = []
    for raw_fb in raw_list:
        if not isinstance(raw_fb, dict):
            continue
        eid = str(raw_fb.get("id") or raw_fb.get("provider") or "").strip().lower()
        if not eid:
            continue
        cat = next((c for c in _LLM_API_CATALOG if c["id"] == eid), None)
        burl_in = str(raw_fb.get("base_url") or "").strip()
        if eid == "local" or "127.0.0.1:8089" in burl_in or "localhost:8089" in burl_in:
            cleaned.append({
                "provider": "custom",
                "base_url": "http://127.0.0.1:8089/v1",
                "api_key": "local",
                "model": str(raw_fb.get("model") or local_alias).strip(),
            })
            continue
        prov_name = str(raw_fb.get("provider") or (cat["provider"] if cat else eid) or "custom").strip()
        model_name = str(raw_fb.get("model") or (cat["default_model"] if cat else "")).strip()
        base_url = burl_in or (str(cat["base_url"]).strip() if cat else "")
        key_env = str(raw_fb.get("key_env") or "").strip()
        explicit_key = str(raw_fb.get("api_key") or "").strip()
        clear_key = bool(raw_fb.get("clear_api_key", False))
        # Preserve prior explicit key on the referenced slot unless replaced or cleared
        old_idx = raw_fb.get("index")
        if not explicit_key and not clear_key and isinstance(old_idx, int) and 0 <= old_idx < len(old_chain):
            old_item = old_chain[old_idx]
            if _detect_active_llm_id(old_item) == eid:
                explicit_key = str(old_item.get("api_key") or "").strip()
        if not model_name:
            continue
        entry: dict[str, Any] = {"provider": prov_name, "model": model_name}
        if base_url:
            entry["base_url"] = base_url
        if key_env:
            entry["key_env"] = key_env
        if explicit_key:
            entry["api_key"] = explicit_key
        cleaned.append(entry)
    if cleaned:
        cfg["fallback_providers"] = cleaned
    else:
        cfg.pop("fallback_providers", None)


def cmd_providers(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "get"
    if sub == "get":
        env = _read_dotenv()
        cfg = load_config()
        model_cfg = cfg.get("model") or {}
        stt_cfg = cfg.get("stt") or {}
        tts_cfg = cfg.get("tts") or {}
        keys = {}
        for k in _ALL_KEY_ENVS:
            val = env.get(k, "")
            keys[k] = {"has_key": bool(val), "mask": _mask(val)}
        active_llm_id = _detect_active_llm_id(model_cfg)
        portals = _init_portals()
        return {
            "ok": True,
            "keys": keys,
            "active_llm": {
                "id": active_llm_id,
                "provider": str(model_cfg.get("provider") or "custom"),
                "model": str(model_cfg.get("default") or ""),
                "base_url": str(model_cfg.get("base_url") or ""),
                "is_local": active_llm_id == "local",
            },
            "portals": {
                "nous": portals.nous_status(),
                "kilo": portals.kilo_status(),
            },
            "fallback_providers": _serialize_fallback_providers(cfg, env),
            "active_stt": str(stt_cfg.get("provider") or "sherpa_qwen3"),
            "active_tts": str(tts_cfg.get("provider") or "supertonic"),
            "tts_voices": {
                "openai": str((tts_cfg.get("openai") or {}).get("voice") or "nova"),
                "gemini": str((tts_cfg.get("gemini") or {}).get("voice") or "Kore"),
                "xai": str((tts_cfg.get("xai") or {}).get("voice_id") or (tts_cfg.get("xai") or {}).get("voice") or "eve"),
                "fish": str((tts_cfg.get("fish") or {}).get("reference_id") or (tts_cfg.get("fish") or {}).get("voice") or ""),
                "edge": str((tts_cfg.get("edge") or {}).get("voice") or "en-US-AriaNeural"),
            },
            "llm_catalog": _LLM_API_CATALOG,
            "stt_catalog": _STT_API_CATALOG,
            "tts_catalog": _TTS_API_CATALOG,
        }

    if sub == "set":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        env_upd: dict[str, str] = {}
        for k, v in (payload.get("api_keys") or {}).items():
            if k in _ALL_KEY_ENVS and isinstance(v, str):
                s = v.strip()
                if s:
                    env_upd[k] = s
                    if k == "GEMINI_API_KEY":
                        env_upd["GOOGLE_API_KEY"] = s
                    elif k == "OPENAI_API_KEY":
                        env_upd["OPENAI_API_KEY"] = s
        clear_key = str(payload.get("clear_key") or "").strip()
        if clear_key and clear_key in _ALL_KEY_ENVS:
            env_upd[clear_key] = ""
        if env_upd:
            _write_dotenv(env_upd)

        cfg = load_config()
        stop_local_llm = False
        if isinstance(payload.get("llm"), dict):
            llm_in = payload["llm"]
            lid = str(llm_in.get("id") or "local").strip()
            cat = next((c for c in _LLM_API_CATALOG if c["id"] == lid), None)
            m = cfg.setdefault("model", {})
            old_kilo_key = str(m.get("api_key") or "").strip()
            if old_kilo_key and old_kilo_key != "local" and "kilo.ai" in str(m.get("base_url") or "").lower():
                if not str(_read_dotenv().get("KILO_API_KEY") or "").strip():
                    _write_dotenv({"KILO_API_KEY": old_kilo_key})
            if lid == "local":
                env_local = read_local_env()
                m_path = env_local.get("HERMES_BONSAI_MODEL", "")
                m["provider"] = "custom"
                m["base_url"] = "http://127.0.0.1:8089/v1"
                m["api_key"] = "local"
                m["default"] = env_local.get("HERMES_LLM_ALIAS") or (Path(m_path).stem if m_path else "Ternary-Bonsai-2-4B-PQ2_0")
                if not m.get("supports_vision"):
                    m["supports_vision"] = bool(env_local.get("HERMES_BONSAI_MMPROJ"))
                m["context_length"] = max(4096, int(env_local.get("HERMES_LLM_CTX") or 32768))
            elif cat:
                stop_local_llm = True
                m.pop("context_length", None)  # Never carry stale 32K local limit onto 128K-1M cloud models
                m["provider"] = cat["provider"]
                burl = str(llm_in.get("base_url") or cat["base_url"] or "").strip()
                if burl:
                    m["base_url"] = burl
                mod = str(llm_in.get("model") or cat["default_model"] or "").strip()
                if mod:
                    m["default"] = mod
                ek = cat["env_key"]
                merged_env = {**_read_dotenv(), **env_upd}
                if cat["provider"] == "custom" and ek and merged_env.get(ek):
                    m["api_key"] = merged_env[ek]
                elif lid == "kilo" and "kilo.ai" in str(m.get("base_url") or "").lower() and str(m.get("api_key") or "").strip():
                    pass  # Preserve existing inline Kilo gateway key when .env lacks KILO_API_KEY
                elif lid == "custom":
                    m["api_key"] = merged_env.get("CUSTOM_LLM_API_KEY", "")
                else:
                    m.pop("api_key", None)
                if isinstance(llm_in.get("supports_vision"), bool):
                    m["supports_vision"] = llm_in["supports_vision"]
                else:
                    m.pop("supports_vision", None)

        if isinstance(payload.get("fallback_providers"), list):
            _save_fallback_providers(cfg, payload["fallback_providers"])

        stt_changed = False
        if "stt_provider" in payload and str(payload["stt_provider"]).strip():
            cfg.setdefault("stt", {})["provider"] = str(payload["stt_provider"]).strip()
            stt_changed = True

        tts_changed = False
        tts_in = payload.get("tts")
        nested_tprov = str(tts_in.get("provider") or "").strip() if isinstance(tts_in, dict) else ""
        if ("tts_provider" in payload and str(payload["tts_provider"]).strip()) or nested_tprov:
            tts_changed = True
            tprov = str(payload.get("tts_provider") or nested_tprov).strip()
            tcfg = cfg.setdefault("tts", {})
            tcfg["provider"] = tprov
            tsec = tcfg.setdefault(tprov, {})
            if tprov == "fish":
                tsec["model"] = str(tsec.get("model") or "s2.1-pro-free")
                ref_audio = str(tsec.get("ref_audio") or "").strip()
                if ref_audio:
                    cached_id = _maybe_prewarm_fish_clone(ref_audio)
                    if cached_id:
                        tsec["reference_id"] = cached_id
            if payload.get("tts_voice"):
                v_str = str(payload["tts_voice"]).strip()
                tsec["voice"] = v_str
                if tprov in ("xai", "elevenlabs"):
                    tsec["voice_id"] = v_str
                elif tprov == "fish":
                    tsec["reference_id"] = v_str

        save_config(cfg)
        if stop_local_llm and LLM_CTL.is_file():
            subprocess.run([str(LLM_CTL), "stop"], capture_output=True, text=True, check=False)
        if _daemon_alive():
            _daemon_rpc({"cmd": "reload_env"}, timeout=2.0)
            if stt_changed:
                _daemon_rpc({"cmd": "stt_reload"}, timeout=4.0)
            if tts_changed:
                _daemon_rpc({"cmd": "tts_reload"}, timeout=4.0)
        res = cmd_providers(["get"])
        res["status"] = get_status()
        return res

    return {"ok": False, "error": f"Unknown providers action: {sub}"}


def cmd_bridges(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "get"
    if sub == "get":
        env = _read_dotenv()
        cfg = load_config()
        plats = cfg.get("platforms") or {}
        return {
            "ok": True,
            "gateway": _gateway_status(),
            "telegram": {
                "enabled": bool((plats.get("telegram") or {}).get("enabled", bool(env.get("TELEGRAM_BOT_TOKEN")))),
                "has_token": bool(env.get("TELEGRAM_BOT_TOKEN")),
                "token_mask": _mask(env.get("TELEGRAM_BOT_TOKEN", "")),
                "allowed_users": env.get("TELEGRAM_ALLOWED_USERS", ""),
                "allow_all": env.get("TELEGRAM_ALLOW_ALL_USERS", "").lower() == "true",
            },
            "discord": {
                "enabled": bool((plats.get("discord") or {}).get("enabled", bool(env.get("DISCORD_BOT_TOKEN")))),
                "has_token": bool(env.get("DISCORD_BOT_TOKEN")),
                "token_mask": _mask(env.get("DISCORD_BOT_TOKEN", "")),
                "allowed_users": env.get("DISCORD_ALLOWED_USERS", ""),
                "allow_all": env.get("DISCORD_ALLOW_ALL_USERS", "").lower() == "true",
            },
            "slack": {
                "enabled": bool((plats.get("slack") or {}).get("enabled", bool(env.get("SLACK_BOT_TOKEN")))),
                "has_token": bool(env.get("SLACK_BOT_TOKEN")),
                "token_mask": _mask(env.get("SLACK_BOT_TOKEN", "")),
            },
        }

    if sub == "set":
        payload = json.loads(args[1]) if len(args) > 1 else {}
        env_upd: dict[str, str] = {}
        cfg = load_config()
        plats = cfg.setdefault("platforms", {})

        for plat, tok_key, users_key, all_key in (
            ("telegram", "TELEGRAM_BOT_TOKEN", "TELEGRAM_ALLOWED_USERS", "TELEGRAM_ALLOW_ALL_USERS"),
            ("discord", "DISCORD_BOT_TOKEN", "DISCORD_ALLOWED_USERS", "DISCORD_ALLOW_ALL_USERS"),
        ):
            p = payload.get(plat)
            if isinstance(p, dict):
                if str(p.get("token") or "").strip():
                    env_upd[tok_key] = str(p["token"]).strip()
                if "allowed_users" in p:
                    env_upd[users_key] = str(p["allowed_users"]).strip()
                if "allow_all" in p:
                    env_upd[all_key] = "true" if p["allow_all"] else "false"
                if "enabled" in p:
                    plats.setdefault(plat, {})["enabled"] = bool(p["enabled"])
        if isinstance(payload.get("slack"), dict) and str(payload["slack"].get("token") or "").strip():
            env_upd["SLACK_BOT_TOKEN"] = str(payload["slack"]["token"]).strip()
            plats.setdefault("slack", {})["enabled"] = bool(payload["slack"].get("enabled", True))

        if env_upd:
            _write_dotenv(env_upd)
        save_config(cfg)
        env_now = _read_dotenv()
        any_bridge = any(
            bool((plats.get(p) or {}).get("enabled", False)) and bool(env_now.get(ek, ""))
            for p, ek in (
                ("telegram", "TELEGRAM_BOT_TOKEN"),
                ("discord", "DISCORD_BOT_TOKEN"),
                ("slack", "SLACK_BOT_TOKEN"),
            )
        )
        if any_bridge:
            if payload.get("restart_gateway", True):
                subprocess.run(["systemctl", "--user", "enable", "--now", "hermes-gateway.service"], capture_output=True, text=True, check=False)
                subprocess.run(["systemctl", "--user", "restart", "hermes-gateway.service"], capture_output=True, text=True, check=False)
        else:
            subprocess.run(["systemctl", "--user", "disable", "--now", "hermes-gateway.service"], capture_output=True, text=True, check=False)
        return cmd_bridges(["get"])

    return {"ok": False, "error": f"Unknown bridges action: {sub}"}


def cmd_daemon(args: list[str]) -> dict[str, Any]:
    sub = args[0] if args else "state"
    if sub == "boot-ensure":
        cfg = load_config()
        ww = cfg.get("wake_word") or {}
        if not bool(ww.get("enabled", True)) and not _daemon_alive():
            return {"ok": True, "running": False, "phase": "idle", "deferred": True}
        ok = _ensure_daemon()
        st = _daemon_rpc({"cmd": "state"}) if ok else {"ok": False}
        return {"ok": ok, **st}
    if sub == "ensure":
        ok = _ensure_daemon()
        st = _daemon_rpc({"cmd": "state"}) if ok else {"ok": False}
        return {"ok": ok, **st}
    if sub == "state":
        if not _daemon_alive():
            return {"ok": False, "running": False, "phase": "idle"}
        return _daemon_rpc({"cmd": "state"})
    if sub == "stop":
        return _daemon_rpc({"cmd": "shutdown"}) if _daemon_alive() else {"ok": True}
    if sub == "tts-stop":
        return _daemon_rpc({"cmd": "tts_stop"}) if _daemon_alive() else {"ok": True}
    if sub == "dismiss-island":
        return _daemon_rpc({"cmd": "dismiss_island"}) if _daemon_alive() else {"ok": True}
    if sub == "interrupt":
        return _daemon_rpc({"cmd": "chat_interrupt"}) if _daemon_alive() else {"ok": True}
    if sub == "mic-listen":
        if not _ensure_daemon():
            return {"ok": False, "error": "Failed to start daemon"}
        return _daemon_rpc({"cmd": "mic_turn"})
    if sub == "ptt-start":
        if not _ensure_daemon():
            return {"ok": False, "error": "Failed to start daemon"}
        return _daemon_rpc({"cmd": "ptt_start"})
    if sub == "ptt-stop":
        return _daemon_rpc({"cmd": "ptt_stop"}) if _daemon_alive() else {"ok": True}
    if sub == "rewarm":
        return _daemon_rpc({"cmd": "rewarm"}) if _daemon_alive() else {"ok": True}
    return {"ok": False, "error": f"Unknown daemon subcommand: {sub}"}


def main() -> int:
    if len(sys.argv) < 2:
        print(json.dumps({"error": "missing subcommand"}))
        return 1
    cmd = sys.argv[1]
    args = sys.argv[2:]

    if cmd == "status":
        print(json.dumps(get_status()))
    elif cmd == "models":
        if args[:1] == ["delete"] and len(args) > 1:
            print(json.dumps(delete_model(args[1])))
        elif args[:1] == ["add-lora"] and len(args) > 1:
            print(json.dumps(import_lora(args[1])))
        else:
            print(json.dumps({"ok": True, **discover_models()}))
    elif cmd == "llm":
        print(json.dumps(cmd_llm(args)))
    elif cmd == "benchmark":
        raw = args[0] if args else "{}"
        print(json.dumps(cmd_benchmark(raw)))
    elif cmd == "log":
        n = int(args[0]) if args else 80
        print(json.dumps(cmd_log(n)))
    elif cmd == "voices":
        print(json.dumps(cmd_voices(args)))
    elif cmd == "stt":
        print(json.dumps(cmd_stt(args)))
    elif cmd == "wakeword":
        res = cmd_wakeword(args)
        if args[:1] != ["listen"]:
            print(json.dumps(res))
    elif cmd == "config":
        print(json.dumps(cmd_config(args)))
    elif cmd == "gateway":
        print(json.dumps(cmd_gateway(args)))
    elif cmd == "sessions":
        print(json.dumps(cmd_sessions()))
    elif cmd == "session-messages":
        print(json.dumps(cmd_session_messages(args[0] if args else "")))
    elif cmd == "delete-session":
        print(json.dumps(cmd_delete_session(args[0] if args else "")))
    elif cmd == "rename-session":
        print(json.dumps(cmd_rename_session(args[0] if args else "", args[1] if len(args) > 1 else "")))
    elif cmd == "save-turn":
        raw = sys.stdin.read() if (args[:1] == ["-"]) else (args[0] if args else "{}")
        print(json.dumps(cmd_save_turn(raw)))
    elif cmd == "memory":
        print(json.dumps(cmd_memory(args)))
    elif cmd == "bridges":
        print(json.dumps(cmd_bridges(args)))
    elif cmd == "providers":
        print(json.dumps(cmd_providers(args)))
    elif cmd == "portal":
        portals = _init_portals()
        res = portals.dispatch(args)
        if res is not None:
            print(json.dumps(res))
    elif cmd == "orchestrator":
        print(json.dumps(cmd_orchestrator(args)))
    elif cmd == "vllm":
        sub = args[0] if args else "status"
        if sub == "install":
            from backend_manager import install_vllm_cpp
            print(json.dumps(install_vllm_cpp()))
        else:
            from backend_manager import vllm_status
            print(json.dumps(vllm_status()))
    elif cmd == "omnivoice":
        sub = args[0] if args else "status"
        if sub == "install":
            from backend_manager import install_omnivoice
            print(json.dumps(install_omnivoice()))
        else:
            from backend_manager import omnivoice_status
            print(json.dumps(omnivoice_status()))
    elif cmd == "zonos3":
        sub = args[0] if args else "status"
        if sub == "install":
            from backend_manager import install_zonos3
            print(json.dumps(install_zonos3()))
        else:
            from backend_manager import zonos3_status
            print(json.dumps(zonos3_status()))
    elif cmd == "daemon":
        print(json.dumps(cmd_daemon(args)))
    elif cmd == "chat":
        raw = sys.stdin.read() if (args[:1] == ["-"]) else (args[0] if args else "{}")
        return cmd_chat(raw)
    else:
        print(json.dumps({"error": f"unknown command: {cmd}"}))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
