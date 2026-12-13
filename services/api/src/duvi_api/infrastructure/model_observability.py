import logging
from collections.abc import Sequence
from typing import TypeVar

from pydantic import BaseModel, ValidationError

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.model_adapter import (
    CostTracker,
    ModelCallBounds,
    ModelCostRecord,
    ModelProvider,
    ModelTrace,
    ModelTraceSink,
    SchemaValidationError,
    TokenUsage,
    TraceId,
)
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.model_bailian import (
    BAILIAN_DEFAULT_BASE_URL,
    BailianModelProvider,
)
from duvi_api.infrastructure.model_fake import FakeModelProvider

ModelT = TypeVar("ModelT", bound=BaseModel)

_cost_logger = logging.getLogger("duvi_api.model.cost")
_trace_logger = logging.getLogger("duvi_api.model.trace")


class PydanticOutputSchema[ModelT: BaseModel]:
    """Bridges a Pydantic BaseModel to the pure-domain StructuredOutputSchema port."""

    def __init__(self, model_cls: type[ModelT], *, schema_name: str | None = None) -> None:
        self._model_cls = model_cls
        self._name = schema_name or model_cls.__name__
        self._json_schema: dict[str, object] = dict(model_cls.model_json_schema())

    @property
    def name(self) -> str:
        return self._name

    @property
    def json_schema(self) -> dict[str, object]:
        return self._json_schema

    def validate(self, payload: object) -> ModelT:
        try:
            return self._model_cls.model_validate(payload)
        except ValidationError as exc:
            raise SchemaValidationError(str(exc)) from exc


class InMemoryCostTracker:
    def __init__(self) -> None:
        self._records: list[ModelCostRecord] = []

    @property
    def records(self) -> tuple[ModelCostRecord, ...]:
        return tuple(self._records)

    @property
    def total_cost_usd(self) -> float:
        return round(sum(r.estimated_cost_usd for r in self._records), 8)

    @property
    def total_tokens(self) -> TokenUsage:
        total = TokenUsage()
        for record in self._records:
            total = total.add(record.tokens)
        return total

    def cost_by_task(self) -> dict[str, float]:
        totals: dict[str, float] = {}
        for record in self._records:
            totals[record.task_name] = round(
                totals.get(record.task_name, 0.0) + record.estimated_cost_usd, 8
            )
        return totals

    def record(self, record: ModelCostRecord) -> None:
        self._records.append(record)


class LoggingCostTracker:
    def __init__(self, logger: logging.Logger = _cost_logger) -> None:
        self._logger = logger

    def record(self, record: ModelCostRecord) -> None:
        self._logger.info(
            "model_cost trace_id=%s task=%s provider=%s model=%s prompt_version=%s "
            "attempt=%d succeeded=%s input_tokens=%d cached_tokens=%d output_tokens=%d "
            "cost_usd=%.6f latency_ms=%d",
            record.trace_id,
            record.task_name,
            record.provider,
            record.model,
            record.prompt_version,
            record.attempt,
            record.succeeded,
            record.tokens.input_tokens,
            record.tokens.cached_input_tokens,
            record.tokens.output_tokens,
            record.estimated_cost_usd,
            record.latency_ms,
        )


class CompositeCostTracker:
    def __init__(self, trackers: Sequence[CostTracker]) -> None:
        self._trackers = tuple(trackers)

    def record(self, record: ModelCostRecord) -> None:
        for tracker in self._trackers:
            tracker.record(record)


class InMemoryTraceSink:
    def __init__(self) -> None:
        self._traces: list[ModelTrace] = []

    @property
    def traces(self) -> tuple[ModelTrace, ...]:
        return tuple(self._traces)

    def find_by_trace_id(self, trace_id: TraceId) -> ModelTrace | None:
        for trace in reversed(self._traces):
            if trace.trace_id == trace_id:
                return trace
        return None

    def record(self, trace: ModelTrace) -> None:
        self._traces.append(trace)


class LoggingTraceSink:
    def __init__(self, logger: logging.Logger = _trace_logger) -> None:
        self._logger = logger

    def record(self, trace: ModelTrace) -> None:
        self._logger.info(
            "model_trace trace_id=%s task=%s provider=%s model=%s prompt_version=%s "
            "retrieval_count=%d attempts=%d latency_ms=%d degraded=%s failure_kind=%s",
            trace.trace_id,
            trace.task_name,
            trace.provider,
            trace.model,
            trace.prompt_version,
            len(trace.retrieval_ids),
            trace.attempts,
            trace.latency_ms,
            trace.degraded,
            trace.failure_kind.value if trace.failure_kind is not None else "none",
        )


class CompositeTraceSink:
    def __init__(self, sinks: Sequence[ModelTraceSink]) -> None:
        self._sinks = tuple(sinks)

    def record(self, trace: ModelTrace) -> None:
        for sink in self._sinks:
            sink.record(trace)


def build_model_provider(settings: Settings) -> ModelProvider:
    provider_name = settings.llm_provider.strip().lower()
    if provider_name == "bailian":
        api_key = settings.dashscope_api_key or settings.llm_api_key
        base_url = settings.llm_base_url or BAILIAN_DEFAULT_BASE_URL
        return BailianModelProvider(
            api_key=api_key,
            base_url=base_url,
            default_model=settings.llm_default_model,
        )
    if provider_name == "fake":
        return FakeModelProvider(default_model=settings.llm_default_model)
    raise ValueError(f"Unsupported llm_provider '{settings.llm_provider}'")


def build_model_gateway(
    settings: Settings,
    *,
    provider: ModelProvider | None = None,
    cost_tracker: CostTracker | None = None,
    trace_sink: ModelTraceSink | None = None,
) -> ModelGateway:
    resolved_provider = provider or build_model_provider(settings)
    bounds = ModelCallBounds(
        timeout_seconds=settings.llm_timeout_seconds,
        max_output_tokens=settings.llm_max_output_tokens,
        max_retries=settings.llm_max_retries,
        max_cost_usd=settings.llm_max_cost_usd,
    )
    return ModelGateway(
        provider=resolved_provider,
        default_bounds=bounds,
        cost_tracker=cost_tracker or LoggingCostTracker(),
        trace_sink=trace_sink or LoggingTraceSink(),
    )
