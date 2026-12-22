"""The zpaq-std plugin called from many short-lived threads, as zpaq-std
does: each round decodes a file on 4 new threads, which then end. The
process's memory must not grow round after round (PJA's models of a JNG
live in threadvars, which nothing frees when a thread ends: the plugin
parks them between calls).

usage: check_plugin_threads.py <ppa_plugin.so> <codec index> <file>"""
import ctypes as C
import os
import sys
import threading


class Codec(C.Structure):
    _fields_ = [('abi', C.c_int), ('name', C.c_char_p), ('library', C.c_char_p),
                ('min_level', C.c_int), ('max_level', C.c_int),
                ('bound', C.CFUNCTYPE(C.c_size_t, C.c_size_t, C.c_int)),
                ('compress', C.CFUNCTYPE(C.c_int64, C.c_char_p, C.c_size_t, C.c_char_p, C.c_size_t, C.c_int)),
                ('decompress', C.CFUNCTYPE(C.c_int64, C.c_char_p, C.c_size_t, C.c_char_p, C.c_size_t, C.c_int)),
                ('query', C.CFUNCTYPE(C.c_int64, C.c_int, C.c_char_p, C.c_size_t)),
                ('data', C.CFUNCTYPE(C.c_void_p, C.c_int, C.POINTER(C.c_size_t)))]


def rss_mb():
    with open('/proc/self/status') as f:
        for line in f:
            if line.startswith('VmRSS'):
                return int(line.split()[1]) // 1024
    return 0


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    lib = C.CDLL(os.path.abspath(sys.argv[1]))
    lib.zpaqstd_codecs_v1.restype = C.POINTER(Codec)
    lib.zpaqstd_codecs_v1.argtypes = [C.c_int]
    lib.zpaqstd_threads_v1.argtypes = [C.c_int]
    lib.zpaqstd_threads_v1(1)
    c = lib.zpaqstd_codecs_v1(int(sys.argv[2])).contents
    d = open(sys.argv[3], 'rb').read()
    cap = c.bound(len(d), 1)
    buf = C.create_string_buffer(cap)
    k = c.compress(d, len(d), buf, cap, 1)
    if k <= 0:
        sys.exit('%s: compress %d' % (sys.argv[3], k))
    st = buf.raw[:k]
    bad = []

    def one():
        back = C.create_string_buffer(len(d))
        r = c.decompress(st, len(st), back, len(d), 1)
        if r != len(d) or back.raw != d:
            bad.append(r)

    marks = []
    for _ in range(10):
        ts = [threading.Thread(target=one) for _ in range(4)]
        for t in ts:
            t.start()
        for t in ts:
            t.join()
        marks.append(rss_mb())
    if bad:
        sys.exit('%s: decompress gave %r' % (c.name.decode(), bad[:3]))
    grew = marks[-1] - marks[1]
    print('%s: 40 decodes on 40 threads that ended, the memory %d MB after the 2nd round, %d MB after the 10th'
          % (c.name.decode(), marks[1], marks[-1]))
    if grew > 32:
        sys.exit('%s: the memory grew %d MB in 8 rounds: something a thread keeps is not given back'
                 % (c.name.decode(), grew))


if __name__ == '__main__':
    main()
