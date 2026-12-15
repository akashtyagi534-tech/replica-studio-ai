"""GitHub REST API v3 atomic multi-file repository creator and pusher."""

from __future__ import annotations

import asyncio
import base64
import os
import re
from typing import Any, Dict, List, Optional

import httpx


GITHUB_API = "https://api.github.com"

AUTO_FLUTTER_WORKFLOW = """name: Build Android APK

on:
  push:
    branches: [ main, master ]
  workflow_dispatch:

permissions:
  contents: write

jobs:
  build-apk:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: 'temurin'
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          flutter-version: '3.24.5'
          channel: 'stable'
      - name: Prepare & Build arm64 Release APK
        run: |
          if [ -d "flutter_app" ]; then cd flutter_app; fi
          if [ ! -d "android" ]; then
            flutter create --platforms=android .
          fi
          flutter pub get
          flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons
          mkdir -p ../dist_apk
          cp build/app/outputs/flutter-apk/app-release.apk ../dist_apk/app-arm64-v8a-release.apk
      - uses: softprops/action-gh-release@v2
        if: startsWith(github.ref, 'refs/heads/')
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
        with:
          tag_name: v1.0.${{ github.run_number }}
          name: Build v1.0.${{ github.run_number }}
          generate_release_notes: true
          files: dist_apk/app-arm64-v8a-release.apk
"""

AUTO_DOCKERFILE_PYTHON = """FROM python:3.12-slim
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PORT=8000
COPY . .
RUN if [ -f backend/requirements.txt ]; then pip install --no-cache-dir -r backend/requirements.txt; \\
    elif [ -f requirements.txt ]; then pip install --no-cache-dir -r requirements.txt; fi
EXPOSE 8000
CMD ["sh", "-c", "if [ -f backend/main.py ]; then cd backend && uvicorn main:app --host 0.0.0.0 --port ${PORT:-8000}; elif [ -f main.py ]; then uvicorn main:app --host 0.0.0.0 --port ${PORT:-8000}; else python3 -m http.server ${PORT:-8000} --directory web; fi"]
"""

AUTO_DOCKERFILE_WEB = """FROM nginx:alpine
COPY . /usr/share/nginx/html
EXPOSE 80
"""


def sanitize_repo_name(name: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9._-]+", "-", (name or "").strip()).strip("-.")
    return (cleaned or "replica-studio-generated-app")[:90]


def prepare_files_with_ci(files: List[Dict[str, str]]) -> Dict[str, Any]:
    """Ensure generated repository includes a ready-to-build CI workflow or Dockerfile."""
    file_map: Dict[str, str] = {}
    for item in files:
        path = (item.get("path") or "").lstrip("/").strip()
        if path:
            file_map[path] = item.get("content") or ""

    injected: List[str] = []
    paths_lower = [p.lower() for p in file_map]
    is_flutter = any(p.endswith(".dart") or p.endswith("pubspec.yaml") for p in paths_lower)
    is_python = any(p.endswith(".py") or p.endswith("requirements.txt") for p in paths_lower)

    if is_flutter:
        wf_path = ".github/workflows/build-apk.yml"
        if wf_path not in file_map:
            file_map[wf_path] = AUTO_FLUTTER_WORKFLOW
            injected.append(wf_path)
    else:
        if "Dockerfile" not in file_map and "backend/Dockerfile" not in file_map:
            file_map["Dockerfile"] = AUTO_DOCKERFILE_PYTHON if is_python else AUTO_DOCKERFILE_WEB
            injected.append("Dockerfile")

    return {
        "files": [{"path": k, "content": v} for k, v in sorted(file_map.items())],
        "injected_files": injected,
        "stack_detected": "flutter_android" if is_flutter else ("python_web" if is_python else "web_static"),
    }


def _gh_headers(token: str) -> Dict[str, str]:
    return {
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "ReplicaStudioAIPro/2.0",
    }


async def push_project_to_github(
    token: str,
    repo_name: str,
    files: List[Dict[str, str]],
    owner: Optional[str] = None,
    description: str = "Generated cleanly with Replica Studio AI Pro",
    private: bool = False,
    commit_message: str = "feat: push full Replica Studio AI Pro project",
) -> Dict[str, Any]:
    """Create or update a GitHub repo and push all files in one atomic commit."""
    tok = (token or os.environ.get("GITHUB_TOKEN") or "").strip()
    if not tok:
        raise ValueError("GitHub Personal Access Token is required.")

    clean_repo = sanitize_repo_name(repo_name)
    prepared = prepare_files_with_ci(files)
    all_files: List[Dict[str, str]] = prepared["files"]
    if not all_files:
        raise ValueError("No project files to push.")

    headers = _gh_headers(tok)
    async with httpx.AsyncClient(timeout=45.0, headers=headers) as client:
        # 1. Verify authenticated user
        user_resp = await client.get(f"{GITHUB_API}/user")
        if user_resp.status_code != 200:
            raise RuntimeError(f"GitHub auth failed ({user_resp.status_code}): {user_resp.text[:240]}")
        auth_login = user_resp.json().get("login") or "akashtyagi534-tech"
        target_owner = (owner or "").strip() or auth_login

        # 2. Check or create repository
        repo_resp = await client.get(f"{GITHUB_API}/repos/{target_owner}/{clean_repo}")
        created_repo = False
        if repo_resp.status_code == 404:
            create_payload = {
                "name": clean_repo,
                "description": description[:300],
                "private": private,
                "auto_init": True,
            }
            if target_owner.lower() != auth_login.lower():
                create_resp = await client.post(f"{GITHUB_API}/orgs/{target_owner}/repos", json=create_payload)
                if create_resp.status_code not in (200, 201):
                    # Fallback to personal account if target_owner isn't an org
                    create_resp = await client.post(f"{GITHUB_API}/user/repos", json=create_payload)
                    target_owner = auth_login
            else:
                create_resp = await client.post(f"{GITHUB_API}/user/repos", json=create_payload)
            if create_resp.status_code not in (200, 201):
                raise RuntimeError(
                    f"Failed to create repo {target_owner}/{clean_repo} "
                    f"({create_resp.status_code}): {create_resp.text[:300]}"
                )
            repo_data = create_resp.json()
            created_repo = True
        elif repo_resp.status_code == 200:
            repo_data = repo_resp.json()
        else:
            raise RuntimeError(f"GitHub repo lookup failed ({repo_resp.status_code}): {repo_resp.text[:240]}")

        default_branch = repo_data.get("default_branch") or "main"
        repo_html_url = repo_data.get("html_url") or f"https://github.com/{target_owner}/{clean_repo}"

        # 3. Ensure default branch ref exists (handles brand-new empty repos)
        ref_resp = await client.get(
            f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/ref/heads/{default_branch}"
        )
        if ref_resp.status_code in (404, 409):
            seed_b64 = base64.b64encode(f"# {clean_repo}\n\n{description}\n".encode("utf-8")).decode("ascii")
            seed_resp = await client.put(
                f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/contents/README.md",
                json={
                    "message": "chore: initialize repository",
                    "content": seed_b64,
                    "branch": default_branch,
                },
            )
            if seed_resp.status_code not in (200, 201):
                raise RuntimeError(f"Failed to initialize empty repo: {seed_resp.text[:240]}")
            ref_resp = await client.get(
                f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/ref/heads/{default_branch}"
            )

        if ref_resp.status_code != 200:
            raise RuntimeError(f"Failed to read branch ref {default_branch}: {ref_resp.text[:240]}")

        base_commit_sha = ref_resp.json()["object"]["sha"]
        commit_resp = await client.get(
            f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/commits/{base_commit_sha}"
        )
        if commit_resp.status_code != 200:
            raise RuntimeError(f"Failed to read base commit: {commit_resp.text[:240]}")
        base_tree_sha = commit_resp.json()["tree"]["sha"]

        # 4. Create blobs concurrently
        sem = asyncio.Semaphore(8)

        async def create_blob(item: Dict[str, str]) -> Dict[str, Any]:
            async with sem:
                raw_bytes = (item["content"] or "").encode("utf-8")
                b64_content = base64.b64encode(raw_bytes).decode("ascii")
                resp = await client.post(
                    f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/blobs",
                    json={"content": b64_content, "encoding": "base64"},
                )
                if resp.status_code not in (200, 201):
                    raise RuntimeError(f"Blob upload failed for {item['path']}: {resp.text[:200]}")
                return {
                    "path": item["path"],
                    "mode": "100644",
                    "type": "blob",
                    "sha": resp.json()["sha"],
                }

        tree_entries = await asyncio.gather(*(create_blob(f) for f in all_files))

        # 5. Create tree, commit, and update branch ref atomically
        tree_resp = await client.post(
            f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/trees",
            json={"base_tree": base_tree_sha, "tree": tree_entries},
        )
        if tree_resp.status_code not in (200, 201):
            raise RuntimeError(f"Failed to create git tree: {tree_resp.text[:240]}")
        new_tree_sha = tree_resp.json()["sha"]

        new_commit_resp = await client.post(
            f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/commits",
            json={
                "message": commit_message,
                "tree": new_tree_sha,
                "parents": [base_commit_sha],
            },
        )
        if new_commit_resp.status_code not in (200, 201):
            raise RuntimeError(f"Failed to create git commit: {new_commit_resp.text[:240]}")
        new_commit_sha = new_commit_resp.json()["sha"]

        patch_resp = await client.patch(
            f"{GITHUB_API}/repos/{target_owner}/{clean_repo}/git/refs/heads/{default_branch}",
            json={"sha": new_commit_sha, "force": False},
        )
        if patch_resp.status_code not in (200, 201):
            raise RuntimeError(f"Failed to update ref heads/{default_branch}: {patch_resp.text[:240]}")

    return {
        "ok": True,
        "owner": target_owner,
        "repo": clean_repo,
        "repo_url": repo_html_url,
        "actions_url": f"{repo_html_url}/actions",
        "branch": default_branch,
        "commit_sha": new_commit_sha,
        "created_repo": created_repo,
        "files_pushed": len(all_files),
        "injected_files": prepared["injected_files"],
        "stack_detected": prepared["stack_detected"],
    }
