"""Generate the SD-resident 16x16 GB2312 font image.

The image contains all 94x94 GB2312 slots in fixed order.  A slot is 32
bytes: two 8-bit rows per glyph row, with the leftmost pixel in bit 0.  The
fixed slot layout lets the RV32 firmware calculate an address without a
large index table.
"""

from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parent
ASSET_DIR = ROOT.parent / "assets"
# Use a non-variable bold Chinese face for the 16x16 1-bit raster.  The
# previous Noto Sans variable face was anti-aliased at this size and then
# thresholded, which dropped thin strokes from several GB2312 glyphs.
FONT_PATH = Path(r"C:\Windows\Fonts\simhei.ttf")
OUTPUT = ASSET_DIR / "CHFONT.BIN"
META = ASSET_DIR / "CHFONT.json"
MAGIC = b"ZJYGBK16"
WIDTH = 16
HEIGHT = 16
GLYPH_BYTES = 32
LEAD_FIRST = 0xA1
TRAIL_FIRST = 0xA1
SLOTS = 94 * 94
HEADER_BYTES = 64


def rasterize(char: str, font: ImageFont.FreeTypeFont) -> bytes:
    image = Image.new("L", (WIDTH, HEIGHT), 0)
    draw = ImageDraw.Draw(image)
    box = draw.textbbox((0, 0), char, font=font)
    glyph_width = box[2] - box[0]
    glyph_height = box[3] - box[1]
    x = (WIDTH - glyph_width) // 2 - box[0]
    y = (HEIGHT - glyph_height) // 2 - box[1]
    draw.text((x, y), char, font=font, fill=255)

    rows = bytearray()
    pixels = image.load()
    for y in range(HEIGHT):
        low = 0
        high = 0
        for x in range(8):
            if pixels[x, y] >= 128:
                low |= 1 << x
        for x in range(8, WIDTH):
            if pixels[x, y] >= 128:
                high |= 1 << (x - 8)
        rows.extend((low, high))
    return bytes(rows)


def main() -> None:
    ASSET_DIR.mkdir(parents=True, exist_ok=True)
    if not FONT_PATH.is_file():
        raise FileNotFoundError(FONT_PATH)
    # SimHei has stable bitmap-friendly metrics at this size.  Keep the
    # threshold explicit so the generated format remains one bit per pixel.
    font = ImageFont.truetype(str(FONT_PATH), 16)
    table = bytearray()
    valid_glyphs = 0
    for lead in range(LEAD_FIRST, LEAD_FIRST + 94):
        for trail in range(TRAIL_FIRST, TRAIL_FIRST + 94):
            pair = bytes((lead, trail))
            char = pair.decode("gb2312", errors="replace")
            if char == "\ufffd":
                table.extend(b"\x00" * GLYPH_BYTES)
            else:
                table.extend(rasterize(char, font))
                valid_glyphs += 1

    total_bytes = HEADER_BYTES + len(table)
    crc = zlib.crc32(table) & 0xFFFFFFFF
    header = struct.pack(
        "<8sBBBBHHHHIIII",
        MAGIC,
        1,
        WIDTH,
        HEIGHT,
        1,
        LEAD_FIRST,
        TRAIL_FIRST,
        SLOTS,
        GLYPH_BYTES,
        HEADER_BYTES,
        total_bytes,
        crc,
        0,
    )
    header += b"\x00" * (HEADER_BYTES - len(header))
    image = header + table
    image += b"\x00" * ((512 - len(image) % 512) % 512)
    OUTPUT.write_bytes(image)
    META.write_text(
        json.dumps(
            {
                "format": "ZJYGBK16",
                "version": 1,
                "font_source": str(FONT_PATH),
                "raster_mode": "16px_grayscale_threshold_128",
                "encoding": "GB2312",
                "width": WIDTH,
                "height": HEIGHT,
                "glyph_bytes": GLYPH_BYTES,
                "header_bytes": HEADER_BYTES,
                "lead_first": LEAD_FIRST,
                "trail_first": TRAIL_FIRST,
                "slot_count": SLOTS,
                "valid_glyphs": valid_glyphs,
                "payload_bytes": len(table),
                "image_bytes": len(image),
                "sector_count": len(image) // 512,
                "payload_crc32": f"{crc:08x}",
                "ddr_load_address": "0x90010000",
                "glyph_data_address": "0x90010040",
            },
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    print(
        f"generated {OUTPUT.name}: {len(image)} bytes, "
        f"{len(image) // 512} sectors, {valid_glyphs}/{SLOTS} decoded glyphs"
    )


if __name__ == "__main__":
    main()
