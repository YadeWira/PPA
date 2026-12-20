#!/usr/bin/env python3
"""Builds the ZPAQL decoder of PPA's zpaq-std codec (pas/plugin/).

    gen_ppadec.py [--check]

pas/plugin/zpaql/model.zl (without its test main: everything from the line
MAIN_MARK on is left out), deflate.zl and ppadec.zl, in that order, compiled
with zpaqlc's opt=3 into pas/plugin/ppa1zpaql.inc: the config as Pascal
string constants (comp 0 0 $3 $4 0: H 2^$3 words and M 2^$4 bytes, both
from the codec's query), the words of H the program takes for its arrays,
tables and variables (the query adds what each stream needs: ppadec.zl's
header), and the program's record sizes.

The PCOMP must stay within ZPAQL's 65535 bytes (checked here).

And ppa2's (0.9.0), into pas/plugin/ppa2zpaql.inc: the same sources with
model.zl's JNG = 1, and between deflate.zl and ppadec.zl PJA's decoder of a
JPEG (vendor/pja/pas/plugin/zpaql: pjadec.zl, consts.zl, model.zl,
model7.zl, huff.zl and consts7.zl, PJA's pja78 with NOARITH = 1, from PJA
commit 19335a9) and jngdec.zl. PJA's names are prefixed (pj_ and PJ_ for
its constants: zpaqlc has one namespace) but for those of H that PPA's
model.zl has the same (hp, hsize, alloc, probeh, PROBE, HEAP: PJA's are
left out) and out(), which becomes jngdec.zl's jout(); PJA's main is left
out, and pj_fresh() is made: PJA's variables to their first values, its
arrays to zeros (fresh() would PPA's too).

And ppa3's (0.9.2), into pas/plugin/ppa3zpaql.inc: ppa1's sources with
model.zl's FAST = 1 and fast.zl (PPA's fast model, ppafast) after it: the
image streams of the fast model too.

With --check nothing is written: it fails if either .inc is not what the
sources make now (the suite runs this)."""
import ast, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
PAS = os.path.join(REPO, 'pas')
ZL = os.path.join(PAS, 'plugin', 'zpaql')
INC = os.path.join(PAS, 'plugin', 'ppa1zpaql.inc')
INC2 = os.path.join(PAS, 'plugin', 'ppa2zpaql.inc')
INC3 = os.path.join(PAS, 'plugin', 'ppa3zpaql.inc')
PJA_ZL = os.path.join(REPO, 'vendor', 'pja', 'pas', 'plugin', 'zpaql')
PJA_FILES = ('pjadec.zl', 'consts.zl', 'model.zl', 'model7.zl', 'huff.zl', 'consts7.zl')
PJA_PRELUDE = 'PJAX = 0\nPJALL = 0\nPJALSX = 0\nPJA7 = 1\nSVER = 7\nNOARITH = 1\n'
PJA_SHARED = ('hp', 'hsize', 'alloc', 'probeh', 'PROBE', 'HEAP')
JNG_LINE = 'JNG = 0 '
NAME2 = 'ppa2'
NAME3 = 'ppa3'
FAST_LINE = 'FAST = 0 '
sys.path.insert(0, HERE)
import zpaqlc

NAME = 'ppa1'
PH, PM = '$3', '$4'
MAIN_MARK = '# ---------------------------------------------------------------- the test main'
FILES = ('model.zl', 'deflate.zl', 'ppadec.zl')


def zl_consts(src):
    """NAME = <integer> at the top level of a .zl source"""
    return {m.group(1): int(m.group(2)) for m in re.finditer(r'^([A-Z][A-Z0-9_]*) = (-?\d+)\s*(?:#.*)?$', src, re.M)}


def source(jng=False, fast=False):
    """the decoder's whole source, as compiled: ppa1's, with jng ppa2's, with fast ppa3's"""
    parts = []
    for f in FILES:
        s = open(os.path.join(ZL, f)).read()
        if f == 'model.zl':
            if s.count(MAIN_MARK) != 1:
                raise SystemExit('gen_ppadec: model.zl has no single test-main marker')
            s = s[:s.index(MAIN_MARK)]
            if jng:
                if s.count('\n' + JNG_LINE) != 1:
                    raise SystemExit('gen_ppadec: model.zl has no single JNG = 0')
                s = s.replace('\n' + JNG_LINE, '\nJNG = 1 ')
            if fast:
                if s.count('\n' + FAST_LINE) != 1:
                    raise SystemExit('gen_ppadec: model.zl has no single FAST = 0')
                s = s.replace('\n' + FAST_LINE, '\nFAST = 1 ')
                s = s + '\n' + open(os.path.join(ZL, 'fast.zl')).read()
        if jng and f == 'ppadec.zl':
            parts.append(pja_source())
            parts.append(open(os.path.join(ZL, 'jngdec.zl')).read())
        parts.append(s)
    return '\n'.join(parts) + '\n'


def pja_source():
    """PJA's decoder of a JPEG, its names prefixed, with pj_fresh()"""
    tree = ast.parse(PJA_PRELUDE + ''.join(open(os.path.join(PJA_ZL, f)).read() + '\n' for f in PJA_FILES))

    def top_name(n):
        if isinstance(n, ast.FunctionDef):
            return n.name
        if isinstance(n, ast.Assign) and len(n.targets) == 1 and isinstance(n.targets[0], ast.Name):
            return n.targets[0].id
        return None

    defined = {top_name(n) for n in tree.body} - {None}
    ren = {d: ('PJ_' if d.isupper() else 'pj_') + d for d in defined if d not in PJA_SHARED}
    ren['out'] = 'jout'

    class Rename(ast.NodeTransformer):
        def visit_Name(self, n):
            n.id = ren.get(n.id, n.id)
            return n

        def visit_arg(self, n):
            n.arg = ren.get(n.arg, n.arg)
            return n

        def visit_FunctionDef(self, n):
            self.generic_visit(n)
            n.name = ren.get(n.name, n.name)
            return n

        def visit_Global(self, n):
            n.names = [ren.get(x, x) for x in n.names]
            return n

    body, variables, arrays = [], [], []
    for n in tree.body:
        name = top_name(n)
        if name in PJA_SHARED or name == 'main':
            continue
        if isinstance(n, ast.Assign) and name:
            v = n.value
            if isinstance(v, ast.Call) and getattr(v.func, 'id', '') == 'array':
                arrays.append((name, v.args[0]))
            elif not name.isupper() and not isinstance(v, ast.Call):
                variables.append((name, v))
        body.append(n)
    tree.body = body
    tree = Rename().visit(tree)
    fresh = ['def pj_fresh():',
             '    """PJA\'s variables to their first values, its arrays to zeros"""']
    if variables:
        fresh.append('    global ' + ', '.join(ren[v] for v, _ in variables))
    for v, e in variables:
        fresh.append('    %s = %s' % (ren[v], ast.unparse(e)))
    for a, e in arrays:
        fresh.append('    for i in range(%s):' % ast.unparse(Rename().visit(e)))
        fresh.append('        %s[i] = 0' % ren[a])
    return ast.unparse(tree) + '\n\n\n' + '\n'.join(fresh) + '\n'


def chunked(cfg):
    lines = [l.strip() for l in cfg.split('\n') if l.strip()]
    chunks, cur = [], ''
    for l in lines:
        if len(cur) + len(l) + 1 > 200:
            chunks.append(cur)
            cur = l
        else:
            cur = cur + ' ' + l if cur else l
    if cur:
        chunks.append(cur)
    return ' +\n'.join("    '" + ch.replace("'", "''") + "'#10" for ch in chunks) + ';'


def compile_decoder(jng=False, fast=False):
    src = source(jng, fast)
    cfg, size, c = zpaqlc.compile_source(src, NAME3 if fast else NAME2 if jng else NAME, PH, PM, opt=3)
    return src, cfg, size, c


def make_inc(jng=False, fast=False):
    src, cfg, size, c = compile_decoder(jng, fast)
    if size > 65535:
        raise SystemExit('gen_ppadec: %d bytes of PCOMP, past ZPAQL\'s 65535' % size)
    k = zl_consts(src)
    P = 'PPA3' if fast else 'PPA2' if jng else 'PPA1'
    if fast:
        inc = ['{ Generated by tools/zpaql/gen_ppadec.py from pas/plugin/zpaql/model.zl',
               '  (FAST = 1), fast.zl, deflate.zl and ppadec.zl: do not edit. The decoder',
               '  of PPA\'s stream (version %d, every image stream of the static or the' % k['SVER'],
               '  fast model, the other streams kept as bytes), compiled with zpaqlc\'s',
               '  opt=3, %d bytes of PCOMP. Its config is comp 0 0 $3 $4 0: H 2^$3 words' % size,
               '  and M 2^$4 bytes, both from the codec\'s query (ppadec.zl\'s and',
               '  fast.zl\'s headers). }']
    elif jng:
        inc = ['{ Generated by tools/zpaql/gen_ppadec.py from pas/plugin/zpaql/model.zl',
               '  (JNG = 1), deflate.zl, PJA\'s decoder of a JPEG (vendor/pja/pas/plugin/zpaql,',
               '  NOARITH = 1), jngdec.zl and ppadec.zl: do not edit. The decoder of PPA\'s',
               '  stream (version %d, every image stream of the static model, a JNG\'s' % k['SVER'],
               '  JPEG as PJA\'s stream version 7, the other streams kept as bytes),',
               '  compiled with zpaqlc\'s opt=3, %d bytes of PCOMP. Its config is' % size,
               '  comp 0 0 $3 $4 0: H 2^$3 words and M 2^$4 bytes, both from the codec\'s',
               '  query (ppadec.zl\'s and jngdec.zl\'s headers). }']
    else:
        inc = ['{ Generated by tools/zpaql/gen_ppadec.py from pas/plugin/zpaql/model.zl,',
               '  deflate.zl and ppadec.zl: do not edit. The decoder of PPA\'s stream',
               '  (version %d, every image stream of the static model, the other streams' % k['SVER'],
               '  kept as bytes), compiled with zpaqlc\'s opt=3, %d bytes of PCOMP.' % size,
               '  Its config is comp 0 0 $3 $4 0: H 2^$3 words and M 2^$4 bytes, both',
               '  from the codec\'s query (what each stream needs: ppadec.zl\'s header). }']
    inc += ['const',
            '  { the words of H the decoder takes for its arrays, tables and variables }',
            '  %s_ZPAQL_STATIC_WORDS = %d;' % (P, c.hwords),
            '  { the words of H it takes per chunk, per image or byte stream, per',
            '    substream (its records) }',
            '  %s_ZPAQL_CHUNK_WORDS = %d;' % (P, k['CHUNKREC']),
            '  %s_ZPAQL_STREAM_WORDS = %d;' % (P, k['STREAMREC']),
            '  %s_ZPAQL_SUB_WORDS = 2;' % P,
            '  { the stream version it reads }',
            '  %s_ZPAQL_STREAM_VERSION = %d;' % (P, k['SVER']),
            '  %s_ZPAQL_PCOMP_BYTES = %d;' % (P, size),
            '  %s_ZPAQL: AnsiString =' % P, chunked(cfg)]
    return '\n'.join(inc) + '\n', size, c


def config_of_inc(text):
    """the config back from the .inc's string constants"""
    part = text[text.index('  PPA1_ZPAQL: AnsiString ='):]
    part = part[:part.index(';\n')]
    return '\n'.join(m.replace("''", "'") for m in re.findall(r"^\s+'(.*)'#10", part, re.M)) + '\n'


def main():
    check = '--check' in sys.argv[1:]
    bad = False
    for jng, fast, path in ((False, False, INC), (True, False, INC2), (False, True, INC3)):
        inc, size, c = make_inc(jng, fast)
        rel = os.path.relpath(path, REPO)
        if check:
            if not os.path.exists(path) or open(path).read() != inc:
                print('gen_ppadec: not up to date: %s' % rel)
                bad = True
                continue
            print('ZPAQL decoder up to date: %s, %d bytes of PCOMP, %d static words of H' % (rel, size, c.hwords))
        else:
            open(path, 'w').write(inc)
            print('%s: %d bytes of PCOMP, %d static words of H' % (rel, size, c.hwords))
    if bad:
        sys.exit(1)


if __name__ == '__main__':
    main()
