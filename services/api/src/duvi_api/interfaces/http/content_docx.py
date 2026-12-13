from functools import partial

from fastapi import Request
from pydantic import ValidationError
from starlette.concurrency import run_in_threadpool

from duvi_api.application.content_documents import DocumentImporter
from duvi_api.domain.content_review import ContentError
from duvi_api.infrastructure.content_docx import MAX_DOCX_BYTES
from duvi_api.interfaces.http.content_package import Criterion, Package, Question

DOCX_MEDIA_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"


async def preview_docx(
    request: Request, importer: DocumentImporter, package: str, version: int
) -> Package:
    if request.headers.get("content-type") != DOCX_MEDIA_TYPE:
        raise ContentError("Choose a DOCX file.")
    source = bytearray()
    async for chunk in request.stream():
        if len(source) + len(chunk) > MAX_DOCX_BYTES:
            raise ContentError("Choose a DOCX file no larger than 2 MB.")
        source.extend(chunk)
    return await run_in_threadpool(partial(_manifest, importer, bytes(source), package, version))


def _manifest(importer: DocumentImporter, source: bytes, package: str, version: int) -> Package:
    document = importer.parse(source)
    try:
        return Package(
            schema_version=1,
            package=package,
            version=version,
            title=document.title,
            provenance="Local DOCX transcription; curriculum must verify the scoring reference.",
            artifacts=[
                Question(
                    kind="question",
                    id=f"question-{question.number}",
                    nodes=["unmapped"],
                    prompt_latex=question.prompt,
                    worked_solution_latex=question.answer,
                    validation_record="docx-pending-verification",
                    error_tags=["unclassified"],
                    rubric=[
                        Criterion(
                            id=f"step-{index}",
                            description=row.step,
                            evidence=row.evidence,
                            points=row.points,
                        )
                        for index, row in enumerate(question.scoring, 1)
                    ],
                )
                for question in document.questions
            ],
        )
    except ValidationError as error:
        raise ContentError("DOCX transcription exceeds package schema limits.") from error
