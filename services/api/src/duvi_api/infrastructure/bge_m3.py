from collections.abc import Callable, Sequence
from contextlib import AbstractContextManager
from functools import cached_property
from importlib import import_module
from pathlib import Path
from typing import Protocol, cast

from duvi_api.domain.wiki import Embedding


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
        if not self._model_path.is_dir():
            raise ValueError("BGE-M3 requires a local model directory")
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
