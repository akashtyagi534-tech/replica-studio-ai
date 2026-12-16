"""Multi-AI Auto-Fallback Router supporting Gemini, DeepSeek, Anthropic, OpenAI, and Groq."""

from __future__ import annotations

import json
import os
import re
from typing import Any, Dict, List, Optional, Tuple

import httpx


DEFAULT_PROVIDER_ORDER = ["gemini", "deepseek", "anthropic", "openai", "groq"]


def resolve_keys(client_keys: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    """Merge client-provided API keys (Flutter Vault) with optional server env fallbacks."""
    keys = client_keys or {}
    return {
        "gemini": (keys.get("gemini") or os.environ.get("GEMINI_API_KEY") or "").strip(),
        "deepseek": (keys.get("deepseek") or os.environ.get("DEEPSEEK_API_KEY") or "").strip(),
        "anthropic": (keys.get("anthropic") or os.environ.get("ANTHROPIC_API_KEY") or "").strip(),
        "openai": (keys.get("openai") or os.environ.get("OPENAI_API_KEY") or "").strip(),
        "groq": (keys.get("groq") or os.environ.get("GROQ_API_KEY") or "").strip(),
    }


def active_providers(client_keys: Optional[Dict[str, str]] = None) -> List[str]:
    resolved = resolve_keys(client_keys)
    return [name for name in DEFAULT_PROVIDER_ORDER if resolved.get(name)]


def extract_json_payload(raw_text: str) -> Optional[Dict[str, Any]]:
    """Robustly extract a JSON object from LLM text (handles markdown code fences)."""
    if not raw_text:
        return None
    cleaned = raw_text.strip()
    # Try direct parse first
    try:
        parsed = json.loads(cleaned)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        pass

    # Strip ```json ... ``` blocks
    fence = re.search(r"```(?:json)?\s*(\{.*?\})\s*```", cleaned, re.S)
    if fence:
        try:
            parsed = json.loads(fence.group(1))
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            pass

    # Outermost braces fallback
    first = cleaned.find("{")
    last = cleaned.rfind("}")
    if first != -1 and last > first:
        try:
            parsed = json.loads(cleaned[first : last + 1])
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            pass
    return None


async def _call_gemini(
    client: httpx.AsyncClient, api_key: str, system_prompt: str, user_prompt: str
) -> Tuple[str, str]:
    models = ["gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-2.5-flash"]
    tried: set[str] = set()
    last_err = "unknown"

    async def _try_model(model: str) -> Optional[Tuple[str, str]]:
        nonlocal last_err
        url = (
            f"https://generativelanguage.googleapis.com/v1beta/models/"
            f"{model}:generateContent?key={api_key}"
        )
        payload = {
            "systemInstruction": {"parts": [{"text": system_prompt}]},
            "contents": [{"role": "user", "parts": [{"text": user_prompt}]}],
            "generationConfig": {
                "temperature": 0.35,
                "maxOutputTokens": 16384,
                "responseMimeType": "application/json",
            },
        }
        resp = await client.post(url, json=payload)
        if resp.status_code == 200:
            data = resp.json()
            candidates = data.get("candidates") or []
            if candidates:
                parts = (candidates[0].get("content") or {}).get("parts") or []
                text = "".join(p.get("text", "") for p in parts if not p.get("thought"))
                if text.strip():
                    return text, model
        last_err = f"{model} HTTP {resp.status_code}: {resp.text[:220]}"
        return None

    for model in models:
        tried.add(model)
        result = await _try_model(model)
        if result:
            return result

    # Auto-discover active models via /v1beta/models if static names return 404
    try:
        mresp = await client.get(f"https://generativelanguage.googleapis.com/v1beta/models?key={api_key}")
        if mresp.status_code == 200:
            discovered = []
            for item in (mresp.json().get("models") or []):
                name = str(item.get("name", "")).removeprefix("models/").strip()
                methods = item.get("supportedGenerationMethods") or []
                if name and "generateContent" in methods and "gemini" in name and "embedding" not in name and name not in tried:
                    discovered.append(name)
            discovered.sort(key=lambda m: (0 if "3.8" in m else (1 if "3.5" in m else (2 if "flash" in m else 3)), m))
            for model in discovered[:4]:
                tried.add(model)
                result = await _try_model(model)
                if result:
                    return result
    except Exception as exc:
        last_err = f"{last_err}; discovery: {exc}"

    raise RuntimeError(last_err)


async def _call_anthropic(
    client: httpx.AsyncClient, api_key: str, system_prompt: str, user_prompt: str
) -> Tuple[str, str]:
    models = ["claude-sonnet-4-20250514", "claude-3-5-sonnet-latest"]
    headers = {
        "x-api-key": api_key,
        "anthropic-version": "2023-06-01",
        "content-type": "application/json",
    }
    last_err = "unknown"
    for model in models:
        payload = {
            "model": model,
            "max_tokens": 8192,
            "temperature": 0.35,
            "system": system_prompt + "\nRespond ONLY with a valid JSON object.",
            "messages": [{"role": "user", "content": user_prompt}],
        }
        resp = await client.post("https://api.anthropic.com/v1/messages", headers=headers, json=payload)
        if resp.status_code == 200:
            data = resp.json()
            blocks = data.get("content") or []
            text = "".join(b.get("text", "") for b in blocks if b.get("type") == "text")
            if text.strip():
                return text, model
        last_err = f"{model} HTTP {resp.status_code}: {resp.text[:220]}"
    raise RuntimeError(last_err)


async def _call_openai_compatible(
    client: httpx.AsyncClient,
    endpoint: str,
    api_key: str,
    models: List[str],
    system_prompt: str,
    user_prompt: str,
) -> Tuple[str, str]:
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }
    last_err = "unknown"
    for model in models:
        for use_json_mode in (True, False):
            payload: Dict[str, Any] = {
                "model": model,
                "temperature": 0.35,
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": user_prompt},
                ],
            }
            if use_json_mode:
                payload["response_format"] = {"type": "json_object"}
            resp = await client.post(endpoint, headers=headers, json=payload)
            if resp.status_code == 200:
                data = resp.json()
                choices = data.get("choices") or []
                if choices:
                    text = ((choices[0].get("message") or {}).get("content") or "").strip()
                    if text:
                        return text, model
            last_err = f"{model} HTTP {resp.status_code}: {resp.text[:220]}"
            if resp.status_code != 400:
                break
    raise RuntimeError(last_err)


async def generate_with_fallback(
    system_prompt: str,
    user_prompt: str,
    client_keys: Optional[Dict[str, str]] = None,
    preferred_provider: Optional[str] = None,
) -> Dict[str, Any]:
    """Attempt configured AI providers in order, falling back cleanly on quota/network errors."""
    resolved = resolve_keys(client_keys)
    order = list(DEFAULT_PROVIDER_ORDER)
    if preferred_provider and preferred_provider in order:
        order.remove(preferred_provider)
        order.insert(0, preferred_provider)

    attempts: List[Dict[str, str]] = []
    async with httpx.AsyncClient(timeout=45.0) as client:
        for provider in order:
            key = resolved.get(provider, "")
            if not key:
                continue
            try:
                if provider == "gemini":
                    raw, model = await _call_gemini(client, key, system_prompt, user_prompt)
                elif provider == "deepseek":
                    raw, model = await _call_openai_compatible(
                        client,
                        "https://api.deepseek.com/chat/completions",
                        key,
                        ["deepseek-chat"],
                        system_prompt,
                        user_prompt,
                    )
                elif provider == "anthropic":
                    raw, model = await _call_anthropic(client, key, system_prompt, user_prompt)
                elif provider == "openai":
                    raw, model = await _call_openai_compatible(
                        client,
                        "https://api.openai.com/v1/chat/completions",
                        key,
                        ["gpt-4o-mini", "gpt-4o"],
                        system_prompt,
                        user_prompt,
                    )
                else:
                    raw, model = await _call_openai_compatible(
                        client,
                        "https://api.groq.com/openai/v1/chat/completions",
                        key,
                        ["llama-3.3-70b-versatile"],
                        system_prompt,
                        user_prompt,
                    )
                parsed = extract_json_payload(raw)
                if parsed is None:
                    raise ValueError("Provider returned non-JSON response")
                attempts.append({"provider": provider, "model": model, "status": "ok"})
                return {
                    "ok": True,
                    "provider": provider,
                    "model": model,
                    "payload": parsed,
                    "attempts": attempts,
                }
            except Exception as exc:
                attempts.append({"provider": provider, "status": "failed", "reason": str(exc)[:240]})

    return {
        "ok": False,
        "provider": "local_pro_engine",
        "model": "clean-room-synthesizer-v2",
        "payload": None,
        "attempts": attempts,
    }
