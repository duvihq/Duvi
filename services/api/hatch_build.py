from pathlib import Path
from runpy import run_path
from typing import Any

from hatchling.builders.hooks.plugin.interface import BuildHookInterface


class ConsoleAssetsHook(BuildHookInterface):
    def initialize(self, version: str, build_data: dict[str, Any]) -> None:
        http = Path("duvi_api/interfaces/http")
        source = Path(self.root) / "src" / http
        assets: dict[str, Path] = run_path(str(source / "console_assets.py"))["CONSOLE_ASSETS"]
        target = http / "content_console/assets"
        if self.target_name == "sdist":
            target = Path("src") / target
        for name, path in assets.items():
            if not path.is_file():
                raise FileNotFoundError(f"Missing curriculum console asset: {name}")
            # Wheels built from an sdist already include the packaged files.
            if not path.is_relative_to(source):
                build_data["force_include"][str(path)] = (target / name).as_posix()
