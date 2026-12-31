import json
from collections import deque
from collections.abc import Callable, Mapping, Sequence

from duvi_api.domain.model_adapter import (
    ModelFailureKind,
    ModelPricing,
    ProviderError,
    ProviderRequest,
    ProviderResponse,
    TokenUsage,
)

type FakeResponseEntry = (
    ProviderResponse
    | ProviderError
    | Mapping[str, object]
    | str
    | Callable[[ProviderRequest], ProviderResponse]
)

DEFAULT_FAKE_PRICING = ModelPricing(
    input_per_million_usd=0.40,
    cached_input_per_million_usd=0.04,
    output_per_million_usd=1.20,
)


def _estimate_tokens(text: str) -> int:
    return max(1, (len(text) + 3) // 4)


class FakeModelProvider:
    """Deterministic in-memory ModelProvider for hermetic unit and integration tests."""

    def __init__(
        self,
        *,
        responses: Sequence[FakeResponseEntry] = (),
        schema_responses: Mapping[str, FakeResponseEntry] | None = None,
        default_response: FakeResponseEntry | None = None,
        default_model: str = "fake-deterministic-v1",
        pricing: ModelPricing = DEFAULT_FAKE_PRICING,
    ) -> None:
        self._queue: deque[FakeResponseEntry] = deque(responses)
        self._schema_responses: dict[str, FakeResponseEntry] = dict(schema_responses or {})
        self._default_response = default_response
        self._default_model = default_model
        self._pricing = pricing
        self.requests: list[ProviderRequest] = []

    @property
    def name(self) -> str:
        return "fake"

    @property
    def default_model(self) -> str:
        return self._default_model

    def pricing_for(self, model: str) -> ModelPricing:
        del model
        return self._pricing

    def enqueue(self, entry: FakeResponseEntry) -> None:
        self._queue.append(entry)

    def complete_json(self, request: ProviderRequest) -> ProviderResponse:
        self.requests.append(request)

        entry: FakeResponseEntry | None
        if self._queue:
            entry = self._queue.popleft()
        elif request.json_schema_name in self._schema_responses:
            entry = self._schema_responses[request.json_schema_name]
        else:
            entry = self._default_response

        if entry is None:
            raise ProviderError(
                ModelFailureKind.PROVIDER_ERROR,
                f"No fake response configured for schema '{request.json_schema_name}'",
            )

        if isinstance(entry, ProviderError):
            raise entry
        if isinstance(entry, ProviderResponse):
            return entry
        if callable(entry):
            return entry(request)

        raw_text = (
            entry
            if isinstance(entry, str)
            else json.dumps(dict(entry), ensure_ascii=False, sort_keys=True)
        )
        input_tokens = (
            _estimate_tokens(request.system_message)
            + _estimate_tokens(request.user_message)
            + len(request.images) * 256
        )
        output_tokens = _estimate_tokens(raw_text)
        return ProviderResponse(
            raw_text=raw_text,
            model=request.model,
            tokens=TokenUsage(input_tokens=input_tokens, output_tokens=output_tokens),
            provider_request_id=f"fake_req_{len(self.requests)}",
        )
