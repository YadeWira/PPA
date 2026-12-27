# Test samples

Every file here is synthetic: a fractal plasma from ImageMagick 7.1.1 with a
fixed seed, or chunks rewritten from one by `tests/mkpng.py`, which makes
them all again, the same bytes (`python3 tests/mkpng.py tests/png`). None
comes from a photo or from another project. They are small on purpose: the
suites flip every bit of them.

## `png/`

| file | what it has |
|---|---|
| `rgb8.png`, `rgba8.png`, `gray8.png`, `gray1.png`, `palette.png`, `rgb16.png` | the colour types and depths as libpng writes them: RGB 8, RGBA 8, gray 8, gray 1 bit, a 16-colour palette, RGB 16 (`-depth 8` where it says 8: ImageMagick would keep its own 16) |
| `interlaced.png` | RGB 8, Adam7 |
| `idat_split.png` | `rgb8.png`'s stream cut into IDATs of 100 bytes, with an empty IDAT in the middle |
| `bad_crc_trailer.png` | a tEXt with a wrong CRC, and bytes after IEND |
| `cut_short.png` | `rgb8.png` cut at two thirds, in the middle of its IDAT |
| `apng3.png` | an APNG of 3 frames: IDAT for the first, the other two in two fdAT each |
| `color.jng`, `alpha.jng` | JNG as ImageMagick writes it: colour only (JDAT), and with an alpha channel (IDAT) |
| `anim.mng` | an MNG of 3 frames as ImageMagick writes it, each an embedded PNG |

## `pal/`

Palettes of more than 16 colours, which codec stream version 9 keeps as
their colours' differences, made from formulas by `tests/mkpal.py` (the
same bytes each time: `python3 tests/mkpal.py tests/pal`):
`gray_ramp256.png` (a gray ramp of 256 entries) and `colours40_trns.png`
(40 colours along two ramps and a few apart, 5 of them transparent, and a
tEXt).

## `ppa1/`

`.ppa` files written by PPA 0.1.0 (its release binary, `PPA_TEST_KEEP_STREAM=1`,
stream version 1), from the samples above: `rgb8` and `gray8` with the static
model, `rgba8` with the fast one, `palette` with the slow one, `apng3` and
`alpha.jng` as 0.1.0 chose. Every later release must still extract them
(`pas/tests/cli.sh`): a published version stays readable.

## `png3/`

Images other encoders wrote, for the deflate recipes (doc/PREFLATE.md):
zlib with flushes (`rgb16-zlib-flushes`), miniz (`gray8-miniz9`),
libdeflate (`rgb8-libdeflate12`, `interlaced-libdeflate6`), oxipng
(`rgb8-oxipng-o2`), zopfli 1.0.3 (`rgba8-zopfli`), zopfli's Rust port
(`gray8-oxipng-zopfli`), and zlib-ng (`rgb8-zlibng1`: `png/rgb8.png`'s
IDAT recompressed by CPython's `zlib.compress(data, 1)` over zlib-ng
2.3.3's zlib-compat build).

## `ppa2/` to `ppa7/`: the reference files of each codec stream version

`.ppa` files of each codec stream version, each written by the first
release that writes it (its published linux-x86_64 binary;
`PPA_TEST_KEEP_STREAM=1`), made by `tests/mkref.sh`, which checks each
file's stream version and lists it in `pparef.tsv` with the file it holds.
`pas/tests/cli.sh` extracts them on every platform of the CI: the same
bytes as that file, or the release that broke them is not published.

| dir | written by | what it covers |
|---|---|---|
| `ppa2/` | 0.2.0 | zlib's alone: the static, fast and slow models, 1 and 16 bits, interlaced, split IDATs, APNG, MNG, JNG |
| `ppa3/` | 0.3.0 | kind 1 (zlib's flushes), kind 2's miniz, kind 3 (zopfli's stream, before 0.5.0 emulated it) |
| `ppa4/` | 0.4.0 | kind 2's libdeflate (oxipng) |
| `ppa5/` | 0.5.0 | kind 2's zopfli 1.0.3 |
| `ppa6/` | 0.6.0 | kind 2's zopfli, the Rust port |
| `ppa7/` | 0.8.0 | the Adam7 model (8 and 16 bits, gray and colour, with alpha), the slow model's second form (8 and 16 bits), kind 2's zlib-ng |

Every version here is published, and from 0.9.0 the formats are fixed
(`doc/STABILITY.md`): these files never change, and a release that does
not give them back byte for byte is not published.

