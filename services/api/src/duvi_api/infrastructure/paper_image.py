import math
from collections.abc import Buffer
from dataclasses import dataclass
from io import BytesIO

from PIL import Image, ImageOps, UnidentifiedImageError

from duvi_api.application.paper_capture_service import ImageDimensions
from duvi_api.domain.paper_capture import (
    MAX_PAGE_IMAGE_BYTES,
    NormalizedBoundingBox,
    PaperValidationError,
)

_FORMAT_BY_MEDIA_TYPE: dict[str, str] = {
    "image/png": "PNG",
    "image/jpeg": "JPEG",
    "image/webp": "WEBP",
}
_PNG_DIRECT_MODES = frozenset({"1", "L", "LA", "RGB", "RGBA"})
_JPEG_DIRECT_MODES = frozenset({"L", "RGB"})
_WEBP_DIRECT_MODES = frozenset({"RGB", "RGBA"})


class _OutputLimitExceededError(Exception):
    """Raised when an encoded figure crop exceeds the configured output byte cap."""


class _BoundedBytesIO(BytesIO):
    """In-memory buffer that aborts writes before allocating past max_bytes."""

    def __init__(self, max_bytes: int) -> None:
        super().__init__()
        self._max_bytes = max_bytes

    def write(self, b: Buffer) -> int:
        with memoryview(b) as view:
            if self.tell() + view.nbytes > self._max_bytes:
                raise _OutputLimitExceededError
        return super().write(b)


@dataclass(frozen=True, slots=True)
class ImageProcessingBounds:
    max_input_bytes: int = MAX_PAGE_IMAGE_BYTES
    max_dimension: int = 12_000
    max_pixels: int = 36_000_000
    max_output_bytes: int = 4 * 1024 * 1024
    max_output_dimension: int = 4_096
    max_output_pixels: int = 16_777_216

    def __post_init__(self) -> None:
        for name, value in (
            ("max_input_bytes", self.max_input_bytes),
            ("max_dimension", self.max_dimension),
            ("max_pixels", self.max_pixels),
            ("max_output_bytes", self.max_output_bytes),
            ("max_output_dimension", self.max_output_dimension),
            ("max_output_pixels", self.max_output_pixels),
        ):
            if value < 1:
                raise ValueError(f"{name} must be at least 1")


def _check_input_bounds(width: int, height: int, bounds: ImageProcessingBounds) -> None:
    if width < 1 or height < 1:
        raise PaperValidationError("Image dimensions must be positive")
    if width > bounds.max_dimension or height > bounds.max_dimension:
        raise PaperValidationError(
            f"Image dimensions exceed maximum of {bounds.max_dimension} pixels"
        )
    if width * height > bounds.max_pixels:
        raise PaperValidationError(f"Image pixel count exceeds maximum of {bounds.max_pixels}")


def _reject_animated(image: Image.Image) -> None:
    is_animated = bool(getattr(image, "is_animated", False))
    n_frames = int(getattr(image, "n_frames", 1))
    if is_animated or n_frames != 1:
        raise PaperValidationError("Animated or multi-frame page images are not supported")


def _fit_output_size(width: int, height: int, bounds: ImageProcessingBounds) -> tuple[int, int]:
    scale = 1.0
    if width > bounds.max_output_dimension or height > bounds.max_output_dimension:
        scale = min(
            scale,
            bounds.max_output_dimension / width,
            bounds.max_output_dimension / height,
        )
    out_w = max(1, min(bounds.max_output_dimension, int(width * scale)))
    out_h = max(1, min(bounds.max_output_dimension, int(height * scale)))
    if out_w * out_h > bounds.max_output_pixels:
        pixel_scale = math.sqrt(bounds.max_output_pixels / (width * height))
        scale = min(scale, pixel_scale)
        out_w = max(1, min(bounds.max_output_dimension, int(width * scale)))
        out_h = max(1, min(bounds.max_output_dimension, int(height * scale)))
        if out_w * out_h > bounds.max_output_pixels:
            if out_w >= out_h:
                out_w = max(1, bounds.max_output_pixels // out_h)
            else:
                out_h = max(1, bounds.max_output_pixels // out_w)
    return out_w, out_h


def _normalize_mode_for_format(image: Image.Image, target_format: str) -> Image.Image:
    if target_format == "JPEG":
        return image if image.mode in _JPEG_DIRECT_MODES else image.convert("RGB")
    has_alpha = "A" in image.mode or "transparency" in image.info
    if target_format == "PNG":
        if image.mode in _PNG_DIRECT_MODES:
            return image
        return image.convert("RGBA" if has_alpha else "RGB")
    if target_format == "WEBP":
        if image.mode in _WEBP_DIRECT_MODES:
            return image
        return image.convert("RGBA" if has_alpha else "RGB")
    return image.convert("RGB")


def _encode_bounded(image: Image.Image, target_format: str, max_output_bytes: int) -> bytes | None:
    buffer = _BoundedBytesIO(max_output_bytes)
    save_kwargs: dict[str, object]
    if target_format == "PNG":
        save_kwargs = {"optimize": True}
    elif target_format == "JPEG":
        save_kwargs = {"quality": 85, "optimize": True}
    else:
        save_kwargs = {"quality": 85, "method": 4}
    try:
        # Omit EXIF/XMP metadata on cropped outputs so figures stay upright and private.
        image.save(buffer, format=target_format, **save_kwargs)
    except (_OutputLimitExceededError, OSError, ValueError):
        return None
    encoded = buffer.getvalue()
    if not encoded or len(encoded) > max_output_bytes:
        return None
    return encoded


class PillowImageAdapter:
    """Bounded Pillow adapter for verified page inspection and oriented figure cropping."""

    def __init__(self, bounds: ImageProcessingBounds | None = None) -> None:
        self._bounds = bounds or ImageProcessingBounds()

    @property
    def bounds(self) -> ImageProcessingBounds:
        return self._bounds

    def _decode_verified_oriented(self, body: bytes, content_type: str) -> Image.Image:
        expected_format = _FORMAT_BY_MEDIA_TYPE.get(content_type)
        if expected_format is None:
            raise PaperValidationError(f"Unsupported page content_type '{content_type}'")
        if not body or len(body) > self._bounds.max_input_bytes:
            raise PaperValidationError(
                f"Page image must be between 1 and {self._bounds.max_input_bytes} bytes"
            )

        # Pass 1: inspect header within strict decoder allow-list and verify container framing
        # before decompressing pixels.
        try:
            with Image.open(BytesIO(body), formats=(expected_format,)) as probed:
                if probed.format != expected_format:
                    raise PaperValidationError(
                        f"Image binary format does not match declared '{content_type}'"
                    )
                _check_input_bounds(probed.width, probed.height, self._bounds)
                _reject_animated(probed)
                probed.verify()
        except PaperValidationError:
            raise
        except Image.DecompressionBombError as exc:
            raise PaperValidationError(
                f"Image pixel count exceeds maximum of {self._bounds.max_pixels}"
            ) from exc
        except (UnidentifiedImageError, OSError, SyntaxError, ValueError, EOFError) as exc:
            raise PaperValidationError(
                f"Invalid or corrupt {expected_format} image payload"
            ) from exc

        # Pass 2: fully decode pixel data and apply EXIF orientation in-place so dimensions
        # and figure bounding boxes share the same upright coordinate space.
        image: Image.Image | None = None
        try:
            image = Image.open(BytesIO(body), formats=(expected_format,))
            if image.format != expected_format:
                raise PaperValidationError(
                    f"Image binary format does not match declared '{content_type}'"
                )
            _check_input_bounds(image.width, image.height, self._bounds)
            _reject_animated(image)
            ImageOps.exif_transpose(image, in_place=True)
            _check_input_bounds(image.width, image.height, self._bounds)
            return image
        except PaperValidationError:
            if image is not None:
                image.close()
            raise
        except Image.DecompressionBombError as exc:
            if image is not None:
                image.close()
            raise PaperValidationError(
                f"Image pixel count exceeds maximum of {self._bounds.max_pixels}"
            ) from exc
        except (UnidentifiedImageError, OSError, SyntaxError, ValueError, EOFError) as exc:
            if image is not None:
                image.close()
            raise PaperValidationError(f"Unable to decode {expected_format} image payload") from exc

    def inspect(self, body: bytes, content_type: str) -> ImageDimensions:
        with self._decode_verified_oriented(body, content_type) as image:
            return ImageDimensions(width=image.width, height=image.height)

    def crop(
        self, image_bytes: bytes, content_type: str, bbox: NormalizedBoundingBox
    ) -> tuple[bytes, str] | None:
        target_format = _FORMAT_BY_MEDIA_TYPE.get(content_type)
        if target_format is None:
            return None
        try:
            decoded = self._decode_verified_oriented(image_bytes, content_type)
        except PaperValidationError:
            return None

        with decoded:
            width, height = decoded.size
            x0 = max(0, min(width - 1, int(bbox.x * width)))
            y0 = max(0, min(height - 1, int(bbox.y * height)))
            x1 = max(x0 + 1, min(width, round((bbox.x + bbox.width) * width)))
            y1 = max(y0 + 1, min(height, round((bbox.y + bbox.height) * height)))

            cropped = decoded.crop((x0, y0, x1, y1))
            try:
                converted: Image.Image | None = None
                try:
                    normalized = _normalize_mode_for_format(cropped, target_format)
                    if normalized is not cropped:
                        converted = normalized
                    out_w, out_h = _fit_output_size(
                        normalized.width, normalized.height, self._bounds
                    )
                    if (out_w, out_h) != (normalized.width, normalized.height):
                        normalized.thumbnail((out_w, out_h), resample=Image.Resampling.LANCZOS)
                    encoded = _encode_bounded(
                        normalized, target_format, self._bounds.max_output_bytes
                    )
                    if encoded is None:
                        return None
                    return encoded, content_type
                finally:
                    if converted is not None:
                        converted.close()
            finally:
                cropped.close()
