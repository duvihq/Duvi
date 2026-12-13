from datetime import UTC, date, datetime
from decimal import Decimal

import pytest

from duvi_api.domain.models import AssetKey, KnowledgeNodeId, LearnerId, QuestionId
from duvi_api.domain.persistence import (
    AssetReference,
    QuestionVersion,
    RubricVersion,
    ScoreRecord,
    StepScore,
    StudyPlan,
    StudyTask,
    StudyTaskKind,
)
from duvi_api.interfaces.http.persistence_schemas import ScoreRecordDto

NODE = KnowledgeNodeId("math.geometry")


@pytest.mark.parametrize("key", ("https://cdn.example/a.png", "figures/../x.png", "/media/x"))
def test_asset_reference_rejects_nonlogical_paths(key: str) -> None:
    with pytest.raises(ValueError, match="logical asset key"):
        AssetReference(AssetKey(key), 1)


def test_plan_rejects_over_budget_tasks() -> None:
    task = StudyTask("practice", StudyTaskKind.REMEDIATION, 15, "Review geometry", (NODE,))
    with pytest.raises(ValueError, match="budget"):
        StudyPlan(LearnerId("learner"), date(2026, 2, 1), 1, 10, (task,))


def test_score_contract_keeps_exact_points_without_grade_band() -> None:
    ref = RubricVersion(QuestionVersion(QuestionId("question"), 1), 2)
    step = StepScore("item-1", ref, "method", Decimal("0.125"), "Identifies a property")
    stamp = datetime(2026, 2, 1, tzinfo=UTC)
    with pytest.raises(ValueError, match="sum"):
        ScoreRecord(
            "score",
            LearnerId("learner"),
            stamp,
            Decimal("1"),
            Decimal("2"),
            "mixed",
            (NODE,),
            (step,),
        )
    score = ScoreRecord(
        "score",
        LearnerId("learner"),
        stamp,
        Decimal("0.125"),
        Decimal("2"),
        "mixed",
        (NODE,),
        (step,),
    )
    wire = ScoreRecordDto.model_validate(score, from_attributes=True).model_dump(mode="json")
    assert wire["raw_score"] == "0.125"
    assert wire["steps"][0]["awarded"] == "0.125"
    assert "band" not in wire
