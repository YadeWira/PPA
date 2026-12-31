#!/bin/sh
# The check every platform runs (CI): the ppa command built as released and
# taken through pas/tests/cli.sh (every sample compressed and extracted, the
# same bytes back), the SHA-256 of every .ppa it made (the format makes the
# same bytes on every platform); and the layer tests built and run on the
# repository's samples (layer 1: every file back byte for byte; layer 2a:
# every zlib stream back bit for bit; layer 2b: zlib's parameters found and
# the predicted choices giving the same bits; layer 3: every image
# unfiltered and filtered again), and the SHA-256 of what they
# found (the parameters of each stream, the CRC-32 of the bytes each holds)
# written to hash.txt: the same on every platform, which the last CI job
# checks.
#
#   FPC=<compiler> PPA_OUT=<dir> sh .github/test.sh
set -eu
FPC=${FPC:-fpc}
OUT=${PPA_OUT:-build/ci}
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) EXE=.exe ;; *) EXE= ;; esac
if command -v sha256sum > /dev/null; then SHA="sha256sum"; else SHA="shasum -a 256"; fi
rm -rf "$OUT"; mkdir -p "$OUT/u" "$OUT/z" "$OUT/cu"

echo "== build"
# the C part (CC: the platform's C compiler). A compiler given by its full
# path (MSYS2's MinGW-w64 gcc on Windows) needs its own folder on PATH for
# its DLLs and its cc1/as.
case ${CC:-} in /*) PATH=$(dirname "$CC"):$PATH; export PATH ;; esac
sh pas/build_c.sh "$OUT/c" || { echo "the C part did not build (CC=${CC:-cc})"; exit 1; }
# the C objects call no library: on Linux, nm must find no undefined symbol
# that another of them does not define (ppamemc.o's memcpy and its kin, for
# ppaldfc.o, ppazopc.o and zlib-ng's; a 64-bit builtin once pulled libgcc's __ctzdi2
# into the 32-bit build)
if [ "$(uname -s)" = Linux ] && command -v nm > /dev/null; then
  nm --defined-only "$OUT"/c/*.o | awk 'NF == 3 { print $3 }' | sort -u > "$OUT/c.defined"
  if nm -u "$OUT"/c/*.o | awk 'NF == 2 { print $2 }' | sort -u | comm -23 - "$OUT/c.defined" | grep .; then
    echo "FAIL: the C objects need a library"; exit 1
  fi
fi
for prog in test_png test_deflate test_zlib test_preflate test_pixels test_arith measure_model measure_fast measure_static test_codec; do
  # shellcheck disable=SC2086
  $FPC -O2 -Fupas -Fipas -Fuvendor/pja/pas -Fivendor/pja/pas -Fo"$OUT/c" -FU"$OUT/u" -o"$OUT/$prog$EXE" pas/tests/$prog.pas > "$OUT/fpc.log" 2>&1 \
    || { cat "$OUT/fpc.log"; exit 1; }
done

# the commit, for ppa --version and ppa report ({$I %PPA_COMMIT%})
PPA_COMMIT=$(git rev-parse --short HEAD 2>/dev/null || true); export PPA_COMMIT
# shellcheck disable=SC2086
$FPC -O3 -dPPA_FAST -dPJA_FAST -Fupas -Fipas -Fuvendor/pja/pas -Fivendor/pja/pas -Fo"$OUT/c" -FU"$OUT/cu" -o"$OUT/ppa$EXE" pas/ppacli.pas > "$OUT/fpc.log" 2>&1 \
  || { cat "$OUT/fpc.log"; exit 1; }
"$OUT/ppa$EXE" --version
# the damaged .ppa variants through the release build (-dPPA_FAST: range
# checks off in the hot units): every one refused, none read or written out
# of bounds (a decoded line filter above 4 once indexed past its table there)
mkdir -p "$OUT/fu"
# shellcheck disable=SC2086
$FPC -O3 -dPPA_FAST -dPJA_FAST -Fupas -Fipas -Fuvendor/pja/pas -Fivendor/pja/pas -Fo"$OUT/c" -FU"$OUT/fu" -o"$OUT/test_format_fast$EXE" pas/tests/test_format.pas > "$OUT/fpc.log" 2>&1 \
  || { cat "$OUT/fpc.log"; exit 1; }

echo "== the command"
sh pas/tests/cli.sh "$OUT/ppa$EXE" "$OUT/cli"
# the samples' .ppa only: README.md, which cli.sh stores too, is text, and
# git gives it CRLF line ends on Windows. Only the hash and the name: the
# tools print other separators on Windows ("hash *name")
( cd "$OUT/cli/in" && for f in *.ppa; do [ "$f" = README.ppa ] || echo "$($SHA "$f" | cut -c1-64) $f"; done ) | tr -d '\r' | sort > "$OUT/ppa.txt"

echo "== a name in UTF-8, in what the command writes to a file"
# --json, list, report and stderr, to a file, carry the name as UTF-8 on
# every system (on Windows the console's code page would turn it into "?":
# ppaconsole)
U="$OUT/u8"; rm -rf "$U"; mkdir -p "$U"
name='señal 動画.png'
cp tests/png/rgb8.png "$U/$name"
"$OUT/ppa$EXE" a -q --json --output-dir="$U" "$U/$name" > "$U/a.json" || { echo "FAIL: a on a UTF-8 name"; exit 1; }
"$OUT/ppa$EXE" list "$U/señal 動画.ppa" > "$U/list.txt" || { echo "FAIL: list on a UTF-8 name"; exit 1; }
"$OUT/ppa$EXE" report "$U/$name" > "$U/report.txt" || { echo "FAIL: report on a UTF-8 name"; exit 1; }
# an error names the file on stderr: the output there is UTF-8 too
if "$OUT/ppa$EXE" a --output-dir="$U" "$U/$name" > /dev/null 2> "$U/err.txt"; then echo "FAIL: a over an existing .ppa without -f"; exit 1; fi
for f in a.json list.txt report.txt err.txt; do
  LC_ALL=C grep -q "$(printf 'se\303\261al \345\213\225\347\224\273')" "$U/$f" \
    || { echo "FAIL: $f does not carry the name in UTF-8"; cat "$U/$f"; exit 1; }
done
"$OUT/ppa$EXE" x -q -f -o "$U/back.png" "$U/señal 動画.ppa" && cmp -s tests/png/rgb8.png "$U/back.png" \
  || { echo "FAIL: the UTF-8 name does not come back"; exit 1; }
echo "a.json, list, report and stderr: the name in UTF-8"

echo "== -f never replaces the input, whatever name the output gives it"
# a hard link; on Windows also a directory junction and the short 8.3 name
# (up to 0.9.3 only the names were compared there, and the input was lost)
S="$OUT/same"; rm -rf "$S"; mkdir -p "$S/real"
L=a_long_enough_name.png
cp tests/png/rgb8.png "$S/real/$L"
ln "$S/real/$L" "$S/hard.png"
OTHER="$S/hard.png"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
  (cd "$S" && MSYS2_ARG_CONV_EXCL='*' cmd /c "mklink /J jun real") > /dev/null || { echo "FAIL: no junction made"; exit 1; }
  OTHER="$OTHER $S/jun/$L"
  # a volume may give no short names: then it is the long one again
  SHORT=$(cygpath -d "$S/real/$L" | sed 's/.*\\//')
  [ "$SHORT" = "$L" ] && echo "no 8.3 names on this volume: not tried" || OTHER="$OTHER $S/real/$SHORT" ;;
esac
for o in $OTHER; do
  if "$OUT/ppa$EXE" a -q -f "$S/real/$L" -o "$o" 2> "$S/err.txt"; then echo "FAIL: $o: the input was replaced"; exit 1; fi
  grep -q 'is the input itself' "$S/err.txt" || { cat "$S/err.txt"; echo "FAIL: $o: another error"; exit 1; }
  cmp -s tests/png/rgb8.png "$S/real/$L" || { echo "FAIL: $o: the input changed"; exit 1; }
  echo "$(basename "$(dirname "$o")")/$(basename "$o"): refused, the input untouched"
done
# another file with the same bytes is not the input
cp "$S/real/$L" "$S/other.png"
"$OUT/ppa$EXE" a -q -f "$S/real/$L" -o "$S/other.png" || { echo "FAIL: a file apart was refused"; exit 1; }

echo "== libppa"
sh pas/lib/build.sh "$OUT/lib" > "$OUT/lib.log" 2>&1 || { cat "$OUT/lib.log"; echo "FAIL: libppa did not build"; exit 1; }
LIBF=$(tail -1 "$OUT/lib.log")
# its C objects call no library either (the DLL has no C runtime)
# (the objects' own symbols aside: ppa7z.o calls ppafilter.o)
# (the 32-bit PIC objects name the GOT, which the linker makes: not a library)
if [ "$(uname -s)" = Linux ] && command -v nm > /dev/null; then
  nm "$OUT"/lib/c/*.o | awk '$2 ~ /^[TDBR]$/ {print $3}' | sort -u > "$OUT/lib/defined.txt"
  nm -u "$OUT"/lib/c/*.o | awk 'NF {print $NF}' | grep -v ':$' | grep -vx '_GLOBAL_OFFSET_TABLE_' | sort -u | comm -23 - "$OUT/lib/defined.txt" > "$OUT/lib/undefined.txt"
  if [ -s "$OUT/lib/undefined.txt" ]; then cat "$OUT/lib/undefined.txt"; echo "FAIL: libppa's C objects need a library"; exit 1; fi
fi
# the test finds the library by its rpath alone (no DYLD_LIBRARY_PATH: on
# macOS the install name a program records is @rpath/ppa.dylib, not the
# path the library was built at)
RP=; case "$(uname -s)" in Linux) RP="-pthread -Wl,-rpath,$(dirname "$LIBF")" ;; Darwin) RP="-Wl,-rpath,$(dirname "$LIBF")" ;; esac
if [ "$(uname -s)" = Darwin ]; then
  ID=$(otool -D "$LIBF" | tail -1)
  [ "$ID" = "@rpath/ppa.dylib" ] || { echo "FAIL: libppa's install name is $ID"; exit 1; }
fi
# shellcheck disable=SC2086
${CC:-cc} -O2 -Ipas/lib pas/lib/test_lib.c -o "$OUT/lib/test_lib$EXE" "$LIBF" $RP
# the command's test settings set here: the library must not take them
# from the host's environment (its streams would change)
PPA_TEST_BAND_BYTES=4096 PPA_TEST_MODEL=slow PPA_NOC=1 "$OUT/lib/test_lib$EXE" tests/png/* README.md > "$OUT/lib/test.txt" \
  || { cat "$OUT/lib/test.txt"; echo "FAIL: libppa's test"; exit 1; }
tail -3 "$OUT/lib/test.txt"
# with little memory left (Linux: RLIMIT_AS and RLIMIT_DATA): an error,
# never the end of the host (PJA's pjareserve, which the library installs;
# a 64-bit Python does not load the 32-bit library, which the test above did)
if [ "$(uname -s)" = Linux ] && python3 -c 'import ctypes, sys; ctypes.CDLL(sys.argv[1])' "$LIBF" 2> /dev/null; then
  PPA_TEST_THREADS=4 python3 pas/tests/check_low_memory.py "$LIBF" tests/png/rgba8.png \
    || { echo "FAIL: libppa with little memory"; exit 1; }
fi
# the same on Windows, whose heap and threads are other ones (0.9.3's could
# write past a block into the host's heap there)
case "$LIBF" in *.dll)
  L="$OUT/lowmem"; rm -rf "$L"; mkdir -p "$L"
  ${CC:-cc} -O1 -static pas/tests/low_memory_win.c -o "$L/low_memory.exe" -lpsapi \
    || { echo "FAIL: low_memory_win.c did not build"; exit 1; }
  cp "$LIBF" "$L/lib.dll"
  LM=
  for t in 1 4; do
    cp tests/png/rgba8.png "$L/rgba$t.png"
    (cd "$L" && ./low_memory.exe lib.dll "rgba$t.png" $t 0 80000 200) & LM="$LM $!"
  done
  for p in $LM; do wait "$p" || { echo "FAIL: libppa with little memory"; exit 1; }; done ;;
esac
# one deflate stream at a time (ppa_deflate_*): the golden vectors at level
# 1 (no zopfli: its search takes seconds a stream), two of zopfli's at the
# default (20 s); their recipes the same on every platform (hash.txt)
PPA_NOC=1 "$OUT/lib/test_lib$EXE" --deflate -1 tests/recipes/*.zlib tests/recipes/*.raw > "$OUT/lib/deflate.txt" \
  || { cat "$OUT/lib/deflate.txt"; echo "FAIL: libppa's deflate test"; exit 1; }
PPA_NOC=1 "$OUT/lib/test_lib$EXE" --deflate tests/recipes/rgba8-zopfli.raw tests/recipes/drawing-zok2-i5.raw > "$OUT/lib/deflate2.txt" \
  || { cat "$OUT/lib/deflate2.txt"; echo "FAIL: libppa's deflate test (zopfli)"; exit 1; }
# streams no inflate takes (tools/preflate/mkbad.py): each refused,
# PPA_E_DATA and where it showed, the same place in the C and in Pascal
for noc in 0 1; do
  PPA_NOC=$noc "$OUT/lib/test_lib$EXE" --deflate -1 tests/recipes/bad/* > "$OUT/lib/deflate_bad$noc.txt" \
    || { cat "$OUT/lib/deflate_bad$noc.txt"; echo "FAIL: libppa's deflate test (damaged streams)"; exit 1; }
  grep -h '^  refused at ' "$OUT/lib/deflate_bad$noc.txt" | sed 's|[^ ]*/||' | LC_ALL=C sort -k6 > "$OUT/lib/refused$noc.txt"
done
cmp -s "$OUT/lib/refused0.txt" "$OUT/lib/refused1.txt" \
  || { diff "$OUT/lib/refused0.txt" "$OUT/lib/refused1.txt"; echo "FAIL: damaged streams: the C and Pascal differ"; exit 1; }
grep -h '^deflate: [0-9]* streams' "$OUT/lib/deflate.txt" "$OUT/lib/deflate2.txt" "$OUT/lib/deflate_bad1.txt"
grep -h '^deflate: recipes' "$OUT/lib/deflate.txt" "$OUT/lib/deflate2.txt" > "$OUT/deflate.txt"
cat "$OUT/lib/refused1.txt" >> "$OUT/deflate.txt"
# each recipe's hash, to find which one differs when the platforms do
grep -h '^  recipe ' "$OUT/lib/deflate.txt" "$OUT/lib/deflate2.txt" | LC_ALL=C sort -k3
# 7-Zip 23 or later (not p7zip, whose IUnknown differs): a copy with the
# plugin in its Codecs folder (the same word size as the library), an
# archive written and extracted. Linux: 7-Zip's package; Windows: the
# 7-Zip installed (64-bit on the runners), and for a 32-bit library the
# 32-bit 7-Zip in SEVEN32 (CI's windows-x86 job unpacks one there: the
# Windows XP heap fault of 0.1.1 showed only in a 32-bit 7-Zip)
case "$LIBF" in
  *.dll) SEVEN="/c/Program Files/7-Zip"; SLIB=7z.dll
    [ -f "$SEVEN/$SLIB" ] || { S=$(command -v 7z 2> /dev/null) && SEVEN=$(dirname "$S"); } || SEVEN= ;;
  *.so) SEVEN=/usr/lib/7zip; SLIB=7z.so ;;
  *) SEVEN=; SLIB= ;;
esac
case "${CC:-} $FPC" in *-m32*|*i386*) SEVEN=${SEVEN32:-} ;; esac
if [ -z "$SEVEN" ] || [ ! -f "$SEVEN/$SLIB" ] || [ ! -f "$SEVEN/7z$EXE" ]; then
  echo "7-Zip: none of the library's word size here, not tried"
else
  Z="$OUT/7z"; rm -rf "$Z"; mkdir -p "$Z/Codecs" "$OUT/7in" "$OUT/7x"
  cp "$SEVEN/7z$EXE" "$SEVEN/$SLIB" "$Z/"
  cp "$LIBF" "$Z/Codecs/"
  cp tests/png/* README.md "$OUT/7in/"
  "$Z/7z$EXE" i | grep -q '37F11 PPA' || { echo "FAIL: 7-Zip does not list PPA (37F11)"; exit 1; }
  (cd "$OUT/7in" && "../7z/7z$EXE" a -bso0 -bsp0 -m0=PPA -m1=LZMA2 ../a.7z .)
  "$Z/7z$EXE" x -bso0 -bsp0 -o"$OUT/7x" "$OUT/a.7z"
  for f in "$OUT"/7in/*; do
    cmp -s "$f" "$OUT/7x/$(basename "$f")" || { echo "FAIL: 7-Zip: $(basename "$f") does not come back"; exit 1; }
  done
  # the level: -mx9 (PPA's 5, the slow model for every image) and -mx1
  # (PPA's 1) come back; with Copy after PPA, -mx9 differs from -mx5
  for x in 1 5 9; do
    rm -rf "$OUT/7x$x"; mkdir -p "$OUT/7x$x"
    (cd "$OUT/7in" && "../7z/7z$EXE" a -bso0 -bsp0 -mx$x -m0=PPA -m1=Copy ../l$x.7z .)
    "$Z/7z$EXE" x -bso0 -bsp0 -o"$OUT/7x$x" "$OUT/l$x.7z"
    for f in "$OUT"/7in/*; do
      cmp -s "$f" "$OUT/7x$x/$(basename "$f")" || { echo "FAIL: 7-Zip -mx$x: $(basename "$f") does not come back"; exit 1; }
    done
  done
  ! cmp -s "$OUT/l5.7z" "$OUT/l9.7z" || { echo "FAIL: 7-Zip: -mx9 does not reach PPA"; exit 1; }
  # the level as the second property: 7-Zip gives the properties as an
  # array, read with Windows x64's PROPVARIANT size (24 bytes) or lost
  (cd "$OUT/7in" && "../7z/7z$EXE" a -bso0 -bsp0 -m0=PPA:mt2:x9 -m1=Copy ../l9b.7z .)
  ! cmp -s "$OUT/l5.7z" "$OUT/l9b.7z" || { echo "FAIL: 7-Zip: x9 after mt2 does not reach PPA"; exit 1; }
  echo "7-Zip with the PPA plugin: every sample back, $(wc -c < "$OUT/a.7z" | tr -d ' ') bytes; -mx1, 5 and 9 back"
fi

echo "== layer 1"
"$OUT/test_png$EXE" tests/png 14 | tail -1
echo "== layer 2a"
"$OUT/test_deflate$EXE" tests/png 16 | tail -1
"$OUT/test_deflate$EXE" tests/png 1 -dump "$OUT/z" > "$OUT/streams.txt"
echo "== layer 2, the deflate recipes' golden vectors (C and Pascal)"
"$OUT/test_preflate$EXE" tests/recipes 98 -golden | tail -1
PPA_NOC=1 "$OUT/test_preflate$EXE" tests/recipes 98 -golden | tail -1
echo "== layer 2b"
"$OUT/test_zlib$EXE" tests/png -v > "$OUT/zlib.txt"
tail -1 "$OUT/zlib.txt"
grep -q ', 0 failures' "$OUT/zlib.txt"
echo "== layer 3"
"$OUT/test_pixels$EXE" tests/png 16 | tail -1
echo "== layer 7, damaged .ppa files through the release build"
"$OUT/test_format_fast$EXE" tests/png > "$OUT/damaged.txt" 2>&1 || { cat "$OUT/damaged.txt"; echo "FAIL: the release build on damaged files"; exit 1; }
tail -1 "$OUT/damaged.txt"
grep -q ', 0 failures' "$OUT/damaged.txt" || { cat "$OUT/damaged.txt"; exit 1; }
# codec stream versions 3 to 7 (tests/png3)
"$OUT/test_format_fast$EXE" tests/png3 > "$OUT/damaged3.txt" 2>&1 || { cat "$OUT/damaged3.txt"; echo "FAIL: the release build on damaged files"; exit 1; }
tail -1 "$OUT/damaged3.txt"
grep -q ', 0 failures' "$OUT/damaged3.txt" || { cat "$OUT/damaged3.txt"; exit 1; }
echo "== layer 6, bands (4 KB ones, decoded last first)"
PPA_TEST_BAND_BYTES=4096 PPA_TEST_BANDS_REVERSE=1 "$OUT/test_codec$EXE" tests/png 14 | sed 's/; [0-9.]* s;/;/' | tee "$OUT/bands.txt"
echo "== layer 2b, the deflate streams rebuilt in segments on 4 threads"
PPA_TEST_PAR_BYTES=512 PPA_TEST_THREADS=4 "$OUT/test_codec$EXE" tests/png 14 | tail -1
echo "== layer 6, codec stream versions 3 to 7 (tests/png3: images other encoders wrote)"
"$OUT/test_codec$EXE" tests/png3 8 -v | sed 's/; [0-9.]* s;/;/' | tee "$OUT/png3.txt" | tail -1
# the .ppa the command writes of them, the same on every platform, and back
rm -rf "$OUT/v3" "$OUT/v3x"; mkdir -p "$OUT/v3" "$OUT/v3x"
"$OUT/ppa$EXE" a -q -o "$OUT/v3/" tests/png3/*.png
"$OUT/ppa$EXE" x -q -o "$OUT/v3x/" "$OUT"/v3/*.ppa
for f in tests/png3/*.png; do
  cmp -s "$f" "$OUT/v3x/$(basename "$f")" || { echo "FAIL: $(basename "$f") does not come back"; exit 1; }
done
( cd "$OUT/v3" && for f in *.ppa; do echo "$($SHA "$f" | cut -c1-64) $f"; done ) | tr -d '\r' | sort > "$OUT/v3.txt"
echo "== layers 4 and 5"
"$OUT/test_arith$EXE" | tail -1
"$OUT/measure_model$EXE" tests/png | sed 's/, [0-9.]* s,/,/' > "$OUT/model.txt"
cat "$OUT/model.txt"
PPA_NOC=1 "$OUT/measure_model$EXE" tests/png | sed 's/, [0-9.]* s,/,/' > "$OUT/model_pas.txt"
cmp -s "$OUT/model.txt" "$OUT/model_pas.txt" || { echo "FAIL: the C and Pascal pixel loops differ"; cat "$OUT/model_pas.txt"; exit 1; }
PPA_NOSSE41=1 "$OUT/measure_model$EXE" tests/png | sed 's/, [0-9.]* s,/,/' > "$OUT/model_sse2.txt"
cmp -s "$OUT/model.txt" "$OUT/model_sse2.txt" || { echo "FAIL: the SSE2 and SSE4.1 pixel loops differ"; cat "$OUT/model_sse2.txt"; exit 1; }
"$OUT/measure_fast$EXE" tests/png | sed 's/, encode .*, \([0-9]* failures\)/, \1/' > "$OUT/fast.txt"
cat "$OUT/fast.txt"
PPA_NOC=1 "$OUT/measure_fast$EXE" tests/png | sed 's/, encode .*, \([0-9]* failures\)/, \1/' > "$OUT/fast_pas.txt"
cmp -s "$OUT/fast.txt" "$OUT/fast_pas.txt" || { echo "FAIL: the C and Pascal fast models differ"; cat "$OUT/fast_pas.txt"; exit 1; }
"$OUT/measure_static$EXE" tests/png | sed 's/, encode .*, \([0-9]* failures\)/, \1/' > "$OUT/static.txt"
cat "$OUT/static.txt"
PPA_NOC=1 "$OUT/measure_static$EXE" tests/png | sed 's/, encode .*, \([0-9]* failures\)/, \1/' > "$OUT/static_pas.txt"
cmp -s "$OUT/static.txt" "$OUT/static_pas.txt" || { echo "FAIL: the C and Pascal static models differ"; cat "$OUT/static_pas.txt"; exit 1; }

# each part's own hash too, to find which one differs when the job that
# compares the platforms fails
for part in streams zlib model fast static ppa v3 deflate; do echo "$part: $(tr -d '\r' < "$OUT/$part.txt" | $SHA | cut -c1-16)"; done
cat "$OUT/ppa.txt"
cat "$OUT/streams.txt" "$OUT/zlib.txt" "$OUT/model.txt" "$OUT/fast.txt" "$OUT/static.txt" "$OUT/ppa.txt" "$OUT/bands.txt" "$OUT/v3.txt" "$OUT/png3.txt" "$OUT/deflate.txt" | tr -d '\r' | $SHA | cut -d' ' -f1 > hash.txt
echo "hash: $(cat hash.txt)"
