# ForgePilot AI (v5.3.0)

Autonomous **App Upgrader, 11-Stage Software Factory & 2-Way OTA Self-Updater** with **1-Click Google Sign-In Zero-Key AI Proxy** (`/api/ai/generate`), **1-Tap GitHub OAuth Repo & APK CI Connect**, custom **ForgePilot AI** hexagon-spark branding & adaptive Android launcher icons, **In-App GitHub Release APK Self-Updater (`FileProvider`)**, **Live GitHub `ota_manifest.json` Skills/Config Sync**, **Smart "Before vs After" App Upgrader Engine**, **Voice Input (`🎤`) + Hindi/English Read-Aloud (`🔊`)**, and **Free Sandbox Mode**.

Synthesizes all 11 methodologies from [replica-skill](https://github.com/Jakeschincariol/replica-skill):
`Recon → Architect → Design → Build → Backend → Test → Diff → Entrepreneur → Brand → Launch → Deploy`.

## What's New in v5.3.0

- **Zero-Key AI via Google Sign-In + Backend Proxy (`/api/ai/generate`):**
  - Tap **Sign in with Google** on startup or in the Vault drawer to authenticate via backend Google OAuth (`forgepilot://oauth/google` deep link).
  - Automatically routes stage & chat generation through `POST /api/ai/generate` using the server's configured `GEMINI_API_KEY`—no manual API key entry or "AI Key Missing" warnings for signed-in Google users.
  - Existing BYOK provider keys remain available under **`Advanced / Custom Key Override (Optional)`**.
- **1-Click GitHub OAuth & Auto-Repo Creation (`repo`, `workflow`):**
  - Replace manual PAT pasting with **Connect GitHub (1-Tap)** (OAuth Code Flow via `/api/auth/github/login` + deep link, plus GitHub Device Flow fallback).
  - Tapping **📤 Push to GitHub** automatically connects GitHub if needed, creates the repository if missing, pushes all files + CI APK workflow, and triggers GitHub Actions.
- **Preserved v5.2 Pro Capabilities:**
  - **2-Way OTA Live Sync & APK Self-Updater** (`ota_manifest.json` + `FileProvider`), **Smart App Upgrader (`⚡ Before vs After`)**, **Installed App & `.apk` Picker**, **`± View Diff`**, and **Voice Read-Aloud (`flutter_tts`)**.

## Key Backend Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /api/health` | Service status (`ForgePilot AI`), OAuth availability, loaded skills (`11`), active AI providers |
| `GET /api/auth/status` | Reports configured Google OAuth, GitHub OAuth/Device Flow & server AI proxy readiness |
| `GET /api/auth/google/login` & `/callback` | Google OAuth Code Flow redirecting to `forgepilot://oauth/google` |
| `POST /api/auth/google/verify` | Verify native Google ID token and cache session |
| `GET /api/auth/github/login` & `/callback` | GitHub OAuth (`repo`, `workflow`) redirecting to `forgepilot://oauth/github` |
| `POST /api/auth/github/device/start` & `/poll` | Serverless-friendly GitHub Device Flow fallback |
| `POST /api/ai/generate` | Authenticated Zero-Key Gemini proxy endpoint for signed-in Google users |
| `GET /api/ota/skills-manifest` | Over-the-Air 11-skill prompt & rules manifest sync |
| `GET /api/config/public` | Public Sandbox Mode, ₹/welcome balance/trial pricing, UPI ID, Razorpay key, OTA banner & user wallet |
| `POST /api/agent/chat` | Interactive follow-up agent edits to generated project files |
| `POST /api/wallet/submit-utr` | Submit UPI UTR reference for Admin approval |
| `POST /api/wallet/redeem-code` | Redeem DB or HMAC-signed `RPRO-...` recharge code |
| `POST /api/wallet/charge-build` | Smart Wallet Guard charge endpoint (`₹0` in Sandbox Mode or template runs) |
| `POST /api/admin/update-config` | Owner Admin PIN-gated Sandbox Mode toggle, pricing, welcome balance, UPI, OTA banner & coupon generator |
| `POST /api/admin/approve-utr` | Owner Admin PIN-gated UTR approval/credit |
| `POST /api/recon` | Live URL HTML/DOM/color/form/API extractor + idea synthesizer |
| `POST /api/pipeline/run-stage` | Run or re-run any individual stage (`1..11`) |
| `POST /api/pipeline/run-all` | Execute the full 11-stage pipeline sequentially |
| `POST /api/github/push-project` | Create GitHub repo & push all files atomically with CI auto-injection |
| `POST /api/project/export-zip` | Export generated multi-file project as `.zip` |
