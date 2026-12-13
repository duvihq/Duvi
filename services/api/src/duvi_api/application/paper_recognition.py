from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.model_adapter import (
    ModelCallBounds,
    ModelDegraded,
    ModelFailure,
    ModelPrompt,
    UntrustedImage,
    UntrustedInput,
)
from duvi_api.domain.paper_recognition_schema import (
    PAPER_RECOGNITION_JSON_SCHEMA,
    PaperRecognitionOutcome,
    PaperRecognitionRequest,
    RawPaperRecognition,
    parse_recognition_payload,
)

PROMPT_VERSION = "paper_recognition.v1"

_SYSTEM_INSTRUCTION = (
    "You are an optical math paper recognizer for Chinese senior-high mathematics papers. "
    "Examine all attached page photographs in order and transcribe every question candidate. "
    "Separate printed problem text, exact printed formulas in LaTeX, student handwritten work "
    "in LaTeX, teacher marks (correct, incorrect, or unmarked), and geometry figures. "
    "For each geometry figure provide its page_number, concise description, normalized bounding "
    "box (x, y, width, height in [0, 1]), confidence, and status ('ok' or 'corrupted' when "
    "damaged, occluded, blurred, or unreadable). Never fabricate illegible formulas or figures; "
    "lower the confidence score or mark a figure 'corrupted' so the learner must confirm."
)

_TASK_INSTRUCTION = (
    "Transcribe every question across the attached ordered paper pages. "
    "Assign each candidate the exact page_number where it appears, preserve exact LaTeX "
    "notation, and return JSON strictly matching the schema."
)


class PaperRecognitionSchema:
    """Binds the strict paper recognition schema to the uploaded page numbers."""

    def __init__(self, valid_page_numbers: frozenset[int]) -> None:
        self._valid_page_numbers = valid_page_numbers

    @property
    def name(self) -> str:
        return "paper_recognition"

    @property
    def json_schema(self) -> dict[str, object]:
        return PAPER_RECOGNITION_JSON_SCHEMA

    def validate(self, payload: object) -> RawPaperRecognition:
        return parse_recognition_payload(payload, valid_page_numbers=self._valid_page_numbers)


class GatewayPaperRecognizer:
    """Bounded multimodal paper recognizer routed through ModelGateway."""

    def __init__(
        self,
        *,
        gateway: ModelGateway,
        vision_model: str,
        bounds: ModelCallBounds | None = None,
    ) -> None:
        self._gateway = gateway
        self._vision_model = vision_model
        self._bounds = bounds

    def recognize(self, request: PaperRecognitionRequest) -> PaperRecognitionOutcome:
        ordered_pages = tuple(sorted(request.pages, key=lambda page: page.page_number))
        valid_pages = frozenset(page.page_number for page in ordered_pages)
        prompt = ModelPrompt(
            system_instruction=_SYSTEM_INSTRUCTION,
            task_instruction=_TASK_INSTRUCTION,
            prompt_version=PROMPT_VERSION,
            untrusted_inputs=(
                UntrustedInput(label="paper_source", content=request.source.value),
                UntrustedInput(label="marking_status", content=request.marking_status.value),
                UntrustedInput(
                    label="page_numbers",
                    content=",".join(str(page.page_number) for page in ordered_pages),
                ),
            ),
            untrusted_images=tuple(
                UntrustedImage(
                    label=f"page_{page.page_number}",
                    media_type=page.media_type,
                    data=page.image_bytes,
                )
                for page in ordered_pages
            ),
        )
        result = self._gateway.invoke_structured_with_fallback(
            task_name="paper.recognition",
            prompt=prompt,
            schema=PaperRecognitionSchema(valid_pages),
            fallback=_empty_recognition,
            model=self._vision_model,
            bounds=self._bounds,
        )
        if isinstance(result, ModelDegraded):
            return PaperRecognitionOutcome(
                available=False,
                degraded=True,
                trace_id=result.trace.trace_id,
                provider=result.trace.provider,
                model=result.trace.model,
                prompt_version=result.trace.prompt_version,
                candidates=(),
                warnings=(),
                failure_kind=result.failure.kind,
            )
        return PaperRecognitionOutcome(
            available=True,
            degraded=False,
            trace_id=result.trace.trace_id,
            provider=result.trace.provider,
            model=result.trace.model,
            prompt_version=result.trace.prompt_version,
            candidates=result.value.candidates,
            warnings=result.value.warnings,
            failure_kind=None,
        )


def _empty_recognition(_failure: ModelFailure) -> RawPaperRecognition:
    return RawPaperRecognition(candidates=(), warnings=())
