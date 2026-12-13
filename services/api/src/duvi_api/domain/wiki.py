from dataclasses import dataclass
from unicodedata import normalize

from duvi_api.domain.models import KnowledgeNodeId

type Embedding = tuple[float, ...]


@dataclass(frozen=True)
class WikiCard:
    slug: str
    version: int
    knowledge_node_id: KnowledgeNodeId
    prerequisites: tuple[KnowledgeNodeId, ...]
    difficulty_band: tuple[float, float]
    title: str
    aliases: tuple[str, ...]
    body: str

    def embedding_text(self) -> str:
        return "\n".join((self.title, *self.aliases, self.body))


def normalize_keyword(text: str) -> str:
    return " ".join(normalize("NFKC", text).casefold().split())
