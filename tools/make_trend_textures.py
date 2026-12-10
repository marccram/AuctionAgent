"""Writes the trend arrow textures: AuctionAgent/Media/TrendUp.tga and TrendDown.tga.

32 x 32, uncompressed 32-bit TGA, a white anti-aliased triangle centred in the square
on a transparent background. White so the inline |T tag can tint it to the exact
text colour. Run from the repo root: python tools/make_trend_textures.py
"""
import os
import struct

SIZE = 32
SS = 4                 # supersamples per axis for anti-aliasing
TRI_W, TRI_H = 24, 20  # triangle size in pixels, centred


def inside(x, y, up):
    top = (SIZE - TRI_H) / 2
    bottom = top + TRI_H
    if not (top <= y <= bottom):
        return False
    # distance from the apex row, 0..1
    t = (y - top) / TRI_H if up else (bottom - y) / TRI_H
    half = t * TRI_W / 2
    return abs(x - SIZE / 2) <= half


def image(up):
    rows = []
    for py in range(SIZE):
        row = bytearray()
        for px in range(SIZE):
            hits = 0
            for sy in range(SS):
                for sx in range(SS):
                    if inside(px + (sx + 0.5) / SS, py + (sy + 0.5) / SS, up):
                        hits += 1
            a = round(255 * hits / (SS * SS))
            row += bytes((255, 255, 255, a))   # BGRA
        rows.append(bytes(row))
    return b"".join(rows)


def write_tga(path, pixels):
    # type 2 (uncompressed true colour), 32 bpp, descriptor 0x28 = top-left origin, 8 alpha bits
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 0x28)
    with open(path, "wb") as f:
        f.write(header + pixels)


def main():
    out = os.path.join("AuctionAgent", "Media")
    os.makedirs(out, exist_ok=True)
    write_tga(os.path.join(out, "TrendUp.tga"), image(True))
    write_tga(os.path.join(out, "TrendDown.tga"), image(False))
    print("wrote", out)


if __name__ == "__main__":
    main()
