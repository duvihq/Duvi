import json
import re
import time
import uuid
from collections.abc import Callable
from datetime import UTC, datetime
from typing import NoReturn

from duvi_api.domain.model_adapter import (
    CostTracker,
    ModelCallBounds,
    ModelCallResult,
    ModelCostRecord,
    ModelDegraded,
    ModelFailed,
    ModelFailure,
    ModelFailureKind,
    ModelPrompt,
    ModelProvider,
    ModelResult,
    ModelSuccess,
    ModelTrace,
    ModelTraceSink,
    ModelUsage,
    ProviderError,
    ProviderRequest,
    SchemaValidationError,
    StructuredOutputSchema,
    TokenUsage,
    TraceId,
    render_isolated_user_message,
)

_JSON_FENCE_RE = re.compile(r"^```(?:json)?\s*\n(.*?)\n```$", re.DOTALL | re.IGNORECASE)
_ESTIMATED_TOKENS_PER_IMAGE = 1024


def _utc_now() -> datetime:
    return datetime.now(UTC)


def _new_trace_id() -> TraceId:
    return TraceId(f"trc_{uuid.uuid4().hex}")


def _reject_json_constant(constant: str) -> NoReturn:
    raise ValueError(f"Non-standard JSON constant '{constant}' is not allowed")


def _parse_json_payload(raw_text: str) -> object:
    stripped = raw_text.strip()
    if not stripped:
        raise ValueError("Model returned empty response")
    fence_match = _JSON_FENCE_RE.match(stripped)
    candidate = fence_match.group(1).strip() if fence_match else stripped
    return json.loads(candidate, parse_constant=_reject_json_constant)


class ModelGateway:
    """Bounded gateway for structured model calls with tracing, cost tracking, and fallback."""

    def __init__(
        self,
        *,
        provider: ModelProvider,
        default_bounds: ModelCallBounds | None = None,
        cost_tracker: CostTracker | None = None,
        trace_sink: ModelTraceSink | None = None,
        clock: Callable[[], datetime] = _utc_now,
        monotonic: Callable[[], float] = time.monotonic,
        sleep: Callable[[float], None] = time.sleep,
        trace_id_factory: Callable[[], TraceId] = _new_trace_id,
    ) -> None:
        self._provider = provider
        self._default_bounds = default_bounds or ModelCallBounds()
        self._cost_tracker = cost_tracker
        self._trace_sink = trace_sink
        self._clock = clock
        self._monotonic = monotonic
        self._sleep = sleep
        self._trace_id_factory = trace_id_factory

    def invoke_structured[ValueT](
        self,
        *,
        task_name: str,
        prompt: ModelPrompt,
        schema: StructuredOutputSchema[ValueT],
        model: str | None = None,
        bounds: ModelCallBounds | None = None,
    ) -> ModelCallResult[ValueT]:
        result = self._execute(
            task_name=task_name,
            prompt=prompt,
            schema=schema,
            model=model,
            bounds=bounds,
        )
        if self._trace_sink is not None:
            self._trace_sink.record(result.trace)
        return result

    def invoke_structured_with_fallback[ValueT](
        self,
        *,
        task_name: str,
        prompt: ModelPrompt,
        schema: StructuredOutputSchema[ValueT],
        fallback: Callable[[ModelFailure], ValueT],
        model: str | None = None,
        bounds: ModelCallBounds | None = None,
    ) -> ModelResult[ValueT]:
        result = self._execute(
            task_name=task_name,
            prompt=prompt,
            schema=schema,
            model=model,
            bounds=bounds,
        )
        if isinstance(result, ModelSuccess):
            if self._trace_sink is not None:
                self._trace_sink.record(result.trace)
            return result

        fallback_value = fallback(result.failure)
        degraded_trace = ModelTrace(
            trace_id=result.trace.trace_id,
            task_name=result.trace.task_name,
            provider=result.trace.provider,
            model=result.trace.model,
            prompt_version=result.trace.prompt_version,
            retrieval_ids=result.trace.retrieval_ids,
            started_at=result.trace.started_at,
            latency_ms=result.trace.latency_ms,
            attempts=result.trace.attempts,
            degraded=True,
            failure_kind=result.failure.kind,
        )
        if self._trace_sink is not None:
            self._trace_sink.record(degraded_trace)
        return ModelDegraded(
            value=fallback_value,
            trace=degraded_trace,
            usage=result.usage,
            failure=result.failure,
        )

    def _execute[ValueT](
        self,
        *,
        task_name: str,
        prompt: ModelPrompt,
        schema: StructuredOutputSchema[ValueT],
        model: str | None,
        bounds: ModelCallBounds | None,
    ) -> ModelCallResult[ValueT]:
        if not task_name.strip():
            raise ValueError("task_name must be non-empty")

        effective_bounds = bounds or self._default_bounds
        resolved_model = model or self._provider.default_model
        trace_id = self._trace_id_factory()
        started_at = self._clock()
        overall_start = self._monotonic()
        user_message = render_isolated_user_message(
            prompt.task_instruction,
            prompt.untrusted_inputs,
            has_untrusted_images=bool(prompt.untrusted_images),
        )
        request = ProviderRequest(
            model=resolved_model,
            system_message=prompt.system_instruction,
            user_message=user_message,
            json_schema_name=schema.name,
            json_schema=schema.json_schema,
            max_output_tokens=effective_bounds.max_output_tokens,
            temperature=effective_bounds.temperature,
            timeout_seconds=effective_bounds.timeout_seconds,
            trace_id=trace_id,
            images=prompt.untrusted_images,
        )

        total_tokens = TokenUsage()
        total_cost_usd = 0.0
        last_failure = ModelFailure(
            kind=ModelFailureKind.PROVIDER_ERROR,
            message="Model call did not execute",
        )
        attempts_made = 0
        max_attempts = 1 + effective_bounds.max_retries

        for attempt in range(1, max_attempts + 1):
            if effective_bounds.max_cost_usd is not None:
                preflight_pricing = self._provider.pricing_for(resolved_model)
                estimated_input = (
                    max(1, (len(request.system_message) + len(request.user_message) + 3) // 4)
                    + len(request.images) * _ESTIMATED_TOKENS_PER_IMAGE
                )
                estimated_next_cost = preflight_pricing.estimate_cost_usd(
                    TokenUsage(
                        input_tokens=estimated_input,
                        output_tokens=effective_bounds.max_output_tokens,
                    )
                )
                projected_cost = round(total_cost_usd + estimated_next_cost, 8)
                if projected_cost > effective_bounds.max_cost_usd:
                    last_failure = ModelFailure(
                        kind=ModelFailureKind.BUDGET_EXCEEDED,
                        message=(
                            f"Projected cost ${projected_cost:.6f} exceeds cap "
                            f"${effective_bounds.max_cost_usd:.6f}"
                        ),
                    )
                    break

            attempts_made = attempt
            attempt_start = self._monotonic()
            retry_after: float | None = None

            try:
                response = self._provider.complete_json(request)
            except ProviderError as exc:
                attempt_latency_ms = self._elapsed_ms(attempt_start)
                self._record_cost(
                    trace_id=trace_id,
                    task_name=task_name,
                    model=resolved_model,
                    prompt_version=prompt.prompt_version,
                    tokens=TokenUsage(),
                    estimated_cost_usd=0.0,
                    latency_ms=attempt_latency_ms,
                    attempt=attempt,
                    succeeded=False,
                )
                last_failure = ModelFailure(
                    kind=exc.kind,
                    message=exc.message,
                    status_code=exc.status_code,
                )
                retry_after = exc.retry_after_seconds
                if not exc.kind.is_retriable or attempt == max_attempts:
                    break
                self._backoff(attempt, effective_bounds, retry_after)
                continue

            attempt_latency_ms = self._elapsed_ms(attempt_start)
            response_model = response.model or resolved_model
            pricing = self._provider.pricing_for(response_model)
            attempt_cost_usd = pricing.estimate_cost_usd(response.tokens)
            total_tokens = total_tokens.add(response.tokens)
            total_cost_usd = round(total_cost_usd + attempt_cost_usd, 8)

            budget_exceeded = (
                effective_bounds.max_cost_usd is not None
                and total_cost_usd > effective_bounds.max_cost_usd
            )

            if budget_exceeded:
                self._record_cost(
                    trace_id=trace_id,
                    task_name=task_name,
                    model=response_model,
                    prompt_version=prompt.prompt_version,
                    tokens=response.tokens,
                    estimated_cost_usd=attempt_cost_usd,
                    latency_ms=attempt_latency_ms,
                    attempt=attempt,
                    succeeded=False,
                )
                last_failure = ModelFailure(
                    kind=ModelFailureKind.BUDGET_EXCEEDED,
                    message=(
                        f"Estimated cost ${total_cost_usd:.6f} exceeded cap "
                        f"${effective_bounds.max_cost_usd:.6f}"
                    ),
                )
                resolved_model = response_model
                break

            try:
                parsed = _parse_json_payload(response.raw_text)
            except (json.JSONDecodeError, ValueError) as exc:
                self._record_cost(
                    trace_id=trace_id,
                    task_name=task_name,
                    model=response_model,
                    prompt_version=prompt.prompt_version,
                    tokens=response.tokens,
                    estimated_cost_usd=attempt_cost_usd,
                    latency_ms=attempt_latency_ms,
                    attempt=attempt,
                    succeeded=False,
                )
                last_failure = ModelFailure(
                    kind=ModelFailureKind.INVALID_JSON,
                    message=f"Model output was not valid JSON: {exc}",
                )
                resolved_model = response_model
                if attempt == max_attempts:
                    break
                self._backoff(attempt, effective_bounds, None)
                continue

            try:
                validated = schema.validate(parsed)
            except SchemaValidationError as exc:
                self._record_cost(
                    trace_id=trace_id,
                    task_name=task_name,
                    model=response_model,
                    prompt_version=prompt.prompt_version,
                    tokens=response.tokens,
                    estimated_cost_usd=attempt_cost_usd,
                    latency_ms=attempt_latency_ms,
                    attempt=attempt,
                    succeeded=False,
                )
                last_failure = ModelFailure(
                    kind=ModelFailureKind.SCHEMA_VALIDATION,
                    message=f"Model output failed schema '{schema.name}': {exc}",
                )
                resolved_model = response_model
                if attempt == max_attempts:
                    break
                self._backoff(attempt, effective_bounds, None)
                continue

            self._record_cost(
                trace_id=trace_id,
                task_name=task_name,
                model=response_model,
                prompt_version=prompt.prompt_version,
                tokens=response.tokens,
                estimated_cost_usd=attempt_cost_usd,
                latency_ms=attempt_latency_ms,
                attempt=attempt,
                succeeded=True,
            )
            total_latency_ms = self._elapsed_ms(overall_start)
            trace = ModelTrace(
                trace_id=trace_id,
                task_name=task_name,
                provider=self._provider.name,
                model=response_model,
                prompt_version=prompt.prompt_version,
                retrieval_ids=prompt.retrieval_ids,
                started_at=started_at,
                latency_ms=total_latency_ms,
                attempts=attempts_made,
                degraded=False,
                failure_kind=None,
            )
            usage = ModelUsage(
                tokens=total_tokens,
                estimated_cost_usd=total_cost_usd,
                latency_ms=total_latency_ms,
                attempts=attempts_made,
            )
            return ModelSuccess(value=validated, trace=trace, usage=usage)

        total_latency_ms = self._elapsed_ms(overall_start)
        failed_trace = ModelTrace(
            trace_id=trace_id,
            task_name=task_name,
            provider=self._provider.name,
            model=resolved_model,
            prompt_version=prompt.prompt_version,
            retrieval_ids=prompt.retrieval_ids,
            started_at=started_at,
            latency_ms=total_latency_ms,
            attempts=attempts_made,
            degraded=False,
            failure_kind=last_failure.kind,
        )
        usage = ModelUsage(
            tokens=total_tokens,
            estimated_cost_usd=total_cost_usd,
            latency_ms=total_latency_ms,
            attempts=attempts_made,
        )
        return ModelFailed(trace=failed_trace, usage=usage, failure=last_failure)

    def _record_cost(
        self,
        *,
        trace_id: TraceId,
        task_name: str,
        model: str,
        prompt_version: str,
        tokens: TokenUsage,
        estimated_cost_usd: float,
        latency_ms: int,
        attempt: int,
        succeeded: bool,
    ) -> None:
        if self._cost_tracker is None:
            return
        self._cost_tracker.record(
            ModelCostRecord(
                trace_id=trace_id,
                task_name=task_name,
                provider=self._provider.name,
                model=model,
                prompt_version=prompt_version,
                tokens=tokens,
                estimated_cost_usd=estimated_cost_usd,
                latency_ms=latency_ms,
                attempt=attempt,
                succeeded=succeeded,
                recorded_at=self._clock(),
            )
        )

    def _elapsed_ms(self, start_monotonic: float) -> int:
        return max(0, round((self._monotonic() - start_monotonic) * 1000))

    def _backoff(
        self,
        attempt: int,
        bounds: ModelCallBounds,
        retry_after_seconds: float | None,
    ) -> None:
        if retry_after_seconds is not None and retry_after_seconds >= 0:
            delay = min(retry_after_seconds, bounds.backoff_max_seconds)
        else:
            delay = min(
                bounds.backoff_base_seconds * (2 ** (attempt - 1)), bounds.backoff_max_seconds
            )
        if delay > 0:
            self._sleep(delay)
