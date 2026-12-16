"""ForgePilot AI — FastAPI Backend Engine."""

from __future__ import annotations

import io
import os
import re
import uuid
import zipfile
from typing import Any, Dict, List, Optional, Union
from urllib.parse import urlencode

from fastapi import FastAPI, Header, HTTPException, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, RedirectResponse, StreamingResponse
from pydantic import BaseModel, Field

from ai_router import active_providers, generate_with_fallback
from auth_oauth import (
    build_github_authorize_url,
    build_google_authorize_url,
    exchange_github_code,
    exchange_google_code,
    get_auth_status,
    parse_oauth_state,
    poll_github_device_flow,
    render_oauth_callback_page,
    sanitize_redirect_target,
    start_github_device_flow,
    verify_google_id_token,
)
from database import StudioDatabase
from github_pusher import push_project_to_github, sanitize_repo_name
from pro_tools import run_project_audits
from skills_engine import (
    HAS_BS4,
    OTA_MANIFEST_VERSION,
    STAGES_MANIFEST,
    execute_stage,
    extract_target_recon,
    get_ota_skills_manifest,
    run_agent_followup,
)


app = FastAPI(
    title="ForgePilot AI Engine",
    version=OTA_MANIFEST_VERSION,
    description="11-Stage Autonomous Clean-Room Software Factory (FastAPI + SQLite + GitHub REST v3)",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

db = StudioDatabase()


def _auto_repo_name(target_url: str, app_idea: str, explicit_repo: str = "") -> str:
    if explicit_repo and explicit_repo.strip():
        return sanitize_repo_name(explicit_repo)
    raw = app_idea.strip() or target_url.strip() or "replica-pro-app"
    raw = re.sub(r"^https?://(www\.)?", "", raw, flags=re.I)
    raw = raw.split("/")[0] if target_url.strip() and not app_idea.strip() else raw
    words = re.findall(r"[a-zA-Z0-9]+", raw)[:4]
    return sanitize_repo_name("-".join(words).lower() or "replica-pro-app")


class FileItem(BaseModel):
    path: str
    content: str = ""
    language: Optional[str] = None


class ReconRequest(BaseModel):
    target_url: str = ""
    app_idea: str = ""
    project_id: Optional[str] = None
    repo_name: str = ""
    platform: str = "web_fullstack"
    scope: str = "core_loop"


class RunStageRequest(BaseModel):
    project_id: Optional[str] = None
    stage: Union[int, str] = 1
    target_url: str = ""
    app_idea: str = ""
    repo_name: str = ""
    platform: str = "web_fullstack"
    ai_keys: Dict[str, str] = Field(default_factory=dict)
    preferred_provider: Optional[str] = None
    files: Optional[List[FileItem]] = None


class RunPipelineRequest(BaseModel):
    project_id: Optional[str] = None
    target_url: str = ""
    app_idea: str = ""
    repo_name: str = ""
    platform: str = "web_fullstack"
    scope: str = "core_loop"
    ai_keys: Dict[str, str] = Field(default_factory=dict)
    preferred_provider: Optional[str] = None
    start_stage: int = 1
    end_stage: int = 11


class GithubPushRequest(BaseModel):
    github_token: str = ""
    repo_name: str
    owner: Optional[str] = "akashtyagi534-tech"
    private: bool = False
    description: str = "Built autonomously with ForgePilot AI"
    commit_message: str = "feat: initial full-stack project from ForgePilot AI"
    project_id: Optional[str] = None
    files: List[FileItem] = Field(default_factory=list)


class ExportZipRequest(BaseModel):
    project_id: Optional[str] = None
    repo_name: str = "forgepilot-project"
    files: List[FileItem] = Field(default_factory=list)


class UpdateFilesRequest(BaseModel):
    files: List[FileItem]
    stage_key: str = "editor"


class AuditRequest(BaseModel):
    project_id: Optional[str] = None
    files: List[FileItem] = Field(default_factory=list)
    avoid_names: List[str] = Field(default_factory=list)
    avoid_domains: List[str] = Field(default_factory=list)
    avoid_colors: List[str] = Field(default_factory=list)


class SubmitUtrRequest(BaseModel):
    user_id: str = "default_device"
    amount_inr: int
    utr_ref: str
    note: str = ""


class RedeemCodeRequest(BaseModel):
    user_id: str = "default_device"
    code: str


class ChargeBuildRequest(BaseModel):
    user_id: str = "default_device"
    used_real_ai: bool = True


class AdminUpdateConfigRequest(BaseModel):
    admin_pin: str
    build_price_inr: Optional[int] = None
    free_trial_builds: Optional[int] = None
    initial_balance_inr: Optional[int] = None
    sandbox_free_mode: Optional[bool] = None
    upi_id: Optional[str] = None
    upi_payee_name: Optional[str] = None
    razorpay_key_id: Optional[str] = None
    ota_banner_text: Optional[str] = None
    min_supported_version: Optional[str] = None
    latest_version: Optional[str] = None
    kill_switch: Optional[bool] = None
    new_admin_pin: Optional[str] = None
    create_code_amount_inr: Optional[int] = None
    create_code_max_uses: int = 1
    custom_code: str = ""


class AgentChatRequest(BaseModel):
    project_id: Optional[str] = None
    message: str
    files: List[FileItem] = Field(default_factory=list)
    ai_keys: Dict[str, str] = Field(default_factory=dict)
    preferred_provider: Optional[str] = None


class AdminApproveUtrRequest(BaseModel):
    admin_pin: str
    utr_id_or_ref: str
    approve: bool = True


class GoogleVerifyRequest(BaseModel):
    id_token: str


class GithubDeviceStartRequest(BaseModel):
    client_id: Optional[str] = None


class GithubDevicePollRequest(BaseModel):
    device_code: str
    client_id: Optional[str] = None


class AiProxyGenerateRequest(BaseModel):
    system_prompt: str
    user_prompt: str
    ai_keys: Dict[str, str] = Field(default_factory=dict)
    preferred_provider: Optional[str] = None
    google_id_token: str = ""


def _resolve_callback_url(request: Request, path: str) -> str:
    public_base = os.environ.get("PUBLIC_BASE_URL", "").strip().rstrip("/")
    if public_base:
        return f"{public_base}{path}"
    base = str(request.base_url).rstrip("/")
    fwd_proto = (request.headers.get("x-forwarded-proto") or "").split(",")[0].strip()
    if fwd_proto == "https" and base.startswith("http://"):
        base = "https://" + base[len("http://"):]
    return f"{base}{path}"


def _append_query(url: str, params: Dict[str, str]) -> str:
    clean = {k: v for k, v in params.items() if v is not None}
    sep = "&" if "?" in url else "?"
    return f"{url}{sep}{urlencode(clean)}"


@app.get("/api/health")
def health_check() -> Dict[str, Any]:
    return {
        "status": "ok",
        "service": "ForgePilot AI",
        "version": OTA_MANIFEST_VERSION,
        "loaded_skills": len(STAGES_MANIFEST),
        "active_ai_providers": active_providers(),
        "auth": get_auth_status(),
        "supported_providers": [
            "gemini",
            "deepseek",
            "anthropic",
            "openai",
            "groq",
            "local_pro_engine",
        ],
        "html_parser": "beautifulsoup4" if HAS_BS4 else "stdlib_html_parser",
        "db_stats": db.stats(),
    }


@app.get("/api/auth/status")
def auth_status() -> Dict[str, Any]:
    return {"ok": True, **get_auth_status()}


@app.get("/api/auth/google/login")
def google_oauth_login(
    request: Request,
    redirect_scheme: str = Query(default="forgepilot://oauth/google"),
):
    callback_url = _resolve_callback_url(request, "/api/auth/google/callback")
    try:
        auth_url = build_google_authorize_url(callback_url, redirect_scheme)
        return RedirectResponse(url=auth_url, status_code=302)
    except ValueError as exc:
        target = sanitize_redirect_target(redirect_scheme, "forgepilot://oauth/google")
        err_url = _append_query(target, {"ok": "0", "error": str(exc)})
        html_doc = render_oauth_callback_page(
            err_url,
            "Google OAuth Not Configured Yet",
            f"{exc} Configure GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET on your Railway/Render server.",
            success=False,
        )
        return HTMLResponse(content=html_doc, status_code=503)


@app.get("/api/auth/google/callback")
async def google_oauth_callback(
    request: Request,
    code: Optional[str] = Query(default=None),
    state: Optional[str] = Query(default=None),
    error: Optional[str] = Query(default=None),
):
    target = parse_oauth_state(state, "forgepilot://oauth/google")
    if error or not code:
        fail_url = _append_query(target, {"ok": "0", "error": error or "Missing authorization code"})
        return HTMLResponse(
            content=render_oauth_callback_page(fail_url, "Google Sign-In Cancelled", error or "Cancelled.", success=False)
        )
    callback_url = _resolve_callback_url(request, "/api/auth/google/callback")
    try:
        res = await exchange_google_code(code, callback_url, db)
        user = res["user"]
        success_url = _append_query(
            target,
            {
                "ok": "1",
                "id_token": res["id_token"],
                "email": str(user.get("email") or ""),
                "name": str(user.get("name") or ""),
                "picture": str(user.get("avatar_url") or ""),
            },
        )
        return HTMLResponse(
            content=render_oauth_callback_page(
                success_url,
                f"Signed in as {user.get('email') or user.get('name')}",
                "Returning you to ForgePilot AI automatically...",
                success=True,
            )
        )
    except Exception as exc:
        fail_url = _append_query(target, {"ok": "0", "error": str(exc)})
        return HTMLResponse(
            content=render_oauth_callback_page(fail_url, "Google Sign-In Error", str(exc), success=False),
            status_code=400,
        )


@app.post("/api/auth/google/verify")
async def google_oauth_verify(body: GoogleVerifyRequest) -> Dict[str, Any]:
    try:
        user = await verify_google_id_token(body.id_token, db)
        return {"ok": True, "id_token": body.id_token, "user": user}
    except ValueError as exc:
        raise HTTPException(status_code=401, detail=str(exc))


@app.get("/api/auth/github/login")
def github_oauth_login(
    request: Request,
    redirect_scheme: str = Query(default="forgepilot://oauth/github"),
):
    callback_url = _resolve_callback_url(request, "/api/auth/github/callback")
    try:
        auth_url = build_github_authorize_url(callback_url, redirect_scheme)
        return RedirectResponse(url=auth_url, status_code=302)
    except ValueError as exc:
        target = sanitize_redirect_target(redirect_scheme, "forgepilot://oauth/github")
        err_url = _append_query(target, {"ok": "0", "error": str(exc)})
        html_doc = render_oauth_callback_page(
            err_url,
            "GitHub OAuth App Not Configured",
            f"{exc} Configure GITHUB_CLIENT_ID and GITHUB_CLIENT_SECRET on your backend server.",
            success=False,
        )
        return HTMLResponse(content=html_doc, status_code=503)


@app.get("/api/auth/github/callback")
async def github_oauth_callback(
    request: Request,
    code: Optional[str] = Query(default=None),
    state: Optional[str] = Query(default=None),
    error: Optional[str] = Query(default=None),
):
    target = parse_oauth_state(state, "forgepilot://oauth/github")
    if error or not code:
        fail_url = _append_query(target, {"ok": "0", "error": error or "Missing authorization code"})
        return HTMLResponse(
            content=render_oauth_callback_page(fail_url, "GitHub Connect Cancelled", error or "Cancelled.", success=False)
        )
    callback_url = _resolve_callback_url(request, "/api/auth/github/callback")
    try:
        res = await exchange_github_code(code, callback_url, db)
        success_url = _append_query(
            target,
            {
                "ok": "1",
                "access_token": res["access_token"],
                "login": res["login"],
                "name": res["name"],
                "avatar_url": res["avatar_url"],
            },
        )
        return HTMLResponse(
            content=render_oauth_callback_page(
                success_url,
                f"GitHub Connected (@{res['login']})",
                "Repo & workflow access granted cleanly. Returning to ForgePilot AI...",
                success=True,
            )
        )
    except Exception as exc:
        fail_url = _append_query(target, {"ok": "0", "error": str(exc)})
        return HTMLResponse(
            content=render_oauth_callback_page(fail_url, "GitHub OAuth Error", str(exc), success=False),
            status_code=400,
        )


@app.post("/api/auth/github/device/start")
async def github_device_start(body: GithubDeviceStartRequest) -> Dict[str, Any]:
    try:
        data = await start_github_device_flow(client_id=body.client_id)
        return {"ok": True, **data}
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.post("/api/auth/github/device/poll")
async def github_device_poll(body: GithubDevicePollRequest) -> Dict[str, Any]:
    try:
        return await poll_github_device_flow(body.device_code, db, client_id=body.client_id)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.post("/api/ai/generate")
async def proxy_ai_generate(
    body: AiProxyGenerateRequest,
    authorization: str = Header(default=""),
) -> Dict[str, Any]:
    """Authenticated Zero-Key AI proxy using server GEMINI_API_KEY / configured keys."""
    bearer = ""
    if authorization.lower().startswith("bearer "):
        bearer = authorization[7:].strip()
    id_tok = (bearer or body.google_id_token).strip()
    has_byok = any(str(v or "").strip() for v in body.ai_keys.values())

    auth_email = ""
    if id_tok:
        try:
            user = await verify_google_id_token(id_tok, db)
            auth_email = str(user.get("email") or user.get("name") or "")
        except ValueError as exc:
            if not has_byok:
                raise HTTPException(status_code=401, detail=str(exc))
    elif not has_byok:
        raise HTTPException(
            status_code=401,
            detail="Sign in with Google or supply a custom BYOK key to generate via backend proxy.",
        )

    res = await generate_with_fallback(
        system_prompt=body.system_prompt,
        user_prompt=body.user_prompt,
        client_keys=body.ai_keys,
        preferred_provider=body.preferred_provider,
    )
    return {
        **res,
        "authenticated_email": auth_email,
    }


@app.get("/api/config/public")
def get_public_config(user_id: Optional[str] = Query(default=None)) -> Dict[str, Any]:
    cfg = db.get_public_config()
    resp: Dict[str, Any] = {"ok": True, "config": cfg}
    if user_id:
        resp["wallet"] = db.get_or_create_wallet(user_id)
    return resp


@app.post("/api/wallet/submit-utr")
def wallet_submit_utr(body: SubmitUtrRequest) -> Dict[str, Any]:
    try:
        return db.submit_utr(
            user_id=body.user_id,
            amount_inr=body.amount_inr,
            utr_ref=body.utr_ref,
            note=body.note,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.post("/api/wallet/redeem-code")
def wallet_redeem_code(body: RedeemCodeRequest) -> Dict[str, Any]:
    try:
        return db.redeem_recharge_code(user_id=body.user_id, code=body.code)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.post("/api/wallet/charge-build")
def wallet_charge_build(body: ChargeBuildRequest) -> Dict[str, Any]:
    try:
        return db.charge_build(user_id=body.user_id, used_real_ai=body.used_real_ai)
    except ValueError as exc:
        raise HTTPException(status_code=402, detail=str(exc))


@app.get("/api/admin/dashboard")
def admin_dashboard(x_admin_pin: str = Header(default="")) -> Dict[str, Any]:
    if not db.verify_admin_pin(x_admin_pin):
        raise HTTPException(status_code=403, detail="Invalid Owner Admin PIN")
    return {"ok": True, **db.list_admin_state()}


@app.post("/api/admin/update-config")
def admin_update_config(body: AdminUpdateConfigRequest) -> Dict[str, Any]:
    if not db.verify_admin_pin(body.admin_pin):
        raise HTTPException(status_code=403, detail="Invalid Owner Admin PIN")

    updates: Dict[str, Any] = {}
    for field in (
        "build_price_inr",
        "free_trial_builds",
        "initial_balance_inr",
        "sandbox_free_mode",
        "upi_id",
        "upi_payee_name",
        "razorpay_key_id",
        "ota_banner_text",
        "min_supported_version",
        "latest_version",
        "kill_switch",
        "new_admin_pin",
    ):
        val = getattr(body, field)
        if val is not None:
            updates[field] = val

    cfg = db.update_admin_config(updates) if updates else db.get_public_config()
    created_code = None
    if body.create_code_amount_inr and body.create_code_amount_inr > 0:
        created_code = db.create_recharge_code(
            amount_inr=body.create_code_amount_inr,
            max_uses=body.create_code_max_uses,
            custom_code=body.custom_code,
        )
    return {
        "ok": True,
        "config": cfg,
        "created_code": created_code,
        **db.list_admin_state(),
    }


@app.post("/api/admin/approve-utr")
def admin_approve_utr(body: AdminApproveUtrRequest) -> Dict[str, Any]:
    if not db.verify_admin_pin(body.admin_pin):
        raise HTTPException(status_code=403, detail="Invalid Owner Admin PIN")
    try:
        return db.approve_utr(utr_id_or_ref=body.utr_id_or_ref, approve=body.approve)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.post("/api/agent/chat")
async def agent_followup_chat(body: AgentChatRequest) -> Dict[str, Any]:
    try:
        return await run_agent_followup(
            db=db,
            project_id=body.project_id,
            message=body.message,
            files=[{"path": f.path, "content": f.content, "language": f.language or ""} for f in body.files],
            ai_keys=body.ai_keys,
            preferred_provider=body.preferred_provider,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.get("/api/ota/skills-manifest")
def ota_skills_manifest() -> Dict[str, Any]:
    return get_ota_skills_manifest()


@app.get("/api/projects")
def list_projects() -> Dict[str, Any]:
    return {"projects": db.list_projects()}


@app.get("/api/projects/{project_id}")
def get_project(project_id: str) -> Dict[str, Any]:
    project = db.get_project(project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found")
    return {"project": project}


@app.post("/api/projects/{project_id}/files")
def save_edited_files(project_id: str, body: UpdateFilesRequest) -> Dict[str, Any]:
    project = db.get_project(project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found")
    items = [
        {"path": f.path, "content": f.content, "language": f.language or ""}
        for f in body.files
    ]
    db.save_files(project_id, items, body.stage_key)
    return {"ok": True, "project": db.get_project(project_id)}


@app.post("/api/recon")
async def run_recon(body: ReconRequest) -> Dict[str, Any]:
    if not body.target_url.strip() and not body.app_idea.strip():
        raise HTTPException(status_code=400, detail="Provide target_url or app_idea")

    project_id = (body.project_id or "").strip() or uuid.uuid4().hex[:12]
    recon_data = await extract_target_recon(
        target_url=body.target_url,
        app_idea=body.app_idea,
        platform=body.platform,
        scope=body.scope,
    )
    repo_name = _auto_repo_name(body.target_url, body.app_idea, body.repo_name)
    project = db.upsert_project(
        project_id=project_id,
        name=recon_data.get("target_name") or repo_name,
        repo_name=repo_name,
        target_url=recon_data.get("target_url", ""),
        app_idea=body.app_idea.strip(),
        platform=body.platform,
        status="recon_ready",
        recon_data=recon_data,
    )
    return {
        "ok": True,
        "project_id": project_id,
        "repo_name": repo_name,
        "target_name": recon_data.get("target_name"),
        "recon_data": recon_data,
        "project": project,
    }


async def _ensure_project_ready(
    project_id: Optional[str],
    target_url: str,
    app_idea: str,
    repo_name: str,
    platform: str,
    scope: str = "core_loop",
) -> str:
    pid = (project_id or "").strip()
    existing = db.get_project(pid) if pid else None
    if existing is not None:
        return pid

    if not target_url.strip() and not app_idea.strip():
        raise HTTPException(
            status_code=400,
            detail="Project does not exist; supply project_id or target_url/app_idea.",
        )
    new_pid = pid or uuid.uuid4().hex[:12]
    recon_data = await extract_target_recon(
        target_url=target_url,
        app_idea=app_idea,
        platform=platform,
        scope=scope,
    )
    resolved_repo = _auto_repo_name(target_url, app_idea, repo_name)
    db.upsert_project(
        project_id=new_pid,
        name=recon_data.get("target_name") or resolved_repo,
        repo_name=resolved_repo,
        target_url=recon_data.get("target_url", ""),
        app_idea=app_idea.strip(),
        platform=platform,
        status="recon_ready",
        recon_data=recon_data,
    )
    return new_pid


@app.post("/api/pipeline/run-stage")
async def run_single_stage(body: RunStageRequest) -> Dict[str, Any]:
    pid = await _ensure_project_ready(
        project_id=body.project_id,
        target_url=body.target_url,
        app_idea=body.app_idea,
        repo_name=body.repo_name,
        platform=body.platform,
    )
    if body.files:
        db.save_files(
            pid,
            [{"path": f.path, "content": f.content, "language": f.language or ""} for f in body.files],
            "editor",
        )
    try:
        result = await execute_stage(
            db=db,
            project_id=pid,
            stage_identifier=body.stage,
            ai_keys=body.ai_keys,
            preferred_provider=body.preferred_provider,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    return {"ok": True, "project_id": pid, **result}


@app.post("/api/pipeline/run-all")
async def run_full_pipeline(body: RunPipelineRequest) -> Dict[str, Any]:
    start = max(1, min(11, body.start_stage))
    end = max(start, min(11, body.end_stage))
    pid = await _ensure_project_ready(
        project_id=body.project_id,
        target_url=body.target_url,
        app_idea=body.app_idea,
        repo_name=body.repo_name,
        platform=body.platform,
        scope=body.scope,
    )

    stage_results: List[Dict[str, Any]] = []
    for stage_num in range(start, end + 1):
        res = await execute_stage(
            db=db,
            project_id=pid,
            stage_identifier=stage_num,
            ai_keys=body.ai_keys,
            preferred_provider=body.preferred_provider,
        )
        # Keep lightweight summaries in stage_results list while returning full project once
        res_summary = {k: v for k, v in res.items() if k != "project"}
        stage_results.append(res_summary)

    db.upsert_project(
        project_id=pid,
        name=(db.get_project(pid) or {}).get("name", "ForgePilot Project"),
        repo_name=(db.get_project(pid) or {}).get("repo_name", "forgepilot-app"),
        status="completed",
        active_stage=end,
    )
    final_project = db.get_project(pid)
    return {
        "ok": True,
        "project_id": pid,
        "stages_completed": len(stage_results),
        "stage_results": stage_results,
        "audits": stage_results[-1].get("audits", {}) if stage_results else {},
        "project": final_project,
    }


@app.post("/api/github/push-project")
async def github_push(body: GithubPushRequest) -> Dict[str, Any]:
    files_payload: List[Dict[str, str]] = [
        {"path": f.path, "content": f.content} for f in body.files
    ]
    if not files_payload and body.project_id:
        proj = db.get_project(body.project_id)
        if proj is None:
            raise HTTPException(status_code=404, detail="Project not found")
        files_payload = [
            {"path": f["path"], "content": f["content"]} for f in proj.get("files", [])
        ]

    if not files_payload:
        raise HTTPException(status_code=400, detail="No files supplied or stored for project")

    try:
        push_res = await push_project_to_github(
            token=body.github_token,
            repo_name=body.repo_name,
            files=files_payload,
            owner=body.owner,
            description=body.description,
            private=body.private,
            commit_message=body.commit_message,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception as exc:
        raise HTTPException(status_code=502, detail=str(exc))

    if body.project_id:
        proj = db.get_project(body.project_id)
        if proj:
            db.upsert_project(
                project_id=body.project_id,
                name=proj["name"],
                repo_name=push_res["repo"],
                github_repo_url=push_res["repo_url"],
                status="pushed_to_github",
            )
    return push_res


@app.post("/api/project/export-zip")
def export_project_zip(body: ExportZipRequest) -> StreamingResponse:
    files_payload = [{"path": f.path, "content": f.content} for f in body.files]
    repo_label = sanitize_repo_name(body.repo_name)

    if not files_payload and body.project_id:
        proj = db.get_project(body.project_id)
        if proj is None:
            raise HTTPException(status_code=404, detail="Project not found")
        repo_label = sanitize_repo_name(proj.get("repo_name") or body.repo_name)
        files_payload = [
            {"path": f["path"], "content": f["content"]} for f in proj.get("files", [])
        ]

    if not files_payload:
        raise HTTPException(status_code=400, detail="No files available to export")

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        seen = set()
        for item in files_payload:
            rel = (item["path"] or "").lstrip("/")
            if not rel or rel in seen:
                continue
            seen.add(rel)
            zf.writestr(f"{repo_label}/{rel}", item.get("content", ""))
    buf.seek(0)
    return StreamingResponse(
        buf,
        media_type="application/zip",
        headers={"Content-Disposition": f'attachment; filename="{repo_label}.zip"'},
    )


@app.post("/api/tools/audit")
def audit_project(body: AuditRequest) -> Dict[str, Any]:
    files_payload = [{"path": f.path, "content": f.content} for f in body.files]
    if not files_payload and body.project_id:
        proj = db.get_project(body.project_id)
        if proj is None:
            raise HTTPException(status_code=404, detail="Project not found")
        files_payload = [
            {"path": f["path"], "content": f["content"]} for f in proj.get("files", [])
        ]
    return {
        "ok": True,
        "audits": run_project_audits(
            files_payload,
            avoid_names=body.avoid_names,
            avoid_domains=body.avoid_domains,
            avoid_colors=body.avoid_colors,
        ),
    }


if __name__ == "__main__":
    import uvicorn

    port = int(os.environ.get("PORT", "8000"))
    uvicorn.run("main:app", host="0.0.0.0", port=port, reload=False)
