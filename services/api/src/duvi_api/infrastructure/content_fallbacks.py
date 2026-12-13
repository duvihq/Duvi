class PastedTextRecognition:
    def transcribe(self, source: str) -> str:
        return source.strip()


class KeywordTagging:
    def suggest(self, transcript: str) -> tuple[str, ...]:
        text = transcript.casefold()
        return ("inverse-operation",) if "solve" in text and "=" in text else ()
