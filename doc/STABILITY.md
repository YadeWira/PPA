# What does not change

From 0.9.0, every format PPA writes is fixed (Wira's decision of
07/11/2026, as PJA's from its 0.9.0): a `.ppa`, a filter stream or a 7-Zip
archive written by 0.9.0, or by any earlier published release, is read by
every release after it, and none of the formats below changes again.
Before the freeze, in this order: reference files of every codec stream
version (`tests/`), a fuzz of 24 hours, the documents read against the
code, and a round of speed and memory work (Wira's decision of
11/12/2026). A new kind of image or stream comes as a new codec stream
version beside these, which the releases before it refuse cleanly (below),
reading everything else as before. 1.0.0 is the release that brings a
7-Zip method ID of PPA's own, once 7-Zip gives one.

What may always change: speed, the encoder's choices (which model an image
takes, the bands, zlib's parameters it finds first), and the files PPA
takes (more, never fewer). For the same file a later release may write
other bytes, in a format every later release reads. A release that meets a
version it does not know refuses it cleanly: "made by a newer PPA"
(`feFutureVersion`, `feFutureStream`; `PPA_E_VERSION` in the library;
"Unsupported Method" in 7-Zip), never reads it as something else. A
`.ppa` or codec stream version is refused before decoding; a JNG's PJA
stream or a filter record of a later PPA when it is met (what came before
it may have been decoded or written already).

## The `.ppa` file

`doc/FORMAT.md`. Magic `PPA\x01`, format version 1 (written since 0.1.0);
the stored flag; the descriptor with the original's size, BLAKE3-128 and
extension. A version past 1 is a newer PPA's; version 0 is not a `.ppa`.

## The codec stream

`doc/CODEC.md`, "Layer 6". Its first byte is its version:

| version | written by | read by | what changed |
|---|---|---|---|
| 1 | 0.1.0 | every release | the first: the structure, zlib's parameters, the three pixel models (slow, fast, static with 64 contexts), a JNG's JPEG through PJA's stream 7 |
| 2 | 0.1.1 | 0.1.1 and later | the static model's 320 contexts (the channel before's residual in five levels) |
| 3 | 0.3.0 | 0.3.0 and later | each image's deflate recipe in `RecipeBytes`' format 2 (doc/PREFLATE.md): zlib with its flushes (kind 1), miniz by its flags (kind 2) and any deflate stream through a predictor and its corrections (kind 3); a file whose images are all zlib's alone is still written as version 2 (from 0.8.0, when none of them takes the slow or the Adam7 model) |
| 4 | 0.4.0 | 0.4.0 and later | version 3, and kind 2's libdeflate (encoder 2: oxipng's streams, rebuilt by libdeflate's own compressor at their level); written only when an image's recipe is libdeflate's, so 0.3.0 reads every other file 0.4.0 writes |
| 5 | 0.5.0 | 0.5.0 and later | version 4, and kind 2's zopfli (encoder 3: zopflipng's and advpng -z4's streams, rebuilt by zopfli's own deflate with their options; at the default level only for images of up to 64 KiB of bytes); written only when an image's recipe is zopfli's, so 0.4.0 reads every other file |
| 6 | 0.6.0 | 0.6.0 and later | version 5, and zopfli's variant 1, the Rust port (oxipng's `--zopfli`: the zopfli crate 0.8, whose optimal pass differs from 1.0.3's in three places); written only when an image's recipe is that variant, so 0.5.0 reads every other file |
| 7 | 0.8.0 | 0.8.0 and later | version 6, and the Adam7 model (an interlaced image of 8- or 16-bit samples coded on the whole image as far as it is known, `MODE_ADAM`), and the slow model's second form (16-bit samples: contexts on whole samples and an expected byte, with the slow or the Adam7 model; 8 bits or fewer: two expected bytes), and kind 2's zlib-ng (encoder 4: Fedora's zlib, python-zlib-ng and the programs over them, rebuilt by zlib-ng's own deflate with their parameters and the way they fed it: libpng's rows, Python's output blocks); written when an image takes the slow or the Adam7 model or its recipe is zlib-ng's, so 0.6.0 to 0.7.3 read the files of the static and the fast models whose recipes are not zlib-ng's. zlib-ng is version 2.3.3's deflate (`vendor/zlib-ng`), whose output is that of 2.1 without SIMD, 2.2 and 2.3 |
| 8 | 0.9.2 | 0.9.2 and later | version 7, and an interlaced image of 8- or 16-bit samples coded flat (its pixels in raster order, as the same image not interlaced, with any model; its passes' filters in the structure, after a byte that says so: every image stream of a version 8 stream has that byte), and the slow model's 16-bit RGB and RGBA taking blue by green and red; written when an image is so or takes that model, so 0.8.0 to 0.9.1 read every other file |
| 9 | 0.9.4 | 0.9.4 and later | version 8, and a file's only palette (PLTE), when it has more than 16 colours, kept in the structure as its colours' differences (red by the entry before's, green by red, blue by green, each difference by the entry before's: 8-bit palette PNGs 3.8% smaller); written when a file has such a palette and the differences change it, so 0.9.2 and 0.9.3 read every other file |

A recipe format, once a stream PPA wrote holds it, gives the same deflate
stream for every recipe it accepts, forever: `tests/recipes/` holds
recipes and the streams they give (golden vectors), checked on the six
platforms with the C and the Pascal code (doc/PREFLATE.md, "The
versioning rule"). A better predictor is a new kind or format, the old one
kept.

One encoding for each thing (from 0.8.0, Wira's decision of 11/12/2026,
before the freeze): a varint in a longer form than the shortest (the
structure, the recipes, the static model's tables, `PPAF`), bare deflate
with an Adler-32 or header bytes, and a recipe's `endPad` with bits past
the byte boundary are refused. No release ever wrote one, so every file
they wrote still reads.

`tests/ppa1/` holds `.ppa` files 0.1.0 wrote, one for each model, an APNG
and a JNG, and `tests/ppa2/` to `tests/ppa7/` those of each later codec
stream version, each written by the first release that writes it (every
model, recipe kind and encoder: `tests/README.md`, `tests/mkref.sh`);
`pas/tests/cli.sh` extracts them with every build, on the six platforms,
and compares them with the files they hold: a published version stays
readable. Version 0 is never written and is
refused as damage; a version past the reader's own is refused as a newer
PPA's. A JNG's JPEG
carries PJA's codec stream, whose versions PJA keeps (its
`doc/STABILITY.md`); one PPA's vendored PJA does not know is refused the
same way.

## The library and 7-Zip

`doc/LIBRARY.md`. The filter's stream, `PPAF` version 1 (written since
0.1.1): records 00 raw (a LEB128 length, 1 to 256 KiB, and the bytes), 01
file (the file's size, 1 to 256 MiB, and its bare codec stream's length,
at least 1 and below the size, both LEB128, then the stream), FF end. The
LEB128 is minimal, of up to 10 bytes (a longer form refused). Record tags 02 to
FE are left for later records: a decoder that meets one stops with
`PPA_E_VERSION`, as it does at a `PPAF` version past its own or at a file
record whose codec stream is of a later version.

The C interface in `pas/lib/ppa.h` keeps its functions and their meaning;
new functions may come, and new error codes: a caller treats a code it
does not know as an error.

The recipes of `ppa_deflate_analyze` (since 0.7.0, one deflate stream at a
time): a version byte, max(3, the codec stream version that holds the
recipe: `RecipeVersion`), from 3 to 7, then `RecipeBytes` (format 2,
`PREFLATE.md`) with a tail length of 0 and nothing after. A version byte
that is not exactly that one, or below 3, is `PPA_E_DATA`. They follow
the codec stream's rule: every later release rebuilds them bit for bit,
and a recipe of a version past its own is `PPA_E_VERSION`.

7-Zip method: `PPA`, one stream, today under 7-Zip's experimental ID
`03 7F 11` (beside PJA's `03 7F 01` and `03 7F 02`). 1.0.0 brings an ID of
PPA's own; archives written with the experimental one keep opening in
every release after.

## The zpaq-std codecs

| codec | published | takes | stream | ZPAQL |
|---|---|---|---|---|
| `ppa1` | 0.2.0 | PNG, APNG, MNG whose every image is 8-bit gray, gray+alpha, RGB or RGBA, interlaced or not (no JNG), up to 7 MiB a file of filtered image bytes and a fixed cost per image, within the decoder's memory (H at most 2^26, M at most 2^28: `ppazpaqlargs.pas`) | codec stream version 2, every image with the static model, the rest as bytes | `pas/plugin/ppa1zpaql.inc`, a ZPAQL PCOMP of 19,264 bytes, `comp 0 0 $3 $4 0` |
| `ppa2` | 0.9.0 | a JNG, or an MNG holding one, whose JPEGs (JDAT, JDAA) are 8-bit Huffman, sequential or progressive, with their restarts where the DRI says, no DNL, at most 256 scans (what PJA's `pja7` takes); its other images as `ppa1` takes them, a JNG's alpha in IDAT of 8 bits with the static model (of other depths as bytes); the same limits, a JPEG weighing 64 a block | codec stream version 2: each JPEG as PJA's codec stream version 7 of its model 0, no parts (mode 2), the images with the static model, the rest as bytes | `pas/plugin/ppa2zpaql.inc`, a ZPAQL PCOMP of 51,009 bytes, `comp 0 0 $3 $4 0`: `ppa1`'s with PJA's `pja78` decoder (PJA commit 19335a9, without its arithmetic coder) inside |
| `ppa3` | 0.9.2 | what `ppa1` takes, up to 6 MiB a file of filtered image bytes and the same cost per image (its ZPAQL decodes the fast model slower; a larger file is left to `ppa1`: detect says 0) | codec stream version 2, each image with the static model or the fast one (`ppafast`), whichever codes its sample smaller; the rest as bytes | `pas/plugin/ppa3zpaql.inc`, a ZPAQL PCOMP of 27,347 bytes, `comp 0 0 $3 $4 0`: `ppa1`'s with the fast model's decoder (`fast.zl`) inside |

`pas/plugin/VENDOR.md` has the rest (queries, `+rcmd`); every release
carries the sources as `ppa-<tag>-zpaqstd.tar.gz`. What `ppa1` takes and
writes may still change in the encoder (which images go as bytes, for
one), never in what its decoder reads; the same for `ppa2` and `ppa3`.
`ppa1` takes no JNG and `ppa2` nothing else; `ppa3` takes what `ppa1`
does, and zpaq-std asks it first (`ppa1` reads the older blocks and takes
the files past `ppa3`'s cap).

PPA's codecs for zpaq-std carry versioned names: each name keeps its
index, its stream, what it takes and its ZPAQL decoder byte for byte from
the release that publishes it, whatever PPA's own formats do later (any
zpaq extracts a block through the decoder it carries). A new stream, or a
smaller or faster decoder for the same one, is a new codec. Names never end
in `z`, `o` or `8`, which zpaq-std's detection reads as other families'.
