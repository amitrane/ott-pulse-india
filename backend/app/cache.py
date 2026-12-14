from functools import lru_cache
import json
import logging
from typing import Any
import redis

from app.config import settings

logger = logging.getLogger("ott_cache")


@lru_cache(maxsize=1)
def get_redis_client() -> redis.Redis | None:
    """Returns a pooled Redis client, or None if Redis URL is invalid."""
    if not settings.redis_url:
        return None
    try:
        return redis.Redis.from_url(
            settings.redis_url,
            decode_responses=True,
            socket_connect_timeout=2,
            socket_timeout=2,
        )
    except Exception as exc:
        logger.debug("Redis client initialization failed: %s", exc)
        return None


def get_cached_json(key: str) -> dict[str, Any] | None:
    client = get_redis_client()
    if not client:
        return None
    try:
        cached = client.get(key)
        return json.loads(cached) if cached else None
    except Exception as exc:
        logger.debug("Redis cache read skipped: %s", exc)
        return None


def set_cached_json(key: str, payload: dict[str, Any], ttl_seconds: int) -> None:
    client = get_redis_client()
    if not client:
        return
    try:
        client.setex(key, ttl_seconds, json.dumps(payload))
    except Exception as exc:
        logger.debug("Redis cache write skipped: %s", exc)


def invalidate_releases_cache() -> int:
    client = get_redis_client()
    if not client:
        return 0
    deleted = 0
    try:
        keys = list(client.scan_iter("releases:*"))
        if keys:
            deleted = int(client.delete(*keys))
    except Exception as exc:
        logger.debug("Redis cache invalidation skipped: %s", exc)
    return deleted


def is_redis_healthy() -> bool:
    client = get_redis_client()
    if not client:
        return False
    try:
        return bool(client.ping())
    except Exception:
        return False
