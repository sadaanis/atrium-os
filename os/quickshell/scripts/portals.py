"""Nous Portal and Kilo AI sign-in plus free-model discovery for the AnidOS assistant.

Driven by `hermes_ctl.py portal <sub> ...`; every sub-command prints one JSON object.

  nous-status | nous-free | nous-login | nous-login-status | nous-login-cancel
  nous-logout | nous-models | nous-use <model>
  kilo-status | kilo-login | kilo-login-status | kilo-login-cancel | kilo-logout
  kilo-models [--refresh] | kilo-use <model>

Sign-in runs as a detached child (`nous-login-run` / `kilo-login-run`) that writes its progress
to ~/.hermes/state/<portal>-login.json, which the UI polls, so the window can close mid sign-in.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from types import SimpleNamespace
from typing import Any

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
STATE_DIR = HERMES_HOME / "state"
CACHE_DIR = HERMES_HOME / "cache"
CTL_SCRIPT = Path(__file__).with_name("hermes_ctl.py")

KILO_API = "https://api.kilo.ai"
KILO_GATEWAY = f"{KILO_API}/api/gateway/v1"
KILO_ENV_KEY = "KILO_API_KEY"
KILO_MODELS_TTL = 6 * 3600
KILO_FALLBACK_MODELS = [
    {"id": "kilo-auto/free", "name": "Kilo Auto (free)", "context": 256000, "vision": False, "tools": True},
    {"id": "nvidia/nemotron-3.5-super-vl:free", "name": "Nemotron 3.5 Super VL", "context": 1000000, "vision": True, "tools": True},
]

# Filled in by hermes_ctl before dispatch: load_config, save_config, read_dotenv, write_dotenv,
# daemon_alive, daemon_rpc, llm_ctl.
CTX = SimpleNamespace()


# ── helpers ─────────────────────────────────────────────────────────────────


def _http_json(url: str, *, method: str = "GET", body: Any = None, headers: dict[str, str] | None = None,
               timeout: float = 10.0) -> tuple[int, Any]:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(
        url, data=data, method=method,
        headers={"Content-Type": "application/json", "User-Agent": "AnidOS-Assistant/1.0", **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", "replace")
            return resp.status, (json.loads(raw) if raw.strip() else {})
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", "replace")
        try:
            return exc.code, json.loads(raw)
        except ValueError:
            return exc.code, {"error": raw[:200]}


def _write_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data), encoding="utf-8")
    os.replace(tmp, path)


def _read_json(path: Path) -> dict[str, Any]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _open_browser(url: str) -> None:
    try:
        subprocess.Popen(["xdg-open", url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass


def _spawn_detached(sub: str) -> None:
    subprocess.Popen(
        [sys.executable, str(CTL_SCRIPT), "portal", sub],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        start_new_session=True)


def _login_paths(portal: str) -> tuple[Path, Path]:
    return STATE_DIR / f"{portal}-login.json", STATE_DIR / f"{portal}-login.cancel"


def _login_start(portal: str, run_sub: str) -> dict[str, Any]:
    state_f, cancel_f = _login_paths(portal)
    live = _read_json(state_f)
    if live.get("phase") in ("starting", "code", "waiting") and time.time() < float(live.get("expires_at") or 0):
        return {"ok": True, **live}
    cancel_f.unlink(missing_ok=True)
    _write_json(state_f, {"phase": "starting", "expires_at": time.time() + 30, "updated": time.time()})
    _spawn_detached(run_sub)
    return {"ok": True, "phase": "starting"}


def _login_status(portal: str) -> dict[str, Any]:
    data = _read_json(_login_paths(portal)[0])
    if data.get("phase") in ("starting", "code", "waiting") and time.time() > float(data.get("expires_at") or 0) + 15:
        data = {"phase": "failed", "error": "Sign-in timed out."}
    return {"ok": True, **(data or {"phase": "idle"})}


def _login_cancel(portal: str) -> dict[str, Any]:
    state_f, cancel_f = _login_paths(portal)
    cancel_f.parent.mkdir(parents=True, exist_ok=True)
    cancel_f.write_text("1", encoding="utf-8")
    _write_json(state_f, {"phase": "cancelled", "updated": time.time()})
    return {"ok": True, "phase": "cancelled"}


def _set_llm(provider: str, model: str, *, base_url: str | None, api_key: str | None) -> None:
    """Point the assistant at a cloud provider and stop the local server (frees its RAM/VRAM)."""
    cfg = CTX.load_config()
    m = cfg.setdefault("model", {})
    # Preserve any existing inline Kilo gateway key into .env before switching providers.
    old_key = str(m.get("api_key") or "").strip()
    if old_key and old_key != "local" and "kilo.ai" in str(m.get("base_url") or "").lower():
        if not str(CTX.read_dotenv().get(KILO_ENV_KEY) or "").strip():
            CTX.write_dotenv({KILO_ENV_KEY: old_key})
    m["provider"] = provider
    m["default"] = model
    m.pop("context_length", None)
    m.pop("supports_vision", None)
    if base_url:
        m["base_url"] = base_url
    else:
        m.pop("base_url", None)
    if api_key:
        m["api_key"] = api_key
    elif api_key is not None:
        m.pop("api_key", None)
    CTX.save_config(cfg)
    if Path(CTX.llm_ctl).is_file():
        subprocess.run([str(CTX.llm_ctl), "stop"], capture_output=True, text=True, check=False)
    if CTX.daemon_alive():
        CTX.daemon_rpc({"cmd": "reload_env"}, timeout=2.0)


def _active_provider() -> tuple[str, str]:
    m = CTX.load_config().get("model") or {}
    return str(m.get("provider") or ""), str(m.get("base_url") or "")


# ── Nous Portal ─────────────────────────────────────────────────────────────


def _nous_summary() -> dict[str, Any]:
    from hermes_cli import anon_auth
    from hermes_cli.auth_constants import _decode_jwt_claims

    state = anon_auth.current_nous_state()
    guest = anon_auth.is_guest_state(state)
    free = bool(state) and anon_auth.free_inference_active(state)
    account = bool(state) and not guest
    email = str(_decode_jwt_claims((state or {}).get("access_token")).get("email") or "") if account else ""
    provider, _ = _active_provider()
    return {
        "signed_in": account or free,
        "tier": "account" if account else ("free" if free else "none"),
        "email": email,
        "has_unclaimed_guest": guest and not free,
        "active": provider == "nous",
        "login": _login_status("nous"),
    }


def nous_status() -> dict[str, Any]:
    try:
        return {"ok": True, **_nous_summary()}
    except Exception as exc:  # status must never take the UI down
        return {"ok": False, "error": str(exc), "signed_in": False, "tier": "none", "active": False}


def nous_free() -> dict[str, Any]:
    """Provision the zero-login Nous free tier (nous/welcome) and make it the active model."""
    from hermes_cli import anon_auth
    from hermes_cli.auth_constants import AuthError

    try:
        state = anon_auth.current_nous_state()
        if anon_auth.is_guest_state(state) and not anon_auth.free_inference_active(state):
            # A connectors-only guest carries no inference; replace it with a claimed free tier.
            anon_auth.clear_dead_guest("reclaim_for_free_tier", dead_token=state.get("anon_token"))
        state = anon_auth.ensure_portal_identity(explicit=True, force=True, welcome_claim=True)
        if state is None or not anon_auth.free_inference_active(state):
            if state is not None and not anon_auth.is_guest_state(state):
                return nous_use("")
            return {"ok": False, "error": "The Nous free tier isn't available right now. Sign in with a Nous account instead."}
    except AuthError as exc:
        return {"ok": False, "error": anon_auth.anon_failure_copy(str(exc.code or ""), retry_after=exc.retry_after),
                "code": str(exc.code or "")}
    except Exception as exc:
        return {"ok": False, "error": f"Couldn't reach Nous: {exc}"}
    _set_llm("nous", anon_auth.GUEST_MODEL, base_url=None, api_key="")
    return {"ok": True, **_nous_summary(), "model": anon_auth.GUEST_MODEL}


def nous_login_run() -> None:
    """Detached child: run the Nous device-code sign-in, mirroring each state into the login file."""
    state_f, cancel_f = _login_paths("nous")
    from hermes_cli.anon_sign_in import (
        AlreadySignedIn, Cancelled, Code, Completed, Failed, TimedOut, Waiting, run_sign_in)

    def cancelled() -> bool:
        return cancel_f.exists()

    try:
        for step in run_sign_in(cancelled=cancelled, replace_account=True):
            if isinstance(step, Code):
                _write_json(state_f, {"phase": "code", "link": step.link, "code": step.code,
                                      "expires_at": time.time() + step.expires_in, "updated": time.time()})
                _open_browser(step.link)
            elif isinstance(step, Waiting):
                cur = _read_json(state_f)
                cur.update(phase="waiting", updated=time.time())
                _write_json(state_f, cur)
            elif isinstance(step, Completed):
                model = step.model or ""
                if model:
                    _set_llm("nous", model, base_url=None, api_key="")
                _write_json(state_f, {"phase": "done", "email": step.email, "model": model, "updated": time.time()})
            elif isinstance(step, AlreadySignedIn):
                _write_json(state_f, {"phase": "done", "email": "", "updated": time.time()})
            elif isinstance(step, Cancelled):
                _write_json(state_f, {"phase": "cancelled", "updated": time.time()})
            elif isinstance(step, TimedOut):
                _write_json(state_f, {"phase": "failed", "error": step.copy, "updated": time.time()})
            elif isinstance(step, Failed):
                _write_json(state_f, {"phase": "failed", "error": step.copy, "updated": time.time()})
    except Exception as exc:
        _write_json(state_f, {"phase": "failed", "error": str(exc), "updated": time.time()})
    finally:
        cancel_f.unlink(missing_ok=True)


def _format_nous_price(entry: Any) -> str:
    if not isinstance(entry, dict):
        return ""
    if entry.get("billing_mode") == "subscription":
        return "SUB"
    try:
        p = float(entry.get("prompt", "")) * 1_000_000
        c = float(entry.get("completion", "")) * 1_000_000
        if p == 0 and c == 0:
            return "FREE"
        return f"${p:.2g}/${c:.2g}"
    except (TypeError, ValueError):
        return ""


def nous_models(free_only: bool = False) -> dict[str, Any]:
    from hermes_cli import anon_auth
    from hermes_cli.auth_nous import fetch_nous_models, resolve_nous_runtime_credentials

    summary = nous_status()
    if not summary.get("signed_in"):
        return {"ok": False, "error": "Not signed in to Nous Portal.", "models": []}
    if summary.get("tier") == "free":
        return {
            "ok": True,
            "tier": "free",
            "free_count": 1,
            "total_count": 1,
            "models": [{"id": anon_auth.GUEST_MODEL, "name": "Nous Welcome (free)", "free": True, "price_label": "FREE"}],
        }
    try:
        creds = resolve_nous_runtime_credentials()
        ids = fetch_nous_models(inference_base_url=str(creds.get("base_url") or ""), api_key=str(creds.get("api_key") or ""))
    except Exception as exc:
        return {"ok": False, "error": f"Couldn't list Nous models: {exc}", "models": []}

    pricing: dict[str, dict[str, Any]] = {}
    rec_free_ids: set[str] = set()
    try:
        from hermes_cli.models import _is_model_free, fetch_nous_recommended_models
        from hermes_cli.models_pricing import get_pricing_for_provider

        pricing = get_pricing_for_provider("nous") or {}
        rec = fetch_nous_recommended_models(str(creds.get("portal_base_url") or ""))
        for entry in (rec.get("freeRecommendedModels") or []) if isinstance(rec, dict) else []:
            if isinstance(entry, dict) and entry.get("modelName"):
                rec_free_ids.add(str(entry["modelName"]))
    except Exception:
        def _is_model_free(_mid, _pr):  # type: ignore[misc]
            return False

    seen: set[str] = set()
    all_ids: list[str] = []
    for mid in list(ids) + sorted(rec_free_ids):
        s = str(mid or "").strip()
        if s and s not in seen:
            seen.add(s)
            all_ids.append(s)

    rows: list[dict[str, Any]] = []
    for mid in all_ids:
        is_free = (
            mid == anon_auth.GUEST_MODEL
            or mid.endswith(":free")
            or mid in rec_free_ids
            or _is_model_free(mid, pricing)
        )
        rows.append({
            "id": mid,
            "name": mid,
            "free": bool(is_free),
            "price_label": "FREE" if is_free else _format_nous_price(pricing.get(mid)),
        })

    # Surface free models first when browsing mixed lists
    rows.sort(key=lambda r: (not r["free"],))
    free_count = sum(1 for r in rows if r["free"])
    out_rows = [r for r in rows if r["free"]] if free_only else rows
    return {
        "ok": True,
        "tier": "account",
        "free_count": free_count,
        "total_count": len(rows),
        "models": out_rows,
    }


def nous_use(model: str) -> dict[str, Any]:
    from hermes_cli import anon_auth

    summary = nous_status()
    if not summary.get("signed_in"):
        return {"ok": False, "error": "Sign in to Nous Portal first."}
    chosen = model.strip() or (anon_auth.GUEST_MODEL if summary.get("tier") == "free" else "")
    if not chosen:
        listed = nous_models().get("models") or []
        chosen = str(listed[0]["id"]) if listed else ""
    if not chosen:
        return {"ok": False, "error": "No Nous model available."}
    _set_llm("nous", chosen, base_url=None, api_key="")
    return {"ok": True, **_nous_summary(), "model": chosen}


def nous_logout() -> dict[str, Any]:
    from hermes_cli.auth import clear_provider_auth

    cleared = clear_provider_auth("nous")
    provider, _ = _active_provider()
    if provider == "nous":
        cfg = CTX.load_config()
        m = cfg.setdefault("model", {})
        m["provider"] = "custom"
        m["base_url"] = "http://127.0.0.1:8089/v1"
        m["api_key"] = "local"
        CTX.save_config(cfg)
        if CTX.daemon_alive():
            CTX.daemon_rpc({"cmd": "reload_env"}, timeout=2.0)
    return {"ok": True, "cleared": bool(cleared), **_nous_summary()}


# ── Kilo AI ─────────────────────────────────────────────────────────────────


def _kilo_token() -> str:
    env = CTX.read_dotenv()
    token = str(env.get(KILO_ENV_KEY) or os.environ.get(KILO_ENV_KEY) or "").strip()
    if token:
        return token
    m = CTX.load_config().get("model") or {}
    if "kilo.ai" in str(m.get("base_url") or "").lower():
        return str(m.get("api_key") or "").strip()
    return ""


def _kilo_model_row(m: dict[str, Any]) -> dict[str, Any]:
    arch = m.get("architecture") or {}
    return {
        "id": str(m.get("id") or ""),
        "name": str(m.get("name") or m.get("id") or ""),
        "context": int(m.get("context_length") or 0),
        "vision": "image" in (arch.get("input_modalities") or []),
        "tools": "tools" in (m.get("supported_parameters") or []),
    }


def _kilo_is_free_text_model(m: dict[str, Any]) -> bool:
    mid = str(m.get("id") or "")
    if not mid or "lyria" in mid:
        return False
    out = (m.get("architecture") or {}).get("output_modalities")
    if out and "text" not in out:
        return False
    if mid.endswith(":free") or mid == "kilo-auto/free":
        return True
    pricing = m.get("pricing") or {}
    try:
        return float(pricing.get("prompt", 1)) == 0 and float(pricing.get("completion", 1)) == 0
    except (TypeError, ValueError):
        return False


def kilo_models(refresh: bool = False) -> dict[str, Any]:
    cache_f = CACHE_DIR / "kilo-free-models.json"
    cached = _read_json(cache_f)
    fresh = cached.get("models") and (time.time() - float(cached.get("ts") or 0)) < KILO_MODELS_TTL
    if fresh and not refresh:
        return {"ok": True, "source": "cache", "models": cached["models"]}
    try:
        status, body = _http_json(f"{KILO_GATEWAY}/models", timeout=10)
        if status != 200 or not isinstance(body.get("data"), list):
            raise RuntimeError(f"HTTP {status}")
        rows = [_kilo_model_row(m) for m in body["data"] if _kilo_is_free_text_model(m)]
        rows.sort(key=lambda r: (r["id"] != "kilo-auto/free", not r["vision"], -r["context"]))
        _write_json(cache_f, {"ts": time.time(), "models": rows})
        return {"ok": True, "source": "live", "models": rows}
    except Exception as exc:
        if cached.get("models"):
            return {"ok": True, "source": "stale-cache", "models": cached["models"], "warning": str(exc)}
        return {"ok": True, "source": "builtin", "models": KILO_FALLBACK_MODELS, "warning": str(exc)}


def kilo_status() -> dict[str, Any]:
    token = _kilo_token()
    provider, base = _active_provider()
    return {
        "ok": True,
        "signed_in": bool(token),
        "active": provider == "custom" and "kilo.ai" in base,
        "model": str((CTX.load_config().get("model") or {}).get("default") or "") if "kilo.ai" in base else "",
        "login": _login_status("kilo"),
    }


def kilo_use(model: str) -> dict[str, Any]:
    chosen = model.strip() or "kilo-auto/free"
    cfg_model = CTX.load_config().get("model") or {}
    # Keep a Kilo key the user already has in config when none is stored in .env.
    key = _kilo_token() or (str(cfg_model.get("api_key") or "") if "kilo.ai" in str(cfg_model.get("base_url") or "") else "")
    _set_llm("custom", chosen, base_url=KILO_GATEWAY, api_key=key)
    return {"ok": True, **kilo_status(), "model": chosen}


def kilo_login_run() -> None:
    state_f, cancel_f = _login_paths("kilo")
    try:
        status, dev = _http_json(f"{KILO_API}/api/device-auth/codes", method="POST", body={}, timeout=10)
        if status != 200 or not dev.get("code"):
            _write_json(state_f, {"phase": "failed", "error": f"Kilo sign-in unavailable (HTTP {status}).", "updated": time.time()})
            return
        link = str(dev.get("verificationUrl") or "")
        expires_at = time.time() + int(dev.get("expiresIn") or 600)
        _write_json(state_f, {"phase": "code", "link": link, "code": str(dev.get("user_code") or ""),
                              "expires_at": expires_at, "updated": time.time()})
        _open_browser(link)
        poll_url = f"{KILO_API}/api/device-auth/codes/{dev['code']}"
        while time.time() < expires_at:
            if cancel_f.exists():
                _write_json(state_f, {"phase": "cancelled", "updated": time.time()})
                return
            time.sleep(2.5)
            code, data = _http_json(poll_url, timeout=10)
            if code == 202:
                continue
            if code == 200:
                token = str(data.get("token") or data.get("access_token") or data.get("apiKey") or "").strip()
                if not token:
                    _write_json(state_f, {"phase": "failed", "error": "Kilo approved the sign-in but returned no token.", "updated": time.time()})
                    return
                CTX.write_dotenv({KILO_ENV_KEY: token})
                provider, base = _active_provider()
                if provider == "custom" and "kilo.ai" in base:
                    cfg = CTX.load_config()
                    cfg.setdefault("model", {})["api_key"] = token
                    CTX.save_config(cfg)
                if CTX.daemon_alive():
                    CTX.daemon_rpc({"cmd": "reload_env"}, timeout=2.0)
                _write_json(state_f, {"phase": "done", "email": str(data.get("userEmail") or data.get("email") or ""),
                                      "updated": time.time()})
                return
            if code in (403, 410):
                msg = "Sign-in was denied." if code == 403 else "That sign-in link has expired."
                _write_json(state_f, {"phase": "failed", "error": msg, "updated": time.time()})
                return
        _write_json(state_f, {"phase": "failed", "error": "That sign-in link has expired.", "updated": time.time()})
    except Exception as exc:
        _write_json(state_f, {"phase": "failed", "error": str(exc), "updated": time.time()})
    finally:
        cancel_f.unlink(missing_ok=True)


def kilo_logout() -> dict[str, Any]:
    CTX.write_dotenv({KILO_ENV_KEY: ""})
    os.environ.pop(KILO_ENV_KEY, None)
    provider, base = _active_provider()
    if provider == "custom" and "kilo.ai" in base.lower():
        cfg = CTX.load_config()
        m = cfg.setdefault("model", {})
        m["provider"] = "custom"
        m["base_url"] = "http://127.0.0.1:8089/v1"
        m["api_key"] = "local"
        CTX.save_config(cfg)
    if CTX.daemon_alive():
        CTX.daemon_rpc({"cmd": "reload_env"}, timeout=2.0)
    return {"ok": True, **kilo_status()}


# ── dispatch ────────────────────────────────────────────────────────────────


def dispatch(args: list[str]) -> dict[str, Any] | None:
    sub = args[0] if args else "status"
    rest = args[1:]
    table = {
        "nous-status": nous_status,
        "nous-free": nous_free,
        "nous-login": lambda: _login_start("nous", "nous-login-run"),
        "nous-login-status": lambda: _login_status("nous"),
        "nous-login-cancel": lambda: _login_cancel("nous"),
        "nous-logout": nous_logout,
        "nous-models": lambda: nous_models("--free-only" in rest),
        "nous-use": lambda: nous_use(rest[0] if rest else ""),
        "kilo-status": kilo_status,
        "kilo-login": lambda: _login_start("kilo", "kilo-login-run"),
        "kilo-login-status": lambda: _login_status("kilo"),
        "kilo-login-cancel": lambda: _login_cancel("kilo"),
        "kilo-logout": kilo_logout,
        "kilo-models": lambda: kilo_models("--refresh" in rest),
        "kilo-use": lambda: kilo_use(rest[0] if rest else ""),
    }
    if sub == "nous-login-run":
        nous_login_run()
        return None
    if sub == "kilo-login-run":
        kilo_login_run()
        return None
    fn = table.get(sub)
    if fn is None:
        return {"ok": False, "error": f"Unknown portal command: {sub}"}
    return fn()
