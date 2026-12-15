# Replica Studio AI Pro (v4.0.0)

Autonomous **11-Stage Clean-Room Software Factory** featuring an **AntiGem-Style Interactive Agent Feed & Bottom Chat Composer**, **₹500 Free Welcome Balance (50 Free App Builds)**, **Zero-Server BYOK Mode** (**DeepSeek / Gemini / Claude / OpenAI / Groq** + direct phone-to-GitHub atomic pushes), **Installed Apps Quick-Strip & Local `.apk` Picker**, and **Owner Admin Console**.

Synthesizes all 11 methodologies from [replica-skill](https://github.com/Jakeschincariol/replica-skill):
`Recon → Architect → Design → Build → Backend → Test → Diff → Entrepreneur → Brand → Launch → Deploy`.

## What's New in v4.0.0

- **₹500 Free Welcome Balance (50 Free Builds):** Every new user (and upgraded local wallet) receives **₹500** automatically with zero paywall friction, while retaining `💰 Wallet` & `👑 Admin Panel` controls.
- **Installed Apps Quick-Strip + `📂 Pick APK` File Picker:** Extracts user-installed, Play Store, and sideloaded third-party APKs (`MainActivity.kt` `com.kavach.replicastudio/app_picker`) OR any `.apk` selected from device storage (`ACTION_OPEN_DOCUMENT`), then launches all 11 stages automatically.
- **1-Tap Autonomous Execution (Zero Cluttered Pills):** Removed manual 11-stage pills & per-stage buttons in favor of **`🚀 BUILD & CLONE APP (ALL 11 STAGES)`**.
- **AntiGem Interactive Agent Feed + Bottom Message Composer:** Chronological chat bubbles, expandable step-by-step tool cards (`✅ Stage 1/11 Recon`, `✅ Stage 4/11 Build`, etc.), live progress percentage, and a multi-line bottom chat composer (`Message Replica Agent...`) for follow-up edits via `/api/agent/chat` or on-device BYOK.

## Key Backend Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /api/health` | Service status, loaded skills (`11`), active AI providers |
| `GET /api/ota/skills-manifest` | Over-the-Air 11-skill prompt & rules manifest sync |
| `GET /api/config/public` | Public ₹/welcome balance/trial pricing, UPI ID, Razorpay key, OTA banner & user wallet |
| `POST /api/agent/chat` | Interactive follow-up agent edits to generated project files |
| `POST /api/wallet/submit-utr` | Submit UPI UTR reference for Admin approval |
| `POST /api/wallet/redeem-code` | Redeem DB or HMAC-signed `RPRO-...` recharge code |
| `POST /api/wallet/charge-build` | Deduct free trial or per-build INR fee |
| `POST /api/admin/update-config` | Owner Admin PIN-gated pricing, welcome balance, UPI, OTA banner & coupon generator |
| `POST /api/admin/approve-utr` | Owner Admin PIN-gated UTR approval/credit |
| `POST /api/recon` | Live URL HTML/DOM/color/form/API extractor + idea synthesizer |
| `POST /api/pipeline/run-stage` | Run or re-run any individual stage (`1..11`) |
| `POST /api/pipeline/run-all` | Execute the full 11-stage pipeline sequentially |
| `POST /api/github/push-project` | Create GitHub repo & push all files atomically with CI auto-injection |
| `POST /api/project/export-zip` | Export generated multi-file project as `.zip` |
