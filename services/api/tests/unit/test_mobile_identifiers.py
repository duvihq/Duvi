import plistlib
import runpy
import sys
from collections.abc import Callable
from pathlib import Path
from typing import cast

import pytest


@pytest.fixture
def configure(monkeypatch: pytest.MonkeyPatch) -> Callable[[Path, str], None]:
    scripts = Path(__file__).resolve().parents[4] / "scripts"
    monkeypatch.setattr(sys, "path", [str(scripts), *sys.path])
    module = runpy.run_path(str(scripts / "build_release.py"))
    return cast(Callable[[Path, str], None], module["configure_runner"])


def test_android_id_preserves_activity_namespace(
    tmp_path: Path, configure: Callable[[Path, str], None]
) -> None:
    app = tmp_path / "android/app"
    manifest = app / "src/main/AndroidManifest.xml"
    manifest.parent.mkdir(parents=True)
    manifest.write_text(
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n</manifest>'
    )
    gradle = app / "build.gradle.kts"
    gradle.write_text('namespace = "ai.duvi.duvi"\napplicationId = "ai.duvi.duvi"\n')
    configure(tmp_path, "android")
    assert gradle.read_text() == 'namespace = "ai.duvi.duvi"\napplicationId = "ai.duvi.app"\n'
    gradle.write_text('applicationId = "org.example.other"')
    with pytest.raises(ValueError, match="Android application ID"):
        configure(tmp_path, "android")


def test_ios_ids_preserve_test_suffix_and_reject_unexpected_targets(
    tmp_path: Path, configure: Callable[[Path, str], None]
) -> None:
    project = tmp_path / "ios/Runner.xcodeproj/project.pbxproj"
    project.parent.mkdir(parents=True)
    info = tmp_path / "ios/Runner/Info.plist"
    info.parent.mkdir()
    info.write_bytes(plistlib.dumps({}))
    original = "PRODUCT_BUNDLE_IDENTIFIER = ai.duvi.duvi"
    project.write_text(f"{original};\n{original}.RunnerTests;\n")
    configure(tmp_path, "ios")
    assert project.read_text().splitlines() == [
        "PRODUCT_BUNDLE_IDENTIFIER = ai.duvi.app;",
        "PRODUCT_BUNDLE_IDENTIFIER = ai.duvi.app.RunnerTests;",
    ]
    project.write_text(f"{original};\nPRODUCT_BUNDLE_IDENTIFIER = org.example.other;")
    with pytest.raises(ValueError, match="iOS bundle identifier"):
        configure(tmp_path, "ios")
