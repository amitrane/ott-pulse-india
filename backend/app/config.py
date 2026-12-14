from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    database_url: str = "sqlite:///./ottpulse_local.db"
    redis_url: str = "redis://localhost:6379/0"
    watchmode_api_key: str = ""
    tmdb_api_key: str = ""
    sync_interval_hours: int = 4
    cache_ttl_seconds: int = 900
    default_region: str = "IN"
    sync_trigger_secret: str = ""
    cors_origins: str = "*"

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")


settings = Settings()
