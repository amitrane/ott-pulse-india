from fastapi.testclient import TestClient
import httpx
import pytest
from sqlalchemy import delete

from app.config import settings
from app.database import Release, SessionLocal, init_db
from app.main import app
from app.sync_worker import normalize_language, resolve_india_source_ids, run_sync_once, seed_sample_releases


@pytest.fixture(autouse=True)
def reset_db():
    init_db()
    with SessionLocal() as db:
        db.execute(delete(Release))
        db.commit()
        seed_sample_releases(db)
    yield
    with SessionLocal() as db:
        db.execute(delete(Release))
        db.commit()


def test_health_and_platforms():
    with TestClient(app) as client:
        health = client.get("/v1/health")
        assert health.status_code == 200
        body = health.json()
        assert body["status"] == "ok"
        assert body["database"] == "ok"

        platforms = client.get("/v1/platforms?region=IN")
        assert platforms.status_code == 200
        keys = {p["key"] for p in platforms.json()["platforms"]}
        assert keys == {"netflix", "jiohotstar", "prime_video", "apple_tv", "zee5", "sonyliv"}


def test_releases_filtering_search_and_pagination():
    with TestClient(app) as client:
        res = client.get("/v1/releases?region=IN&platforms=netflix,jiohotstar&limit=1&offset=0")
        assert res.status_code == 200
        body = res.json()
        assert body["region"] == "IN"
        assert body["count"] == 1
        assert body["total"] == 2
        assert body["has_more"] is True

        search = client.get("/v1/releases?region=IN&q=Cricket")
        assert search.status_code == 200
        assert any("Cricket" in item["title"] for item in search.json()["items"])

        lang = client.get("/v1/releases?region=IN&language=Tamil")
        assert lang.status_code == 200
        assert len(lang.json()["items"]) == 1
        assert lang.json()["items"][0]["language"] == "Tamil"

        movies_only = client.get("/v1/releases?region=IN&type=movie")
        assert movies_only.status_code == 200
        assert len(movies_only.json()["items"]) >= 1
        assert all(item["type"] == "movie" for item in movies_only.json()["items"])


def test_sync_trigger_secret_enforcement(monkeypatch):
    monkeypatch.setattr(settings, "sync_trigger_secret", "top-secret")
    with TestClient(app) as client:
        denied = client.post("/v1/sync/trigger")
        assert denied.status_code == 401

        allowed = client.post("/v1/sync/trigger", headers={"X-Sync-Secret": "top-secret"})
        assert allowed.status_code == 200
        assert allowed.json()["status"] == "synced"


def test_normalize_language():
    assert normalize_language("hi") == "Hindi"
    assert normalize_language("ta") == "Tamil"
    assert normalize_language("English") == "English"
    assert normalize_language("") == "Hindi"


def test_resolve_india_sources_skips_tvod_apple_store():
    sources = [
        {"id": 203, "name": "Netflix", "type": "sub"},
        {"id": 122, "name": "JioHotstar", "type": "sub"},
        {"id": 119, "name": "Amazon Prime Video", "type": "sub"},
        {"id": 350, "name": "Apple TV+", "type": "sub"},
        {"id": 2, "name": "Apple TV", "type": "purchase"},
        {"id": 232, "name": "ZEE5", "type": "sub"},
        {"id": 237, "name": "SonyLIV", "type": "sub"},
    ]

    transport = httpx.MockTransport(lambda request: httpx.Response(200, json=sources))
    with httpx.Client(transport=transport) as client:
        mapping = resolve_india_source_ids(client, "fake-key")

    assert mapping == {
        203: "netflix",
        122: "jiohotstar",
        119: "prime_video",
        350: "apple_tv",
        232: "zee5",
        237: "sonyliv",
    }


def test_run_sync_once_inserts_and_deduplicates(monkeypatch):
    monkeypatch.setattr(settings, "watchmode_api_key", "test-watchmode-key")
    monkeypatch.setattr(settings, "tmdb_api_key", "test-tmdb-key")

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith("/sources/"):
            return httpx.Response(
                200,
                json=[
                    {"id": 203, "name": "Netflix", "type": "sub"},
                    {"id": 204, "name": "Netflix Kids", "type": "sub"},
                ],
            )
        if request.url.path.endswith("/releases/"):
            return httpx.Response(
                200,
                json={
                    "releases": [
                        {
                            "id": 9991,
                            "title": "Live Test Thriller",
                            "type": "tv_series",
                            "tmdb_id": 555,
                            "source_id": 203,
                            "original_language": "hi",
                            "poster_url": "",
                            "source_web_url": "https://www.netflix.com/title/9991",
                        },
                        {
                            "id": 9991,
                            "title": "Live Test Thriller",
                            "type": "tv_series",
                            "tmdb_id": 555,
                            "source_id": 204,
                            "original_language": "hi",
                            "poster_url": "",
                            "source_web_url": "https://www.netflix.com/title/9991",
                        },
                    ]
                },
            )
        if "/tv/555" in request.url.path:
            return httpx.Response(
                200,
                json={"poster_path": "/poster.jpg", "overview": "TMDB enriched synopsis."},
            )
        return httpx.Response(404)

    class MockClient(httpx.Client):
        def __init__(self, *args, **kwargs):
            kwargs["transport"] = httpx.MockTransport(handler)
            super().__init__(*args, **kwargs)

    monkeypatch.setattr("app.sync_worker.httpx.Client", MockClient)

    with TestClient(app):
        with SessionLocal() as db:
            first_inserted = run_sync_once(db)
            second_inserted = run_sync_once(db)
            rows = db.query(Release).filter(Release.external_id == "9991").all()
            samples = db.query(Release).filter(Release.external_id.like("sample-%")).all()

    assert first_inserted == 1
    assert second_inserted == 0
    assert len(rows) == 1
    assert rows[0].language == "Hindi"
    assert rows[0].poster_url == "https://image.tmdb.org/t/p/w500/poster.jpg"
    assert rows[0].synopsis == "TMDB enriched synopsis."
    assert len(samples) == 0
