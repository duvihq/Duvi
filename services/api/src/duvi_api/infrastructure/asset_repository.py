from datetime import timedelta
from io import BytesIO

import psycopg
from minio import Minio
from minio.error import S3Error

from duvi_api.domain.models import AssetKey
from duvi_api.domain.persistence import AssetReference
from duvi_api.infrastructure.config import (
    Settings,
    public_storage_signing_host,
    require_storage_region,
)


class PostgresAssetRepository:
    def __init__(self, database_url: str) -> None:
        self._database_url = database_url

    def register_asset(self, ref: AssetReference) -> None:
        with psycopg.connect(self._database_url) as db:
            db.execute(
                "INSERT INTO asset_references VALUES (%s, %s) ON CONFLICT DO NOTHING",
                (ref.asset_key, ref.version),
            )

    def get_asset(self, ref: AssetReference) -> AssetReference | None:
        with psycopg.connect(self._database_url) as db:
            row = db.execute(
                "SELECT 1 FROM asset_references WHERE (asset_key, version) = (%s, %s)",
                (ref.asset_key, ref.version),
            ).fetchone()
            return ref if row else None


class MinioAssets:
    def __init__(
        self,
        endpoint: str,
        bucket: str,
        *,
        access_key: str,
        secret_key: str,
        secure: bool = True,
        public_endpoint: str | None = None,
        region: str = "us-east-1",
    ) -> None:
        self._client = Minio(endpoint, access_key=access_key, secret_key=secret_key, secure=secure)
        self._bucket = bucket
        # SigV4 covers the host. Sign the public host directly; rewriting an
        # internal URL would not verify. A fixed region skips GetBucketLocation.
        self._read_signer: Minio | None = None
        if public_endpoint is not None:
            self._read_signer = Minio(
                public_storage_signing_host(public_endpoint),
                access_key=access_key,
                secret_key=secret_key,
                secure=True,
                region=require_storage_region(region),
            )

    @staticmethod
    def _object_name(ref: AssetReference) -> str:
        return f"v{ref.version}/{ref.asset_key}"

    def upload(self, ref: AssetReference, body: bytes, content_type: str) -> None:
        self._client.put_object(
            self._bucket, self._object_name(ref), BytesIO(body), len(body), content_type
        )

    def put_object(self, ref: AssetReference, body: bytes, content_type: str) -> None:
        self.upload(ref, body, content_type)

    def get_object(self, ref: AssetReference) -> tuple[bytes, str] | None:
        try:
            response = self._client.get_object(self._bucket, self._object_name(ref))
        except S3Error as exc:
            if exc.code in {"NoSuchKey", "NoSuchBucket"}:
                return None
            raise
        try:
            content_type = response.headers.get("Content-Type", "application/octet-stream")
            return response.read(), content_type
        finally:
            response.close()
            response.release_conn()

    def delete_object(self, ref: AssetReference) -> None:
        try:
            self._client.remove_object(self._bucket, self._object_name(ref))
        except S3Error as exc:
            if exc.code in {"NoSuchKey", "NoSuchBucket"}:
                return
            raise

    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str:
        signer = self._read_signer if self._read_signer is not None else self._client
        return signer.presigned_get_object(
            self._bucket, self._object_name(AssetReference(asset_key, version)), expires=ttl
        )


def configured_minio_assets(settings: Settings) -> MinioAssets | None:
    endpoint = settings.storage_endpoint
    bucket = settings.storage_bucket
    access_key = settings.storage_access_key_id
    secret_key = settings.storage_secret_access_key
    if endpoint is None or bucket is None or access_key is None or secret_key is None:
        return None
    return MinioAssets(
        endpoint,
        bucket,
        access_key=access_key.get_secret_value(),
        secret_key=secret_key.get_secret_value(),
        secure=settings.storage_secure,
        public_endpoint=settings.storage_public_endpoint,
        region=settings.storage_region,
    )
