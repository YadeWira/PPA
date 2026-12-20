# PPA: the zpaq-std plugin, codecs `ppa1`, `ppa2` and `ppa3`

PPA (https://github.com/YadeWira/PPA), commit `@COMMIT@`@TAG@. Only the
sources the plugin is built from, made by `tools/zpaqstd_tarball.sh`; the
same sources vendor PPA's codec into another program (`pas/ppacodec.pas`:
`Compress` and `DecompressEx`, in memory, `Compress` verifying what it
returns), as POA does for a cover picture. MIT
(`LICENSE`); `NOTICE` has the third-party notes (PJA's codec for a JNG's
JPEG, which `ppa2` uses and `ppa1` does not; zlib's choices ported; PJA's
ZPAQL compiler, pinned, and its JPEG decoder in ZPAQL, which `ppa2`'s
carries).

## The codecs

Three codecs, indexes 0 to 2 of `zpaqstd_codecs_v1`, ABI 1:

| index | codec | takes | stream | ZPAQL |
|---|---|---|---|---|
| 0 | `ppa1` | PNG, APNG, MNG (no JNG, no MNG holding one) whose every image is 8-bit gray, gray+alpha, RGB or RGBA (Adam7 too), up to 7 MiB of filtered image a file | PPA's codec stream version 2, every image with the static model; streams PPA cannot rebuild kept as bytes | `PPA1_ZPAQL` (`pas/plugin/ppa1zpaql.inc`), @PCOMP@ bytes, `comp 0 0 $3 $4 0` |
| 1 | `ppa2` | a JNG, or an MNG holding one (from 0.9.0): its JPEGs (JDAT, JDAA) 8-bit, Huffman, sequential or progressive, no DNL, their restarts where the DRI says, at most 256 scans; its other images as `ppa1`'s; a JNG's alpha in IDAT of 8 bits (other depths go as bytes); the same 7 MiB, a JPEG weighing 64 bytes a block | the same stream, each JPEG as PJA's codec stream version 7 of its model 0 with no parts (`pjacodec.Compress`, verified) | `PPA2_ZPAQL` (`pas/plugin/ppa2zpaql.inc`), @PCOMP2@ bytes, `comp 0 0 $3 $4 0`: `ppa1`'s decoder with PJA's `pja78` JPEG decoder inside (`vendor/pja/pas/plugin/zpaql`, PJA commit `19335a9`, `NOARITH = 1`: no arithmetic coder, which a JNG never has), the JPEG decoded into M, where the file's chunks take it from |
| 2 | `ppa3` | what `ppa1` takes, up to 6 MiB a file of filtered image bytes (from 0.9.2; its ZPAQL decodes the fast model slower: a larger file is left to `ppa1`, detect says 0) | the same stream, each image with the static model or PPA's fast one (`ppafast`), whichever codes `ChooseModel`'s sample smaller (`ppacodec.MODEL_SMALLER`): drawings and screenshots 20 to 24% smaller than `ppa1`, photographs about 5% | `PPA3_ZPAQL` (`pas/plugin/ppa3zpaql.inc`), @PCOMP3@ bytes, `comp 0 0 $3 $4 0`: `ppa1`'s decoder with the fast model's (`fast.zl`) inside; its H adds 29 lines of (width + 4) * channels words for an image of the fast model, its M the image's pixels |

- `query(ZS_QUERY_ZPAQL_ARGS)` gives `$3 | $4 << 8` (log2 of H in words and of
  M in bytes) exactly as the decoder needs them for that stream; one word of
  H or one byte of M less and the decoder stops with `error()`.
  `query(ZS_QUERY_SEGMENTS)` = 1 (several files a block),
  `query(ZS_QUERY_WEIGHT)` = a file's filtered image bytes plus 8 KiB an
  image (from the headers: the same on every platform, whatever the
  threads), `query(ZS_QUERY_GROUP_WEIGHT)` = 7 MiB: a group of ppa1's
  files kept to that weight decodes, without the plugin, in about the time
  of its largest file.
- Detection by the bytes only, and only what the ZPAQL decodes. The ZPAQL
  is handed out as `ZS_DATA_ZPAQL_ARGS` only.
- `+rcmd` (zpaq-std 2.9.0): the card carries
  `fallback_ma=bzip3:9,flzma2:10,zstd:19,lzma:9,deflate:12` and
  `fallback_m=4,1,2,3,5`, measured on 50 PNG, MNG and JNG files ppa1 does
  not take (37.2 MB): bzip3:9 85.9% in 6.5 s; -m5 84.9% but in 147 s, so
  last.
- `ppa1` is frozen once published: its stream, what it takes and its ZPAQL
  byte for byte. A change to any is a new codec name; `ppa1` stays in the
  plugin to read. So is `ppa2` from 0.9.0, and `ppa3` from 0.9.2.
- Detection: `ppa1` says 2 for a JNG or an MNG holding one, `ppa2` 1 when
  it takes it (2 when not, 0 for anything outside the PNG family); `-sa`
  asks `ppa1` first. Queries and the card as `ppa1`'s; its H adds each
  JPEG's words in PJA's decoder (`pjazpaqlargs.ZpaqlWords7` less PJA's
  static words), its M each JPEG's bytes.
- `ppa3`'s ZPAQL is made by `tools/zpaql/gen_ppadec.py` from `model.zl`
  with `FAST = 1`, `fast.zl` (PPA's fast model, `ppafast.pas` and
  `ppafastc.c`, the same arithmetic), `deflate.zl` and `ppadec.zl`.
- `ppa2`'s ZPAQL is made by `tools/zpaql/gen_ppadec.py` from PPA's sources
  (`model.zl` with `JNG = 1`, `deflate.zl`, `jngdec.zl`, `ppadec.zl`) and
  PJA's (`pjadec.zl`, `consts.zl`, `model.zl`, `model7.zl`, `huff.zl`,
  `consts7.zl`), PJA's names prefixed (`pj_`, `PJ_`: zpaqlc has one
  namespace) but for H's allocator, which they share.
- The ZPAQL is compiled from `pas/plugin/zpaql/*.zl` by PJA's zpaqlc
  (pinned copy in PPA's `tools/zpaql`, PJA commit `114c395`, opt=3); the
  `.inc` is committed and PPA's tests check it is current.
- The plugin links PPA's C part (`pas/build_c.sh`, with PJA's from
  `vendor/pja`, libdeflate's compressor from `vendor/libdeflate`, zlib-ng's deflate from `vendor/zlib-ng` and
  zopfli's deflate from `vendor/zopfli`, which ppa1 never calls: it writes
  codec stream version 2). No library and no C
  runtime: the Windows DLL imports only
  kernel32, oleaut32 and user32. On Windows it takes its memory from the
  process heap (`pas/ppaheap.pas`, PJA's `pjaheap`, with 16 bytes to spare
  after each block).

## Building

FreePascal 3.2.2 and a C compiler for the same target. From this directory:

```sh
bash pas/plugin/build.sh out      # out/ppa.so; out/ppa.dll (x86_64-w64-mingw32-gcc,
                                  # fpc -Twin64); out/ppa32.dll with FPCW32 (an
                                  # i386-win32 fpc) and i686-w64-mingw32-gcc
```

zpaq-std loads `codecs/ppa.so` (`codecs\ppa.dll`) next to its binary.

## Checked (PPA's commit above)

- PPA's `pas/run_tests.sh`: the decoder current (`gen_ppadec.py --check`),
  zpaqlc's own tests, 1041 checks of the detection and the query, 148
  segments decoded with exactly the queried memory (and one less: error()),
  the library through ctypes as zpaq-std loads it.
- zpaq-std 2.7.2 with the plugin (`-sae:ppa:ppa1+1` and `-sat`), zpaq-std
  without it and zpaq 7.15 (64 and 32 bits): every file of PPA's three
  test sets and two mixed folders back byte for byte. Measured on
  11/11/2026 (4 threads), the archive against the input:

| set | -m1 | -sa -m1 | -m5 | -sa -m5 |
|---|---|---|---|---|
| 20 photos as PNG, 40.3 MB | 100.06% | 65.62% | 96.31% | 65.35% |
| 75 generated PNG, 15.7 MB | 72.64% | 59.42% | 69.53% | 59.14% |
| 70 files of the PNG family, 32.9 MB | 85.82% | 85.44% | 83.26% | 83.30% |
| 693 mixed files (95 PNG), 90.5 MB | 72.42% | 54.78% | 66.76% | 51.05% |
| 872 mixed files (46 PNG), 80.1 MB | 62.99% | 62.97% | 55.40% | 55.53% |

  Where the 7 MiB cap leaves the large PNGs out, ppa1 takes only small
  files, whose 19 KB decoder does not pay: +0.04 and +0.13 points.

## SHA-256 of the files

`SHA256SUMS` beside this file.
