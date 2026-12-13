import hashlib
import importlib.util
import subprocess
import sys
import zipfile
from collections.abc import Callable
from functools import lru_cache
from importlib.machinery import SourceFileLoader
from pathlib import Path
from typing import Protocol, cast

import pytest


class _ReleaseVersion(Protocol):
    candidate: str
    native: str


class _BuildRelease(Protocol):
    HOSTS: dict[str, tuple[str, ...]]
    TARGETS: tuple[str, ...]
    parse_release_version: Callable[[str], _ReleaseVersion]
    flutter_version_args: Callable[[_ReleaseVersion, str], list[str]]
    pubspec_version: Callable[[_ReleaseVersion, str], str]
    flutter_build_command: Callable[[str, str, _ReleaseVersion, str], list[str]]
    candidate_filename: Callable[..., str]
    pack: Callable[[Path, str, Path, str], Path]
    write_candidates: Callable[[list[Path], Path], None]


REPO_ROOT = Path(__file__).resolve().parents[4]
SCRIPT = REPO_ROOT / "scripts" / "build_release.py"
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "release.yml"


@lru_cache(maxsize=1)
def _module() -> _BuildRelease:
    loader = SourceFileLoader("duvi_build_release", str(SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    if spec is None:
        raise RuntimeError(f"Cannot load {SCRIPT}")
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return cast(_BuildRelease, module)


def _unsupported_target() -> str:
    release = _module()
    supported = release.HOSTS.get(sys.platform, ())
    for target in release.TARGETS:
        if target not in supported:
            return target
    raise AssertionError(f"Every target is supported on {sys.platform}")


def _cli(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        capture_output=True,
        text=True,
        check=False,
        timeout=30,
    )


def test_stable_and_beta_versions_keep_a_numeric_build_name() -> None:
    release = _module()
    assert release.parse_release_version("0.1.0").candidate == "0.1.0"
    assert release.parse_release_version("0.1.0").native == "0.1.0"
    beta = release.parse_release_version("0.1.0-beta")
    assert beta.candidate == "0.1.0-beta"
    assert beta.native == "0.1.0"
    wider = release.parse_release_version("10.20.30-beta")
    assert wider.candidate == "10.20.30-beta"
    assert wider.native == "10.20.30"
    assert release.pubspec_version(beta, "7") == "0.1.0+7"
    assert release.flutter_version_args(beta, "7") == [
        "--build-name",
        "0.1.0",
        "--build-number",
        "7",
    ]


def test_flutter_build_command_embeds_the_numeric_version() -> None:
    release = _module()
    beta = release.parse_release_version("0.1.0-beta")
    ios = release.flutter_build_command("flutter", "ios", beta, "3")
    assert ios[:4] == ["flutter", "build", "ios", "--release"]
    assert ios[ios.index("--build-name") + 1] == "0.1.0"
    assert ios[ios.index("--build-number") + 1] == "3"
    assert ios[-1] == "--no-codesign"
    assert "0.1.0-beta" not in ios

    web = release.flutter_build_command("flutter", "web", beta, "3")
    assert web[-1] == "--no-web-resources-cdn"
    assert web[web.index("--build-name") + 1] == "0.1.0"

    android = release.flutter_build_command("flutter", "android", beta, "3")
    assert android[2] == "apk"
    assert "0.1.0-beta" not in android

    macos = release.flutter_build_command("flutter", "macos", beta, "3")
    assert "--no-codesign" not in macos
    assert macos[macos.index("--build-name") + 1] == "0.1.0"


@pytest.mark.parametrize(
    "version",
    [
        "0.1",
        "01.2.3",
        "1.02.3",
        "1.2.03",
        "0.1.0-alpha",
        "0.1.0-beta.1",
        "0.1.0-rc",
        "v0.1.0",
        "v0.1.0-beta",
        "0.1.0+1",
        "0.1.0-beta+1",
        "0.1.0-BETA",
        "",
    ],
)
def test_rejects_versions_that_are_not_stable_or_beta(version: str) -> None:
    with pytest.raises(ValueError, match=r"MAJOR\.MINOR\.PATCH"):
        _module().parse_release_version(version)


def test_candidate_names_keep_beta_and_leave_stable_names_unchanged() -> None:
    name = _module().candidate_filename
    assert name("0.1.0", "web") == "duvi-0.1.0-web.tar.gz"
    assert name("0.1.0", "android") == "duvi-0.1.0-android-unsigned.apk"
    assert name("0.1.0", "linux", "arm64") == "duvi-0.1.0-linux-arm64.tar.gz"
    assert name("0.1.0-beta", "android") == "duvi-0.1.0-beta-android-unsigned.apk"
    assert name("0.1.0-beta", "ios") == "duvi-0.1.0-beta-ios-unsigned.ipa"
    assert name("0.1.0-beta", "macos") == "duvi-0.1.0-beta-macos-unsigned.tar.gz"
    assert name("0.1.0-beta", "windows", "x64") == "duvi-0.1.0-beta-windows-x64.zip"
    assert name("2.0.0-beta", "linux", "arm64") == "duvi-2.0.0-beta-linux-arm64.tar.gz"


def test_packaged_beta_candidates_record_the_label_in_checksums(tmp_path: Path) -> None:
    stage = tmp_path / "stage"
    web = stage / "build" / "web"
    web.mkdir(parents=True)
    (web / "index.html").write_text("<html></html>", encoding="utf-8")
    bundle = stage / "build" / "linux" / "x64" / "release" / "bundle"
    bundle.mkdir(parents=True)
    (bundle / "duvi").write_text("bin", encoding="utf-8")
    output = tmp_path / "out"
    output.mkdir()
    release = _module()

    web_package = release.pack(stage, "web", output, "0.1.0-beta")
    linux_package = release.pack(stage, "linux", output, "0.1.0-beta")
    assert web_package.name == "duvi-0.1.0-beta-web.tar.gz"
    assert linux_package.name == "duvi-0.1.0-beta-linux-x64.tar.gz"

    releases = tmp_path / "releases"
    release.write_candidates([web_package, linux_package], releases)
    checksums = (releases / "SHA256SUMS.txt").read_text(encoding="utf-8")
    for package in (web_package, linux_package):
        digest = hashlib.sha256(package.read_bytes()).hexdigest()
        assert f"{digest}  {package.name}\n" in checksums
        assert package.name.startswith("duvi-0.1.0-beta-")
        assert (releases / package.name).read_bytes() == package.read_bytes()


def test_beta_android_candidate_stays_unsigned(tmp_path: Path) -> None:
    stage = tmp_path / "stage"
    apk_dir = stage / "build" / "app" / "outputs" / "flutter-apk"
    apk_dir.mkdir(parents=True)
    apk = apk_dir / "app-release.apk"
    with zipfile.ZipFile(apk, "w") as archive:
        archive.writestr("AndroidManifest.xml", "<manifest/>")
    output = tmp_path / "out"
    output.mkdir()
    package = _module().pack(stage, "android", output, "0.1.0-beta")
    assert package.name == "duvi-0.1.0-beta-android-unsigned.apk"

    with zipfile.ZipFile(apk, "w") as archive:
        archive.writestr("META-INF/CERT.RSA", b"signed")
    with pytest.raises(ValueError, match="signed"):
        _module().pack(stage, "android", output, "0.1.0-beta")


def test_cli_accepts_beta_and_stable_versions() -> None:
    unsupported = _unsupported_target()
    beta = _cli("--target", unsupported, "--version", "0.1.0-beta", "--build-number", "1")
    stable = _cli("--target", unsupported, "--version", "1.2.3", "--build-number", "4")
    for result in (beta, stable):
        assert result.returncode != 0
        assert "not supported on this host" in result.stderr
        assert "MAJOR.MINOR.PATCH" not in result.stderr


def test_cli_rejects_other_prereleases_and_non_positive_build_numbers() -> None:
    rejected = _cli("--target", "web", "--version", "0.1.0-alpha", "--build-number", "1")
    assert rejected.returncode != 0
    assert "MAJOR.MINOR.PATCH-beta" in rejected.stderr

    build_number = _cli("--target", "web", "--version", "0.1.0-beta", "--build-number", "0")
    assert build_number.returncode != 0
    assert "positive integer" in build_number.stderr

    padded = _cli("--target", "web", "--version", "0.1.0", "--build-number", "01")
    assert padded.returncode != 0
    assert "positive integer" in padded.stderr


def test_pull_request_workflow_exercises_beta_without_extra_privileges() -> None:
    workflow = WORKFLOW.read_text(encoding="utf-8")
    root = WORKFLOW.parents[2]
    manifest = (root / "apps/client/pubspec.yaml").read_text(encoding="utf-8")
    version = next(line for line in manifest.splitlines() if line.startswith("version: "))
    native, build = version.removeprefix("version: ").split("+")
    assert _module().parse_release_version(native).native == native
    assert f"github.event_name == 'pull_request' && '{native}-beta'" in workflow
    assert f"inputs.build_number || '{build}'" in workflow
    assert f"## {native}-beta" in (root / "CHANGELOG.md").read_text(encoding="utf-8")
    assert "MAJOR.MINOR.PATCH or MAJOR.MINOR.PATCH-beta" in workflow
    assert "permissions: {}" in workflow
    assert "contents: read" in workflow
    assert "persist-credentials: false" in workflow
    assert "Package unsigned candidate" in workflow
    assert "contents: write" not in workflow
    assert "id-token:" not in workflow
    assert "softprops/action-gh-release" not in workflow
    assert "gh release create" not in workflow


@pytest.mark.parametrize("version", ["0.1.1-beta", "0.1.1"])
def test_release_label_reaches_the_client_without_changing_native_version(version: str) -> None:
    release = _module()
    for target in ("web", "android", "ios", "macos", "linux", "windows"):
        command = release.flutter_build_command(
            "flutter", target, release.parse_release_version(version), "2"
        )
        assert f"--dart-define=DUVI_RELEASE_VERSION={version}" in command
        assert command[command.index("--build-name") + 1] == "0.1.1"
        assert command[command.index("--build-number") + 1] == "2"
