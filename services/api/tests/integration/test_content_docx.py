from io import BytesIO
from pathlib import Path
from xml.sax.saxutils import escape
from zipfile import ZipFile

from fastapi import FastAPI
from fastapi.testclient import TestClient
from httpx import Client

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


def _docx(lines: tuple[str, ...]) -> bytes:
    paragraphs = "".join(f"<w:p><w:r><w:t>{escape(line)}</w:t></w:r></w:p>" for line in lines)
    namespace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    source = BytesIO()
    with ZipFile(source, "w") as archive:
        archive.writestr(
            "word/document.xml",
            f'<w:document xmlns:w="{namespace}"><w:body>{paragraphs}</w:body></w:document>',
        )
    return source.getvalue()


def _client(app: FastAPI) -> Client:
    return TestClient(app)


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
        choice, written = manifest["artifacts"]
        assert choice["worked_solution_latex"] == "A"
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
