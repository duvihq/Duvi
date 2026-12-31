"""Exercise the packaged console without resolving files from the checkout."""

import subprocess
import sys
from pathlib import Path
from zipfile import ZipFile

from duvi_api.interfaces.http.console_assets import CONSOLE_ASSETS

_API = Path(__file__).resolve().parents[2]
_PROBE = """
import sys
from pathlib import Path

from fastapi.testclient import TestClient

site = Path.cwd() / "site-packages"
sys.path.insert(0, str(site))
from duvi_api.interfaces.http import content_app

assert Path(content_app.__file__).is_relative_to(site)
assets = content_app.CONSOLE / "assets"
with TestClient(content_app.create_console_app(Path("test.sqlite"))) as client:
    assert client.get("/curriculum/").status_code == 200
    assert client.get("/curriculum/console.css").status_code == 200
    assert client.get("/content/packages").status_code == 401
    assert client.get("/curriculum/assets/private.png").status_code == 404
    for name in sys.argv[1:]:
        response = client.get("/curriculum/assets/" + name)
        assert response.status_code == 200, name
        assert response.content == (assets / name).read_bytes(), name
"""


def test_installed_console_serves_only_public_assets(tmp_path: Path) -> None:
    subprocess.run(
        ["uv", "build", "--offline", "--wheel", "--out-dir", str(tmp_path)],
        cwd=_API,
        check=True,
    )
    (wheel,) = tmp_path.glob("*.whl")
    site = tmp_path / "site-packages"
    with ZipFile(wheel) as archive:
        archive.extractall(site)
    assets = site / "duvi_api/interfaces/http/content_console/assets"
    assert set(CONSOLE_ASSETS) == {
        "duvi.css",
        "app.png",
        "word.png",
        "scan-text.png",
        "clipboard-check.png",
        "notebook-pen.png",
        "book-open.png",
        "chart-line.png",
        "Kubai-LICENSE.txt",
    }
    assert {path.name for path in assets.iterdir()} == set(CONSOLE_ASSETS)
    for name, source in CONSOLE_ASSETS.items():
        assert (assets / name).read_bytes() == source.read_bytes()
    (assets / "private.png").write_bytes(b"not public")
    subprocess.run([sys.executable, "-I", "-c", _PROBE, *CONSOLE_ASSETS], cwd=tmp_path, check=True)
