from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: str = Field(default="development")
    cdn_base_url: str = Field(default="https://cdn.duvi.local")
    media_url_ttl_seconds: int = Field(default=900, ge=60, le=86400)
