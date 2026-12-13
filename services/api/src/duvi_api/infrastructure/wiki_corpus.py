from pathlib import Path
from typing import Annotated, Self

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, TypeAdapter, model_validator

from duvi_api.application.wiki_eval import WikiRecallCase
from duvi_api.domain.models import KnowledgeNodeId
from duvi_api.domain.wiki import WikiCard

type _Text = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]
type _NodeId = Annotated[str, StringConstraints(pattern=r"^[a-z][a-z0-9_.]*$")]
type _Difficulty = Annotated[float, Field(ge=0, le=1)]


class _SeedCard(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    slug: str = Field(pattern=r"^[a-z][a-z0-9-]*$")
    version: int = Field(gt=0, le=2147483647)
    knowledge_node_id: _NodeId
    prerequisites: tuple[_NodeId, ...]
    difficulty_band: tuple[_Difficulty, _Difficulty]
    title: _Text
    aliases: tuple[_Text, ...]
    body: str

    @model_validator(mode="after")
    def validate_difficulty(self) -> Self:
        if self.difficulty_band[0] > self.difficulty_band[1]:
            raise ValueError("difficulty_band must be in ascending order")
        return self

    @model_validator(mode="after")
    def validate_body(self) -> Self:
        if not self.body.strip():
            raise ValueError("body must not be blank")
        return self

    def to_card(self) -> WikiCard:
        return WikiCard(
            self.slug,
            self.version,
            KnowledgeNodeId(self.knowledge_node_id),
            tuple(map(KnowledgeNodeId, self.prerequisites)),
            self.difficulty_band,
            self.title,
            self.aliases,
            self.body,
        )


def load_wiki_cards(path: Path) -> tuple[WikiCard, ...]:
    rows = TypeAdapter(list[_SeedCard]).validate_json(path.read_bytes())
    return tuple(row.to_card() for row in rows)


class _GoldenQuery(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    query: _Text
    relevant: frozenset[_Text] = Field(min_length=1)


def load_wiki_recall_cases(path: Path) -> tuple[WikiRecallCase, ...]:
    rows = TypeAdapter(list[_GoldenQuery]).validate_json(path.read_bytes())
    return tuple(WikiRecallCase(row.query, row.relevant) for row in rows)
