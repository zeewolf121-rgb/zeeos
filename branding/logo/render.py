#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 ZeeOS contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the ZeeOS logo SVGs and the Plymouth theme images, plus PNG previews. Requires Pillow.

The mark is an original geometric "Z" on a rounded square (no third-party glyphs or fonts).
Run from anywhere: python3 branding/logo/render.py
"""
from pathlib import Path
from PIL import Image, ImageDraw

LOGO = Path(__file__).resolve().parent
PLY = LOGO.parent / "plymouth/zeeos"
ACCENT = "#3D7AE0"
NIGHT = "#1B2A4A"
Z = [(70, 72), (186, 72), (186, 98), (112, 158), (186, 158), (186, 184),
     (70, 184), (70, 158), (144, 98), (70, 98)]
HEADER = ('<?xml version="1.0" encoding="UTF-8"?>\n'
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n')


def svg(tile: str, glyph: str) -> str:
    pts = " ".join(f"{x},{y}" for x, y in Z)
    body = f'  <rect x="16" y="16" width="224" height="224" rx="56" fill="{tile}"/>\n' if tile else ""
    return f'{HEADER}{body}  <polygon points="{pts}" fill="{glyph}"/>\n</svg>\n'


def mark(size: int, tile=ACCENT, glyph="#FFFFFF") -> Image.Image:
    s = 4
    im = Image.new("RGBA", (256 * s, 256 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if tile:
        d.rounded_rectangle((16 * s, 16 * s, 240 * s, 240 * s), 56 * s, fill=tile)
    d.polygon([(x * s, y * s) for x, y in Z], fill=glyph)
    return im.resize((size, size), Image.Resampling.LANCZOS)


def bar(w: int, h: int, color) -> Image.Image:
    s = 4
    im = Image.new("RGBA", (w * s, h * s), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle((0, 0, w * s - 1, h * s - 1), h * s // 2, fill=color)
    return im.resize((w, h), Image.Resampling.LANCZOS)


def main() -> None:
    # SVGs: the full-colour mark (zeeos-logo.svg, also the app icon zeeos.svg) and glyph-only marks.
    (LOGO / "zeeos.svg").write_text(svg(ACCENT, "#FFFFFF"))
    (LOGO / "zeeos-logo.svg").write_text(svg(ACCENT, "#FFFFFF"))
    (LOGO / "zeeos-logo-light.svg").write_text(svg("", "#FFFFFF"))  # glyph for dark backgrounds
    (LOGO / "zeeos-logo-dark.svg").write_text(svg("", NIGHT))       # glyph for light backgrounds
    # Plymouth images.
    mark(256).save(PLY / "logo.png")
    bar(320, 8, (255, 255, 255, 40)).save(PLY / "bar-bg.png")
    bar(320, 8, (0x3D, 0x7A, 0xE0, 255)).save(PLY / "bar-fill.png")
    bar(360, 40, (255, 255, 255, 28)).save(PLY / "entry.png")
    # Previews: a mock-up of what the script theme draws (not a Plymouth capture).
    bg = (16, 26, 48, 255)
    prev = Image.new("RGBA", (1280, 720), bg)
    prev.alpha_composite(mark(256), (512, 168))
    prev.alpha_composite(bar(320, 8, (255, 255, 255, 40)), (480, 520))
    prev.alpha_composite(bar(190, 8, (0x3D, 0x7A, 0xE0, 255)), (480, 520))
    prev.convert("RGB").save(LOGO / "preview-plymouth.png")
    sheet = Image.new("RGBA", (900, 300), (255, 255, 255, 255))
    sheet.paste(Image.new("RGBA", (300, 300), bg), (300, 0))
    sheet.alpha_composite(mark(220), (40, 40))
    sheet.alpha_composite(mark(220, None, "#FFFFFF"), (340, 40))
    sheet.alpha_composite(mark(220, None, NIGHT), (640, 40))
    sheet.convert("RGB").save(LOGO / "preview-logo.png")


if __name__ == "__main__":
    main()
