import struct
import zlib

from duvi_api.application.paper_capture_service import ImageDimensions
from duvi_api.domain.paper_capture import NormalizedBoundingBox, PaperValidationError

_MAX_IMAGE_DIMENSION = 16384
_PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
_PNG_CHANNELS = {0: 1, 2: 3, 4: 2, 6: 4}


def _validate_dimensions(width: int, height: int) -> ImageDimensions:
    if not (1 <= width <= _MAX_IMAGE_DIMENSION and 1 <= height <= _MAX_IMAGE_DIMENSION):
        raise PaperValidationError("Image dimensions are out of allowed bounds")
    return ImageDimensions(width=width, height=height)


def _inspect_png(body: bytes) -> ImageDimensions:
    if len(body) < 24 or not body.startswith(_PNG_SIGNATURE) or body[12:16] != b"IHDR":
        raise PaperValidationError("Invalid PNG image header")
    width, height = struct.unpack(">II", body[16:24])
    return _validate_dimensions(width, height)


def _inspect_jpeg(body: bytes) -> ImageDimensions:
    if len(body) < 4 or not body.startswith(b"\xff\xd8"):
        raise PaperValidationError("Invalid JPEG image header")
    offset = 2
    size = len(body)
    while offset < size:
        while offset < size and body[offset] == 0xFF:
            offset += 1
        if offset >= size:
            break
        marker = body[offset]
        offset += 1
        if marker in {0xD8, 0xD9, 0x01} or 0xD0 <= marker <= 0xD7:
            continue
        if offset + 2 > size:
            break
        segment_len = struct.unpack(">H", body[offset : offset + 2])[0]
        if segment_len < 2 or offset + segment_len > size:
            break
        if marker in {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF}:
            if segment_len < 7:
                break
            height, width = struct.unpack(">HH", body[offset + 3 : offset + 7])
            return _validate_dimensions(width, height)
        offset += segment_len
    raise PaperValidationError("JPEG image is missing frame dimensions")


def _inspect_webp(body: bytes) -> ImageDimensions:
    if len(body) < 30 or body[:4] != b"RIFF" or body[8:12] != b"WEBP":
        raise PaperValidationError("Invalid WebP image header")
    chunk = body[12:16]
    if chunk == b"VP8X":
        width = 1 + int.from_bytes(body[24:27], "little")
        height = 1 + int.from_bytes(body[27:30], "little")
        return _validate_dimensions(width, height)
    if chunk == b"VP8 " and body[23:26] == b"\x9d\x01\x2a":
        raw_w, raw_h = struct.unpack("<HH", body[26:30])
        return _validate_dimensions(raw_w & 0x3FFF, raw_h & 0x3FFF)
    if chunk == b"VP8L" and body[20] == 0x2F:
        bits = struct.unpack("<I", body[21:25])[0]
        width = (bits & 0x3FFF) + 1
        height = ((bits >> 14) & 0x3FFF) + 1
        return _validate_dimensions(width, height)
    raise PaperValidationError("Unsupported or corrupt WebP image header")


class StdlibImageInspector:
    """Validates declared image media types against binary headers without external C libs."""

    def inspect(self, body: bytes, content_type: str) -> ImageDimensions:
        if content_type == "image/png":
            return _inspect_png(body)
        if content_type == "image/jpeg":
            return _inspect_jpeg(body)
        if content_type == "image/webp":
            return _inspect_webp(body)
        raise PaperValidationError(f"Unsupported page content_type '{content_type}'")


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def encode_png(width: int, height: int, color_type: int, rows: list[bytes]) -> bytes:
    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    raw = b"".join(b"\x00" + row for row in rows)
    compressed = zlib.compress(raw)
    return (
        _PNG_SIGNATURE
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", compressed)
        + _png_chunk(b"IEND", b"")
    )


def _decode_png_rows(body: bytes) -> tuple[int, int, int, int, list[bytes]] | None:
    if len(body) < 33 or not body.startswith(_PNG_SIGNATURE):
        return None
    offset = 8
    width = height = bit_depth = color_type = interlace = -1
    idat = bytearray()
    while offset + 8 <= len(body):
        length = struct.unpack(">I", body[offset : offset + 4])[0]
        chunk_type = body[offset + 4 : offset + 8]
        data_start = offset + 8
        data_end = data_start + length
        if data_end + 4 > len(body):
            return None
        data = body[data_start:data_end]
        if chunk_type == b"IHDR" and length == 13:
            width, height, bit_depth, color_type, compression, flt, interlace = struct.unpack(
                ">IIBBBBB", data
            )
            if compression != 0 or flt != 0:
                return None
        elif chunk_type == b"IDAT":
            idat.extend(data)
        elif chunk_type == b"IEND":
            break
        offset = data_end + 4

    channels = _PNG_CHANNELS.get(color_type)
    if channels is None or bit_depth != 8 or interlace != 0 or width < 1 or height < 1:
        return None

    try:
        raw = zlib.decompress(bytes(idat))
    except zlib.error:
        return None

    stride = width * channels
    if len(raw) != height * (1 + stride):
        return None

    rows: list[bytes] = []
    prev = bytes(stride)
    pos = 0
    for _ in range(height):
        filter_type = raw[pos]
        pos += 1
        scan = raw[pos : pos + stride]
        pos += stride
        out = bytearray(stride)
        if filter_type == 0:
            out[:] = scan
        elif filter_type == 1:
            for i in range(stride):
                left = out[i - channels] if i >= channels else 0
                out[i] = (scan[i] + left) & 0xFF
        elif filter_type == 2:
            for i in range(stride):
                out[i] = (scan[i] + prev[i]) & 0xFF
        elif filter_type == 3:
            for i in range(stride):
                left = out[i - channels] if i >= channels else 0
                out[i] = (scan[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif filter_type == 4:
            for i in range(stride):
                left = out[i - channels] if i >= channels else 0
                up = prev[i]
                up_left = prev[i - channels] if i >= channels else 0
                out[i] = (scan[i] + _paeth(left, up, up_left)) & 0xFF
        else:
            return None
        row_bytes = bytes(out)
        rows.append(row_bytes)
        prev = row_bytes
    return width, height, color_type, channels, rows


class PngFigureCropper:
    """Pure-stdlib PNG figure cropper; returns None for formats needing a native decoder."""

    def crop(
        self, image_bytes: bytes, content_type: str, bbox: NormalizedBoundingBox
    ) -> tuple[bytes, str] | None:
        if content_type != "image/png":
            return None
        decoded = _decode_png_rows(image_bytes)
        if decoded is None:
            return None
        width, height, color_type, channels, rows = decoded
        x0 = max(0, min(width - 1, int(bbox.x * width)))
        y0 = max(0, min(height - 1, int(bbox.y * height)))
        x1 = max(x0 + 1, min(width, round((bbox.x + bbox.width) * width)))
        y1 = max(y0 + 1, min(height, round((bbox.y + bbox.height) * height)))
        crop_rows = [row[x0 * channels : x1 * channels] for row in rows[y0:y1]]
        return encode_png(x1 - x0, y1 - y0, color_type, crop_rows), "image/png"
