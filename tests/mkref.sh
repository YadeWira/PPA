#!/bin/bash
# The reference .ppa files of each codec stream version (tests/ppa2 to
# tests/ppa7; tests/ppa1 is 0.1.0's, made by hand): each written by the
# first release that writes that version, its published linux-x86_64
# binary (REL=dir holding ppa-<version>-linux-x86_64/ppa), with
# PPA_TEST_KEEP_STREAM=1 (coded even when not smaller) and the model
# PPA_TEST_MODEL names. Each file's stream version is checked (by this
# tree's ppa, PPA=path), and each listed in tests/pparef.tsv
# with the file it holds: pas/tests/cli.sh extracts them all and compares.
#
#   REL=/path/to/releases PPA=/path/to/ppa tests/mkref.sh
set -euo pipefail
T=$(cd "$(dirname "$0")" && pwd)
: "${REL:?REL: the directory of the release binaries}" "${PPA:?PPA: the ppa of this tree}"
# mk VERSION BINARY MODEL NAME SOURCE
mk() {
  local v=$1 bin=$2 model=$3 name=$4 src=$5 d="$T/ppa$1"
  mkdir -p "$d"
  rm -f "$d/$name.ppa"
  if [ "$model" = - ]; then
    PPA_TEST_KEEP_STREAM=1 "$bin" a -q -th 1 -o "$d/$name.ppa" "$T/$src"
  else
    PPA_TEST_KEEP_STREAM=1 PPA_TEST_MODEL=$model "$bin" a -q -th 1 -o "$d/$name.ppa" "$T/$src"
  fi
  local got
  got=$("$PPA" info "$d/$name.ppa" | sed -n 's/^  stream_version: //p')
  [ "$got" = "$v" ] || { echo "FAIL: ppa$v/$name.ppa is stream version $got"; exit 1; }
  printf 'ppa%s/%s.ppa\t%s\n' "$v" "$name" "$src" >> "$T/pparef.tsv"
  echo "ppa$v/$name.ppa: $(stat -c %s "$d/$name.ppa") bytes, from $src, model $model"
}
r() { echo "$REL/ppa-$1-linux-x86_64/ppa"; }
printf 'ppa\tsource\n' > "$T/pparef.tsv"
# version 2 (0.2.0): zlib's alone, each model, and the containers
mk 2 "$(r 0.2.0)" static rgb8 png/rgb8.png
mk 2 "$(r 0.2.0)" fast rgba8 png/rgba8.png
mk 2 "$(r 0.2.0)" slow palette png/palette.png
mk 2 "$(r 0.2.0)" slow gray1 png/gray1.png
mk 2 "$(r 0.2.0)" fast rgb16 png/rgb16.png
mk 2 "$(r 0.2.0)" - interlaced png/interlaced.png
mk 2 "$(r 0.2.0)" - idat_split png/idat_split.png
mk 2 "$(r 0.2.0)" - apng3 png/apng3.png
mk 2 "$(r 0.2.0)" - anim png/anim.mng
mk 2 "$(r 0.2.0)" - alpha png/alpha.jng
# version 3 (0.3.0): kind 1 (zlib's flushes), kind 2 (miniz), kind 3
mk 3 "$(r 0.3.0)" - rgb16-zlib-flushes png3/rgb16-zlib-flushes.png
mk 3 "$(r 0.3.0)" - gray8-miniz9 png3/gray8-miniz9.png
mk 3 "$(r 0.3.0)" - rgba8-zopfli-kind3 png3/rgba8-zopfli.png
# version 4 (0.4.0): libdeflate
mk 4 "$(r 0.4.0)" - rgb8-oxipng-o2 png3/rgb8-oxipng-o2.png
# version 5 (0.5.0): zopfli 1.0.3
mk 5 "$(r 0.5.0)" - rgba8-zopfli png3/rgba8-zopfli.png
# version 6 (0.6.0): zopfli's Rust port
mk 6 "$(r 0.6.0)" - gray8-oxipng-zopfli png3/gray8-oxipng-zopfli.png
# version 7 (0.8.0): the Adam7 model, the slow model's second form (8 and
# 16 bits), zlib-ng
mk 7 "$(r 0.8.0)" adam adam7-rgb8 adam7/rgb8.png
mk 7 "$(r 0.8.0)" adam adam7-rgba16 adam7/rgba16.png
mk 7 "$(r 0.8.0)" adam adam7-gray8 adam7/gray8.png
mk 7 "$(r 0.8.0)" adam adam7-ga16 adam7/ga16.png
mk 7 "$(r 0.8.0)" slow rgb8 png/rgb8.png
mk 7 "$(r 0.8.0)" slow rgb16 png/rgb16.png
mk 7 "$(r 0.8.0)" slow gray8 png/gray8.png
mk 7 "$(r 0.8.0)" fast rgb8-zlibng1 png3/rgb8-zlibng1.png
