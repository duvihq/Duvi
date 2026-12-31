import struct
import zlib
from io import BytesIO

import pytest
from PIL import ExifTags, Image

from duvi_api.domain.paper_capture import NormalizedBoundingBox, PaperValidationError
from duvi_api.infrastructure.paper_image import ImageProcessingBounds, PillowImageAdapter

_ORIENTATION_TAG = ExifTags.Base.Orientation

# Inverse transposes turn an upright visual image into raw sensor pixels that, once the
# matching EXIF orientation tag is applied by a viewer or exif_transpose, look upright again.
_INVERSE_EXIF_TRANSPOSE: dict[int, Image.Transpose] = {
    2: Image.Transpose.FLIP_LEFT_RIGHT,
    3: Image.Transpose.ROTATE_180,
    4: Image.Transpose.FLIP_TOP_BOTTOM,
    5: Image.Transpose.TRANSPOSE,
    6: Image.Transpose.ROTATE_90,
    7: Image.Transpose.TRANSVERSE,
    8: Image.Transpose.ROTATE_270,
}


def _quadrant_image(width: int = 40, height: int = 60) -> Image.Image:
    """Create an upright image with distinct solid colors in each quadrant."""
    img = Image.new("RGB", (width, height), (0, 0, 240))
    half_w, half_h = width // 2, height // 2
    for y in range(height):
        for x in range(width):
            if x < half_w and y < half_h:
                img.putpixel((x, y), (240, 10, 10))  # top-left: red
            elif x >= half_w and y < half_h:
                img.putpixel((x, y), (10, 240, 10))  # top-right: green
            elif x < half_w and y >= half_h:
                img.putpixel((x, y), (10, 10, 240))  # bottom-left: blue
            else:
                img.putpixel((x, y), (240, 240, 10))  # bottom-right: yellow
    return img


def _encode_oriented(image: Image.Image, fmt: str, orientation: int | None = None) -> bytes:
    raw = image
    if orientation is not None and orientation in _INVERSE_EXIF_TRANSPOSE:
        raw = image.transpose(_INVERSE_EXIF_TRANSPOSE[orientation])
    buf = BytesIO()
    if orientation is not None:
        exif = Image.Exif()
        exif[_ORIENTATION_TAG] = orientation
        raw.save(buf, format=fmt, exif=exif.tobytes())
    else:
        raw.save(buf, format=fmt)
    return buf.getvalue()


def _center_rgb(data: bytes, expected_format: str) -> tuple[int, int, int]:
    with Image.open(BytesIO(data), formats=(expected_format,)) as img:
        rgb = img.convert("RGB")
        try:
            pixel = rgb.getpixel((rgb.width // 2, rgb.height // 2))
            assert isinstance(pixel, tuple) and len(pixel) == 3
            return int(pixel[0]), int(pixel[1]), int(pixel[2])
        finally:
            rgb.close()


def _fake_png_header(width: int, height: int) -> bytes:
    def chunk(chunk_type: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(b"\x00" * 16))
        + chunk(b"IEND", b"")
    )


@pytest.mark.parametrize(
    ("media_type", "fmt"),
    [("image/png", "PNG"), ("image/jpeg", "JPEG"), ("image/webp", "WEBP")],
)
@pytest.mark.parametrize("orientation", [None, 1, 2, 3, 4, 5, 6, 7, 8])
def test_inspect_and_crop_preserve_upright_orientation_across_formats(
    media_type: str, fmt: str, orientation: int | None
) -> None:
    adapter = PillowImageAdapter()
    payload = _encode_oriented(_quadrant_image(40, 60), fmt, orientation=orientation)

    dims = adapter.inspect(payload, media_type)
    assert (dims.width, dims.height) == (40, 60)

    # Crop visual top-left (red) and bottom-right (yellow) quadrants to verify orientation
    # including rotations and reflections without symmetry ambiguity.
    top_left = adapter.crop(
        payload, media_type, NormalizedBoundingBox(x=0.0, y=0.0, width=0.5, height=0.5)
    )
    assert top_left is not None
    tl_bytes, tl_media = top_left
    assert tl_media == media_type
    assert (
        adapter.inspect(tl_bytes, tl_media).width,
        adapter.inspect(tl_bytes, tl_media).height,
    ) == (
        20,
        30,
    )
    with Image.open(BytesIO(tl_bytes), formats=(fmt,)) as crop_img:
        assert crop_img.getexif().get(_ORIENTATION_TAG) is None
    r, g, b = _center_rgb(tl_bytes, fmt)
    assert r > 180 and g < 80 and b < 80

    bottom_right = adapter.crop(
        payload, media_type, NormalizedBoundingBox(x=0.5, y=0.5, width=0.5, height=0.5)
    )
    assert bottom_right is not None
    br_r, br_g, br_b = _center_rgb(bottom_right[0], fmt)
    assert br_r > 180 and br_g > 180 and br_b < 80


def test_crops_special_color_modes_cleanly() -> None:
    adapter = PillowImageAdapter()
    bbox = NormalizedBoundingBox(x=0.25, y=0.25, width=0.5, height=0.5)
    cases = [
        ("image/jpeg", "JPEG", "CMYK"),
        ("image/png", "PNG", "P"),
        ("image/png", "PNG", "LA"),
        ("image/png", "PNG", "RGBA"),
        ("image/webp", "WEBP", "RGBA"),
    ]
    for media_type, fmt, mode in cases:
        buf = BytesIO()
        Image.new(mode, (32, 32)).save(buf, format=fmt)
        payload = buf.getvalue()
        dims = adapter.inspect(payload, media_type)
        assert (dims.width, dims.height) == (32, 32)
        cropped = adapter.crop(payload, media_type, bbox)
        assert cropped is not None
        crop_dims = adapter.inspect(cropped[0], cropped[1])
        assert (crop_dims.width, crop_dims.height) == (16, 16)


def test_rejects_undecodable_truncated_spoofed_and_animated_images() -> None:
    adapter = PillowImageAdapter()
    bbox = NormalizedBoundingBox(x=0.1, y=0.1, width=0.5, height=0.5)

    # Header-only fake JPEG (no scan data) must fail verified decodability.
    sof0 = b"\xff\xc0" + struct.pack(">HBHHB", 11, 8, 16, 20, 1) + b"\x01\x11\x00"
    header_only_jpeg = b"\xff\xd8" + sof0 + b"\xff\xd9"
    with pytest.raises(PaperValidationError):
        adapter.inspect(header_only_jpeg, "image/jpeg")
    assert adapter.crop(header_only_jpeg, "image/jpeg", bbox) is None

    # Truncated real PNG, JPEG, and WebP payloads must all fail verification.
    base = _quadrant_image(48, 48)
    for media_type, fmt, trim in (
        ("image/png", "PNG", 16),
        ("image/jpeg", "JPEG", 20),
        ("image/webp", "WEBP", 12),
    ):
        valid = _encode_oriented(base, fmt)
        truncated = valid[:-trim]
        with pytest.raises(PaperValidationError):
            adapter.inspect(truncated, media_type)
        assert adapter.crop(truncated, media_type, bbox) is None

    # MIME spoofing across allowed formats is rejected.
    png_bytes = _encode_oriented(base, "PNG")
    webp_bytes = _encode_oriented(base, "WEBP")
    with pytest.raises(PaperValidationError):
        adapter.inspect(png_bytes, "image/jpeg")
    with pytest.raises(PaperValidationError):
        adapter.inspect(webp_bytes, "image/png")
    with pytest.raises(PaperValidationError, match="Unsupported page content_type"):
        adapter.inspect(png_bytes, "image/gif")

    # Multi-frame animated WebP and APNG are rejected.
    f1 = Image.new("RGB", (16, 16), (200, 0, 0))
    f2 = Image.new("RGB", (16, 16), (0, 200, 0))
    for media_type, fmt in (("image/webp", "WEBP"), ("image/png", "PNG")):
        anim_buf = BytesIO()
        f1.save(anim_buf, format=fmt, save_all=True, append_images=[f2], duration=100)
        with pytest.raises(PaperValidationError, match="Animated"):
            adapter.inspect(anim_buf.getvalue(), media_type)


def test_enforces_explicit_byte_dimension_pixel_and_output_bounds() -> None:
    with pytest.raises(ValueError, match="max_pixels"):
        ImageProcessingBounds(max_pixels=0)

    # Byte bound.
    tiny_byte_adapter = PillowImageAdapter(ImageProcessingBounds(max_input_bytes=32))
    sample_png = _encode_oriented(Image.new("RGB", (16, 16), (50, 100, 150)), "PNG")
    with pytest.raises(PaperValidationError, match="between 1 and 32 bytes"):
        tiny_byte_adapter.inspect(sample_png, "image/png")
    assert (
        tiny_byte_adapter.crop(
            sample_png, "image/png", NormalizedBoundingBox(x=0.0, y=0.0, width=0.5, height=0.5)
        )
        is None
    )

    # Dimension bound rejected from header before pixel decoding.
    dim_adapter = PillowImageAdapter(ImageProcessingBounds(max_dimension=32, max_pixels=10_000))
    wide_png = _encode_oriented(Image.new("RGB", (40, 10), (10, 20, 30)), "PNG")
    with pytest.raises(PaperValidationError, match="dimensions exceed maximum"):
        dim_adapter.inspect(wide_png, "image/png")

    # Pixel bound rejected before decoding, including decompression bomb headers.
    pixel_adapter = PillowImageAdapter(ImageProcessingBounds(max_dimension=100, max_pixels=500))
    dense_png = _encode_oriented(Image.new("RGB", (30, 30), (10, 20, 30)), "PNG")
    with pytest.raises(PaperValidationError, match="pixel count exceeds maximum"):
        pixel_adapter.inspect(dense_png, "image/png")

    default_adapter = PillowImageAdapter()
    bomb_png = _fake_png_header(15_000, 15_000)
    with pytest.raises(PaperValidationError, match="pixel count exceeds maximum"):
        default_adapter.inspect(bomb_png, "image/png")

    # Output dimension and pixel bounds deterministically downscale large crops.
    out_dim_adapter = PillowImageAdapter(
        ImageProcessingBounds(
            max_output_dimension=16,
            max_output_pixels=128,
            max_output_bytes=64 * 1024,
        )
    )
    large_jpeg = _encode_oriented(_quadrant_image(64, 32), "JPEG")
    resized = out_dim_adapter.crop(
        large_jpeg, "image/jpeg", NormalizedBoundingBox(x=0.0, y=0.0, width=1.0, height=1.0)
    )
    assert resized is not None
    resized_dims = default_adapter.inspect(resized[0], resized[1])
    assert resized_dims.width <= 16
    assert resized_dims.height <= 16
    assert resized_dims.width * resized_dims.height <= 128

    # Output byte bound aborts encoding before allocating past max_output_bytes.
    out_byte_adapter = PillowImageAdapter(ImageProcessingBounds(max_output_bytes=20))
    assert (
        out_byte_adapter.crop(
            large_jpeg, "image/jpeg", NormalizedBoundingBox(x=0.0, y=0.0, width=0.5, height=0.5)
        )
        is None
    )
