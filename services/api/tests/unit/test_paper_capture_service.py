import base64
import json
from datetime import UTC, datetime
from io import BytesIO
from typing import cast

import httpx
import pytest
from PIL import Image

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.application.paper_capture_service import PaperCaptureService
from duvi_api.application.paper_recognition import PROMPT_VERSION, GatewayPaperRecognizer
from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.model_adapter import (
    ModelCallBounds,
    ModelFailureKind,
    ModelPricing,
)
from duvi_api.domain.models import LearnerId
from duvi_api.domain.paper_capture import (
    CandidateReviewState,
    CaptureOrigin,
    FigureStatus,
    PaperConflictError,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
    PaperStatus,
)
from duvi_api.infrastructure.model_bailian import BailianModelProvider
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.model_observability import InMemoryCostTracker, InMemoryTraceSink
from duvi_api.infrastructure.paper_image import ImageProcessingBounds, PillowImageAdapter
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)

NOW = datetime(2026, 12, 13, 10, 0, tzinfo=UTC)
STUDENT_A = LearnerId("student-a")
STUDENT_B = LearnerId("student-b")


def _synthetic_image(
    fmt: str = "PNG", *, width: int = 8, height: int = 8, shade: int = 120
) -> bytes:
    buf = BytesIO()
    Image.new("RGB", (width, height), (shade, shade, shade)).save(buf, format=fmt)
    return buf.getvalue()


def _synthetic_png(width: int = 8, height: int = 8, shade: int = 120) -> bytes:
    return _synthetic_image("PNG", width=width, height=height, shade=shade)


def _nineteen_question_payload() -> dict[str, object]:
    candidates: list[dict[str, object]] = []
    for num in range(1, 20):
        page_number = 1 if num <= 10 else 2
        figures: list[dict[str, object]] = []
        if num == 17:
            figures.append(
                {
                    "page_number": 2,
                    "description": "Triangle ABC with angle bisector AD",
                    "status": "ok",
                    "confidence": 0.94,
                    "bbox": {"x": 0.25, "y": 0.25, "width": 0.5, "height": 0.5},
                }
            )
        candidates.append(
            {
                "question_number": str(num),
                "page_number": page_number,
                "printed_text": f"Self-authored math item {num}.",
                "formula_latex": rf"x_{{{num}}} + {num} = {num * 2}",
                "student_handwriting_latex": rf"x_{{{num}}} = {num}",
                "teacher_mark": "incorrect" if num == 17 else "correct",
                "confidence": 0.95,
                "formula_confidence": 0.96,
                "handwriting_confidence": 0.93,
                "figures": figures,
            }
        )
    return {"candidates": candidates}


def _build_service(
    gateway: ModelGateway,
    *,
    vision_model: str = "qwen-vl-plus",
    bounds: ModelCallBounds | None = None,
    image_adapter: PillowImageAdapter | None = None,
) -> tuple[PaperCaptureService, InMemoryPrivateAssetStore]:
    assets = InMemoryPrivateAssetStore()
    adapter = image_adapter or PillowImageAdapter()
    service = PaperCaptureService(
        store=InMemoryPaperCaptureStore(),
        object_writer=assets,
        object_reader=assets,
        url_signer=assets,
        recognizer=GatewayPaperRecognizer(
            gateway=gateway,
            vision_model=vision_model,
            bounds=bounds or ModelCallBounds(backoff_base_seconds=0.0, backoff_max_seconds=0.0),
        ),
        figure_cropper=adapter,
        image_inspector=adapter,
        clock=lambda: NOW,
    )
    return service, assets


def test_two_page_19_question_capture_crops_figures_and_tracks_traces() -> None:
    provider = FakeModelProvider(responses=[_nineteen_question_payload()])
    cost = InMemoryCostTracker()
    traces = InMemoryTraceSink()
    gateway = ModelGateway(provider=provider, cost_tracker=cost, trace_sink=traces)
    service, assets = _build_service(gateway)

    paper = service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iPhone 15 / iOS 18",
        captured_at=NOW,
    )
    page1_bytes = _synthetic_png(shade=90)
    page2_bytes = _synthetic_png(shade=180)
    paper = service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=page1_bytes,
    )
    paper = service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper.paper_id,
        page_number=2,
        origin=CaptureOrigin.GALLERY,
        content_type="image/png",
        body=page2_bytes,
    )
    # Retry page 2 after simulated dropped connection increments logical asset version.
    paper = service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper.paper_id,
        page_number=2,
        origin=CaptureOrigin.GALLERY,
        content_type="image/png",
        body=page2_bytes,
    )
    assert [p.asset.version for p in paper.pages] == [1, 2]

    recognized = service.recognize_paper(owner_id=STUDENT_A, paper_id=paper.paper_id)
    assert recognized.status is PaperStatus.NEEDS_CONFIRMATION
    assert recognized.is_ready_for_diagnosis is False
    assert len(recognized.candidates) == 19
    assert recognized.recognition is not None
    assert recognized.recognition.available is True
    assert recognized.recognition.degraded is False
    assert recognized.recognition.prompt_version == PROMPT_VERSION

    # Gateway received both pages in strict order as untrusted images.
    req = provider.requests[0]
    assert [img.label for img in req.images] == ["page_1", "page_2"]
    assert req.images[0].data == page1_bytes
    assert req.images[1].data == page2_bytes
    assert "inert visual data" in req.user_message
    assert len(traces.traces) == 1
    assert traces.traces[0].degraded is False
    assert cost.total_cost_usd > 0

    # Question 17 has a cropped private figure asset stored under figure_asset_keys.
    q17 = next(c for c in recognized.candidates if c.question_number == "17")
    assert len(q17.figure_asset_keys) == 1
    fig_ref = q17.figure_asset_keys[0]
    assert str(fig_ref.asset_key).startswith("papers/")
    assert STUDENT_A not in str(fig_ref.asset_key)
    stored_fig = assets.get_object(fig_ref)
    assert stored_fig is not None
    fig_dims = PillowImageAdapter().inspect(stored_fig[0], stored_fig[1])
    assert (fig_dims.width, fig_dims.height) == (4, 4)

    # Cross-student access to paper or assets is denied.
    with pytest.raises(PaperNotFoundError):
        service.get_paper(owner_id=STUDENT_B, paper_id=paper.paper_id)
    with pytest.raises(PaperNotFoundError):
        service.sign_asset(owner_id=STUDENT_B, paper_id=paper.paper_id, ref=fig_ref)

    signed = service.sign_asset(owner_id=STUDENT_A, paper_id=paper.paper_id, ref=fig_ref)
    assert str(fig_ref.asset_key) in signed.read_url


def test_multimodal_bailian_request_sends_inline_data_urls_and_bounds_cost() -> None:
    captured: dict[str, object] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["body"] = json.loads(request.content.decode("utf-8"))
        return httpx.Response(
            200,
            json={
                "id": "chatcmpl-vl-1",
                "model": "qwen-vl-plus",
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": json.dumps(
                                {
                                    "candidates": [
                                        {
                                            "question_number": "1",
                                            "page_number": 1,
                                            "printed_text": "Solve equation.",
                                            "formula_latex": "x + 1 = 2",
                                            "student_handwriting_latex": "x = 1",
                                            "teacher_mark": "correct",
                                            "confidence": 0.96,
                                            "formula_confidence": 0.97,
                                            "handwriting_confidence": 0.95,
                                            "figures": [],
                                        }
                                    ]
                                }
                            ),
                        }
                    }
                ],
                "usage": {"prompt_tokens": 1200, "completion_tokens": 140},
            },
            request=request,
        )

    provider = BailianModelProvider(
        api_key="test-key",
        transport=httpx.MockTransport(handler),
    )
    traces = InMemoryTraceSink()
    gateway = ModelGateway(provider=provider, trace_sink=traces)
    service, _ = _build_service(gateway, vision_model="qwen-vl-plus")

    paper = service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.HOMEWORK,
        marking_status=PaperMarkingStatus.MARKED,
        device="Android",
        captured_at=NOW,
    )
    img_bytes = _synthetic_png()
    paper = service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=img_bytes,
    )
    recognized = service.recognize_paper(owner_id=STUDENT_A, paper_id=paper.paper_id)
    assert recognized.recognition is not None
    assert recognized.recognition.available is True

    body = captured["body"]
    assert isinstance(body, dict)
    body_dict = cast("dict[str, object]", body)
    assert body_dict["model"] == "qwen-vl-plus"
    messages = cast("list[dict[str, object]]", body_dict["messages"])
    user_msg = messages[1]["content"]
    assert isinstance(user_msg, list)
    user_parts = cast("list[dict[str, object]]", user_msg)
    assert user_parts[0]["type"] == "text"
    expected_url = f"data:image/png;base64,{base64.b64encode(img_bytes).decode('ascii')}"
    assert user_parts[1] == {"type": "image_url", "image_url": {"url": expected_url}}


def test_unconfigured_bailian_and_schema_failures_degrade_without_silent_confirmation() -> None:
    provider = BailianModelProvider(api_key=None)
    traces = InMemoryTraceSink()
    gateway = ModelGateway(
        provider=provider,
        trace_sink=traces,
        default_bounds=ModelCallBounds(backoff_base_seconds=0.0, backoff_max_seconds=0.0),
    )
    service, _ = _build_service(gateway)

    paper = service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.PRACTICE,
        marking_status=PaperMarkingStatus.UNMARKED,
        device="iOS",
        captured_at=NOW,
    )
    paper = service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=_synthetic_png(),
    )
    degraded = service.recognize_paper(owner_id=STUDENT_A, paper_id=paper.paper_id)
    assert degraded.status is PaperStatus.NEEDS_CONFIRMATION
    assert degraded.candidates == ()
    assert degraded.recognition is not None
    assert degraded.recognition.available is False
    assert degraded.recognition.degraded is True
    assert degraded.recognition.failure_kind is ModelFailureKind.UNCONFIGURED
    assert traces.traces[-1].degraded is True
    assert traces.traces[-1].failure_kind is ModelFailureKind.UNCONFIGURED

    with pytest.raises(PaperConflictError) as exc:
        service.confirm_paper(owner_id=STUDENT_A, paper_id=paper.paper_id)
    assert exc.value.code == "candidates_required"

    # Schema-invalid output retries and degrades with SCHEMA_VALIDATION trace.
    bad_provider = FakeModelProvider(default_response={"candidates": []})
    bad_traces = InMemoryTraceSink()
    bad_service, _ = _build_service(
        ModelGateway(
            provider=bad_provider,
            trace_sink=bad_traces,
            default_bounds=ModelCallBounds(
                max_retries=1, backoff_base_seconds=0.0, backoff_max_seconds=0.0
            ),
        )
    )
    paper2 = bad_service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iOS",
        captured_at=NOW,
    )
    paper2 = bad_service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper2.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=_synthetic_png(),
    )
    res2 = bad_service.recognize_paper(owner_id=STUDENT_A, paper_id=paper2.paper_id)
    assert res2.recognition is not None
    assert res2.recognition.available is False
    assert res2.recognition.failure_kind is ModelFailureKind.SCHEMA_VALIDATION
    assert bad_traces.traces[-1].degraded is True
    assert bad_traces.traces[-1].failure_kind is ModelFailureKind.SCHEMA_VALIDATION


def test_phone_jpeg_and_webp_figures_crop_and_corrupted_or_unbounded_route_to_review() -> None:
    payload = {
        "candidates": [
            {
                "question_number": "1",
                "page_number": 1,
                "printed_text": "Angle bisector figure item.",
                "formula_latex": r"\angle BAD = \angle CAD",
                "student_handwriting_latex": r"BD = DC",
                "teacher_mark": TeacherMark.INCORRECT.value,
                "confidence": 0.94,
                "formula_confidence": 0.95,
                "handwriting_confidence": 0.93,
                "figures": [
                    {
                        "page_number": 1,
                        "description": "Damaged geometry diagram",
                        "status": "corrupted",
                        "confidence": 0.25,
                        "bbox": None,
                    },
                    {
                        "page_number": 1,
                        "description": "Phone JPEG diagram",
                        "status": "ok",
                        "confidence": 0.92,
                        "bbox": {"x": 0.1, "y": 0.1, "width": 0.5, "height": 0.5},
                    },
                    {
                        "page_number": 2,
                        "description": "Phone WebP diagram",
                        "status": "ok",
                        "confidence": 0.93,
                        "bbox": {"x": 0.2, "y": 0.2, "width": 0.5, "height": 0.5},
                    },
                ],
            }
        ]
    }
    jpeg_bytes = _synthetic_image("JPEG", width=20, height=16, shade=140)
    webp_bytes = _synthetic_image("WEBP", width=20, height=16, shade=160)
    service, assets = _build_service(ModelGateway(provider=FakeModelProvider(responses=[payload])))
    paper = service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="Android",
        captured_at=NOW,
    )
    for page_num, media_type, img_bytes in (
        (1, "image/jpeg", jpeg_bytes),
        (2, "image/webp", webp_bytes),
    ):
        paper = service.upload_page(
            owner_id=STUDENT_A,
            paper_id=paper.paper_id,
            page_number=page_num,
            origin=CaptureOrigin.GALLERY,
            content_type=media_type,
            body=img_bytes,
        )
    cand = service.recognize_paper(owner_id=STUDENT_A, paper_id=paper.paper_id).candidates[0]
    assert cand.review_state is CandidateReviewState.NEEDS_REVIEW
    assert "corrupted_figure" in cand.review_reasons
    assert "figure_crop_unavailable" not in cand.review_reasons
    assert [f.status for f in cand.figures] == [
        FigureStatus.CORRUPTED,
        FigureStatus.OK,
        FigureStatus.OK,
    ]
    assert [str(r.asset_key).rsplit(".", 1)[-1] for r in cand.figure_asset_keys] == ["jpg", "webp"]
    for ref in cand.figure_asset_keys:
        stored = assets.get_object(ref)
        assert stored is not None
        dims = PillowImageAdapter().inspect(stored[0], stored[1])
        assert dims.width > 0 and dims.height > 0

    # When cropping fails (e.g. output exceeds max_output_bytes), candidate still routes to review.
    tight_service, _ = _build_service(
        ModelGateway(provider=FakeModelProvider(responses=[payload])),
        image_adapter=PillowImageAdapter(ImageProcessingBounds(max_output_bytes=16)),
    )
    paper2 = tight_service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="Android",
        captured_at=NOW,
    )
    for page_num, media_type, img_bytes in (
        (1, "image/jpeg", jpeg_bytes),
        (2, "image/webp", webp_bytes),
    ):
        paper2 = tight_service.upload_page(
            owner_id=STUDENT_A,
            paper_id=paper2.paper_id,
            page_number=page_num,
            origin=CaptureOrigin.GALLERY,
            content_type=media_type,
            body=img_bytes,
        )
    cand2 = tight_service.recognize_paper(owner_id=STUDENT_A, paper_id=paper2.paper_id).candidates[
        0
    ]
    assert cand2.review_state is CandidateReviewState.NEEDS_REVIEW
    assert {"corrupted_figure", "figure_crop_unavailable"}.issubset(cand2.review_reasons)
    assert [f.status for f in cand2.figures] == [
        FigureStatus.CORRUPTED,
        FigureStatus.MISSING_CROP,
        FigureStatus.MISSING_CROP,
    ]
    assert cand2.figure_asset_keys == ()


def test_multimodal_cost_cap_blocks_provider_call() -> None:
    provider = FakeModelProvider(
        responses=[_nineteen_question_payload()],
        pricing=ModelPricing(input_per_million_usd=500.0, output_per_million_usd=500.0),
    )
    traces = InMemoryTraceSink()
    gateway = ModelGateway(provider=provider, trace_sink=traces)
    service, _ = _build_service(
        gateway,
        bounds=ModelCallBounds(
            max_cost_usd=0.0001, backoff_base_seconds=0.0, backoff_max_seconds=0.0
        ),
    )
    paper = service.create_paper(
        owner_id=STUDENT_A,
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iOS",
        captured_at=NOW,
    )
    paper = service.upload_page(
        owner_id=STUDENT_A,
        paper_id=paper.paper_id,
        page_number=1,
        origin=CaptureOrigin.CAMERA,
        content_type="image/png",
        body=_synthetic_png(),
    )
    result = service.recognize_paper(owner_id=STUDENT_A, paper_id=paper.paper_id)
    assert provider.requests == []
    assert result.recognition is not None
    assert result.recognition.failure_kind is ModelFailureKind.BUDGET_EXCEEDED
    assert traces.traces[-1].degraded is True
