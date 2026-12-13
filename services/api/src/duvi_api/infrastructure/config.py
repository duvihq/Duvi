from pathlib import Path

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_ignore_empty=True, extra="ignore")

    app_env: str = Field(default="development")
    cdn_base_url: str = Field(default="https://cdn.duvi.local")
    media_url_ttl_seconds: int = Field(default=900, ge=60, le=86400)
    duvi_content_db: Path = Path(".local/content-console.sqlite3")
    duvi_content_credentials_file: Path | None = None
