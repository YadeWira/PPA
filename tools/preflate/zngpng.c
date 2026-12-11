/* zngpng IN LEVEL STRATEGY WINDOWBITS MEMLEVEL BUFSIZE RUN...: zlib-ng's
   deflate of IN to stdout, called as libpng 1.6's png_compress_IDAT calls
   zlib: each piece of input (the runs, "count:size" or "size" once, the
   last one repeated: an image's filtered rows) in its own call of
   Z_NO_FLUSH, then Z_FINISH in a call of its own with no input; one output
   buffer of BUFSIZE bytes (libpng's zbuffer, 8192), kept between calls and
   written out and taken again whole only once full. Built against zlib-ng
   itself (tools/preflate/build_tools.sh: the official 2.3.3, with its SIMD
   functions), not PPA's copy: the golden vectors of kind 2's zlib-ng
   (mkgolden.py --zlibng) with libpng's feed. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "zlib-ng.h"

static zng_stream z;
static unsigned char *buf;
static size_t bufsize;

/* png_compress_IDAT's loop, for one piece */
static void call(const unsigned char *in, size_t n, int flush) {
  z.next_in = in;
  for (;;) {
    int ret;
    z.avail_in = (uint32_t)n;
    n = 0;
    ret = zng_deflate(&z, n > 0 ? Z_NO_FLUSH : flush);
    n += z.avail_in;
    z.avail_in = 0;
    if (z.avail_out == 0) {
      fwrite(buf, 1, bufsize, stdout);
      z.next_out = buf;
      z.avail_out = (uint32_t)bufsize;
      if (ret == Z_OK && flush != Z_NO_FLUSH) continue;
    }
    if (ret == Z_OK) {
      if (n == 0) {
        if (flush == Z_FINISH) { fprintf(stderr, "Z_OK at Z_FINISH\n"); exit(4); }
        return;
      }
    } else if (ret == Z_STREAM_END && flush == Z_FINISH) {
      fwrite(buf, 1, bufsize - z.avail_out, stdout);
      return;
    } else { fprintf(stderr, "deflate: %d\n", ret); exit(3); }
  }
}

int main(int argc, char **argv) {
  FILE *f;
  long n;
  unsigned char *b;
  size_t at = 0, cnt[64], sz[64], used = 0;
  int nr = 0, r = 0, k;
  if (argc < 8) { fprintf(stderr, "usage: zngpng IN LEVEL STRATEGY WINDOWBITS MEMLEVEL BUFSIZE RUN...\n"); return 1; }
  f = fopen(argv[1], "rb");
  if (!f) return 1;
  fseek(f, 0, SEEK_END); n = ftell(f); rewind(f);
  b = malloc(n ? n : 1);
  if (fread(b, 1, n, f) != (size_t)n) return 1;
  fclose(f);
  for (k = 7; k < argc && nr < 64; k++) {
    char *p = strchr(argv[k], ':');
    cnt[nr] = p ? strtoul(argv[k], 0, 10) : 1;
    sz[nr] = strtoul(p ? p + 1 : argv[k], 0, 10);
    if (!cnt[nr] || !sz[nr]) return 1;
    nr++;
  }
  if (zng_deflateInit2(&z, atoi(argv[2]), Z_DEFLATED, atoi(argv[4]), atoi(argv[5]), atoi(argv[3])) != Z_OK) return 2;
  bufsize = strtoul(argv[6], 0, 10);
  buf = malloc(bufsize);
  z.next_out = buf;
  z.avail_out = (uint32_t)bufsize;
  while (at < (size_t)n) {
    size_t step = sz[r];
    if (++used >= cnt[r] && r + 1 < nr) { r++; used = 0; }
    if (step > (size_t)n - at) step = (size_t)n - at;
    call(b + at, step, Z_NO_FLUSH);
    at += step;
  }
  call(NULL, 0, Z_FINISH);
  return 0;
}
