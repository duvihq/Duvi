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

    llm_provider: str = Field(default="bailian")
    llm_base_url: str | None = Field(default=None)
    llm_api_key: str | None = Field(default=None)
    dashscope_api_key: str | None = Field(default=None)
    llm_default_model: str = Field(default="qwen-plus")
    llm_timeout_seconds: float = Field(default=15.0, gt=0.0, le=120.0)
    llm_max_retries: int = Field(default=2, ge=0, le=5)
    llm_max_output_tokens: int = Field(default=1024, ge=64, le=16384)
    llm_max_cost_usd: float = Field(default=0.05, gt=0.0, le=10.0)
