#!/usr/bin/env python3
"""Render the Kanbug app icon: the sidebar ladybug glyph, white on red."""

from pathlib import Path
import subprocess
import tempfile

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
SYMBOL_RENDERER = ROOT / "scripts" / "render-ladybug-symbol.swift"

SIZE = 1024
SUPERSAMPLE = 4
POINT_SIZE = 420

# Match the flat brand red used by the in-app sidebar and welcome marks.
BRAND_RED = (217, 45, 32, 255)

# A centered macOS-style rounded square, without a shadow or highlight.
ICON_BOX = (82, 82, 942, 942)
ICON_RADIUS = 187


def make_icon() -> Image.Image:
    with tempfile.TemporaryDirectory() as temporary:
        glyph_path = Path(temporary) / "ladybug-glyph.png"
        subprocess.run(
            [
                "swift",
                str(SYMBOL_RENDERER),
                str(glyph_path),
                str(SIZE),
                str(POINT_SIZE),
            ],
            check=True,
        )
        glyph = Image.open(glyph_path).convert("RGBA")

    big_canvas = Image.new("RGBA", (SIZE * SUPERSAMPLE, SIZE * SUPERSAMPLE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(big_canvas)
    draw.rounded_rectangle(
        tuple(value * SUPERSAMPLE for value in ICON_BOX),
        radius=ICON_RADIUS * SUPERSAMPLE,
        fill=BRAND_RED,
    )
    background = big_canvas.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    return Image.alpha_composite(background, glyph)


def main():
    RESOURCES.mkdir(exist_ok=True)
    icon_1024 = make_icon()
    icon_1024.save(RESOURCES / "AppIcon-1024.png")

    iconset = RESOURCES / "AppIcon.iconset"
    iconset.mkdir(exist_ok=True)
    sizes = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for filename, size in sizes:
        icon_1024.resize((size, size), Image.Resampling.LANCZOS).save(iconset / filename)

    subprocess.run(
        ["iconutil", "-c", "icns", str(iconset), "-o", str(RESOURCES / "AppIcon.icns")],
        check=True,
    )
    print("Wrote", RESOURCES / "AppIcon.icns")


if __name__ == "__main__":
    main()
