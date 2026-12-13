from pathlib import Path
from urllib.parse import urlsplit

from pydantic import Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_ignore_empty=True, extra="ignore")

    app_env: str = Field(default="development")
    cdn_base_url: str = Field(default="https://cdn.duvi.local")
    media_url_ttl_seconds: int = Field(default=900, ge=60, le=86400)
    duvi_content_db: Path = Path(".local/content-console.sqlite3")
    duvi_content_credentials_file: Path | None = None
    database_url: SecretStr | None = None
    duvi_keycloak_issuer: str | None = None
    duvi_keycloak_audience: str | None = Field(default=None, min_length=1, max_length=128)
    duvi_guardian_consent_age: int = Field(default=14, ge=1, le=18)
    duvi_consent_version: str = Field(default="1", min_length=1, max_length=32)
    duvi_guardian_invite_minutes: int = Field(default=30, ge=1, le=1440)
    duvi_identity_retention_days: int = Field(default=365, ge=1, le=3650)
    llm_provider: str = Field(default="bailian")
    llm_base_url: str | None = Field(default=None)
    llm_api_key: str | None = Field(default=None)
    dashscope_api_key: str | None = Field(default=None)
    llm_default_model: str = Field(default="qwen-plus")
    llm_timeout_seconds: float = Field(default=15.0, gt=0.0, le=120.0)
    llm_max_retries: int = Field(default=2, ge=0, le=5)
    llm_max_output_tokens: int = Field(default=1024, ge=64, le=16384)
    llm_max_cost_usd: float = Field(default=0.05, gt=0.0, le=10.0)

    @model_validator(mode="after")
    def validate_keycloak_configuration(self) -> "Settings":
        if self.duvi_keycloak_issuer is None and self.duvi_keycloak_audience is None:
            return self
        if self.duvi_keycloak_issuer is None or self.duvi_keycloak_audience is None:
            raise ValueError("Keycloak issuer and API audience must be configured together")
        issuer = urlsplit(self.duvi_keycloak_issuer)
        is_local_development = (
            self.app_env == "development"
            and issuer.scheme == "http"
            and issuer.hostname in {"localhost", "127.0.0.1", "::1"}
        )
        if (
            not issuer.hostname
            or issuer.username is not None
            or issuer.query
            or issuer.fragment
            or not issuer.path
            or issuer.path.endswith("/")
            or (issuer.scheme != "https" and not is_local_development)
        ):
            raise ValueError("Use the Keycloak realm issuer over HTTPS without a trailing slash")
        return self
