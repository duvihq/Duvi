from collections.abc import Callable, Sequence
from contextlib import AbstractContextManager
from functools import cached_property
from hashlib import file_digest
from importlib import import_module
from pathlib import Path
from typing import Protocol, cast

from duvi_api.domain.wiki import Embedding

_BGE_M3_FILES = {
    "config.json": "26159e7ad065073448460117eb24b7a4572f6f4e78eadff65dc0a11c052449fa",
    "pytorch_model.bin": "b5e0ce3470abf5ef3831aa1bd5553b486803e83251590ab7ff35a117cf6aad38",
    "sentencepiece.bpe.model": "cfc8146abe2a0488e9e2a0c56de7952f7c11ab059eca145a0a727afce0db2865",
    "special_tokens_map.json": "8c785abebea9ae3257b61681b4e6fd8365ceafde980c21970d001e834cf10835",
    "tokenizer.json": "21106b6d7dab2952c1d496fb21d5dc9db75c28ed361a05f5020bbba27810dd08",
    "tokenizer_config.json": "a62b2b6784f990259fddef5f16388693a8043be4f69179e6a5257eeb3f9abac4",
}


class _Tokenizer(Protocol):
    def __call__(
        self,
        texts: list[str],
        *,
        padding: bool,
        truncation: bool,
        max_length: int,
        return_tensors: str,
    ) -> dict[str, object]: ...


class _Tensor(Protocol):
    def __getitem__(self, key: tuple[slice, int]) -> "_Tensor": ...

    def tolist(self) -> list[list[float]]: ...


class _ModelOutput(Protocol):
    @property
    def last_hidden_state(self) -> _Tensor: ...


class _Model(Protocol):
    def __call__(self, **inputs: object) -> _ModelOutput: ...

    def eval(self) -> None: ...


class LocalBgeM3:
    model_id = "BAAI/bge-m3@5617a9f61b028005a4858fdac845db406aefb181:cls-512"

    def __init__(self, model_path: Path) -> None:
        self._model_path = model_path

    @cached_property
    def _backend(self) -> tuple[_Tokenizer, _Model, Callable[[], AbstractContextManager[object]]]:
        self._verify_snapshot()
        transformers = import_module("transformers")
        torch = import_module("torch")
        tokenizer = cast(
            _Tokenizer,
            transformers.AutoTokenizer.from_pretrained(
                self._model_path, local_files_only=True, trust_remote_code=False
            ),
        )
        model = cast(
            _Model,
            transformers.AutoModel.from_pretrained(
                self._model_path,
                local_files_only=True,
                trust_remote_code=False,
            ),
        )
        model.eval()
        return (
            tokenizer,
            model,
            cast(Callable[[], AbstractContextManager[object]], torch.inference_mode),
        )

    def _verify_snapshot(self) -> None:
        if not self._model_path.is_dir():
            raise ValueError("BGE-M3 requires a local model directory")
        entries = {file.name: file for file in self._model_path.iterdir() if file.is_file()}
        if entries.keys() != _BGE_M3_FILES.keys():
            raise ValueError("BGE-M3 directory must contain exactly the pinned snapshot files")
        for name, expected in _BGE_M3_FILES.items():
            with entries[name].open("rb") as file:
                if file_digest(file, "sha256").hexdigest() != expected:
                    raise ValueError(f"BGE-M3 file {name} does not match the pinned revision")

    def embed(self, texts: Sequence[str]) -> Sequence[Embedding]:
        if not texts:
            return ()
        tokenizer, model, inference = self._backend
        vectors: list[Embedding] = []
        with inference():
            for start in range(0, len(texts), 8):
                inputs = tokenizer(
                    list(texts[start : start + 8]),
                    padding=True,
                    truncation=True,
                    max_length=512,
                    return_tensors="pt",
                )
                dense = model(**inputs).last_hidden_state[:, 0].tolist()
                vectors.extend(tuple(row) for row in dense)
        return vectors
