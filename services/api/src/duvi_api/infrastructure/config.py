import ipaddress
import re
from pathlib import Path
from urllib.parse import urlsplit

from pydantic import Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

# MinIO rejects any other region shape, and the region is part of the SigV4 scope.
_STORAGE_REGION_PATTERN = re.compile(r"^((?!_)(?!-)[a-z_\d-]{1,63}(?<!-)(?<!_))$")
_PUBLIC_STORAGE_ENDPOINT_MESSAGE = (
    "STORAGE_PUBLIC_ENDPOINT must be an https URL with a reachable host, "
    "no userinfo, and no path or query"
)
_PUBLIC_STORAGE_REQUIRES_STORAGE_MESSAGE = (
    "STORAGE_PUBLIC_ENDPOINT requires STORAGE_ENDPOINT, STORAGE_BUCKET, "
    "STORAGE_ACCESS_KEY_ID, and STORAGE_SECRET_ACCESS_KEY"
)
_STORAGE_TOGETHER_MESSAGE = (
    "STORAGE_ENDPOINT, STORAGE_BUCKET, STORAGE_ACCESS_KEY_ID, and "
    "STORAGE_SECRET_ACCESS_KEY must be configured together"
)
_STORAGE_REGION_MESSAGE = "STORAGE_REGION must be a lowercase DNS-style region name"


def require_storage_region(region: str) -> str:
    if _STORAGE_REGION_PATTERN.fullmatch(region) is None:
        raise ValueError(_STORAGE_REGION_MESSAGE)
    return region


def normalize_public_storage_endpoint(endpoint: str) -> str:
    if len(endpoint) > 512 or any(
        not char.isprintable() or char.isspace() or char in "?#%\\" for char in endpoint
    ):
        raise ValueError(_PUBLIC_STORAGE_ENDPOINT_MESSAGE)
    try:
        parsed = urlsplit(endpoint)
        port = parsed.port
    except ValueError as exc:
        raise ValueError(_PUBLIC_STORAGE_ENDPOINT_MESSAGE) from exc
    hostname = parsed.hostname
    if (
        parsed.scheme != "https"
        or hostname is None
        or parsed.username is not None
        or parsed.password is not None
        or port == 0
        or parsed.netloc.endswith(":")
        or parsed.path not in {"", "/"}
        or _is_unusable_public_host(hostname)
    ):
        raise ValueError(_PUBLIC_STORAGE_ENDPOINT_MESSAGE)
    host = f"[{hostname}]" if ":" in hostname else hostname
    if port not in {None, 443}:
        return f"https://{host}:{port}"
    return f"https://{host}"


def public_storage_signing_host(endpoint: str) -> str:
    return normalize_public_storage_endpoint(endpoint).removeprefix("https://")


def _is_unusable_public_host(hostname: str) -> bool:
    lowered = hostname.lower().removesuffix(".")
    if lowered == "localhost" or lowered.endswith(".localhost"):
        return True
    try:
        address = ipaddress.ip_address(lowered)
    except ValueError:
        labels = lowered.split(".")
        # A numeric final label can make browsers interpret a DNS name as abbreviated IPv4.
        return (
            len(lowered) > 253
            or len(labels) < 2
            or re.fullmatch(r"(?:[0-9]+|0x[0-9a-f]*)", labels[-1]) is not None
            or any(
                re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) is None
                for label in labels
            )
        )
    return (
        address.is_loopback
        or address.is_unspecified
        or address.is_link_local
        or address.is_multicast
        or address.is_reserved
    )


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_ignore_empty=True, extra="ignore")

    app_env: str = Field(default="development")
    cdn_base_url: str = Field(default="https://cdn.duvi.local")
    media_url_ttl_seconds: int = Field(default=900, ge=60, le=86400)
    storage_endpoint: str | None = Field(default=None)
    storage_bucket: str | None = Field(default=None)
    storage_access_key_id: SecretStr | None = Field(default=None)
    storage_secret_access_key: SecretStr | None = Field(default=None)
    storage_secure: bool = Field(default=True)
    storage_public_endpoint: str | None = Field(default=None)
    storage_region: str = Field(default="us-east-1")
    duvi_content_db: Path = Path(".local/content-console.sqlite3")
    duvi_content_credentials_file: Path | None = None
    database_url: SecretStr | None = None
    duvi_keycloak_issuer: str | None = None
    duvi_keycloak_audience: str | None = Field(default=None, min_length=1, max_length=128)
    duvi_guardian_consent_age: int = Field(default=14, ge=1, le=18)
    duvi_consent_version: str = Field(default="1", min_length=1, max_length=32)
    duvi_guardian_invite_minutes: int = Field(default=30, ge=1, le=1440)
    duvi_identity_retention_days: int = Field(default=365, ge=1, le=3650)
    duvi_paper_retention_days: int = Field(default=365, ge=1, le=3650)
    llm_provider: str = Field(default="bailian")
    llm_base_url: str | None = Field(default=None)
    llm_api_key: str | None = Field(default=None)
    dashscope_api_key: str | None = Field(default=None)
    llm_default_model: str = Field(default="qwen-plus")
    llm_vision_model: str = Field(default="qwen-vl-plus")
    llm_timeout_seconds: float = Field(default=15.0, gt=0.0, le=120.0)
    llm_vision_timeout_seconds: float = Field(default=30.0, gt=0.0, le=120.0)
    llm_max_retries: int = Field(default=2, ge=0, le=5)
    llm_max_output_tokens: int = Field(default=1024, ge=64, le=16384)
    llm_vision_max_output_tokens: int = Field(default=4096, ge=256, le=16384)
    llm_max_cost_usd: float = Field(default=0.05, gt=0.0, le=10.0)
    llm_vision_max_cost_usd: float = Field(default=0.20, gt=0.0, le=10.0)
    paper_recognition_confidence_threshold: float = Field(default=0.85, ge=0.0, le=1.0)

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

    @model_validator(mode="after")
    def validate_storage_configuration(self) -> "Settings":
        require_storage_region(self.storage_region)
        if self.storage_public_endpoint is not None:
            self.storage_public_endpoint = normalize_public_storage_endpoint(
                self.storage_public_endpoint
            )
        values = (
            self.storage_endpoint,
            self.storage_bucket,
            self.storage_access_key_id,
            self.storage_secret_access_key,
        )
        if all(value is None for value in values):
            if self.storage_public_endpoint is not None:
                raise ValueError(_PUBLIC_STORAGE_REQUIRES_STORAGE_MESSAGE)
            return self
        if any(value is None for value in values):
            raise ValueError(_STORAGE_TOGETHER_MESSAGE)
        return self
