# OTT Pulse India

Cross-platform mobile app (**Flutter** for **Google Pixel / Android** & **iPhone / iOS**) backed by a **FastAPI** service, **PostgreSQL**, **Redis** cache, and a **Watchmode + TMDB** catalog ingestion worker — tracking newly added movies and shows across India's top 6 streaming platforms.

## Supported OTT Platforms (India)

| Platform | Key | Deep Link / Web Fallback |
| --- | --- | --- |
| **Netflix** | `netflix` | Native scheme (`nflx://`) + Netflix IN |
| **JioHotstar** | `jiohotstar` | Native scheme (`hotstar://`) + Hotstar IN |
| **Amazon Prime Video** | `prime_video` | Native scheme (`aiv://`) + Prime Video |
| **Apple TV+** | `apple_tv` | Native scheme (`videos://`) + Apple TV+ IN |
| **ZEE5** | `zee5` | Native scheme (`zee5://`) + ZEE5 |
| **SonyLIV** | `sonyliv` | Native scheme (`sonyliv://`) + SonyLIV |

---

## Architecture

```mermaid
flowchart LR
    Mobile["Flutter App (Pixel & iPhone)\nRiverpod • Dio • Deep Links"] -->|REST JSON| API["FastAPI Service\n/v1/releases • /v1/platforms"]
    API --> Redis[("Redis Cache\n15m TTL")]
    API --> PG[("PostgreSQL 16\nReleases Catalog")]
    Worker["Sync Worker (Periodic / --once)"] -->|Upsert & Cache Bust| PG
    Worker --> Redis
    Worker -->|India Releases| Watchmode["Watchmode API"]
    Worker -->|Posters & Synopsis| TMDB["TMDB API"]
```

### Key Engineering Highlights
* **Cross-Platform Mobile (Pixel & iPhone):** Material 3 dark UI with multi-platform filter chips, language chips (`Hindi`, `English`, `Tamil`, `Telugu`, `Malayalam`, `Marathi`, `Kannada`, `Bengali`), content-type & time-window filters (`7d` / `30d` / `90d`), debounced search, infinite scroll pagination, and native OTT app deep-linking with web search fallback.
* **Resilient API & Caching:** FastAPI with `lifespan` startup, `psycopg` v3 PostgreSQL driver normalization, pooled Redis caching with graceful fallback if Redis is unavailable, offset/limit pagination, and secret-protected `POST /v1/sync/trigger`.
* **Automated Ingestion Worker:** Dynamically resolves India SVOD source IDs from Watchmode (filtering out TVOD rental stores), paginates newly added titles, normalizes ISO language codes, enriches posters/synopses from TMDB, and invalidates Redis keys on update.
* **DevOps & CI/CD:** Multi-container Docker Compose stack, non-root Cloud Run–ready `Dockerfile` (`$PORT`-aware with `HEALTHCHECK`), GitHub Actions CI (`pytest`, `docker build`, `flutter analyze`, `flutter test`), and Fastlane pipelines for Google Play Internal Testing & Apple TestFlight.

---

## Quick Start

### 1. Run the Backend Stack (Docker Compose)

```bash
cp backend/.env.example backend/.env
# Optional: add WATCHMODE_API_KEY and TMDB_API_KEY in backend/.env
# (When blank, the API auto-seeds sample India titles for all 6 OTT platforms.)
docker compose up --build
```

Verify the API:
* Health: `http://localhost:8000/v1/health`
* Releases: `http://localhost:8000/v1/releases?region=IN`
* Platforms: `http://localhost:8000/v1/platforms?region=IN`
* Swagger UI: `http://localhost:8000/docs`

Run backend tests locally:
```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
pytest -v
```

### 2. Run the Flutter App (Pixel & iPhone)

Generate the platform Gradle/Xcode wrapper files once (preserving `lib/`, `AndroidManifest.xml`, `network_security_config.xml`, and `Info.plist`):

```bash
cd mobile
flutter create --platforms=android,ios .
flutter pub get
flutter test
```

Run on each target:
* **iOS Simulator (iPhone):**
  ```bash
  flutter run --dart-define=API_BASE_URL=http://localhost:8000/v1
  ```
* **Android Emulator (Pixel):**
  ```bash
  flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/v1
  ```
* **Physical Pixel or iPhone on same Wi-Fi:**
  ```bash
  flutter run --dart-define=API_BASE_URL=http://<YOUR_MAC_LAN_IP>:8000/v1
  ```

---

## API Reference

| Method | Endpoint | Description |
| --- | --- | --- |
| `GET` | `/v1/health` | Service, PostgreSQL, and Redis health status |
| `GET` | `/v1/platforms` | Supported 6 OTT platforms with recent title counts |
| `GET` | `/v1/releases` | Paginated releases (`region`, `platforms`, `type`, `language`, `q`, `days`, `limit`, `offset`) |
| `POST` | `/v1/sync/trigger` | Triggers immediate sync (protected by `X-Sync-Secret` when `SYNC_TRIGGER_SECRET` is set) |

---

## CI/CD & Future GCP Hosting

* **GitHub Actions ([ci-cd.yml](.github/workflows/ci-cd.yml)):** Runs `backend-test`, `docker-build`, and `flutter-test` on every push/PR to `main`. Tagging a release (`v*`) triggers Play Store Internal Testing & Apple TestFlight uploads via Fastlane.
* **Planned GCP Architecture:**
  * **Cloud Run:** Hosts the stateless FastAPI container (`backend/Dockerfile` already binds to `$PORT`).
  * **Cloud SQL (PostgreSQL) & Memorystore (Redis):** Managed persistence and low-latency feed caching.
  * **Cloud Run Jobs + Cloud Scheduler:** Executes `python -m app.sync_worker --once` every 4 hours.
