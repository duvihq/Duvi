from dataclasses import replace
from datetime import datetime

from duvi_api.domain.diagnosis import AttemptEvidence, TeacherMark, validate_canonical_node_ids
from duvi_api.domain.models import KnowledgeNodeId, LearnerId
from duvi_api.domain.paper_capture import (
    MAX_CANDIDATES_PER_PAPER,
    CandidateId,
    CandidateReviewState,
    CapturedPage,
    PaperCapture,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
    PaperStatus,
    PaperValidationError,
    QuestionCandidate,
    RecognitionRun,
    clean_transcription_text,
)


def create_paper(
    *,
    paper_id: PaperId,
    owner_id: LearnerId,
    source: PaperSource,
    marking_status: PaperMarkingStatus,
    device: str,
    captured_at: datetime,
    now: datetime,
    owner_enrollment_id: str | None = None,
) -> PaperCapture:
    return PaperCapture(
        paper_id=paper_id,
        owner_id=owner_id,
        source=source,
        marking_status=marking_status,
        device=clean_transcription_text(device),
        captured_at=captured_at,
        status=PaperStatus.CAPTURING,
        pages=(),
        candidates=(),
        recognition=None,
        confirmed_at=None,
        updated_at=now,
        version=1,
        owner_enrollment_id=owner_enrollment_id,
    )


def update_paper_metadata(
    paper: PaperCapture,
    *,
    source: PaperSource | None = None,
    marking_status: PaperMarkingStatus | None = None,
    now: datetime,
) -> PaperCapture:
    if paper.status is PaperStatus.CONFIRMED:
        raise PaperConflictError(
            "Confirmed paper metadata cannot be modified",
            code="paper_already_confirmed",
        )
    return replace(
        paper,
        source=source if source is not None else paper.source,
        marking_status=marking_status if marking_status is not None else paper.marking_status,
        updated_at=now,
        version=paper.version + 1,
    )


def attach_page(paper: PaperCapture, page: CapturedPage, *, now: datetime) -> PaperCapture:
    if paper.status is PaperStatus.CONFIRMED:
        raise PaperConflictError(
            "Cannot upload pages after paper confirmation",
            code="paper_already_confirmed",
        )
    by_number = {existing.page_number: existing for existing in paper.pages}
    existing_page = by_number.get(page.page_number)
    if existing_page is not None and page.asset.version <= existing_page.asset.version:
        raise PaperConflictError(
            f"Page {page.page_number} asset version must strictly exceed "
            f"{existing_page.asset.version}",
            code="page_asset_version_conflict",
        )
    by_number[page.page_number] = page
    ordered = tuple(by_number[num] for num in sorted(by_number))
    # Replacing or adding a page invalidates any prior recognition snapshot so the
    # learner cannot confirm stale transcriptions against updated page imagery.
    return replace(
        paper,
        status=PaperStatus.CAPTURING,
        pages=ordered,
        candidates=(),
        recognition=None,
        updated_at=now,
        version=paper.version + 1,
    )


def validate_pages_for_recognition(paper: PaperCapture) -> tuple[CapturedPage, ...]:
    if paper.status is PaperStatus.CONFIRMED:
        raise PaperConflictError(
            "Confirmed paper cannot be recognized again",
            code="paper_already_confirmed",
        )
    if not paper.pages:
        raise PaperConflictError(
            "Upload at least one page before running recognition",
            code="pages_required",
        )
    expected = tuple(range(1, len(paper.pages) + 1))
    actual = tuple(page.page_number for page in paper.pages)
    if actual != expected:
        raise PaperConflictError(
            f"Page numbers must be contiguous starting at 1; got {list(actual)}",
            code="page_order_gap",
        )
    return paper.pages


def apply_recognition(
    paper: PaperCapture,
    *,
    candidates: tuple[QuestionCandidate, ...],
    run: RecognitionRun,
    now: datetime,
) -> PaperCapture:
    if paper.status is PaperStatus.CONFIRMED:
        raise PaperConflictError(
            "Cannot apply recognition to a confirmed paper",
            code="paper_already_confirmed",
        )
    if len(candidates) > MAX_CANDIDATES_PER_PAPER:
        raise PaperValidationError(
            f"At most {MAX_CANDIDATES_PER_PAPER} candidates are allowed per paper"
        )
    # Recognition always transitions into explicit confirmation, never directly to confirmed.
    return replace(
        paper,
        status=PaperStatus.NEEDS_CONFIRMATION,
        candidates=candidates,
        recognition=run,
        confirmed_at=None,
        updated_at=now,
        version=paper.version + 1,
    )


def edit_candidate(
    paper: PaperCapture,
    candidate_id: CandidateId,
    *,
    printed_text: str | None = None,
    formula_latex: str | None = None,
    student_handwriting_latex: str | None = None,
    teacher_mark: TeacherMark | None = None,
    now: datetime,
) -> PaperCapture:
    if paper.status is not PaperStatus.NEEDS_CONFIRMATION:
        raise PaperConflictError(
            "Candidates can only be edited while awaiting confirmation",
            code="paper_not_editable",
        )
    updated: list[QuestionCandidate] = []
    found = False
    for candidate in paper.candidates:
        if candidate.candidate_id != candidate_id:
            updated.append(candidate)
            continue
        found = True
        new_printed = (
            clean_transcription_text(printed_text)
            if printed_text is not None
            else candidate.printed_text
        )
        new_formula = (
            clean_transcription_text(formula_latex)
            if formula_latex is not None
            else candidate.formula_latex
        )
        new_handwriting = (
            clean_transcription_text(student_handwriting_latex)
            if student_handwriting_latex is not None
            else candidate.student_handwriting_latex
        )
        new_mark = teacher_mark if teacher_mark is not None else candidate.teacher_mark
        remaining_reasons = tuple(
            reason
            for reason in candidate.review_reasons
            if reason in {"corrupted_figure", "figure_crop_unavailable"}
        )
        new_state = (
            CandidateReviewState.NEEDS_REVIEW
            if remaining_reasons
            else CandidateReviewState.REVIEWED
        )
        updated.append(
            QuestionCandidate(
                candidate_id=candidate.candidate_id,
                question_number=candidate.question_number,
                page_number=candidate.page_number,
                printed_text=new_printed,
                formula_latex=new_formula,
                student_handwriting_latex=new_handwriting,
                teacher_mark=new_mark,
                figures=candidate.figures,
                figure_asset_keys=candidate.figure_asset_keys,
                confidence=candidate.confidence,
                formula_confidence=candidate.formula_confidence,
                handwriting_confidence=candidate.handwriting_confidence,
                review_state=new_state,
                review_reasons=remaining_reasons,
                original_formula_latex=candidate.original_formula_latex,
                original_student_handwriting_latex=candidate.original_student_handwriting_latex,
            )
        )
    if not found:
        raise PaperNotFoundError(f"Candidate '{candidate_id}' not found")
    return replace(paper, candidates=tuple(updated), updated_at=now, version=paper.version + 1)


def add_manual_candidate(
    paper: PaperCapture,
    *,
    candidate_id: CandidateId,
    question_number: str,
    page_number: int,
    printed_text: str,
    formula_latex: str,
    student_handwriting_latex: str,
    teacher_mark: TeacherMark,
    now: datetime,
) -> PaperCapture:
    if paper.status is not PaperStatus.NEEDS_CONFIRMATION:
        raise PaperConflictError(
            "Candidates can only be added while awaiting confirmation",
            code="paper_not_editable",
        )
    if len(paper.candidates) >= MAX_CANDIDATES_PER_PAPER:
        raise PaperConflictError(
            f"Paper already has the maximum of {MAX_CANDIDATES_PER_PAPER} candidates",
            code="candidate_limit_reached",
        )
    valid_pages = {page.page_number for page in paper.pages}
    if page_number not in valid_pages:
        raise PaperValidationError(f"page_number {page_number} does not match an uploaded page")
    cleaned_number = clean_transcription_text(question_number)
    if any(existing.question_number == cleaned_number for existing in paper.candidates):
        raise PaperConflictError(
            f"Question number '{cleaned_number}' already exists on this paper",
            code="duplicate_question_number",
        )
    cleaned_formula = clean_transcription_text(formula_latex)
    cleaned_handwriting = clean_transcription_text(student_handwriting_latex)
    candidate = QuestionCandidate(
        candidate_id=candidate_id,
        question_number=cleaned_number,
        page_number=page_number,
        printed_text=clean_transcription_text(printed_text),
        formula_latex=cleaned_formula,
        student_handwriting_latex=cleaned_handwriting,
        teacher_mark=teacher_mark,
        figures=(),
        figure_asset_keys=(),
        confidence=1.0,
        formula_confidence=1.0,
        handwriting_confidence=1.0,
        review_state=CandidateReviewState.REVIEWED,
        review_reasons=(),
        original_formula_latex=cleaned_formula,
        original_student_handwriting_latex=cleaned_handwriting,
    )
    return replace(
        paper, candidates=(*paper.candidates, candidate), updated_at=now, version=paper.version + 1
    )


def remove_candidate(
    paper: PaperCapture, candidate_id: CandidateId, *, now: datetime
) -> PaperCapture:
    if paper.status is not PaperStatus.NEEDS_CONFIRMATION:
        raise PaperConflictError(
            "Candidates can only be removed while awaiting confirmation",
            code="paper_not_editable",
        )
    remaining = tuple(c for c in paper.candidates if c.candidate_id != candidate_id)
    if len(remaining) == len(paper.candidates):
        raise PaperNotFoundError(f"Candidate '{candidate_id}' not found")
    return replace(paper, candidates=remaining, updated_at=now, version=paper.version + 1)


def confirm_paper(
    paper: PaperCapture,
    *,
    reviewed_candidate_ids: frozenset[CandidateId],
    source: PaperSource | None = None,
    now: datetime,
) -> PaperCapture:
    if paper.status is PaperStatus.CONFIRMED:
        raise PaperConflictError("Paper is already confirmed", code="paper_already_confirmed")
    if paper.status is not PaperStatus.NEEDS_CONFIRMATION:
        raise PaperConflictError(
            "Run recognition before confirming this paper",
            code="recognition_required",
        )
    validate_pages_for_recognition(paper)
    if not paper.candidates:
        raise PaperConflictError(
            "At least one question candidate is required before confirmation",
            code="candidates_required",
        )
    unreviewed = tuple(
        candidate.candidate_id
        for candidate in paper.candidates
        if candidate.review_state is CandidateReviewState.NEEDS_REVIEW
        and candidate.candidate_id not in reviewed_candidate_ids
    )
    if unreviewed:
        raise PaperConflictError(
            "Low-confidence or figure-flagged candidates must be explicitly reviewed "
            "before confirmation",
            code="confirmation_review_required",
            unreviewed_candidate_ids=unreviewed,
        )
    confirmed_candidates = tuple(
        replace(candidate, review_state=CandidateReviewState.REVIEWED, review_reasons=())
        for candidate in paper.candidates
    )
    return replace(
        paper,
        source=source if source is not None else paper.source,
        status=PaperStatus.CONFIRMED,
        candidates=confirmed_candidates,
        confirmed_at=now,
        updated_at=now,
        version=paper.version + 1,
    )


def derive_candidate_question_text(candidate: QuestionCandidate) -> str:
    printed = candidate.printed_text.strip()
    formula = candidate.formula_latex.strip()
    if not printed:
        return formula
    if not formula or formula in printed:
        return printed
    return f"{printed}\n{formula}"


def derive_confirmed_candidate_attempt(
    paper: PaperCapture,
    *,
    candidate_id: CandidateId,
    node_ids: tuple[KnowledgeNodeId, ...],
) -> tuple[QuestionCandidate, AttemptEvidence]:
    if not paper.is_ready_for_diagnosis:
        raise PaperConflictError(
            "Confirm the paper before running diagnosis",
            code="paper_not_confirmed",
        )
    candidate = next(
        (item for item in paper.candidates if item.candidate_id == candidate_id),
        None,
    )
    if candidate is None:
        raise PaperNotFoundError(f"Candidate '{candidate_id}' not found")
    validated_nodes = validate_canonical_node_ids(node_ids)
    student_step = candidate.student_handwriting_latex.strip()
    if not student_step:
        raise PaperConflictError(
            "Candidate has no student handwriting step to diagnose",
            code="candidate_student_step_required",
        )
    attempt = AttemptEvidence(
        item_id=f"{paper.paper_id}:{candidate.candidate_id}",
        question_latex=derive_candidate_question_text(candidate),
        student_step_latex=student_step,
        teacher_mark=candidate.teacher_mark,
        node_ids=validated_nodes,
    )
    return candidate, attempt
