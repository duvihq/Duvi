import os
from datetime import timedelta
from uuid import uuid4

import httpx
import pytest
from minio import Minio

from duvi_api.domain.models import AssetKey
from duvi_api.domain.persistence import AssetReference
from duvi_api.infrastructure.asset_repository import MinioAssets


def test_private_minio_object_versions_are_read_via_signed_urls() -> None:
    endpoint = os.environ.get("DUVI_TEST_MINIO_ENDPOINT")
    if not endpoint:
        pytest.skip("Set DUVI_TEST_MINIO_ENDPOINT to run the MinIO integration test.")
    bucket = f"duvi-tests-{uuid4().hex}"
    key = os.environ.get("STORAGE_ACCESS_KEY_ID", "duvi_minio_dev")
    secret = os.environ.get("STORAGE_SECRET_ACCESS_KEY", "duvi_minio_dev_secret")
    admin = Minio(endpoint, access_key=key, secret_key=secret, secure=False)
    adapter = MinioAssets(endpoint, bucket, access_key=key, secret_key=secret, secure=False)
    admin.make_bucket(bucket)
    try:
        asset_key = AssetKey("figures/triangle.svg")
        for version, payload in ((1, b"<svg/>"), (2, b"<svg>updated</svg>")):
            ref = AssetReference(asset_key, version)
            adapter.put_object(ref, payload, "image/svg+xml")
            assert adapter.get_object(ref) == (payload, "image/svg+xml")
        assert adapter.get_object(AssetReference(AssetKey("figures/missing.svg"), 1)) is None
        for version, payload in ((1, b"<svg/>"), (2, b"<svg>updated</svg>")):
            url = adapter.sign_read_url(asset_key, version, timedelta(minutes=1))
            response = httpx.get(url)
            assert response.status_code == 200
            assert response.content == payload
            assert response.headers["Content-Type"] == "image/svg+xml"
            assert httpx.get(url.split("?")[0]).status_code == 403
        adapter.delete_object(AssetReference(asset_key, 1))
        assert adapter.get_object(AssetReference(asset_key, 1)) is None
        assert adapter.get_object(AssetReference(asset_key, 2)) == (
            b"<svg>updated</svg>",
            "image/svg+xml",
        )
        adapter.delete_object(AssetReference(AssetKey("figures/missing.svg"), 1))
    finally:
        for obj in admin.list_objects(bucket, recursive=True):
            if obj.object_name is not None:
                admin.remove_object(bucket, obj.object_name)
        admin.remove_bucket(bucket)
