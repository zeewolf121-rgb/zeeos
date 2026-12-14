#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 ZeeOS contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw branding/sddm/zeeos/preview.png (standard library only).

A layout schematic of Main.qml (dark and light side by side): wallpaper-like gradient, the login card,
logo disc, username/password fields and the accent button. It has no text and is NOT a screenshot of
the greeter; a real greeter screenshot comes from the boot test once the theme is in the image.

  python3 branding/sddm/src/preview.py
"""
import pathlib
import struct
import zlib

OUT = pathlib.Path(__file__).resolve().parent.parent / "zeeos" / "preview.png"
W, H = 640, 360  # one variant; the file is two side by side
ACCENT = (0x3D, 0x7A, 0xE0)


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def rrect(x, y, cx, cy, hw, hh, r):
    """Coverage 0..1 of a rounded rectangle (1px antialiased edge)."""
    qx, qy = abs(x - cx) - (hw - r), abs(y - cy) - (hh - r)
    d = (max(qx, 0) ** 2 + max(qy, 0) ** 2) ** 0.5 + min(max(qx, qy), 0) - r
    return min(max(0.5 - d, 0.0), 1.0)


def variant(dark):
    top, bot = ((0x14, 0x1A, 0x2B), (0x2A, 0x3E, 0x6B)) if dark else ((0xCF, 0xDD, 0xF5), (0x8F, 0xB1, 0xEA))
    card = ((0x17, 0x1A, 0x20), 0.80) if dark else ((0xFF, 0xFF, 0xFF), 0.80)
    field = (0xFF, 0xFF, 0xFF) if dark else (0, 0, 0)
    fa = 0.15 if dark else 0.08
    cx = W / 2
    rows = []
    for yy in range(H):
        row = bytearray([0])
        for xx in range(W):
            c = mix(top, bot, yy / H)
            shapes = [
                (cx, 180, 90, 130, 14, card[0], card[1]),       # card
                (cx, 100, 22, 22, 22, ACCENT, 1.0),             # logo disc
                (cx, 168, 70, 14, 7, field, fa),                # username
                (cx, 200, 70, 14, 7, field, fa),                # password
                (cx, 240, 70, 15, 7, ACCENT, 1.0),              # button
            ]
            for sx, sy, hw, hh, r, col, a in shapes:
                cov = rrect(xx + 0.5, yy + 0.5, sx, sy, hw, hh, r) * a
                c = mix(c, col, cov)
            row += bytes(int(v + 0.5) for v in c)
        rows.append(bytes(row))
    return rows


def png(rows, w, h):
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    raw = b"".join(rows)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    d, l = variant(True), variant(False)
    rows = [a[1:] and b"\x00" + a[1:] + b[1:] for a, b in zip(d, l)]
    OUT.write_bytes(png(rows, W * 2, H))
    print("wrote", OUT)


if __name__ == "__main__":
    main()
