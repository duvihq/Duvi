import base64
import json
import time
from collections.abc import Callable, Mapping
from typing import cast

import httpx

from duvi_api.domain.model_adapter import (
    ModelFailureKind,
    ModelPricing,
    ProviderError,
    ProviderRequest,
    ProviderResponse,
    TokenUsage,
)

BAILIAN_DEFAULT_BASE_URL = "https://dashscope.aliyuncs.com/compatible-mode/v1"
BAILIAN_DEFAULT_MODEL = "qwen-plus"

_FALLBACK_PRICING = ModelPricing(
    input_per_million_usd=0.40,
    cached_input_per_million_usd=0.04,
    output_per_million_usd=1.20,
)

BAILIAN_PRICING_TABLE: dict[str, ModelPricing] = {
    "qwen-flash": ModelPricing(
        input_per_million_usd=0.05,
        cached_input_per_million_usd=0.005,
        output_per_million_usd=0.40,
    ),
    "qwen-turbo": ModelPricing(
        input_per_million_usd=0.05,
        cached_input_per_million_usd=0.005,
        output_per_million_usd=0.20,
    ),
    "qwen-plus": ModelPricing(
        input_per_million_usd=0.40,
        cached_input_per_million_usd=0.04,
        output_per_million_usd=1.20,
    ),
    "qwen-max": ModelPricing(
        input_per_million_usd=1.60,
        cached_input_per_million_usd=0.16,
        output_per_million_usd=6.40,
    ),
    "qwen-vl-plus": ModelPricing(
        input_per_million_usd=0.25,
        cached_input_per_million_usd=0.025,
        output_per_million_usd=0.75,
    ),
    "qwen-vl-max": ModelPricing(
        input_per_million_usd=0.80,
        cached_input_per_million_usd=0.08,
        output_per_million_usd=3.20,
    ),
    "qwen2.5-vl-72b-instruct": ModelPricing(
        input_per_million_usd=0.80,
        cached_input_per_million_usd=0.08,
        output_per_million_usd=3.20,
    ),
    "qwen3-vl-plus": ModelPricing(
        input_per_million_usd=0.30,
        cached_input_per_million_usd=0.03,
        output_per_million_usd=1.20,
    ),
}


def _parse_retry_after(raw_header: str | None) -> float | None:
    if raw_header is None:
        return None
    try:
        value = float(raw_header.strip())
    except ValueError:
        return None
    return value if value >= 0 else None


def _extract_error_message(status_code: int, raw_bytes: bytes) -> str:
    try:
        body = json.loads(raw_bytes.decode("utf-8"))
    except (json.JSONDecodeError, UnicodeDecodeError, ValueError):
        return f"HTTP {status_code}"
    if isinstance(body, dict):
        body_dict = cast(dict[str, object], body)
        error_obj = body_dict.get("error")
        if isinstance(error_obj, dict):
            error_dict = cast(dict[str, object], error_obj)
            message = error_dict.get("message")
            if isinstance(message, str) and message.strip():
                return message.strip()[:240]
        message = body_dict.get("message")
        if isinstance(message, str) and message.strip():
            return message.strip()[:240]
    return f"HTTP {status_code}"


def _extract_message_content(payload: dict[str, object]) -> str:
    choices = payload.get("choices")
    if not isinstance(choices, list) or not choices:
        raise ProviderError(
            ModelFailureKind.PROVIDER_ERROR,
            "Bailian response missing choices array",
        )
    first = cast(list[object], choices)[0]
    if not isinstance(first, dict):
        raise ProviderError(
            ModelFailureKind.PROVIDER_ERROR,
            "Bailian response choice entry was not an object",
        )
    first_dict = cast(dict[str, object], first)
    message = first_dict.get("message")
    if not isinstance(message, dict):
        raise ProviderError(
            ModelFailureKind.PROVIDER_ERROR,
            "Bailian response choice missing message object",
        )
    message_dict = cast(dict[str, object], message)
    content = message_dict.get("content")
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        parts: list[str] = []
        for item in cast(list[object], content):
            if isinstance(item, dict):
                item_dict = cast(dict[str, object], item)
                text = item_dict.get("text")
                if isinstance(text, str):
                    parts.append(text)
        return "".join(parts)
    raise ProviderError(
        ModelFailureKind.INVALID_JSON,
        "Bailian response message contained no text content",
    )


def _extract_usage(payload: dict[str, object]) -> TokenUsage:
    usage = payload.get("usage")
    if not isinstance(usage, dict):
        return TokenUsage()
    usage_dict = cast(dict[str, object], usage)

    prompt_tokens_raw = usage_dict.get("prompt_tokens", 0)
    completion_tokens_raw = usage_dict.get("completion_tokens", 0)
    input_tokens = prompt_tokens_raw if isinstance(prompt_tokens_raw, int) else 0
    output_tokens = completion_tokens_raw if isinstance(completion_tokens_raw, int) else 0

    cached_tokens = 0
    details = usage_dict.get("prompt_tokens_details")
    if isinstance(details, dict):
        details_dict = cast(dict[str, object], details)
        cached_raw = details_dict.get("cached_tokens", 0)
        if isinstance(cached_raw, int) and cached_raw >= 0:
            cached_tokens = min(cached_raw, input_tokens)

    return TokenUsage(
        input_tokens=max(0, input_tokens),
        cached_input_tokens=cached_tokens,
        output_tokens=max(0, output_tokens),
    )


class BailianModelProvider:
    """Alibaba Bailian (Qwen) provider via its OpenAI-compatible Chat Completions endpoint."""

    def __init__(
        self,
        *,
        api_key: str | None,
        base_url: str = BAILIAN_DEFAULT_BASE_URL,
        default_model: str = BAILIAN_DEFAULT_MODEL,
        transport: httpx.BaseTransport | None = None,
        pricing_table: Mapping[str, ModelPricing] | None = None,
        monotonic: Callable[[], float] = time.monotonic,
    ) -> None:
        cleaned_key = api_key.strip() if api_key else None
        self._api_key = cleaned_key or None
        self._base_url = base_url.rstrip("/")
        self._default_model = default_model
        self._transport = transport
        self._pricing_table = dict(pricing_table or BAILIAN_PRICING_TABLE)
        self._monotonic = monotonic

    @property
    def name(self) -> str:
        return "bailian"

    @property
    def default_model(self) -> str:
        return self._default_model

    @property
    def is_configured(self) -> bool:
        return self._api_key is not None

    def pricing_for(self, model: str) -> ModelPricing:
        if model in self._pricing_table:
            return self._pricing_table[model]
        for prefix, pricing in self._pricing_table.items():
            if model.startswith(prefix):
                return pricing
        return _FALLBACK_PRICING

    def complete_json(self, request: ProviderRequest) -> ProviderResponse:
        if self._api_key is None:
            raise ProviderError(
                ModelFailureKind.UNCONFIGURED,
                "Alibaba Bailian API key is not set (configure DASHSCOPE_API_KEY or LLM_API_KEY)",
            )

        url = f"{self._base_url}/chat/completions"
        headers = {
            "Authorization": f"Bearer {self._api_key}",
            "Content-Type": "application/json",
            "X-Duvi-Trace-Id": str(request.trace_id),
        }
        user_content: str | list[dict[str, object]]
        if request.images:
            parts: list[dict[str, object]] = [{"type": "text", "text": request.user_message}]
            for image in request.images:
                encoded = base64.b64encode(image.data).decode("ascii")
                parts.append(
                    {
                        "type": "image_url",
                        "image_url": {"url": f"data:{image.media_type};base64,{encoded}"},
                    }
                )
            user_content = parts
        else:
            user_content = request.user_message

        body: dict[str, object] = {
            "model": request.model,
            "messages": [
                {"role": "system", "content": request.system_message},
                {"role": "user", "content": user_content},
            ],
            "max_tokens": request.max_output_tokens,
            "temperature": request.temperature,
            "response_format": {
                "type": "json_schema",
                "json_schema": {
                    "name": request.json_schema_name,
                    "schema": request.json_schema,
                    "strict": True,
                },
            },
        }

        deadline = self._monotonic() + request.timeout_seconds
        raw_chunks = bytearray()
        retry_after_header: str | None = None
        try:
            with (
                httpx.Client(
                    transport=self._transport,
                    timeout=request.timeout_seconds,
                ) as client,
                client.stream("POST", url, headers=headers, json=body) as response,
            ):
                status = response.status_code
                retry_after_header = response.headers.get("Retry-After")
                for chunk in response.iter_bytes():
                    if self._monotonic() > deadline:
                        raise ProviderError(
                            ModelFailureKind.TIMEOUT,
                            f"Bailian request exceeded timeout of {request.timeout_seconds}s",
                        )
                    raw_chunks.extend(chunk)
                if self._monotonic() > deadline:
                    raise ProviderError(
                        ModelFailureKind.TIMEOUT,
                        f"Bailian request exceeded timeout of {request.timeout_seconds}s",
                    )
        except httpx.TimeoutException as exc:
            raise ProviderError(
                ModelFailureKind.TIMEOUT,
                f"Bailian request timed out after {request.timeout_seconds}s",
            ) from exc
        except httpx.HTTPError as exc:
            raise ProviderError(
                ModelFailureKind.PROVIDER_ERROR,
                f"Bailian transport failure: {type(exc).__name__}",
            ) from exc

        raw_bytes = bytes(raw_chunks)
        if status == 429:
            raise ProviderError(
                ModelFailureKind.RATE_LIMITED,
                f"Bailian rate limited request: {_extract_error_message(status, raw_bytes)}",
                status_code=status,
                retry_after_seconds=_parse_retry_after(retry_after_header),
            )
        if status >= 500:
            raise ProviderError(
                ModelFailureKind.PROVIDER_ERROR,
                f"Bailian upstream error ({status}): {_extract_error_message(status, raw_bytes)}",
                status_code=status,
            )
        if status in {401, 403}:
            raise ProviderError(
                ModelFailureKind.BAD_REQUEST,
                f"Bailian rejected authentication credentials ({status})",
                status_code=status,
            )
        if status >= 400:
            raise ProviderError(
                ModelFailureKind.BAD_REQUEST,
                f"Bailian rejected request ({status}): {_extract_error_message(status, raw_bytes)}",
                status_code=status,
            )

        try:
            raw_payload = json.loads(raw_bytes.decode("utf-8"))
        except (json.JSONDecodeError, UnicodeDecodeError, ValueError) as exc:
            raise ProviderError(
                ModelFailureKind.PROVIDER_ERROR,
                "Bailian returned non-JSON HTTP response body",
                status_code=status,
            ) from exc

        if not isinstance(raw_payload, dict):
            raise ProviderError(
                ModelFailureKind.PROVIDER_ERROR,
                "Bailian returned unexpected JSON envelope",
                status_code=status,
            )
        payload = cast(dict[str, object], raw_payload)
        raw_text = _extract_message_content(payload)
        tokens = _extract_usage(payload)
        model_raw = payload.get("model")
        resolved_model = model_raw if isinstance(model_raw, str) and model_raw else request.model
        request_id_raw = payload.get("id")
        provider_request_id = request_id_raw if isinstance(request_id_raw, str) else None

        return ProviderResponse(
            raw_text=raw_text,
            model=resolved_model,
            tokens=tokens,
            provider_request_id=provider_request_id,
        )
