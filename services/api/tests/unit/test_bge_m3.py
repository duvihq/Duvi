from hashlib import sha256
from pathlib import Path

import pytest

from duvi_api.infrastructure import bge_m3


def test_embed_refuses_mismatched_weights_under_pinned_model_id(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    weights = "pytorch_model.bin"
    monkeypatch.setattr(bge_m3, "_BGE_M3_FILES", {weights: sha256(b"pinned weights").hexdigest()})
    (tmp_path / weights).write_bytes(b"other revision")

    with pytest.raises(ValueError, match=r"pytorch_model\.bin does not match the pinned revision"):
        bge_m3.LocalBgeM3(tmp_path).embed(["query"])
