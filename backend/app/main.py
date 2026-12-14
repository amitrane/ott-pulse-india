from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
import logging
from typing import Any

from fastapi import Depends, FastAPI, Header, HTTPException, Query, status
from fastapi.middleware.cors import CORSMiddleware
import httpx
from sqlalchemy import desc, func, or_, select, text
from sqlalchemy.orm import Session

from app.cache import get_cached_json, invalidate_releases_cache, is_redis_healthy, set_cached_json
from app.config import settings
from app.database import Release, SessionLocal, init_db
from app.sync_worker import run_sync_once, seed_sample_releases

logger = logging.getLogger("ott_api")

SUPPORTED_PLATFORMS = [
    {"key": "netflix", "label": "Netflix"},
    {"key": "jiohotstar", "label": "JioHotstar"},
    {"key": "prime_video", "label": "Prime Video"},
    {"key": "apple_tv", "label": "Apple TV+"},
    {"key": "zee5", "label": "ZEE5"},
    {"key": "sonyliv", "label": "SonyLIV"},
]


@asynccontextmanager
async def lifespan(_: FastAPI):
    init_db()
    with SessionLocal() as db:
        has_any = db.execute(select(Release.id).limit(1)).first()
        if not has_any:
            seed_sample_releases(db)
    yield


app = FastAPI(title="OTT Pulse India API", version="1.1.0", lifespan=lifespan)

origins = [o.strip() for o in settings.cors_origins.split(",") if o.strip()] or ["*"]
app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def serialize_release(item: Release) -> dict[str, Any]:
    return {
        "id": str(item.id),
        "external_id": item.external_id,
        "tmdb_id": item.tmdb_id,
        "title": item.title,
        "type": item.content_type,
        "platform": item.platform,
        "region": item.region,
        "language": item.language,
        "synopsis": item.synopsis,
        "poster_url": item.poster_url,
        "web_url": item.web_url,
        "android_deep_link": item.android_deep_link,
        "ios_deep_link": item.ios_deep_link,
        "first_seen_at": item.first_seen_at.isoformat(),
    }


@app.get("/v1/health")
def health_check(db: Session = Depends(get_db)) -> dict[str, str]:
    db.execute(text("SELECT 1"))
    return {
        "status": "ok",
        "region": settings.default_region,
        "database": "ok",
        "redis": "ok" if is_redis_healthy() else "unavailable",
    }


@app.get("/v1/platforms")
def list_platforms(
    region: str = Query(default="IN"),
    days: int = Query(default=30, ge=1, le=365),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    cutoff = datetime.now(timezone.utc) - timedelta(days=days)
    counts_rows = db.execute(
        select(Release.platform, func.count(Release.id))
        .where(Release.region == region.upper(), Release.first_seen_at >= cutoff)
        .group_by(Release.platform)
    ).all()
    counts_map = {platform: int(count) for platform, count in counts_rows}
    return {
        "region": region.upper(),
        "platforms": [
            {**platform, "count": counts_map.get(platform["key"], 0)}
            for platform in SUPPORTED_PLATFORMS
        ],
    }


@app.get("/v1/releases")
def list_releases(
    region: str = Query(default="IN"),
    platforms: str | None = Query(default=None),
    content_type: str | None = Query(default=None, alias="type"),
    language: str | None = Query(default=None),
    q: str | None = Query(default=None, min_length=1, max_length=100),
    days: int = Query(default=30, ge=1, le=365),
    limit: int = Query(default=40, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    normalized_q = q.strip() if q else None
    normalized_lang = language.strip() if language else None
    cache_key = (
        f"releases:{region.upper()}:{platforms}:{content_type}:"
        f"{normalized_lang}:{normalized_q}:{days}:{limit}:{offset}"
    )

    cached = get_cached_json(cache_key)
    if cached is not None:
        return cached

    cutoff = datetime.now(timezone.utc) - timedelta(days=days)
    filters = [
        Release.region == region.upper(),
        Release.first_seen_at >= cutoff,
    ]

    if platforms:
        platform_list = [p.strip().lower() for p in platforms.split(",") if p.strip()]
        if platform_list:
            filters.append(Release.platform.in_(platform_list))

    if content_type in {"movie", "series"}:
        filters.append(Release.content_type == content_type)

    if normalized_lang:
        filters.append(Release.language.ilike(normalized_lang))

    if normalized_q:
        pattern = f"%{normalized_q}%"
        filters.append(or_(Release.title.ilike(pattern), Release.synopsis.ilike(pattern)))

    total = int(db.execute(select(func.count(Release.id)).where(*filters)).scalar_one())
    stmt = (
        select(Release)
        .where(*filters)
        .order_by(desc(Release.first_seen_at), desc(Release.id))
        .offset(offset)
        .limit(limit)
    )
    rows = db.execute(stmt).scalars().all()
    payload = {
        "region": region.upper(),
        "count": len(rows),
        "total": total,
        "limit": limit,
        "offset": offset,
        "has_more": (offset + len(rows)) < total,
        "items": [serialize_release(r) for r in rows],
    }

    set_cached_json(cache_key, payload, settings.cache_ttl_seconds)
    return payload


@app.post("/v1/sync/trigger")
def trigger_sync(
    x_sync_secret: str | None = Header(default=None),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    if settings.sync_trigger_secret and x_sync_secret != settings.sync_trigger_secret:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or missing X-Sync-Secret header",
        )
    try:
        inserted = run_sync_once(db)
    except httpx.HTTPStatusError as exc:
        logger.exception("Upstream API error during sync: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"Upstream Watchmode/TMDB API returned HTTP {exc.response.status_code}",
        ) from exc
    except Exception as exc:
        db.rollback()
        logger.exception("Catalog sync failed: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Sync failed: {type(exc).__name__}: {exc}",
        ) from exc
    invalidate_releases_cache()
    return {"status": "synced", "inserted": inserted}
