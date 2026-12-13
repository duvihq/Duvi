import ast
import json
import re
from pathlib import Path

from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.persistence_schemas import persistence_json_schema

REPO_ROOT = Path(__file__).resolve().parents[4]
API_SRC = REPO_ROOT / "services" / "api" / "src" / "duvi_api"
MAX_AGENTS_LINES = 150
MAX_SOURCE_LINES = 500
ALLOWED_ENV_EXAMPLE_DEFAULTS = {"APP_ENV": "development"}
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
    "PIL",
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


def test_no_empty_or_bare_except_in_backend_src() -> None:
    violations: list[str] = []
    for path in API_SRC.rglob("*.py"):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if not isinstance(node, ast.ExceptHandler):
                continue
            rel = path.relative_to(REPO_ROOT)
            if node.type is None:
                violations.append(f"{rel}:{node.lineno} uses bare except")
            if len(node.body) == 1 and isinstance(node.body[0], ast.Pass):
                violations.append(f"{rel}:{node.lineno} swallows exception with pass")
            if (
                len(node.body) == 1
                and isinstance(node.body[0], ast.Expr)
                and isinstance(node.body[0].value, ast.Constant)
                and node.body[0].value.value is Ellipsis
            ):
                violations.append(f"{rel}:{node.lineno} swallows exception with ellipsis")
    assert not violations, f"Silent exception handling violations: {violations}"


def test_no_shell_injection_or_dynamic_eval_in_backend_src() -> None:
    violations: list[str] = []
    for path in API_SRC.rglob("*.py"):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        rel = path.relative_to(REPO_ROOT)
        for node in ast.walk(tree):
            if not isinstance(node, ast.Call):
                continue
            if isinstance(node.func, ast.Name) and node.func.id in {"eval", "exec"}:
                violations.append(f"{rel}:{node.lineno} calls {node.func.id}()")
            if isinstance(node.func, ast.Attribute) and node.func.attr in {"system", "popen"}:
                violations.append(f"{rel}:{node.lineno} calls .{node.func.attr}()")
            for kw in node.keywords:
                if (
                    kw.arg == "shell"
                    and isinstance(kw.value, ast.Constant)
                    and kw.value.value is True
                ):
                    violations.append(f"{rel}:{node.lineno} passes shell=True")
    assert not violations, f"Unsafe execution violations: {violations}"


def test_env_example_contains_placeholders_only() -> None:
    env_example = REPO_ROOT / ".env.example"
    violations: list[str] = []
    for lineno, raw in enumerate(env_example.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        if value and ALLOWED_ENV_EXAMPLE_DEFAULTS.get(key) != value:
            violations.append(f".env.example:{lineno} has non-empty value for {key}")
    assert not violations, f".env.example placeholder violations: {violations}"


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


def test_persistence_contract_matches_dto_schemas() -> None:
    path = REPO_ROOT / "packages" / "contracts" / "persistence.schema.json"
    assert json.loads(path.read_text(encoding="utf-8")) == persistence_json_schema()


def test_github_workflows_enforce_security_and_timeout_invariants() -> None:
    workflows_dir = REPO_ROOT / ".github" / "workflows"
    workflow_files = sorted(workflows_dir.glob("*.yml"))
    assert workflow_files, "Expected at least one workflow under .github/workflows/"

    violations: list[str] = []
    for wf in workflow_files:
        text = wf.read_text(encoding="utf-8")
        rel = wf.relative_to(REPO_ROOT)
        if not re.search(r"^permissions:\s*\{\}\s*$", text, re.MULTILINE):
            violations.append(f"{rel} must set top-level 'permissions: {{}}'")
        if not re.search(r"^concurrency:\s*$", text, re.MULTILINE):
            violations.append(f"{rel} must configure top-level 'concurrency:'")

        checkout_count = len(re.findall(r"uses:\s*actions/checkout@", text))
        no_persist_count = len(re.findall(r"persist-credentials:\s*false", text))
        if no_persist_count < checkout_count:
            violations.append(
                f"{rel} has {checkout_count} checkout steps but only "
                f"{no_persist_count} with 'persist-credentials: false'"
            )

        jobs_match = re.search(r"^jobs:\s*\n", text, re.MULTILINE)
        if jobs_match is None:
            violations.append(f"{rel} is missing a top-level 'jobs:' section")
            continue
        jobs_section = text[jobs_match.end() :]
        job_headers = re.findall(r"^  [a-zA-Z0-9_-]+:\s*$", jobs_section, re.MULTILINE)
        timeout_count = len(
            re.findall(r"^    timeout-minutes:\s*\d+\s*$", jobs_section, re.MULTILINE)
        )
        if timeout_count < len(job_headers):
            violations.append(
                f"{rel} defines {len(job_headers)} jobs but only "
                f"{timeout_count} specify 'timeout-minutes'"
            )
    assert not violations, f"Workflow policy violations: {violations}"


def test_web_runner_contains_only_assets_and_resolves_its_manifest() -> None:
    client = REPO_ROOT / "apps" / "client"
    web = client / "web"
    assert not list(web.rglob("*.dart")), "Keep analyzed Flutter source under lib/"
    manifest = json.loads((web / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["name"] == "Duvi"
    assert manifest["icons"]
    for icon in manifest["icons"]:
        source = icon["src"]
        assert source.startswith("assets/")
        assert (client / source.removeprefix("assets/")).is_file()
