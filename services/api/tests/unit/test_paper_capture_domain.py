import struct
from datetime import UTC, datetime

import pytest

from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.model_adapter import ModelFailureKind, SchemaValidationError, TraceId
from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import (
    CandidateId,
    CandidateReviewState,
    CapturedPage,
    CaptureOrigin,
    FigureStatus,
    NormalizedBoundingBox,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperSource,
    PaperStatus,
    PaperValidationError,
    QuestionCandidate,
    RecognitionRun,
    RecognizedFigure,
)
from duvi_api.domain.paper_recognition_schema import (
    build_candidate,
    parse_recognition_payload,
)
from duvi_api.domain.paper_state import (
    add_manual_candidate,
    apply_recognition,
    attach_page,
    confirm_paper,
    create_paper,
    edit_candidate,
    remove_candidate,
    validate_pages_for_recognition,
)
from duvi_api.domain.persistence import AssetReference
from duvi_api.infrastructure.paper_image import PngFigureCropper, StdlibImageInspector, encode_png

NOW = datetime(2026, 12, 13, 9, 0, tzinfo=UTC)
SHA = "a" * 64


def _page(page_number: int, version: int = 1) -> CapturedPage:
    return CapturedPage(
        page_number=page_number,
        asset=AssetReference(
            AssetKey(f"papers/hash/ppr_1/pages/page-{page_number:02d}.png"), version
        ),
        content_type="image/png",
        byte_size=128,
        sha256=SHA,
        width=100,
        height=200,
        origin=CaptureOrigin.CAMERA,
        captured_at=NOW,
        device="Pixel 9 / Android 15",
    )


def _run(*, available: bool = True) -> RecognitionRun:
    return RecognitionRun(
        available=available,
        degraded=not available,
        trace_id=TraceId("trc_unit_1"),
        provider="fake",
        model="qwen-vl-plus",
        prompt_version="paper_recognition.v1",
        confidence_threshold=0.85,
        recognized_at=NOW,
        failure_kind=None if available else ModelFailureKind.TIMEOUT,
    )


def _candidate(
    cid: str = "cnd_1",
    *,
    confidence: float = 0.94,
    review_state: CandidateReviewState = CandidateReviewState.READY_TO_CONFIRM,
    review_reasons: tuple[str, ...] = (),
    figures: tuple[RecognizedFigure, ...] = (),
) -> QuestionCandidate:
    return QuestionCandidate(
        candidate_id=CandidateId(cid),
        question_number="1",
        page_number=1,
        printed_text="In triangle ABC, AD bisects angle A.",
        formula_latex=r"\frac{AB}{AC} = \frac{BD}{DC}",
        student_handwriting_latex=r"BD = DC \Rightarrow AB = AC",
        teacher_mark=TeacherMark.INCORRECT,
        figures=figures,
        figure_asset_keys=tuple(f.asset for f in figures if f.asset is not None),
        confidence=confidence,
        formula_confidence=confidence,
        handwriting_confidence=confidence,
        review_state=review_state,
        review_reasons=review_reasons,
        original_formula_latex=r"\frac{AB}{AC} = \frac{BD}{DC}",
        original_student_handwriting_latex=r"BD = DC \Rightarrow AB = AC",
    )


def test_state_machine_enforces_page_contiguity_and_explicit_confirmation() -> None:
    paper = create_paper(
        paper_id=PaperId("ppr_1"),
        owner_id=LearnerId("student-1"),
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iPhone 15 / iOS 18",
        captured_at=NOW,
        now=NOW,
    )
    assert paper.status is PaperStatus.CAPTURING
    assert paper.is_ready_for_diagnosis is False

    paper = attach_page(paper, _page(2), now=NOW)
    with pytest.raises(PaperConflictError) as gap_exc:
        validate_pages_for_recognition(paper)
    assert gap_exc.value.code == "page_order_gap"

    paper = attach_page(paper, _page(1), now=NOW)
    assert [p.page_number for p in validate_pages_for_recognition(paper)] == [1, 2]

    with pytest.raises(PaperConflictError) as confirm_early:
        confirm_paper(paper, reviewed_candidate_ids=frozenset(), now=NOW)
    assert confirm_early.value.code == "recognition_required"

    paper = apply_recognition(paper, candidates=(_candidate(),), run=_run(), now=NOW)
    assert paper.status is PaperStatus.NEEDS_CONFIRMATION
    assert paper.is_ready_for_diagnosis is False

    # Re-uploading page 2 invalidates stale recognition and returns to capturing.
    paper = attach_page(paper, _page(2, version=2), now=NOW)
    assert paper.status is PaperStatus.CAPTURING
    assert paper.candidates == ()
    assert paper.recognition is None


def test_edit_preserves_original_latex_and_keeps_corrupted_figure_gate() -> None:
    paper = create_paper(
        paper_id=PaperId("ppr_2"),
        owner_id=LearnerId("student-1"),
        source=PaperSource.HOMEWORK,
        marking_status=PaperMarkingStatus.MARKED,
        device="iPhone 15 / iOS 18",
        captured_at=NOW,
        now=NOW,
    )
    paper = attach_page(paper, _page(1), now=NOW)
    corrupted = RecognizedFigure(
        figure_id="fig_1",
        page_number=1,
        asset=None,
        bbox=None,
        description="Smudged triangle diagram",
        status=FigureStatus.CORRUPTED,
        confidence=0.3,
    )
    low_conf = _candidate(
        "cnd_low",
        confidence=0.62,
        review_state=CandidateReviewState.NEEDS_REVIEW,
        review_reasons=("low_confidence", "corrupted_figure"),
        figures=(corrupted,),
    )
    paper = apply_recognition(paper, candidates=(low_conf,), run=_run(), now=NOW)

    edited = edit_candidate(
        paper,
        CandidateId("cnd_low"),
        formula_latex=r"\frac{AB}{AC} = \frac{3}{5}",
        now=NOW,
    )
    cand = edited.candidates[0]
    assert cand.is_edited is True
    assert cand.original_formula_latex == r"\frac{AB}{AC} = \frac{BD}{DC}"
    assert cand.formula_latex == r"\frac{AB}{AC} = \frac{3}{5}"
    assert cand.review_state is CandidateReviewState.NEEDS_REVIEW
    assert cand.review_reasons == ("corrupted_figure",)

    with pytest.raises(PaperConflictError) as unreviewed:
        confirm_paper(edited, reviewed_candidate_ids=frozenset(), now=NOW)
    assert unreviewed.value.code == "confirmation_review_required"
    assert unreviewed.value.unreviewed_candidate_ids == (CandidateId("cnd_low"),)

    confirmed = confirm_paper(
        edited,
        reviewed_candidate_ids=frozenset({CandidateId("cnd_low")}),
        source=PaperSource.PRACTICE,
        now=NOW,
    )
    assert confirmed.status is PaperStatus.CONFIRMED
    assert confirmed.is_ready_for_diagnosis is True
    assert confirmed.source is PaperSource.PRACTICE
    assert confirmed.confirmed_at == NOW

    with pytest.raises(PaperConflictError) as locked:
        edit_candidate(confirmed, CandidateId("cnd_low"), printed_text="late edit", now=NOW)
    assert locked.value.code == "paper_not_editable"


def test_manual_candidate_add_and_remove_support_degraded_fallback() -> None:
    paper = create_paper(
        paper_id=PaperId("ppr_3"),
        owner_id=LearnerId("student-1"),
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iPad",
        captured_at=NOW,
        now=NOW,
    )
    paper = attach_page(paper, _page(1), now=NOW)
    paper = apply_recognition(paper, candidates=(), run=_run(available=False), now=NOW)

    with pytest.raises(PaperConflictError) as empty_exc:
        confirm_paper(paper, reviewed_candidate_ids=frozenset(), now=NOW)
    assert empty_exc.value.code == "candidates_required"

    paper = add_manual_candidate(
        paper,
        candidate_id=CandidateId("cnd_m1"),
        question_number="1",
        page_number=1,
        printed_text="Solve for x.",
        formula_latex="2x + 3 = 11",
        student_handwriting_latex="x = 7",
        teacher_mark=TeacherMark.INCORRECT,
        now=NOW,
    )
    assert len(paper.candidates) == 1
    paper = remove_candidate(paper, CandidateId("cnd_m1"), now=NOW)
    assert paper.candidates == ()


def test_parse_recognition_payload_validates_strictly() -> None:
    valid_candidate: dict[str, object] = {
        "question_number": "17",
        "page_number": 2,
        "printed_text": "Given angle bisector AD.",
        "formula_latex": r"\angle BAD = \angle CAD",
        "student_handwriting_latex": r"BD = DC",
        "teacher_mark": "incorrect",
        "confidence": 0.91,
        "formula_confidence": 0.95,
        "handwriting_confidence": 0.88,
        "figures": [
            {
                "page_number": 2,
                "description": "Triangle ABC with bisector AD",
                "status": "ok",
                "confidence": 0.92,
                "bbox": {"x": 0.1, "y": 0.2, "width": 0.4, "height": 0.3},
            }
        ],
    }
    valid_payload: dict[str, object] = {
        "candidates": [valid_candidate],
        "warnings": ["slight shadow near bottom margin"],
    }
    parsed = parse_recognition_payload(valid_payload, valid_page_numbers=frozenset({1, 2}))
    assert len(parsed.candidates) == 1
    assert parsed.warnings == ("slight shadow near bottom margin",)

    cand = build_candidate(
        candidate_id=CandidateId("cnd_17"),
        raw=parsed.candidates[0],
        figures=(),
        threshold=0.85,
    )
    assert cand.review_state is CandidateReviewState.READY_TO_CONFIRM

    # Rejects hallucinated page number outside uploaded pages.
    bad_page: dict[str, object] = {
        "candidates": [{**valid_candidate, "page_number": 3}],
    }
    with pytest.raises(SchemaValidationError, match="not an uploaded page"):
        parse_recognition_payload(bad_page, valid_page_numbers=frozenset({1, 2}))

    # Rejects bool confidence and extra keys.
    bad_bool: dict[str, object] = {
        "candidates": [{**valid_candidate, "confidence": True}],
    }
    with pytest.raises(SchemaValidationError, match="must be a number"):
        parse_recognition_payload(bad_bool, valid_page_numbers=frozenset({1, 2}))

    # Rejects status='ok' figure missing bbox.
    missing_bbox: dict[str, object] = {
        "candidates": [
            {
                **valid_candidate,
                "figures": [
                    {
                        "page_number": 2,
                        "description": "Triangle",
                        "status": "ok",
                        "confidence": 0.9,
                        "bbox": None,
                    }
                ],
            }
        ]
    }
    with pytest.raises(SchemaValidationError, match="bbox is required"):
        parse_recognition_payload(missing_bbox, valid_page_numbers=frozenset({1, 2}))


def test_stdlib_image_inspector_and_png_cropper() -> None:
    inspector = StdlibImageInspector()
    cropper = PngFigureCropper()

    # Build a synthetic 4x4 RGB PNG: top-left red, bottom-right blue.
    rows: list[bytes] = []
    for y in range(4):
        row = bytearray()
        for x in range(4):
            row.extend(b"\xff\x00\x00" if (x < 2 and y < 2) else b"\x00\x00\xff")
        rows.append(bytes(row))
    png_bytes = encode_png(4, 4, 2, rows)

    dims = inspector.inspect(png_bytes, "image/png")
    assert (dims.width, dims.height) == (4, 4)

    cropped = cropper.crop(
        png_bytes, "image/png", NormalizedBoundingBox(x=0.0, y=0.0, width=0.5, height=0.5)
    )
    assert cropped is not None
    crop_bytes, crop_media = cropped
    assert crop_media == "image/png"
    crop_dims = inspector.inspect(crop_bytes, "image/png")
    assert (crop_dims.width, crop_dims.height) == (2, 2)

    # Minimal valid JPEG SOF0 header (width=16, height=12).
    sof0 = b"\xff\xc0" + struct.pack(">HBHHB", 11, 8, 12, 16, 1) + b"\x01\x11\x00"
    jpeg_bytes = b"\xff\xd8" + sof0 + b"\xff\xd9"
    jpeg_dims = inspector.inspect(jpeg_bytes, "image/jpeg")
    assert (jpeg_dims.width, jpeg_dims.height) == (16, 12)
    assert (
        cropper.crop(
            jpeg_bytes, "image/jpeg", NormalizedBoundingBox(x=0.1, y=0.1, width=0.5, height=0.5)
        )
        is None
    )

    # MIME spoofing is rejected.
    with pytest.raises(PaperValidationError, match="Invalid PNG"):
        inspector.inspect(jpeg_bytes, "image/png")
