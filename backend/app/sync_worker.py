import argparse
from datetime import datetime, timedelta, timezone
import logging
import time
from typing import Any
from urllib.parse import quote_plus

import httpx
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.cache import invalidate_releases_cache
from app.config import settings
from app.database import Release, SessionLocal, init_db

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger("ott_sync_worker")

WATCHMODE_BASE = "https://api.watchmode.com/v1"
TMDB_BASE = "https://api.themoviedb.org/3"
TMDB_IMG_BASE = "https://image.tmdb.org/t/p/w500"

# Canonical platform keys matched dynamically against Watchmode /v1/sources/
PLATFORM_NAME_MATCHERS: dict[str, tuple[str, ...]] = {
    "netflix": ("netflix",),
    "jiohotstar": ("jiohotstar", "disney+ hotstar", "hotstar", "jiocinema"),
    "prime_video": ("amazon prime", "prime video"),
    "apple_tv": ("apple tv+", "apple tv plus"),
    "zee5": ("zee5",),
    "sonyliv": ("sonyliv", "sony liv"),
}

LANGUAGE_NAMES: dict[str, str] = {
    "hi": "Hindi",
    "en": "English",
    "ta": "Tamil",
    "te": "Telugu",
    "ml": "Malayalam",
    "kn": "Kannada",
    "mr": "Marathi",
    "bn": "Bengali",
    "pa": "Punjabi",
    "gu": "Gujarati",
    "or": "Odia",
    "as": "Assamese",
    "ko": "Korean",
    "ja": "Japanese",
    "es": "Spanish",
    "fr": "French",
}

PLATFORM_SEARCH_FALLBACKS: dict[str, str] = {
    "netflix": "https://www.netflix.com/search?q={q}",
    "jiohotstar": "https://www.hotstar.com/in/explore?search_query={q}",
    "prime_video": "https://www.primevideo.com/search/ref=atv_nb_sr?phrase={q}",
    "apple_tv": "https://tv.apple.com/in/search?term={q}",
    "zee5": "https://www.zee5.com/search?q={q}",
    "sonyliv": "https://www.sonyliv.com/search?searchTerm={q}",
}


def normalize_language(raw: str | None) -> str:
    """Converts Watchmode ISO codes (e.g. 'hi') into readable language names."""
    if not raw:
        return "Hindi"
    cleaned = raw.strip()
    if not cleaned:
        return "Hindi"
    lowered = cleaned.lower()
    if lowered in LANGUAGE_NAMES:
        return LANGUAGE_NAMES[lowered]
    label = cleaned.title() if len(cleaned) > 2 else cleaned.upper()
    return label[:64]


def build_fallback_web_url(platform: str, title: str) -> str:
    template = PLATFORM_SEARCH_FALLBACKS.get(platform)
    if not template:
        return "https://www.justwatch.com/in"
    return template.format(q=quote_plus(title or ""))


def parse_release_datetime(raw_date: str | None, fallback: datetime) -> datetime:
    if not raw_date:
        return fallback
    try:
        parsed = datetime.fromisoformat(raw_date.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed
    except ValueError:
        return fallback


def resolve_india_source_ids(client: httpx.Client, api_key: str) -> dict[int, str]:
    """Dynamically resolves India Watchmode SVOD source IDs for the 6 target OTT platforms."""
    resp = client.get(f"{WATCHMODE_BASE}/sources/", params={"apiKey": api_key, "regions": settings.default_region})
    resp.raise_for_status()
    mapping: dict[int, str] = {}
    for src in resp.json():
        name = str(src.get("name", "")).lower()
        src_type = str(src.get("type", "")).lower()
        src_id = src.get("id")
        if not isinstance(src_id, int):
            continue
        # Skip TVOD purchase/rental stores when matching SVOD subscriptions
        if src_type in {"purchase", "tve"} and "apple tv+" not in name:
            continue
        for canonical, keywords in PLATFORM_NAME_MATCHERS.items():
            if any(k in name for k in keywords):
                mapping[src_id] = canonical
                break
        else:
            if name == "apple tv" and src_type == "sub":
                mapping[src_id] = "apple_tv"
    return mapping


def fetch_tmdb_metadata(client: httpx.Client, tmdb_id: str | None, content_type: str) -> tuple[str, str]:
    """Optionally enriches poster URL and synopsis from TMDB."""
    if not settings.tmdb_api_key or not tmdb_id:
        return "", ""
    media = "tv" if content_type == "series" else "movie"
    try:
        resp = client.get(
            f"{TMDB_BASE}/{media}/{tmdb_id}",
            params={"api_key": settings.tmdb_api_key},
            timeout=5.0,
        )
        if resp.status_code != 200:
            return "", ""
        data = resp.json()
        poster_path = data.get("poster_path") or ""
        poster = f"{TMDB_IMG_BASE}{poster_path}" if poster_path else ""
        overview = (data.get("overview") or "").strip()
        return poster, overview
    except Exception:
        return "", ""


def run_sync_once(db: Session, max_pages: int = 3, max_tmdb_lookups: int = 40) -> int:
    """Fetches newly added India titles from Watchmode and upserts into PostgreSQL."""
    if not settings.watchmode_api_key:
        logger.info("WATCHMODE_API_KEY not configured; skipping live API sync.")
        return 0

    inserted = 0
    updated = 0
    tmdb_lookups = 0
    tmdb_cache: dict[tuple[str, str], tuple[str, str]] = {}
    seen_keys: set[tuple[str, str]] = set()

    def get_tmdb_cached(client: httpx.Client, tmdb_id: str | None, content_type: str) -> tuple[str, str]:
        nonlocal tmdb_lookups
        if not settings.tmdb_api_key or not tmdb_id:
            return "", ""
        cache_key = (tmdb_id, content_type)
        if cache_key in tmdb_cache:
            return tmdb_cache[cache_key]
        if tmdb_lookups >= max_tmdb_lookups:
            return "", ""
        tmdb_lookups += 1
        result = fetch_tmdb_metadata(client, tmdb_id, content_type)
        tmdb_cache[cache_key] = result
        return result

    with httpx.Client(timeout=20.0) as client:
        source_map = resolve_india_source_ids(client, settings.watchmode_api_key)
        if not source_map:
            logger.warning("No matching India OTT source IDs returned by Watchmode.")
            return 0

        source_ids_csv = ",".join(str(sid) for sid in source_map.keys())
        now = datetime.now(timezone.utc)

        for page in range(1, max_pages + 1):
            releases_resp = client.get(
                f"{WATCHMODE_BASE}/releases/",
                params={
                    "apiKey": settings.watchmode_api_key,
                    "regions": settings.default_region,
                    "source_ids": source_ids_csv,
                    "limit": 100,
                    "page": page,
                },
            )
            releases_resp.raise_for_status()
            payload = releases_resp.json()
            releases: list[dict[str, Any]] = payload.get("releases", []) if isinstance(payload, dict) else []
            if not releases:
                break

            page_new_items = 0
            for item in releases:
                ext_id = str(item.get("id", "")).strip()[:64]
                source_id = item.get("source_id")
                platform = source_map.get(source_id)
                if not ext_id or not platform:
                    continue

                dedupe_key = (ext_id, platform)
                if dedupe_key in seen_keys:
                    continue
                seen_keys.add(dedupe_key)
                page_new_items += 1

                raw_type = str(item.get("type", "movie")).lower()
                content_type = "series" if "tv" in raw_type or "series" in raw_type else "movie"
                tmdb_id = str(item.get("tmdb_id"))[:64] if item.get("tmdb_id") else None
                title = (item.get("title") or "Untitled").strip()[:255]
                poster_url = (item.get("poster_url") or "").strip()
                synopsis = ""

                existing = db.execute(
                    select(Release).where(
                        Release.external_id == ext_id,
                        Release.platform == platform,
                    )
                ).scalar_one_or_none()

                if existing:
                    existing.updated_at = now
                    if (not existing.poster_url or not existing.synopsis) and settings.tmdb_api_key and tmdb_id:
                        tmdb_poster, tmdb_overview = get_tmdb_cached(client, tmdb_id, content_type)
                        if not existing.poster_url and tmdb_poster:
                            existing.poster_url = tmdb_poster
                        if not existing.synopsis and tmdb_overview:
                            existing.synopsis = tmdb_overview
                    if not existing.android_deep_link and item.get("source_android_url"):
                        existing.android_deep_link = item.get("source_android_url")
                    if not existing.ios_deep_link and item.get("source_ios_url"):
                        existing.ios_deep_link = item.get("source_ios_url")
                    updated += 1
                    continue

                if (not poster_url or not synopsis) and settings.tmdb_api_key and tmdb_id:
                    tmdb_poster, tmdb_overview = get_tmdb_cached(client, tmdb_id, content_type)
                    if not poster_url:
                        poster_url = tmdb_poster
                    synopsis = tmdb_overview

                first_seen = parse_release_datetime(item.get("source_release_date"), now)
                web_url = (item.get("source_web_url") or "").strip() or build_fallback_web_url(platform, title)

                row = Release(
                    external_id=ext_id,
                    tmdb_id=tmdb_id,
                    title=title,
                    content_type=content_type,
                    platform=platform,
                    region=settings.default_region.upper()[:8],
                    language=normalize_language(item.get("original_language")),
                    synopsis=synopsis,
                    poster_url=poster_url,
                    web_url=web_url,
                    android_deep_link=item.get("source_android_url"),
                    ios_deep_link=item.get("source_ios_url"),
                    first_seen_at=first_seen,
                    updated_at=now,
                )
                db.add(row)
                inserted += 1

            # Stop early if Watchmode returned fewer than limit or repeated the exact same page
            if len(releases) < 100 or page_new_items == 0:
                break

        if inserted > 0:
            # Remove sample placeholder entries once real catalog entries arrive
            db.execute(delete(Release).where(Release.external_id.like("sample-%")))

        db.commit()

    if inserted > 0 or updated > 0:
        invalidate_releases_cache()

    logger.info("Sync completed: %d inserted, %d updated.", inserted, updated)
    return inserted


def seed_sample_releases(db: Session) -> None:
    """Seeds sample items across all 6 platforms so local UI testing works before adding API keys."""
    now = datetime.now(timezone.utc)
    samples = [
        ("sample-nf-1", "Sample Thriller (Netflix)", "series", "netflix", "Hindi", "https://www.netflix.com/in/"),
        ("sample-jh-1", "Sample Cricket Doc (JioHotstar)", "series", "jiohotstar", "Hindi", "https://www.hotstar.com/in"),
        ("sample-pv-1", "Sample Action Film (Prime Video)", "movie", "prime_video", "Tamil", "https://www.primevideo.com/"),
        ("sample-atv-1", "Sample Sci-Fi Drama (Apple TV+)", "series", "apple_tv", "English", "https://tv.apple.com/in"),
        ("sample-z5-1", "Sample Crime Drama (ZEE5)", "movie", "zee5", "Marathi", "https://www.zee5.com/"),
        ("sample-sl-1", "Sample Biopic Series (SonyLIV)", "series", "sonyliv", "Hindi", "https://www.sonyliv.com/"),
    ]
    for idx, (ext_id, title, ctype, platform, lang, web_url) in enumerate(samples):
        db.add(
            Release(
                external_id=ext_id,
                title=title,
                content_type=ctype,
                platform=platform,
                region="IN",
                language=lang,
                synopsis="Sample catalog entry. Add WATCHMODE_API_KEY in backend/.env to sync live India releases.",
                poster_url="",
                web_url=web_url,
                first_seen_at=now - timedelta(hours=idx * 3),
                updated_at=now,
            )
        )
    db.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description="OTT Pulse India catalog sync worker")
    parser.add_argument("--once", action="store_true", help="Run a single sync pass and exit (for Cloud Run Jobs).")
    args = parser.parse_args()

    init_db()
    if args.once:
        with SessionLocal() as db:
            run_sync_once(db)
        return

    interval_seconds = max(1, settings.sync_interval_hours) * 3600
    while True:
        with SessionLocal() as db:
            try:
                run_sync_once(db)
            except Exception as exc:
                logger.exception("Sync failed: %s", exc)
        time.sleep(interval_seconds)


if __name__ == "__main__":
    main()
