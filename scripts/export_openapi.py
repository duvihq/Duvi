"""Export FastAPI OpenAPI and shared persistence schemas."""

import json
from pathlib import Path

from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.persistence_schemas import persistence_json_schema

REPO_ROOT = Path(__file__).resolve().parents[1]
CONTRACT_DIR = REPO_ROOT / "packages" / "contracts"


def main() -> None:
    CONTRACT_DIR.mkdir(parents=True, exist_ok=True)
    for name, schema in (
        ("openapi.json", create_app().openapi()),
        ("persistence.schema.json", persistence_json_schema()),
    ):
        path = CONTRACT_DIR / name
        path.write_text(json.dumps(schema, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(f"Wrote {path.relative_to(REPO_ROOT)}")


if __name__ == "__main__":
    main()
