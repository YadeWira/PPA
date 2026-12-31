# PPA

**packPNG Algorithm**: lossless recompression of the **PNG family** (PNG,
APNG, MNG, JNG), in FreePascal, with the hot loops in C; no libraries. The
successor of [packPNG](https://github.com/YadeWira/packPNG): a new codec
and format of its own (it does not read `.ppg` files), smaller and verified
before anything is written.

| Component | Status |
|---|---|
| CI | [![CI][ciBadge]][ciLink] |
| Latest release | [![Release][relBadge]][relLink] |

```sh
ppa a image.png          # -> image.ppa, about 40% smaller
ppa x image.ppa          # -> image.png, the same file byte for byte
```

The original comes back **byte for byte**, and nothing is written under an
output's name unless it verified: compressing decompresses the result and
compares it with the input before writing, and extracting checks the size
and the BLAKE3 hash stored in the `.ppa`.

The formats are fixed since 0.9.0: every `.ppa` and 7-Zip archive a
published release wrote opens in every later one
([doc/STABILITY.md](doc/STABILITY.md)).

PPA belongs to a family of recompressors that share that rule: the original
comes back byte for byte, and nothing is written unless it verified.

| Sibling | Formats | Successor of |
|---|---|---|
| [PJA](https://github.com/YadeWira/PJA) | JPEG, JPEG-LS and JPEG 2000 | [packJPG](https://github.com/YadeWira/packJPG) |
| [PMPA](https://github.com/YadeWira/PMPA) | MPEG audio (MP1, MP2, MP3) | [packMP3](https://github.com/YadeWira/packMP3), [packMP2](https://github.com/YadeWira/packMP2) |
| [PRA](https://github.com/YadeWira/PRA) | raster images (PNM, BMP, TIFF, PSD, HDR, ...) | [packPNM](https://github.com/packjpg/packPNM) |
| **PPA** | the PNG family (PNG, APNG, MNG, JNG) | [packPNG](https://github.com/YadeWira/packPNG) |
| [PAIA](https://github.com/YadeWira/PAIA) | animated images (GIF, WebP, FLI/FLC, ANI, ...) | (new) |
| [POA](https://github.com/YadeWira/POA) | Ogg (Vorbis, Opus, FLAC, Speex, Theora) | (new) |
| [PDA](https://github.com/YadeWira/PDA) | documents (PDF, Office, OpenDocument, EPUB, CHM, ...) | (new) |
| [PZA](https://github.com/YadeWira/PZA) | deflate streams: zip, gzip, zlib | packZIP |
| [PEA](https://github.com/YadeWira/PEA) | executables (PE, ELF, Mach-O), UPX-packed or not | (new) |
| [PTA](https://github.com/YadeWira/PTA) | GPU block-compressed textures (BC1 to BC5, BC7) | (new) |
| [PM4A](https://github.com/YadeWira/PM4A) | M4A/MP4 audio (ALAC; AAC planned) | (new) |

| Cousin | What it does | Why a cousin |
|---|---|---|
| [PLZO](https://github.com/YadeWira/plzo) | LZO: a compressor (LZO1X) and a recompressor of LZO streams (lzop, kernels and initramfs, squashfs, ...) | a clean-room LZO, byte for byte with LZO 2.10; not a pack* successor |

## What it handles

- **PNG**: every colour type and bit depth (1 to 16 bits, palette, alpha),
  Adam7, any line filters; its pixels coded by one of three models chosen
  image by image, and its deflate stream rebuilt bit for bit: zlib's from
  its parameters (flushes too), miniz's from its flags, libdeflate's and
  oxipng's from their level, zopfli's (zopflipng, advpng -z4, oxipng
  --zopfli) from its iterations (up to 64 KiB at the default level, 256
  KiB at `-4`, any at `-5`), zlib-ng's (Fedora's zlib, python-zlib-ng) from
  its parameters and how the program fed it, and any other encoder's from
  a predictor and a few corrections.
- **APNG**: every frame's stream, the same way.
- **MNG**: the PNG and JNG images it embeds.
- **JNG**: its JPEG through [PJA](https://github.com/YadeWira/PJA)'s codec.
- Apple's **CgBI** PNG (iOS): its raw deflate stream rebuilt as a zlib
  one, its pixels modelled (11 of the corpus's 12).
- Odd files: wrong CRCs, a file cut short, bytes after the end; taken and
  given back as they are, what can be recompressed recompressed.

An image whose pixels and recipe would not take less than its deflate
stream goes through as bytes, as anything else; `ppa info` says why
([details][wHandles]).

## Install

From the [latest release][relLink]: Linux (x86-64, x86, arm64; glibc 2.34
or later) or Windows (x64, and x86 from XP on); a `.ppa` made on one opens
on any other ([installing][wInstall], [platforms][wPlat], [the
manual](doc/CLI.md)). macOS (Apple silicon) is supported in theory only:
releases are not tested there, and its binaries come when GitHub has a
machine for them.

```sh
ppa a *.png --output-dir=packed   # compress many
ppa x packed/*.ppa -o restored/   # and back
ppa list packed/*.ppa             # sizes and hashes
```

## Against other compressors

PPA 0.9.0 (main, 19/12/2026; not yet released) against the byte-exact PNG
recompressors [packPNG](https://github.com/YadeWira/packPNG) 2.0n (preflate
and WebP-lossless) and [precomp](https://github.com/schnaader/precomp-cpp)
0.4.7 (preflate and LZMA), one file at a time; each set's whole output
against its input, every file extracted and compared ([details][wComp]).

| set | files | size | packPNG 2.0n | precomp 0.4.7 | PPA 0.9.5 |
|---|---|---|---|---|---|
| the PNG family of a sample corpus (PNG, APNG, MNG, JNG, CgBI) | 70 | 32.9 MB | 76.99% | 97.81% | **54.55%** |
| photos as PNG (1.3 to 2.9 MP) | 20 | 40.3 MB | 73.92% | 103.62% | **58.76%** |
| generated (zlib levels, filters and strategies, colour types, 16 bits, Adam7, optipng, oxipng) | 75 | 15.7 MB | 75.59% | 95.86% | **53.31%** |

Speed on the 20 photos (two Xeon E5-2697A v4; 8 at once: `ppa -th 8`):

| | packPNG 2.0n | precomp 0.4.7 | PPA 0.9.0 |
|---|---|---|---|
| compress, 1 thread | 79.9 s | **17.7 s** | 49.6 s |
| decompress, 1 thread | **8.2 s** | 11.9 s | 22.4 s |
| compress, 8 at once | 11.6 s | **2.7 s** | 11.5 s |
| decompress, 8 at once | **1.3 s** | 1.9 s | 4.2 s |

PPA is 20 to 29% smaller than packPNG, but slower to decompress: its context models cost as much to
decode as to code. Its five levels against packPNG's modes, the corpus, 8 at once (size, compress /
decompress; the other sets in [CODEC.md](doc/CODEC.md); `-tncp`, TNCP, is packPNG's neural coder
still in prototype, built from its source: the published 2.0n binaries ignore it):

| level | PPA | packPNG 2.0n |
|---|---|---|
| `-1` (`--fast`) / `-fast` | **58.77%**, 10.5 / 6.1 s | 82.46% (12 files not back), 9.8 / 4.4 s |
| `-2` / `-tpcl` | **57.49%**, 10.5 / 6.1 s | 81.70%, 10.1 / 4.3 s |
| `-3` (default) / default | **54.56%**, 26.8 / 11.2 s | 76.99%, 11.3 / 4.5 s |
| `-4` / `-tncp` | **50.80%**, 48.2 / 24.2 s | 79.29%, 15.8 / 12.7 s |
| `-5` (`--max`) / `-preflate-max` | **50.44%**, 53.0 / 28.1 s | 71.07%, 26.8 / 25.5 s |

## Safe by design

PPA's first rule is that the original comes back byte for byte, or nothing
is written. Measured against the other PNG recompressors on the same 20
files (15 to 266 KB, PNG, MNG, JNG and CgBI) with PJA's method, on
07/11/2026 ([how][wSafe]):

| | PPA 0.1.1 | packPNG 2.0l | precomp 0.4.7 |
|---|---|---|---|
| 4,000 single-bit flips in the compressed file: a wrong PNG given back without an error | **0** | 406 | 269 |
| stores a hash of the original | **yes** (BLAKE3) | no | no |
| checks its output before writing it, by default | **yes** | no (`-ver`) | no |
| fuzzed inputs taken that do not come back | **0** of 1,000 | 7 of 899 | 0 of 1,000 |
| disk full: a truncated file under the output's name | **no** (an old file is kept) | no (an old file is kept) | no, but an old file is lost |
| writes through a symbolic link at the output's name | **no** | no | yes |
| killed while writing: a partial file under the output's name | **no** | no | yes |
| written promise that its files keep opening | **yes** ([STABILITY](doc/STABILITY.md)) | within 2.0x | no |

Most of the others' wrong files are in files they keep as they are, where
only a hash could see a flip (PPA's hash did that work in 204 of its
4,000). It is design: a stored hash and size, a decode-and-compare before
writing, a temporary renamed only when complete and on the disk, a clean
refusal of what it does not understand. It does not repair a damaged
`.ppa` (keep backups) or authenticate it (the hash catches accidents).

## Against archivers

One archive per set, 8 threads, every file extracted and compared; size,
then the best time to write / extract (7-Zip + PPA on 17/12/2026, the rest
on 13/11/2026). 7-Zip 25.01 with PPA 0.8.0's plugin, `-m0=PPA -m1=LZMA2`; zpaq-std 2.9.0 `-m5`, with `-sa` (`ppa1`) and without;
[Aqueous](https://github.com/lifthrasiir/aqueous) 0.0.20261101 at its
default level and 7-Zip alone (`-mx=9`) for reference.

| set | 7-Zip + PPA | zpaq-std -sa -m5 | zpaq-std -m5 | Aqueous | 7-Zip |
|---|---|---|---|---|---|
| corpus (70) | **40.75%**, 76.9 / 34.8 s | 83.33%, 63.3 / 61.6 s | 83.26%, 119.2 / 123.4 s | 94.18%, 2.0 / 0.3 s | 84.36%, 3.1 / 0.5 s |
| photos (20) | **58.76%**, 13.9 / 6.7 s | 66.17%, 15.7 / 13.3 s | 96.31%, 170.2 / 168.9 s | 81.42%, 1.2 / 0.4 s | 99.11%, 3.6 / 1.0 s |
| generated (75) | **24.22%**, 18.1 / 7.9 s | 60.43%, 7.4 / 6.8 s | 69.53%, 46.5 / 45.1 s | 52.27%, 0.9 / 0.2 s | 70.69%, 1.1 / 0.2 s |

7-Zip + PPA is the smallest on every set, by far where files repeat an
image: in one solid block LZMA2 finds the repeats PPA alone cannot.
zpaq-std's `-sa` takes 30 points off the photos and makes `-m5` ten times
faster on them, but leaves the corpus as it was (`ppa1`'s 7 MiB cap).
Aqueous is much faster but leaves 1.4 to 2.3 times as much.

## In 7-Zip and zpaq-std

**7-Zip** and [7-Zip-zstd](https://github.com/mcmilk/7-Zip-zstd): put
`libppa`'s `ppa.dll` (or `ppa.so`; in each release, x64 for 64-bit 7-Zip,
x86 for 32-bit) in the `Codecs` folder next to 7-Zip, and

```sh
7z a -m0=PPA -m1=LZMA2 images.7z images/      # 7-Zip-zstd: -m1=zstd
```

(in 7-Zip's window: **Parameters** `0=PPA 1=LZMA2`). PPA goes first in the
chain as a filter: it recompresses the PNG, MNG and JNG files of the solid
block and passes every other byte on. Extracting needs the plugin too
(7-Zip 23 or later on Linux; [details][wLib]). The same library
is a C API (`ppa.h`) for any program, also for loose deflate streams (a
PDF's, a ZIP's): their bytes and a recipe, and back bit for bit
(`ppa_deflate_*`).

**[zpaq-std](https://github.com/YadeWira/zpaq-std)**: PPA's plugin has three
codecs. `ppa1`: PNG, APNG and MNG whose images take PPA's static model
(8-bit gray, gray and alpha, RGB, RGBA), up to 7 MiB of image a file.
`ppa2` (from 0.9.0): a JNG, or an MNG holding one, its JPEGs through PJA's
model. `ppa3` (from 0.9.2): what `ppa1` takes up to 6 MiB, each image with
the static or the fast model, whichever is smaller: drawings 20 to 24%
smaller than `ppa1`. Each block carries a ZPAQL decoder (19 KB, `ppa2`'s
51 KB, `ppa3`'s 27 KB), so any zpaq extracts it, even without the plugin. With `-m5`, 20 photos come to
66.17% of their size against 96.31% without it ([details][wPlugin]).
zpaq-std ships it in its extra-codecs zip since 2.9.0, as a stable codec
since 2.24.0; 2.25.0 takes `ppa3` before `ppa1` (its PNG set -9.7%):

```sh
zpaq-std a images.zpaq images/ -sa -m5     # -sa:ppa1 for ppa1 alone; -rcmd for what it refuses
```

## Reporting a bug

```sh
ppa report image.png -o report.txt   # what happened, on which machine
```

A plain-text report (PPA's build, the system, the command line, the
file's size, hash and structure; no pixels, metadata contents or folder
names) and a link that opens a [new issue][issues] with it filled in;
`--with-file` puts a copy of the file beside it ([details][wBugs],
[doc/CLI.md](doc/CLI.md#checking-and-reporting)). A bug exits with 3.

## More

The [wiki][wiki]: [benchmarks][wComp], [the library and 7-Zip
plugin][wLib], the [zpaq-std plugin][wPlugin], [building][wBuild], [how it
works][wHow], the [source layout][wLayout], [FreePascal pitfalls][wFpc],
[releases][wRel]. In doc/: [CODEC.md](doc/CODEC.md), [FORMAT.md](doc/FORMAT.md),
[STABILITY.md](doc/STABILITY.md), [LIBRARY.md](doc/LIBRARY.md).

## Building

FreePascal 3.2.2, a C compiler (gcc or clang) and, for the tests, python3:

```sh
sh pas/build_c.sh build/c                          # the C part
fpc -O3 -dPPA_FAST -dPJA_FAST -Fupas -Fipas -Fuvendor/pja/pas -Fivendor/pja/pas \
    -Fobuild/c -FUbuild -obuild/ppa pas/ppacli.pas  # the command
pas/lib/build.sh build/lib                         # libppa
pas/run_tests.sh                                   # every test
```

## License

MIT, see `LICENSE`. A JNG's JPEG goes through PJA's codec, and zlib's
choices are ported from zlib; see `NOTICE` for those and other credits.

[ciBadge]: https://github.com/YadeWira/PPA/actions/workflows/ci.yml/badge.svg "Continuous Integration"
[ciLink]: https://github.com/YadeWira/PPA/actions/workflows/ci.yml
[relBadge]: https://img.shields.io/github/v/release/YadeWira/PPA "Latest release"
[relLink]: https://github.com/YadeWira/PPA/releases/latest
[issues]: https://github.com/YadeWira/PPA/issues
[wiki]: https://github.com/YadeWira/PPA/wiki
[wComp]: https://github.com/YadeWira/PPA/wiki/Benchmarks
[wSafe]: https://github.com/YadeWira/PPA/wiki/Safety-and-robustness
[wHandles]: https://github.com/YadeWira/PPA/wiki/What-PPA-handles
[wInstall]: https://github.com/YadeWira/PPA/wiki/Installing
[wPlat]: https://github.com/YadeWira/PPA/wiki/Platforms
[wLib]: https://github.com/YadeWira/PPA/wiki/Library-and-7-Zip
[wPlugin]: https://github.com/YadeWira/PPA/wiki/The-zpaq-std-plugin
[wBuild]: https://github.com/YadeWira/PPA/wiki/Building
[wHow]: https://github.com/YadeWira/PPA/wiki/How-it-works
[wLayout]: https://github.com/YadeWira/PPA/wiki/Source-layout
[wFpc]: https://github.com/YadeWira/PPA/wiki/FreePascal-pitfalls
[wRel]: https://github.com/YadeWira/PPA/wiki/Releases
[wBugs]: https://github.com/YadeWira/PPA/wiki/Reporting-bugs
