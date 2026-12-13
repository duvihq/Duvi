import re
import shutil
import subprocess
from pathlib import Path

import pytest

from duvi_api.interfaces.http.content_app import CONSOLE


def test_manifest_preview_accepts_question_without_figures() -> None:
    _check_preview("figures")


def test_preview_prefers_display_names_to_internal_ids() -> None:
    _check_preview("displayNames")


def test_math_fallback_keeps_following_punctuation_with_warning() -> None:
    _check_preview("punctuation")


def test_math_fallback_styles_keep_source_and_warning_inline() -> None:
    css = (CONSOLE / "console.css").read_text(encoding="utf-8")
    assert re.search(r"\.math-fallback\s*\{[^}]*\bdisplay:\s*inline-block\s*;", css)
    assert re.search(r"\.math-warning\s*>\s*small\s*\{[^}]*\bdisplay:\s*inline\s*;", css)


def test_preview_renders_solution_model_prerequisites_and_error_causes() -> None:
    _check_preview("solutionModel")


def test_docx_validation_reports_localized_or_original_detail() -> None:
    _check_preview("validation")


def _check_preview(case: str) -> None:
    node = shutil.which("node")
    if not node:
        pytest.skip("Node.js is needed to exercise the console script")
    regression = Path(__file__).with_name("content_console_preview.cjs")
    subprocess.run(
        [node, str(regression), str(CONSOLE / "console.js"), case], check=True, timeout=10
    )
