from pathlib import Path
from xml.etree import ElementTree

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from httpx import Client

from duvi_api.interfaces.http.content_app import create_console_app
from duvi_api.interfaces.http.content_math import render_math


def _client(app: FastAPI) -> Client:
    return TestClient(app)


@pytest.mark.parametrize(
    ("source", "expected_math", "expected_text"),
    [
        (r"$x$$y$", [("inline", "x"), ("inline", "y")], ""),
        (r"$$x\\$$ then $$y$$", [("block", "x"), ("block", "y")], " then "),
        (r"\[x\\\] then \(y\)", [("block", "x"), ("inline", "y")], " then "),
        (r"Price $\$5$ and $x$.", [("inline", "$5"), ("inline", "x")], "Price  and ."),
        (r"Pay \$5, solve $x$.", [("inline", "x")], r"Pay \$5, solve ."),
        (r"$$\$5\\$$$x$", [("block", "$5"), ("inline", "x")], ""),
        ("$$x\ny$$", [("block", "xy")], ""),
        (r"$x$ \(y\) \[z\]", [("inline", "x"), ("inline", "y"), ("block", "z")], "  "),
        ("$unfinished\n$x$", [("inline", "x")], "$unfinished\n"),
        (r"$$unfinished \(x\) and $y$", [("inline", "x"), ("inline", "y")], "$$unfinished  and "),
        (r"\[unfinished $$x$$ and $y$", [("block", "x"), ("inline", "y")], r"\[unfinished  and "),
    ],
)
def test_math_delimiters_are_scanned_in_order(
    source: str, expected_math: list[tuple[str, str]], expected_text: str
) -> None:
    parts = render_math(source)
    math: list[tuple[str, str]] = []
    for part in parts:
        if part.kind == "math":
            root = ElementTree.fromstring(part.value)
            math.append((root.attrib["display"], "".join(root.itertext())))
    assert math == expected_math
    assert "".join(part.value for part in parts if part.kind == "text") == expected_text


def test_escaped_dollars_do_not_shift_inline_math_delimiters() -> None:
    parts = render_math(r"Price $\$5$ and ratio $\frac{1}{2}$.")
    assert [part.kind for part in parts] == ["text", "math", "text", "math", "text"]
    assert parts[2].value == " and ratio "
    assert "$" in "".join(ElementTree.fromstring(parts[1].value).itertext())
    assert "<mfrac>" in parts[3].value


def test_delimited_math_does_not_disable_bare_latex_on_other_lines() -> None:
    source = "\n".join((r"Use $x$ here.", r"\frac{1}{2}=x", r"Then $x$ is known."))
    parts = render_math(source)
    assert "Then " in [part.value for part in parts if part.kind == "text"]
    assert [part.kind for part in parts].count("math") == 3
    assert sum("<mfrac>" in part.value for part in parts if part.kind == "math") == 1


def test_bare_latex_preserves_worked_step_line_breaks() -> None:
    parts = render_math("\r\n\r\n".join((r"\frac{12}{3}=x", r"x=\sqrt{16}")))
    assert [part.kind for part in parts] == ["math", "text", "text", "math"]
    assert parts[1].value == parts[2].value == "\r\n"


def test_console_math_renders_and_sanitizes_local_preview(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    sources = [
        r"Solve $\frac{1}{2}$ and \(\sqrt{9}\).",
        r"\text{<b>literal & text</b>}",
        r"\href{https://example.invalid}{\frac{1}{2}}",
        r"\frac{1}",
        r"\unsupported{<img>}",
        "<script>literal</script>",
        r"\[x^2\]",
    ]
    path = "/content/console/math"
    with _client(create_console_app(tmp_path / "content.sqlite", credentials)) as client:
        assert client.post(path, json=sources).status_code == 401
        response = client.post(
            path, json=sources, headers={"Authorization": f"Bearer {tokens['operator']}"}
        )
    assert response.status_code == 200
    assert response.headers["Cache-Control"] == "no-store"
    prose, literal, link, malformed, unknown, plain, display = response.json()
    assert [part[0] for part in prose] == ["text", "math", "text", "math", "text"]
    assert "<mfrac>" in prose[1][1] and "<msqrt>" in prose[3][1]
    assert literal[0][0] == "math"
    assert "<b>" not in literal[0][1] and "&lt;b&gt;" in literal[0][1]
    assert "literal" in "".join(ElementTree.fromstring(literal[0][1]).itertext())
    assert link[0][0] == "math" and "href" not in link[0][1]
    assert malformed == [["fallback", sources[3]]]
    assert unknown == [["fallback", sources[4]]]
    assert plain == [["text", sources[5]]]
    assert 'display="block"' in display[0][1]
