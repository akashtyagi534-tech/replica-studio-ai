"""Automated test suite for ForgePilot AI FastAPI backend."""

from __future__ import annotations

import io
import os
import sys
import tempfile
import unittest
import zipfile
from unittest.mock import AsyncMock, patch

BACKEND_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if BACKEND_DIR not in sys.path:
    sys.path.insert(0, BACKEND_DIR)

TEST_DB = os.path.join(tempfile.gettempdir(), "replica_studio_test.sqlite")
if os.path.exists(TEST_DB):
    os.remove(TEST_DB)
os.environ["REPLICA_DB_PATH"] = TEST_DB

from fastapi.testclient import TestClient  # noqa: E402
from main import app  # noqa: E402
from skills_engine import extract_html_snapshot  # noqa: E402
from github_pusher import prepare_files_with_ci  # noqa: E402


class BackendEngineTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.client = TestClient(app)

    def test_health_and_ota_manifest(self) -> None:
        r = self.client.get("/api/health")
        self.assertEqual(r.status_code, 200)
        data = r.json()
        self.assertEqual(data["status"], "ok")
        self.assertEqual(data["service"], "ForgePilot AI")
        self.assertEqual(data["version"], "5.3.0")
        self.assertEqual(data["loaded_skills"], 11)

        m = self.client.get("/api/ota/skills-manifest")
        self.assertEqual(m.status_code, 200)
        manifest = m.json()
        self.assertEqual(manifest["skill_count"], 11)
        keys = [s["key"] for s in manifest["skills"]]
        self.assertEqual(
            keys,
            [
                "recon",
                "architect",
                "design",
                "build",
                "backend",
                "test",
                "diff",
                "entrepreneur",
                "brand",
                "launch",
                "deploy",
            ],
        )

    def test_html_dom_and_api_extractor(self) -> None:
        sample_html = """
        <!doctype html>
        <html>
          <head>
            <title>AcmeBoard | Team Tasks</title>
            <meta name="description" content="Organize sprints fast." />
            <meta name="theme-color" content="#0066ff" />
            <style>body { color: #111827; font-family: Inter, sans-serif; }</style>
          </head>
          <body>
            <header><nav><a href="/pricing">Pricing</a><a href="/docs">Docs</a></nav></header>
            <h1>Ship faster</h1>
            <form action="/api/v1/signup" method="post">
              <input name="email" type="email" placeholder="Work email" />
              <button type="submit">Start Free</button>
            </form>
            <script>fetch('/api/v1/boards').then(r => r.json());</script>
          </body>
        </html>
        """
        snap = extract_html_snapshot(sample_html, "https://acmeboard.example.com")
        self.assertEqual(snap["title"], "AcmeBoard | Team Tasks")
        self.assertEqual(snap["domain"], "acmeboard.example.com")
        self.assertIn("#0066ff", snap["color_tokens"])
        self.assertIn("#111827", snap["color_tokens"])
        self.assertEqual(len(snap["forms"]), 1)
        self.assertIn("/api/v1/boards", snap["public_api_endpoints"])
        self.assertTrue(any(n["text"] == "Pricing" for n in snap["navigation"]))

    def test_full_11_stage_pipeline_and_zip_export(self) -> None:
        r = self.client.post(
            "/api/pipeline/run-all",
            json={
                "app_idea": "Lightweight client booking calendar with SMS reminders",
                "repo_name": "slotcraft-demo",
                "platform": "web_fullstack",
            },
        )
        self.assertEqual(r.status_code, 200)
        payload = r.json()
        self.assertTrue(payload["ok"])
        self.assertEqual(payload["stages_completed"], 11)
        project = payload["project"]
        self.assertEqual(project["active_stage"], 11)
        paths = {f["path"] for f in project["files"]}
        self.assertIn("replica/recon.md", paths)
        self.assertIn("replica/features.csv", paths)
        self.assertIn("replica/schema.sql", paths)
        self.assertIn("replica/design/tokens.json", paths)
        self.assertIn("web/index.html", paths)
        self.assertIn("backend/main.py", paths)
        self.assertIn("replica/brand.json", paths)
        self.assertIn("replica/launch/listing.json", paths)
        self.assertIn("replica/deploy.md", paths)

        audits = payload["audits"]
        self.assertTrue(audits["contrast"]["passed"])
        self.assertTrue(audits["listing"]["passed"])
        self.assertGreaterEqual(audits["parity"]["feature_score"], 80.0)

        # Export ZIP
        z = self.client.post("/api/project/export-zip", json={"project_id": payload["project_id"]})
        self.assertEqual(z.status_code, 200)
        self.assertEqual(z.headers["content-type"], "application/zip")
        zf = zipfile.ZipFile(io.BytesIO(z.content))
        names = zf.namelist()
        self.assertTrue(any(n.endswith("web/index.html") for n in names))
        self.assertTrue(any(n.endswith("replica/deploy.md") for n in names))

    def test_single_stage_run_and_ci_injection(self) -> None:
        r1 = self.client.post(
            "/api/recon",
            json={"app_idea": "Invoice tracker for freelancers", "repo_name": "billpulse"},
        )
        self.assertEqual(r1.status_code, 200)
        pid = r1.json()["project_id"]

        r2 = self.client.post(
            "/api/pipeline/run-stage",
            json={"project_id": pid, "stage": "design"},
        )
        self.assertEqual(r2.status_code, 200)
        self.assertEqual(r2.json()["stage_key"], "design")
        self.assertTrue(r2.json()["audits"]["contrast"]["passed"])

        # CI injection detection
        flutter_prep = prepare_files_with_ci(
            [{"path": "lib/main.dart", "content": "void main() {}"}]
        )
        self.assertEqual(flutter_prep["stack_detected"], "flutter_android")
        self.assertIn(".github/workflows/build-apk.yml", flutter_prep["injected_files"])

        py_prep = prepare_files_with_ci(
            [{"path": "backend/main.py", "content": "print(1)"}]
        )
        self.assertEqual(py_prep["stack_detected"], "python_web")
        self.assertIn("Dockerfile", py_prep["injected_files"])

    def test_github_push_endpoint_mocked(self) -> None:
        mock_res = {
            "ok": True,
            "owner": "akashtyagi534-tech",
            "repo": "demo-app",
            "repo_url": "https://github.com/akashtyagi534-tech/demo-app",
            "actions_url": "https://github.com/akashtyagi534-tech/demo-app/actions",
            "branch": "main",
            "commit_sha": "abc1234",
            "created_repo": True,
            "files_pushed": 2,
            "injected_files": ["Dockerfile"],
            "stack_detected": "web_static",
        }
        with patch("main.push_project_to_github", new=AsyncMock(return_value=mock_res)):
            resp = self.client.post(
                "/api/github/push-project",
                json={
                    "github_token": "ghp_testtoken",
                    "repo_name": "demo-app",
                    "owner": "akashtyagi534-tech",
                    "files": [{"path": "web/index.html", "content": "<h1>Hi</h1>"}],
                },
            )
            self.assertEqual(resp.status_code, 200)
            self.assertEqual(resp.json()["repo_url"], "https://github.com/akashtyagi534-tech/demo-app")

    def test_wallet_public_config_and_admin_endpoints(self) -> None:
        cfg_resp = self.client.get("/api/config/public?user_id=api_user_1")
        self.assertEqual(cfg_resp.status_code, 200)
        cfg_data = cfg_resp.json()
        self.assertEqual(cfg_data["config"]["build_price_inr"], 10)
        self.assertEqual(cfg_data["config"]["initial_balance_inr"], 500)
        self.assertTrue(cfg_data["config"]["sandbox_free_mode"])
        self.assertEqual(cfg_data["wallet"]["balance_inr"], 500)
        self.assertEqual(cfg_data["wallet"]["builds_available"], 50)

        # Sandbox Free Mode ON by default -> ₹0 charged
        b0 = self.client.post("/api/wallet/charge-build", json={"user_id": "api_user_1", "used_real_ai": True})
        self.assertEqual(b0.status_code, 200)
        self.assertEqual(b0.json()["charged_inr"], 0)
        self.assertEqual(b0.json()["wallet"]["balance_inr"], 500)

        # Unauthorized admin call returns 403
        bad_admin = self.client.post(
            "/api/admin/update-config",
            json={"admin_pin": "wrong-pin", "build_price_inr": 25},
        )
        self.assertEqual(bad_admin.status_code, 403)

        # Valid admin update (turn Sandbox OFF) + generate recharge code
        upd = self.client.post(
            "/api/admin/update-config",
            json={
                "admin_pin": "ReplicaAdmin2026",
                "build_price_inr": 10,
                "initial_balance_inr": 500,
                "sandbox_free_mode": False,
                "upi_id": "owner@okaxis",
                "create_code_amount_inr": 100,
                "create_code_max_uses": 3,
            },
        )
        self.assertEqual(upd.status_code, 200)
        code = upd.json()["created_code"]["code"]

        # Redeem code (500 + 100 = 600)
        red = self.client.post(
            "/api/wallet/redeem-code",
            json={"user_id": "api_user_1", "code": code},
        )
        self.assertEqual(red.status_code, 200)
        self.assertEqual(red.json()["wallet"]["balance_inr"], 600)

        # Submit UTR + Admin approve (600 + 50 = 650)
        sub = self.client.post(
            "/api/wallet/submit-utr",
            json={"user_id": "api_user_1", "amount_inr": 50, "utr_ref": "412345678901"},
        )
        self.assertEqual(sub.status_code, 200)
        req_id = sub.json()["request_id"]

        appr = self.client.post(
            "/api/admin/approve-utr",
            json={"admin_pin": "ReplicaAdmin2026", "utr_id_or_ref": req_id, "approve": True},
        )
        self.assertEqual(appr.status_code, 200)
        self.assertEqual(appr.json()["wallet"]["balance_inr"], 650)

        # Template build (used_real_ai=False) charges ₹0 even when Sandbox Mode is OFF
        bt = self.client.post("/api/wallet/charge-build", json={"user_id": "api_user_1", "used_real_ai": False})
        self.assertEqual(bt.status_code, 200)
        self.assertEqual(bt.json()["charged_inr"], 0)
        self.assertEqual(bt.json()["wallet"]["balance_inr"], 650)

        # Charge ₹10 build when real AI + Sandbox OFF (650 - 10 = 640)
        b1 = self.client.post("/api/wallet/charge-build", json={"user_id": "api_user_1", "used_real_ai": True})
        self.assertEqual(b1.status_code, 200)
        self.assertEqual(b1.json()["charged_inr"], 10)
        self.assertEqual(b1.json()["wallet"]["balance_inr"], 640)

        # Interactive agent chat follow-up edit
        chat = self.client.post(
            "/api/agent/chat",
            json={
                "message": "Add dark mode badge",
                "files": [{"path": "web/index.html", "content": "<html><body><h1>App</h1></body></html>"}],
            },
        )
        self.assertEqual(chat.status_code, 200)
        self.assertTrue(chat.json()["ok"])
        self.assertEqual(len(chat.json()["updated_files"]), 1)

    def test_oauth_status_proxy_and_callbacks(self) -> None:
        st = self.client.get("/api/auth/status")
        self.assertEqual(st.status_code, 200)
        self.assertTrue(st.json()["ok"])

        # Unauthenticated proxy request without BYOK keys rejects cleanly with 401
        unauth = self.client.post(
            "/api/ai/generate",
            json={"system_prompt": "sys", "user_prompt": "usr"},
        )
        self.assertEqual(unauth.status_code, 401)

        # Authenticated via Google ID token + mocked server proxy generation succeeds
        mock_user = {"email": "dev@example.com", "name": "Dev User", "subject": "sub_123"}
        mock_gen = {
            "ok": True,
            "provider": "gemini",
            "model": "gemini-2.5-flash",
            "payload": {"summary": "Generated cleanly"},
            "attempts": [{"provider": "gemini", "status": "ok"}],
        }
        with patch("main.verify_google_id_token", new=AsyncMock(return_value=mock_user)), patch(
            "main.generate_with_fallback", new=AsyncMock(return_value=mock_gen)
        ):
            authed = self.client.post(
                "/api/ai/generate",
                headers={"Authorization": "Bearer fake_google_id_token"},
                json={"system_prompt": "sys", "user_prompt": "usr"},
            )
            self.assertEqual(authed.status_code, 200)
            body = authed.json()
            self.assertTrue(body["ok"])
            self.assertEqual(body["provider"], "gemini")
            self.assertEqual(body["authenticated_email"], "dev@example.com")

        # Mocked GitHub OAuth callback renders forgepilot://oauth/github redirect page
        gh_res = {
            "access_token": "gho_oauth_123",
            "login": "akashtyagi534-tech",
            "name": "Akash",
            "avatar_url": "https://example.com/a.png",
        }
        with patch("main.exchange_github_code", new=AsyncMock(return_value=gh_res)):
            cb = self.client.get("/api/auth/github/callback?code=abc123")
            self.assertEqual(cb.status_code, 200)
            self.assertIn("forgepilot://oauth/github", cb.text)
            self.assertIn("gho_oauth_123", cb.text)


if __name__ == "__main__":
    unittest.main()
