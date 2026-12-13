from io import BytesIO
from pathlib import Path
from xml.sax.saxutils import escape
from zipfile import ZipFile

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from httpx import Client

from duvi_api.domain.content_review import ContentError
from duvi_api.infrastructure.content_docx import WordPaperAdapter
from duvi_api.interfaces.http.content_app import create_console_app

_ORIGINAL = (
    "Original practice paper",
    "二、原创新题试题",
    "一、单项选择题(每小题 5 分)",
    "1. What is the value of 2 + 2? A. 4 B. 7",
    "四、解答题",
    "2. Solve 4x + 7 = 31.",
    "(1) Isolate the term containing x.",
    "(2) Find x.",
    "三、原创新题参考答案",
    "题号",
    "1",
    "答案",
    "A",
    "四、解答题参考答案与答题要点",
    "【2 题(5 分)参考答案】",
    "Subtract seven: 4x = 24.",
    "Divide by four: x = 6.",
    "四、解答题评分标准",
    "2 题(5 分)方程",
    "步骤",
    "得分点",
    "分值",
    "Isolate the term",
    "Writes 4x = 24.",
    "约 2 分",
    "Solve the equation",
    "Writes x = 6.",
    "约 3 分",
)


def _p(line: str) -> str:
    text = "</w:t><w:br/><w:t>".join(map(escape, line.split("\n")))
    return f"<w:p><w:r><w:t>{text}</w:t></w:r></w:p>"


def _table(*rows: tuple[str, ...]) -> str:
    return (
        "<w:tbl>"
        + "".join(
            "<w:tr>" + "".join(f"<w:tc>{_p(cell)}</w:tc>" for cell in row) + "</w:tr>"
            for row in rows
        )
        + "</w:tbl>"
    )


def _docx(
    lines: tuple[str, ...],
    answer_table: str | None = None,
    *,
    numbered: bool = False,
    worked_table: str = "",
) -> bytes:
    start = lines.index("题号")
    paragraphs = (
        "".join(map(_p, lines[:start]))
        + (answer_table or _table(lines[start : start + 2], lines[start + 2 : start + 4]))
        + "".join(map(_p, lines[start + 4 :]))
    )
    if worked_table:
        heading = _p("四、解答题评分标准")
        paragraphs = paragraphs.replace(heading, worked_table + heading, 1)
    namespace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    source = BytesIO()
    with ZipFile(source, "w") as archive:
        if numbered:
            prompt = _p(lines[5])
            properties = (
                '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="4"/></w:numPr></w:pPr>'
            )
            paragraphs = paragraphs.replace(prompt, properties + prompt[len("<w:p>") :])
            archive.writestr(
                "word/numbering.xml",
                f'<w:numbering xmlns:w="{namespace}">'
                '<w:abstractNum w:abstractNumId="3"><w:lvl w:ilvl="0">'
                '<w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/>'
                '</w:lvl></w:abstractNum><w:num w:numId="4"><w:abstractNumId w:val="3"/>'
                '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="2"/></w:lvlOverride>'
                "</w:num></w:numbering>",
            )
        archive.writestr(
            "word/document.xml",
            f'<w:document xmlns:w="{namespace}"><w:body>{paragraphs}</w:body></w:document>',
        )
    return source.getvalue()


def test_blank_answer_cell_cannot_consume_following_table() -> None:
    table = _table(("题号", "1", "3"), ("答案", "", "B")) + _table(("unrelated",))
    with pytest.raises(ContentError, match="answer table is incomplete"):
        WordPaperAdapter().parse(_docx(_ORIGINAL, answer_table=table))


def test_objective_answer_table_allows_notes_row() -> None:
    table = _table(("题号", "1"), ("答案", "A"), ("Notes", "Choose one option."))
    choice = WordPaperAdapter().parse(_docx(_ORIGINAL, answer_table=table)).questions[0]
    assert choice.answer == "A"


def test_objective_answer_table_allows_multiple_row_pairs() -> None:
    lines = (*_ORIGINAL[:4], "3. What is 2 times 3? A. 5 B. 6", *_ORIGINAL[4:])
    table = _table(("题号", "1"), ("答案", "A"), ("题号", "3"), ("答案", "B"))
    choices = WordPaperAdapter().parse(_docx(lines, answer_table=table)).questions[:2]
    assert [(choice.number, choice.answer) for choice in choices] == [(1, "A"), (3, "B")]


def test_worked_answer_preserves_text_after_its_heading() -> None:
    lines = (*_ORIGINAL[:14], _ORIGINAL[14] + " Subtract seven: 4x = 24.", *_ORIGINAL[16:])
    written = WordPaperAdapter().parse(_docx(lines)).questions[1]
    assert written.answer == "Subtract seven: 4x = 24.\nDivide by four: x = 6."


def test_worked_answer_keeps_multi_cell_table_steps() -> None:
    table = _table(("Check the result", "Substitute 6."), ("Simplify", "31 = 31."))
    written = WordPaperAdapter().parse(_docx(_ORIGINAL, worked_table=table)).questions[1]
    assert written.answer.endswith("Check the result\nSubstitute 6.\nSimplify\n31 = 31.")


def test_worked_answer_table_step_labels_do_not_end_answer() -> None:
    table = _table(("一、移项", "4x = 24."), ("二、求解", "x = 6."))
    source = _docx(_ORIGINAL, worked_table=table + _p("Check: 31 = 31."))
    written = WordPaperAdapter().parse(source).questions[1]
    assert written.answer.endswith("一、移项\n4x = 24.\n二、求解\nx = 6.\nCheck: 31 = 31.")


def test_manual_line_break_separates_equations() -> None:
    lines = (*_ORIGINAL[:6], _ORIGINAL[6] + "\nx = 3\ny = 4", *_ORIGINAL[7:])
    written = WordPaperAdapter().parse(_docx(lines)).questions[1]
    assert "x = 3\ny = 4" in written.prompt


def test_automatic_decimal_numbering_can_start_at_an_override() -> None:
    lines = (*_ORIGINAL[:5], "Solve 4x + 7 = 31.", *_ORIGINAL[6:])
    written = WordPaperAdapter().parse(_docx(lines, numbered=True)).questions[1]
    assert written.number == 2
    assert written.prompt.startswith("Solve 4x + 7 = 31.")


def _client(app: FastAPI) -> Client:
    return TestClient(app)


def test_docx_preview_declares_required_binary_body(tmp_path: Path) -> None:
    schema = create_console_app(tmp_path / "docx.sqlite").openapi()
    preview = schema["paths"]["/content/documents/{package}/{version}/preview"]["post"]
    media_type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    assert preview["requestBody"] == {
        "required": True,
        "content": {media_type: {"schema": {"type": "string", "format": "binary"}}},
    }


def test_docx_transcription_follows_json_review_path(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    media_type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    operator = {"Authorization": "Bearer " + tokens["operator"]}
    reviewer = {"Authorization": "Bearer " + tokens["curriculum"]}
    with _client(create_console_app(tmp_path / "docx.sqlite", credentials)) as client:
        path = "/content/documents/original-practice/1/preview"
        headers = {**operator, "content-type": media_type}
        assert client.post(path, content=b"not a document", headers=headers).status_code == 422
        missing = client.post(path, content=_docx(_ORIGINAL[:17]), headers=headers)
        assert missing.status_code == 422
        assert missing.json() == {
            "code": "docx_required_sections",
            "detail": "DOCX requires question, reference-answer and scoring sections.",
        }
        assert (
            client.post(
                path, content=_docx((*_ORIGINAL[:-1], "约 9 分")), headers=headers
            ).status_code
            == 422
        )
        assert (
            client.post(
                path,
                content=_docx(_ORIGINAL),
                headers={
                    **headers,
                    "Authorization": "Bearer " + tokens["student"],
                },
            ).status_code
            == 403
        )
        response = client.post(path, content=_docx(_ORIGINAL), headers=headers)
        assert response.status_code == 200, response.text
        manifest = response.json()
        assert manifest["provenance"] == "来自本地 DOCX 转录。评分依据须由课程审核员核验。"
        choice, written = manifest["artifacts"]
        assert choice["worked_solution_latex"] == "A"
        assert choice["rubric"][0]["description"] == "客观题满分答案"
        assert written["worked_solution_latex"].endswith("x = 6.")
        assert [row["points"] for row in written["rubric"]] == [2, 3]
        packages = "/content/packages"
        assert client.get(packages, headers=operator).json() == []
        assert client.post(packages, json=manifest, headers=operator).json()["status"] == "draft"
        decisions = packages + "/original-practice/1/decisions"
        assert (
            client.post(decisions, json={"decision": "submit"}, headers=operator).status_code == 200
        )
        assert (
            client.post(decisions, json={"decision": "approve"}, headers=reviewer).status_code
            == 422
        )
        manifest["version"] = 2
        for artifact in manifest["artifacts"]:
            artifact["nodes"] = ["linear-equations"]
            artifact["validation_record"] = "curriculum-check"
        assert client.post(packages, json=manifest, headers=operator).status_code == 200
        revised = packages + "/original-practice/2/decisions"
        assert (
            client.post(revised, json={"decision": "submit"}, headers=operator).status_code == 200
        )
        assert (
            client.post(revised, json={"decision": "approve"}, headers=reviewer).status_code == 200
        )
