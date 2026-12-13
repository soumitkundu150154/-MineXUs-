# 💞 MineXus — Real-Time Private Messaging for Two

MineXus is a minimal, private, real-time messaging application designed exclusively for two participants sharing one private conversation room.

- **`backend/`**: Python + FastAPI + SQLAlchemy + SQLite REST & authenticated WebSocket server (deployed to **Render**).
- **`frontend/`**: Flutter Web (Material 3) client with Light/Dark themes, in-memory session token access, REST history sync, and WebSocket real-time messaging (deployed to **Vercel**).

---

## 1. Architecture & Protocol

### REST vs. WebSockets
- **REST API (`/api/*`)** — Source of truth for health checks, participant verification, paginated history, and offline/reconnecting fallback:
  - `GET /api/health` — Backend & SQLite connectivity check.
  - `GET /api/participants` — Authorized room metadata and the two participants (`Authorization: Bearer <token>`).
  - `POST /api/messages` — Persist a message and broadcast `new_message` to active WebSocket connections.
  - `GET /api/messages?limit=50&before=<id|iso>` — Chronological message history (`limit` 1–100).
  - `GET /api/messages/{message_id}` — Single room message (`content: null` when soft-deleted).
  - `DELETE /api/messages/{message_id}` — Soft-delete own message and broadcast `message_deleted`.
- **WebSocket (`/ws`)** — Real-time message delivery, soft-deletion sync, keepalive `ping`/`pong`, and live online/offline presence tracking.

### WebSocket Security & Handshake
Tokens are **never** passed in URL query parameters, logged on the backend, or persisted in `SharedPreferences` / `localStorage`.
1. Server validates the WebSocket `Origin` header against `CORS_ORIGINS` / `CORS_ORIGIN_REGEX` (enforced strictly when `WS_REQUIRE_ORIGIN=true`).
2. Client connects (`ws://` locally, `wss://` in production) and sends its first frame within `WS_AUTH_TIMEOUT_SECONDS` (default `10s`):
   ```json
   {
     "type": "authenticate",
     "payload": { "token": "<PARTICIPANT_TOKEN>" }
   }
   ```
3. Server verifies the token using SHA-256 + `hmac.compare_digest` against `participants.token_hash`.
4. On success, server sends `authenticated`; on failure, timeout, untrusted origin, or connection-limit breach, server sends `authentication_failed` and closes (`1008`).

### WebSocket Event Protocol
- **Client → Server**: `authenticate`, `send_message`, `delete_message`, `ping`
- **Server → Client**: `authenticated`, `authentication_failed`, `new_message`, `message_deleted`, `presence_update`, `pong`, `error`

---

## 2. Environment Variables & Secret Management

### Backend Variables (`backend/.env.example`)
| Variable | Local Default | Production (Render) |
| --- | --- | --- |
| `APP_NAME` | `MineXus API` | `MineXus API` |
| `APP_ENV` | `development` | `production` |
| `APP_VERSION` | `0.1.0` | `0.1.0` |
| `DEBUG` | `true` | `false` (required) |
| `HOST` | `0.0.0.0` | `0.0.0.0` |
| `PORT` | `8001` | Provided by Render (`$PORT`) |
| `DATABASE_URL` / `SQLITE_DB_PATH` | `./data/minexus.db` | `SQLITE_DB_PATH=/var/data/minexus.db` |
| `CORS_ORIGINS` | `http://localhost:3000,...` | `https://YOUR-FRONTEND.vercel.app` |
| `CORS_ORIGIN_REGEX` | localhost regex | `""` (empty) |
| `WS_REQUIRE_ORIGIN` | `false` | `true` |
| `WS_AUTH_TIMEOUT_SECONDS` | `10` | `10` |
| `WS_MAX_PAYLOAD_BYTES` | `16384` | `16384` |
| `WS_MAX_CONNECTIONS_PER_PARTICIPANT` | `10` | `10` |
| `WS_MAX_INVALID_EVENTS` | `10` | `10` |
| `INITIAL_ROOM_NAME` | `MineXus Private Room` | Your private room name |
| `PARTICIPANT_1_NAME` / `PARTICIPANT_2_NAME` | `Participant 1` / `2` | Display names |
| `PARTICIPANT_1_TOKEN` / `PARTICIPANT_2_TOKEN` | Generated locally in `.env` | Unique secrets set in Render dashboard |

### Generating Strong Tokens
Generate two distinct tokens (never commit them or reuse dev tokens in production):
```bash
python -c "import secrets; print(secrets.token_urlsafe(32))"
```

### Rotating Participant Tokens Safely
On startup, `ensure_initial_room_and_participants` updates `participants.token_hash` for existing slots in two passes (avoiding `UNIQUE` collisions even if tokens are swapped) without modifying participant UUIDs, the room record, or historical messages:
1. Generate new token(s) with `secrets.token_urlsafe(32)`.
2. Update `PARTICIPANT_1_TOKEN` and/or `PARTICIPANT_2_TOKEN` in Render **Environment**.
3. Redeploy / restart the Render service; old tokens are immediately rejected (`401`) and new tokens take effect while preserving chat history.

---

## 3. Local Development & Testing

### Backend (`backend/`)
```bash
cd backend
python -m venv .venv
# Windows PowerShell: .\.venv\Scripts\Activate.ps1
# macOS / Linux:      source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env
# Add generated PARTICIPANT_1_TOKEN and PARTICIPANT_2_TOKEN to .env
uvicorn app.main:app --reload --host 0.0.0.0 --port 8001
```
Run backend tests (uses isolated temp SQLite DBs):
```bash
pytest -v
```

### Frontend (`frontend/`)
```bash
cd frontend
flutter pub get
flutter run -d chrome \
  --dart-define=API_BASE_URL=http://localhost:8001 \
  --dart-define=WS_BASE_URL=ws://localhost:8001
```
Run static analysis, tests, and production release build check:
```bash
flutter analyze
flutter test
flutter build web --release \
  --dart-define=API_BASE_URL=https://YOUR-BACKEND.onrender.com \
  --dart-define=WS_BASE_URL=wss://YOUR-BACKEND.onrender.com
```

---

## 4. Production Deployment Guide

### A. GitHub Repository Preparation
1. Initialize git (if not already initialized) and verify ignored files before staging:
   ```bash
   git init
   git status
   ```
2. Confirm **none** of these appear in `git status`: `backend/.env`, `backend/data/`, `*.db`, `backend/.venv/`, `frontend/build/`, `frontend/.dart_tool/`.
3. Commit and push to GitHub:
   ```bash
   git add .
   git commit -m "Prepare MineXus M1-M4 for production deployment"
   git branch -M main
   git remote add origin https://github.com/<your-username>/<your-repo>.git
   git push -u origin main
   ```

### B. Render (Backend + Persistent SQLite Disk)
A Blueprint is provided in `render.yaml` (`rootDir: backend`). You can use Blueprints or configure manually in the Render Dashboard:
1. Create a **New Web Service** connected to your GitHub repo.
2. **Root Directory**: `backend`
3. **Runtime**: `Python 3`
4. **Build Command**: `pip install -r requirements.txt`
5. **Start Command** *(must remain `--workers 1` because WebSocket presence & broadcasts are in-memory)*:
   ```bash
   uvicorn app.main:app --host 0.0.0.0 --port $PORT --workers 1 --proxy-headers --forwarded-allow-ips='*'
   ```
6. **Persistent Disk**: Add a disk mounted at `/var/data` (1 GB minimum). *(Note: Render persistent disks require a paid instance type such as Starter.)*
7. **Health Check Path**: `/api/health`
8. **Environment Variables**:
   - `APP_ENV=production`, `DEBUG=false`
   - `SQLITE_DB_PATH=/var/data/minexus.db`
   - `CORS_ORIGINS=https://YOUR-FRONTEND.vercel.app` *(set after Vercel deploy or update and redeploy)*
   - `CORS_ORIGIN_REGEX=` *(empty string)*
   - `WS_REQUIRE_ORIGIN=true`
   - `PARTICIPANT_1_TOKEN` & `PARTICIPANT_2_TOKEN` *(distinct secrets)*
9. Deploy and verify logs show startup, DB seeding/connection (`sqlite:////var/data/minexus.db`), and `GET /api/health` returning `200`.

### C. Vercel (Flutter Web Frontend)
`frontend/vercel.json` configures `outputDirectory: "build/web"`, SPA rewrites to `/index.html`, and security headers.
1. Generate the release bundle with your live Render URLs (**HTTPS** and **WSS**, no localhost):
   ```bash
   cd frontend
   flutter build web --release \
     --dart-define=API_BASE_URL=https://YOUR-BACKEND.onrender.com \
     --dart-define=WS_BASE_URL=wss://YOUR-BACKEND.onrender.com
   ```
2. Deploy `frontend/` via Vercel CLI (`npx vercel --prod` from `frontend/`), **or** import the GitHub repo in Vercel with **Root Directory = `frontend`**, **Output Directory = `build/web`**, and a Build Command that installs Flutter and runs the `flutter build web --release` command above (passing `API_BASE_URL` and `WS_BASE_URL` from Vercel Environment Variables).
3. Copy your Vercel production URL (`https://YOUR-FRONTEND.vercel.app`) into Render's `CORS_ORIGINS` env var and redeploy Render.

### D. Post-Deploy Verification Checklist
1. Open `https://YOUR-BACKEND.onrender.com/api/health` → confirm `200` and `"database": "connected"`.
2. Open `https://YOUR-FRONTEND.vercel.app` in Browser 1 (Participant 1 token) and Browser 2 / Incognito (Participant 2 token).
3. Confirm landing screen Backend Health shows **Connected** (`https://...`) and WS Target shows `wss://.../ws`.
4. Sign in with each participant token → confirm live Online/Offline presence updates.
5. Exchange messages, delete a message from one browser, and confirm real-time sync in the other.
6. Refresh both browsers and restart the Render service → confirm historical messages persist on `/var/data/minexus.db`.

---

## 5. Backup, Recovery & Troubleshooting

- **SQLite Backup & Recovery**: From a Render Shell on the web service, take a consistent online backup using SQLite's backup API:
  ```bash
  python -c "import sqlite3; src=sqlite3.connect('/var/data/minexus.db'); dst=sqlite3.connect('/var/data/minexus.backup.db'); src.backup(dst); dst.close(); src.close()"
  ```
  To restore, stop writes, replace `/var/data/minexus.db` with the verified backup, and restart the service.
- **CORS errors in browser**: Ensure `CORS_ORIGINS` on Render matches the exact Vercel URL (including `https://`, no trailing slash) and `APP_ENV=production` has no `*` wildcard.
- **WebSocket connection fails (`1008` / `invalid_origin`)**: Verify `WS_BASE_URL` uses `wss://` (not `ws://`), `CORS_ORIGINS` includes the exact Vercel origin, and Render's start command runs with `--workers 1 --proxy-headers`.
- **Messages lost after Render redeploy**: Confirm a Render Persistent Disk is attached at `/var/data` and `SQLITE_DB_PATH=/var/data/minexus.db` is set (never `./data/minexus.db` in production).
