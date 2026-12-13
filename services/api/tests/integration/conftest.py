import json
from hashlib import sha256
from pathlib import Path
from secrets import token_urlsafe

import pytest

from duvi_api.domain.content_review import Role


@pytest.fixture
def content_credentials(tmp_path: Path) -> tuple[Path, dict[str, str]]:
    roles = {role.value: role for role in Role}
    roles["student-b"] = Role.STUDENT
    tokens = {name: token_urlsafe(32) for name in roles}
    path = tmp_path / "content-credentials.json"
    path.write_text(
        json.dumps(
            [
                {
                    "actor_id": name,
                    "role": role,
                    "token_sha256": sha256(tokens[name].encode()).hexdigest(),
                }
                for name, role in roles.items()
            ]
        ),
        encoding="utf-8",
    )
    return path, tokens
