import re
from collections.abc import Iterable, Iterator
from io import BytesIO
from xml.etree import ElementTree
from zipfile import BadZipFile, ZipFile

from duvi_api.application.content_documents import DocumentPaper, DocumentQuestion, ScoringPoint
from duvi_api.domain.content_review import ContentError

MAX_DOCX_BYTES = 2_000_000
_W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
_QUESTION = re.compile(r"^(\d{1,2})[.\uff0e][ \t]*(.*)", re.DOTALL)
_ANSWER = re.compile(r"^【(\d{1,2})\s*题[^】]*】[ \t]*(.*)", re.DOTALL)
_SCORING = re.compile(r"^(\d{1,2})\s*题[\uff08(](\d+)\s*分")
_POINTS = re.compile(r"^(?:约\s*)?(\d+)\s*分$")
_SECTION = re.compile(r"^[一二三四五六七八九十]+、")
_ITEM_POINTS = re.compile(r"每小题\s*(\d+)\s*分")


type Table = tuple[tuple[str, ...], ...]
type Block = str | Table


class MissingDocxSections(ContentError):
    pass


def _paragraph_text(paragraph: ElementTree.Element) -> str:
    separators = {f"{_W}br", f"{_W}cr"}
    return "".join(
        "\n" if node.tag in separators else node.text or ""
        for node in paragraph.iter()
        if node.tag.endswith("}t") or node.tag in separators
    ).strip()


def _safe_xml(xml: bytes) -> ElementTree.Element:
    if len(xml) > 4_000_000 or any(
        marker in xml.upper() for marker in (b"<!DOCTYPE", b"<!ENTITY", b"\x00")
    ):
        raise ContentError("The DOCX document uses unsupported XML.")
    return ElementTree.fromstring(xml)


def _numbering(archive: ZipFile) -> dict[str, int]:
    if "word/numbering.xml" not in archive.namelist():
        return {}
    part = archive.getinfo("word/numbering.xml")
    if part.file_size > 4_000_000:
        raise ContentError("The DOCX numbering body is too large.")
    root = _safe_xml(archive.read(part))
    starts: dict[str, int] = {}
    for definition in root.findall(f"{_W}abstractNum"):
        level = definition.find(f"{_W}lvl[@{_W}ilvl='0']")
        if level is None:
            continue
        if _value(level, "numFmt") == "decimal" and _value(level, "lvlText") in ("%1.", "%1\uff0e"):
            starts[definition.attrib[f"{_W}abstractNumId"]] = int(_value(level, "start") or "1")
    result: dict[str, int] = {}
    for instance in root.findall(f"{_W}num"):
        ref = _value(instance, "abstractNumId")
        if ref not in starts:
            continue
        override = instance.find(f"{_W}lvlOverride[@{_W}ilvl='0']")
        if override is not None and override.find(f"{_W}lvl") is not None:
            continue
        start = _value(override, "startOverride") if override is not None else ""
        result[instance.attrib[f"{_W}numId"]] = int(start) if start else starts[ref]
    return result


def _value(node: ElementTree.Element, name: str) -> str:
    child = node.find(f"{_W}{name}")
    return child.attrib.get(f"{_W}val", "") if child is not None else ""


def _paragraphs(source: bytes) -> Iterator[Block]:
    if len(source) > MAX_DOCX_BYTES:
        raise ContentError("Choose a DOCX file no larger than 2 MB.")
    try:
        with ZipFile(BytesIO(source)) as archive:
            part = archive.getinfo("word/document.xml")
            if part.file_size > 4_000_000:
                raise ContentError("The DOCX document body is too large.")
            root = _safe_xml(archive.read(part))
            counters = _numbering(archive)
    except (BadZipFile, KeyError, ElementTree.ParseError, RuntimeError, NotImplementedError) as exc:
        raise ContentError("Choose a readable, unencrypted DOCX file.") from exc
    except ValueError as exc:
        if isinstance(exc, ContentError):
            raise
        raise ContentError("The DOCX contains invalid numbering.") from exc
    body = root.find(f"{_W}body")
    if body is None:
        raise ContentError("DOCX document body is missing.")
    for element in body:
        if element.tag == f"{_W}p":
            if text := _paragraph_text(element):
                num = element.find(f"{_W}pPr/{_W}numPr")
                if num is not None and _value(num, "ilvl") in ("", "0"):
                    number_id = _value(num, "numId")
                    if number_id in counters:
                        text = f"{counters[number_id]}. {text}"
                        counters[number_id] += 1
                yield text
        elif element.tag == f"{_W}tbl":
            yield tuple(
                tuple(
                    "\n".join(filter(None, map(_paragraph_text, cell.findall(f"{_W}p"))))
                    for cell in row.findall(f"{_W}tc")
                )
                for row in element.findall(f"{_W}tr")
            )


def _index(lines: list[Block], marker: re.Pattern[str]) -> int:
    for index, line in enumerate(lines):
        if isinstance(line, str) and marker.search(line):
            return index
    raise MissingDocxSections("DOCX requires question, reference-answer and scoring sections.")


def _group(
    blocks: Iterable[Block], marker: re.Pattern[str], *, keep_marker: bool = False
) -> dict[int, list[str]]:
    groups: dict[int, list[str]] = {}
    current: list[str] | None = None
    for block in blocks:
        lines = (
            [block]
            if isinstance(block, str)
            else [line for row in block for cell in row for line in cell.splitlines()]
        )
        for line in lines:
            match = marker.match(line)
            if match:
                number = int(match[1])
                if number in groups:
                    raise ContentError("A question number is repeated in a DOCX section.")
                current = [match[2]] if keep_marker else []
                groups[number] = current
            elif isinstance(block, str) and _SECTION.match(line):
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


def _is_objective_table(block: Block) -> bool:
    return not isinstance(block, str) and any(row and row[0] == "题号" for row in block)


def _objective(lines: list[Block], points: dict[int, int]) -> dict[int, tuple[str, ScoringPoint]]:
    points_by_number: dict[int, tuple[str, ScoringPoint]] = {}
    for table in lines:
        if isinstance(table, str) or not _is_objective_table(table):
            continue
        rows = [row for row in table if row and row[0] in {"题号", "答案"}]
        if len(rows) % 2:
            raise ContentError("A DOCX answer table is incomplete.")
        for questions, responses in zip(rows[::2], rows[1::2], strict=True):
            numbers, answers = questions[1:], responses[1:]
            if (
                (questions[0], responses[0]) != ("题号", "答案")
                or not numbers
                or len(answers) != len(numbers)
                or not all(answers)
            ):
                raise ContentError("A DOCX answer table is incomplete.")
            for number, answer in zip(numbers, answers, strict=True):
                if not re.fullmatch(r"[0-9]{1,2}", number):
                    raise ContentError("A DOCX answer table is incomplete.")
                item = int(number)
                if item not in points or item in points_by_number:
                    raise ContentError("Each objective answer needs one question and point value.")
                points_by_number[item] = (
                    answer,
                    ScoringPoint("客观题满分答案", answer, points[item]),
                )
    return points_by_number


def _flatten(blocks: list[Block]) -> list[str]:
    return [
        cell
        for block in blocks
        for cell in ([block] if isinstance(block, str) else [cell for row in block for cell in row])
    ]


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
        prompts = _flatten(lines[questions_at + 1 : answers_at])
        questions = _group(prompts, _QUESTION, keep_marker=True)
        answers = lines[answers_at + 1 : scoring_at]
        objective = _objective(answers, _point_values(prompts))
        worked = _group(
            [block for block in answers if not _is_objective_table(block)],
            _ANSWER,
            keep_marker=True,
        )
        scoring_lines = _flatten(lines[scoring_at + 1 :])
        scoring = _group(scoring_lines, _SCORING)
        totals = {
            int(match[1]): int(match[2])
            for line in scoring_lines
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
                answer = "\n".join(filter(None, worked[number]))
                criteria = _criteria(scoring[number], totals[number])
            if not any(prompt) or not answer:
                raise ContentError("A DOCX question or reference answer is empty.")
            output.append(DocumentQuestion(number, "\n".join(prompt), answer, criteria))
        if not isinstance(title := lines[0], str):
            raise ContentError("DOCX document title is missing.")
        return DocumentPaper(title, tuple(output))
