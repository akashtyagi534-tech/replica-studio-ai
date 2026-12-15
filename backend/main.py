"""Replica Studio AI Pro — FastAPI Backend Engine."""

from __future__ import annotations

import io
import os
import re
import uuid
import zipfile
from typing import Any, Dict, List, Optional, Union

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

from ai_router import active_providers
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
)


app = FastAPI(
    title="Replica Studio AI Pro Engine",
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
    description: str = "Built autonomously with Replica Studio AI Pro"
    commit_message: str = "feat: initial full-stack project from Replica Studio AI Pro"
    project_id: Optional[str] = None
    files: List[FileItem] = Field(default_factory=list)


class ExportZipRequest(BaseModel):
    project_id: Optional[str] = None
    repo_name: str = "replica-studio-project"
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


@app.get("/api/health")
def health_check() -> Dict[str, Any]:
    return {
        "status": "ok",
        "service": "Replica Studio AI Pro",
        "version": OTA_MANIFEST_VERSION,
        "loaded_skills": len(STAGES_MANIFEST),
        "active_ai_providers": active_providers(),
        "supported_providers": ["gemini", "anthropic", "openai", "groq", "local_pro_engine"],
        "html_parser": "beautifulsoup4" if HAS_BS4 else "stdlib_html_parser",
        "db_stats": db.stats(),
    }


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
        name=(db.get_project(pid) or {}).get("name", "Replica Project"),
        repo_name=(db.get_project(pid) or {}).get("repo_name", "replica-app"),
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
