import ast
import json
import re
from pathlib import Path

from duvi_api.interfaces.http.app import create_app

REPO_ROOT = Path(__file__).resolve().parents[4]
API_SRC = REPO_ROOT / "services" / "api" / "src" / "duvi_api"
MAX_AGENTS_LINES = 150
MAX_SOURCE_LINES = 500
FORBIDDEN_DOMAIN_IMPORTS = {
    "fastapi",
    "pydantic",
    "pydantic_settings",
    "httpx",
    "sqlalchemy",
    "psycopg",
    "boto3",
    "openai",
    "anthropic",
    "uvicorn",
}


def _imported_modules(file_path: Path) -> set[str]:
    tree = ast.parse(file_path.read_text(encoding="utf-8"))
    modules: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                modules.add(alias.name)
        elif isinstance(node, ast.ImportFrom) and node.module:
            modules.add(node.module)
    return modules


def test_agents_md_stays_within_line_budget() -> None:
    lines = (REPO_ROOT / "AGENTS.md").read_text(encoding="utf-8").splitlines()
    assert len(lines) <= MAX_AGENTS_LINES, (
        f"AGENTS.md has {len(lines)} lines (> {MAX_AGENTS_LINES})"
    )


def test_source_and_test_files_stay_under_500_lines() -> None:
    offenders: list[str] = []
    for base in (REPO_ROOT / "services", REPO_ROOT / "apps"):
        if not base.exists():
            continue
        for path in base.rglob("*"):
            if (
                path.suffix not in {".py", ".dart"}
                or ".venv" in path.parts
                or ".dart_tool" in path.parts
            ):
                continue
            line_count = len(path.read_text(encoding="utf-8").splitlines())
            if line_count > MAX_SOURCE_LINES:
                offenders.append(f"{path.relative_to(REPO_ROOT)} ({line_count} lines)")
    assert not offenders, f"Files exceeding {MAX_SOURCE_LINES} lines: {offenders}"


def test_domain_layer_imports_no_frameworks_or_outer_layers() -> None:
    violations: list[str] = []
    for path in (API_SRC / "domain").rglob("*.py"):
        for mod in _imported_modules(path):
            root_mod = mod.split(".")[0]
            if root_mod in FORBIDDEN_DOMAIN_IMPORTS:
                violations.append(f"{path.name} imports forbidden external module '{mod}'")
            if mod.startswith(
                ("duvi_api.application", "duvi_api.infrastructure", "duvi_api.interfaces")
            ):
                violations.append(f"{path.name} imports outer layer '{mod}'")
    assert not violations, f"Domain boundary violations: {violations}"


def test_application_layer_imports_no_infrastructure_or_interfaces() -> None:
    violations: list[str] = []
    for path in (API_SRC / "application").rglob("*.py"):
        for mod in _imported_modules(path):
            if mod.startswith(("duvi_api.infrastructure", "duvi_api.interfaces")):
                violations.append(f"{path.name} imports outer layer '{mod}'")
    assert not violations, f"Application boundary violations: {violations}"


def test_markdown_relative_links_exist_and_no_cjk_in_docs() -> None:
    link_re = re.compile(r"\[[^\]]+\]\(([^)]+)\)")
    cjk_re = re.compile(r"[\u4e00-\u9fff]")
    errors: list[str] = []

    for md in REPO_ROOT.rglob("*.md"):
        if any(part in {".git", ".venv", "node_modules", ".dart_tool"} for part in md.parts):
            continue
        text = md.read_text(encoding="utf-8")
        rel = md.relative_to(REPO_ROOT)
        if cjk_re.search(text):
            errors.append(f"Non-English CJK text in {rel}")
        for match in link_re.finditer(text):
            target = match.group(1)
            if target.startswith(("http://", "https://", "#")):
                continue
            resolved = (md.parent / target.split("#")[0]).resolve()
            if not resolved.exists():
                errors.append(f"Broken link in {rel}: {target}")
    assert not errors, f"Documentation check failures: {errors}"


def test_openapi_contract_matches_live_app() -> None:
    contract_path = REPO_ROOT / "packages" / "contracts" / "openapi.json"
    assert contract_path.exists(), (
        "Run scripts/export_openapi.py to generate packages/contracts/openapi.json"
    )
    committed = json.loads(contract_path.read_text(encoding="utf-8"))
    live = create_app().openapi()
    assert committed == live, "packages/contracts/openapi.json is out of date; re-run export script"
