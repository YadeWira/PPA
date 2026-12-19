#!/usr/bin/env python3
"""The zpaq-std plugin's codec ppa2 (a JNG, or an MNG holding one), as
zpaq-std loads it (ctypes), and its ZPAQL decoder (pas/plugin/ppa2zpaql.inc)
in zpaqlvm.

    probe_ppa2.py PLUGIN.so FILE... [--vm N]

For each FILE: ppa1's detection says 2 (the PNG family, not its) and
ppa2's 1; ppa2's compress, its query ($3 | $4 << 8) and the plugin's
decompress give the file back; then, for the N smallest (default: all),
the ZPAQL decoder run with exactly that H and M gives the file back, and
with one less of either stops with error(). And ppa2's table entry: abi 1,
levels 1..1, its library field, its ZPAQL only with $3..$5 (the .inc's
very text), its card, one segment a file."""
import ctypes as C, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, 'tools', 'zpaql'))
import gen_ppadec, zpaqlvm

ZS_QUERY_ZPAQL_ARGS, ZS_QUERY_SEGMENTS, ZS_QUERY_WEIGHT = 2, 3, 4
ZS_DATA_ZPAQL, ZS_DATA_INFO, ZS_DATA_ZPAQL_ARGS = 2, 3, 4


class Codec(C.Structure):
    _fields_ = [('abi', C.c_int), ('name', C.c_char_p), ('library', C.c_char_p),
                ('min_level', C.c_int), ('max_level', C.c_int),
                ('bound', C.CFUNCTYPE(C.c_size_t, C.c_size_t, C.c_int)),
                ('compress', C.CFUNCTYPE(C.c_int64, C.c_char_p, C.c_size_t, C.c_char_p, C.c_size_t, C.c_int)),
                ('decompress', C.CFUNCTYPE(C.c_int64, C.c_char_p, C.c_size_t, C.c_char_p, C.c_size_t, C.c_int)),
                ('query', C.CFUNCTYPE(C.c_int64, C.c_int, C.c_char_p, C.c_size_t)),
                ('data', C.CFUNCTYPE(C.c_void_p, C.c_int, C.POINTER(C.c_size_t)))]


def fail(msg):
    print('probe_ppa2: FAIL: ' + msg)
    sys.exit(1)


def lg(n):
    k = 0
    while (1 << k) < n:
        k += 1
    return k


def main():
    args = sys.argv[1:]
    vm = None
    if '--vm' in args:
        i = args.index('--vm')
        vm = int(args[i + 1])
        del args[i:i + 2]
    if len(args) < 2:
        sys.exit(__doc__)
    lib = C.CDLL(os.path.abspath(args[0]))
    lib.zpaqstd_codecs_v1.restype = C.POINTER(Codec)
    lib.zpaqstd_codecs_v1.argtypes = [C.c_int]
    lib.zpaqstd_detect_v1.restype = C.c_int
    lib.zpaqstd_detect_v1.argtypes = [C.c_char_p, C.c_char_p, C.c_size_t]
    c = lib.zpaqstd_codecs_v1(1).contents
    if c.name != b'ppa2' or c.abi != 1 or c.min_level != 1 or c.max_level != 1:
        fail('codec 1: %r, abi %d, levels %d..%d' % (c.name, c.abi, c.min_level, c.max_level))
    if not c.library.decode().startswith('ppa2: PPA stream v2, static model, PJA JPEG v7'):
        fail('ppa2: library %r' % c.library)
    n = C.c_size_t(0)
    if c.data(ZS_DATA_ZPAQL, C.byref(n)):
        fail('ppa2 gives its ZPAQL without $3..$5')
    p = c.data(ZS_DATA_ZPAQL_ARGS, C.byref(n))
    cfg = C.string_at(p, n.value - 1).decode()
    want = gen_ppadec.config_of_inc(open(gen_ppadec.INC2).read().replace('PPA2_ZPAQL:', 'PPA1_ZPAQL:'))
    if ' '.join(cfg.split()) != ' '.join(want.split()) or not cfg.startswith('comp 0 0 $3 $4 0 hcomp halt pcomp ppa2 ;'):
        fail('ppa2: its ZPAQL is not ppa2zpaql.inc\'s')
    p = c.data(ZS_DATA_INFO, C.byref(n))
    card = C.string_at(p, n.value).decode()
    for k in ('name=ppa2\n', 'version=', 'repo=https://github.com/YadeWira/PPA\n', 'license=MIT\n', 'fallback_ma='):
        if k not in card:
            fail('ppa2: its card has no %r' % k)
    if c.query(ZS_QUERY_SEGMENTS, None, 0) != 1:
        fail('ppa2: query(ZS_QUERY_SEGMENTS) is not 1')
    files = sorted(args[1:], key=os.path.getsize)
    cases = []
    for f in files:
        d = open(f, 'rb').read()
        if lib.zpaqstd_detect_v1(b'ppa1', d, len(d)) != 2 or lib.zpaqstd_detect_v1(b'ppa2', d, len(d)) != 1:
            fail('%s: detect ppa1 %d, ppa2 %d (2 and 1 wanted)' % (f, lib.zpaqstd_detect_v1(b'ppa1', d, len(d)),
                                                                lib.zpaqstd_detect_v1(b'ppa2', d, len(d))))
        if c.query(ZS_QUERY_WEIGHT, d, len(d)) <= 0:
            fail('%s: no weight' % f)
        cap = c.bound(len(d), 1)
        buf = C.create_string_buffer(cap)
        k = c.compress(d, len(d), buf, cap, 1)
        if k <= 0:
            fail('%s: compress %d' % (f, k))
        st = buf.raw[:k]
        a = c.query(ZS_QUERY_ZPAQL_ARGS, st, k)
        if a < 0:
            fail('%s: query %d' % (f, a))
        back = C.create_string_buffer(len(d))
        if c.decompress(st, k, back, len(d), 1) != len(d) or back.raw != d:
            fail('%s: the plugin\'s decompress' % f)
        cases.append((f, d, st, a & 255, a >> 8))
    ran = 0
    for f, d, st, ph, pm in cases[:len(cases) if vm is None else vm]:
        seg = len(d).to_bytes(4, 'little') + st
        base = [lg(len(seg)), lg(len(d))]
        out, _, _ = zpaqlvm.run_config(want, seg, base + [ph, pm])
        if out != d:
            fail('%s: the ZPAQL with $3=%d $4=%d: not the file' % (f, ph, pm))
        for dh, dm in ((1, 0), (0, 1)):
            try:
                out, _, _ = zpaqlvm.run_config(want, seg, base + [ph - dh, pm - dm])
            except RuntimeError as e:
                if 'ZPAQL error instruction' in str(e):
                    continue
                fail('%s: the ZPAQL with one less: %s' % (f, e))
            fail('%s: the ZPAQL with %s one less went on' % (f, 'H' if dh else 'M'))
        ran += 1
    print('ppa2: %d files taken and back through the plugin, %d through its ZPAQL (and refused one size less)' %
          (len(cases), ran))


if __name__ == '__main__':
    main()
