"""Core engine tests runnable on Python stdlib + httpx/pydantic without FastAPI."""

from __future__ import annotations

import asyncio
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

BACKEND_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if BACKEND_DIR not in sys.path:
    sys.path.insert(0, BACKEND_DIR)

from ai_router import active_providers, resolve_keys  # noqa: E402
from auth_oauth import (  # noqa: E402
    build_github_authorize_url,
    build_google_authorize_url,
    make_oauth_state,
    parse_oauth_state,
)
from database import StudioDatabase, generate_signed_coupon, parse_signed_coupon  # noqa: E402
from github_pusher import prepare_files_with_ci, push_project_to_github  # noqa: E402
from pro_tools import brand_sweep, contrast_audit, listing_lint, parity_audit  # noqa: E402
from skills_engine import (  # noqa: E402
    execute_stage,
    extract_html_snapshot,
    get_ota_skills_manifest,
)


class CoreEngineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False)
        self.tmp.close()
        self.db = StudioDatabase(db_path=self.tmp.name)

    def tearDown(self) -> None:
        if os.path.exists(self.tmp.name):
            os.remove(self.tmp.name)

    def test_ota_manifest_has_all_11_skills(self) -> None:
        manifest = get_ota_skills_manifest()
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

    def test_dom_and_api_extractor(self) -> None:
        html = """
        <!doctype html>
        <html>
          <head>
            <title>Calendly - Easy Scheduling</title>
            <meta name="description" content="Schedule meetings effortlessly." />
            <meta name="theme-color" content="#006bff" />
            <style>body { color: #0f172a; font-family: Inter, sans-serif; }</style>
          </head>
          <body>
            <header><nav><a href="/pricing">Pricing</a><a href="/features">Features</a></nav></header>
            <h1>Scheduling ahead</h1>
            <form action="/api/v1/signup" method="post">
              <input name="email" type="email" placeholder="Enter email" />
              <button type="submit">Get Started</button>
            </form>
            <script>fetch('/api/v1/availability').then(r => r.json());</script>
          </body>
        </html>
        """
        snap = extract_html_snapshot(html, "https://calendly.com")
        self.assertEqual(snap["domain"], "calendly.com")
        self.assertIn("#006bff", snap["color_tokens"])
        self.assertEqual(len(snap["forms"]), 1)
        self.assertIn("/api/v1/availability", snap["public_api_endpoints"])

    def test_end_to_end_11_stages_and_pro_audits(self) -> None:
        pid = "proj_test_01"
        self.db.upsert_project(
            project_id=pid,
            name="Calendly",
            repo_name="slotcraft-pro",
            target_url="https://calendly.com",
            app_idea="Scheduling links with SMS reminders and flat pricing",
            platform="web_fullstack",
            recon_data={
                "target_name": "Calendly",
                "dom_snapshot": {
                    "domain": "calendly.com",
                    "color_tokens": ["#006bff", "#0ae8f0"],
                    "navigation": [{"text": "Pricing", "href": "/pricing"}],
                },
            },
        )

        async def _run_all() -> None:
            for stage_num in range(1, 12):
                res = await execute_stage(self.db, pid, stage_num)
                self.assertEqual(res["stage_number"], stage_num)

        asyncio.run(_run_all())
        proj = self.db.get_project(pid)
        self.assertIsNotNone(proj)
        assert proj is not None
        self.assertEqual(proj["active_stage"], 11)
        self.assertEqual(len(proj["stages"]), 11)

        files = proj["files"]
        paths = {f["path"] for f in files}
        for expected in (
            "replica/recon.md",
            "replica/features.csv",
            "replica/schema.sql",
            "replica/design/tokens.json",
            "web/index.html",
            "backend/main.py",
            "replica/parity.md",
            "replica/fixes.md",
            "replica/brand.json",
            "replica/launch/listing.json",
            "replica/deploy.md",
        ):
            self.assertIn(expected, paths)

        sweep = brand_sweep(files, avoid=["Calendly"], domains=["calendly.com"], colors=["#006bff"])
        self.assertTrue(sweep["clean"], f"Expected clean brand sweep, got: {sweep['hits']}")

        last_audits = proj["stages"][-1]["structured_data"]["audits"]
        self.assertTrue(last_audits["contrast"]["passed"])
        self.assertTrue(last_audits["listing"]["passed"])
        self.assertGreaterEqual(last_audits["parity"]["feature_score"], 80.0)

        fixes_file = next(f for f in files if f["path"] == "replica/fixes.md")
        self.assertIn("Before vs After", fixes_file["content"])
        self.assertIn("5 Injected ForgePilot Pro Upgrades", fixes_file["content"])

    def test_ci_injection_and_pro_tools(self) -> None:
        prep = prepare_files_with_ci(
            [{"path": "flutter_app/lib/main.dart", "content": "void main() {}"}]
        )
        self.assertEqual(prep["stack_detected"], "flutter_android")
        self.assertIn(".github/workflows/build-apk.yml", prep["injected_files"])

        ca = contrast_audit(
            {
                "color": {"bg": "#0b1020", "text": "#f8fafc"},
                "pairs": [["text", "bg"]],
            }
        )
        self.assertTrue(ca["passed"])

        pa = parity_audit(
            "feature,area,priority,original,clone,notes\n"
            "Auth,core,must,yes,yes,\n"
            "Booking,core,must,yes,yes,\n"
        )
        self.assertEqual(pa["feature_score"], 100.0)
        self.assertTrue(pa["shippable"])

        ll = listing_lint(
            {
                "avoid": ["Calendly"],
                "google_play": {
                    "title": "SlotCraft Links",
                    "short_description": "Share booking links with zero per-seat pricing surprises.",
                    "full_description": "Clean scheduling for small teams.",
                },
            }
        )
        self.assertTrue(ll["passed"])

    def test_github_pusher_atomic_flow_mocked(self) -> None:
        responses = []

        class _FakeResp:
            def __init__(self, status_code: int, data: dict):
                self.status_code = status_code
                self._data = data
                self.text = str(data)

            def json(self) -> dict:
                return self._data

        class _FakeClient:
            def __init__(self, *args, **kwargs):
                pass

            async def __aenter__(self):
                return self

            async def __aexit__(self, *args):
                return False

            async def get(self, url: str):
                if url.endswith("/user"):
                    return _FakeResp(200, {"login": "akashtyagi534-tech"})
                if "/repos/akashtyagi534-tech/demo-repo/git/ref/heads/main" in url:
                    return _FakeResp(200, {"object": {"sha": "base_commit_sha"}})
                if "/repos/akashtyagi534-tech/demo-repo/git/commits/base_commit_sha" in url:
                    return _FakeResp(200, {"tree": {"sha": "base_tree_sha"}})
                if url.endswith("/repos/akashtyagi534-tech/demo-repo"):
                    return _FakeResp(404, {"message": "Not Found"})
                return _FakeResp(404, {})

            async def post(self, url: str, json=None):
                responses.append((url, json))
                if url.endswith("/user/repos"):
                    return _FakeResp(
                        201,
                        {
                            "default_branch": "main",
                            "html_url": "https://github.com/akashtyagi534-tech/demo-repo",
                        },
                    )
                if url.endswith("/git/blobs"):
                    return _FakeResp(201, {"sha": "blob_sha_1"})
                if url.endswith("/git/trees"):
                    return _FakeResp(201, {"sha": "new_tree_sha"})
                if url.endswith("/git/commits"):
                    return _FakeResp(201, {"sha": "new_commit_sha"})
                return _FakeResp(400, {})

            async def patch(self, url: str, json=None):
                responses.append((url, json))
                return _FakeResp(200, {"object": {"sha": "new_commit_sha"}})

        with patch("github_pusher.httpx.AsyncClient", _FakeClient):
            res = asyncio.run(
                push_project_to_github(
                    token="ghp_fake",
                    repo_name="demo-repo",
                    owner="akashtyagi534-tech",
                    files=[{"path": "web/index.html", "content": "<h1>Hello</h1>"}],
                )
            )
            self.assertTrue(res["ok"])
            self.assertEqual(res["commit_sha"], "new_commit_sha")
            self.assertIn("Dockerfile", res["injected_files"])

    def test_deepseek_key_resolution_and_wallet_lifecycle(self) -> None:
        resolved = resolve_keys({"deepseek": "ds-test-123", "gemini": "gm-test-456"})
        self.assertEqual(resolved["deepseek"], "ds-test-123")
        self.assertIn("deepseek", active_providers({"deepseek": "ds-test-123"}))

        uid = "device_test_01"
        wallet = self.db.get_or_create_wallet(uid)
        self.assertEqual(wallet["balance_inr"], 500)
        self.assertEqual(wallet["builds_available"], 50)
        self.assertTrue(self.db.get_public_config()["sandbox_free_mode"])

        # Sandbox Free Mode defaults ON: charging deducts ₹0
        s0 = self.db.charge_build(uid, used_real_ai=True)
        self.assertEqual(s0["charged_inr"], 0)
        self.assertTrue(s0["sandbox_free_mode"])
        self.assertEqual(s0["wallet"]["balance_inr"], 500)

        # Turn Sandbox Mode OFF -> template builds (used_real_ai=False) STILL deduct ₹0
        self.db.update_admin_config({"sandbox_free_mode": False})
        t0 = self.db.charge_build(uid, used_real_ai=False)
        self.assertEqual(t0["charged_inr"], 0)
        self.assertEqual(t0["wallet"]["balance_inr"], 500)

        # Real AI build when Sandbox Mode OFF deducts ₹10 from ₹500 welcome balance
        c1 = self.db.charge_build(uid, used_real_ai=True)
        self.assertFalse(c1["used_free_trial"])
        self.assertFalse(c1["sandbox_free_mode"])
        self.assertEqual(c1["charged_inr"], 10)
        self.assertEqual(c1["wallet"]["balance_inr"], 490)

        # Signed coupon generation & redemption
        code = generate_signed_coupon(50, "TEST50")
        self.assertEqual(parse_signed_coupon(code), 50)
        red = self.db.redeem_recharge_code(uid, code)
        self.assertEqual(red["credited_inr"], 50)
        self.assertEqual(red["wallet"]["balance_inr"], 540)

        # UTR submit & admin approve
        utr = self.db.submit_utr(uid, 100, "UTR123456789012")
        self.assertEqual(utr["status"], "pending")
        app_res = self.db.approve_utr(utr["request_id"], approve=True)
        self.assertEqual(app_res["wallet"]["balance_inr"], 640)

        # Admin switch to strict trial mode (0 welcome balance, 1 free trial)
        self.db.update_admin_config({"initial_balance_inr": 0, "free_trial_builds": 1})
        w2 = self.db.get_or_create_wallet("device_test_02")
        self.assertEqual(w2["balance_inr"], 0)
        self.assertEqual(w2["free_trials_left"], 1)
        t1 = self.db.charge_build("device_test_02")
        self.assertTrue(t1["used_free_trial"])
        with self.assertRaises(ValueError):
            self.db.charge_build("device_test_02")

        # Admin state listing (must not deadlock)
        state = self.db.list_admin_state()
        self.assertEqual(state["config"]["build_price_inr"], 10)
        self.assertEqual(len(state["utr_requests"]), 1)

    def test_oauth_state_urls_and_user_cache(self) -> None:
        st = make_oauth_state("forgepilot://oauth/google")
        self.assertEqual(parse_oauth_state(st, "forgepilot://oauth/fallback"), "forgepilot://oauth/google")
        # Tampered or open-redirect target rejects safely
        self.assertEqual(parse_oauth_state("bad.state", "forgepilot://oauth/google"), "forgepilot://oauth/google")

        user = self.db.upsert_oauth_user(
            provider="google",
            subject="sub_abc",
            email="user@gmail.com",
            name="Test User",
            token_hash="hash_xyz",
        )
        self.assertEqual(user["email"], "user@gmail.com")
        cached = self.db.get_oauth_user_by_token_hash("google", "hash_xyz")
        self.assertIsNotNone(cached)
        assert cached is not None
        self.assertEqual(cached["subject"], "sub_abc")

        with patch.dict(os.environ, {"GOOGLE_CLIENT_ID": "goog-cid", "GITHUB_CLIENT_ID": "gh-cid"}):
            g_url = build_google_authorize_url("https://api.example.com/api/auth/google/callback", "forgepilot://oauth/google")
            self.assertIn("accounts.google.com/o/oauth2/v2/auth", g_url)
            self.assertIn("goog-cid", g_url)

            gh_url = build_github_authorize_url("https://api.example.com/api/auth/github/callback", "forgepilot://oauth/github")
            self.assertIn("github.com/login/oauth/authorize", gh_url)
            self.assertIn("repo+workflow", gh_url)


if __name__ == "__main__":
    unittest.main()
