import json

import httpx
import pytest
from pydantic import BaseModel

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.model_adapter import (
    ModelCallBounds,
    ModelDegraded,
    ModelFailureKind,
    ModelPrompt,
    ModelSuccess,
    ProviderError,
    ProviderRequest,
    TraceId,
    UntrustedInput,
)
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.model_bailian import (
    BAILIAN_DEFAULT_BASE_URL,
    BailianModelProvider,
)
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.model_observability import (
    PydanticOutputSchema,
    build_model_gateway,
    build_model_provider,
)
from duvi_api.interfaces.http.app import create_app


class DiagnosisItem(BaseModel):
    weak_node: str
    evidence: str


def _sample_request() -> ProviderRequest:
    return ProviderRequest(
        model="qwen-plus",
        system_message="Return diagnosis JSON.",
        user_message="Check step 2.",
        json_schema_name="diagnosis_v1",
        json_schema=DiagnosisItem.model_json_schema(),
        max_output_tokens=256,
        temperature=0.0,
        timeout_seconds=5.0,
        trace_id=TraceId("trc_bailian_1"),
    )


def test_bailian_unconfigured_key_fails_closed_without_network_and_degrades() -> None:
    called = False

    def fail_if_called(request: httpx.Request) -> httpx.Response:
        nonlocal called
        called = True
        return httpx.Response(200, request=request)

    provider = BailianModelProvider(
        api_key=None,
        transport=httpx.MockTransport(fail_if_called),
    )
    assert provider.is_configured is False

    gateway = ModelGateway(
        provider=provider,
        default_bounds=ModelCallBounds(
            max_retries=2, backoff_base_seconds=0.0, backoff_max_seconds=0.0
        ),
    )
    prompt = ModelPrompt(
        system_instruction="Diagnose learner error.",
        task_instruction="Identify weak node.",
        prompt_version="diag-v1",
        untrusted_inputs=(UntrustedInput(label="learner_step", content="x + 2 = 5 => x = 7"),),
    )

    result = gateway.invoke_structured_with_fallback(
        task_name="diagnosis.analyze",
        prompt=prompt,
        schema=PydanticOutputSchema(DiagnosisItem, schema_name="diagnosis_v1"),
        fallback=lambda _: DiagnosisItem(
            weak_node="math.algebra.linear_equations",
            evidence="Fallback deterministic rule",
        ),
    )

    assert called is False
    assert isinstance(result, ModelDegraded)
    assert result.failure.kind is ModelFailureKind.UNCONFIGURED
    assert result.trace.attempts == 1
    assert result.value.weak_node == "math.algebra.linear_equations"


def test_bailian_complete_json_sends_expected_payload_and_parses_usage() -> None:
    captured: dict[str, object] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["url"] = str(request.url)
        captured["auth"] = request.headers.get("Authorization")
        captured["trace_id"] = request.headers.get("X-Duvi-Trace-Id")
        captured["body"] = json.loads(request.content.decode("utf-8"))
        return httpx.Response(
            200,
            json={
                "id": "chatcmpl-bailian-123",
                "model": "qwen-plus",
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": json.dumps(
                                {
                                    "weak_node": "math.geometry.angle_bisector",
                                    "evidence": "Drew perpendicular instead of bisector",
                                }
                            ),
                        }
                    }
                ],
                "usage": {
                    "prompt_tokens": 300,
                    "completion_tokens": 80,
                    "prompt_tokens_details": {"cached_tokens": 100},
                },
            },
            request=request,
        )

    provider = BailianModelProvider(
        api_key="test-placeholder-key",
        transport=httpx.MockTransport(handler),
    )
    gateway = ModelGateway(provider=provider)
    prompt = ModelPrompt(
        system_instruction="Diagnose geometry error.",
        task_instruction="Output DiagnosisItem JSON.",
        prompt_version="diag-v1",
    )

    result = gateway.invoke_structured(
        task_name="diagnosis.analyze",
        prompt=prompt,
        schema=PydanticOutputSchema(DiagnosisItem, schema_name="diagnosis_v1"),
    )

    assert isinstance(result, ModelSuccess)
    assert result.value.weak_node == "math.geometry.angle_bisector"
    assert result.usage.tokens.input_tokens == 300
    assert result.usage.tokens.cached_input_tokens == 100
    assert result.usage.tokens.output_tokens == 80
    assert captured["url"] == f"{BAILIAN_DEFAULT_BASE_URL}/chat/completions"
    assert captured["auth"] == "Bearer test-placeholder-key"
    assert isinstance(captured["trace_id"], str)
    body = captured["body"]
    assert isinstance(body, dict)
    assert body["model"] == "qwen-plus"
    assert body["response_format"]["type"] == "json_schema"
    assert body["response_format"]["json_schema"]["strict"] is True


def test_bailian_maps_timeout_rate_limit_server_and_auth_errors() -> None:
    def timeout_handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("read timed out", request=request)

    timeout_provider = BailianModelProvider(
        api_key="test-key",
        transport=httpx.MockTransport(timeout_handler),
    )
    with pytest.raises(ProviderError) as exc_timeout:
        timeout_provider.complete_json(_sample_request())
    assert exc_timeout.value.kind is ModelFailureKind.TIMEOUT

    def rate_limit_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            429,
            headers={"Retry-After": "1.5"},
            json={"error": {"message": "Too many requests"}},
            request=request,
        )

    rl_provider = BailianModelProvider(
        api_key="test-key",
        transport=httpx.MockTransport(rate_limit_handler),
    )
    with pytest.raises(ProviderError) as exc_rl:
        rl_provider.complete_json(_sample_request())
    assert exc_rl.value.kind is ModelFailureKind.RATE_LIMITED
    assert exc_rl.value.retry_after_seconds == pytest.approx(1.5)

    def server_error_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(503, json={"message": "upstream overloaded"}, request=request)

    srv_provider = BailianModelProvider(
        api_key="test-key",
        transport=httpx.MockTransport(server_error_handler),
    )
    with pytest.raises(ProviderError) as exc_srv:
        srv_provider.complete_json(_sample_request())
    assert exc_srv.value.kind is ModelFailureKind.PROVIDER_ERROR

    secret_token = "sk-never-leak-this-secret"

    def auth_error_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            401,
            json={"error": {"message": f"Invalid key {secret_token}"}},
            request=request,
        )

    auth_provider = BailianModelProvider(
        api_key=secret_token,
        transport=httpx.MockTransport(auth_error_handler),
    )
    with pytest.raises(ProviderError) as exc_auth:
        auth_provider.complete_json(_sample_request())
    assert exc_auth.value.kind is ModelFailureKind.BAD_REQUEST
    assert secret_token not in exc_auth.value.message


def test_provider_factory_and_app_wiring_work_without_api_key() -> None:
    bailian_settings = Settings(llm_provider="bailian", dashscope_api_key=None, llm_api_key=None)
    provider = build_model_provider(bailian_settings)
    assert isinstance(provider, BailianModelProvider)
    assert provider.is_configured is False

    keyed_settings = Settings(llm_provider="bailian", dashscope_api_key="test-key")
    keyed_provider = build_model_provider(keyed_settings)
    assert isinstance(keyed_provider, BailianModelProvider)
    assert keyed_provider.is_configured is True

    fake_settings = Settings(llm_provider="fake")
    assert isinstance(build_model_provider(fake_settings), FakeModelProvider)

    with pytest.raises(ValueError, match="Unsupported llm_provider"):
        build_model_provider(Settings(llm_provider="unknown-vendor"))

    gateway = build_model_gateway(bailian_settings)
    assert isinstance(gateway, ModelGateway)

    app = create_app(bailian_settings)
    assert isinstance(app.state.model_gateway, ModelGateway)


def test_bailian_enforces_overall_deadline_on_slow_drip_stream() -> None:
    now = 0.0

    class SlowDripStream(httpx.SyncByteStream):
        def __iter__(self):
            nonlocal now
            for piece in (b'{"choices":', b" []}"):
                now += 3.0
                yield piece

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, stream=SlowDripStream(), request=request)

    provider = BailianModelProvider(
        api_key="test-key",
        transport=httpx.MockTransport(handler),
        monotonic=lambda: now,
    )

    with pytest.raises(ProviderError) as exc:
        provider.complete_json(_sample_request())
    assert exc.value.kind is ModelFailureKind.TIMEOUT
