import json
from pathlib import Path

import pytest
from pydantic import ValidationError

from duvi_api.infrastructure.wiki_corpus import load_wiki_cards


def _write_card(path: Path, body: str) -> None:
    path.write_text(
        json.dumps(
            [
                {
                    "slug": "math-example",
                    "version": 1,
                    "knowledge_node_id": "math.example",
                    "prerequisites": [],
                    "difficulty_band": [0.25, 0.5],
                    "title": "Example",
                    "aliases": [],
                    "body": body,
                }
            ]
        ),
        encoding="utf-8",
    )


def test_corpus_preserves_markdown_indentation_and_trailing_spaces(tmp_path: Path) -> None:
    path = tmp_path / "cards.json"
    body = "    x = 6\n    y = 3\n\nA hard line break.  \nNext line.\n"
    _write_card(path, body)

    (card,) = load_wiki_cards(path)
    assert card.body == body


def test_corpus_rejects_whitespace_only_body(tmp_path: Path) -> None:
    path = tmp_path / "cards.json"
    _write_card(path, "\n  \t")

    with pytest.raises(ValidationError, match="body must not be blank"):
        load_wiki_cards(path)
