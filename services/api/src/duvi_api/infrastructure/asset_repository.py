from datetime import timedelta
from io import BytesIO

import psycopg
from minio import Minio
from minio.error import S3Error

from duvi_api.domain.models import AssetKey
from duvi_api.domain.persistence import AssetReference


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
        self, endpoint: str, bucket: str, *, access_key: str, secret_key: str, secure: bool = True
    ) -> None:
        self._client = Minio(endpoint, access_key=access_key, secret_key=secret_key, secure=secure)
        self._bucket = bucket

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
        return self._client.presigned_get_object(
            self._bucket, self._object_name(AssetReference(asset_key, version)), expires=ttl
        )
