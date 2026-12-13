from datetime import timedelta
from io import BytesIO

import pytest
from minio.error import S3Error
from urllib3.response import HTTPResponse

from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import PaperStorageUnavailableError
from duvi_api.domain.persistence import AssetReference
from duvi_api.infrastructure.asset_repository import MinioAssets
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.paper_storage import (
    InMemoryPrivateAssetStore,
    UnconfiguredPrivateAssetStore,
)
from duvi_api.infrastructure.postgres_papers import PostgresPaperCaptureStore


def test_storage_settings_fail_closed_when_partially_configured() -> None:
    with pytest.raises(ValueError, match="STORAGE_ENDPOINT"):
        Settings(storage_endpoint="127.0.0.1:9000", storage_bucket=None)


def test_in_memory_private_asset_store_isolates_versions() -> None:
    store = InMemoryPrivateAssetStore()
    key = AssetKey("papers/ownerhash/ppr_1/pages/page-01.png")
    v1 = AssetReference(key, 1)
    v2 = AssetReference(key, 2)
    store.put_object(v1, b"page-v1", "image/png")
    store.put_object(v2, b"page-v2", "image/png")
    assert store.get_object(v1) == (b"page-v1", "image/png")
    assert store.get_object(v2) == (b"page-v2", "image/png")
    assert "v=2" in store.sign_read_url(key, 2, timedelta(minutes=5))


def test_minio_assets_put_and_get_object_round_trip() -> None:
    class _FakeResponse:
        def __init__(self, body: bytes, content_type: str) -> None:
            self._body = body
            self.headers = {"Content-Type": content_type}

        def read(self) -> bytes:
            return self._body

        def close(self) -> None:
            return None

        def release_conn(self) -> None:
            return None

    class _FakeMinioClient:
        def __init__(self) -> None:
            self.objects: dict[tuple[str, str], tuple[bytes, str]] = {}

        def put_object(
            self, bucket: str, name: str, data: BytesIO, length: int, content_type: str
        ) -> None:
            payload = data.read()
            assert len(payload) == length
            self.objects[(bucket, name)] = (payload, content_type)

        def get_object(self, bucket: str, name: str) -> _FakeResponse:
            item = self.objects.get((bucket, name))
            if item is None:
                raise S3Error(
                    HTTPResponse(status=404),
                    "NoSuchKey",
                    "missing",
                    name,
                    "req",
                    "host",
                )
            return _FakeResponse(item[0], item[1])

        def remove_object(self, bucket: str, name: str) -> None:
            if (bucket, name) not in self.objects:
                raise S3Error(
                    HTTPResponse(status=404),
                    "NoSuchKey",
                    "missing",
                    name,
                    "req",
                    "host",
                )
            del self.objects[(bucket, name)]

        def presigned_get_object(self, bucket: str, name: str, expires: timedelta) -> str:
            return f"https://minio.local/{bucket}/{name}?exp={int(expires.total_seconds())}"

    adapter = MinioAssets("127.0.0.1:9000", "private-papers", access_key="k", secret_key="s")
    adapter._client = _FakeMinioClient()  # type: ignore[assignment]
    ref = AssetReference(AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1)
    assert adapter.get_object(ref) is None
    adapter.put_object(ref, b"png-bytes", "image/png")
    assert adapter.get_object(ref) == (b"png-bytes", "image/png")
    assert "v1/papers/hash/ppr_1/pages/page-01.png" in adapter.sign_read_url(
        ref.asset_key, ref.version, timedelta(minutes=5)
    )
    adapter.delete_object(ref)
    assert adapter.get_object(ref) is None
    adapter.delete_object(ref)


def test_unconfigured_stores_fail_closed() -> None:
    assets = UnconfiguredPrivateAssetStore()
    ref = AssetReference(AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1)
    with pytest.raises(PaperStorageUnavailableError):
        assets.put_object(ref, b"data", "image/png")
    with pytest.raises(PaperStorageUnavailableError):
        assets.get_object(ref)
    with pytest.raises(PaperStorageUnavailableError):
        assets.delete_object(ref)
    with pytest.raises(PaperStorageUnavailableError):
        assets.sign_read_url(ref.asset_key, ref.version, timedelta(minutes=5))

    db_store = PostgresPaperCaptureStore(None)
    with pytest.raises(PaperStorageUnavailableError):
        db_store.list_by_owner(LearnerId("student-1"), limit=10)
