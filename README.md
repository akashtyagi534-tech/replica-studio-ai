# ForgePilot AI (v5.0.0)

Autonomous **11-Stage Clean-Room Software Factory** featuring custom **ForgePilot AI** hexagon-spark branding & adaptive Android launcher icons, **AntiGem-Style Detailed Execution Reports & Live GitHub APK Build Tracker**, **Voice Input (`🎤 Mic`) + Hindi/English Voice Read-Aloud (`🔊 Listen / Auto-Speak` via `flutter_tts`)**, **Smart Wallet Guard + Free Sandbox Mode (`₹0` during testing / template builds)**, **Zero-Server BYOK Mode** (**DeepSeek / Gemini / Claude / OpenAI / Groq** + direct phone-to-GitHub atomic pushes), **Installed Apps Quick-Strip & Local `.apk` Picker**, and **Owner Admin Console**.

Synthesizes all 11 methodologies from [replica-skill](https://github.com/Jakeschincariol/replica-skill):
`Recon → Architect → Design → Build → Backend → Test → Diff → Entrepreneur → Brand → Launch → Deploy`.

## What's New in v5.0.0

- **Complete Rebrand to `ForgePilot AI` + Custom Vector Brand Logo:** Updated Android launcher (`android:label="ForgePilot AI"`), custom adaptive hexagon-spark vector emblem in both the Flutter header (`ForgePilotLogoMark`) and Android launcher icons, Web manifest, and backend `/api/health`.
- **Smart Wallet Guard & `🆓 Free / Unlimited Sandbox Mode`:** Enabled ON by default in the Admin Console so **₹0** is deducted during testing. Even when Paid Mode is turned ON, template builds (`on_device_synthesizer` / `local_pro_engine`) and ZIP exports stay **₹0**, charging only once a real AI-generated build is pushed to GitHub.
- **AntiGem Detailed Changelog Reports & Live GitHub APK Build Tracker:** Every build/chat edit outputs exact created/updated files, flags missing AI/GitHub keys with a 1-tap **`⚙️ Add Keys Now`** chat button, and after pushing to GitHub shows a live **`📲 Check / Download Built APK`** card that checks workflow status & latest APK release assets.
- **Voice Input (`🎤 Mic`) + Voice Read-Aloud (`🔊 Listen / ⏹ Stop` + Auto-Speak):** Tap **`🔊 Listen`** on any Agent card (or toggle Auto-Speak beside the mic) to hear reports read aloud in English or Hindi (`flutter_tts`).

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
