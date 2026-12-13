from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class ScoringPoint:
    step: str
    evidence: str
    points: int


@dataclass(frozen=True)
class DocumentQuestion:
    number: int
    prompt: str
    answer: str
    scoring: tuple[ScoringPoint, ...]


@dataclass(frozen=True)
class DocumentPaper:
    title: str
    questions: tuple[DocumentQuestion, ...]


class DocumentImporter(Protocol):
    def parse(self, source: bytes) -> DocumentPaper: ...
