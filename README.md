# Replica Studio AI Pro

Autonomous **11-Stage Clean-Room Software Factory** powered by **FastAPI + SQLite + Multi-AI Auto-Fallback + GitHub REST API v3** and a sleek **Flutter Dark Glassmorphism Studio** (`com.kavach.replicastudio`).

Synthesizes all 11 methodologies from [replica-skill](https://github.com/Jakeschincariol/replica-skill):
`1. Recon` → `2. Architect` → `3. Design` → `4. Build` → `5. Backend` → `6. Test` → `7. Diff` → `8. Entrepreneur` → `9. Brand` → `10. Launch` → `11. Deploy`.

## Architecture

- **`backend/`**: FastAPI + SQLite + HTTPX + BeautifulSoup4 engine (`main.py`, `skills_engine.py`, `ai_router.py`, `github_pusher.py`, `pro_tools.py`, `database.py`).
- **`flutter_app/`**: Material 3 Executive Dark Glassmorphism Android & Web Studio (`lib/main.dart`) with Voice-to-App (`speech_to_text`), Key Vault (`shared_preferences`), Code Tree/Editor, `webview_flutter` Live Preview, 1-Tap GitHub Auto-Pusher, and ZIP Exporter.
- **`.github/workflows/build-apk.yml`**: Automated CI testing Python backend + building `arm64-v8a` release APK and publishing to GitHub Releases.

## Key Backend Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /api/health` | Service status, loaded skills (`11`), active AI providers |
| `GET /api/ota/skills-manifest` | Over-the-Air 11-skill prompt & rules manifest sync |
| `POST /api/recon` | Live URL HTML/DOM/color/form/API extractor + idea synthesizer |
| `POST /api/pipeline/run-stage` | Run or re-run any individual stage (`1..11`) |
| `POST /api/pipeline/run-all` | Execute the full 11-stage pipeline sequentially |
| `POST /api/github/push-project` | Create GitHub repo & push all files atomically with CI auto-injection |
| `POST /api/project/export-zip` | Export generated multi-file project as `.zip` |

## Deploy Backend

- **Railway / Render**: `Dockerfile`, `railway.json`, and `render.yaml` are included at the repo root / `backend/`.
- **Local Dev**:
  ```bash
  cd backend
  pip install -r requirements.txt
  uvicorn main:app --host 0.0.0.0 --port 8000
  ```
