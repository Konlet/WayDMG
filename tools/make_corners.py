"""Generates Media/Corners.tga, the corner atlas used for rounded edges.

The atlas is 256x128 with 16x16 cells. Column c holds radius c + 1 (1..16).
Row 0 is a filled quarter circle (top left corner). Rows 1..4 are ring
corners with a border thickness equal to the row number. Every cell is drawn
as the top left corner; the addon flips it for the other three corners.

Run from the addon folder:  python tools/make_corners.py
"""
import math
import os
import struct

CELL = 16
COLS = 16
ROWS = 8
WIDTH = CELL * COLS
HEIGHT = CELL * ROWS
SAMPLES = 8


def coverage(px, py, radius, thickness):
    """Fraction of a texel covered by the corner shape."""
    hits = 0
    scale = radius / CELL
    for sy in range(SAMPLES):
        for sx in range(SAMPLES):
            x = (px + (sx + 0.5) / SAMPLES) * scale
            y = (py + (sy + 0.5) / SAMPLES) * scale
            d = math.hypot(radius - x, radius - y)
            if d <= radius and (thickness == 0 or d >= radius - thickness):
                hits += 1
    return hits / (SAMPLES * SAMPLES)


def main():
    alpha = [[0] * WIDTH for _ in range(HEIGHT)]
    for col in range(COLS):
        radius = col + 1
        for row in range(5):
            thickness = row if row > 0 else 0
            if thickness > radius:
                thickness = radius
            for py in range(CELL):
                for px in range(CELL):
                    value = coverage(px, py, radius, thickness)
                    alpha[row * CELL + py][col * CELL + px] = round(value * 255)

    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, WIDTH, HEIGHT, 32, 8)
    body = bytearray()
    # Bottom-left origin: write the last image row first.
    for y in range(HEIGHT - 1, -1, -1):
        for x in range(WIDTH):
            body += bytes((255, 255, 255, alpha[y][x]))

    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Media", "Corners.tga")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "wb") as handle:
        handle.write(header)
        handle.write(body)
    print("Wrote", os.path.normpath(out), len(header) + len(body), "bytes")


if __name__ == "__main__":
    main()
