import re
from collections.abc import Iterator
from io import BytesIO
from xml.etree import ElementTree
from zipfile import BadZipFile, ZipFile

from duvi_api.application.content_documents import DocumentPaper, DocumentQuestion, ScoringPoint
from duvi_api.domain.content_review import ContentError

MAX_DOCX_BYTES = 2_000_000
_W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
_QUESTION = re.compile(r"^(\d{1,2})[.\uff0e]\s*(.*)")
_ANSWER = re.compile(r"^【(\d{1,2})\s*题")
_SCORING = re.compile(r"^(\d{1,2})\s*题[\uff08(](\d+)\s*分")
_POINTS = re.compile(r"^(?:约\s*)?(\d+)\s*分$")
_SECTION = re.compile(r"^[一二三四五六七八九十]+、")
_ITEM_POINTS = re.compile(r"每小题\s*(\d+)\s*分")


def _paragraphs(source: bytes) -> Iterator[str]:
    if len(source) > MAX_DOCX_BYTES:
        raise ContentError("Choose a DOCX file no larger than 2 MB.")
    try:
        with ZipFile(BytesIO(source)) as archive:
            part = archive.getinfo("word/document.xml")
            if part.file_size > 4_000_000:
                raise ContentError("The DOCX document body is too large.")
            xml = archive.read(part)
        if b"<!DOCTYPE" in xml.upper() or b"<!ENTITY" in xml.upper() or b"\x00" in xml:
            raise ContentError("The DOCX document uses unsupported XML.")
        root = ElementTree.fromstring(xml)
    except (BadZipFile, KeyError, ElementTree.ParseError, RuntimeError, NotImplementedError) as exc:
        raise ContentError("Choose a readable, unencrypted DOCX file.") from exc
    for paragraph in root.iter(f"{_W}p"):
        text = "".join(node.text or "" for node in paragraph.iter() if node.tag.endswith("}t"))
        if text.strip():
            yield text.strip()


def _index(lines: list[str], marker: re.Pattern[str]) -> int:
    for index, line in enumerate(lines):
        if marker.search(line):
            return index
    raise ContentError("DOCX requires question, reference-answer and scoring sections.")


def _group(
    lines: list[str], marker: re.Pattern[str], *, keep_marker: bool = False
) -> dict[int, list[str]]:
    groups: dict[int, list[str]] = {}
    current: list[str] | None = None
    for line in lines:
        match = marker.match(line)
        if match:
            number = int(match[1])
            if number in groups:
                raise ContentError("A question number is repeated in a DOCX section.")
            current = [match[2]] if keep_marker else []
            groups[number] = current
        elif _SECTION.match(line):
            current = None
        elif current is not None:
            current.append(line)
    return groups


def _point_values(lines: list[str]) -> dict[int, int]:
    value: int | None = None
    values: dict[int, int] = {}
    for line in lines:
        if _SECTION.match(line):
            match = _ITEM_POINTS.search(line)
            value = int(match[1]) if match else None
        elif value is not None and (question := _QUESTION.match(line)):
            values[int(question[1])] = value
    return values


def _objective(lines: list[str], points: dict[int, int]) -> dict[int, tuple[str, ScoringPoint]]:
    points_by_number: dict[int, tuple[str, ScoringPoint]] = {}
    for index, text in enumerate(lines):
        if text != "题号":
            continue
        end = index + 1
        while end < len(lines) and lines[end].isdigit():
            end += 1
        if end == len(lines) or lines[end] != "答案":
            raise ContentError("A DOCX answer table is missing its answer row.")
        numbers = lines[index + 1 : end]
        answers = lines[end + 1 : end + 1 + len(numbers)]
        if len(answers) != len(numbers):
            raise ContentError("A DOCX answer table is incomplete.")
        for number, answer in zip(numbers, answers, strict=True):
            item = int(number)
            if item not in points or item in points_by_number:
                raise ContentError("Each objective answer needs one question and point value.")
            points_by_number[item] = (
                answer,
                ScoringPoint("Full-credit answer", answer, points[item]),
            )
    return points_by_number


def _criteria(lines: list[str], total: int) -> tuple[ScoringPoint, ...]:
    if lines[:3] != ["步骤", "得分点", "分值"] or len(lines[3:]) % 3:
        raise ContentError("DOCX scoring tables must list step, evidence and points.")
    rows: list[ScoringPoint] = []
    for step, evidence, raw in zip(lines[3::3], lines[4::3], lines[5::3], strict=True):
        points = _POINTS.fullmatch(raw)
        if not points:
            raise ContentError("A DOCX scoring point is not a whole number.")
        rows.append(ScoringPoint(step, evidence, int(points[1])))
    if sum(row.points for row in rows) != total:
        raise ContentError("DOCX scoring points do not add up to the question total.")
    return tuple(rows)


class WordPaperAdapter:
    def parse(self, source: bytes) -> DocumentPaper:
        lines = list(_paragraphs(source))
        questions_at = _index(lines, re.compile(r"^二、.*试题"))
        answers_at = _index(lines, re.compile(r"^三、.*参考答案"))
        scoring_at = _index(lines, re.compile(r"^四、.*评分标准"))
        if not 0 < questions_at < answers_at < scoring_at:
            raise ContentError("DOCX question, answer and scoring sections are out of order.")
        prompts = lines[questions_at + 1 : answers_at]
        questions = _group(prompts, _QUESTION, keep_marker=True)
        answers = lines[answers_at + 1 : scoring_at]
        objective = _objective(answers, _point_values(prompts))
        worked = _group(answers, _ANSWER)
        scoring = _group(lines[scoring_at + 1 :], _SCORING)
        totals = {
            int(match[1]): int(match[2])
            for line in lines[scoring_at + 1 :]
            if (match := _SCORING.match(line))
        }
        if (
            not questions
            or set(questions) != set(objective) | set(worked)
            or set(worked) != set(scoring)
            or set(objective) & set(worked)
        ):
            raise ContentError(
                "Each DOCX question must have one matching answer and scoring source."
            )
        output: list[DocumentQuestion] = []
        for number, prompt in questions.items():
            if number in objective:
                answer, row = objective[number]
                criteria = (row,)
            else:
                answer = "\n".join(worked[number])
                criteria = _criteria(scoring[number], totals[number])
            if not any(prompt) or not answer:
                raise ContentError("A DOCX question or reference answer is empty.")
            output.append(DocumentQuestion(number, "\n".join(prompt), answer, criteria))
        return DocumentPaper(lines[0], tuple(output))
