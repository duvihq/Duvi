import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

from duvi_api.application.diagnosis_service import DiagnosisService
from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.diagnosis import ErrorCause
from duvi_api.domain.models import KnowledgeNodeId, LearnerId, MasterySnapshot
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.interfaces.http.diagnosis_app import DiagnosisDto, build_diagnosis_router

NODE = "math.geometry.angle_bisector"
QUESTION = "In triangle ABC, AD bisects angle A and meets BC at D. Given BD=3, DC=5, find AB/AC."
STEP = "Take the midpoint D of BC, so BD:DC=1:1."


class FixedMastery:
    def get_snapshot(self, learner_id: LearnerId) -> MasterySnapshot:
        return MasterySnapshot(learner_id=learner_id, node_scores={KnowledgeNodeId(NODE): 0.7})


def _client(provider: FakeModelProvider) -> httpx.Client:
    service = DiagnosisService(gateway=ModelGateway(provider=provider), mastery=FixedMastery())
    app = FastAPI()
    app.include_router(build_diagnosis_router(service))
    return TestClient(app)


def _body(teacher_mark: str = "incorrect") -> dict[str, object]:
    return {
        "learner_id": "student-1",
        "item_id": "q-bisector-01",
        "question_latex": QUESTION,
        "student_step_latex": STEP,
        "teacher_mark": teacher_mark,
        "node_ids": [NODE],
    }


def test_diagnosis_endpoint_returns_evidence_quoting_the_step() -> None:
    provider = FakeModelProvider(
        responses=[
            {
                "causes": [
                    {
                        "cause": ErrorCause.MODEL_NOT_ACQUIRED.value,
                        "confidence": 0.9,
                        "evidence": STEP,
                        "node_ids": [NODE],
                    }
                ]
            }
        ]
    )

    response = _client(provider).post("/v1/diagnosis/attempts", json=_body())

    assert response.status_code == 200
    body = DiagnosisDto.model_validate(response.json())
    assert body.available is True
    assert body.causes[0].evidence == STEP
    assert body.depth == "model_application"


def test_diagnosis_endpoint_reports_unavailable_instead_of_inventing_a_cause() -> None:
    response = _client(FakeModelProvider()).post("/v1/diagnosis/attempts", json=_body())

    assert response.status_code == 200
    body = DiagnosisDto.model_validate(response.json())
    assert body.available is False
    assert body.causes == []


def test_diagnosis_endpoint_rejects_an_unknown_teacher_mark() -> None:
    response = _client(FakeModelProvider()).post(
        "/v1/diagnosis/attempts", json=_body(teacher_mark="maybe")
    )

    assert response.status_code == 422
