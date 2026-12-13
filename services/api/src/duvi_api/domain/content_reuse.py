from dataclasses import dataclass
from datetime import datetime, timedelta
from threading import Lock

from duvi_api.domain.content_review import ContentError


@dataclass(frozen=True)
class LearnerCopy:
    explanation: str
    evidence: str
    trace: str

    def __post_init__(self) -> None:
        if not self.explanation.strip() or not self.evidence.strip() or not self.trace.strip():
            raise ContentError("Learner text requires an explanation, evidence and a trace.")
        if len(self.explanation) > 500 or len(self.evidence) > 240 or len(self.trace) > 96:
            raise ContentError("Learner text exceeds the allowed length.")


class LearnerTextCache:
    def __init__(self, ttl: timedelta = timedelta(minutes=15), capacity: int = 256) -> None:
        self._ttl = ttl
        self._capacity = capacity
        self._entries: dict[tuple[str, str], tuple[datetime, LearnerCopy]] = {}
        self._lock = Lock()

    def get(self, learner_id: str, context: str, now: datetime) -> LearnerCopy | None:
        with self._lock:
            entry = self._entries.get((learner_id, context))
            if entry is None:
                return None
            expires_at, copy = entry
            if now >= expires_at:
                del self._entries[(learner_id, context)]
                return None
            return copy

    def put(self, learner_id: str, context: str, copy: LearnerCopy, now: datetime) -> None:
        with self._lock:
            self._entries = {key: value for key, value in self._entries.items() if value[0] > now}
            key = (learner_id, context)
            if key not in self._entries and len(self._entries) >= self._capacity:
                del self._entries[next(iter(self._entries))]
            self._entries[key] = (now + self._ttl, copy)
