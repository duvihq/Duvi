import argparse
import json
import os
from dataclasses import asdict
from pathlib import Path

from duvi_api.application.wiki import ingest_wiki, rank_wiki
from duvi_api.application.wiki_eval import evaluate_wiki
from duvi_api.infrastructure.bge_m3 import LocalBgeM3
from duvi_api.infrastructure.wiki_corpus import load_wiki_cards, load_wiki_recall_cases
from duvi_api.infrastructure.wiki_store import PostgresWikiStore


def main() -> None:
    parser = argparse.ArgumentParser(description="Manage and evaluate the LM Wiki index")
    parser.add_argument("--model-path", type=Path, required=True, help="Local BGE-M3 model files")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("ingest").add_argument("corpus", type=Path)
    search = commands.add_parser("search")
    search.add_argument("query")
    search.add_argument("--limit", type=int, default=5)
    commands.add_parser("evaluate").add_argument("golden", type=Path)
    args = parser.parse_args()
    if not (dsn := os.environ.get("DUVI_WIKI_DATABASE_URL")):
        parser.error("Set DUVI_WIKI_DATABASE_URL to a PostgreSQL connection string")
    store = PostgresWikiStore(dsn)
    embedder = LocalBgeM3(args.model_path)
    match args.command:
        case "ingest":
            cards = load_wiki_cards(args.corpus)
            store.migrate()
            ingest_wiki(cards, store, embedder)
            print(f"Indexed {len(cards)} card versions with {embedder.model_id}")
        case "search":
            rankings = rank_wiki(args.query, store, embedder, limit=args.limit)
            print(json.dumps([asdict(card) for card in rankings.hybrid], ensure_ascii=False))
        case "evaluate":
            report = evaluate_wiki(
                load_wiki_recall_cases(args.golden),
                lambda query: rank_wiki(query, store, embedder),
            )
            print(json.dumps({"model_id": embedder.model_id, **asdict(report)}, indent=2))
        case _:
            parser.error("Unknown wiki command")


if __name__ == "__main__":
    main()
