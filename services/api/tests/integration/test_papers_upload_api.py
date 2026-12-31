import asyncio
from collections.abc import Generator, Iterator
from contextlib import contextmanager
from datetime import UTC, date, datetime, timedelta
from io import BytesIO
from pathlib import Path
from typing import cast

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import ExifTags, Image
from starlette.types import Message, Scope

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.model_adapter import ModelCallBounds
from duvi_api.domain.paper_capture import MAX_PAGE_IMAGE_BYTES
from duvi_api.domain.student_identity import IdentityRole, Principal
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.papers_schemas import PaperDto, SignedAssetDto

CAPTURED_AT = "2026-12-13T09:15:00Z"


class _TokenVerifier:
    def __init__(self) -> None:
        self._principals: dict[str, Principal] = {}

    def register(
        self, token: str, subject: str, role: IdentityRole, birthdate: date | None = None
    ) -> dict[str, str]:
        self._principals[token] = Principal(subject, frozenset({role}), birthdate)
        return {"Authorization": f"Bearer {token}"}

    def verify(self, token: str) -> Principal | None:
        return self._principals.get(token)


@contextmanager
def _open_client(app: FastAPI) -> Generator[httpx.Client]:
    with TestClient(app) as client:
        yield client


def _oriented_phone_bytes(fmt: str, *, orientation: int) -> bytes:
    """Create a portrait 40x60 visual photo stored rotated with an EXIF orientation tag."""
    visual = Image.new("RGB", (40, 60), (20, 40, 220))
    for y in range(30):
        for x in range(20):
            visual.putpixel((x, y), (220, 20, 20))
    raw = visual.transpose(Image.Transpose.ROTATE_90)
    exif = Image.Exif()
    exif[ExifTags.Base.Orientation] = orientation
    buf = BytesIO()
    raw.save(buf, format=fmt, exif=exif.tobytes())
    return buf.getvalue()


def _create_student_and_paper(client: httpx.Client, student_headers: dict[str, str]) -> str:
    assert (
        client.put(
            "/v1/identity/me", headers=student_headers, json={"display_name": "Lin"}
        ).status_code
        == 200
    )
    assert (
        client.put(
            "/v1/identity/me/consent",
            headers=student_headers,
            json={"version": "1", "decision": "granted"},
        ).status_code
        == 200
    )
    return cast(
        "str",
        client.post(
            "/v1/papers",
            headers=student_headers,
            json={
                "source": "homework",
                "marking_status": "marked",
                "device": "iPhone 16 / iOS 18",
                "captured_at": CAPTURED_AT,
            },
        ).json()["paper_id"],
    )


def _send_asgi_put(
    app: FastAPI,
    *,
    path: str,
    headers: list[tuple[bytes, bytes]],
    messages: list[Message],
) -> tuple[int, int]:
    """Invoke the ASGI app directly to observe exact receive() calls before buffering."""
    receive_calls = 0
    response_status = 0

    async def receive() -> Message:
        nonlocal receive_calls
        idx = receive_calls
        receive_calls += 1
        if idx < len(messages):
            return messages[idx]
        return {"type": "http.request", "body": b"", "more_body": False}

    async def send(message: Message) -> None:
        nonlocal response_status
        if message["type"] == "http.response.start":
            response_status = int(message["status"])

    scope: Scope = {
        "type": "http",
        "asgi": {"version": "3.0"},
        "http_version": "1.1",
        "method": "PUT",
        "scheme": "http",
        "path": path,
        "raw_path": path.encode("ascii"),
        "query_string": b"",
        "headers": headers,
        "client": ("127.0.0.1", 12345),
        "server": ("testserver", 80),
    }
    asyncio.run(app(scope, receive, send))
    return response_status, receive_calls


def test_upload_route_bounds_streaming_before_buffering(tmp_path: Path) -> None:
    verifier = _TokenVerifier()
    adult_birth = datetime.now(UTC).date() - timedelta(days=365 * 16)
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
        model_gateway=ModelGateway(provider=FakeModelProvider()),
    )
    with _open_client(app) as client:
        paper_id = _create_student_and_paper(client, student)

    base_headers = [
        (b"authorization", b"Bearer tok-a"),
        (b"content-type", b"image/jpeg"),
    ]
    upload_path = f"/v1/papers/{paper_id}/pages/1"

    # Declared Content-Length > max fails with 413 with 0 receive() calls.
    status, calls = _send_asgi_put(
        app,
        path=upload_path,
        headers=[*base_headers, (b"content-length", str(MAX_PAGE_IMAGE_BYTES + 1).encode("ascii"))],
        messages=[{"type": "http.request", "body": b"should-not-read", "more_body": False}],
    )
    assert (status, calls) == (413, 0)

    # Malformed or conflicting Content-Length fails with 400 with 0 receive() calls.
    for bad_headers in (
        [(b"content-length", b"not-a-number")],
        [(b"content-length", b"-10")],
        [(b"content-length", b"10"), (b"content-length", b"20")],
    ):
        status, calls = _send_asgi_put(
            app,
            path=upload_path,
            headers=[*base_headers, *bad_headers],
            messages=[{"type": "http.request", "body": b"data", "more_body": False}],
        )
        assert (status, calls) == (400, 0)

    # Declared empty upload fails with 422 with 0 receive() calls.
    status, calls = _send_asgi_put(
        app,
        path=upload_path,
        headers=[*base_headers, (b"content-length", b"0")],
        messages=[{"type": "http.request", "body": b"", "more_body": False}],
    )
    assert (status, calls) == (422, 0)

    # Chunked upload (12 x 1 MiB) stops immediately at chunk 9 (> 8 MiB) without draining tail.
    one_mib = b"\x00" * (1024 * 1024)
    twelve_chunks: list[Message] = [
        {"type": "http.request", "body": one_mib, "more_body": idx < 11} for idx in range(12)
    ]
    status, calls = _send_asgi_put(
        app,
        path=upload_path,
        headers=[*base_headers, (b"transfer-encoding", b"chunked")],
        messages=twelve_chunks,
    )
    assert (status, calls) == (413, 9)

    # Spoofed small Content-Length still enforces streaming limit and aborts at chunk 9.
    status, calls = _send_asgi_put(
        app,
        path=upload_path,
        headers=[*base_headers, (b"content-length", b"64")],
        messages=twelve_chunks,
    )
    assert (status, calls) == (413, 9)

    # Disconnected upload stream fails cleanly with 400.
    status, _ = _send_asgi_put(
        app,
        path=upload_path,
        headers=[*base_headers, (b"transfer-encoding", b"chunked")],
        messages=[
            {"type": "http.request", "body": b"partial", "more_body": True},
            {"type": "http.disconnect"},
        ],
    )
    assert status == 400


def test_http_phone_jpeg_and_webp_oriented_upload_and_figure_cropping(tmp_path: Path) -> None:
    verifier = _TokenVerifier()
    adult_birth = datetime.now(UTC).date() - timedelta(days=365 * 16)
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)
    recognition_payload: dict[str, object] = {
        "candidates": [
            {
                "question_number": "1",
                "page_number": 1,
                "printed_text": "Phone JPEG geometry item.",
                "formula_latex": r"\triangle ABC",
                "student_handwriting_latex": r"AB = 4",
                "teacher_mark": "correct",
                "confidence": 0.96,
                "formula_confidence": 0.96,
                "handwriting_confidence": 0.95,
                "figures": [
                    {
                        "page_number": 1,
                        "description": "Portrait JPEG geometry figure",
                        "status": "ok",
                        "confidence": 0.95,
                        "bbox": {"x": 0.0, "y": 0.0, "width": 0.5, "height": 0.5},
                    },
                    {
                        "page_number": 2,
                        "description": "Portrait WebP geometry figure",
                        "status": "ok",
                        "confidence": 0.94,
                        "bbox": {"x": 0.0, "y": 0.0, "width": 0.5, "height": 0.5},
                    },
                ],
            }
        ]
    }
    gateway = ModelGateway(
        provider=FakeModelProvider(responses=[recognition_payload]),
        default_bounds=ModelCallBounds(
            max_retries=0, backoff_base_seconds=0.0, backoff_max_seconds=0.0
        ),
    )
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
        model_gateway=gateway,
    )
    with _open_client(app) as client:
        paper_id = _create_student_and_paper(client, student)

        # Truncated JPEG is rejected at upload time.
        jpeg_bytes = _oriented_phone_bytes("JPEG", orientation=6)
        assert (
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "image/jpeg"},
                content=jpeg_bytes[:-20],
            ).status_code
            == 422
        )

        # Upload EXIF-oriented phone JPEG (page 1) and WebP (page 2).
        p1 = PaperDto.model_validate(
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "image/jpeg"},
                content=jpeg_bytes,
            ).json()
        )
        assert (p1.pages[0].width, p1.pages[0].height) == (40, 60)

        webp_bytes = _oriented_phone_bytes("WEBP", orientation=6)
        p2 = PaperDto.model_validate(
            client.put(
                f"/v1/papers/{paper_id}/pages/2",
                headers={**student, "Content-Type": "image/webp"},
                content=webp_bytes,
            ).json()
        )
        assert (p2.pages[1].width, p2.pages[1].height) == (40, 60)

        recognized = PaperDto.model_validate(
            client.post(f"/v1/papers/{paper_id}/recognize", headers=student).json()
        )
        cand = recognized.candidates[0]
        assert cand.review_state == "ready_to_confirm"
        assert [fig.status for fig in cand.figures] == ["ok", "ok"]
        assert len(cand.figure_asset_keys) == 2
        assert cand.figure_asset_keys[0].asset_key.endswith(".jpg")
        assert cand.figure_asset_keys[1].asset_key.endswith(".webp")

        for asset in cand.figure_asset_keys:
            sign_res = client.get(
                f"/v1/papers/{paper_id}/assets/sign",
                headers=student,
                params={"asset_key": asset.asset_key, "version": asset.version},
            )
            assert sign_res.status_code == 200
            signed = SignedAssetDto.model_validate(sign_res.json())
            assert asset.asset_key in signed.read_url

        confirm_res = client.post(f"/v1/papers/{paper_id}/confirm", headers=student, json={})
        assert confirm_res.status_code == 200
        assert confirm_res.json()["status"] == "confirmed"


def test_http_chunked_oversized_upload_returns_413(tmp_path: Path) -> None:
    verifier = _TokenVerifier()
    adult_birth = datetime.now(UTC).date() - timedelta(days=365 * 16)
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
        model_gateway=ModelGateway(provider=FakeModelProvider()),
    )
    with _open_client(app) as client:
        paper_id = _create_student_and_paper(client, student)

        def _chunk_iter() -> Iterator[bytes]:
            for _ in range(12):
                yield b"\x00" * (1024 * 1024)

        res = client.put(
            f"/v1/papers/{paper_id}/pages/1",
            headers={**student, "Content-Type": "image/jpeg"},
            content=_chunk_iter(),
        )
        assert res.status_code == 413
