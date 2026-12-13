import argparse
import os
from hashlib import sha256
from importlib.resources import files

import psycopg


def migrate(database_url: str) -> tuple[str, ...]:
    resources = files("duvi_api.infrastructure").joinpath("sql")
    migrations = sorted(
        (entry for entry in resources.iterdir() if entry.name.endswith(".sql")),
        key=lambda entry: entry.name,
    )
    applied: list[str] = []
    with psycopg.connect(database_url) as db:
        db.execute("SELECT pg_advisory_xact_lock(44753621013026001)")
        db.execute(
            "CREATE TABLE IF NOT EXISTS duvi_migrations ("
            "name text PRIMARY KEY, checksum text NOT NULL, "
            "applied_at timestamptz NOT NULL DEFAULT now())"
        )
        recorded = dict(
            db.execute("SELECT name, checksum FROM duvi_migrations ORDER BY name").fetchall()
        )
        names = [entry.name for entry in migrations]
        if list(recorded) != names[: len(recorded)]:
            raise RuntimeError("Applied migrations are not a prefix of the source migrations.")
        for entry in migrations:
            source = entry.read_bytes()
            checksum = sha256(source).hexdigest()
            if entry.name in recorded:
                if recorded[entry.name] != checksum:
                    raise RuntimeError(f"Applied migration changed: {entry.name}")
                continue
            db.execute(source)
            db.execute(
                "INSERT INTO duvi_migrations (name, checksum) VALUES (%s, %s)",
                (entry.name, checksum),
            )
            applied.append(entry.name)
    return tuple(applied)


def main() -> None:
    parser = argparse.ArgumentParser(description="Apply Duvi PostgreSQL migrations.")
    parser.parse_args()
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        parser.error("DATABASE_URL is required.")
    applied = migrate(database_url)
    print(f"Applied: {', '.join(applied)}" if applied else "Schema is up to date.")


if __name__ == "__main__":
    main()
