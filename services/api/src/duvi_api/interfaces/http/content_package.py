from collections.abc import Sequence
from hashlib import sha256
from typing import Annotated, Literal

from pydantic import Field, model_validator

from duvi_api.application.content_import import ReuseEntry
from duvi_api.interfaces.http.content_policies import StrictBody

Slug = Annotated[str, Field(pattern=r"^[a-z0-9][a-z0-9-]{0,63}$")]
ContentNodeKey = Annotated[
    str,
    Field(pattern=r"^([a-z0-9][a-z0-9-]{0,63}|[a-z0-9_]+(\.[a-z0-9_]+)+)$", max_length=128),
]
QuestionKey = Annotated[str, Field(pattern=r"^[a-f0-9]{64}:[a-z0-9-]{1,64}$")]
Version = Annotated[int, Field(ge=1, le=2_147_483_647)]
Line = Annotated[str, Field(min_length=1, max_length=240)]
Prose = Annotated[str, Field(min_length=1, max_length=4000)]


def _is_empty(values: Sequence[object]) -> bool:
    return not values


class Asset(StrictBody):
    key: Annotated[str, Field(pattern=r"^[a-z0-9_-]+(?:/[a-z0-9_.-]+)*$", max_length=256)]
    version: Version


class Criterion(StrictBody):
    id: Slug
    description: Line
    evidence: Line
    points: Annotated[int, Field(ge=1, le=150)]


class ErrorCause(StrictBody):
    tag: Slug
    label: Line
    cause: Prose


class NodeLesson(StrictBody):
    kind: Literal["node_lesson"]
    node: ContentNodeKey
    title: Line
    text: Prose
    # Omit empty optional lists on serialization so legacy lesson digests and
    # Tier 1 reuse payloads remain byte-identical across schema upgrades.
    prerequisites: Annotated[list[ContentNodeKey], Field(max_length=12)] = Field(
        default_factory=list[ContentNodeKey], exclude_if=_is_empty
    )
    error_causes: Annotated[list[ErrorCause], Field(max_length=16)] = Field(
        default_factory=list[ErrorCause], exclude_if=_is_empty
    )
    assets: Annotated[list[Asset], Field(max_length=12)] = Field(default_factory=list[Asset])

    @model_validator(mode="after")
    def lesson_refs_are_valid(self) -> "NodeLesson":
        if self.node in self.prerequisites:
            raise ValueError("A node lesson cannot list itself as a prerequisite.")
        if len(set(self.prerequisites)) != len(self.prerequisites):
            raise ValueError("Prerequisite node IDs must be unique.")
        if len({item.tag for item in self.error_causes}) != len(self.error_causes):
            raise ValueError("Error cause tags must be unique within a node lesson.")
        return self


class SolutionModel(StrictBody):
    kind: Literal["solution_model"]
    id: Slug
    node: ContentNodeKey
    title: Line
    common_features: Prose
    general_procedure: Annotated[list[Line], Field(min_length=1, max_length=12)]
    applicability_conditions: Prose
    boundary_cases: Prose
    linked_question_ids: Annotated[list[Slug], Field(min_length=2, max_length=6)]

    @model_validator(mode="after")
    def linked_questions_are_unique(self) -> "SolutionModel":
        if len(set(self.linked_question_ids)) != len(self.linked_question_ids):
            raise ValueError("Linked question IDs must be unique.")
        return self


class LinkedQuestion(StrictBody):
    id: Slug
    question_key: QuestionKey


class PublishedSolutionModel(SolutionModel):
    linked_questions: Annotated[list[LinkedQuestion], Field(min_length=2, max_length=6)]

    @model_validator(mode="after")
    def linked_question_keys_match_ids(self) -> "PublishedSolutionModel":
        if [item.id for item in self.linked_questions] != self.linked_question_ids:
            raise ValueError("Published linked questions must match linked_question_ids.")
        return self


class Question(StrictBody):
    kind: Literal["question"]
    id: Slug
    nodes: Annotated[list[ContentNodeKey], Field(min_length=1, max_length=12)]
    prompt_latex: Prose
    worked_solution_latex: Prose
    validation_record: Slug
    error_tags: Annotated[list[Slug], Field(min_length=1, max_length=20)]
    rubric: Annotated[list[Criterion], Field(min_length=1, max_length=24)]
    figures: Annotated[list[Asset], Field(max_length=12)] = Field(default_factory=list[Asset])

    @model_validator(mode="after")
    def criteria_are_unique(self) -> "Question":
        if len({criterion.id for criterion in self.rubric}) != len(self.rubric):
            raise ValueError("Rubric criteria IDs must be unique.")
        return self


Artifact = Annotated[NodeLesson | SolutionModel | Question, Field(discriminator="kind")]


class Package(StrictBody):
    schema_version: Literal[1]
    package: Slug
    version: Version
    title: Line
    provenance: Line
    artifacts: Annotated[list[Artifact], Field(min_length=1, max_length=40)]

    @model_validator(mode="after")
    def artifact_ids_are_unique(self) -> "Package":
        nodes = [item.node for item in self.artifacts if isinstance(item, NodeLesson)]
        models = [item for item in self.artifacts if isinstance(item, SolutionModel)]
        questions = [item.id for item in self.artifacts if isinstance(item, Question)]
        if (
            len(set(nodes)) != len(nodes)
            or len({item.id for item in models}) != len(models)
            or len(set(questions)) != len(questions)
        ):
            raise ValueError(
                "Node lessons, solution models, and question IDs must be unique in a package."
            )
        question_ids = set(questions)
        for model in models:
            if not set(model.linked_question_ids).issubset(question_ids):
                raise ValueError(f"Solution model '{model.id}' references an unknown question ID.")
        keys = [(entry.tier, entry.key) for entry in self.entries()]
        if len(set(keys)) != len(keys):
            raise ValueError("Artifact reuse keys must be unique in a package.")
        return self

    @staticmethod
    def _question_key(question: Question) -> str:
        content = question.model_dump_json(exclude={"id", "validation_record"})
        return f"{sha256(content.encode()).hexdigest()}:{question.validation_record}"

    def entries(self) -> tuple[ReuseEntry, ...]:
        question_keys = {
            item.id: self._question_key(item)
            for item in self.artifacts
            if isinstance(item, Question)
        }
        entries: list[ReuseEntry] = []
        for item in self.artifacts:
            if isinstance(item, NodeLesson):
                entries.append(ReuseEntry(1, f"{item.node}:{self.version}", item.model_dump_json()))
            elif isinstance(item, SolutionModel):
                published = PublishedSolutionModel(
                    kind=item.kind,
                    id=item.id,
                    node=item.node,
                    title=item.title,
                    common_features=item.common_features,
                    general_procedure=item.general_procedure,
                    applicability_conditions=item.applicability_conditions,
                    boundary_cases=item.boundary_cases,
                    linked_question_ids=item.linked_question_ids,
                    linked_questions=[
                        LinkedQuestion(id=qid, question_key=question_keys[qid])
                        for qid in item.linked_question_ids
                    ],
                )
                entries.append(
                    ReuseEntry(
                        1,
                        f"model:{item.node}:{item.id}:{self.version}",
                        published.model_dump_json(),
                    )
                )
            else:
                entries.append(ReuseEntry(2, question_keys[item.id], item.model_dump_json()))
        return tuple(entries)
