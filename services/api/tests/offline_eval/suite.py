from hashlib import sha256
from pathlib import Path
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, FiniteFloat

FROZEN_DIGESTS: dict[str, dict[str, str]] = {
    "v1": {
        "gold.json": "ceb644b2485d1f539b7d9152b055780c4db0cd31b73f758a893731f50bedeb97",
        "baseline.json": "3bd0029a37ac35c8f7cc6c17bf5429c21fe64f357a4313d69841794b5fd259f6",
    },
}
Text = Annotated[str, Field(min_length=1)]
Points = Annotated[FiniteFloat, Field(ge=0)]


class FrozenModel(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True)


class ObjectiveInput(FrozenModel):
    id: Text
    prompt: Text
    choices: Annotated[tuple[Text, ...], Field(min_length=2)]
    correct_choice_index: Annotated[int, Field(ge=0)]
    selected_choice_index: Annotated[int, Field(ge=0)]
    max_points: Annotated[FiniteFloat, Field(gt=0)]


class Criterion(FrozenModel):
    evidence: Text
    points: Annotated[FiniteFloat, Field(gt=0)]


class FreeResponseInput(FrozenModel):
    id: Text
    prompt: Text
    answer: Text
    rubric: Annotated[tuple[Criterion, ...], Field(min_length=1)]


class ObjectiveCase(FrozenModel):
    request: ObjectiveInput
    gold_points: Points


class FreeResponseCase(FrozenModel):
    request: FreeResponseInput
    gold_points: Points


class RecognitionCase(FrozenModel):
    id: Text
    source: Text
    transcript: Text


class Card(FrozenModel):
    id: Text
    text: Text


class RetrievalCase(FrozenModel):
    id: Text
    query: Text
    relevant_card_ids: Annotated[frozenset[Text], Field(min_length=1)]


class Gold(FrozenModel):
    objective: Annotated[tuple[ObjectiveCase, ...], Field(min_length=1)]
    free_response: Annotated[tuple[FreeResponseCase, ...], Field(min_length=1)]
    recognition: Annotated[tuple[RecognitionCase, ...], Field(min_length=1)]
    cards: Annotated[tuple[Card, ...], Field(min_length=1)]
    retrieval: Annotated[tuple[RetrievalCase, ...], Field(min_length=1)]
    retrieval_k: Annotated[int, Field(gt=0)]


class Gate(FrozenModel):
    direction: Literal["max", "min"]
    baseline: Points
    tolerance: Points
    budget: Points

    def bound(self) -> float:
        if self.direction == "max":
            return min(self.baseline + self.tolerance, self.budget)
        return max(self.baseline - self.tolerance, self.budget)


class Baseline(FrozenModel):
    metrics: Annotated[dict[Text, Gate], Field(min_length=1)]


def load_suite(directory: Path) -> tuple[Gold, Baseline]:
    digests = FROZEN_DIGESTS.get(directory.name)
    if digests is None:
        raise ValueError(f"Unknown frozen suite version: {directory.name}")

    artifacts: dict[str, bytes] = {}
    for filename, expected in digests.items():
        path = directory / filename
        contents = path.read_bytes()
        if sha256(contents).hexdigest() != expected:
            raise ValueError(f"Frozen artifact checksum mismatch: {path}")
        artifacts[filename] = contents

    return (
        Gold.model_validate_json(artifacts["gold.json"]),
        Baseline.model_validate_json(artifacts["baseline.json"]),
    )
