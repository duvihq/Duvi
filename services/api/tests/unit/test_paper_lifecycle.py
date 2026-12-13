from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from io import BytesIO

import pytest
from PIL import Image

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.application.paper_capture_service import PaperCaptureService
from duvi_api.application.paper_lifecycle import PaperLifecycleService
from duvi_api.application.paper_recognition import GatewayPaperRecognizer
from duvi_api.application.student_identity import StudentIdentityService
from duvi_api.domain.model_adapter import ModelCallBounds
from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import (
    CaptureOrigin,
    PaperCapture,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
)
from duvi_api.domain.paper_state import attach_page, create_paper
from duvi_api.domain.persistence import AssetReference
from duvi_api.domain.student_identity import (
    ConsentDecision,
    IdentityPolicy,
    IdentityRole,
    Principal,
)
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.paper_image import PillowImageAdapter
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)

STUDENT_A = Principal("student-a", frozenset({IdentityRole.STUDENT}), date(2008, 4, 1))
STUDENT_B = LearnerId("student-b")


def _png(shade: int = 100) -> bytes:
    buffer = BytesIO()
    Image.new("RGB", (8, 8), (shade,) * 3).save(buffer, format="PNG")
    return buffer.getvalue()


def _recognition_payload() -> dict[str, object]:
    return {
        "candidates": [
            {
                "question_number": "1",
                "page_number": 1,
                "printed_text": "Find angle A.",
                "formula_latex": r"\angle A = 60^\circ",
                "student_handwriting_latex": r"\angle A = 50^\circ",
                "teacher_mark": "incorrect",
                "confidence": 0.94,
                "formula_confidence": 0.95,
                "handwriting_confidence": 0.93,
                "figures": [
                    {
                        "page_number": 1,
                        "description": "Triangle ABC",
                        "status": "ok",
                        "confidence": 0.92,
                        "bbox": {"x": 0.1, "y": 0.1, "width": 0.5, "height": 0.5},
                    }
                ],
            }
        ]
    }


class _FlakyAssetStore(InMemoryPrivateAssetStore):
    def __init__(self, *, fail_deletes: int = 0) -> None:
        super().__init__()
        self.fail_deletes = fail_deletes
        self.delete_attempts = 0
        self.written_refs: list[AssetReference] = []

    def put_object(self, ref: AssetReference, body: bytes, content_type: str) -> None:
        self.written_refs.append(ref)
        super().put_object(ref, body, content_type)

    def delete_object(self, ref: AssetReference) -> None:
        self.delete_attempts += 1
        if self.fail_deletes > 0:
            self.fail_deletes -= 1
            raise OSError("temporary object storage outage")
        super().delete_object(ref)


class _ConflictOnSecondSaveStore(InMemoryPaperCaptureStore):
    def __init__(self, fail_on_version: int) -> None:
        super().__init__()
        self._fail_on_version = fail_on_version

    def save(self, paper: PaperCapture) -> None:
        if paper.version == self._fail_on_version:
            raise PaperConflictError("simulated concurrent write", code="paper_version_conflict")
        super().save(paper)


def test_strict_owner_and_version_cas_in_memory_store() -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    store = InMemoryPaperCaptureStore()
    paper = create_paper(
        paper_id=PaperId("ppr_1"),
        owner_id=LearnerId("student-a"),
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iOS",
        captured_at=now,
        now=now,
        owner_enrollment_id="enr-1",
    )
    store.save(paper)

    with pytest.raises(PaperConflictError) as dup_exc:
        store.save(paper)
    assert dup_exc.value.code == "paper_already_exists"

    # Cross-owner modification is rejected.
    with pytest.raises(PaperConflictError) as owner_exc:
        store.save(replace(paper, owner_id=STUDENT_B, version=2))
    assert owner_exc.value.code == "paper_owner_mismatch"

    # Version skip / stale version is rejected.
    with pytest.raises(PaperConflictError) as ver_exc:
        store.save(replace(paper, version=3))
    assert ver_exc.value.code == "paper_version_conflict"

    # Valid v1 -> v2 succeeds; replaying stale v2 fails.
    v2 = replace(paper, version=2, device="iPad")
    store.save(v2)
    with pytest.raises(PaperConflictError) as stale_exc:
        store.save(v2)
    assert stale_exc.value.code == "paper_version_conflict"

    # Non-increasing page asset version is rejected in domain transition.
    from duvi_api.domain.paper_capture import CapturedPage

    page_v1 = CapturedPage(
        page_number=1,
        asset=AssetReference(AssetKey("papers/hash/ppr_1/pages/page-01.png"), 1),
        content_type="image/png",
        byte_size=64,
        sha256="a" * 64,
        width=8,
        height=8,
        origin=CaptureOrigin.CAMERA,
        captured_at=now,
        device="iPad",
    )
    v3 = attach_page(v2, page_v1, now=now)
    with pytest.raises(PaperConflictError) as asset_ver_exc:
        attach_page(v3, page_v1, now=now)
    assert asset_ver_exc.value.code == "page_asset_version_conflict"

    # Deleted paper is never resurrected by a stale update.
    store.save(v3)
    assert store.delete_paper(LearnerId("student-a"), paper.paper_id, now=now) is True
    with pytest.raises(PaperNotFoundError):
        store.save(replace(v3, version=4))


def test_superseded_assets_and_durable_purge_retries_with_backoff() -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    store = InMemoryPaperCaptureStore()
    assets = _FlakyAssetStore(fail_deletes=2)
    lifecycle = PaperLifecycleService(
        lifecycle_store=store,
        purge_queue=store,
        object_deleter=assets,
        retention_days=30,
        clock=lambda: now,
        retry_base_seconds=30,
        retry_max_seconds=3600,
    )
    service = PaperCaptureService(
        store=store,
        object_writer=assets,
        object_reader=assets,
        url_signer=assets,
        recognizer=GatewayPaperRecognizer(
            gateway=ModelGateway(provider=FakeModelProvider(responses=[_recognition_payload()])),
            vision_model="qwen-vl-plus",
            bounds=ModelCallBounds(backoff_base_seconds=0.0, backoff_max_seconds=0.0),
        ),
        figure_cropper=PillowImageAdapter(),
        image_inspector=PillowImageAdapter(),
        clock=lambda: now,
        lifecycle=lifecycle,
    )

    paper = service.create_paper(
        owner_id=LearnerId(STUDENT_A.subject),
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iOS",
        captured_at=now,
        owner_enrollment_id="enr-1",
    )
    paper = service.upload_page(
        owner_id=LearnerId(STUDENT_A.subject),
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=_png(80),
        owner_enrollment_id="enr-1",
    )
    page_v1_ref = paper.pages[0].asset
    # Re-upload page 1 -> v1 is queued for purge; first purge attempt fails and backs off 30s.
    paper = service.upload_page(
        owner_id=LearnerId(STUDENT_A.subject),
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=_png(140),
        owner_enrollment_id="enr-1",
    )
    page_v2_ref = paper.pages[0].asset
    assert assets.get_object(page_v1_ref) is not None
    assert assets.get_object(page_v2_ref) is not None
    assert store.count_pending_purges() == 1

    # Before 30s backoff elapses, maintenance does not hammer object storage.
    now += timedelta(seconds=29)
    early = lifecycle.purge_pending_objects()
    assert (early.purged, early.retried, early.remaining) == (0, 0, 1)

    # At +30s, second failure backs off 60s.
    now += timedelta(seconds=1)
    second = lifecycle.purge_pending_objects()
    assert (second.purged, second.retried, second.remaining) == (0, 1, 1)

    # At +59s after second failure, still waiting.
    now += timedelta(seconds=59)
    still_waiting = lifecycle.purge_pending_objects()
    assert (still_waiting.purged, still_waiting.retried, still_waiting.remaining) == (0, 0, 1)

    # At +60s after second failure, object storage has recovered -> v1 purged, v2 untouched!
    now += timedelta(seconds=1)
    done = lifecycle.purge_pending_objects()
    assert (done.purged, done.retried, done.remaining) == (1, 0, 0)
    assert assets.get_object(page_v1_ref) is None
    assert assets.get_object(page_v2_ref) is not None


def test_orphan_objects_cleaned_up_when_save_fails() -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    store = _ConflictOnSecondSaveStore(fail_on_version=2)
    assets = _FlakyAssetStore()
    lifecycle = PaperLifecycleService(
        lifecycle_store=store,
        purge_queue=store,
        object_deleter=assets,
        retention_days=30,
        clock=lambda: now,
    )
    service = PaperCaptureService(
        store=store,
        object_writer=assets,
        object_reader=assets,
        url_signer=assets,
        recognizer=GatewayPaperRecognizer(
            gateway=ModelGateway(provider=FakeModelProvider()),
            vision_model="qwen-vl-plus",
        ),
        figure_cropper=PillowImageAdapter(),
        image_inspector=PillowImageAdapter(),
        clock=lambda: now,
        lifecycle=lifecycle,
    )
    paper = service.create_paper(
        owner_id=LearnerId("student-a"),
        source=PaperSource.HOMEWORK,
        marking_status=PaperMarkingStatus.UNMARKED,
        device="Android",
        captured_at=now,
    )
    with pytest.raises(PaperConflictError) as exc:
        service.upload_page(
            owner_id=LearnerId("student-a"),
            paper_id=paper.paper_id,
            page_number=1,
            origin=CaptureOrigin.CAMERA,
            content_type="image/png",
            body=_png(),
        )
    assert exc.value.code == "paper_version_conflict"
    assert store.count_pending_purges() == 0
    assert len(assets.written_refs) == 1
    assert assets.get_object(assets.written_refs[0]) is None


def test_retention_profile_deletion_and_re_enrollment_isolation() -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    id_store = InMemoryIdentityStore()
    paper_store = InMemoryPaperCaptureStore()
    assets = InMemoryPrivateAssetStore()
    lifecycle = PaperLifecycleService(
        lifecycle_store=paper_store,
        purge_queue=paper_store,
        object_deleter=assets,
        retention_days=10,
        clock=lambda: now,
    )
    identity = StudentIdentityService(
        id_store,
        IdentityPolicy(
            guardian_consent_age=14,
            consent_version="1",
            invite_valid_minutes=30,
            inactive_identity_days=30,
        ),
        lambda: now,
        removal_listener=lifecycle,
    )
    service = PaperCaptureService(
        store=paper_store,
        object_writer=assets,
        object_reader=assets,
        url_signer=assets,
        recognizer=GatewayPaperRecognizer(
            gateway=ModelGateway(provider=FakeModelProvider(responses=[_recognition_payload()])),
            vision_model="qwen-vl-plus",
            bounds=ModelCallBounds(backoff_base_seconds=0.0, backoff_max_seconds=0.0),
        ),
        figure_cropper=PillowImageAdapter(),
        image_inspector=PillowImageAdapter(),
        clock=lambda: now,
        lifecycle=lifecycle,
    )

    profile = identity.save_profile(STUDENT_A, "Lin")
    identity.record_student_consent(STUDENT_A, "1", ConsentDecision.GRANTED)

    paper = service.create_paper(
        owner_id=LearnerId(STUDENT_A.subject),
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iOS",
        captured_at=now,
        owner_enrollment_id=profile.enrollment_id,
    )
    paper = service.upload_page(
        owner_id=LearnerId(STUDENT_A.subject),
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=_png(),
        owner_enrollment_id=profile.enrollment_id,
    )
    paper = service.recognize_paper(
        owner_id=LearnerId(STUDENT_A.subject),
        paper_id=paper.paper_id,
        owner_enrollment_id=profile.enrollment_id,
    )
    old_assets = paper.active_assets()
    assert len(old_assets) == 2

    # Reads & export before retention cutoff do not extend updated_at.
    now += timedelta(days=9)
    assert len(lifecycle.export_owner_papers(LearnerId(STUDENT_A.subject))) == 1
    now += timedelta(days=1)
    assert lifecycle.export_owner_papers(LearnerId(STUDENT_A.subject)) == []
    assert lifecycle.purge_pending_objects().purged == 2
    for ref in old_assets:
        assert assets.get_object(ref) is None

    # Create a new paper, then delete profile -> paper & assets purged; re-enrollment sees none.
    paper2 = service.create_paper(
        owner_id=LearnerId(STUDENT_A.subject),
        source=PaperSource.PRACTICE,
        marking_status=PaperMarkingStatus.UNMARKED,
        device="iOS",
        captured_at=now,
        owner_enrollment_id=profile.enrollment_id,
    )
    paper2 = service.upload_page(
        owner_id=LearnerId(STUDENT_A.subject),
        paper_id=paper2.paper_id,
        page_number=1,
        origin=CaptureOrigin.GALLERY,
        content_type="image/png",
        body=_png(160),
        owner_enrollment_id=profile.enrollment_id,
    )
    p2_asset = paper2.pages[0].asset
    identity.delete_profile(STUDENT_A)
    assert assets.get_object(p2_asset) is None

    re_enrolled = identity.save_profile(STUDENT_A, "Lin")
    assert re_enrolled.enrollment_id != profile.enrollment_id
    identity.record_student_consent(STUDENT_A, "1", ConsentDecision.GRANTED)
    assert (
        service.list_papers(
            owner_id=LearnerId(STUDENT_A.subject),
            owner_enrollment_id=re_enrolled.enrollment_id,
        )
        == []
    )
    with pytest.raises(PaperNotFoundError):
        service.get_paper(
            owner_id=LearnerId(STUDENT_A.subject),
            paper_id=paper2.paper_id,
            owner_enrollment_id=re_enrolled.enrollment_id,
        )
