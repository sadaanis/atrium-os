#!/usr/bin/env python3
"""Persistent GPU-only OmniVoice (k2-fsa/OmniVoice) TTS worker over Unix domain socket.

Strict GPU enforcement: requires PyTorch CUDA or Intel XPU (`torch.xpu`). Never runs on CPU.
Supports zero-shot voice cloning (`ref_audio` cached via `create_voice_clone_prompt`),
style instructions (`instruct`), and OmniVoice non-verbal sound effect tags (`[laughter]`, `[sigh]`, ...).
"""

from __future__ import annotations

import json
import os
import signal
import socket
import sys
import time
from pathlib import Path
from typing import Any, Optional


def default_socket_path() -> str:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/anid-{os.getuid()}"
    Path(runtime_dir).mkdir(parents=True, exist_ok=True)
    return os.path.join(runtime_dir, "anid-omnivoice.sock")


def require_gpu_device() -> tuple[str, str, Any]:
    """Return ``(backend, device_map, torch_dtype)`` or raise RuntimeError if no GPU exists."""
    import torch

    if torch.cuda.is_available():
        return "cuda", "cuda:0", torch.float16
    if hasattr(torch, "xpu") and torch.xpu.is_available():
        return "xpu", "xpu", torch.float16
    raise RuntimeError(
        "OmniVoice requires an active CUDA or Intel XPU GPU device. CPU-only synthesis is disabled."
    )


def _resolve_ref_text(ref_audio: str, explicit_ref_text: Optional[str]) -> str:
    if explicit_ref_text and str(explicit_ref_text).strip():
        return str(explicit_ref_text).strip()
    p = Path(ref_audio).expanduser()
    txt_sidecar = p.with_suffix(".txt")
    if txt_sidecar.is_file():
        try:
            content = txt_sidecar.read_text(encoding="utf-8").strip()
            if content:
                return content
        except Exception:
            pass
    # Pass empty string rather than None so OmniVoice does not auto-load Whisper ASR in VRAM.
    return ""


class OmniVoiceServer:
    def __init__(self, sock_path: str) -> None:
        self.sock_path = sock_path
        self.running = True
        self.backend, self.device_map, self.dtype = require_gpu_device()
        from omnivoice import OmniVoice

        model_id = os.environ.get("OMNIVOICE_MODEL", "k2-fsa/OmniVoice")
        self.model = OmniVoice.from_pretrained(
            model_id,
            device_map=self.device_map,
            dtype=self.dtype,
            load_asr=False,
        )
        self.model.eval()
        self._clone_cache: dict[tuple[str, float, str], Any] = {}

    def _get_clone_prompt(self, ref_audio: str, ref_text: str) -> Any:
        p = Path(ref_audio).expanduser()
        if not p.is_file():
            raise FileNotFoundError(f"OmniVoice reference voice file not found: {p}")
        resolved_text = _resolve_ref_text(str(p), ref_text)
        mtime = p.stat().st_mtime
        key = (str(p), mtime, resolved_text)
        if key not in self._clone_cache:
            if len(self._clone_cache) >= 4:
                self._clone_cache.pop(next(iter(self._clone_cache)))
            self._clone_cache[key] = self.model.create_voice_clone_prompt(
                ref_audio=str(p),
                ref_text=resolved_text,
            )
        return self._clone_cache[key]

    def synthesize(self, req: dict[str, Any]) -> dict[str, Any]:
        import numpy as np
        import soundfile as sf
        import torch

        text = str(req.get("text") or "").strip()
        if not text:
            raise ValueError("Text is required for OmniVoice synthesis")
        out_path = str(req.get("output_path") or "").strip()
        if not out_path:
            raise ValueError("output_path is required for OmniVoice synthesis")

        ref_audio = str(req.get("ref_audio") or "").strip()
        ref_text = str(req.get("ref_text") or "").strip()
        language = str(req.get("language") or "en").strip() or None
        instruct = str(req.get("instruct") or "").strip() or None
        speed_val = req.get("speed")
        speed = float(speed_val) if speed_val not in (None, "", 0, 1, 1.0) else None
        num_step = int(req.get("num_step") or 32)

        gen_kwargs: dict[str, Any] = {
            "text": text,
            "language": language,
            "num_step": max(8, min(64, num_step)),
        }
        if speed is not None:
            gen_kwargs["speed"] = max(0.5, min(2.0, speed))
        if ref_audio:
            gen_kwargs["voice_clone_prompt"] = self._get_clone_prompt(ref_audio, ref_text)
        elif instruct:
            gen_kwargs["instruct"] = instruct

        with torch.inference_mode():
            wavs = self.model.generate(**gen_kwargs)

        if not wavs:
            raise RuntimeError("OmniVoice generated empty output")
        audio = wavs[0]
        if hasattr(audio, "detach"):
            audio = audio.detach().cpu().numpy()
        audio = np.asarray(audio, dtype=np.float32).squeeze()
        if audio.size == 0:
            raise RuntimeError("OmniVoice generated empty audio array")

        sr = int(getattr(self.model, "sampling_rate", 24000) or 24000)
        Path(out_path).parent.mkdir(parents=True, exist_ok=True)
        sf.write(out_path, audio, sr)
        return {"ok": True, "wav_path": out_path, "sample_rate": sr, "backend": self.backend, "device": self.device_map}

    def handle_request(self, raw: str) -> dict[str, Any]:
        req = json.loads(raw)
        op = str(req.get("op") or "ping")
        if op == "ping":
            return {"ok": True, "backend": self.backend, "device": self.device_map}
        if op == "synth":
            return self.synthesize(req)
        if op == "unload":
            self.running = False
            return {"ok": True, "unloaded": True}
        raise ValueError(f"Unknown op: {op}")

    def serve(self) -> int:
        sp = Path(self.sock_path)
        if sp.exists():
            sp.unlink(missing_ok=True)
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(self.sock_path)
        srv.listen(8)
        srv.settimeout(1.0)
        idle_limit = float(os.environ.get("OMNIVOICE_IDLE_SECONDS", "180") or 180)
        last_activity = time.monotonic()

        def _stop(_sig, _frm):
            self.running = False

        signal.signal(signal.SIGTERM, _stop)
        signal.signal(signal.SIGINT, _stop)
        try:
            while self.running:
                if idle_limit > 0 and (time.monotonic() - last_activity) >= idle_limit:
                    break
                try:
                    conn, _ = srv.accept()
                except TimeoutError:
                    continue
                except OSError:
                    break
                last_activity = time.monotonic()
                with conn:
                    data = b""
                    while True:
                        chunk = conn.recv(65536)
                        if not chunk:
                            break
                        data += chunk
                        if b"\n" in data:
                            break
                    line = data.split(b"\n", 1)[0].decode("utf-8", errors="replace").strip()
                    if not line:
                        continue
                    try:
                        resp = self.handle_request(line)
                    except Exception as exc:
                        resp = {"ok": False, "error": str(exc)}
                    conn.sendall((json.dumps(resp) + "\n").encode("utf-8"))
        finally:
            srv.close()
            sp.unlink(missing_ok=True)
        return 0


def main() -> int:
    args = sys.argv[1:]
    if args and args[0] == "--check-gpu":
        backend, dev, _ = require_gpu_device()
        print(json.dumps({"ok": True, "backend": backend, "device": dev}))
        return 0
    sock_path = args[0] if args else default_socket_path()
    return OmniVoiceServer(sock_path).serve()


if __name__ == "__main__":
    raise SystemExit(main())
