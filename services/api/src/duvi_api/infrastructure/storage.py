import hashlib
from datetime import timedelta

from duvi_api.domain.models import AssetKey


class EdgeCdnUrlSigner:
    """Signs logical asset keys against a configured CDN base without vendor lock-in."""

    def __init__(self, cdn_base_url: str) -> None:
        self._cdn_base_url = cdn_base_url.rstrip("/")

    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str:
        ttl_seconds = int(ttl.total_seconds())
        token = hashlib.sha256(f"{asset_key}:v{version}:{ttl_seconds}".encode()).hexdigest()[:16]
        normalized_key = str(asset_key).lstrip("/")
        return f"{self._cdn_base_url}/{normalized_key}?v={version}&ttl={ttl_seconds}&sig={token}"
