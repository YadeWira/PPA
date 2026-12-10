#!/usr/bin/env python3
"""The interlaced (Adam7) samples of the Adam7 model's tests: each colour
type of 8- and 16-bit samples, and sizes where passes are empty (1xN, Nx1,
7x5). Synthetic and deterministic: a smooth field, edges, a little noise,
flat areas. Written with zlib level 9 and filter 4 (Paeth) on every line.

    python3 tools/mkadam7.py tests/adam7
"""
import math
import os
import struct
import sys
import zlib

ADAM7 = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)]
CHANNELS = {0: 1, 2: 3, 4: 2, 6: 4}


def lcg(seed):
    s = seed
    while True:
        s = (s * 1103515245 + 12345) & 0x7FFFFFFF
        yield s


def sample(x, y, c, w, h, maxv, rnd):
    """A smooth field, a disc's edge, a bar, a little noise; channel c shifts it."""
    fx, fy = x / max(w, 1), y / max(h, 1)
    v = 0.5 + 0.35 * math.sin(6.0 * fx + 2.0 * c) * math.cos(4.0 * fy - c)
    if (fx - 0.6) ** 2 + (fy - 0.4) ** 2 < 0.05:
        v = 0.9 - 0.2 * c
    if 0.15 < fx < 0.25:
        v = 0.1
    v += ((next(rnd) % 9) - 4) / 400.0
    return max(0, min(maxv, int(round(v * maxv))))


def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else (b if pb <= pc else c)


def chunk(t, d):
    return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)


def write(path, w, h, ct, depth, seed):
    ch = CHANNELS[ct]
    maxv = (1 << depth) - 1
    rnd = lcg(seed)
    px = [[[sample(x, y, c, w, h, maxv, rnd) for c in range(ch)] for x in range(w)] for y in range(h)]
    if ct in (4, 6):
        for y in range(h):
            for x in range(w):
                px[y][x][-1] = maxv if (x + y) % 11 else maxv // 3
    bpp = ch * depth // 8
    raw = bytearray()
    for x0, y0, dx, dy in ADAM7:
        cols = list(range(x0, w, dx))
        rows = list(range(y0, h, dy))
        if not cols or not rows:
            continue
        prev = bytearray(len(cols) * bpp)
        for y in rows:
            line = bytearray()
            for x in cols:
                for v in px[y][x]:
                    line += bytes([v]) if depth == 8 else struct.pack('>H', v)
            out = bytearray([4])
            for i, b in enumerate(line):
                a = line[i - bpp] if i >= bpp else 0
                c = prev[i - bpp] if i >= bpp else 0
                out.append((b - paeth(a, prev[i], c)) & 255)
            raw += out
            prev = line
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, depth, ct, 0, 0, 1))
    png += chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(png)


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    cases = [
        ('rgb8', 96, 72, 2, 8), ('rgba8', 80, 64, 6, 8), ('gray8', 90, 70, 0, 8), ('ga8', 64, 50, 4, 8),
        ('rgb16', 48, 40, 2, 16), ('rgba16', 40, 36, 6, 16), ('gray16', 60, 44, 0, 16), ('ga16', 36, 30, 4, 16),
        ('tiny7x5', 7, 5, 2, 8), ('col1x9', 1, 9, 6, 8), ('row13x1', 13, 1, 0, 16),
    ]
    for i, (name, w, h, ct, depth) in enumerate(cases):
        write(os.path.join(out, name + '.png'), w, h, ct, depth, 19 + i)


main()
