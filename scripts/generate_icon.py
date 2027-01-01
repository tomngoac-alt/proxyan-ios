#!/usr/bin/env python3
"""Generates a crisp 1024x1024 Proxyan iOS AppIcon PNG using macOS CoreGraphics/Pillow fallback."""
import math
import os
import struct
import zlib

OUT_PATH = "ProxyanClient/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

def make_png(width, height, rgba_bytes):
    def chunk(tag, data):
        return (
            struct.pack("!I", len(data))
            + tag
            + data
            + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_bytes[y * stride : (y + 1) * stride])

    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 6))
        + chunk(b"IEND", b"")
    )

def generate():
    size = 1024
    buf = bytearray(size * size * 4)
    cx = cy = size / 2.0

    for y in range(size):
        fy = y / size
        for x in range(size):
            fx = x / size
            t = 0.5 * (fx + fy)
            # Dark navy -> teal gradient matching Proxyan Android icon
            r = int(11 * (1 - t) + 10 * t)
            g = int(19 * (1 - t) + 74 * t)
            b = int(36 * (1 - t) + 82 * t)

            dx = x - cx
            dy = y - cy
            dist = math.hypot(dx, dy)

            # Outer subtle cyan ring
            if 350 <= dist <= 368:
                r, g, b = 36, 165, 225
            # Inner emerald ring
            elif 250 <= dist <= 264:
                r, g, b = 16, 185, 129

            # Stylized 'P' letter in crisp white
            nx = (x - cx) / 260.0
            ny = (y - cy) / 260.0
            in_stem = (-0.42 <= nx <= -0.18) and (-0.52 <= ny <= 0.55)
            in_top = (-0.42 <= nx <= 0.22) and (-0.52 <= ny <= -0.32)
            in_mid = (-0.42 <= nx <= 0.22) and (-0.06 <= ny <= 0.14)
            loop_dist = math.hypot(nx - 0.16, ny + 0.19)
            in_curve = (nx >= 0.16) and (0.14 <= loop_dist <= 0.33)

            if in_stem or in_top or in_mid or in_curve:
                r, g, b = 245, 248, 252

            # Active cyan dot inside the 'P' bowl
            if math.hypot(nx - 0.16, ny + 0.19) <= 0.095:
                r, g, b = 56, 189, 248

            # Bottom-right emerald transfer bar
            if (0.04 <= nx <= 0.44) and (0.34 <= ny <= 0.46):
                r, g, b = 16, 185, 129

            idx = (y * size + x) * 4
            buf[idx] = r
            buf[idx + 1] = g
            buf[idx + 2] = b
            buf[idx + 3] = 255

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "wb") as f:
        f.write(make_png(size, size, buf))
    print(f"Generated {OUT_PATH}")

if __name__ == "__main__":
    generate()
