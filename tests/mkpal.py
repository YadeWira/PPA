"""The palette samples of tests/pal/: images of more than 16 colours, whose
PLTE stream version 9 keeps as its colours' differences (ppacodec's
PAL_VERSION). Made here from formulas alone (no other program, nothing
random), the same bytes each time:

    python3 tests/mkpal.py tests/pal
"""
import math
import os
import struct
import sys
import zlib

OUT = sys.argv[1] if len(sys.argv) > 1 else 'tests/pal'


def chunk(typ, data):
    return struct.pack('>I', len(data)) + typ + data + struct.pack('>I', zlib.crc32(typ + data) & 0xffffffff)


def png(w, h, palette, pixels, trns=b'', text=b''):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw += bytes(pixels[y * w:(y + 1) * w])
    out = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 3, 0, 0, 0))
    out += chunk(b'PLTE', palette)
    if trns:
        out += chunk(b'tRNS', trns)
    if text:
        out += chunk(b'tEXt', text)
    out += chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
    return out


def wave(x, y, a, b, c):
    return math.sin(x * a + math.cos(y * b) * c) + math.cos(y * a * 0.7 - x * b * 0.3)


def main():
    os.makedirs(OUT, exist_ok=True)
    # a gray ramp of 256 entries, the pixels a smooth field over it
    w, h = 64, 48
    pal = b''.join(bytes((i, i, i)) for i in range(256))
    px = [int((wave(x, y, 0.11, 0.07, 2.0) + 2) * 63.75) & 255 for y in range(h) for x in range(w)]
    open(os.path.join(OUT, 'gray_ramp256.png'), 'wb').write(png(w, h, pal, px))
    # 40 colours along two ramps and a few apart, 5 of them transparent,
    # the pixels bands of them
    pal = b''
    for i in range(40):
        if i < 24:
            pal += bytes((i * 10, 255 - i * 8, 64 + i * 4))
        elif i < 36:
            k = i - 24
            pal += bytes((200, 40 + k * 16, 200 - k * 12))
        else:
            pal += bytes(((i * 97) & 255, (i * 57) & 255, (i * 31) & 255))
    trns = bytes((0, 64, 128, 192, 255))
    w, h = 48, 40
    px = [int((wave(x, y, 0.19, 0.13, 1.5) + 2) * 9.99) % 40 for y in range(h) for x in range(w)]
    open(os.path.join(OUT, 'colours40_trns.png'), 'wb').write(png(w, h, pal, px, trns, b'Comment\x00made by tests/mkpal.py'))


if __name__ == '__main__':
    main()
