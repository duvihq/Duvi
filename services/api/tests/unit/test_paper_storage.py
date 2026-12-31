import logging
from datetime import UTC, datetime, timedelta
from io import BytesIO
from urllib.parse import SplitResult, parse_qs, urlsplit

import minio.api as minio_api
import pytest
from minio import Minio
from minio.credentials.credentials import Credentials
from minio.error import S3Error
from minio.signer import presign_v4
from pydantic import SecretStr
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
from duvi_api.interfaces.http.app import (
    _build_private_paper_storage,  # pyright: ignore[reportPrivateUsage]
)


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


def _storage_settings(
    *,
    public_endpoint: str | None = None,
    region: str = "us-east-1",
    endpoint: str | None = "127.0.0.1:9000",
    bucket: str | None = "private-papers",
    access_key: str | None = "access-key",
    secret_key: str | None = "secret-key",
    secure: bool = False,
) -> Settings:
    return Settings(
        storage_endpoint=endpoint,
        storage_bucket=bucket,
        storage_access_key_id=None if access_key is None else SecretStr(access_key),
        storage_secret_access_key=None if secret_key is None else SecretStr(secret_key),
        storage_secure=secure,
        storage_public_endpoint=public_endpoint,
        storage_region=region,
    )


def _freeze_presign(monkeypatch: pytest.MonkeyPatch, when: datetime) -> None:
    def _utcnow() -> datetime:
        return when

    def _refuse_network(*_args: object, **_kwargs: object) -> None:
        raise AssertionError("presign contacted object storage")

    monkeypatch.setattr(minio_api.time, "utcnow", _utcnow)
    monkeypatch.setattr(Minio, "_url_open", _refuse_network)


def _paper_adapter(public_endpoint: str | None, *, region: str = "us-east-1") -> MinioAssets:
    return MinioAssets(
        "minio:9000",
        "private-papers",
        access_key="access-key",
        secret_key="secret-key",
        secure=False,
        public_endpoint=public_endpoint,
        region=region,
    )


def _signature_for(netloc: str, path: str, *, when: datetime, expires: int, region: str) -> str:
    signed = presign_v4(
        method="GET",
        url=SplitResult("https", netloc, path, "", ""),
        region=region,
        credentials=Credentials("access-key", "secret-key"),
        date=when,
        expires=expires,
    )
    return parse_qs(signed.query)["X-Amz-Signature"][0]


@pytest.mark.parametrize(
    "endpoint",
    [
        "http://files.example.com",
        "https://localhost",
        "https://api.localhost",
        "https://127.1",
        "https://0x7f.0.0.1",
        "https://bad host.example.org",
        "https://bad..example.org",
        "https://files.example.org:",
        "https://files.example.org:0",
        "https://files.example.org?",
        "https://files.example.org#",
        "https://files.example.org\\.other",
        "https://files.example.org\n",
        "https://[fe80::1%25en0]",
        "https://127.0.0.1:9000",
        "https://[::1]",
        "https://[::ffff:127.0.0.1]",
        "https://0.0.0.0",
        "https://169.254.1.1",
        "https://minio",
        "https://key:supersecret@files.example.com",
        "https://files.example.com/bucket",
        "https://files.example.com?X-Amz-Signature=abc",
        "https://files.example.com#frag",
        "files.example.com",
    ],
)
def test_public_storage_endpoint_rejects_unusable_urls(endpoint: str) -> None:
    with pytest.raises(ValueError, match="STORAGE_PUBLIC_ENDPOINT") as raised:
        _storage_settings(public_endpoint=endpoint)
    assert "supersecret" not in str(raised.value)
    assert "secret-key" not in str(raised.value)


@pytest.mark.parametrize(
    ("endpoint", "expected"),
    [
        ("https://files.example.com", "https://files.example.com"),
        ("https://files.example.com/", "https://files.example.com"),
        ("https://files.example.com:443", "https://files.example.com"),
        ("https://files.example.com:8443", "https://files.example.com:8443"),
        ("https://192.168.1.20", "https://192.168.1.20"),
        ("https://Files.Example.com", "https://files.example.com"),
    ],
)
def test_public_storage_endpoint_normalizes_https_hosts(endpoint: str, expected: str) -> None:
    settings = _storage_settings(public_endpoint=endpoint)
    assert settings.storage_public_endpoint == expected
    assert settings.storage_secure is False


def test_public_storage_endpoint_is_optional_and_region_defaults() -> None:
    settings = _storage_settings()
    assert settings.storage_public_endpoint is None
    assert settings.storage_region == "us-east-1"
    assert Settings().storage_public_endpoint is None
    assert Settings().storage_region == "us-east-1"


def test_public_endpoint_requires_the_internal_storage_settings() -> None:
    with pytest.raises(ValueError, match="STORAGE_PUBLIC_ENDPOINT requires"):
        Settings(storage_public_endpoint="https://files.example.com")


def test_storage_region_must_match_minio_shape() -> None:
    with pytest.raises(ValueError, match="STORAGE_REGION") as raised:
        _storage_settings(region="US-EAST-1")
    assert "secret-key" not in str(raised.value)


def test_absent_public_endpoint_signs_with_the_internal_client() -> None:
    adapter = _paper_adapter(None)

    class _InternalSigner:
        def presigned_get_object(self, bucket: str, name: str, expires: timedelta) -> str:
            return f"http://minio:9000/{bucket}/{name}?exp={int(expires.total_seconds())}"

    adapter._client = _InternalSigner()  # type: ignore[assignment]
    url = adapter.sign_read_url(
        AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1, timedelta(minutes=5)
    )
    assert url == (
        "http://minio:9000/private-papers/v1/papers/hash/ppr_1/pages/page-01.png?exp=300"
    )


def test_public_presign_signs_the_public_host_without_network_or_logs(
    monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    region = "eu-central-1"
    fixed = datetime(2026, 6, 1, 12, 0, tzinfo=UTC)
    adapter = _paper_adapter("https://files.example.com", region=region)
    _freeze_presign(monkeypatch, fixed)
    caplog.set_level(logging.DEBUG)
    url = adapter.sign_read_url(
        AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1, timedelta(minutes=5)
    )
    parts = urlsplit(url)
    assert parts.scheme == "https"
    assert parts.netloc == "files.example.com"
    assert parts.path == "/private-papers/v1/papers/hash/ppr_1/pages/page-01.png"
    query = parse_qs(parts.query)
    assert query["X-Amz-SignedHeaders"] == ["host"]
    assert query["X-Amz-Expires"] == ["300"]
    assert f"/{region}/s3/aws4_request" in query["X-Amz-Credential"][0]
    assert "secret-key" not in url
    actual = query["X-Amz-Signature"][0]
    assert actual == _signature_for(
        "files.example.com", parts.path, when=fixed, expires=300, region=region
    )
    assert actual != _signature_for(
        "minio:9000", parts.path, when=fixed, expires=300, region=region
    )
    logged = caplog.text
    assert url not in logged
    assert "secret-key" not in logged
    assert "X-Amz-Signature" not in logged
    assert "Bearer" not in logged


def test_public_presign_keeps_a_nonstandard_port_in_the_signed_host(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    fixed = datetime(2026, 6, 1, 12, 0, tzinfo=UTC)
    adapter = _paper_adapter("https://files.example.com:8443")
    _freeze_presign(monkeypatch, fixed)
    url = adapter.sign_read_url(
        AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1, timedelta(minutes=5)
    )
    parts = urlsplit(url)
    assert parts.netloc == "files.example.com:8443"
    assert parts.scheme == "https"
    assert parse_qs(parts.query)["X-Amz-Signature"][0] == _signature_for(
        "files.example.com:8443", parts.path, when=fixed, expires=300, region="us-east-1"
    )


def test_internal_object_writes_stay_on_the_storage_endpoint() -> None:
    class _Response:
        def __init__(self, body: bytes, content_type: str) -> None:
            self._body = body
            self.headers = {"Content-Type": content_type}

        def read(self) -> bytes:
            return self._body

        def close(self) -> None:
            return None

        def release_conn(self) -> None:
            return None

    class _Internal:
        def __init__(self) -> None:
            self.calls: list[str] = []

        def put_object(
            self, bucket: str, name: str, data: BytesIO, length: int, content_type: str
        ) -> None:
            assert data.read() == b"png-bytes"
            assert length == len(b"png-bytes")
            assert content_type == "image/png"
            self.calls.append(f"put:{bucket}/{name}")

        def get_object(self, bucket: str, name: str) -> _Response:
            self.calls.append(f"get:{bucket}/{name}")
            return _Response(b"png-bytes", "image/png")

        def remove_object(self, bucket: str, name: str) -> None:
            self.calls.append(f"delete:{bucket}/{name}")

        def presigned_get_object(self, bucket: str, name: str, expires: timedelta) -> str:
            self.calls.append("presign")
            return f"http://minio:9000/{bucket}/{name}?exp={int(expires.total_seconds())}"

    class _Public:
        def __init__(self) -> None:
            self.calls: list[str] = []

        def put_object(
            self, bucket: str, name: str, data: BytesIO, length: int, content_type: str
        ) -> None:
            raise AssertionError("public signing client must not receive writes")

        def get_object(self, bucket: str, name: str) -> _Response:
            raise AssertionError("public signing client must not read objects")

        def remove_object(self, bucket: str, name: str) -> None:
            raise AssertionError("public signing client must not delete objects")

        def presigned_get_object(self, bucket: str, name: str, expires: timedelta) -> str:
            self.calls.append(f"presign:{bucket}/{name}")
            return f"https://files.example.com/{bucket}/{name}?exp={int(expires.total_seconds())}"

    adapter = _paper_adapter("https://files.example.com")
    internal = _Internal()
    public = _Public()
    adapter._client = internal  # type: ignore[assignment]
    adapter._read_signer = public  # type: ignore[assignment]
    ref = AssetReference(AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1)
    adapter.put_object(ref, b"png-bytes", "image/png")
    assert adapter.get_object(ref) == (b"png-bytes", "image/png")
    adapter.delete_object(ref)
    signed = adapter.sign_read_url(ref.asset_key, ref.version, timedelta(minutes=5))
    object_name = "v1/papers/hash/ppr_1/pages/page-01.png"
    assert internal.calls == [
        f"put:private-papers/{object_name}",
        f"get:private-papers/{object_name}",
        f"delete:private-papers/{object_name}",
    ]
    assert public.calls == [f"presign:private-papers/{object_name}"]
    assert signed == (f"https://files.example.com/private-papers/{object_name}?exp=300")
    assert "minio:9000" not in signed


def test_app_wires_public_presign_separately_from_internal_writes(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    constructed: list[tuple[str, object, object, object]] = []
    original_init = Minio.__init__

    def _init(self: Minio, endpoint: str, *args: object, **kwargs: object) -> None:
        constructed.append(
            (
                endpoint,
                kwargs.get("secure", True),
                kwargs.get("region"),
                kwargs.get("cert_check", True),
            )
        )
        original_init(self, endpoint, *args, **kwargs)  # type: ignore[arg-type]

    monkeypatch.setattr(Minio, "__init__", _init)
    settings = _storage_settings(
        public_endpoint="https://files.example.com:8443", region="eu-central-1"
    )
    store, configured = _build_private_paper_storage(settings)
    assert configured is True
    assert isinstance(store, MinioAssets)
    assert constructed == [
        ("127.0.0.1:9000", False, None, True),
        ("files.example.com:8443", True, "eu-central-1", True),
    ]
    fixed = datetime(2026, 6, 1, 12, 0, tzinfo=UTC)
    _freeze_presign(monkeypatch, fixed)
    url = store.sign_read_url(
        AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1, timedelta(minutes=5)
    )
    assert urlsplit(url).scheme == "https"
    assert urlsplit(url).netloc == "files.example.com:8443"
    assert "secret-key" not in url

    constructed.clear()
    plain, plain_configured = _build_private_paper_storage(_storage_settings())
    assert plain_configured is True
    assert isinstance(plain, MinioAssets)
    assert constructed == [("127.0.0.1:9000", False, None, True)]
    from duvi_api.infrastructure.asset_repository import configured_minio_assets

    assert configured_minio_assets(Settings()) is None
