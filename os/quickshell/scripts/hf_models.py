#!/usr/bin/env python3
"""Direct Hugging Face (NO GitHub) browser and installer for LLM, STT, and TTS models."""

from __future__ import annotations

import concurrent.futures
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
MODELS_ROOT = HERMES_HOME / ".models"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
PROGRESS_FILE = RUNTIME_DIR / "anid-hf-download.json"

RECOMMENDED_BONSAI2 = [
    {
        "repo_id": "prism-ml/Ternary-Bonsai-2-4B-gguf",
        "title": "Ternary Bonsai 2 4B MTP (Default · PQ2_0)",
        "size_label": "~1.8 GB • Vision + MTP Fast Speculative",
        "filename": "Ternary-Bonsai-2-4B-PQ2_0-MTP-Q8_0.gguf",
        "mmproj": "Ternary-Bonsai-2-4B-mmproj-Q8_0.gguf",
        "mtp": "",
        "engine": "prism-llama",
        "quant_family": "ternary",
        "default": True,
        "recommended": True,
        "tags": ["default", "vision", "pq2", "mtp"],
    },
    {
        "repo_id": "Nanbeige/Nanbeige4.3-3B-GGUF",
        "title": "Nanbeige4.3-3B (Default · Reasoning Q4_K_M)",
        "size_label": "~2.0 GB • Compact Agentic & Thinking",
        "filename": "Nanbeige4.3-3B-Q4_K_M.gguf",
        "mmproj": "",
        "mtp": "",
        "engine": "prism-llama",
        "quant_family": "binary",
        "quant": "Q4_K_M",
        "default": True,
        "recommended": True,
        "tags": ["default", "thinking", "agent", "q4"],
    },
    {
        "repo_id": "prism-ml/Ternary-Bonsai-2-2B-gguf",
        "title": "Ternary Bonsai 2 2B (PQ2_0)",
        "size_label": "~0.8 GB • Ultra Fast",
        "filename": "Ternary-Bonsai-2-2B-PQ2_0.gguf",
        "mmproj": "Ternary-Bonsai-2-2B-mmproj-Q8_0.gguf",
        "mtp": "",
        "engine": "prism-llama",
        "quant_family": "ternary",
        "recommended": True,
        "tags": ["vision", "pq2", "fast"],
    },
    {
        "repo_id": "prism-ml/Ternary-Bonsai-2-9B-gguf",
        "title": "Ternary Bonsai 2 9B (PQ2_0)",
        "size_label": "~3.4 GB • Smart Agent",
        "filename": "Ternary-Bonsai-2-9B-PQ2_0.gguf",
        "mmproj": "Ternary-Bonsai-2-9B-mmproj-Q8_0.gguf",
        "mtp": "Ternary-Bonsai-2-9B-PQ2_0-MTP-Q8_0.gguf",
        "engine": "prism-llama",
        "quant_family": "ternary",
        "recommended": True,
        "tags": ["vision", "pq2", "mtp"],
    },
    {
        "repo_id": "prism-ml/Ternary-Bonsai-2-27B-gguf",
        "title": "Ternary Bonsai 2 27B (PQ2_0)",
        "size_label": "~9.5 GB • Flagship",
        "filename": "Ternary-Bonsai-2-27B-PQ2_0.gguf",
        "mmproj": "Ternary-Bonsai-2-27B-mmproj-Q8_0.gguf",
        "mtp": "",
        "engine": "prism-llama",
        "quant_family": "ternary",
        "recommended": True,
        "tags": ["vision", "pq2"],
    },
    {
        "repo_id": "unsloth/Qwen3.5-9B-GGUF",
        "title": "Qwen 3.5 9B (UD-IQ2_M · Binary IQ2)",
        "size_label": "~3.4 GB • vllm.cpp Compatible",
        "filename": "Qwen3.5-9B-UD-IQ2_M.gguf",
        "mmproj": "mmproj-BF16.gguf",
        "mtp": "",
        "engine": "vllm-cpp",
        "quant_family": "binary",
        "quant": "UD-IQ2_M",
        "recommended": True,
        "tags": ["vllm.cpp", "binary", "iq2"],
    },
    {
        "repo_id": "unsloth/Qwen3.5-9B-GGUF",
        "title": "Qwen 3.5 9B (UD-Q2_K_XL · Binary Q2_K)",
        "size_label": "~3.9 GB • vllm.cpp High-Q2",
        "filename": "Qwen3.5-9B-UD-Q2_K_XL.gguf",
        "mmproj": "mmproj-BF16.gguf",
        "mtp": "",
        "engine": "vllm-cpp",
        "quant_family": "binary",
        "quant": "UD-Q2_K_XL",
        "recommended": True,
        "tags": ["vllm.cpp", "binary", "q2_k"],
    },
    {
        "repo_id": "unsloth/Qwen3.5-9B-GGUF",
        "title": "Qwen 3.5 9B (UD-IQ2_XXS · Fast Binary IQ2)",
        "size_label": "~3.0 GB • Ultra-Compact vllm.cpp",
        "filename": "Qwen3.5-9B-UD-IQ2_XXS.gguf",
        "mmproj": "",
        "mtp": "",
        "engine": "vllm-cpp",
        "quant_family": "binary",
        "quant": "UD-IQ2_XXS",
        "recommended": True,
        "tags": ["vllm.cpp", "binary", "fast"],
    },
    {
        "repo_id": "unsloth/Qwen3-8B-GGUF",
        "title": "Qwen 3 8B (Q4_K_M · Binary Q4)",
        "size_label": "~5.0 GB • Balanced Q4_K_M",
        "filename": "Qwen3-8B-Q4_K_M.gguf",
        "mmproj": "",
        "mtp": "",
        "engine": "vllm-cpp",
        "quant_family": "binary",
        "quant": "Q4_K_M",
        "recommended": True,
        "tags": ["vllm.cpp", "binary", "q4"],
    },
]

CURATED_STT_MODELS = [
    {
        "repo_id": "moonshine-ai/moonshine-streaming-medium",
        "provider": "moonshine_streaming",
        "title": "Moonshine Streaming Medium (Default)",
        "note": "Low-latency streaming on-device ASR (~250 MB)",
        "default": True,
    },
    {
        "repo_id": "csukuangfj/sherpa-onnx-qwen3-asr-0.6B-int8",
        "provider": "sherpa_qwen3",
        "title": "Qwen3-ASR 0.6B INT8",
        "note": "High accuracy multilingual ASR (~650 MB)",
    },
    {
        "repo_id": "csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09",
        "provider": "sherpa_sensevoice",
        "title": "SenseVoice INT8 (Sherpa)",
        "note": "Ultra-fast ~50ms CPU transcription + auto language & punctuation (~230 MB)",
    },
    {
        "repo_id": "csukuangfj/sherpa-onnx-whisper-tiny.en",
        "provider": "sherpa_whisper",
        "title": "Whisper Tiny.en (Sherpa)",
        "note": "Fast English Whisper (~110 MB)",
    },
    {
        "repo_id": "csukuangfj/sherpa-onnx-whisper-base.en",
        "provider": "sherpa_whisper",
        "title": "Whisper Base.en (Sherpa)",
        "note": "Clean English Whisper (~190 MB)",
    },
    {
        "repo_id": "csukuangfj/sherpa-onnx-whisper-small.en",
        "provider": "sherpa_whisper",
        "title": "Whisper Small.en (Sherpa)",
        "note": "High precision English Whisper (~540 MB)",
    },
]

CURATED_TTS_MODELS = [
    {
        "repo_id": "Zyphra/ZONOS3-Mini",
        "provider": "zonos3",
        "title": "ZONOS3-Mini (Default · 44.1 kHz + Voice Clone)",
        "note": "43 languages, sparse MoE (~100M active), native C++/GGML runtime",
        "default": True,
    },
    {
        "repo_id": "csukuangfj/kokoro-int8-multi-lang-v1_0",
        "provider": "kokoro",
        "title": "Kokoro v1.0 INT8 (Default · 54 Fast CPU Voices)",
        "note": "Natural lightweight studio voices (af_bella, af_heart, am_adam, bf_emma, etc.)",
        "default": True,
    },
    {
        "repo_id": "csukuangfj/kokoro-int8-multi-lang-v1_1",
        "provider": "kokoro",
        "title": "Kokoro v1.1 INT8 Multi-Lang",
        "note": "Multi-language expressive Kokoro INT8",
    },
    {
        "repo_id": "csukuangfj/vits-piper-en_US-lessac-high",
        "provider": "piper_sherpa",
        "title": "Piper Lessac High (Sherpa VITS)",
        "note": "Fast expressive crisp American female voice",
    },
    {
        "repo_id": "csukuangfj/vits-piper-en_US-amy-medium",
        "provider": "piper_sherpa",
        "title": "Piper Amy Medium (Sherpa VITS)",
        "note": "Warm lightweight American female voice (~60 MB)",
    },
    {
        "repo_id": "csukuangfj/vits-piper-en_US-hfc_male-medium",
        "provider": "piper_sherpa",
        "title": "Piper HFC Male Medium (Sherpa VITS)",
        "note": "Clear American male voice (~60 MB)",
    },
    {
        "repo_id": "csukuangfj/vits-piper-en_US-libritts_r-medium",
        "provider": "piper_sherpa",
        "title": "Piper LibriTTS-R (904 Speakers)",
        "note": "Multi-speaker VITS with 904 selectable speaker IDs",
    },
    {
        "repo_id": "csukuangfj/vits-piper-en_GB-alan-medium",
        "provider": "piper_sherpa",
        "title": "Piper Alan Medium GB (Sherpa VITS)",
        "note": "Crisp British English male voice (~63 MB ONNX)",
    },
]


def _hf_json(url: str, timeout: float = 12.0) -> Any:
    req = urllib.request.Request(url, headers={"User-Agent": "AnidOS-Assistant/2.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


def _write_progress(state: dict[str, Any]) -> None:
    try:
        PROGRESS_FILE.parent.mkdir(parents=True, exist_ok=True)
        tmp = PROGRESS_FILE.with_suffix(".tmp")
        tmp.write_text(json.dumps(state), encoding="utf-8")
        os.replace(tmp, PROGRESS_FILE)
    except Exception:
        pass


def search_hf(query: str = "", kind: str = "llm", limit: int = 24) -> dict[str, Any]:
    """Search Hugging Face model hub for GGUF LLMs or sherpa-onnx STT/TTS models."""
    q = (query or "").strip()
    k = (kind or "llm").strip().lower()
    results: list[dict[str, Any]] = []

    if k == "llm":
        if not q:
            results.extend([{**item, "downloads": 0, "likes": 0, "installed": (MODELS_ROOT / "llm" / Path(item["filename"]).stem).is_dir()} for item in RECOMMENDED_BONSAI2])
        url = (
            f"https://huggingface.co/api/models?search={urllib.parse.quote(q or 'gguf')}"
            f"&filter=gguf&sort=downloads&direction=-1&limit={int(limit)}"
        )
        try:
            items = _hf_json(url)
            seen = {r["repo_id"] for r in results}
            for m in items:
                rid = m.get("id") or ""
                if not rid or rid in seen:
                    continue
                seen.add(rid)
                results.append({
                    "repo_id": rid,
                    "title": rid,
                    "size_label": f"↓ {m.get('downloads', 0):,}  ♥ {m.get('likes', 0)}",
                    "downloads": m.get("downloads", 0),
                    "likes": m.get("likes", 0),
                    "recommended": rid.startswith("prism-ml/Ternary-Bonsai-2"),
                    "tags": (m.get("tags") or [])[:6],
                })
        except Exception as exc:
            if not results:
                return {"ok": False, "error": f"HF search failed: {exc}"}
        return {"ok": True, "kind": k, "recommended": RECOMMENDED_BONSAI2, "results": results}

    if k == "stt":
        curated = [{**c, "installed": (MODELS_ROOT / "stt" / c["repo_id"].split("/")[-1]).is_dir()} for c in CURATED_STT_MODELS]
        if q:
            search_q = q if "sherpa" in q.lower() else f"sherpa-onnx {q}"
            try:
                items = _hf_json(f"https://huggingface.co/api/models?search={urllib.parse.quote(search_q)}&sort=downloads&direction=-1&limit={int(limit)}")
                seen = {c["repo_id"] for c in curated}
                for m in items:
                    rid = m.get("id") or ""
                    low = rid.lower()
                    if rid and rid not in seen and any(w in low for w in ("sense-voice", "whisper", "qwen3-asr", "paraformer", "zipformer", "asr")):
                        prov = "sherpa_sensevoice" if "sense-voice" in low else ("sherpa_qwen3" if "qwen3" in low else "sherpa_whisper")
                        curated.append({
                            "repo_id": rid,
                            "provider": prov,
                            "title": rid.split("/")[-1],
                            "note": f"↓ {m.get('downloads', 0):,}",
                            "installed": (MODELS_ROOT / "stt" / rid.split("/")[-1]).is_dir(),
                        })
            except Exception:
                pass
        else:
            pass
        return {"ok": True, "kind": k, "results": curated}

    if k == "tts":
        curated = [{**c, "installed": (MODELS_ROOT / "tts" / c["repo_id"].split("/")[-1]).is_dir()} for c in CURATED_TTS_MODELS]
        search_q = f"vits-piper {q}" if q and "piper" in q.lower() else (q if q and ("kokoro" in q.lower() or "sherpa" in q.lower() or "vits" in q.lower()) else (f"sherpa {q}" if q else "vits-piper-en"))
        try:
            items = _hf_json(f"https://huggingface.co/api/models?search={urllib.parse.quote(search_q)}&sort=downloads&direction=-1&limit={int(limit)}")
            seen = {c["repo_id"] for c in curated}
            for m in items:
                rid = m.get("id") or ""
                low = rid.lower()
                # Skip NCNN-only mobile repos (sherpa-onnx Python requires .onnx + tokens.txt)
                if "ncnn" in low:
                    continue
                if rid and rid not in seen and any(w in low for w in ("vits-piper", "kokoro", "supertonic")):
                    prov = "kokoro" if "kokoro" in low else ("supertonic" if "supertonic" in low else "piper_sherpa")
                    curated.append({
                        "repo_id": rid,
                        "provider": prov,
                        "title": rid.split("/")[-1],
                        "note": f"↓ {m.get('downloads', 0):,}",
                        "installed": (MODELS_ROOT / "tts" / rid.split("/")[-1]).is_dir(),
                    })
        except Exception:
            pass
        return {"ok": True, "kind": k, "results": curated}

    return {"ok": False, "error": f"Unknown search kind: {kind}"}


def repo_files(repo_id: str) -> dict[str, Any]:
    """Inspect all downloadable files & auto-detected mmproj/MTP inside a Hugging Face repo."""
    try:
        tree = _hf_json(f"https://huggingface.co/api/models/{repo_id}/tree/main?recursive=true")
    except Exception:
        data = _hf_json(f"https://huggingface.co/api/models/{repo_id}")
        tree = [{"path": s["rfilename"], "size": s.get("size") or 0, "type": "file"} for s in data.get("siblings", [])]

    files = []
    mmproj = []
    mtp = []
    lora = []
    for entry in tree:
        if entry.get("type", "file") != "file":
            continue
        p = str(entry.get("path") or "")
        sz = int(entry.get("size") or (entry.get("lfs") or {}).get("size") or 0)
        low = p.lower()
        if low.endswith(".gguf"):
            item = {"path": p, "size": sz, "size_mb": round(sz / (1024 * 1024), 1)}
            if "mmproj" in low:
                mmproj.append(item)
            elif "mtp" in low or "dflash" in low:
                mtp.append(item)
            elif any(tok in low for tok in ("-lora", "_lora", ".lora", "lora-", "lora_", "adapter")):
                lora.append(item)
            else:
                files.append(item)
    return {"ok": True, "repo_id": repo_id, "gguf": files, "mmproj": mmproj, "mtp": mtp, "lora": lora}


def _download_file(url: str, dest: Path, state: dict[str, Any], offset_bytes: int = 0, total_bytes: int = 0) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_suffix(dest.suffix + ".part")
    resume = part.stat().st_size if part.is_file() else 0
    headers = {"User-Agent": "AnidOS-Assistant/2.0"}
    if resume > 0:
        headers["Range"] = f"bytes={resume}-"
    req = urllib.request.Request(url, headers=headers)
    try:
        resp = urllib.request.urlopen(req, timeout=30)
    except urllib.error.HTTPError as exc:
        if exc.code == 416 and part.is_file():
            os.replace(part, dest)
            return
        raise
    mode = "ab" if (resume > 0 and resp.status == 206) else "wb"
    if mode == "wb":
        resume = 0
    last_emit = 0.0
    downloaded = resume
    with resp, part.open(mode) as f:
        while True:
            chunk = resp.read(256 * 1024)
            if not chunk:
                break
            f.write(chunk)
            downloaded += len(chunk)
            now = time.monotonic()
            if now - last_emit >= 0.25:
                last_emit = now
                cur_total = offset_bytes + downloaded
                state["downloaded_mb"] = round(cur_total / (1024 * 1024), 1)
                if total_bytes > 0:
                    state["total_mb"] = round(total_bytes / (1024 * 1024), 1)
                    state["progress"] = min(0.99, cur_total / total_bytes)
                _write_progress(state)
    os.replace(part, dest)


def _tree_recursive(repo_id: str, path: str = "") -> list[dict[str, Any]]:
    sub = f"/{urllib.parse.quote(path)}" if path else ""
    items = _hf_json(f"https://huggingface.co/api/models/{repo_id}/tree/main{sub}")
    files: list[dict[str, Any]] = []
    for entry in items:
        if entry.get("type") == "directory":
            ep = str(entry.get("path") or "")
            if ep.startswith(("test_wavs", ".git")):
                continue
            files.extend(_tree_recursive(repo_id, ep))
        elif entry.get("type") == "file":
            files.append(entry)
    return files


def install_hf_llm(repo_id: str, filename: str, include_mmproj: bool = True, include_mtp: bool = False) -> dict[str, Any]:
    """Download an LLM GGUF + optional mmproj & MTP into ~/.hermes/.models/llm/<model-slug>/."""
    slug = Path(filename).stem
    model_dir = MODELS_ROOT / "llm" / slug
    model_dir.mkdir(parents=True, exist_ok=True)
    info = repo_files(repo_id)

    targets: list[dict[str, Any]] = []
    main_entry = next((x for x in info["gguf"] if x["path"] == filename), {"path": filename, "size": 0})
    targets.append(main_entry)
    if include_mmproj and info["mmproj"]:
        q8 = next((x for x in info["mmproj"] if "q8" in x["path"].lower()), info["mmproj"][0])
        targets.append(q8)
    if include_mtp and info["mtp"]:
        mtp_file = next((x for x in info["mtp"] if "mtp" in x["path"].lower()), info["mtp"][0])
        targets.append(mtp_file)

    total_bytes = sum(int(t.get("size") or 0) for t in targets)
    state: dict[str, Any] = {
        "active": True, "kind": "llm", "repo_id": repo_id, "slug": slug,
        "current_file": filename, "progress": 0.0, "downloaded_mb": 0.0, "total_mb": round(total_bytes / (1024 * 1024), 1),
    }
    _write_progress(state)

    offset = 0
    for t in targets:
        rel = t["path"]
        dest = model_dir / Path(rel).name
        if dest.is_file() and dest.stat().st_size > 0:
            offset += dest.stat().st_size
            continue
        state["current_file"] = Path(rel).name
        _write_progress(state)
        url = f"https://huggingface.co/{repo_id}/resolve/main/{urllib.parse.quote(rel)}"
        _download_file(url, dest, state, offset_bytes=offset, total_bytes=total_bytes)
        offset += dest.stat().st_size

    state.update({"active": False, "progress": 1.0, "model_dir": str(model_dir), "model_path": str(model_dir / Path(filename).name)})
    _write_progress(state)
    return {"ok": True, "slug": slug, "model_dir": str(model_dir), "model_path": str(model_dir / Path(filename).name)}


def install_hf_lora(repo_id: str, filename: str) -> dict[str, Any]:
    """Download a LoRA GGUF adapter into ~/.hermes/.models/lora/<slug>/."""
    slug = Path(filename).stem
    lora_dir = MODELS_ROOT / "lora" / slug
    lora_dir.mkdir(parents=True, exist_ok=True)
    info = repo_files(repo_id)
    candidates = (info.get("lora") or []) + (info.get("gguf") or [])
    entry = next((x for x in candidates if x["path"] == filename), {"path": filename, "size": 0})
    total_bytes = int(entry.get("size") or 0)
    state: dict[str, Any] = {
        "active": True, "kind": "lora", "repo_id": repo_id, "slug": slug,
        "current_file": filename, "progress": 0.0, "downloaded_mb": 0.0, "total_mb": round(total_bytes / (1024 * 1024), 1),
    }
    _write_progress(state)
    dest = lora_dir / Path(filename).name
    if not (dest.is_file() and dest.stat().st_size > 0):
        url = f"https://huggingface.co/{repo_id}/resolve/main/{urllib.parse.quote(filename)}"
        _download_file(url, dest, state, offset_bytes=0, total_bytes=total_bytes)
    state.update({"active": False, "progress": 1.0, "model_dir": str(lora_dir), "model_path": str(dest)})
    _write_progress(state)
    return {"ok": True, "slug": slug, "model_dir": str(lora_dir), "model_path": str(dest)}


def install_hf_sherpa(kind: str, repo_id: str) -> dict[str, Any]:
    """Download a sherpa-onnx STT or TTS model directly from Hugging Face into ~/.hermes/.models/{stt,tts}/."""
    sub_root = "stt" if kind == "stt" else "tts"
    slug = repo_id.split("/")[-1]
    if "ncnn" in slug.lower():
        return {"ok": False, "error": f"{repo_id} uses NCNN format; sherpa-onnx requires an ONNX repo (without 'ncnn-' prefix)."}

    tree = _tree_recursive(repo_id)
    keep: list[tuple[str, int]] = []
    for entry in tree:
        p = str(entry.get("path") or "")
        low = p.lower()
        if low.startswith((".git", "test_wavs", "img")) or low.endswith((".py", ".sh", ".md")):
            if not low.endswith("readme.md"):
                continue
        sz = int(entry.get("size") or (entry.get("lfs") or {}).get("size") or 0)
        keep.append((p, sz))

    if not any(p.lower().endswith(".onnx") for p, _ in keep):
        return {"ok": False, "error": f"{repo_id} does not contain any .onnx model files compatible with sherpa-onnx."}

    dest_dir = MODELS_ROOT / sub_root / slug
    dest_dir.mkdir(parents=True, exist_ok=True)

    # Avoid downloading duplicate fp32 onnx if int8 exists for Whisper/SenseVoice/Kokoro
    paths_set = {p for p, _ in keep}
    filtered: list[tuple[str, int]] = []
    for p, sz in keep:
        if p.endswith(".onnx") and not p.endswith(".int8.onnx"):
            int8_alt = p[:-5] + ".int8.onnx"
            if int8_alt in paths_set and ("whisper" in slug.lower() or "sense-voice" in slug.lower() or "kokoro" in slug.lower()):
                continue
        filtered.append((p, sz))

    total_bytes = sum(sz for _, sz in filtered)
    state: dict[str, Any] = {
        "active": True, "kind": kind, "repo_id": repo_id, "slug": slug,
        "current_file": f"Fetching {len(filtered)} files...", "progress": 0.05,
        "downloaded_mb": 0.0, "total_mb": round(total_bytes / (1024 * 1024), 1),
    }
    _write_progress(state)

    large = [(p, sz) for p, sz in filtered if sz >= 1_000_000]
    small = [(p, sz) for p, sz in filtered if sz < 1_000_000]
    done_bytes = 0

    def _fetch_small(item: tuple[str, int]) -> int:
        p, _ = item
        dest = dest_dir / p
        if dest.is_file() and dest.stat().st_size > 0:
            return dest.stat().st_size
        dest.parent.mkdir(parents=True, exist_ok=True)
        url = f"https://huggingface.co/{repo_id}/resolve/main/{urllib.parse.quote(p)}"
        urllib.request.urlretrieve(url, dest)
        return dest.stat().st_size

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        for sz in pool.map(_fetch_small, small):
            done_bytes += sz

    state["downloaded_mb"] = round(done_bytes / (1024 * 1024), 1)
    _write_progress(state)

    for p, _ in large:
        dest = dest_dir / p
        if dest.is_file() and dest.stat().st_size > 0:
            done_bytes += dest.stat().st_size
            continue
        state["current_file"] = Path(p).name
        _write_progress(state)
        url = f"https://huggingface.co/{repo_id}/resolve/main/{urllib.parse.quote(p)}"
        _download_file(url, dest, state, offset_bytes=done_bytes, total_bytes=total_bytes)
        done_bytes += dest.stat().st_size

    state.update({"active": False, "progress": 1.0, "model_dir": str(dest_dir)})
    _write_progress(state)
    return {"ok": True, "kind": kind, "repo_id": repo_id, "model_dir": str(dest_dir), "slug": slug}


def main() -> int:
    args = sys.argv[1:]
    cmd = args[0] if args else "progress"
    try:
        if cmd == "search":
            kind = args[1] if len(args) > 1 else "llm"
            q = " ".join(args[2:]) if len(args) > 2 else ""
            print(json.dumps(search_hf(q, kind)))
            return 0
        if cmd == "files":
            print(json.dumps(repo_files(args[1])))
            return 0
        if cmd == "install-llm":
            pos_mmproj = True
            pos_mtp = False
            if len(args) > 1 and not args[1].startswith("{"):
                if "--no-mmproj" in args:
                    pos_mmproj = False
                elif "--mmproj" in args:
                    pos_mmproj = True
                elif len(args) > 3 and args[3] in ("0", "false", "False"):
                    pos_mmproj = False
                if "--mtp" in args or (len(args) > 4 and args[4] in ("1", "true", "True")):
                    pos_mtp = True
            data = json.loads(args[1]) if args[1].startswith("{") else {
                "repo_id": args[1],
                "filename": args[2],
                "include_mmproj": pos_mmproj,
                "include_mtp": pos_mtp,
            }
            res = install_hf_llm(
                data["repo_id"], data["filename"],
                include_mmproj=bool(data.get("include_mmproj", True)),
                include_mtp=bool(data.get("include_mtp", False)),
            )
            if "--activate" in args and res.get("ok") and res.get("model_path"):
                env_p = HERMES_HOME / "local_llm.env"
                lines = []
                if env_p.is_file():
                    lines = [ln for ln in env_p.read_text(encoding="utf-8", errors="ignore").splitlines()
                             if not ln.startswith("HERMES_BONSAI_MODEL=") and not ln.startswith("HERMES_BONSAI_MMPROJ=")]
                lines.append(f'HERMES_BONSAI_MODEL="{res["model_path"]}"')
                lines.append(f'HERMES_BONSAI_MMPROJ="{res.get("mmproj_path", "")}"')
                env_p.write_text("\n".join(lines) + "\n", encoding="utf-8")
            print(json.dumps(res))
            return 0
        if cmd == "install-stt":
            repo_id = args[1] if len(args) > 1 else "moonshine-ai/moonshine-streaming-medium"
            slug = repo_id.replace("/", "--")
            dest_dir = HERMES_HOME / ".models" / "stt" / slug
            dest_dir.mkdir(parents=True, exist_ok=True)
            print(json.dumps(install_hf_sherpa(repo_id, str(dest_dir)) if "sherpa" in repo_id.lower() else {
                "ok": True, "repo_id": repo_id, "model_dir": str(dest_dir), "kind": "stt",
                "note": "Registered Moonshine STT model; downloads weights on first voice activation."
            }))
            return 0
        if cmd == "install-tts":
            provider = (args[1] if len(args) > 1 else "kokoro").strip().lower()
            dest_dir = HERMES_HOME / ".models" / "tts" / provider
            dest_dir.mkdir(parents=True, exist_ok=True)
            print(json.dumps({"ok": True, "provider": provider, "model_dir": str(dest_dir)}))
            return 0
        if cmd == "install-sherpa":
            print(json.dumps(install_hf_sherpa(args[1], args[2])))
            return 0
        if cmd == "install-lora":
            data = json.loads(args[1]) if args[1].startswith("{") else {
                "repo_id": args[1],
                "filename": args[2],
            }
            print(json.dumps(install_hf_lora(data["repo_id"], data["filename"])))
            return 0
        if cmd == "progress":
            if PROGRESS_FILE.is_file():
                print(PROGRESS_FILE.read_text(encoding="utf-8"))
            else:
                print(json.dumps({"active": False, "progress": 0.0}))
            return 0
    except Exception as exc:
        _write_progress({"active": False, "error": str(exc)})
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
