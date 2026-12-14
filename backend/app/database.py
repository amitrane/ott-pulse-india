from datetime import datetime, timezone
from sqlalchemy import DateTime, Index, String, Text, UniqueConstraint, create_engine
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, sessionmaker
from app.config import settings


def normalize_database_url(raw_url: str) -> str:
    """Ensures PostgreSQL URLs use the installed psycopg v3 driver."""
    if raw_url.startswith("postgres://"):
        return "postgresql+psycopg://" + raw_url[len("postgres://") :]
    if raw_url.startswith("postgresql://"):
        return "postgresql+psycopg://" + raw_url[len("postgresql://") :]
    return raw_url


class Base(DeclarativeBase):
    pass


class Release(Base):
    __tablename__ = "releases"
    __table_args__ = (
        UniqueConstraint("external_id", "platform", name="uq_release_external_platform"),
        Index("ix_releases_region_first_seen", "region", "first_seen_at"),
        Index("ix_releases_platform_first_seen", "platform", "first_seen_at"),
    )

    id: Mapped[int] = mapped_column(primary_key=True, autoincrement=True)
    external_id: Mapped[str] = mapped_column(String(64), nullable=False)
    tmdb_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    title: Mapped[str] = mapped_column(String(255), nullable=False)
    content_type: Mapped[str] = mapped_column(String(16), nullable=False, default="movie")
    platform: Mapped[str] = mapped_column(String(32), nullable=False)
    region: Mapped[str] = mapped_column(String(8), nullable=False, default="IN")
    language: Mapped[str] = mapped_column(String(64), nullable=False, default="Hindi")
    synopsis: Mapped[str] = mapped_column(Text, nullable=False, default="")
    poster_url: Mapped[str] = mapped_column(Text, nullable=False, default="")
    web_url: Mapped[str] = mapped_column(Text, nullable=False)
    android_deep_link: Mapped[str | None] = mapped_column(Text, nullable=True)
    ios_deep_link: Mapped[str | None] = mapped_column(Text, nullable=True)
    first_seen_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=lambda: datetime.now(timezone.utc),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=lambda: datetime.now(timezone.utc),
    )


database_url = normalize_database_url(settings.database_url)
connect_args = {"check_same_thread": False} if database_url.startswith("sqlite") else {}
engine = create_engine(database_url, connect_args=connect_args, pool_pre_ping=True)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


def init_db() -> None:
    Base.metadata.create_all(bind=engine)
