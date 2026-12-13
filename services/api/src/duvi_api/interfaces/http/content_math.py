import re
from collections.abc import Iterator
from html import unescape
from typing import Literal, NamedTuple
from xml.etree.ElementTree import tostring

from latex2mathml.converter import Converter

_COMMAND = re.compile(r"\\[a-zA-Z]+")
_MACRO = re.compile(r"\\(?:def|newcommand|newenvironment|DeclareMathOperator)(?![a-zA-Z])")
_MATH_TAGS = frozenset(
    [
        "math",
        "mrow",
        "mi",
        "mn",
        "mo",
        "mtext",
        "mfrac",
        "msqrt",
        "mroot",
        "msub",
        "msup",
        "msubsup",
        "munder",
        "mover",
        "munderover",
        "mmultiscripts",
        "mprescripts",
        "none",
        "mtable",
        "mtr",
        "mtd",
        "mspace",
        "mstyle",
        "menclose",
        "mpadded",
        "mphantom",
    ]
)
_MATH_ATTRIBUTES = frozenset(
    [
        "display",
        "mathvariant",
        "mathsize",
        "stretchy",
        "symmetric",
        "fence",
        "form",
        "largeop",
        "movablelimits",
        "accent",
        "accentunder",
        "lspace",
        "rspace",
        "linethickness",
        "displaystyle",
        "scriptlevel",
        "notation",
        "columnalign",
        "rowalign",
        "columnspacing",
        "rowspacing",
        "columnlines",
        "rowlines",
        "columnspan",
        "rowspan",
        "width",
        "height",
        "depth",
        "voffset",
        "linebreak",
    ]
)
_NUMERIC_ENTITY = re.compile(r"&#(?:x[0-9a-fA-F]+|[0-9]+);")
_ARITY = {
    "mfrac": 2,
    "mroot": 2,
    "msub": 2,
    "msup": 2,
    "munder": 2,
    "mover": 2,
    "msubsup": 3,
    "munderover": 3,
}


class MathPart(NamedTuple):
    kind: Literal["text", "math", "fallback"]
    value: str


def _convert(source: str, display: str) -> str | None:
    if len(source) > 4000 or _MACRO.search(source):
        return None
    try:
        root = Converter(display=display).convert_to_element(source)
    except Exception:
        return None
    for node in root.iter():
        if node.tag not in _MATH_TAGS or (node.tag in _ARITY and len(node) != _ARITY[node.tag]):
            return None
        if node.tag == "mi" and node.text and _COMMAND.match(node.text):
            return None
        node.attrib = {key: value for key, value in node.attrib.items() if key in _MATH_ATTRIBUTES}
        if node.text:
            node.text = _NUMERIC_ENTITY.sub(lambda match: unescape(match[0]), node.text)
    root.set("xmlns", "http://www.w3.org/1998/Math/MathML")
    if not any(node.text for node in root.iter()):
        return None
    return tostring(root, encoding="unicode")


def _formula(source: str, display: str = "inline") -> MathPart:
    markup = _convert(source, display)
    return MathPart("math", markup) if markup else MathPart("fallback", source)


def _undelimited(source: str, start: int, end: int) -> list[MathPart]:
    parts: list[MathPart] = []
    offset = start
    for line in source[start:end].splitlines(keepends=True):
        next_offset = offset + len(line)
        body = line.rstrip("\r\n")
        whole_line = (offset == 0 or source[offset - 1] in "\r\n") and (
            next_offset == len(source) or body != line or source[next_offset] in "\r\n"
        )
        if whole_line and _COMMAND.search(body):
            parts.append(_formula(body))
            if body != line:
                parts.append(MathPart("text", line[len(body) :]))
        else:
            parts.append(MathPart("text", line))
        offset = next_offset
    return parts


def _delimited(source: str) -> Iterator[tuple[int, int, str, str]]:
    index = 0
    start = 0
    body_start = 0
    closer = ""
    display = "inline"
    unmatched: set[str] = set()
    while index < len(source) or closer:
        if index == len(source):
            unmatched.add(closer)
            closer = ""
            index = body_start
            continue
        if closer:
            if source.startswith(closer, index):
                end = index + len(closer)
                if index > body_start:
                    yield start, end, source[body_start:index], display
                closer = ""
                index = end
                continue
            if display == "inline" and source[index] in "\r\n":
                closer = ""
        else:
            opener = source[index : index + 2]
            if opener == "$$":
                closer, display = "$$", "block"
            elif opener == r"\[":
                closer, display = r"\]", "block"
            elif opener == r"\(":
                closer, display = r"\)", "inline"
            elif source[index] == "$":
                opener = closer = "$"
                display = "inline"
            if closer in unmatched:
                closer = ""
                index += len(opener)
                continue
            if closer:
                start = index
                body_start = index + len(opener)
                index = body_start
                continue
        if source[index] == "\\" and source[index + 1 : index + 2] in {"\\", "$", "(", "["}:
            index += 2
        else:
            index += 1


def render_math(source: str) -> list[MathPart]:
    parts: list[MathPart] = []
    offset = 0
    for start, end, formula, display in _delimited(source):
        parts.extend(_undelimited(source, offset, start))
        parts.append(_formula(formula, display))
        offset = end
    parts.extend(_undelimited(source, offset, len(source)))
    return parts
