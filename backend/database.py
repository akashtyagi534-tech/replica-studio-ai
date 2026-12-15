"""SQLite persistence layer for Replica Studio AI Pro."""

from __future__ import annotations

import json
import os
import sqlite3
import threading
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


class StudioDatabase:
    """Thread-safe SQLite store for projects, stage runs, and generated files."""

    def __init__(self, db_path: Optional[str] = None) -> None:
        default_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "replica_studio.sqlite")
        self.db_path = db_path or os.environ.get("REPLICA_DB_PATH") or default_path
        self._lock = threading.Lock()
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON;")
        return conn

    def _init_schema(self) -> None:
        with self._lock:
            conn = self._connect()
            try:
                conn.executescript(
                    """
                    CREATE TABLE IF NOT EXISTS projects (
                        id TEXT PRIMARY KEY,
                        name TEXT NOT NULL,
                        repo_name TEXT NOT NULL,
                        target_url TEXT NOT NULL DEFAULT '',
                        app_idea TEXT NOT NULL DEFAULT '',
                        platform TEXT NOT NULL DEFAULT 'web_fullstack',
                        status TEXT NOT NULL DEFAULT 'initialized',
                        active_stage INTEGER NOT NULL DEFAULT 0,
                        recon_json TEXT NOT NULL DEFAULT '{}',
                        github_repo_url TEXT NOT NULL DEFAULT '',
                        created_at TEXT NOT NULL,
                        updated_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS stage_runs (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        project_id TEXT NOT NULL,
                        stage_number INTEGER NOT NULL,
                        stage_key TEXT NOT NULL,
                        stage_title TEXT NOT NULL,
                        status TEXT NOT NULL,
                        provider_used TEXT NOT NULL DEFAULT 'local_pro_engine',
                        model_used TEXT NOT NULL DEFAULT 'deterministic',
                        summary TEXT NOT NULL DEFAULT '',
                        markdown_output TEXT NOT NULL DEFAULT '',
                        structured_json TEXT NOT NULL DEFAULT '{}',
                        duration_ms INTEGER NOT NULL DEFAULT 0,
                        created_at TEXT NOT NULL,
                        UNIQUE(project_id, stage_number),
                        FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
                    );

                    CREATE TABLE IF NOT EXISTS project_files (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        project_id TEXT NOT NULL,
                        path TEXT NOT NULL,
                        content TEXT NOT NULL,
                        language TEXT NOT NULL DEFAULT 'text',
                        stage_key TEXT NOT NULL DEFAULT 'build',
                        updated_at TEXT NOT NULL,
                        UNIQUE(project_id, path),
                        FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
                    );
                    """
                )
                conn.commit()
            finally:
                conn.close()

    def upsert_project(
        self,
        project_id: str,
        name: str,
        repo_name: str,
        target_url: str = "",
        app_idea: str = "",
        platform: str = "web_fullstack",
        status: Optional[str] = None,
        active_stage: Optional[int] = None,
        recon_data: Optional[Dict[str, Any]] = None,
        github_repo_url: Optional[str] = None,
    ) -> Dict[str, Any]:
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                existing = conn.execute(
                    "SELECT * FROM projects WHERE id = ?", (project_id,)
                ).fetchone()
                if existing is None:
                    conn.execute(
                        """
                        INSERT INTO projects (
                            id, name, repo_name, target_url, app_idea, platform,
                            status, active_stage, recon_json, github_repo_url,
                            created_at, updated_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            project_id,
                            name,
                            repo_name,
                            target_url,
                            app_idea,
                            platform,
                            status or "initialized",
                            active_stage if active_stage is not None else 0,
                            json.dumps(recon_data or {}),
                            github_repo_url or "",
                            now,
                            now,
                        ),
                    )
                else:
                    conn.execute(
                        """
                        UPDATE projects SET
                            name = ?,
                            repo_name = ?,
                            target_url = ?,
                            app_idea = ?,
                            platform = ?,
                            status = ?,
                            active_stage = ?,
                            recon_json = ?,
                            github_repo_url = ?,
                            updated_at = ?
                        WHERE id = ?
                        """,
                        (
                            name or existing["name"],
                            repo_name or existing["repo_name"],
                            target_url if target_url != "" else existing["target_url"],
                            app_idea if app_idea != "" else existing["app_idea"],
                            platform or existing["platform"],
                            status if status is not None else existing["status"],
                            active_stage if active_stage is not None else existing["active_stage"],
                            json.dumps(recon_data) if recon_data is not None else existing["recon_json"],
                            github_repo_url if github_repo_url is not None else existing["github_repo_url"],
                            now,
                            project_id,
                        ),
                    )
                conn.commit()
            finally:
                conn.close()
        return self.get_project(project_id) or {}

    def save_stage_run(
        self,
        project_id: str,
        stage_number: int,
        stage_key: str,
        stage_title: str,
        status: str,
        provider_used: str,
        model_used: str,
        summary: str,
        markdown_output: str,
        structured_data: Dict[str, Any],
        duration_ms: int,
    ) -> None:
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                conn.execute(
                    """
                    INSERT INTO stage_runs (
                        project_id, stage_number, stage_key, stage_title, status,
                        provider_used, model_used, summary, markdown_output,
                        structured_json, duration_ms, created_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(project_id, stage_number) DO UPDATE SET
                        stage_key = excluded.stage_key,
                        stage_title = excluded.stage_title,
                        status = excluded.status,
                        provider_used = excluded.provider_used,
                        model_used = excluded.model_used,
                        summary = excluded.summary,
                        markdown_output = excluded.markdown_output,
                        structured_json = excluded.structured_json,
                        duration_ms = excluded.duration_ms,
                        created_at = excluded.created_at
                    """,
                    (
                        project_id,
                        stage_number,
                        stage_key,
                        stage_title,
                        status,
                        provider_used,
                        model_used,
                        summary,
                        markdown_output,
                        json.dumps(structured_data),
                        duration_ms,
                        now,
                    ),
                )
                conn.execute(
                    "UPDATE projects SET active_stage = MAX(active_stage, ?), updated_at = ? WHERE id = ?",
                    (stage_number, now, project_id),
                )
                conn.commit()
            finally:
                conn.close()

    def save_files(self, project_id: str, files: List[Dict[str, str]], stage_key: str) -> None:
        if not files:
            return
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                for item in files:
                    path = (item.get("path") or "").lstrip("/").strip()
                    if not path:
                        continue
                    content = item.get("content", "")
                    lang = item.get("language") or _infer_language(path)
                    conn.execute(
                        """
                        INSERT INTO project_files (project_id, path, content, language, stage_key, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        ON CONFLICT(project_id, path) DO UPDATE SET
                            content = excluded.content,
                            language = excluded.language,
                            stage_key = excluded.stage_key,
                            updated_at = excluded.updated_at
                        """,
                        (project_id, path, content, lang, stage_key, now),
                    )
                conn.execute("UPDATE projects SET updated_at = ? WHERE id = ?", (now, project_id))
                conn.commit()
            finally:
                conn.close()

    def get_project(self, project_id: str) -> Optional[Dict[str, Any]]:
        with self._lock:
            conn = self._connect()
            try:
                proj = conn.execute(
                    "SELECT * FROM projects WHERE id = ?", (project_id,)
                ).fetchone()
                if proj is None:
                    return None
                stages = conn.execute(
                    "SELECT * FROM stage_runs WHERE project_id = ? ORDER BY stage_number ASC",
                    (project_id,),
                ).fetchall()
                files = conn.execute(
                    "SELECT path, content, language, stage_key, updated_at FROM project_files WHERE project_id = ? ORDER BY path ASC",
                    (project_id,),
                ).fetchall()
                return {
                    "id": proj["id"],
                    "name": proj["name"],
                    "repo_name": proj["repo_name"],
                    "target_url": proj["target_url"],
                    "app_idea": proj["app_idea"],
                    "platform": proj["platform"],
                    "status": proj["status"],
                    "active_stage": proj["active_stage"],
                    "recon_data": _safe_json(proj["recon_json"]),
                    "github_repo_url": proj["github_repo_url"],
                    "created_at": proj["created_at"],
                    "updated_at": proj["updated_at"],
                    "stages": [
                        {
                            "stage_number": s["stage_number"],
                            "stage_key": s["stage_key"],
                            "stage_title": s["stage_title"],
                            "status": s["status"],
                            "provider_used": s["provider_used"],
                            "model_used": s["model_used"],
                            "summary": s["summary"],
                            "markdown_output": s["markdown_output"],
                            "structured_data": _safe_json(s["structured_json"]),
                            "duration_ms": s["duration_ms"],
                            "created_at": s["created_at"],
                        }
                        for s in stages
                    ],
                    "files": [dict(f) for f in files],
                }
            finally:
                conn.close()

    def list_projects(self, limit: int = 25) -> List[Dict[str, Any]]:
        with self._lock:
            conn = self._connect()
            try:
                rows = conn.execute(
                    """
                    SELECT p.id, p.name, p.repo_name, p.target_url, p.app_idea, p.platform,
                           p.status, p.active_stage, p.github_repo_url, p.updated_at,
                           (SELECT COUNT(*) FROM project_files pf WHERE pf.project_id = p.id) AS file_count
                    FROM projects p
                    ORDER BY p.updated_at DESC
                    LIMIT ?
                    """,
                    (limit,),
                ).fetchall()
                return [dict(r) for r in rows]
            finally:
                conn.close()

    def stats(self) -> Dict[str, int]:
        with self._lock:
            conn = self._connect()
            try:
                p_count = conn.execute("SELECT COUNT(*) FROM projects").fetchone()[0]
                f_count = conn.execute("SELECT COUNT(*) FROM project_files").fetchone()[0]
                s_count = conn.execute("SELECT COUNT(*) FROM stage_runs").fetchone()[0]
                return {"projects": p_count, "files": f_count, "stage_runs": s_count}
            finally:
                conn.close()


def _safe_json(raw: str) -> Dict[str, Any]:
    try:
        parsed = json.loads(raw or "{}")
        return parsed if isinstance(parsed, dict) else {}
    except Exception:
        return {}


def _infer_language(path: str) -> str:
    ext = os.path.splitext(path.lower())[1]
    mapping = {
        ".py": "python",
        ".dart": "dart",
        ".html": "html",
        ".css": "css",
        ".js": "javascript",
        ".ts": "typescript",
        ".json": "json",
        ".md": "markdown",
        ".sql": "sql",
        ".csv": "csv",
        ".yml": "yaml",
        ".yaml": "yaml",
        ".xml": "xml",
        ".kt": "kotlin",
    }
    return mapping.get(ext, "text")
