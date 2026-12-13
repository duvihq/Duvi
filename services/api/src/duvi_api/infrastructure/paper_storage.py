from datetime import timedelta
from threading import Lock

from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import PaperCapture, PaperId
from duvi_api.domain.persistence import AssetReference
from duvi_api.domain.ports import AssetUrlSigner
from duvi_api.infrastructure.storage import EdgeCdnUrlSigner


class InMemoryPaperCaptureStore:
    """Thread-safe in-memory PaperCaptureStore for hermetic tests and local dev."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._papers: dict[PaperId, PaperCapture] = {}

    def save(self, paper: PaperCapture) -> None:
        with self._lock:
            self._papers[paper.paper_id] = paper

    def get(self, paper_id: PaperId) -> PaperCapture | None:
        with self._lock:
            return self._papers.get(paper_id)

    def list_by_owner(self, owner_id: LearnerId, *, limit: int) -> list[PaperCapture]:
        with self._lock:
            owned = [paper for paper in self._papers.values() if paper.owner_id == owner_id]
        owned.sort(key=lambda paper: (paper.updated_at, paper.paper_id), reverse=True)
        return owned[:limit]


class InMemoryPrivateAssetStore:
    """Private in-memory object store keyed strictly by logical AssetReference."""

    def __init__(self, url_signer: AssetUrlSigner | None = None) -> None:
        self._lock = Lock()
        self._objects: dict[AssetReference, tuple[bytes, str]] = {}
        self._url_signer = url_signer or EdgeCdnUrlSigner("https://private-assets.duvi.local")

    def put_object(self, ref: AssetReference, body: bytes, content_type: str) -> None:
        with self._lock:
            self._objects[ref] = (body, content_type)

    def get_object(self, ref: AssetReference) -> tuple[bytes, str] | None:
        with self._lock:
            return self._objects.get(ref)

    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str:
        return self._url_signer.sign_read_url(asset_key, version, ttl)
