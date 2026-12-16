"""1-Click Google Sign-In & GitHub OAuth Helpers for ForgePilot AI."""

from __future__ import annotations

import base64
import hashlib
import hmac
import html
import json
import os
import secrets
import time
from typing import Any, Dict, Optional
from urllib.parse import urlencode

import httpx

from ai_router import active_providers


_OAUTH_STATE_SECRET = os.environ.get("OAUTH_STATE_SECRET", "ForgePilotOAuthStateSecret2026")
_ALLOWED_REDIRECT_PREFIXES = ("forgepilot://oauth/", "http://localhost", "http://127.0.0.1", "https://")


def get_auth_status() -> Dict[str, Any]:
    google_id = os.environ.get("GOOGLE_CLIENT_ID", "").strip()
    google_secret = os.environ.get("GOOGLE_CLIENT_SECRET", "").strip()
    gh_id = os.environ.get("GITHUB_CLIENT_ID", "").strip()
    gh_secret = os.environ.get("GITHUB_CLIENT_SECRET", "").strip()
    server_ai = active_providers()
    return {
        "google_oauth_ready": bool(google_id and google_secret),
        "google_client_id": google_id,
        "github_oauth_ready": bool(gh_id and gh_secret),
        "github_device_flow_ready": bool(gh_id),
        "github_client_id": gh_id,
        "server_ai_ready": len(server_ai) > 0,
        "active_server_providers": server_ai,
    }


def sanitize_redirect_target(raw_target: Optional[str], default_target: str) -> str:
    candidate = (raw_target or "").strip()
    if not candidate:
        return default_target
    if any(candidate.startswith(prefix) for prefix in _ALLOWED_REDIRECT_PREFIXES):
        return candidate
    return default_target


def make_oauth_state(redirect_target: str) -> str:
    payload = json.dumps(
        {
            "r": redirect_target,
            "n": secrets.token_urlsafe(8),
            "ts": int(time.time()),
        },
        separators=(",", ":"),
    ).encode("utf-8")
    b64 = base64.urlsafe_b64encode(payload).decode("ascii").rstrip("=")
    sig = hmac.new(_OAUTH_STATE_SECRET.encode("utf-8"), b64.encode("ascii"), hashlib.sha256).hexdigest()[:20]
    return f"{b64}.{sig}"


def parse_oauth_state(state: Optional[str], default_redirect: str) -> str:
    raw = (state or "").strip()
    if "." not in raw:
        return default_redirect
    b64, sig = raw.split(".", 1)
    expected = hmac.new(_OAUTH_STATE_SECRET.encode("utf-8"), b64.encode("ascii"), hashlib.sha256).hexdigest()[:20]
    if not hmac.compare_digest(sig, expected):
        return default_redirect
    try:
        padded = b64 + "=" * (-len(b64) % 4)
        obj = json.loads(base64.urlsafe_b64decode(padded).decode("utf-8"))
        return sanitize_redirect_target(obj.get("r"), default_redirect)
    except Exception:
        return default_redirect


def build_google_authorize_url(callback_url: str, redirect_target: str) -> str:
    client_id = os.environ.get("GOOGLE_CLIENT_ID", "").strip()
    if not client_id:
        raise ValueError("GOOGLE_CLIENT_ID is not configured on backend server.")
    state = make_oauth_state(sanitize_redirect_target(redirect_target, "forgepilot://oauth/google"))
    params = urlencode(
        {
            "client_id": client_id,
            "redirect_uri": callback_url,
            "response_type": "code",
            "scope": "openid email profile",
            "access_type": "offline",
            "prompt": "select_account",
            "state": state,
        }
    )
    return f"https://accounts.google.com/o/oauth2/v2/auth?{params}"


def build_github_authorize_url(callback_url: str, redirect_target: str) -> str:
    client_id = os.environ.get("GITHUB_CLIENT_ID", "").strip()
    if not client_id:
        raise ValueError("GITHUB_CLIENT_ID is not configured on backend server.")
    state = make_oauth_state(sanitize_redirect_target(redirect_target, "forgepilot://oauth/github"))
    params = urlencode(
        {
            "client_id": client_id,
            "redirect_uri": callback_url,
            "scope": "repo workflow read:user",
            "state": state,
        }
    )
    return f"https://github.com/login/oauth/authorize?{params}"


async def verify_google_id_token(id_token: str, db: Any) -> Dict[str, Any]:
    tok = (id_token or "").strip()
    if not tok:
        raise ValueError("Google ID token is required.")

    tok_hash = hashlib.sha256(tok.encode("utf-8")).hexdigest()
    cached = db.get_oauth_user_by_token_hash("google", tok_hash)
    if cached is not None:
        return cached

    async with httpx.AsyncClient(timeout=12.0) as client:
        resp = await client.get("https://oauth2.googleapis.com/tokeninfo", params={"id_token": tok})
    if resp.status_code != 200:
        raise ValueError("Invalid or expired Google ID token.")

    info = resp.json()
    expected_cid = os.environ.get("GOOGLE_CLIENT_ID", "").strip()
    aud = str(info.get("aud") or "")
    azp = str(info.get("azp") or "")
    if expected_cid and expected_cid not in (aud, azp):
        raise ValueError("Google ID token audience mismatch.")

    sub = str(info.get("sub") or info.get("email") or "").strip()
    email = str(info.get("email") or "").strip()
    name = str(info.get("name") or email.split("@")[0] or "Google User").strip()
    picture = str(info.get("picture") or "").strip()
    if not sub:
        raise ValueError("Google ID token missing subject.")

    return db.upsert_oauth_user(
        provider="google",
        subject=sub,
        email=email,
        name=name,
        avatar_url=picture,
        token_hash=tok_hash,
    )


async def exchange_google_code(code: str, callback_url: str, db: Any) -> Dict[str, Any]:
    client_id = os.environ.get("GOOGLE_CLIENT_ID", "").strip()
    client_secret = os.environ.get("GOOGLE_CLIENT_SECRET", "").strip()
    if not client_id or not client_secret:
        raise ValueError("GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET are required on backend.")

    async with httpx.AsyncClient(timeout=15.0) as client:
        token_resp = await client.post(
            "https://oauth2.googleapis.com/token",
            data={
                "code": code,
                "client_id": client_id,
                "client_secret": client_secret,
                "redirect_uri": callback_url,
                "grant_type": "authorization_code",
            },
        )
    if token_resp.status_code != 200:
        raise ValueError(f"Google OAuth exchange failed: {token_resp.text[:220]}")

    tok_json = token_resp.json()
    id_token = str(tok_json.get("id_token") or "").strip()
    if not id_token:
        raise ValueError("Google OAuth response did not include an id_token.")

    user = await verify_google_id_token(id_token, db)
    return {"id_token": id_token, "user": user}


async def exchange_github_code(code: str, callback_url: str, db: Any) -> Dict[str, Any]:
    client_id = os.environ.get("GITHUB_CLIENT_ID", "").strip()
    client_secret = os.environ.get("GITHUB_CLIENT_SECRET", "").strip()
    if not client_id or not client_secret:
        raise ValueError("GITHUB_CLIENT_ID and GITHUB_CLIENT_SECRET are required on backend.")

    async with httpx.AsyncClient(timeout=15.0) as client:
        tok_resp = await client.post(
            "https://github.com/login/oauth/access_token",
            headers={"Accept": "application/json"},
            data={
                "client_id": client_id,
                "client_secret": client_secret,
                "code": code,
                "redirect_uri": callback_url,
            },
        )
        if tok_resp.status_code != 200:
            raise ValueError(f"GitHub token exchange failed: {tok_resp.text[:220]}")
        tok_data = tok_resp.json()
        access_token = str(tok_data.get("access_token") or "").strip()
        if not access_token:
            err = tok_data.get("error_description") or tok_data.get("error") or "Missing access_token"
            raise ValueError(f"GitHub OAuth failed: {err}")

        user_resp = await client.get(
            "https://api.github.com/user",
            headers={
                "Authorization": f"Bearer {access_token}",
                "Accept": "application/vnd.github+json",
                "User-Agent": "ForgePilotAI/5.3",
            },
        )
        user_json = user_resp.json() if user_resp.status_code == 200 else {}

    login = str(user_json.get("login") or "").strip()
    name = str(user_json.get("name") or login).strip()
    avatar = str(user_json.get("avatar_url") or "").strip()
    sub = str(user_json.get("id") or login or "gh_user").strip()
    tok_hash = hashlib.sha256(access_token.encode("utf-8")).hexdigest()
    db.upsert_oauth_user(
        provider="github",
        subject=sub,
        email=str(user_json.get("email") or ""),
        name=name,
        avatar_url=avatar,
        github_login=login,
        token_hash=tok_hash,
    )
    return {
        "access_token": access_token,
        "login": login,
        "name": name,
        "avatar_url": avatar,
        "scope": str(tok_data.get("scope") or "repo,workflow"),
    }


async def start_github_device_flow(client_id: Optional[str] = None) -> Dict[str, Any]:
    cid = (client_id or os.environ.get("GITHUB_CLIENT_ID") or "").strip()
    if not cid:
        raise ValueError("GITHUB_CLIENT_ID is required for GitHub Device Flow.")
    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            "https://github.com/login/device/code",
            headers={"Accept": "application/json"},
            data={"client_id": cid, "scope": "repo workflow read:user"},
        )
    if resp.status_code != 200:
        raise ValueError(f"GitHub Device Flow start failed: {resp.text[:220]}")
    return resp.json()


async def poll_github_device_flow(
    device_code: str, db: Any, client_id: Optional[str] = None
) -> Dict[str, Any]:
    cid = (client_id or os.environ.get("GITHUB_CLIENT_ID") or "").strip()
    if not cid:
        raise ValueError("GITHUB_CLIENT_ID is required for GitHub Device Flow.")
    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            "https://github.com/login/oauth/access_token",
            headers={"Accept": "application/json"},
            data={
                "client_id": cid,
                "device_code": device_code,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            },
        )
        data = resp.json() if resp.status_code == 200 else {}
        if "access_token" not in data:
            return {
                "ok": True,
                "status": str(data.get("error") or "authorization_pending"),
                "error_description": str(data.get("error_description") or ""),
            }

        access_token = str(data["access_token"]).strip()
        user_resp = await client.get(
            "https://api.github.com/user",
            headers={
                "Authorization": f"Bearer {access_token}",
                "Accept": "application/vnd.github+json",
                "User-Agent": "ForgePilotAI/5.3",
            },
        )
        user_json = user_resp.json() if user_resp.status_code == 200 else {}

    login = str(user_json.get("login") or "").strip()
    name = str(user_json.get("name") or login).strip()
    avatar = str(user_json.get("avatar_url") or "").strip()
    sub = str(user_json.get("id") or login or "gh_device").strip()
    db.upsert_oauth_user(
        provider="github",
        subject=sub,
        name=name,
        avatar_url=avatar,
        github_login=login,
        token_hash=hashlib.sha256(access_token.encode("utf-8")).hexdigest(),
    )
    return {
        "ok": True,
        "status": "authorized",
        "access_token": access_token,
        "login": login,
        "name": name,
        "avatar_url": avatar,
    }


def render_oauth_callback_page(
    redirect_url: str, title: str, message: str, success: bool = True
) -> str:
    safe_title = html.escape(title)
    safe_msg = html.escape(message)
    safe_href = html.escape(redirect_url, quote=True)
    js_url = json.dumps(redirect_url)
    accent = "#10B981" if success else "#F87171"
    return f"""<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>{safe_title}</title>
  <style>
    body {{
      margin: 0; background: #0F172A; color: #F8FAFC;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      display: flex; align-items: center; justify-content: center; min-height: 100vh; padding: 24px;
    }}
    .card {{
      max-width: 420px; width: 100%; background: #1E293B; border: 1px solid #334155;
      border-radius: 18px; padding: 24px; text-align: center;
    }}
    .pill {{
      display: inline-block; padding: 5px 12px; border-radius: 999px; font-size: 12px; font-weight: 700;
      background: rgba(16,185,129,0.14); color: {accent}; border: 1px solid {accent}; margin-bottom: 14px;
    }}
    a.btn {{
      display: inline-block; margin-top: 18px; padding: 12px 22px; border-radius: 12px;
      background: #2563EB; color: #FFFFFF; font-weight: 700; text-decoration: none;
    }}
    p {{ color: #94A3B8; font-size: 14px; line-height: 1.5; }}
  </style>
</head>
<body>
  <div class="card">
    <div class="pill">ForgePilot AI OAuth</div>
    <h2>{safe_title}</h2>
    <p>{safe_msg}</p>
    <a class="btn" href="{safe_href}">Return to ForgePilot AI</a>
  </div>
  <script>
    setTimeout(function () {{ window.location.replace({js_url}); }}, 250);
  </script>
</body>
</html>"""
