#!/usr/bin/env python3
"""The zpaq-std plugin's codec ppa3 (what ppa1 takes, each image with the
static model or the fast one), as zpaq-std loads it (ctypes), and its ZPAQL
decoder (pas/plugin/ppa3zpaql.inc) in zpaqlvm or libzpaq.

    probe_ppa3.py PLUGIN.so FILE... [--vm N] [--zr RUNNER]

For each FILE: ppa1's detection says 1, ppa3's 1 or, past ppa3's smaller
image cap (PPA3_MAX_IMAGE_BYTES), 0 (left to ppa1, which zpaq-std asks
next: such files are counted and skipped); ppa3's compress,
its query ($3 | $4 << 8) and the plugin's decompress give the file back;
then, for the N smallest (default: all), the ZPAQL decoder run with exactly
that H and M gives the file back, and with one less of either stops with
error() (with --zr, RUNNER's libzpaq JIT, as tools/zpaql/test_ppadec.py's
jit: much faster than zpaqlvm). And ppa3's table entry: abi 1, levels
1..1, its library field, its ZPAQL only with $3..$5 (the .inc's very
text), its card, one segment a file. Prints each file's ppa1 and ppa3
stream sizes."""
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


def run(want, seg, args, zr):
    """the ZPAQL's output, or RuntimeError('ZPAQL error instruction') when it stops with error()"""
    if zr is None:
        out, _, _ = zpaqlvm.run_config(want, seg, args)
        return out
    import subprocess, tempfile
    with tempfile.TemporaryDirectory() as td:
        cp, sp, op = os.path.join(td, 'c.cfg'), os.path.join(td, 'seg'), os.path.join(td, 'out')
        open(cp, 'w').write(want)
        open(sp, 'wb').write(seg)
        r = subprocess.run([zr, cp, str(args[2] | args[3] << 8), op, sp], capture_output=True, text=True)
        if r.returncode:
            raise RuntimeError('ZPAQL error instruction: ' + r.stderr.strip()[-200:])
        return open(op, 'rb').read()


def main():
    args = sys.argv[1:]
    vm = zr = None
    if '--vm' in args:
        i = args.index('--vm')
        vm = int(args[i + 1])
        del args[i:i + 2]
    if '--zr' in args:
        i = args.index('--zr')
        zr = args[i + 1]
        del args[i:i + 2]
    if len(args) < 2:
        sys.exit(__doc__)
    lib = C.CDLL(os.path.abspath(args[0]))
    lib.zpaqstd_codecs_v1.restype = C.POINTER(Codec)
    lib.zpaqstd_codecs_v1.argtypes = [C.c_int]
    lib.zpaqstd_detect_v1.restype = C.c_int
    lib.zpaqstd_detect_v1.argtypes = [C.c_char_p, C.c_char_p, C.c_size_t]
    c = lib.zpaqstd_codecs_v1(2).contents
    c1 = lib.zpaqstd_codecs_v1(0).contents
    if c.name != b'ppa3' or c.abi != 1 or c.min_level != 1 or c.max_level != 1:
        fail('codec 2: %r, abi %d, levels %d..%d' % (c.name, c.abi, c.min_level, c.max_level))
    if lib.zpaqstd_codecs_v1(3):
        fail('a codec past ppa3')
    if not c.library.decode().startswith('ppa3: PPA stream v2, static and fast models'):
        fail('ppa3: library %r' % c.library)
    n = C.c_size_t(0)
    if c.data(ZS_DATA_ZPAQL, C.byref(n)):
        fail('ppa3 gives its ZPAQL without $3..$5')
    p = c.data(ZS_DATA_ZPAQL_ARGS, C.byref(n))
    cfg = C.string_at(p, n.value - 1).decode()
    want = gen_ppadec.config_of_inc(open(gen_ppadec.INC3).read().replace('PPA3_ZPAQL:', 'PPA1_ZPAQL:'))
    if ' '.join(cfg.split()) != ' '.join(want.split()) or not cfg.startswith('comp 0 0 $3 $4 0 hcomp halt pcomp ppa3 ;'):
        fail('ppa3: its ZPAQL is not ppa3zpaql.inc\'s')
    p = c.data(ZS_DATA_INFO, C.byref(n))
    card = C.string_at(p, n.value).decode()
    for k in ('name=ppa3\n', 'version=', 'repo=https://github.com/YadeWira/PPA\n', 'license=MIT\n', 'fallback_ma='):
        if k not in card:
            fail('ppa3: its card has no %r' % k)
    if c.query(ZS_QUERY_SEGMENTS, None, 0) != 1:
        fail('ppa3: query(ZS_QUERY_SEGMENTS) is not 1')
    files = sorted(args[1:], key=os.path.getsize)
    cases = []
    t1 = t3 = tin = 0
    left = 0
    for f in files:
        d = open(f, 'rb').read()
        d1, d3 = lib.zpaqstd_detect_v1(b'ppa1', d, len(d)), lib.zpaqstd_detect_v1(b'ppa3', d, len(d))
        if d1 != 1 or d3 not in (0, 1):
            fail('%s: detect ppa1 %d, ppa3 %d (1, and 1 or 0 wanted)' % (f, d1, d3))
        if d3 == 0:
            if c.query(ZS_QUERY_WEIGHT, d, len(d)) != 0 or c1.query(ZS_QUERY_WEIGHT, d, len(d)) <= 6 << 20:
                fail('%s: left to ppa1 but its weight is not past ppa3\'s cap' % f)
            left += 1
            continue
        if c.query(ZS_QUERY_WEIGHT, d, len(d)) <= 0:
            fail('%s: no weight' % f)
        cap = c.bound(len(d), 1)
        buf = C.create_string_buffer(cap)
        k = c.compress(d, len(d), buf, cap, 1)
        if k <= 0:
            fail('%s: compress %d' % (f, k))
        st = buf.raw[:k]
        k1 = c1.compress(d, len(d), buf, cap, 1)
        a = c.query(ZS_QUERY_ZPAQL_ARGS, st, k)
        if a < 0:
            fail('%s: query %d' % (f, a))
        back = C.create_string_buffer(len(d))
        if c.decompress(st, k, back, len(d), 1) != len(d) or back.raw != d:
            fail('%s: the plugin\'s decompress' % f)
        print('%s %d: ppa1 %d, ppa3 %d (%.1f%%)' % (os.path.basename(f), len(d), k1, k, 100.0 * k / max(k1, 1)))
        sys.stdout.flush()
        t1 += k1
        t3 += k
        tin += len(d)
        cases.append((f, d, st, a & 255, a >> 8))
    ran = 0
    for f, d, st, ph, pm in cases[:len(cases) if vm is None else vm]:
        seg = len(d).to_bytes(4, 'little') + st
        base = [lg(len(seg)), lg(len(d))]
        if run(want, seg, base + [ph, pm], zr) != d:
            fail('%s: the ZPAQL with $3=%d $4=%d: not the file' % (f, ph, pm))
        for dh, dm in ((1, 0), (0, 1)):
            try:
                run(want, seg, base + [ph - dh, pm - dm], zr)
            except RuntimeError as e:
                if 'ZPAQL error instruction' in str(e):
                    continue
                fail('%s: the ZPAQL with one less: %s' % (f, e))
            fail('%s: the ZPAQL with %s one less went on' % (f, 'H' if dh else 'M'))
        ran += 1
    print('ppa3: %d files (%d bytes; ppa1 %d, ppa3 %d) taken and back through the plugin, %d through its ZPAQL '
          '(and refused one size less), %d left to ppa1 (past ppa3\'s cap)' % (len(cases), tin, t1, t3, ran, left))


if __name__ == '__main__':
    main()
