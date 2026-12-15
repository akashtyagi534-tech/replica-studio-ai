# ForgePilot AI (v5.2.0)

Autonomous **App Upgrader, 11-Stage Software Factory & 2-Way OTA Self-Updater** featuring custom **ForgePilot AI** hexagon-spark branding & adaptive Android launcher icons, **In-App GitHub Release APK Self-Updater (`FileProvider`)**, **Live GitHub `ota_manifest.json` Skills/Config Sync**, **Smart "Before vs After" App Upgrader Engine**, **AntiGem Interactive Credential Setup (`Gemini` / `DeepSeek` / `GitHub` / `Railway` 1-Click Cloud Deploy)**, **File Diffs & GitHub Actions APK Tracker**, **Voice Input (`🎤`) + Hindi/English Read-Aloud (`🔊` via `flutter_tts`)**, and **Free Sandbox Mode**.

Synthesizes all 11 methodologies from [replica-skill](https://github.com/Jakeschincariol/replica-skill):
`Recon → Architect → Design → Build → Backend → Test → Diff → Entrepreneur → Brand → Launch → Deploy`.

## What's New in v5.2.0

- **2-Way Over-The-Air Live Sync + 1-Tap In-App APK Self-Updater:**
  - Syncs updated 11-stage rules and remote config live from [`ota_manifest.json`](ota_manifest.json) (and `/api/ota/skills-manifest`) via the top-bar **`🔄 Sync`** button or on launch.
  - Checks GitHub Releases `/latest` via `package_info_plus`, displays a glowing **`🚀 New Update Available (vX.X.X) — Tap to Update Now`** banner with live `0% → 100%` progress, and launches Android's native `FileProvider` APK installer directly (`REQUEST_INSTALL_PACKAGES`).
- **Smart App Upgrader & "Before vs After" Engine:**
  - Diagnoses UX bottlenecks, ads/paywall bloat, offline gaps & extra permissions in picked APKs/URLs, injects **5 Pro upgrades**, and posts a **"⚡ Before vs After: Why Your Upgraded App Is Better"** card right in the Agent Feed.
- **Interactive Credential Setup Wizard & 1-Click Railway Deploy:**
  - In-chat setup card with deep-links (`Get Free Key ↗`, `Create Token ↗`, `Get Railway Token ↗`), automatic token detection when pasted into chat (`ghp_...`, `AIza...`, `sk-...`, Railway UUID), GitHub `/user` verification, and Railway GraphQL provisioning (`🚄 Deploy to Railway`).
- **Live `± View Diff`, `View Code` & GitHub Actions APK Tracker:**
  - Single **`🚀 BUILD & UPGRADE APP (ALL 11 STAGES)`** CTA, inline **View Code / ± View Diff** modals on execution cards, and **`🔊 Listen` / Auto-Speak** (`flutter_tts`).

## Key Backend Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /api/health` | Service status (`ForgePilot AI`), loaded skills (`11`), active AI providers |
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
