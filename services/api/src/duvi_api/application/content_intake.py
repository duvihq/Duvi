from typing import Protocol


class TextRecognition(Protocol):
    def transcribe(self, source: str) -> str: ...


class ErrorTagging(Protocol):
    def suggest(self, transcript: str) -> tuple[str, ...]: ...


class IntakePreview:
    def __init__(self, recognition: TextRecognition, tagging: ErrorTagging) -> None:
        self._recognition = recognition
        self._tagging = tagging

    def preview(self, source: str) -> tuple[str, tuple[str, ...]]:
        transcript = self._recognition.transcribe(source)
        return transcript, self._tagging.suggest(transcript)
