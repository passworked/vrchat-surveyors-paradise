"""Bake proportional readout textures from the official Fusion Pixel 12 px BDF release."""

import argparse
import json
from pathlib import Path
from zipfile import ZipFile

from PIL import Image

PROJECT = Path(__file__).resolve().parents[2]
DATA = PROJECT / "Assets/SurveyorsParadiseQA/Localization/SurveyorLocales.json"
PRODUCT = PROJECT / "Assets/SurveyorsParadise"
CELL_WIDTH = 8
ROW_HEIGHT = 16
LATIN_TILE_WIDTH = 12
MAX_COLUMNS = 18
MAX_ROWS = 32
LATIN_CHARACTERS = "".join(chr(code) for code in range(32, 127)) + "°Δ–²"
RELEASE_PREFIX = "fusion-pixel-12px-proportional-"


def load_glyphs(release, tag, characters):
    """Read only the requested glyphs and preserve the BDF advances and baseline."""
    pending = {ord(character) for character in characters}
    font = {}
    encoding = -1
    ascent = descent = None
    with release.open(RELEASE_PREFIX + tag + ".bdf") as stream:
        for line in stream:
            if line.startswith(b"FONT_ASCENT "):
                ascent = int(line.split()[1])
            elif line.startswith(b"FONT_DESCENT "):
                descent = int(line.split()[1])
            elif line.startswith(b"ENCODING "):
                encoding = int(line.split()[1])
            elif encoding in pending:
                if line.startswith(b"DWIDTH "):
                    advance = int(line.split()[1])
                elif line.startswith(b"BBX "):
                    width, height, left, bottom = map(int, line.split()[1:])
                elif line.rstrip() == b"BITMAP":
                    rows = b"".join(next(stream).strip() for _ in range(height))
                    mask = (Image.frombytes("1", (width, height), bytes.fromhex(rows.decode("ascii"))).convert("L")
                            if width and height else Image.new("L", (width, height)))
                    top = ascent - bottom - height
                    if not 1 <= advance <= LATIN_TILE_WIDTH or left < 0 or left + width > advance or top < 0 or top + height > ROW_HEIGHT:
                        raise ValueError(f"{tag} U+{encoding:04X} exceeds its proportional glyph advance or line height")
                    font[chr(encoding)] = (advance, left, top, mask)
                    pending.remove(encoding)
                    if not pending:
                        break
    if ascent != 13 or descent != 3 or pending:
        missing = ", ".join(f"U+{code:04X}" for code in sorted(pending))
        raise ValueError(f"{tag} is missing glyphs or is incompatible with the 12 px baseline: {missing}")
    return font


def save_atlas(alpha, path):
    atlas = Image.new("RGBA", alpha.size, (255, 255, 255, 0))
    atlas.putalpha(alpha)
    atlas.save(path, optimize=True)


def bake_latin(release, output):
    font = load_glyphs(release, "latin", LATIN_CHARACTERS)
    alpha = Image.new("L", (16 * LATIN_TILE_WIDTH, 8 * ROW_HEIGHT))
    for index, character in enumerate(LATIN_CHARACTERS):
        _, left, top, glyph = font[character]
        x = (index % 16) * LATIN_TILE_WIDTH
        y = (index // 16) * ROW_HEIGHT
        if glyph.width and glyph.height:
            alpha.paste(glyph, (x + left, y + top))
    save_atlas(alpha, output / "Art/FusionPixel-12px-Proportional-Atlas.png")
    return [font[character][0] for character in LATIN_CHARACTERS]


def bake_labels(release, locale, rows, output):
    tag = locale["tag"]
    font = load_glyphs(release, tag.lower().replace("-", "_"), "".join(locale["labels"]))
    alpha = Image.new("L", (MAX_COLUMNS * CELL_WIDTH, MAX_ROWS * ROW_HEIGHT))
    widths = []
    for row, (layout, label) in enumerate(zip(rows, locale["labels"], strict=True)):
        available = layout["columns"] * CELL_WIDTH
        width = sum(font[character][0] for character in label)
        if width > available:
            raise ValueError(f"{tag} {layout['id']} needs {width} px but has {available} px")
        widths.append(width)
        x = (available - width) // 2 if layout.get("center") else min(1, available - width)
        for character in label:
            advance, left, top, glyph = font[character]
            if glyph.width and glyph.height:
                alpha.paste(glyph, (x + left, row * ROW_HEIGHT + top))
            x += advance
    atlas = Image.new("RGBA", alpha.size, (255, 255, 255, 0))
    atlas.putalpha(alpha)
    # The last texel of the top scanline stores the run's advance in red. Text uses alpha.
    for row, width in enumerate(widths):
        x, y = atlas.width - 1, row * ROW_HEIGHT
        atlas.putpixel((x, y), (width, 255, 255, alpha.getpixel((x, y))))
    atlas.save(output / "Localization" / f"{tag}-Readouts.png", optimize=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release", type=Path, help="The 12px-proportional-bdf release ZIP.")
    parser.add_argument("--output", type=Path, default=PRODUCT, help="Output resource root.")
    args = parser.parse_args()
    data = json.loads(DATA.read_text(encoding="utf-8"))
    rows = data["labelRows"]
    if len(rows) > MAX_ROWS or any(not 1 <= row["columns"] <= MAX_COLUMNS for row in rows):
        raise ValueError("A localized label exceeds the atlas dimensions")
    constants = [f"#define SP_LOCAL_{row['id']} {i}" for i, row in enumerate(rows)]
    for directory in ("Art", "Localization", "Shaders"):
        (args.output / directory).mkdir(parents=True, exist_ok=True)
    with ZipFile(args.release) as release:
        advances = bake_latin(release, args.output)
        for locale in data["locales"]:
            if locale["labels"]:
                bake_labels(release, locale, rows, args.output)
    digit_advance, = set(advances[ord("0") - 32:ord("9") - 31])
    words = [int.from_bytes(bytes(advances[index:index + 4]), "little") for index in range(0, len(advances), 4)]
    header = "\n".join([
        "// Generated by Tools/SurveyorLocalization/bake_labels.py.",
        "#ifndef SURVEYOR_LOCAL_LABEL_ROWS_INCLUDED",
        "#define SURVEYOR_LOCAL_LABEL_ROWS_INCLUDED", "",
        f"#define SP_LOCAL_COLUMNS {MAX_COLUMNS}",
        f"#define SP_LOCAL_ROWS {MAX_ROWS}",
        f"#define SP_BITMAP_WIDTH {CELL_WIDTH}",
        f"#define SP_BITMAP_HEIGHT {ROW_HEIGHT}",
        f"#define SP_LATIN_TILE_WIDTH {LATIN_TILE_WIDTH}",
        f"#define SP_DIGIT_ADVANCE {digit_advance}", "",
        *constants, "",
        f"static const uint SP_GLYPH_ADVANCES[{len(words)}] =",
        "{", *[f"    0x{word:08x}u," for word in words], "};", "", "#endif", "",
    ])
    (args.output / "Shaders/SurveyorLocalLabelRows.cginc").write_text(header, encoding="utf-8")


if __name__ == "__main__":
    main()
