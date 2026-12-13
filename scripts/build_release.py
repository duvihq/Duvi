import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from typing import NamedTuple
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "apps" / "client"
APP_NAME = "Duvi"
TARGETS = ("web", "android", "ios", "macos", "linux", "windows")
HOSTS = {
    "darwin": ("web", "android", "ios", "macos"),
    "linux": ("web", "android", "linux"),
    "win32": ("web", "android", "windows"),
}
OUTPUT_SUFFIXES = {
    "web": "web.tar.gz",
    "android": "android-unsigned.apk",
    "ios": "ios-unsigned.ipa",
    "macos": "macos-unsigned.tar.gz",
}
DESKTOP_BUNDLES = {
    "linux": ("release/bundle", "gztar"),
    "windows": ("runner/Release", "zip"),
}
_RELEASE_VERSION = re.compile(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}(?:-beta)?")
_PUBLIC_CLIENT_SETTINGS = (
    "DUVI_API_ORIGIN",
    "DUVI_KEYCLOAK_ISSUER",
    "DUVI_KEYCLOAK_CLIENT_ID",
)
_LOOPBACK_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})
_PUBLIC_CLIENT_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$")
_INTERNET_PERMISSION = re.compile(
    r"^[ \t]*<uses-permission\b[^>]*"
    r"""android:name\s*=\s*["']android\.permission\.INTERNET["']"""
    r"[^>]*(?:/>|>\s*</uses-permission>)[ \t]*\r?\n?",
    re.MULTILINE,
)


class ReleaseVersion(NamedTuple):
    candidate: str
    native: str


def parse_release_version(version):
    """Split a release label into the candidate name and Flutter's build name.

    Candidate file names and checksums keep a `-beta` suffix. Flutter keeps
    only digits and dots in the Apple build name, so a dotted prerelease such
    as `beta.1` becomes a fourth segment and App Store validation rejects it.
    The embedded build name stays MAJOR.MINOR.PATCH, and the build number
    stays a positive integer for Android versionCode, CFBundleVersion, and
    the Windows file version.
    """
    if not _RELEASE_VERSION.fullmatch(version):
        raise ValueError("--version must be MAJOR.MINOR.PATCH or MAJOR.MINOR.PATCH-beta")
    native = version.removesuffix("-beta")
    return ReleaseVersion(version, native)


def flutter_version_args(release, build_number):
    return ["--build-name", release.native, "--build-number", build_number]


def pubspec_version(release, build_number):
    return f"{release.native}+{build_number}"


def public_client_defines(env=None):
    """Return dart-defines for the public client, or none when all three are omitted.

    Names match DuviRuntimeEndpoints.fromEnvironment. Partial configuration is
    rejected. URLs must be https, or http only for a loopback host, with no
    credentials, query, or fragment. The client id is a public identifier.
    """
    source = os.environ if env is None else env
    values = [str(source.get(name, "")).strip() for name in _PUBLIC_CLIENT_SETTINGS]
    if not any(values):
        return []
    if not all(values):
        raise ValueError(
            "DUVI_API_ORIGIN, DUVI_KEYCLOAK_ISSUER, and DUVI_KEYCLOAK_CLIENT_ID "
            "must be configured together"
        )
    origin, issuer, client_id = values
    _require_public_endpoint(origin, "DUVI_API_ORIGIN")
    _require_public_endpoint(issuer, "DUVI_KEYCLOAK_ISSUER")
    _require_public_client_id(client_id)
    return [
        f"--dart-define={name}={value}"
        for name, value in zip(_PUBLIC_CLIENT_SETTINGS, values, strict=True)
    ]


def _require_public_endpoint(value, name):
    if any(character.isspace() for character in value) or "?" in value or "#" in value:
        raise ValueError(
            f"{name} must be an https URL without credentials, a query, or a fragment"
        )
    try:
        parts = urlsplit(value)
        host = parts.hostname
    except ValueError as error:
        raise ValueError(
            f"{name} must be an https URL without credentials, a query, or a fragment"
        ) from error
    if not host or parts.username is not None or parts.password is not None or not parts.scheme:
        raise ValueError(
            f"{name} must be an https URL without credentials, a query, or a fragment"
        )
    if parts.scheme == "https" or (parts.scheme == "http" and host in _LOOPBACK_HOSTS):
        return
    raise ValueError(f"{name} must use https, or http only for a loopback host")


def _require_public_client_id(value):
    if not _PUBLIC_CLIENT_ID.fullmatch(value) or "secret" in value.casefold():
        raise ValueError("DUVI_KEYCLOAK_CLIENT_ID must be a public client id, not a secret")


def flutter_build_command(flutter, target, release, build_number, client_defines=()):
    command = [
        flutter,
        "build",
        "apk" if target == "android" else target,
        "--release",
        *flutter_version_args(release, build_number),
        f"--dart-define=DUVI_RELEASE_VERSION={release.candidate}",
        *client_defines,
    ]
    if target == "web":
        command.append("--no-web-resources-cdn")
    if target == "ios":
        command.append("--no-codesign")
    return command


def candidate_filename(version, target, arch=None):
    if target in DESKTOP_BUNDLES:
        if arch not in ("x64", "arm64"):
            raise ValueError(f"Expected x64 or arm64 for {target}, got {arch}")
        extension = ".tar.gz" if DESKTOP_BUNDLES[target][1] == "gztar" else ".zip"
        return f"duvi-{version}-{target}-{arch}{extension}"
    if arch is not None:
        raise ValueError(f"{target} candidates do not include an architecture")
    return f"duvi-{version}-{OUTPUT_SUFFIXES[target]}"


def replace(path, pattern, replacement):
    text = path.read_text(encoding="utf-8")
    updated = re.sub(pattern, replacement, text, flags=re.MULTILINE)
    if text != updated:
        path.write_text(updated, encoding="utf-8")


def set_plist(path, values):
    data = plistlib.loads(path.read_bytes())
    data.update(values)
    path.write_bytes(plistlib.dumps(data, sort_keys=False))


def ensure_android_internet(manifest):
    """Keep a single INTERNET permission on the release manifest.

    Flutter grants that permission only in the debug and profile overlays, so
    the main manifest is what a release build is allowed to use.
    """
    text = manifest.read_text(encoding="utf-8")
    permissions = list(_INTERNET_PERMISSION.finditer(text))
    remainder = _INTERNET_PERMISSION.sub("", text)
    if "android.permission.INTERNET" in remainder:
        raise ValueError(
            "Android release manifest must include android.permission.INTERNET exactly once"
        )
    if len(permissions) == 1 and text.count("android.permission.INTERNET") == 1:
        return
    opening = remainder.find("<manifest")
    end = remainder.find(">", opening)
    if opening < 0 or end < 0:
        raise ValueError("Android manifest is missing a manifest element")
    permission = '\n    <uses-permission android:name="android.permission.INTERNET"/>'
    manifest.write_text(
        remainder[: end + 1] + permission + remainder[end + 1 :],
        encoding="utf-8",
    )


def configure_runner(stage, target):
    runner = stage / target
    if target == "android":
        manifest = runner / "app/src/main/AndroidManifest.xml"
        replace(manifest, r'(<application\s+[^>]*?android:label=")[^"]*', r"\g<1>Duvi")
        ensure_android_internet(manifest)
        for gradle in (runner / "app").glob("build.gradle*"):
            replace(gradle, r"^[ \t]*signingConfig\s*[^\n]+\n", "")
    elif target == "ios":
        set_plist(
            runner / "Runner/Info.plist",
            {
                "CFBundleDisplayName": APP_NAME,
                "CFBundleName": APP_NAME,
                "NSCameraUsageDescription": "Use the camera to take photos for Duvi.",
                "NSPhotoLibraryUsageDescription": "Choose photos from your library for Duvi.",
            },
        )
    elif target == "macos":
        replace(
            runner / "Runner/Configs/AppInfo.xcconfig",
            r"^PRODUCT_NAME\s*=.*$",
            "PRODUCT_NAME = Duvi",
        )
        for configuration in ("Release", "DebugProfile"):
            set_plist(
                runner / f"Runner/{configuration}.entitlements",
                {
                    "com.apple.security.files.user-selected.read-only": True,
                    # The sandbox denies outgoing connections unless this is set.
                    "com.apple.security.network.client": True,
                },
            )
    elif target == "web":
        description = "Duvi · Diagnose exams, build study plans, and reinforce mastery."
        theme_color = "#f5f7ff"
        manifest = runner / "manifest.json"
        data = json.loads(manifest.read_text(encoding="utf-8"))
        data.update(
            name=APP_NAME,
            short_name=APP_NAME,
            description=description,
            background_color=theme_color,
            theme_color=theme_color,
        )
        manifest.write_text(json.dumps(data, indent=4) + "\n", encoding="utf-8")
        index = runner / "index.html"
        replace(index, r'(<html\b[^>]*?\blang=")[^"]*', r"\g<1>zh-CN")
        replace(index, r"<html\b(?![^>]*\blang=)", '<html lang="zh-CN"')
        replace(index, r"(<title>)[^<]*(</title>)", r"\g<1>Duvi\2")
        replace(
            index,
            r'(name="apple-mobile-web-app-title"\s+content=")[^"]*',
            r"\g<1>Duvi",
        )
        replace(index, r'(name="description"\s+content=")[^"]*', rf"\g<1>{description}")
        replace(index, r'(name="theme-color"\s+content=")[^"]*', rf"\g<1>{theme_color}")
        replace(
            index,
            r'<link\b(?=[^>]*\brel="manifest")[^>]*>',
            '<link rel="manifest" href="manifest.json" crossorigin="use-credentials">',
        )
    elif target == "linux":
        replace(
            runner / "runner/my_application.cc",
            r'(gtk_window_set_title\(window, ")[^"]*',
            r"\g<1>Duvi",
        )
    elif target == "windows":
        replace(runner / "runner/main.cpp", r'(window\.Create\(L")[^"]*', r"\g<1>Duvi")
        replace(
            runner / "runner/Runner.rc",
            r'(VALUE "(?:FileDescription|ProductName)", ")[^"]*',
            r"\g<1>Duvi",
        )


def png_size(path):
    with path.open("rb") as png:
        header = png.read(24)
    if len(header) != 24 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise ValueError(f"Not a PNG: {path}")
    return struct.unpack(">II", header[16:24])


def apply_icons(stage, target):
    source = stage / "assets/brand/app.png"
    if not source.is_file():
        return
    runner = stage / target
    if target == "linux":
        shutil.copyfile(source, runner / "duvi.png")
        with (runner / "CMakeLists.txt").open("a", encoding="utf-8") as cmake:
            cmake.write(
                '\ninstall(FILES "duvi.png" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" '
                "COMPONENT Runtime)\n"
            )
        replace(
            runner / "runner/my_application.cc",
            r'^  (gtk_window_set_title\(window, "Duvi"\);)$',
            '  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);\n'
            "  if (executable != nullptr) {\n"
            "    g_autofree gchar* directory = g_path_get_dirname(executable);\n"
            '    g_autofree gchar* icon = g_build_filename(directory, "data", "duvi.png", nullptr);'
            "\n"
            "    gtk_window_set_icon_from_file(window, icon, nullptr);\n"
            "  }\n"
            r"  \1",
        )
        return
    patterns = {
        "android": ("app/src/main/res/mipmap-*/ic_launcher.png",),
        "ios": ("Runner/Assets.xcassets/AppIcon.appiconset/*.png",),
        "macos": ("Runner/Assets.xcassets/AppIcon.appiconset/*.png",),
        "web": ("favicon.png", "icons/*.png"),
        "windows": ("runner/resources/app_icon.ico",),
    }
    source_size = png_size(source)
    try:
        from PIL import Image
    except ImportError:
        Image = None
        print(
            "Pillow not installed; replacing only icons that match the source PNG size.", flush=True
        )

    for pattern in patterns[target]:
        for icon in runner.glob(pattern):
            if icon.suffix == ".ico":
                if Image is not None:
                    with Image.open(source) as image:
                        image.save(
                            icon, sizes=[(size, size) for size in (16, 32, 48, 64, 128, 256)]
                        )
                continue
            size = png_size(icon)
            if size == source_size and (target != "ios" or Image is None):
                shutil.copyfile(source, icon)
            elif Image is not None:
                with Image.open(source) as image:
                    if target == "ios":
                        opaque = Image.new("RGB", image.size, "black")
                        image = image.convert("RGBA")
                        opaque.paste(image, mask=image.getchannel("A"))
                        image = opaque
                    image.resize(size, Image.Resampling.LANCZOS).save(icon)


def run(command, stage, env=None):
    subprocess.run(command, cwd=stage, env=env, check=True)


def require_unsigned_apk(path):
    with path.open("rb") as apk, zipfile.ZipFile(apk) as archive:
        apk.seek(archive.start_dir - 16)
        if apk.read(16) == b"APK Sig Block 42" or any(
            re.fullmatch(r"META-INF/[^/]+\.(?:RSA|DSA|EC|SF)", name, re.IGNORECASE)
            for name in archive.namelist()
        ):
            raise ValueError("Android release APK is signed; refusing to package it as unsigned")


def single_directory(parent, pattern):
    directories = sorted(path for path in parent.glob(pattern) if path.is_dir())
    if len(directories) != 1:
        raise ValueError(
            f"Expected one build directory matching {parent / pattern}, got {directories}"
        )
    return directories[0]


def pack(stage, target, output, version):
    build = stage / "build"
    if target in DESKTOP_BUNDLES:
        bundle_path, archive_format = DESKTOP_BUNDLES[target]
        bundles = {
            arch: build / target / arch / bundle_path
            for arch in ("x64", "arm64")
            if (build / target / arch / bundle_path).is_dir()
        }
        if len(bundles) != 1:
            raise ValueError(f"Expected one x64 or arm64 {target} release bundle, got {bundles}")
        arch, contents = next(iter(bundles.items()))
        filename = candidate_filename(version, target, arch)
        archive_base = output / filename.removesuffix(".tar.gz").removesuffix(".zip")
        archived = Path(shutil.make_archive(str(archive_base), archive_format, contents))
        if archived.name != filename:
            raise ValueError(f"Archive name {archived.name} did not match {filename}")
        return archived

    destination = output / candidate_filename(version, target)
    if target == "android":
        apk = build / "app/outputs/flutter-apk/app-release.apk"
        require_unsigned_apk(apk)
        shutil.copyfile(apk, destination)
    elif target == "ios":
        app = single_directory(build / "ios/iphoneos", "*.app")
        payload = stage / "Payload"
        payload.mkdir()
        app.rename(payload / app.name)
        run(["ditto", "-c", "-k", "--keepParent", str(payload), str(destination)], stage)
    elif target == "macos":
        app = single_directory(build / "macos/Build/Products/Release", "*.app")
        shutil.make_archive(str(destination)[:-7], "gztar", app.parent, app.name)
    elif target == "web":
        shutil.make_archive(str(destination)[:-7], "gztar", build / "web")
    return destination


def build_release(stage, target, flutter, output, release, build_number, client_defines=()):
    if not (stage / target).is_dir():
        run(
            [
                flutter,
                "create",
                ".",
                f"--platforms={target}",
                "--project-name",
                "duvi",
                "--org",
                "ai.duvi",
                "--no-pub",
            ],
            stage,
        )
    configure_runner(stage, target)
    apply_icons(stage, target)

    command = flutter_build_command(flutter, target, release, build_number, client_defines)
    env = os.environ.copy()
    if target == "macos":
        # Flutter forwards FLUTTER_XCODE_* as xcodebuild settings.
        env.update(
            FLUTTER_XCODE_CODE_SIGNING_ALLOWED="NO", FLUTTER_XCODE_CODE_SIGNING_REQUIRED="NO"
        )
    run(command, stage, env)
    return pack(stage, target, output, release.candidate)


def write_candidates(packages, output):
    output.mkdir(parents=True, exist_ok=True)
    manifest = output / "SHA256SUMS.txt"
    checksums = {}
    if manifest.exists():
        for line in manifest.read_text(encoding="utf-8").splitlines():
            match = re.fullmatch(r"([0-9a-fA-F]{64}) [ *](.+)", line)
            if not match:
                raise ValueError(f"Invalid checksum entry in {manifest}: {line}")
            digest, name = match.groups()
            checksums[name] = digest

    for package in packages:
        shutil.copyfile(package, output / package.name)
        with package.open("rb") as artifact:
            checksums[package.name] = hashlib.file_digest(artifact, "sha256").hexdigest()
        print(output / package.name)

    manifest.write_text(
        "".join(f"{digest}  {name}\n" for name, digest in sorted(checksums.items())),
        encoding="utf-8",
        newline="\n",
    )


def main():
    parser = argparse.ArgumentParser(
        prog="build-release.sh",
        description="Build unsigned Duvi release candidates.",
        epilog="'all' builds the targets supported by the current host. Python 3.11+ is required; "
        "install Pillow to resize branding assets.",
    )
    parser.add_argument("--target", choices=(*TARGETS, "all"), required=True)
    parser.add_argument(
        "--version",
        default="0.1.1-beta",
        help="MAJOR.MINOR.PATCH or MAJOR.MINOR.PATCH-beta (default: 0.1.1-beta)",
    )
    parser.add_argument("--build-number", default="2")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "dist/releases")
    args = parser.parse_args()
    try:
        release = parse_release_version(args.version)
    except ValueError as error:
        parser.error(str(error))
    if not re.fullmatch(r"[1-9][0-9]*", args.build_number):
        parser.error("--build-number must be a positive integer")
    try:
        client_defines = public_client_defines()
    except ValueError as error:
        parser.error(str(error))

    supported = HOSTS.get(sys.platform, ())
    targets = supported if args.target == "all" else (args.target,)
    if not targets or not all(target in supported for target in targets):
        parser.error(
            f"{args.target} is not supported on this host; "
            f"supported targets: {', '.join(supported)}"
        )
    flutter = shutil.which("flutter.bat" if sys.platform == "win32" else "flutter")
    if not flutter:
        parser.error("Flutter SDK not found on PATH")
    output = args.output_dir.resolve()
    if output.is_relative_to(CLIENT):
        parser.error("--output-dir must be outside apps/client")
    if args.target == "all":
        print(f"Building host-supported targets: {', '.join(targets)}", flush=True)

    with tempfile.TemporaryDirectory(prefix="duvi-") as directory:
        temp = Path(directory)
        stage = temp / "client"
        shutil.copytree(
            CLIENT,
            stage,
            ignore=shutil.ignore_patterns(
                ".dart_tool",
                ".flutter-plugins*",
                ".git",
                ".gradle",
                "build",
                "ephemeral",
                "Pods",
            ),
        )
        pubspec = stage / "pubspec.yaml"
        replace(
            pubspec,
            r"^version:[^\n]*",
            f"version: {pubspec_version(release, args.build_number)}",
        )
        packages = [
            build_release(
                stage, target, flutter, temp, release, args.build_number, client_defines
            )
            for target in targets
        ]
        write_candidates(packages, output)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        sys.exit(f"Release build failed: {error}")
