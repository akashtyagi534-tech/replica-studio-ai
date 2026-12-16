"""SQLite persistence layer for Replica Studio AI Pro."""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import sqlite3
import threading
import uuid
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional


_COUPON_HMAC_SECRET = os.environ.get("REPLICA_COUPON_SECRET", "ReplicaStudioProV3CouponLedgerKey")


def _sign_coupon_token(amount_inr: int, nonce: str) -> str:
    msg = f"RPRO|{amount_inr}|{nonce.upper()}".encode("utf-8")
    return hmac.new(_COUPON_HMAC_SECRET.encode("utf-8"), msg, hashlib.sha256).hexdigest()[:8].upper()


def parse_signed_coupon(code: str) -> Optional[int]:
    """Validate an offline/online HMAC-signed coupon of format RPRO-<AMT>-<NONCE>-<SIG8>."""
    parts = (code or "").strip().upper().split("-")
    if len(parts) != 4 or parts[0] != "RPRO":
        return None
    try:
        amt = int(parts[1])
    except ValueError:
        return None
    if amt <= 0 or amt > 100000:
        return None
    nonce, sig = parts[2], parts[3]
    if not re.match(r"^[A-Z0-9]{4,12}$", nonce) or len(sig) != 8:
        return None
    expected = _sign_coupon_token(amt, nonce)
    return amt if hmac.compare_digest(sig, expected) else None


def generate_signed_coupon(amount_inr: int, nonce: Optional[str] = None) -> str:
    clean_nonce = re.sub(r"[^A-Z0-9]", "", (nonce or uuid.uuid4().hex[:6]).upper())[:8] or "PRO100"
    sig = _sign_coupon_token(amount_inr, clean_nonce)
    return f"RPRO-{amount_inr}-{clean_nonce}-{sig}"


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


class StudioDatabase:
    """Thread-safe SQLite store for projects, stage runs, and generated files."""

    def __init__(self, db_path: Optional[str] = None) -> None:
        default_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "replica_studio.sqlite")
        self.db_path = db_path or os.environ.get("REPLICA_DB_PATH") or default_path
        self._lock = threading.RLock()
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

                    CREATE TABLE IF NOT EXISTS app_config (
                        id INTEGER PRIMARY KEY CHECK (id = 1),
                        build_price_inr INTEGER NOT NULL DEFAULT 10,
                        free_trial_builds INTEGER NOT NULL DEFAULT 50,
                        initial_balance_inr INTEGER NOT NULL DEFAULT 500,
                        sandbox_free_mode INTEGER NOT NULL DEFAULT 1,
                        upi_id TEXT NOT NULL DEFAULT 'akashtyagi534@okaxis',
                        upi_payee_name TEXT NOT NULL DEFAULT 'ForgePilot AI',
                        razorpay_key_id TEXT NOT NULL DEFAULT '',
                        ota_banner_text TEXT NOT NULL DEFAULT '',
                        min_supported_version TEXT NOT NULL DEFAULT '5.2.0',
                        latest_version TEXT NOT NULL DEFAULT '5.2.0',
                        kill_switch INTEGER NOT NULL DEFAULT 0,
                        owner_handle TEXT NOT NULL DEFAULT 'akashtyagi534-tech',
                        admin_pin TEXT NOT NULL DEFAULT 'ReplicaAdmin2026',
                        updated_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS wallets (
                        user_id TEXT PRIMARY KEY,
                        balance_inr INTEGER NOT NULL DEFAULT 500,
                        free_trials_left INTEGER NOT NULL DEFAULT 0,
                        total_builds INTEGER NOT NULL DEFAULT 0,
                        updated_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS utr_requests (
                        id TEXT PRIMARY KEY,
                        user_id TEXT NOT NULL,
                        amount_inr INTEGER NOT NULL,
                        utr_ref TEXT NOT NULL UNIQUE,
                        status TEXT NOT NULL DEFAULT 'pending',
                        note TEXT NOT NULL DEFAULT '',
                        created_at TEXT NOT NULL,
                        reviewed_at TEXT NOT NULL DEFAULT ''
                    );

                    CREATE TABLE IF NOT EXISTS recharge_codes (
                        code TEXT PRIMARY KEY,
                        amount_inr INTEGER NOT NULL,
                        max_uses INTEGER NOT NULL DEFAULT 1,
                        used_count INTEGER NOT NULL DEFAULT 0,
                        active INTEGER NOT NULL DEFAULT 1,
                        created_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS redeemed_codes (
                        user_id TEXT NOT NULL,
                        code TEXT NOT NULL,
                        amount_inr INTEGER NOT NULL,
                        redeemed_at TEXT NOT NULL,
                        PRIMARY KEY (user_id, code)
                    );

                    CREATE TABLE IF NOT EXISTS wallet_ledger (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        user_id TEXT NOT NULL,
                        delta_inr INTEGER NOT NULL,
                        reason TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS oauth_users (
                        provider TEXT NOT NULL,
                        subject TEXT NOT NULL,
                        email TEXT NOT NULL DEFAULT '',
                        name TEXT NOT NULL DEFAULT '',
                        avatar_url TEXT NOT NULL DEFAULT '',
                        github_login TEXT NOT NULL DEFAULT '',
                        token_hash TEXT NOT NULL DEFAULT '',
                        updated_at TEXT NOT NULL,
                        PRIMARY KEY (provider, subject)
                    );
                    """
                )
                cols = [r["name"] for r in conn.execute("PRAGMA table_info(app_config)").fetchall()]
                if "initial_balance_inr" not in cols:
                    conn.execute("ALTER TABLE app_config ADD COLUMN initial_balance_inr INTEGER NOT NULL DEFAULT 500")
                if "sandbox_free_mode" not in cols:
                    conn.execute("ALTER TABLE app_config ADD COLUMN sandbox_free_mode INTEGER NOT NULL DEFAULT 1")
                existing_cfg = conn.execute("SELECT id FROM app_config WHERE id = 1").fetchone()
                if existing_cfg is None:
                    conn.execute(
                        """
                        INSERT INTO app_config (
                            id, build_price_inr, free_trial_builds, initial_balance_inr,
                            sandbox_free_mode, upi_id, upi_payee_name, razorpay_key_id,
                            ota_banner_text, min_supported_version, latest_version,
                            kill_switch, owner_handle, admin_pin, updated_at
                        ) VALUES (1, 10, 50, 500, 1, ?, ?, ?, '', '5.3.0', '5.3.0', 0, 'akashtyagi534-tech', ?, ?)
                        """,
                        (
                            os.environ.get("REPLICA_OWNER_UPI", "akashtyagi534@okaxis"),
                            os.environ.get("REPLICA_UPI_PAYEE", "ForgePilot AI"),
                            os.environ.get("RAZORPAY_KEY_ID", ""),
                            os.environ.get("REPLICA_ADMIN_PIN", "ReplicaAdmin2026"),
                            utc_now(),
                        ),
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

    # ------------------------------------------------------------------
    # Remote Config, ₹10 Per-Build Wallet, UPI UTR & Owner Admin Methods
    # ------------------------------------------------------------------

    def get_public_config(self) -> Dict[str, Any]:
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute("SELECT * FROM app_config WHERE id = 1").fetchone()
                if row is None:
                    return {
                        "build_price_inr": 10,
                        "free_trial_builds": 50,
                        "initial_balance_inr": 500,
                        "sandbox_free_mode": True,
                        "upi_id": "akashtyagi534@okaxis",
                        "upi_payee_name": "ForgePilot AI",
                        "razorpay_key_id": "",
                        "ota_banner_text": "",
                        "min_supported_version": "5.3.0",
                        "latest_version": "5.3.0",
                        "kill_switch": False,
                        "owner_handle": "akashtyagi534-tech",
                        "updated_at": utc_now(),
                    }
                row_dict = dict(row)
                return {
                    "build_price_inr": int(row["build_price_inr"]),
                    "free_trial_builds": int(row["free_trial_builds"]),
                    "initial_balance_inr": int(row_dict.get("initial_balance_inr", 500)),
                    "sandbox_free_mode": bool(row_dict.get("sandbox_free_mode", 1)),
                    "upi_id": row["upi_id"],
                    "upi_payee_name": row["upi_payee_name"],
                    "razorpay_key_id": row["razorpay_key_id"],
                    "ota_banner_text": row["ota_banner_text"],
                    "min_supported_version": row["min_supported_version"],
                    "latest_version": row["latest_version"],
                    "kill_switch": bool(row["kill_switch"]),
                    "owner_handle": row["owner_handle"],
                    "updated_at": row["updated_at"],
                }
            finally:
                conn.close()

    def verify_admin_pin(self, admin_pin: str) -> bool:
        candidate = (admin_pin or "").strip()
        if not candidate:
            return False
        env_pin = os.environ.get("REPLICA_ADMIN_PIN", "").strip()
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute("SELECT admin_pin FROM app_config WHERE id = 1").fetchone()
                stored_pin = row["admin_pin"] if row else "ReplicaAdmin2026"
            finally:
                conn.close()
        if env_pin and hmac.compare_digest(candidate, env_pin):
            return True
        return hmac.compare_digest(candidate, stored_pin)

    def update_admin_config(self, updates: Dict[str, Any]) -> Dict[str, Any]:
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute("SELECT * FROM app_config WHERE id = 1").fetchone()
                current = dict(row) if row else {}
                build_price = max(0, int(updates.get("build_price_inr", current.get("build_price_inr", 10))))
                free_trials = max(0, int(updates.get("free_trial_builds", current.get("free_trial_builds", 50))))
                init_bal = max(0, int(updates.get("initial_balance_inr", current.get("initial_balance_inr", 500))))
                sandbox_free = 1 if bool(updates.get("sandbox_free_mode", bool(current.get("sandbox_free_mode", 1)))) else 0
                upi_id = str(updates.get("upi_id", current.get("upi_id", "akashtyagi534@okaxis"))).strip()
                upi_payee = str(updates.get("upi_payee_name", current.get("upi_payee_name", "ForgePilot AI"))).strip()
                rzp_key = str(updates.get("razorpay_key_id", current.get("razorpay_key_id", ""))).strip()
                banner = str(updates.get("ota_banner_text", current.get("ota_banner_text", ""))).strip()
                min_ver = str(updates.get("min_supported_version", current.get("min_supported_version", "5.3.0"))).strip()
                latest_ver = str(updates.get("latest_version", current.get("latest_version", "5.3.0"))).strip()
                kill_sw = 1 if bool(updates.get("kill_switch", bool(current.get("kill_switch", 0)))) else 0
                new_pin = str(updates.get("new_admin_pin") or "").strip() or current.get("admin_pin", "ReplicaAdmin2026")
                conn.execute(
                    """
                    UPDATE app_config SET
                        build_price_inr = ?,
                        free_trial_builds = ?,
                        initial_balance_inr = ?,
                        sandbox_free_mode = ?,
                        upi_id = ?,
                        upi_payee_name = ?,
                        razorpay_key_id = ?,
                        ota_banner_text = ?,
                        min_supported_version = ?,
                        latest_version = ?,
                        kill_switch = ?,
                        admin_pin = ?,
                        updated_at = ?
                    WHERE id = 1
                    """,
                    (
                        build_price,
                        free_trials,
                        init_bal,
                        sandbox_free,
                        upi_id,
                        upi_payee,
                        rzp_key,
                        banner,
                        min_ver,
                        latest_ver,
                        kill_sw,
                        new_pin,
                        now,
                    ),
                )
                conn.commit()
            finally:
                conn.close()
        return self.get_public_config()

    def get_or_create_wallet(self, user_id: str) -> Dict[str, Any]:
        uid = (user_id or "default_device").strip()[:80]
        cfg = self.get_public_config()
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute("SELECT * FROM wallets WHERE user_id = ?", (uid,)).fetchone()
                if row is None:
                    welcome_bal = int(cfg.get("initial_balance_inr", 500))
                    # When welcome balance funds the free builds (₹500 = 50 × ₹10), keep separate free_trials_left at 0
                    # so ₹10 deducts cleanly per build (500 -> 490 -> ...). If Admin sets initial_balance_inr=0, use free_trial_builds.
                    trials = 0 if welcome_bal > 0 else int(cfg.get("free_trial_builds", 50))
                    conn.execute(
                        """
                        INSERT INTO wallets (user_id, balance_inr, free_trials_left, total_builds, updated_at)
                        VALUES (?, ?, ?, 0, ?)
                        """,
                        (uid, welcome_bal, trials, now),
                    )
                    if welcome_bal > 0:
                        conn.execute(
                            "INSERT INTO wallet_ledger (user_id, delta_inr, reason, created_at) VALUES (?, ?, ?, ?)",
                            (uid, welcome_bal, "Welcome Bonus (50 Free Builds • ₹500)", now),
                        )
                    conn.commit()
                    row = conn.execute("SELECT * FROM wallets WHERE user_id = ?", (uid,)).fetchone()
                ledger = conn.execute(
                    "SELECT delta_inr, reason, created_at FROM wallet_ledger WHERE user_id = ? ORDER BY id DESC LIMIT 20",
                    (uid,),
                ).fetchall()
                price = max(1, cfg["build_price_inr"])
                paid_builds = int(row["balance_inr"]) // price if cfg["build_price_inr"] > 0 else 999
                return {
                    "user_id": row["user_id"],
                    "balance_inr": int(row["balance_inr"]),
                    "free_trials_left": int(row["free_trials_left"]),
                    "total_builds": int(row["total_builds"]),
                    "build_price_inr": cfg["build_price_inr"],
                    "builds_available": int(row["free_trials_left"]) + paid_builds,
                    "ledger": [dict(x) for x in ledger],
                    "updated_at": row["updated_at"],
                }
            finally:
                conn.close()

    def submit_utr(self, user_id: str, amount_inr: int, utr_ref: str, note: str = "") -> Dict[str, Any]:
        uid = (user_id or "default_device").strip()[:80]
        clean_utr = re.sub(r"\s+", "", (utr_ref or "").strip().upper())
        if len(clean_utr) < 6:
            raise ValueError("UTR reference must be at least 6 characters.")
        if amount_inr <= 0 or amount_inr > 100000:
            raise ValueError("Amount must be between ₹1 and ₹100000.")
        self.get_or_create_wallet(uid)
        req_id = f"utr_{uuid.uuid4().hex[:10]}"
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                dup = conn.execute("SELECT id FROM utr_requests WHERE utr_ref = ?", (clean_utr,)).fetchone()
                if dup is not None:
                    raise ValueError(f"UTR {clean_utr} was already submitted.")
                conn.execute(
                    """
                    INSERT INTO utr_requests (id, user_id, amount_inr, utr_ref, status, note, created_at, reviewed_at)
                    VALUES (?, ?, ?, ?, 'pending', ?, ?, '')
                    """,
                    (req_id, uid, int(amount_inr), clean_utr, (note or "").strip()[:160], now),
                )
                conn.commit()
            finally:
                conn.close()
        return {
            "ok": True,
            "request_id": req_id,
            "user_id": uid,
            "amount_inr": int(amount_inr),
            "utr_ref": clean_utr,
            "status": "pending",
            "created_at": now,
        }

    def approve_utr(self, utr_id_or_ref: str, approve: bool = True) -> Dict[str, Any]:
        key = (utr_id_or_ref or "").strip()
        if not key:
            raise ValueError("utr_id or utr_ref is required.")
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT * FROM utr_requests WHERE id = ? OR utr_ref = ?",
                    (key, key.upper()),
                ).fetchone()
                if row is None:
                    raise ValueError("UTR request not found.")
                if row["status"] != "pending":
                    raise ValueError(f"UTR already {row['status']}.")
                new_status = "approved" if approve else "rejected"
                conn.execute(
                    "UPDATE utr_requests SET status = ?, reviewed_at = ? WHERE id = ?",
                    (new_status, now, row["id"]),
                )
                uid = row["user_id"]
                amt = int(row["amount_inr"])
                if approve:
                    w = conn.execute("SELECT user_id FROM wallets WHERE user_id = ?", (uid,)).fetchone()
                    if w is None:
                        conn.execute(
                            "INSERT INTO wallets (user_id, balance_inr, free_trials_left, total_builds, updated_at) VALUES (?, ?, 1, 0, ?)",
                            (uid, amt, now),
                        )
                    else:
                        conn.execute(
                            "UPDATE wallets SET balance_inr = balance_inr + ?, updated_at = ? WHERE user_id = ?",
                            (amt, now, uid),
                        )
                    conn.execute(
                        "INSERT INTO wallet_ledger (user_id, delta_inr, reason, created_at) VALUES (?, ?, ?, ?)",
                        (uid, amt, f"UPI Top-Up Approved ({row['utr_ref']})", now),
                    )
                conn.commit()
            finally:
                conn.close()
        wallet = self.get_or_create_wallet(uid)
        return {
            "ok": True,
            "request_id": row["id"],
            "utr_ref": row["utr_ref"],
            "status": new_status,
            "amount_inr": amt,
            "wallet": wallet,
        }

    def create_recharge_code(
        self, amount_inr: int, max_uses: int = 1, custom_code: str = ""
    ) -> Dict[str, Any]:
        if amount_inr <= 0 or amount_inr > 100000:
            raise ValueError("Code amount must be between ₹1 and ₹100000.")
        code = (custom_code or "").strip().upper() or generate_signed_coupon(int(amount_inr))
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                conn.execute(
                    """
                    INSERT INTO recharge_codes (code, amount_inr, max_uses, used_count, active, created_at)
                    VALUES (?, ?, ?, 0, 1, ?)
                    ON CONFLICT(code) DO UPDATE SET
                        amount_inr = excluded.amount_inr,
                        max_uses = excluded.max_uses,
                        active = 1
                    """,
                    (code, int(amount_inr), max(1, int(max_uses)), now),
                )
                conn.commit()
            finally:
                conn.close()
        return {"code": code, "amount_inr": int(amount_inr), "max_uses": max(1, int(max_uses))}

    def redeem_recharge_code(self, user_id: str, code: str) -> Dict[str, Any]:
        uid = (user_id or "default_device").strip()[:80]
        clean_code = (code or "").strip().upper()
        if not clean_code:
            raise ValueError("Recharge code is required.")
        self.get_or_create_wallet(uid)
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                already = conn.execute(
                    "SELECT 1 FROM redeemed_codes WHERE user_id = ? AND code = ?",
                    (uid, clean_code),
                ).fetchone()
                if already is not None:
                    raise ValueError("You have already redeemed this code.")

                db_row = conn.execute(
                    "SELECT * FROM recharge_codes WHERE code = ?", (clean_code,)
                ).fetchone()
                if db_row is not None:
                    if not db_row["active"] or int(db_row["used_count"]) >= int(db_row["max_uses"]):
                        raise ValueError("Recharge code is exhausted or inactive.")
                    credit_amt = int(db_row["amount_inr"])
                    conn.execute(
                        "UPDATE recharge_codes SET used_count = used_count + 1 WHERE code = ?",
                        (clean_code,),
                    )
                else:
                    signed_amt = parse_signed_coupon(clean_code)
                    if signed_amt is None:
                        raise ValueError("Invalid or expired recharge code.")
                    credit_amt = signed_amt

                conn.execute(
                    "INSERT INTO redeemed_codes (user_id, code, amount_inr, redeemed_at) VALUES (?, ?, ?, ?)",
                    (uid, clean_code, credit_amt, now),
                )
                conn.execute(
                    "UPDATE wallets SET balance_inr = balance_inr + ?, updated_at = ? WHERE user_id = ?",
                    (credit_amt, now, uid),
                )
                conn.execute(
                    "INSERT INTO wallet_ledger (user_id, delta_inr, reason, created_at) VALUES (?, ?, ?, ?)",
                    (uid, credit_amt, f"Recharge Code ({clean_code})", now),
                )
                conn.commit()
            finally:
                conn.close()
        wallet = self.get_or_create_wallet(uid)
        return {"ok": True, "credited_inr": credit_amt, "code": clean_code, "wallet": wallet}

    def charge_build(self, user_id: str, used_real_ai: bool = True) -> Dict[str, Any]:
        uid = (user_id or "default_device").strip()[:80]
        wallet = self.get_or_create_wallet(uid)
        cfg = self.get_public_config()
        price = max(0, int(cfg["build_price_inr"]))
        sandbox_free = bool(cfg.get("sandbox_free_mode", True))
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                if sandbox_free or not used_real_ai:
                    reason = (
                        "Sandbox Free Mode Build (₹0)"
                        if sandbox_free
                        else "On-Device Template Build (₹0)"
                    )
                    conn.execute(
                        "UPDATE wallets SET total_builds = total_builds + 1, updated_at = ? WHERE user_id = ?",
                        (now, uid),
                    )
                    conn.execute(
                        "INSERT INTO wallet_ledger (user_id, delta_inr, reason, created_at) VALUES (?, 0, ?, ?)",
                        (uid, reason, now),
                    )
                    charged = 0
                    used_trial = False
                elif wallet["free_trials_left"] > 0:
                    conn.execute(
                        "UPDATE wallets SET free_trials_left = free_trials_left - 1, total_builds = total_builds + 1, updated_at = ? WHERE user_id = ?",
                        (now, uid),
                    )
                    conn.execute(
                        "INSERT INTO wallet_ledger (user_id, delta_inr, reason, created_at) VALUES (?, 0, 'Free Trial App Build', ?)",
                        (uid, now),
                    )
                    charged = 0
                    used_trial = True
                elif wallet["balance_inr"] >= price:
                    conn.execute(
                        "UPDATE wallets SET balance_inr = balance_inr - ?, total_builds = total_builds + 1, updated_at = ? WHERE user_id = ?",
                        (price, now, uid),
                    )
                    conn.execute(
                        "INSERT INTO wallet_ledger (user_id, delta_inr, reason, created_at) VALUES (?, ?, 'AI GitHub Build & Push', ?)",
                        (uid, -price, now),
                    )
                    charged = price
                    used_trial = False
                else:
                    raise ValueError(
                        f"Insufficient balance (₹{wallet['balance_inr']}). Need ₹{price} per build."
                    )
                conn.commit()
            finally:
                conn.close()
        return {
            "ok": True,
            "charged_inr": charged,
            "used_free_trial": used_trial,
            "sandbox_free_mode": sandbox_free,
            "wallet": self.get_or_create_wallet(uid),
        }

    def list_admin_state(self) -> Dict[str, Any]:
        cfg = self.get_public_config()
        with self._lock:
            conn = self._connect()
            try:
                utrs = conn.execute(
                    "SELECT * FROM utr_requests ORDER BY created_at DESC LIMIT 50"
                ).fetchall()
                codes = conn.execute(
                    "SELECT * FROM recharge_codes ORDER BY created_at DESC LIMIT 30"
                ).fetchall()
                wallets_count = conn.execute("SELECT COUNT(*) FROM wallets").fetchone()[0]
                return {
                    "config": cfg,
                    "utr_requests": [dict(u) for u in utrs],
                    "recharge_codes": [dict(c) for c in codes],
                    "wallets_count": wallets_count,
                }
            finally:
                conn.close()

    def upsert_oauth_user(
        self,
        provider: str,
        subject: str,
        email: str = "",
        name: str = "",
        avatar_url: str = "",
        github_login: str = "",
        token_hash: str = "",
    ) -> Dict[str, Any]:
        now = utc_now()
        with self._lock:
            conn = self._connect()
            try:
                conn.execute(
                    """
                    INSERT INTO oauth_users (
                        provider, subject, email, name, avatar_url, github_login, token_hash, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(provider, subject) DO UPDATE SET
                        email = COALESCE(NULLIF(excluded.email, ''), oauth_users.email),
                        name = COALESCE(NULLIF(excluded.name, ''), oauth_users.name),
                        avatar_url = COALESCE(NULLIF(excluded.avatar_url, ''), oauth_users.avatar_url),
                        github_login = COALESCE(NULLIF(excluded.github_login, ''), oauth_users.github_login),
                        token_hash = COALESCE(NULLIF(excluded.token_hash, ''), oauth_users.token_hash),
                        updated_at = excluded.updated_at
                    """,
                    (provider, subject, email, name, avatar_url, github_login, token_hash, now),
                )
                conn.commit()
                row = conn.execute(
                    "SELECT * FROM oauth_users WHERE provider = ? AND subject = ?",
                    (provider, subject),
                ).fetchone()
                return dict(row) if row else {}
            finally:
                conn.close()

    def get_oauth_user_by_token_hash(self, provider: str, token_hash: str) -> Optional[Dict[str, Any]]:
        if not token_hash:
            return None
        with self._lock:
            conn = self._connect()
            try:
                row = conn.execute(
                    "SELECT * FROM oauth_users WHERE provider = ? AND token_hash = ?",
                    (provider, token_hash),
                ).fetchone()
                return dict(row) if row else None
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
