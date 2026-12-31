import hashlib
import importlib.util
import os
import plistlib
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
    flutter_build_command: Callable[..., list[str]]
    public_client_defines: Callable[..., list[str]]
    configure_runner: Callable[[Path, str], None]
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
    with pytest.MonkeyPatch.context() as patch:
        patch.setattr(sys, "path", [str(SCRIPT.parent), *sys.path])
        loader.exec_module(module)
    return cast(_BuildRelease, module)


def _unsupported_target() -> str:
    release = _module()
    supported = release.HOSTS.get(sys.platform, ())
    for target in release.TARGETS:
        if target not in supported:
            return target
    raise AssertionError(f"Every target is supported on {sys.platform}")


_PUBLIC_CLIENT_ENV = {
    "DUVI_API_ORIGIN": "https://api.example.org",
    "DUVI_KEYCLOAK_ISSUER": "https://auth.example.org/realms/duvi",
    "DUVI_KEYCLOAK_CLIENT_ID": "duvi-app",
}
_PUBLIC_CLIENT_NAMES = (
    "DUVI_API_ORIGIN",
    "DUVI_KEYCLOAK_ISSUER",
    "DUVI_KEYCLOAK_CLIENT_ID",
)


def _cli(*args: str, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    cleaned = os.environ.copy()
    for name in _PUBLIC_CLIENT_NAMES:
        cleaned.pop(name, None)
    if env is not None:
        cleaned.update(env)
    return subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        capture_output=True,
        text=True,
        check=False,
        timeout=30,
        env=cleaned,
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
        assert "--no-pub" in command
        assert command[command.index("--build-name") + 1] == "0.1.1"
        assert command[command.index("--build-number") + 1] == "2"
        rendered = " ".join(command)
        assert "DUVI_API_ORIGIN" not in rendered
        assert "DUVI_KEYCLOAK_ISSUER" not in rendered
        assert "DUVI_KEYCLOAK_CLIENT_ID" not in rendered


_ANDROID_MANIFEST = """\
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="duvi"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher">
    </application>
</manifest>
"""


def _android_stage(tmp_path: Path, manifest: str) -> Path:
    stage = tmp_path / "client"
    path = stage / "android/app/src/main/AndroidManifest.xml"
    path.parent.mkdir(parents=True)
    path.write_text(manifest, encoding="utf-8")
    (stage / "android/app/build.gradle.kts").write_text('applicationId = "ai.duvi.duvi"')
    return stage


def _internet_count(stage: Path) -> int:
    manifest = stage / "android/app/src/main/AndroidManifest.xml"
    return manifest.read_text(encoding="utf-8").count("android.permission.INTERNET")


def test_android_release_manifest_includes_internet_exactly_once(tmp_path: Path) -> None:
    release = _module()
    missing = _android_stage(tmp_path / "missing", _ANDROID_MANIFEST)
    release.configure_runner(missing, "android")
    release.configure_runner(missing, "android")
    assert _internet_count(missing) == 1
    text = (missing / "android/app/src/main/AndroidManifest.xml").read_text(encoding="utf-8")
    assert text.count('<uses-permission android:name="android.permission.INTERNET"/>') == 1
    assert 'android:label="Duvi"' in text

    present = _ANDROID_MANIFEST.replace(
        "</manifest>",
        '    <uses-permission android:name="android.permission.INTERNET"/>\n</manifest>',
    )
    once = _android_stage(tmp_path / "once", present)
    release.configure_runner(once, "android")
    assert _internet_count(once) == 1

    duplicated = _ANDROID_MANIFEST.replace(
        "</manifest>",
        '    <uses-permission android:name="android.permission.INTERNET"/>\n'
        "    <uses-permission android:name='android.permission.INTERNET'/>\n"
        "</manifest>",
    )
    twice = _android_stage(tmp_path / "twice", duplicated)
    release.configure_runner(twice, "android")
    assert _internet_count(twice) == 1


def _macos_stage(tmp_path: Path) -> Path:
    stage = tmp_path / "client"
    runner = stage / "macos/Runner"
    (runner / "Configs").mkdir(parents=True)
    (runner / "Configs/AppInfo.xcconfig").write_text("PRODUCT_NAME = duvi\n", encoding="utf-8")
    (runner / "Release.entitlements").write_bytes(
        plistlib.dumps({"com.apple.security.app-sandbox": True})
    )
    (runner / "DebugProfile.entitlements").write_bytes(
        plistlib.dumps(
            {
                "com.apple.security.app-sandbox": True,
                "com.apple.security.cs.allow-jit": True,
                "com.apple.security.network.server": True,
            }
        )
    )
    return stage


def test_macos_sandbox_entitlements_allow_outgoing_network(tmp_path: Path) -> None:
    stage = _macos_stage(tmp_path)
    _module().configure_runner(stage, "macos")
    _module().configure_runner(stage, "macos")
    release = plistlib.loads((stage / "macos/Runner/Release.entitlements").read_bytes())
    debug = plistlib.loads((stage / "macos/Runner/DebugProfile.entitlements").read_bytes())
    for entitlements in (release, debug):
        assert entitlements["com.apple.security.app-sandbox"] is True
        assert entitlements["com.apple.security.network.client"] is True
        assert entitlements["com.apple.security.files.user-selected.read-only"] is True
    assert "com.apple.security.network.server" not in release
    assert debug["com.apple.security.network.server"] is True
    assert debug["com.apple.security.cs.allow-jit"] is True
    assert "PRODUCT_NAME = Duvi" in (stage / "macos/Runner/Configs/AppInfo.xcconfig").read_text(
        encoding="utf-8"
    )


def test_public_client_defines_are_forwarded_only_when_configured_together() -> None:
    release = _module()
    assert release.public_client_defines({}) == []
    assert release.public_client_defines({name: "  \n" for name in _PUBLIC_CLIENT_NAMES}) == []

    defines = release.public_client_defines(
        {
            **_PUBLIC_CLIENT_ENV,
            "DUVI_KEYCLOAK_CLIENT_SECRET": "super-secret-value",
            "DUVI_KEYCLOAK_AUDIENCE": "api",
        }
    )
    assert defines == [
        "--dart-define=DUVI_API_ORIGIN=https://api.example.org",
        "--dart-define=DUVI_KEYCLOAK_ISSUER=https://auth.example.org/realms/duvi",
        "--dart-define=DUVI_KEYCLOAK_CLIENT_ID=duvi-app",
    ]
    rendered = "\n".join(defines)
    assert "super-secret-value" not in rendered
    assert "DUVI_KEYCLOAK_CLIENT_SECRET" not in rendered
    assert "DUVI_KEYCLOAK_AUDIENCE" not in rendered

    beta = release.parse_release_version("0.1.1-beta")
    ios = release.flutter_build_command("flutter", "ios", beta, "2", defines)
    assert ios[-1] == "--no-codesign"
    assert "--dart-define=DUVI_RELEASE_VERSION=0.1.1-beta" in ios
    for define in defines:
        assert ios.index(define) < ios.index("--no-codesign")

    loopback = release.public_client_defines(
        {
            "DUVI_API_ORIGIN": "http://127.0.0.1:8080",
            "DUVI_KEYCLOAK_ISSUER": "http://[::1]/realms/duvi",
            "DUVI_KEYCLOAK_CLIENT_ID": "duvi.local",
        }
    )
    assert "--dart-define=DUVI_API_ORIGIN=http://127.0.0.1:8080" in loopback
    assert "--dart-define=DUVI_KEYCLOAK_ISSUER=http://[::1]/realms/duvi" in loopback
    localhost = release.public_client_defines(
        {
            "DUVI_API_ORIGIN": "http://localhost:9",
            "DUVI_KEYCLOAK_ISSUER": "https://auth.example.org/realms/duvi",
            "DUVI_KEYCLOAK_CLIENT_ID": "duvi-app",
        }
    )
    assert "--dart-define=DUVI_API_ORIGIN=http://localhost:9" in localhost

    with pytest.raises(ValueError, match="configured together"):
        release.public_client_defines({"DUVI_API_ORIGIN": "https://api.example.org"})
    with pytest.raises(ValueError, match="configured together"):
        release.public_client_defines({**_PUBLIC_CLIENT_ENV, "DUVI_KEYCLOAK_CLIENT_ID": "  "})

    source = SCRIPT.read_text(encoding="utf-8")
    assert "client_defines = public_client_defines()" in source
    forwarded = "flutter_build_command(flutter, target, release, build_number, client_defines)"
    assert forwarded in source
    assert "CLIENT_SECRET" not in source


_ORIGIN = "https://api.example.org"
_ISSUER = "https://auth.example.org/realms/duvi"


@pytest.mark.parametrize(
    ("origin", "issuer", "client_id", "match"),
    [
        (f"{_ORIGIN}/v1", _ISSUER, "duvi-app", "path"),
        (f"{_ORIGIN}:bad", _ISSUER, "duvi-app", "https"),
        (_ORIGIN, "https://auth.example.org:65536/realm", "duvi-app", "https"),
        (_ORIGIN, "https://auth.example.org:0/realm", "duvi-app", "https"),
        ("http://example.com", _ISSUER, "duvi-app", "https"),
        ("http://10.0.0.8", _ISSUER, "duvi-app", "https"),
        ("http://127.0.0.2", _ISSUER, "duvi-app", "https"),
        ("https://user:pass@api.example.org", _ISSUER, "duvi-app", "credentials"),
        ("https://@api.example.org", _ISSUER, "duvi-app", "credentials"),
        (f"{_ORIGIN}/v1?token=1", _ISSUER, "duvi-app", "query"),
        (f"{_ORIGIN}/v1#frag", _ISSUER, "duvi-app", "fragment"),
        (_ORIGIN, "ftp://auth.example.org/realms/duvi", "duvi-app", "https"),
        (_ORIGIN, _ISSUER, "bad id", "public client id"),
        (_ORIGIN, _ISSUER, "client-secret", "public client id"),
        (_ORIGIN, _ISSUER, "a/b", "public client id"),
    ],
)
def test_public_client_settings_reject_invalid_or_insecure_values(
    origin: str, issuer: str, client_id: str, match: str
) -> None:
    with pytest.raises(ValueError, match=match):
        _module().public_client_defines(
            {
                "DUVI_API_ORIGIN": origin,
                "DUVI_KEYCLOAK_ISSUER": issuer,
                "DUVI_KEYCLOAK_CLIENT_ID": client_id,
            }
        )


def test_cli_rejects_partial_or_insecure_public_client_config() -> None:
    partial = _cli(
        "--target",
        "web",
        "--version",
        "0.1.1-beta",
        "--build-number",
        "2",
        env={"DUVI_API_ORIGIN": "https://api.example.org"},
    )
    assert partial.returncode != 0
    assert "configured together" in partial.stderr

    insecure = _cli(
        "--target",
        "web",
        "--version",
        "0.1.1-beta",
        "--build-number",
        "2",
        env={
            **_PUBLIC_CLIENT_ENV,
            "DUVI_API_ORIGIN": "http://example.com",
        },
    )
    assert insecure.returncode != 0
    assert "https" in insecure.stderr
    assert "http://example.com" not in insecure.stderr


def test_release_workflow_forwards_optional_public_repository_variables() -> None:
    workflow = WORKFLOW.read_text(encoding="utf-8")
    for name in _PUBLIC_CLIENT_NAMES:
        assert f"vars.{name}" in workflow
        assert f"secrets.{name}" not in workflow
    assert "DUVI_KEYCLOAK_CLIENT_SECRET" not in workflow
    assert "secrets." not in workflow
