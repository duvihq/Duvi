"""Shared public asset allowlist for checkout, sdist and wheel builds."""

from pathlib import Path

_ICONS = Path("apps/client/assets/icons")
_BRAND = Path("apps/client/assets/brand")
_FILES = (
    Path("design/tokens/duvi.css"),
    _BRAND / "app.png",
    _BRAND / "word.png",
    _ICONS / "scan-text.png",
    _ICONS / "clipboard-check.png",
    _ICONS / "notebook-pen.png",
    _ICONS / "book-open.png",
    _ICONS / "chart-line.png",
    _ICONS / "Kubai-LICENSE.txt",
)


def _resolve(http: Path) -> dict[str, Path]:
    packaged = http / "content_console/assets"
    checkout = Path("services/api/src/duvi_api/interfaces/http")
    if not packaged.is_dir() and http.parts[-len(checkout.parts) :] == checkout.parts:
        root = http.parents[len(checkout.parts) - 1]
        return {file.name: root / file for file in _FILES}
    return {file.name: packaged / file.name for file in _FILES}


CONSOLE_ASSETS = _resolve(Path(__file__).resolve().parent)
