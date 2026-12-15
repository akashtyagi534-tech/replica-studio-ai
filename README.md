# Replica Studio AI Pro (v3.0.0)

Autonomous **11-Stage Clean-Room Software Factory** featuring **Zero-Server BYOK Mode** (on-device **DeepSeek / Gemini / Claude / OpenAI / Groq** + direct phone-to-GitHub atomic pushes), optional **FastAPI + SQLite** cloud backend, **₹10 Per-App Build Wallet** (1 Free Trial, UPI QR + UTR, HMAC-signed Recharge Codes, optional Razorpay, & Owner Admin Console), and **Native Android Installed-App APK Extractor**.

Synthesizes all 11 methodologies from [replica-skill](https://github.com/Jakeschincariol/replica-skill):
`1. Recon` → `2. Architect` → `3. Design` → `4. Build` → `5. Backend` → `6. Test` → `7. Diff` → `8. Entrepreneur` → `9. Brand` → `10. Launch` → `11. Deploy`.

## Architecture

- **`backend/`**: FastAPI + SQLite + HTTPX + BeautifulSoup4 engine (`main.py`, `skills_engine.py`, `ai_router.py`, `github_pusher.py`, `pro_tools.py`, `database.py`).
- **`flutter_app/`**: Material 3 Executive Dark Glassmorphism Android & Web Studio (`com.kavach.replicastudio`, `v3.0.0+3`) with:
  - **Zero-Cost BYOK Direct Engine (`direct_studio_engine.dart`)**: Runs all 11 stages directly against the user's Gemini / DeepSeek keys and pushes directly to `api.github.com` when no Railway URL is configured.
  - **Native Installed-App Picker (`MainActivity.kt`)**: Uses `QUERY_ALL_PACKAGES` + `com.kavach.replicastudio/app_picker` to extract activities, permissions, and embedded HTTP/API endpoints from installed Android apps and launch the 11-stage agent automatically.
  - **₹10 Build Wallet & Owner Admin Panel**: Signed credit ledger, dynamic UPI QR + UTR verification, HMAC-signed `RPRO-...` recharge codes, optional Razorpay checkout, and OTA config sync (`FLAG_SECURE` permanently disabled).
- **`.github/workflows/build-apk.yml`**: Automated CI testing Python backend + building `arm64-v8a` release APK and publishing `Replica-Studio-AI-Pro-arm64.apk` under GitHub Releases.

## Key Backend Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /api/health` | Service status, loaded skills (`11`), active AI providers |
| `GET /api/ota/skills-manifest` | Over-the-Air 11-skill prompt & rules manifest sync |
| `GET /api/config/public` | Public ₹/trial pricing, UPI ID, Razorpay key, OTA banner/kill-switch & user wallet |
| `POST /api/wallet/submit-utr` | Submit UPI UTR reference for Admin approval |
| `POST /api/wallet/redeem-code` | Redeem DB or HMAC-signed `RPRO-...` recharge code |
| `POST /api/wallet/charge-build` | Deduct free trial or per-build INR fee |
| `POST /api/admin/update-config` | Owner Admin PIN-gated pricing, UPI, OTA banner & coupon generator |
| `POST /api/admin/approve-utr` | Owner Admin PIN-gated UTR approval/credit |
| `POST /api/recon` | Live URL HTML/DOM/color/form/API extractor + idea synthesizer |
| `POST /api/pipeline/run-stage` | Run or re-run any individual stage (`1..11`) |
| `POST /api/pipeline/run-all` | Execute the full 11-stage pipeline sequentially |
| `POST /api/github/push-project` | Create GitHub repo & push all files atomically with CI auto-injection |
| `POST /api/project/export-zip` | Export generated multi-file project as `.zip` |
