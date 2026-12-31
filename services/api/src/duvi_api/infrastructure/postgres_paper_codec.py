from typing import Any

from psycopg import Connection

from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.model_adapter import ModelFailureKind, TraceId
from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import (
    CandidateId,
    CandidateReviewState,
    CapturedPage,
    CaptureOrigin,
    FigureStatus,
    NormalizedBoundingBox,
    PaperCapture,
    PaperId,
    PaperMarkingStatus,
    PaperSource,
    PaperStatus,
    QuestionCandidate,
    RecognitionRun,
    RecognizedFigure,
)
from duvi_api.domain.persistence import AssetReference


def sync_pages(db: Connection[tuple[Any, ...]], paper: PaperCapture) -> None:
    existing_rows = db.execute(
        "SELECT page_number, asset_key, asset_version FROM paper_pages WHERE paper_id = %s",
        (str(paper.paper_id),),
    ).fetchall()
    existing = {num: (key, ver) for num, key, ver in existing_rows}
    desired_numbers = {page.page_number for page in paper.pages}
    for stale_number in existing.keys() - desired_numbers:
        db.execute(
            "DELETE FROM paper_pages WHERE paper_id = %s AND page_number = %s",
            (str(paper.paper_id), stale_number),
        )
    for page in paper.pages:
        pair = (str(page.asset.asset_key), page.asset.version)
        if page.page_number not in existing:
            db.execute(
                "INSERT INTO paper_pages ("
                "paper_id, page_number, asset_key, asset_version, content_type, byte_size, "
                "sha256, width, height, origin, captured_at, device"
                ") VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
                (
                    str(paper.paper_id),
                    page.page_number,
                    pair[0],
                    pair[1],
                    page.content_type,
                    page.byte_size,
                    page.sha256,
                    page.width,
                    page.height,
                    page.origin.value,
                    page.captured_at,
                    page.device,
                ),
            )
        elif existing[page.page_number] != pair:
            db.execute(
                "UPDATE paper_pages SET asset_key = %s, asset_version = %s, content_type = %s, "
                "byte_size = %s, sha256 = %s, width = %s, height = %s, origin = %s, "
                "captured_at = %s, device = %s WHERE paper_id = %s AND page_number = %s",
                (
                    pair[0],
                    pair[1],
                    page.content_type,
                    page.byte_size,
                    page.sha256,
                    page.width,
                    page.height,
                    page.origin.value,
                    page.captured_at,
                    page.device,
                    str(paper.paper_id),
                    page.page_number,
                ),
            )


def sync_recognition(db: Connection[tuple[Any, ...]], paper: PaperCapture) -> None:
    run = paper.recognition
    if run is None:
        db.execute("DELETE FROM paper_recognitions WHERE paper_id = %s", (str(paper.paper_id),))
        return
    db.execute(
        "INSERT INTO paper_recognitions ("
        "paper_id, available, degraded, trace_id, provider, model, prompt_version, "
        "confidence_threshold, recognized_at, failure_kind, warnings"
        ") VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s) "
        "ON CONFLICT (paper_id) DO UPDATE SET "
        "available = EXCLUDED.available, degraded = EXCLUDED.degraded, "
        "trace_id = EXCLUDED.trace_id, provider = EXCLUDED.provider, "
        "model = EXCLUDED.model, prompt_version = EXCLUDED.prompt_version, "
        "confidence_threshold = EXCLUDED.confidence_threshold, "
        "recognized_at = EXCLUDED.recognized_at, failure_kind = EXCLUDED.failure_kind, "
        "warnings = EXCLUDED.warnings",
        (
            str(paper.paper_id),
            run.available,
            run.degraded,
            str(run.trace_id),
            run.provider,
            run.model,
            run.prompt_version,
            run.confidence_threshold,
            run.recognized_at,
            run.failure_kind.value if run.failure_kind is not None else None,
            list(run.warnings),
        ),
    )


def sync_candidates(db: Connection[tuple[Any, ...]], paper: PaperCapture) -> None:
    db.execute("DELETE FROM paper_candidates WHERE paper_id = %s", (str(paper.paper_id),))
    if not paper.candidates:
        return
    with db.cursor() as cursor:
        cursor.executemany(
            "INSERT INTO paper_candidates ("
            "paper_id, candidate_id, position, question_number, page_number, printed_text, "
            "formula_latex, student_handwriting_latex, teacher_mark, confidence, "
            "formula_confidence, handwriting_confidence, review_state, review_reasons, "
            "original_formula_latex, original_student_handwriting_latex"
            ") VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
            [
                (
                    str(paper.paper_id),
                    str(c.candidate_id),
                    pos,
                    c.question_number,
                    c.page_number,
                    c.printed_text,
                    c.formula_latex,
                    c.student_handwriting_latex,
                    c.teacher_mark.value,
                    c.confidence,
                    c.formula_confidence,
                    c.handwriting_confidence,
                    c.review_state.value,
                    list(c.review_reasons),
                    c.original_formula_latex,
                    c.original_student_handwriting_latex,
                )
                for pos, c in enumerate(paper.candidates)
            ],
        )
        figure_rows = [
            (
                str(paper.paper_id),
                str(c.candidate_id),
                fig_pos,
                fig.figure_id,
                fig.page_number,
                str(fig.asset.asset_key) if fig.asset is not None else None,
                fig.asset.version if fig.asset is not None else None,
                fig.bbox.x if fig.bbox is not None else None,
                fig.bbox.y if fig.bbox is not None else None,
                fig.bbox.width if fig.bbox is not None else None,
                fig.bbox.height if fig.bbox is not None else None,
                fig.description,
                fig.status.value,
                fig.confidence,
            )
            for c in paper.candidates
            for fig_pos, fig in enumerate(c.figures)
        ]
        if figure_rows:
            cursor.executemany(
                "INSERT INTO paper_candidate_figures ("
                "paper_id, candidate_id, position, figure_id, page_number, asset_key, "
                "asset_version, bbox_x, bbox_y, bbox_width, bbox_height, description, "
                "status, confidence"
                ") VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
                figure_rows,
            )


def sync_assets(db: Connection[tuple[Any, ...]], paper: PaperCapture) -> None:
    existing_rows = db.execute(
        "SELECT asset_key, asset_version FROM paper_assets WHERE paper_id = %s",
        (str(paper.paper_id),),
    ).fetchall()
    existing = {(key, ver) for key, ver in existing_rows}
    desired = {(str(ref.asset_key), ref.version) for ref in paper.active_assets()}
    removed = sorted(existing - desired)
    added = sorted(desired - existing)
    with db.cursor() as cursor:
        if removed:
            cursor.executemany(
                "DELETE FROM paper_assets "
                "WHERE paper_id = %s AND asset_key = %s AND asset_version = %s",
                [(str(paper.paper_id), key, ver) for key, ver in removed],
            )
        if added:
            cursor.executemany(
                "INSERT INTO paper_assets (paper_id, asset_key, asset_version) VALUES (%s, %s, %s)",
                [(str(paper.paper_id), key, ver) for key, ver in added],
            )


def materialize_paper(db: Connection[tuple[Any, ...]], row: tuple[Any, ...]) -> PaperCapture:
    (
        paper_id,
        owner_id,
        enrollment_id,
        version,
        source,
        marking_status,
        device,
        captured_at,
        status,
        confirmed_at,
        updated_at,
    ) = row
    page_rows = db.execute(
        "SELECT page_number, asset_key, asset_version, content_type, byte_size, sha256, "
        "width, height, origin, captured_at, device "
        "FROM paper_pages WHERE paper_id = %s ORDER BY page_number",
        (paper_id,),
    ).fetchall()
    pages = tuple(
        CapturedPage(
            page_number=r[0],
            asset=AssetReference(AssetKey(r[1]), r[2]),
            content_type=r[3],
            byte_size=r[4],
            sha256=r[5],
            width=r[6],
            height=r[7],
            origin=CaptureOrigin(r[8]),
            captured_at=r[9],
            device=r[10],
        )
        for r in page_rows
    )
    rec_row = db.execute(
        "SELECT available, degraded, trace_id, provider, model, prompt_version, "
        "confidence_threshold, recognized_at, failure_kind, warnings "
        "FROM paper_recognitions WHERE paper_id = %s",
        (paper_id,),
    ).fetchone()
    recognition = (
        RecognitionRun(
            available=rec_row[0],
            degraded=rec_row[1],
            trace_id=TraceId(rec_row[2]),
            provider=rec_row[3],
            model=rec_row[4],
            prompt_version=rec_row[5],
            confidence_threshold=rec_row[6],
            recognized_at=rec_row[7],
            failure_kind=ModelFailureKind(rec_row[8]) if rec_row[8] is not None else None,
            warnings=tuple(rec_row[9]),
        )
        if rec_row is not None
        else None
    )
    fig_rows = db.execute(
        "SELECT candidate_id, figure_id, page_number, asset_key, asset_version, "
        "bbox_x, bbox_y, bbox_width, bbox_height, description, status, confidence "
        "FROM paper_candidate_figures WHERE paper_id = %s ORDER BY candidate_id, position",
        (paper_id,),
    ).fetchall()
    figures_by_candidate: dict[str, list[RecognizedFigure]] = {}
    for r in fig_rows:
        figures_by_candidate.setdefault(r[0], []).append(
            RecognizedFigure(
                figure_id=r[1],
                page_number=r[2],
                asset=AssetReference(AssetKey(r[3]), r[4]) if r[3] is not None else None,
                bbox=NormalizedBoundingBox(r[5], r[6], r[7], r[8]) if r[5] is not None else None,
                description=r[9],
                status=FigureStatus(r[10]),
                confidence=r[11],
            )
        )
    cand_rows = db.execute(
        "SELECT candidate_id, question_number, page_number, printed_text, formula_latex, "
        "student_handwriting_latex, teacher_mark, confidence, formula_confidence, "
        "handwriting_confidence, review_state, review_reasons, original_formula_latex, "
        "original_student_handwriting_latex "
        "FROM paper_candidates WHERE paper_id = %s ORDER BY position",
        (paper_id,),
    ).fetchall()
    candidates = tuple(
        QuestionCandidate(
            candidate_id=CandidateId(r[0]),
            question_number=r[1],
            page_number=r[2],
            printed_text=r[3],
            formula_latex=r[4],
            student_handwriting_latex=r[5],
            teacher_mark=TeacherMark(r[6]),
            figures=(figs := tuple(figures_by_candidate.get(r[0], ()))),
            figure_asset_keys=tuple(f.asset for f in figs if f.asset is not None),
            confidence=r[7],
            formula_confidence=r[8],
            handwriting_confidence=r[9],
            review_state=CandidateReviewState(r[10]),
            review_reasons=tuple(r[11]),
            original_formula_latex=r[12],
            original_student_handwriting_latex=r[13],
        )
        for r in cand_rows
    )
    return PaperCapture(
        paper_id=PaperId(paper_id),
        owner_id=LearnerId(owner_id),
        source=PaperSource(source),
        marking_status=PaperMarkingStatus(marking_status),
        device=device,
        captured_at=captured_at,
        status=PaperStatus(status),
        pages=pages,
        candidates=candidates,
        recognition=recognition,
        confirmed_at=confirmed_at,
        updated_at=updated_at,
        version=version,
        owner_enrollment_id=str(enrollment_id),
    )
