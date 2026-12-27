#!/usr/bin/env python3
"""Hardware capability detection, backend runtime installer, and GGUF VRAM estimator."""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tarfile
from pathlib import Path
from typing import Any

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")


def _run(cmd: list[str], timeout: float = 4.0) -> str:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=timeout, check=False)
        return r.stdout if r.returncode == 0 else ""
    except Exception:
        return ""


def _pkg_installed(name: str) -> bool:
    if not shutil.which("pacman"):
        return False
    r = subprocess.run(["pacman", "-Q", name], capture_output=True, stdin=subprocess.DEVNULL, check=False)
    return r.returncode == 0


def _total_ram_mb() -> int:
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            if line.startswith("MemTotal:"):
                return int(line.split()[1]) // 1024
    except Exception:
        pass
    return 16384


def _cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if line.startswith("model name"):
                return line.split(":", 1)[1].strip()
    except Exception:
        pass
    return os.uname().machine


def _find_llama_bin(backend: str) -> str:
    for root in (HERMES_HOME / ".tools", HERMES_HOME / "tools"):
        d = root / f"prism-llama-{backend}"
        if d.is_dir():
            for hit in sorted(d.rglob("llama-server")):
                if hit.is_file() and os.access(hit, os.X_OK):
                    return str(hit)
    if backend in ("sycl", "cuda", "rocm"):
        sys_srv = shutil.which("llama-server")
        lib_name = {"sycl": "libggml-sycl.so", "cuda": "libggml-cuda.so", "rocm": "libggml-hip.so"}[backend]
        if sys_srv and (
            (Path("/usr/lib/ggml") / lib_name).exists()
            or (Path("/usr/lib") / lib_name).exists()
        ):
            return sys_srv
    return ""


def _find_vllm_bin(backend: str = "vulkan") -> str:
    """Locate vllm-server binary for *backend* ('vulkan' | 'cpu')."""
    search_dirs: list[Path] = []
    for root in (HERMES_HOME / ".tools", HERMES_HOME / "tools"):
        search_dirs.extend([root / f"vllm-cpp-{backend}", root / "vllm-cpp-vulkan", root / "vllm-cpp-cpu"])
    search_dirs.append(HERMES_HOME / ".src" / "vllm.cpp" / "build-vulkan" / "examples")
    for d in search_dirs:
        if not d.is_dir():
            continue
        for hit in (d / "vllm-server", d / "bin" / "vllm-server"):
            if hit.is_file() and os.access(hit, os.X_OK):
                return str(hit)
    return shutil.which("vllm-server") or ""


def vllm_status(deep_probe: bool = False) -> dict[str, Any]:
    """Return installation & version info for local vllm.cpp server (cached by binary mtime)."""
    vulk_bin = _find_vllm_bin("vulkan")
    cpu_bin = _find_vllm_bin("cpu")
    primary = vulk_bin or cpu_bin
    version = ""
    probe_err = ""
    if primary:
        try:
            mtime = Path(primary).stat().st_mtime
        except OSError:
            mtime = 0.0
        cache_path = HERMES_HOME / "state" / "vllm_probe.json"
        cached = None
        if not deep_probe and cache_path.is_file():
            try:
                c = json.loads(cache_path.read_text(encoding="utf-8"))
                if c.get("primary") == primary and c.get("mtime") == mtime:
                    cached = c
            except Exception:
                cached = None
        if cached is not None:
            version = str(cached.get("version") or "")
            probe_err = str(cached.get("error") or "")
        else:
            probe_err = _probe_llama_bin(primary)
            if not probe_err:
                version = _run([primary, "--version"], timeout=2.5).strip()
            try:
                cache_path.parent.mkdir(parents=True, exist_ok=True)
                cache_path.write_text(
                    json.dumps({"primary": primary, "mtime": mtime, "version": version, "error": probe_err}),
                    encoding="utf-8",
                )
            except Exception:
                pass
    ready = bool(primary and not probe_err)
    return {
        "installed": bool(primary),
        "ready": ready,
        "version": version,
        "error": probe_err,
        "vulkan_bin": vulk_bin,
        "cpu_bin": cpu_bin,
    }


def inspect_gguf_quant(model_path: str | Path) -> dict[str, Any]:
    """Classify whether a GGUF file is ternary (PQ/PTQ/TQ/BitNet) or binary (Q/IQ/INT/FP/BF)."""
    name = Path(model_path).name.lower() if model_path else ""
    is_ternary = bool(
        re.search(r"(?:^|[-_.])(?:pq\d+|ptq\d+|tq\d+|i2_s|tl[12])(?:$|[-_.])", name)
        or "ternary" in name
        or "1.58" in name
        or "bitnet" in name
        or "pq2" in name
        or "ptq1" in name
    )
    quant = "unknown"
    m = re.search(
        r"(?:^|[-_.])((?:pq|ptq|tq|i2_s|tl|iq|int|fp|bf|f|q)\d*(?:_[a-z0-9_]+)?)",
        name,
        flags=re.IGNORECASE,
    )
    if m:
        quant = m.group(1).upper()
    family = "ternary" if is_ternary else "binary"
    return {
        "quant": quant,
        "quant_family": family,
        "is_ternary": is_ternary,
        "supports_prism": True,
        "supports_vllm_cpp": not is_ternary,
        "reason": (
            f"{quant} ternary weights require PrismML llama.cpp (unsupported by vllm.cpp)"
            if is_ternary else f"{quant} binary GGUF weights compatible with both vllm.cpp and llama.cpp"
        ),
    }


OMNIVOICE_VENV = HERMES_HOME / ".tools" / "omnivoice-venv"
OMNIVOICE_CPP_DIR = HERMES_HOME / ".tools" / "omnivoice-cpp"
OMNIVOICE_MODELS_DIR = HERMES_HOME / ".models" / "tts" / "omnivoice"
OMNIVOICE_CPP_REPO = "https://github.com/ServeurpersoCom/omnivoice.cpp.git"
OMNIVOICE_GGUF_BASE_URL = "https://huggingface.co/Serveurperso/OmniVoice-GGUF/resolve/main"

ZONOS3_CPP_DIR = HERMES_HOME / ".tools" / "zonos3-cpp"
ZONOS3_MODELS_DIR = HERMES_HOME / ".models" / "tts" / "zonos3-mini"
ZONOS3_REPO = "https://github.com/Zyphra/ZONOS3.git"
ZONOS3_GGUF_BASE_URL = "https://huggingface.co/Zyphra/ZONOS3-Mini/resolve/main/gguf"


def _fast_gpu_present() -> tuple[bool, bool, bool]:
    """Fast GPU presence check via sysfs/proc/dev without spawning vulkaninfo."""
    has_nvidia = bool(shutil.which("nvidia-smi") or Path("/dev/nvidia0").exists())
    has_dri = Path("/dev/dri").is_dir() and any(Path("/dev/dri").glob("renderD*"))
    has_intel_gpu = False
    if has_dri:
        for uev in Path("/sys/class/drm").glob("card*/device/vendor"):
            try:
                if uev.read_text(encoding="utf-8").strip().lower() == "0x8086":
                    has_intel_gpu = True
                    break
            except Exception:
                pass
        if not has_intel_gpu:
            has_intel_gpu = bool(re.search(r"Intel.*(Arc|Graphics|UHD|Iris|Core Ultra)", _run(["lspci"]), re.I))
    return has_nvidia, has_intel_gpu, has_dri


def _fast_amd_present() -> bool:
    """Detect AMD Radeon / RDNA GPUs via DRM sysfs vendor ID or lspci."""
    if Path("/dev/dri").is_dir():
        for uev in Path("/sys/class/drm").glob("card*/device/vendor"):
            try:
                if uev.read_text(encoding="utf-8", errors="ignore").strip().lower() in ("0x1002", "0x1022"):
                    return True
            except Exception:
                pass
    return bool(re.search(r"AMD.*(Radeon|RDNA|RX\s*\d|Ryzen.*Graphics|Vega|Strix)", _run(["lspci"]), re.I))


def _detect_gpu_vram_mb(has_nvidia: bool, has_amd: bool) -> int:
    """Return dedicated VRAM in MiB (0 on shared-memory iGPUs / CPU)."""
    if has_nvidia and shutil.which("nvidia-smi"):
        try:
            r = subprocess.run(
                ["nvidia-smi", "--query-gpu=memory.total", "--format=csv,noheader,nounits"],
                capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=3.0, check=False,
            )
            if r.returncode == 0 and r.stdout.strip():
                return max(int(float(line.strip())) for line in r.stdout.splitlines() if line.strip())
        except Exception:
            pass
    if has_amd:
        for vf in Path("/sys/class/drm").glob("card*/device/mem_info_vram_total"):
            try:
                v_bytes = int(vf.read_text(encoding="utf-8", errors="ignore").strip())
                if v_bytes > 0:
                    return v_bytes // (1024 * 1024)
            except Exception:
                pass
    return 0


def _recommend_omnivoice_target(
    has_nvidia: bool, has_intel_gpu: bool, has_amd_gpu: bool, has_dri: bool
) -> tuple[str, str, str]:
    """Choose (backend, device, quant) matched to detected hardware."""
    has_vulkan_tools = bool(shutil.which("glslc") and (Path("/usr/lib/libvulkan.so").exists() or Path("/usr/lib64/libvulkan.so").exists()))
    vram_mb = _detect_gpu_vram_mb(has_nvidia, has_amd_gpu)
    quant = "Q8_0" if vram_mb >= 6144 else "Q4_K_M"
    if has_nvidia and shutil.which("nvcc"):
        return "cuda", "CUDA0", quant
    if (has_nvidia or has_intel_gpu or has_amd_gpu or has_dri) and has_vulkan_tools:
        return "vulkan", "Vulkan0", quant
    if (has_nvidia or has_intel_gpu or has_amd_gpu or has_dri) and shutil.which("glslc"):
        return "vulkan", "Vulkan0", quant
    return "cpu", "CPU", quant


def _find_omnivoice_gguf_pair() -> tuple[Optional[Path], Optional[Path], str]:
    """Locate matching (base_gguf, tokenizer_gguf, quant_label) in OMNIVOICE_MODELS_DIR."""
    if not OMNIVOICE_MODELS_DIR.is_dir():
        return None, None, ""
    for quant in ("Q4_K_M", "Q8_0", "BF16", "F32"):
        base = OMNIVOICE_MODELS_DIR / f"omnivoice-base-{quant}.gguf"
        tok = OMNIVOICE_MODELS_DIR / f"omnivoice-tokenizer-{quant}.gguf"
        if base.is_file() and base.stat().st_size > 100_000_000 and tok.is_file() and tok.stat().st_size > 100_000_000:
            return base, tok, quant
    bases = sorted(p for p in OMNIVOICE_MODELS_DIR.glob("omnivoice-base-*.gguf") if p.stat().st_size > 100_000_000)
    toks = sorted(p for p in OMNIVOICE_MODELS_DIR.glob("omnivoice-tokenizer-*.gguf") if p.stat().st_size > 100_000_000)
    if bases and toks:
        return bases[0], toks[0], bases[0].stem.replace("omnivoice-base-", "")
    return None, None, ""


def omnivoice_status(deep_probe: bool = False) -> dict[str, Any]:
    """Check whether lightweight C++/GGML OmniVoice runtime + GGUF model weights are ready."""
    has_nvidia, has_intel_gpu, has_dri = _fast_gpu_present()
    has_amd_gpu = _fast_amd_present()
    gpu_supported = bool(has_nvidia or ((has_intel_gpu or has_amd_gpu) and has_dri))
    rec_backend, rec_dev, rec_quant = _recommend_omnivoice_target(
        has_nvidia, has_intel_gpu, has_amd_gpu, has_dri
    )

    build_dir = OMNIVOICE_CPP_DIR / "build"
    tts_bin = build_dir / "omnivoice-tts"
    srv_bin = build_dir / "tts-server"
    has_bins = tts_bin.is_file() and srv_bin.is_file()
    base_gguf, tok_gguf, quant = _find_omnivoice_gguf_pair()
    model_cached = bool(base_gguf and tok_gguf)

    installed_backend = "none"
    installed_dev = ""
    if has_bins:
        if any(build_dir.glob("libggml-cuda*.so*")):
            installed_backend, installed_dev = "cuda", "CUDA0"
        elif any(build_dir.rglob("libggml-vulkan*.so*")):
            installed_backend, installed_dev = "vulkan", "Vulkan0"
        else:
            installed_backend, installed_dev = "cpu", "CPU"

    out: dict[str, Any] = {
        "installed": bool(has_bins and model_cached),
        "ready": bool(has_bins and model_cached),
        "gpu_supported": gpu_supported,
        "gpu_backend": installed_backend if has_bins else rec_backend,
        "recommended_backend": rec_backend,
        "recommended_quant": rec_quant,
        "device": installed_dev if has_bins else rec_dev,
        "model_cached": model_cached,
        "quant": quant or rec_quant,
        "base_model": str(base_gguf) if base_gguf else "",
        "codec_model": str(tok_gguf) if tok_gguf else "",
        "runtime": "omnivoice.cpp",
        "error": "",
    }
    if deep_probe and has_bins:
        try:
            r = subprocess.run(
                [str(tts_bin), "--help"],
                capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=5.0, check=False,
            )
            if "Usage:" not in (r.stderr or r.stdout):
                out["ready"] = False
                out["error"] = "omnivoice-tts binary failed health check."
        except Exception as exc:
            out["ready"] = False
            out["error"] = f"omnivoice-tts probe failed: {exc}"

    if not out["error"]:
        if not has_bins and not model_cached:
            out["error"] = f"C++ OmniVoice not installed ({rec_backend.upper()} + {rec_quant} GGUF)."
        elif not has_bins:
            out["error"] = "omnivoice.cpp binaries missing; click Install to compile."
        elif not model_cached:
            out["error"] = f"OmniVoice GGUF weights missing ({rec_quant}); click Install to download."
    return out


def _ensure_vulkan_cmake_deps(deps_dir: Path) -> list[str]:
    """Ensure Vulkan + SPIRV-Headers dev files exist for non-root CMake builds."""
    have_vk_h = Path("/usr/include/vulkan/vulkan.h").is_file()
    have_spirv_cfg = any(
        Path(p).is_file()
        for p in (
            "/usr/share/cmake/SPIRV-Headers/SPIRV-HeadersConfig.cmake",
            "/usr/lib/cmake/SPIRV-Headers/SPIRV-HeadersConfig.cmake",
            "/usr/lib64/cmake/SPIRV-Headers/SPIRV-HeadersConfig.cmake",
        )
    )
    if have_vk_h and have_spirv_cfg:
        return []

    deps_dir.mkdir(parents=True, exist_ok=True)
    vk_h_local = deps_dir / "usr" / "include" / "vulkan" / "vulkan.h"
    spirv_local = deps_dir / "usr" / "share" / "cmake" / "SPIRV-Headers" / "SPIRV-HeadersConfig.cmake"

    def _unpack_pacman_pkg(pkg_name: str, subpaths: list[str]) -> bool:
        pkgs = sorted(Path("/var/cache/pacman/pkg").glob(f"{pkg_name}-*.pkg.tar.zst"))
        pkg_path: Optional[Path] = pkgs[-1] if pkgs else None
        tmp_dl: Optional[Path] = None
        if pkg_path is None and shutil.which("pacman") and shutil.which("curl"):
            sp = subprocess.run(["pacman", "-Sp", pkg_name], capture_output=True, text=True, timeout=10, check=False)
            urls = [ln.strip() for ln in (sp.stdout or "").splitlines() if ln.strip().startswith("http")]
            if urls:
                tmp_dl = deps_dir / f".{pkg_name}.pkg.tar.zst"
                dl = subprocess.run(["curl", "-fsSL", urls[0], "-o", str(tmp_dl)], capture_output=True, text=True, timeout=45, check=False)
                if dl.returncode == 0 and tmp_dl.is_file():
                    pkg_path = tmp_dl
        if pkg_path is None:
            return False
        cmd = ["tar", "--use-compress-program=zstd", "-xf", str(pkg_path), "-C", str(deps_dir)] + subpaths
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=45, check=False)
        if tmp_dl is not None:
            tmp_dl.unlink(missing_ok=True)
        return res.returncode == 0

    if not have_vk_h and not vk_h_local.is_file():
        _unpack_pacman_pkg("vulkan-headers", ["usr/include"])
        if not vk_h_local.is_file() and shutil.which("git"):
            vh_git = deps_dir / "_Vulkan-Headers"
            if not vh_git.is_dir():
                subprocess.run(
                    ["git", "clone", "--depth", "1", "https://github.com/KhronosGroup/Vulkan-Headers.git", str(vh_git)],
                    capture_output=True, text=True, timeout=60, check=False,
                )
            if (vh_git / "include" / "vulkan" / "vulkan.h").is_file():
                (deps_dir / "usr").mkdir(parents=True, exist_ok=True)
                shutil.copytree(vh_git / "include", deps_dir / "usr" / "include", dirs_exist_ok=True)

    if not have_spirv_cfg and not spirv_local.is_file():
        _unpack_pacman_pkg("spirv-headers", ["usr"])
        if not spirv_local.is_file() and shutil.which("git"):
            sh_git = deps_dir / "_SPIRV-Headers"
            if not sh_git.is_dir():
                subprocess.run(
                    ["git", "clone", "--depth", "1", "https://github.com/KhronosGroup/SPIRV-Headers.git", str(sh_git)],
                    capture_output=True, text=True, timeout=60, check=False,
                )
            if sh_git.is_dir():
                subprocess.run(
                    ["cmake", "-S", str(sh_git), "-B", str(sh_git / "build"), f"-DCMAKE_INSTALL_PREFIX={deps_dir / 'usr'}"],
                    capture_output=True, text=True, timeout=30, check=False,
                )
                subprocess.run(
                    ["cmake", "--install", str(sh_git / "build")],
                    capture_output=True, text=True, timeout=30, check=False,
                )

    flags: list[str] = []
    if vk_h_local.is_file():
        flags.append(f"-DVulkan_INCLUDE_DIR={deps_dir / 'usr' / 'include'}")
    for lib_cand in ("/usr/lib/libvulkan.so", "/usr/lib64/libvulkan.so", "/usr/lib/x86_64-linux-gnu/libvulkan.so.1"):
        if Path(lib_cand).exists():
            flags.append(f"-DVulkan_LIBRARY={lib_cand}")
            break
    if (deps_dir / "usr").is_dir():
        flags.append(f"-DCMAKE_PREFIX_PATH={deps_dir / 'usr'}")
    return flags


def _download_file_atomic(url: str, dest: Path, timeout_s: float = 900.0) -> tuple[bool, str]:
    """Download URL into dest atomically using curl."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_name(dest.name + ".part")
    curl_bin = shutil.which("curl")
    if not curl_bin:
        return False, "curl not found in PATH"
    res = subprocess.run(
        [curl_bin, "-fSL", "-C", "-", url, "-o", str(part)],
        capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=timeout_s, check=False,
    )
    if res.returncode != 0 or not part.is_file() or part.stat().st_size < 1_000_000:
        err = (res.stderr or res.stdout or f"curl rc={res.returncode}").strip()[-200:]
        return False, err
    part.replace(dest)
    return True, ""


def install_omnivoice() -> dict[str, Any]:
    """Build lightweight C++/GGML omnivoice.cpp for detected GPU (CUDA/Vulkan/CPU) & download GGUF."""
    if not shutil.which("cmake") or not shutil.which("git") or not (shutil.which("g++") or shutil.which("clang++")):
        return {"ok": False, "error": "git, cmake, and g++/clang++ are required to build omnivoice.cpp.", **omnivoice_status()}

    hw = detect_hardware()
    has_dri = Path("/dev/dri").is_dir() and any(Path("/dev/dri").glob("renderD*"))
    backend, _dev, quant = _recommend_omnivoice_target(
        bool(hw.get("nvidia_gpu")), bool(hw.get("intel_gpu")), bool(hw.get("amd_gpu")), has_dri
    )

    OMNIVOICE_CPP_DIR.parent.mkdir(parents=True, exist_ok=True)
    if not (OMNIVOICE_CPP_DIR / "CMakeLists.txt").is_file():
        if OMNIVOICE_CPP_DIR.exists():
            shutil.rmtree(OMNIVOICE_CPP_DIR, ignore_errors=True)
        cl = subprocess.run(
            ["git", "clone", "--depth", "1", "--recurse-submodules", "--shallow-submodules", OMNIVOICE_CPP_REPO, str(OMNIVOICE_CPP_DIR)],
            capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=300, check=False,
        )
        if cl.returncode != 0:
            return {"ok": False, "error": f"git clone failed: {(cl.stderr or cl.stdout).strip()[-220:]}", **omnivoice_status()}
    else:
        subprocess.run(["git", "-C", str(OMNIVOICE_CPP_DIR), "pull", "--ff-only"], capture_output=True, text=True, timeout=60, check=False)
        subprocess.run(["git", "-C", str(OMNIVOICE_CPP_DIR), "submodule", "update", "--init", "--recursive", "--depth", "1"], capture_output=True, text=True, timeout=120, check=False)

    build_dir = OMNIVOICE_CPP_DIR / "build"

    def _try_build(target_be: str) -> tuple[bool, str]:
        shutil.rmtree(build_dir, ignore_errors=True)
        cfg_cmd = ["cmake", "-S", str(OMNIVOICE_CPP_DIR), "-B", str(build_dir)]
        if shutil.which("ninja"):
            cfg_cmd += ["-G", "Ninja"]
        if target_be == "cuda":
            cfg_cmd += ["-DGGML_CUDA=ON", "-DCMAKE_CUDA_FLAGS=-allow-unsupported-compiler"]
        elif target_be == "vulkan":
            cfg_cmd += ["-DGGML_VULKAN=ON"] + _ensure_vulkan_cmake_deps(OMNIVOICE_CPP_DIR / "_vulkan_headers")
        c_res = subprocess.run(cfg_cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=180, check=False)
        if c_res.returncode != 0:
            return False, f"cmake ({target_be}) failed: {(c_res.stderr or c_res.stdout).strip()[-240:]}"
        b_res = subprocess.run(
            ["cmake", "--build", str(build_dir), "--config", "Release", "-j", str(os.cpu_count() or 4)],
            capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=900, check=False,
        )
        if b_res.returncode != 0:
            return False, f"build ({target_be}) failed: {(b_res.stderr or b_res.stdout).strip()[-240:]}"
        return True, ""

    ok_build, build_err = _try_build(backend)
    if not ok_build and backend == "cuda":
        fb = "vulkan" if shutil.which("glslc") else "cpu"
        ok_build, build_err = _try_build(fb)
    elif not ok_build and backend == "vulkan":
        ok_build, build_err = _try_build("cpu")
    if not ok_build:
        return {"ok": False, "error": build_err, **omnivoice_status()}

    base_name = f"omnivoice-base-{quant}.gguf"
    tok_name = f"omnivoice-tokenizer-{quant}.gguf"
    for fname in (base_name, tok_name):
        dest = OMNIVOICE_MODELS_DIR / fname
        if dest.is_file() and dest.stat().st_size > 100_000_000:
            continue
        dl_ok, dl_err = _download_file_atomic(f"{OMNIVOICE_GGUF_BASE_URL}/{fname}", dest)
        if not dl_ok:
            return {"ok": False, "error": f"Model download failed ({fname}): {dl_err}", **omnivoice_status()}

    # Reclaim disk space from legacy 7.8 GB PyTorch venv & incomplete HF checkpoint
    if OMNIVOICE_VENV.is_dir():
        shutil.rmtree(OMNIVOICE_VENV, ignore_errors=True)
    hf_old = Path.home() / ".cache" / "huggingface" / "hub" / "models--k2-fsa--OmniVoice"
    if hf_old.is_dir():
        shutil.rmtree(hf_old, ignore_errors=True)

    st = omnivoice_status(deep_probe=True)
    return {
        "ok": bool(st.get("ready")),
        "error": "" if st.get("ready") else (st.get("error") or "OmniVoice C++ runtime setup incomplete."),
        **st,
    }


def _find_zonos3_bins() -> tuple[Optional[Path], Optional[Path], Optional[Path]]:
    """Locate (zonos3_server, zonos3_cli, spk_encoder_cli) in ZONOS3 build dirs."""
    bdir = ZONOS3_CPP_DIR / "servers" / "ggml" / "build"
    def _pick(name: str) -> Optional[Path]:
        for cand in (bdir / name, bdir / "bin" / name):
            if cand.is_file():
                return cand
        return None
    return _pick("zonos3-server"), _pick("zonos3-cli"), _pick("spk-encoder-cli")


def _find_zonos3_models() -> tuple[Optional[Path], Optional[Path], Optional[Path], Optional[Path]]:
    """Locate (backbone, zac_decoder, spk_encoder, steer) GGUF paths."""
    if not ZONOS3_MODELS_DIR.is_dir():
        return None, None, None, None
    bb = next(
        (p for p in (ZONOS3_MODELS_DIR / "backbone-ptq.gguf", ZONOS3_MODELS_DIR / "backbone-q8_0.gguf", ZONOS3_MODELS_DIR / "backbone-f16.gguf")
         if p.is_file() and p.stat().st_size > 100_000_000),
        None,
    )
    dec = next(
        (p for p in (ZONOS3_MODELS_DIR / "zac-keep2.gguf", ZONOS3_MODELS_DIR / "zac.gguf")
         if p.is_file() and p.stat().st_size > 100_000_000),
        None,
    )
    spk = ZONOS3_MODELS_DIR / "spk-encoder.gguf"
    steer = ZONOS3_MODELS_DIR / "steer.gguf"
    return (
        bb,
        dec,
        spk if spk.is_file() and spk.stat().st_size > 10_000_000 else None,
        steer if steer.is_file() and steer.stat().st_size > 10_000 else None,
    )


def zonos3_status(deep_probe: bool = False) -> dict[str, Any]:
    """Check whether Zyphra ZONOS3-Mini C++ GGML runtime + GGUF weights are ready."""
    has_nvidia, has_intel_gpu, has_dri = _fast_gpu_present()
    has_amd_gpu = _fast_amd_present()
    gpu_supported = bool(has_nvidia or ((has_intel_gpu or has_amd_gpu) and has_dri))
    rec_backend, rec_dev, _ = _recommend_omnivoice_target(
        has_nvidia, has_intel_gpu, has_amd_gpu, has_dri
    )
    srv_bin, cli_bin, spk_bin = _find_zonos3_bins()
    has_bins = bool(srv_bin and srv_bin.is_file())
    bb, dec, spk, steer = _find_zonos3_models()
    model_cached = bool(bb and dec)

    bdir = (srv_bin.parent if srv_bin else (ZONOS3_CPP_DIR / "servers" / "ggml" / "build"))
    installed_backend = "none"
    installed_dev = ""
    if has_bins:
        if any(bdir.glob("libggml-cuda*.so*")):
            installed_backend, installed_dev = "cuda", "CUDA0"
        elif any(bdir.rglob("libggml-vulkan*.so*")):
            installed_backend, installed_dev = "vulkan", "Vulkan0"
        else:
            installed_backend, installed_dev = "cpu", "CPU"

    out: dict[str, Any] = {
        "installed": bool(has_bins and model_cached),
        "ready": bool(has_bins and model_cached),
        "gpu_supported": gpu_supported,
        "gpu_backend": installed_backend if has_bins else rec_backend,
        "recommended_backend": rec_backend,
        "device": installed_dev if has_bins else rec_dev,
        "model_cached": model_cached,
        "quant": "PTQ (Q4_0/Q8_0)",
        "backbone": str(bb) if bb else "",
        "decoder": str(dec) if dec else "",
        "spk_encoder": str(spk) if spk else "",
        "spk_encoder_cli": str(spk_bin) if spk_bin else "",
        "steer": str(steer) if steer else "",
        "has_cloning": bool(spk),
        "runtime": "zonos3.cpp",
        "error": "",
    }
    if deep_probe and has_bins and srv_bin:
        try:
            r = subprocess.run([str(srv_bin), "--help"], capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=5.0, check=False)
            if "zonos3" not in (r.stderr + r.stdout).lower():
                out["ready"] = False
                out["error"] = "zonos3-server binary failed health check."
        except Exception as exc:
            out["ready"] = False
            out["error"] = f"zonos3-server probe failed: {exc}"
    if not out["error"]:
        if not has_bins and not model_cached:
            out["error"] = f"ZONOS3-Mini not installed ({rec_backend.upper()} · ~1.16 GB GGUF)."
        elif not has_bins:
            out["error"] = "zonos3-server binary missing; click Install to compile."
        elif not model_cached:
            out["error"] = "ZONOS3-Mini GGUF weights missing; click Install to download."
    return out


def install_zonos3() -> dict[str, Any]:
    """Build Zyphra ZONOS3-Mini C++/GGML runtime and download PTQ + ZAC + SpkEncoder GGUFs."""
    if not shutil.which("cmake") or not shutil.which("git") or not shutil.which("cargo") or not (shutil.which("g++") or shutil.which("clang++")):
        return {"ok": False, "error": "git, cmake, cargo, and g++/clang++ are required to build zonos3.cpp.", **zonos3_status()}

    hw = detect_hardware()
    has_dri = Path("/dev/dri").is_dir() and any(Path("/dev/dri").glob("renderD*"))
    backend, _dev, _q = _recommend_omnivoice_target(
        bool(hw.get("nvidia_gpu")), bool(hw.get("intel_gpu")), bool(hw.get("amd_gpu")), has_dri
    )

    ZONOS3_CPP_DIR.parent.mkdir(parents=True, exist_ok=True)
    if not (ZONOS3_CPP_DIR / "servers" / "ggml" / "CMakeLists.txt").is_file():
        if ZONOS3_CPP_DIR.exists():
            shutil.rmtree(ZONOS3_CPP_DIR, ignore_errors=True)
        cl = subprocess.run(
            ["git", "clone", "--depth", "1", ZONOS3_REPO, str(ZONOS3_CPP_DIR)],
            capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=300, check=False,
        )
        if cl.returncode != 0:
            return {"ok": False, "error": f"git clone failed: {(cl.stderr or cl.stdout).strip()[-220:]}", **zonos3_status()}
    else:
        subprocess.run(["git", "-C", str(ZONOS3_CPP_DIR), "pull", "--ff-only"], capture_output=True, text=True, timeout=60, check=False)

    sub = subprocess.run(
        ["git", "-C", str(ZONOS3_CPP_DIR), "submodule", "update", "--init", "--depth", "1", "servers/ggml/ggml", "third_party/zyphra-textnorm"],
        capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=240, check=False,
    )
    if sub.returncode != 0:
        return {"ok": False, "error": f"submodule init failed: {(sub.stderr or sub.stdout).strip()[-220:]}", **zonos3_status()}

    ggml_src = ZONOS3_CPP_DIR / "servers" / "ggml"
    build_dir = ggml_src / "build"

    def _try_build(target_be: str) -> tuple[bool, str]:
        shutil.rmtree(build_dir, ignore_errors=True)
        cfg_cmd = ["cmake", "-S", str(ggml_src), "-B", str(build_dir), "-DCMAKE_BUILD_TYPE=Release"]
        if shutil.which("ninja"):
            cfg_cmd += ["-G", "Ninja"]
        if target_be == "cuda":
            cfg_cmd += ["-DGGML_CUDA=ON", "-DCMAKE_CUDA_FLAGS=-allow-unsupported-compiler"]
        elif target_be == "vulkan":
            cfg_cmd += ["-DGGML_VULKAN=ON"] + _ensure_vulkan_cmake_deps(ZONOS3_CPP_DIR / "_vulkan_headers")
        c_res = subprocess.run(cfg_cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=180, check=False)
        if c_res.returncode != 0:
            return False, f"cmake ({target_be}) failed: {(c_res.stderr or c_res.stdout).strip()[-240:]}"
        b_res = subprocess.run(
            ["cmake", "--build", str(build_dir), "--target", "zonos3-server", "spk-encoder-cli", "--config", "Release", "-j", str(os.cpu_count() or 4)],
            capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=1200, check=False,
        )
        if b_res.returncode != 0:
            return False, f"build ({target_be}) failed: {(b_res.stderr or b_res.stdout).strip()[-240:]}"
        return True, ""

    ok_build, build_err = _try_build(backend)
    if not ok_build and backend == "cuda":
        fb = "vulkan" if shutil.which("glslc") else "cpu"
        ok_build, build_err = _try_build(fb)
    elif not ok_build and backend == "vulkan":
        ok_build, build_err = _try_build("cpu")
    if not ok_build:
        return {"ok": False, "error": build_err, **zonos3_status()}

    for fname, min_sz in (
        ("backbone-ptq.gguf", 100_000_000),
        ("zac-keep2.gguf", 100_000_000),
        ("spk-encoder.gguf", 10_000_000),
        ("steer.gguf", 10_000),
    ):
        dest = ZONOS3_MODELS_DIR / fname
        if dest.is_file() and dest.stat().st_size >= min_sz:
            continue
        # Note: _download_file_atomic checks >= 1MB unless steer.gguf (~205KB)
        if min_sz < 1_000_000:
            dest.parent.mkdir(parents=True, exist_ok=True)
            curl_bin = shutil.which("curl")
            if curl_bin:
                subprocess.run([curl_bin, "-fSL", f"{ZONOS3_GGUF_BASE_URL}/{fname}", "-o", str(dest)],
                               capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=60, check=False)
            continue
        dl_ok, dl_err = _download_file_atomic(f"{ZONOS3_GGUF_BASE_URL}/{fname}", dest)
        if not dl_ok:
            return {"ok": False, "error": f"Model download failed ({fname}): {dl_err}", **zonos3_status()}

    st = zonos3_status(deep_probe=True)
    return {
        "ok": bool(st.get("ready")),
        "error": "" if st.get("ready") else (st.get("error") or "ZONOS3-Mini setup incomplete."),
        **st,
    }


def install_vllm_cpp() -> dict[str, Any]:
    """Download prebuilt vllm.cpp Vulkan & CPU binaries (or verify local build)."""
    cur = vllm_status()
    if cur["ready"]:
        return {"ok": True, **cur, "message": f"vllm.cpp ready ({cur['version']})"}
    import tempfile
    import urllib.request

    installed_any = False
    errors: list[str] = []
    for variant in ("vulkan", "cpu"):
        dest = HERMES_HOME / ".tools" / f"vllm-cpp-{variant}"
        dest.mkdir(parents=True, exist_ok=True)
        url = f"https://github.com/localai-org/vllm.cpp/releases/download/v0.0.2/vllm.cpp-0.0.2-linux-x86_64-glibc-{variant}.tar.gz"
        sha_url = url + ".sha256"
        try:
            with urllib.request.urlopen(sha_url, timeout=15) as r:
                expected_sha = r.read().decode("utf-8").strip().split()[0].lower()
            with tempfile.NamedTemporaryFile(suffix=".tar.gz", delete=False) as tf:
                tmp_path = Path(tf.name)
            try:
                urllib.request.urlretrieve(url, tmp_path)
                h = hashlib.sha256()
                with tmp_path.open("rb") as pf:
                    for chunk in iter(lambda: pf.read(1 << 20), b""):
                        h.update(chunk)
                if h.hexdigest().lower() != expected_sha:
                    raise ValueError(f"Checksum mismatch for {variant}")
                with tarfile.open(tmp_path, "r:gz") as tf:
                    members = []
                    for member in tf.getmembers():
                        parts = Path(member.name).parts
                        if len(parts) > 1:
                            member.name = str(Path(*parts[1:]))
                            members.append(member)
                    tf.extractall(dest, members=members)
                srv = dest / "vllm-server"
                if srv.is_file():
                    srv.chmod(0o755)
                    installed_any = True
            finally:
                tmp_path.unlink(missing_ok=True)
        except Exception as exc:
            errors.append(f"{variant}: {exc}")
    st = vllm_status()
    return {"ok": installed_any and st["ready"], "errors": errors, **st}


def _probe_llama_bin(bin_path: str) -> str:
    """Return empty string if *bin_path* executes '--version' cleanly, else a short missing-lib/error hint."""
    if not bin_path:
        return "Missing llama-server binary"
    try:
        res = subprocess.run(
            [bin_path, "--version"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
            timeout=2.5,
            check=False,
        )
        if res.returncode == 0:
            return ""
        msg = (res.stderr or res.stdout or "").strip()
        m = re.search(r"error while loading shared libraries:\s*([^:\s]+)", msg)
        if m:
            lib = m.group(1)
            if lib in ("libssl.so.4", "libcrypto.so.4"):
                inst = _run(["pacman", "-Q", "openssl"]).strip() or "openssl 3.x"
                return f"Installed {inst} provides libssl.so.3, but llama-cpp needs OpenSSL 4 ({lib}) — run 'sudo pacman -Syu'"
            return f"Missing {lib} (run 'sudo pacman -Syu')"
        return msg.splitlines()[0][:80] if msg else f"Binary exited {res.returncode}"
    except Exception as exc:
        return str(exc)[:80]


def detect_hardware() -> dict[str, Any]:
    lspci = _run(["lspci"])
    ram_mb = _total_ram_mb()
    cpu_name = _cpu_model()
    threads = os.cpu_count() or 4

    intel_gpu = bool(re.search(r"Intel.*(Arc|Core Ultra|Graphics|UHD|Iris|Lunar Lake|Meteor Lake|Arrow Lake)", lspci, re.I))
    nvidia_gpu = bool(re.search(r"NVIDIA", lspci, re.I) or shutil.which("nvidia-smi"))
    amd_gpu = bool(re.search(r"(AMD/ATI|Radeon)", lspci, re.I) or Path("/dev/kfd").exists())
    npu_present = Path("/dev/accel/accel0").exists()
    dri_devices = sorted(str(p) for p in Path("/dev/dri").glob("renderD*")) if Path("/dev/dri").is_dir() else []

    vulkan_info = _run(["vulkaninfo", "--summary"], timeout=5.0)
    vulkan_ok = bool(vulkan_info and "GPU" in vulkan_info) or bool(dri_devices and Path("/usr/lib/libvulkan.so.1").exists())

    # Estimate unified/dedicated GPU memory budget in MB.
    gpu_budget_mb = int(ram_mb * 0.65)
    gpu_name = "Integrated / Unified GPU"
    for line in lspci.splitlines():
        if re.search(r"(VGA|Display|3D controller)", line, re.I):
            gpu_name = line.split(":", 2)[-1].strip()
            break
    if nvidia_gpu and shutil.which("nvidia-smi"):
        out = _run(["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv,noheader,nounits"])
        if out.strip():
            parts = [p.strip() for p in out.splitlines()[0].split(",")]
            if len(parts) == 2 and parts[1].isdigit():
                gpu_name = parts[0]
                gpu_budget_mb = int(parts[1])
    elif intel_gpu:
        # Lunar Lake / Intel Core Ultra shares ~55-75% of system RAM cleanly with Level-Zero / Vulkan.
        gpu_budget_mb = min(ram_mb - 3072, int(ram_mb * 0.72)) if ram_mb > 6144 else int(ram_mb * 0.6)

    sycl_pkgs = [
        "level-zero-loader",
        "intel-compute-runtime",
        "ggml-sycl",
        "llama-cpp",
    ]
    cuda_pkgs = ["cuda", "nvidia-utils", "ggml-cuda", "llama-cpp"]
    rocm_pkgs = ["rocm-hip-sdk", "hip-runtime-amd", "ggml-hip", "llama-cpp"]
    vulkan_pkgs = ["vulkan-icd-loader", "vulkan-intel" if intel_gpu else ("vulkan-radeon" if amd_gpu else "vulkan-mesa-layers")]

    backends = [
        {
            "id": "sycl",
            "label": "Intel oneAPI SYCL",
            "compatible": intel_gpu,
            "recommended": False,
            "reason": "Intel Core Ultra / Arc Level-Zero SYCL GPU offloading (for standard HF GGUFs; PQ2_0 uses Vulkan)" + (" + NPU detected" if npu_present else ""),
            "runtime_packages": sycl_pkgs,
            "missing_packages": [p for p in sycl_pkgs if not _pkg_installed(p)],
            "runtime_ready": all(_pkg_installed(p) for p in sycl_pkgs) or (
                (Path("/opt/intel/oneapi").is_dir())
                and (Path("/usr/lib/ggml/libggml-sycl.so").exists() or Path("/usr/lib/libggml-sycl.so").exists())
            ),
            "binary_path": _find_llama_bin("sycl"),
        },
        {
            "id": "vulkan",
            "label": "Vulkan GPU",
            "compatible": vulkan_ok,
            "recommended": vulkan_ok,
            "reason": "PrismML native PQ2_0 ternary Vulkan GPU acceleration",
            "runtime_packages": vulkan_pkgs,
            "missing_packages": [p for p in vulkan_pkgs if not _pkg_installed(p)],
            "runtime_ready": vulkan_ok,
            "binary_path": _find_llama_bin("vulkan"),
        },
        {
            "id": "cuda",
            "label": "NVIDIA CUDA",
            "compatible": nvidia_gpu,
            "recommended": nvidia_gpu,
            "reason": "NVIDIA CUDA GPU tensor core offloading",
            "runtime_packages": cuda_pkgs,
            "missing_packages": [p for p in cuda_pkgs if not _pkg_installed(p)],
            "runtime_ready": bool(shutil.which("nvidia-smi") and (Path("/opt/cuda").is_dir() or Path("/usr/lib/libggml-cuda.so").exists())),
            "binary_path": _find_llama_bin("cuda"),
        },
        {
            "id": "rocm",
            "label": "AMD ROCm (HIP)",
            "compatible": amd_gpu,
            "recommended": amd_gpu and not nvidia_gpu,
            "reason": "AMD Radeon HIP/ROCm GPU compute offloading",
            "runtime_packages": rocm_pkgs,
            "missing_packages": [p for p in rocm_pkgs if not _pkg_installed(p)],
            "runtime_ready": Path("/opt/rocm").is_dir() or Path("/usr/lib/libggml-hip.so").exists(),
            "binary_path": _find_llama_bin("rocm"),
        },
        {
            "id": "cpu",
            "label": "CPU Only (AVX2/VNNI)",
            "compatible": True,
            "recommended": False,
            "reason": f"{cpu_name} ({threads} threads)",
            "runtime_packages": [],
            "missing_packages": [],
            "runtime_ready": True,
            "binary_path": _find_llama_bin("cpu"),
        },
    ]

    for b in backends:
        b["supports_pq2"] = "llama-prism" in str(b.get("binary_path", ""))
        probe_err = _probe_llama_bin(str(b.get("binary_path", ""))) if (b["compatible"] and b["runtime_ready"] and b["binary_path"]) else ""
        b["probe_error"] = probe_err
        b["ready"] = bool(b["compatible"] and b["runtime_ready"] and b["binary_path"] and not probe_err)
        if b["ready"]:
            b["notes"] = "Ready"
        elif b["compatible"] and b["missing_packages"]:
            b["notes"] = "Install runtime packages"
        elif probe_err:
            b["notes"] = probe_err
        elif b["compatible"]:
            b["notes"] = "Compatible (uses PrismML PQ2 fallback if GGUF uses PQ2_0)"
        else:
            b["notes"] = "Hardware not present"

    return {
        "cpu": cpu_name,
        "threads": threads,
        "ram_mb": ram_mb,
        "gpu": gpu_name,
        "gpu_budget_mb": gpu_budget_mb,
        "npu": "/dev/accel/accel0" if npu_present else "",
        "intel_gpu": intel_gpu,
        "nvidia_gpu": nvidia_gpu,
        "amd_gpu": amd_gpu,
        "vulkan": vulkan_ok,
        "backends": backends,
        "vllm": vllm_status(),
    }


def _verified_cached_pkg_paths(pkgs: list[str]) -> list[str] | None:
    """Return verified local tarball paths when all *pkgs* (and deps) are cached in /var/cache/pacman/pkg
    with matching sync-DB SHA256s and at least one package lacks a local .sig file (so -S would hit 404)."""
    try:
        res = subprocess.run(
            ["pacman", "-Sp", "--print-format", "%r|%n|%v|%l", *pkgs],
            capture_output=True,
            text=True,
            stdin=subprocess.DEVNULL,
            timeout=15,
            check=False,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return None
        entries: list[tuple[str, str, str, Path]] = []
        missing_sig = False
        for line in res.stdout.splitlines():
            parts = line.strip().split("|", 3)
            if len(parts) != 4:
                return None
            repo, name, ver, url = parts
            if not url.startswith("file://"):
                return None
            pkg_path = Path(url.removeprefix("file://"))
            if not pkg_path.is_file():
                return None
            if not Path(str(pkg_path) + ".sig").is_file():
                missing_sig = True
            entries.append((repo, name, ver, pkg_path))
        if not entries or not missing_sig:
            return None

        # Verify every cached tarball against its signed local sync DB SHA256SUM before using pacman -U.
        sync_dir = Path("/var/lib/pacman/sync")
        db_hashes: dict[str, dict[str, str]] = {}
        for repo, name, ver, pkg_path in entries:
            if repo not in db_hashes:
                db_file = sync_dir / f"{repo}.db"
                if not db_file.is_file():
                    return None
                mapping: dict[str, str] = {}
                with tarfile.open(db_file, "r:*") as tf:
                    for member in tf.getmembers():
                        if member.name.endswith("/desc"):
                            f = tf.extractfile(member)
                            if not f:
                                continue
                            lines = f.read().decode("utf-8", errors="replace").splitlines()
                            for i, s in enumerate(lines):
                                if s.strip() == "%SHA256SUM%" and i + 1 < len(lines):
                                    mapping[member.name[:-5]] = lines[i + 1].strip()
                                    break
                db_hashes[repo] = mapping
            expected = db_hashes[repo].get(f"{name}-{ver}", "")
            if not expected:
                return None
            h = hashlib.sha256()
            with pkg_path.open("rb") as pf:
                for chunk in iter(lambda: pf.read(1 << 20), b""):
                    h.update(chunk)
            if h.hexdigest() != expected:
                return None
        return [str(p) for _, _, _, p in entries]
    except Exception:
        return None


def install_runtime(backend: str) -> dict[str, Any]:
    """Install required Arch runtime packages for *backend* using polkit pkexec."""
    info = detect_hardware()
    target = next((b for b in info["backends"] if b["id"] == backend), None)
    if not target:
        return {"ok": False, "error": f"Unknown backend: {backend}"}
    pkgs = target["missing_packages"] or target["runtime_packages"]
    if not pkgs:
        return {"ok": True, "backend": backend, "message": "Runtime already installed."}
    if not shutil.which("pkexec"):
        return {"ok": False, "error": "pkexec not available for privileged package installation."}
    if Path("/var/lib/pacman/db.lck").exists():
        return {
            "ok": False,
            "error": "Pacman database is currently locked (/var/lib/pacman/db.lck) by another installer or terminal. Finish or close it and try again.",
        }
    cached_paths = _verified_cached_pkg_paths(pkgs)
    if cached_paths:
        cmd = ["pkexec", "pacman", "-U", "--needed", "--noconfirm", *cached_paths]
    else:
        cmd = ["pkexec", "pacman", "-S", "--needed", "--noconfirm", *pkgs]
    try:
        res = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
            timeout=2400,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": "Package installation timed out after 40 minutes while downloading or extracting packages."}
    except Exception as exc:
        return {"ok": False, "error": f"Failed to launch package installer: {exc}"}
    if res.returncode != 0:
        err = (res.stderr or res.stdout or "").strip()
        low = err.lower()
        if "unable to lock database" in low or "db.lck" in low:
            err = "Pacman database is currently locked (/var/lib/pacman/db.lck). Wait for the other package operation to finish and try again."
        elif "maximum file size exceeded" in low or "failed retrieving file" in low:
            err = f"Mirror could not serve an outdated package/.sig file (run 'sudo pacman -Syu' in a terminal, then retry).\n{err}"
        return {"ok": False, "error": (err or "Package install canceled/failed")[:500]}

    # Wire clean sycl/cuda/rocm shim dir if system llama-server + libggml-* installed.
    if backend in ("sycl", "cuda", "rocm") and shutil.which("llama-server"):
        tool_dir = HERMES_HOME / ".tools" / f"prism-llama-{backend}"
        tool_dir.mkdir(parents=True, exist_ok=True)
        shim = tool_dir / "llama-server"
        lib_dir = "/opt/intel/oneapi/compiler/latest/lib:/opt/intel/oneapi/mkl/latest/lib:/opt/intel/oneapi/2026.0/lib" if backend == "sycl" else ""
        shim.write_text(
            "#!/usr/bin/env bash\n"
            + ("export ONEAPI_DEVICE_SELECTOR=\"${ONEAPI_DEVICE_SELECTOR:-level_zero:gpu}\"\n" if backend == "sycl" else "")
            + (f"export LD_LIBRARY_PATH=\"{lib_dir}${{LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}}\"\n" if lib_dir else "")
            + "exec /usr/bin/llama-server \"$@\"\n",
            encoding="utf-8",
        )
        shim.chmod(0o755)
    return {"ok": True, "backend": backend, "installed": pkgs, "hardware": detect_hardware()}


# --- Pure-Python GGUF Metadata Reader for Exact KV-Cache VRAM Estimation ---
_GGUF_SCALAR_SIZES = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}


def _read_gguf_str(f) -> str:
    raw_len = f.read(8)
    if len(raw_len) < 8:
        raise EOFError
    n = struct.unpack("<Q", raw_len)[0]
    if n > 1_000_000:
        raise ValueError("GGUF string too large")
    return f.read(n).decode("utf-8", errors="replace")


def _read_gguf_val(f, vtype: int):
    if vtype == 8:
        return _read_gguf_str(f)
    if vtype == 9:
        et = struct.unpack("<I", f.read(4))[0]
        cnt = struct.unpack("<Q", f.read(8))[0]
        for _ in range(cnt):
            _skip_gguf_val(f, et)
        return None
    if vtype in (4, 5):
        return struct.unpack("<I" if vtype == 4 else "<i", f.read(4))[0]
    if vtype in (10, 11):
        return struct.unpack("<Q" if vtype == 10 else "<q", f.read(8))[0]
    if vtype in _GGUF_SCALAR_SIZES:
        f.seek(_GGUF_SCALAR_SIZES[vtype], 1)
        return None
    raise ValueError(f"Unknown GGUF vtype {vtype}")


def _skip_gguf_val(f, vtype: int) -> None:
    if vtype == 8:
        n = struct.unpack("<Q", f.read(8))[0]
        f.seek(n, 1)
    elif vtype == 9:
        et = struct.unpack("<I", f.read(4))[0]
        cnt = struct.unpack("<Q", f.read(8))[0]
        if et in _GGUF_SCALAR_SIZES:
            f.seek(_GGUF_SCALAR_SIZES[et] * cnt, 1)
        else:
            for _ in range(cnt):
                _skip_gguf_val(f, et)
    elif vtype in _GGUF_SCALAR_SIZES:
        f.seek(_GGUF_SCALAR_SIZES[vtype], 1)
    else:
        raise ValueError(f"Unknown GGUF vtype {vtype}")


def read_gguf_dims(path: str | Path) -> dict[str, Any]:
    p = Path(path).expanduser()
    out: dict[str, Any] = {"size_mb": round(p.stat().st_size / (1024 * 1024), 1) if p.is_file() else 0}
    if not p.is_file():
        return out
    try:
        with p.open("rb") as f:
            if f.read(4) != b"GGUF":
                return out
            _ver = struct.unpack("<I", f.read(4))[0]
            _tensors = struct.unpack("<Q", f.read(8))[0]
            kv_cnt = struct.unpack("<Q", f.read(8))[0]
            wanted = (".block_count", ".attention.head_count_kv", ".attention.key_length", ".attention.value_length", ".embedding_length", "general.architecture", "general.name", "general.type", "adapter.type", "general.base_model.0.name", "prism.abliterate.base_gguf", "prism.abliterate.basis")
            for _ in range(min(kv_cnt, 128)):
                key = _read_gguf_str(f)
                vtype = struct.unpack("<I", f.read(4))[0]
                if any(key.endswith(w) or key == w for w in wanted):
                    val = _read_gguf_val(f, vtype)
                    if val is not None:
                        out[key] = val
                else:
                    _skip_gguf_val(f, vtype)
    except Exception:
        pass
    return out


def is_lora_gguf(path: str | Path) -> bool:
    """Detect LoRA GGUF adapters via GGUF metadata (general.type/adapter.type) or filename/folder."""
    if not path:
        return False
    p = Path(path).expanduser()
    low = p.name.lower()
    if p.parent.name.lower() == "lora" or any(tok in low for tok in ("-lora", "_lora", ".lora", "lora-", "lora_", "adapter")):
        return True
    dims = read_gguf_dims(p)
    gtype = str(dims.get("general.type") or "").strip().lower()
    atype = str(dims.get("adapter.type") or "").strip().lower()
    return gtype == "adapter" or atype == "lora"


def is_abliterated_lora(path: str | Path, dims: dict[str, Any] | None = None) -> bool:
    """Return True if a LoRA GGUF is an abliteration/uncensoring adapter."""
    if not path:
        return False
    low = Path(path).name.lower()
    if any(tok in low for tok in ("uncensored", "abliterat", "heretic", "dealign", "abl-")):
        return True
    info = dims if dims is not None else read_gguf_dims(path)
    return any(k.startswith("prism.abliterate.") for k in info)


def estimate_vram(model_path: str, ctx_size: int = 32768, mmproj_path: str = "", kv_dtype: str = "q8_0", use_mtp: bool = False, lora_path: str = "") -> dict[str, Any]:
    """Estimate exact VRAM/RAM required for model + mmproj + optional MTP draft + LoRA + KV cache at *ctx_size*."""
    p = Path(model_path).expanduser() if model_path else None
    dims = read_gguf_dims(p) if p and p.is_file() else {"size_mb": 0.0}
    model_mb = float(dims.get("size_mb") or 0.0)

    mm_mb = 0.0
    if mmproj_path and Path(mmproj_path).expanduser().is_file():
        mm_mb = Path(mmproj_path).expanduser().stat().st_size / (1024 * 1024)
    elif p and p.is_file():
        for sibling in p.parent.glob("*mmproj*.gguf"):
            mm_mb = sibling.stat().st_size / (1024 * 1024)
            break

    mtp_mb = 0.0
    if use_mtp and p and p.is_file():
        for sibling in sorted(list(p.parent.glob("*mtp*.gguf")) + list(p.parent.glob("*MTP*.gguf")) + list(p.parent.glob("*dflash*.gguf"))):
            mtp_mb = sibling.stat().st_size / (1024 * 1024)
            break

    lora_mb = 0.0
    if lora_path:
        for lp in str(lora_path).split(","):
            lp_clean = lp.strip()
            if lp_clean:
                lpf = Path(lp_clean).expanduser()
                if lpf.is_file():
                    lora_mb += lpf.stat().st_size / (1024 * 1024)

    # Extract GGUF transformer geometry; fall back cleanly to Ternary-Bonsai proportions.
    arch = str(dims.get("general.architecture") or "")
    layers = next((int(v) for k, v in dims.items() if k.endswith(".block_count")), 0)
    kv_heads = next((int(v) for k, v in dims.items() if k.endswith(".attention.head_count_kv")), 0)
    head_dim = next((int(v) for k, v in dims.items() if k.endswith(".attention.key_length")), 128)
    if not layers:
        # Rough parameter guess based on PQ2_0 / Q4 footprint
        if model_mb > 7000:
            layers, kv_heads, head_dim = 64, 8, 128
        elif model_mb > 2200:
            layers, kv_heads, head_dim = 36, 4, 128
        else:
            layers, kv_heads, head_dim = 36, 2, 128
    elif not kv_heads:
        kv_heads = 4

    kv_rates = {
        "f32": 4.0,
        "f16": 2.0,
        "bf16": 2.0,
        "auto": 2.0,
        "q8_0": 1.0625,
        "fp8": 1.0,
        "fp8_e4m3": 1.0,
        "turboquant_k8v4": 0.78,
        "q5_1": 0.75,
        "q5_0": 0.6875,
        "q4_1": 0.625,
        "q4_0": 0.5625,
        "iq4_nl": 0.5625,
    }
    kv_norm = str(kv_dtype or "q8_0").strip().lower()
    bytes_per_elem = kv_rates.get(kv_norm, 1.0625)
    # 2 tensors (K + V) * layers * kv_heads * head_dim * ctx_size * bytes_per_elem
    kv_bytes = 2 * layers * kv_heads * head_dim * max(1024, int(ctx_size)) * bytes_per_elem
    kv_mb = round(kv_bytes / (1024 * 1024), 1)
    overhead_mb = 380.0
    total_mb = round(model_mb + mm_mb + mtp_mb + lora_mb + kv_mb + overhead_mb, 1)

    hw = detect_hardware()
    budget_mb = float(hw.get("gpu_budget_mb") or 8192)
    return {
        "architecture": arch,
        "layers": layers,
        "kv_heads": kv_heads,
        "head_dim": head_dim,
        "ctx_size": int(ctx_size),
        "kv_dtype": kv_norm,
        "model_mb": round(model_mb, 1),
        "mmproj_mb": round(mm_mb, 1),
        "mtp_mb": round(mtp_mb, 1),
        "lora_mb": round(lora_mb, 1),
        "kv_mb": kv_mb,
        "overhead_mb": overhead_mb,
        "total_mb": total_mb,
        "gpu_budget_mb": round(budget_mb, 1),
        "fits_vram": total_mb <= budget_mb,
        "pct_used": round(min(999.0, 100.0 * total_mb / max(1.0, budget_mb)), 1),
    }


def main() -> int:
    args = os.sys.argv[1:]
    cmd = args[0] if args else "hardware"
    if cmd == "hardware":
        print(json.dumps(detect_hardware(), indent=2))
        return 0
    if cmd == "install-runtime":
        backend = args[1] if len(args) > 1 else "sycl"
        print(json.dumps(install_runtime(backend), indent=2))
        return 0
    if cmd == "vllm-status":
        print(json.dumps(vllm_status(), indent=2))
        return 0
    if cmd == "install-vllm":
        print(json.dumps(install_vllm_cpp(), indent=2))
        return 0
    if cmd == "omnivoice-status":
        print(json.dumps(omnivoice_status(deep_probe=("--probe" in args)), indent=2))
        return 0
    if cmd == "install-omnivoice":
        print(json.dumps(install_omnivoice(), indent=2))
        return 0
    if cmd == "zonos3-status":
        print(json.dumps(zonos3_status(deep_probe=("--probe" in args)), indent=2))
        return 0
    if cmd == "install-zonos3":
        print(json.dumps(install_zonos3(), indent=2))
        return 0
    if cmd == "vram":
        model = args[1] if len(args) > 1 else ""
        ctx = int(args[2]) if len(args) > 2 else 32768
        mm = args[3] if len(args) > 3 else ""
        kv = args[4] if len(args) > 4 else "q8_0"
        mtp = (args[5] in ("1", "true", "True")) if len(args) > 5 else False
        lora = args[6] if len(args) > 6 else ""
        print(json.dumps(estimate_vram(model, ctx, mm, kv, mtp, lora), indent=2))
        return 0
    print(json.dumps({"error": f"Unknown command: {cmd}"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
