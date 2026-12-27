{ ppapreflate, one deflate stream's API: every deflate stream in the
  directory through Analyze, and each recipe written and read back (kind 0
  as codec stream version 2 writes it and in RecipeBytes' format; kind 1
  in RecipeBytes') and rebuilt (on 1 thread and, cut in segments, on 4),
  which must give the stream back bit for bit. A file of the PNG family
  gives its image streams (IDAT, fdAT); any other file is one stream (.raw:
  bare deflate; else zlib if its header says so, bare otherwise).

    test_preflate <directory> [minimum streams] [-all0 | -none0 | -all01 | -all013] [-min1 N] [-min3 N] [-minok N]
                  [-max01] [-only TEXT] [-codec] [-minv3 N] [-minv4 N] [-minv5 N] [-minv6 N] [-zop BYTES] [-diffc] [-flips]
                  [-tsv FILE] [-v]
    test_preflate tests/recipes [minimum] -golden | -writegolden

  -golden: the golden vectors (tests/recipes, tools/preflate/mkgolden.py):
  each committed recipe must give its stream back (procedure Golden);
  -writegolden makes them.

  -all0: every stream must have a kind-0 recipe (zlib's parameters: the
  regression set); -none0: none may (streams zlib does not write alone:
  each must be reported as kind 1, not taken or not deflate, cleanly);
  -all01: every stream must have a kind-0 or kind-1 recipe (zlib with its
  flushes and parameter changes); -all013: every deflate stream must have
  a recipe (kind 3, a zlib-like predictor and corrections, takes any);
  -min1 N, -min3 N: at least N of kind 1, of kind 3; -minok N: at least N
  with a recipe; -max01: recipes of kinds 0 and 1 only (as before kind 3);
  -only TEXT: only the files whose name holds TEXT. -diffc: each kind-3
  recipe also made and rebuilt with the other code (C or Pascal: ppacorr's
  hot loops), which must give the same. -tsv FILE: a line per stream
  (file, stream, bytes, plain, kind, recipe bytes, analyse and rebuild
  milliseconds). -flips: the kind-3 crafted cases too (below). -nocrafted:
  the directory's streams only (the crafted cases are made from its kind-0
  streams; where each of them is zlib's with Z_FIXED too once written with
  fixed codes, as the zlib-ng samples', their check has nothing to show). -codec:
  also, per file, ppacodec.Compress by default (stream version 2, 3 when
  an image's recipe is of kind 1, 2 (miniz) or 3, 4 when of kind 2's
  libdeflate) and with maxVersion 2 (version 2, the very stream of the
  default when that is version 2; ppa1's MODE_STATIC call too) and 3 (what
  0.3.0 reads), each verified and decompressed back, and versions it does
  not write refused; -minv3 N, -minv4 N, -minv5 N: at least N files
  written in version 3, 4, 5. -zop BYTES: zopfli (kind 2's encoder 3) is
  tried for streams of up to BYTES (by default never: each try costs a
  zopfli run; the codec's default level tries it up to 64 KiB). The last
  line has a digest
  of every recipe's bytes, the same from the C and the Pascal code.

  Then, whatever the directory, crafted cases: streams that are deflate
  but not zlib's (stored blocks of compressible bytes, a stream's blocks
  written with fixed codes), bytes that are not deflate, damaged kind-0
  recipes (each cut, each value of each byte), streams zlib's emulation
  makes with flushes and parameter changes in each zlib version (Analyze
  must find a kind-1 recipe that gives them back), and damaged kind-1
  recipes and flows: refused, never raised on. With -flips: every field of a
  stream's blocks changed in turn (ppadeflate.TDeflateBlock: the last
  block, types, stored lengths and pad bits, HLIT, HDIST, HCLEN, the
  code-length code, the run-length coding, code lengths, 258 as 284, empty
  blocks, tokens): each must still have a recipe (kind 3) that gives it
  back; and damaged kind-3 recipes: refused or rebuilt, never raised on. }
program test_preflate;
{$I ../ppa.inc}
uses {$ifdef UNIX} cthreads, {$endif} SysUtils, Classes, DateUtils, ppapng, ppadeflate, ppazlib, ppapreflate,
  ppacodec, ppacorr, ppaminiz, ppalibdeflate, ppazopfli, ppazlibng;

function ReadFile(const f: string): TBytes; var s: TFileStream;
begin s := TFileStream.Create(f, fmOpenRead or fmShareDenyNone); try Result := nil; SetLength(Result, s.Size);
  if s.Size > 0 then s.ReadBuffer(Result[0], s.Size); finally s.Free; end; end;

const MAX_PLAIN = 1 shl 30;
  CLEN_ORDER_T: array[0..18] of Byte = (16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15);

var
  failures, nStreams, nKind0, nKind1, nNotDeflate, nNotTaken, bytesKind0, bytesKind1: Int64;
  nKind3, bytesKind3, recipeKind3, nKind2, bytesKind2: Int64;
  verbose, diffc, tsvOn, flips: Boolean;
  maxKindArg: Integer = RECIPE_KIND_LAST;
  tsv: TextFile;
  recipeHash: QWord;   { FNV-1a of every recipe's bytes, in order }
  nCodecV: array[2..7] of Int64;   { -codec: the files Compress wrote in each stream version with maxVersion 6 }
  nCodec7: Int64;                  { -codec: the files it wrote in version 7 or 8 (the default) }
  nCodec8: Int64;                  { -codec: the files it wrote in version 8 (an interlaced image coded flat) }

procedure Fail(const s: string);
begin
  Inc(failures); Writeln('  FAIL ', s);
end;

function Same(const a, b: TBytes): Boolean;
begin
  Result := (Length(a) = Length(b)) and ((Length(a) = 0) or CompareMem(@a[0], @b[0], Length(a)));
end;

procedure HashRecipe(const b: TBytes);
var i: SizeInt;
begin
  for i := 0 to High(b) do begin
    {$push}{$Q-}{$R-}
    recipeHash := (recipeHash xor b[i]) * QWord($100000001B3);
    {$pop}
  end;
end;

function SamePred(const a, b: TPredParams): Boolean;
begin
  Result := (a.predVersion = b.predVersion) and (a.chain = b.chain) and (a.nice = b.nice) and (a.lazy = b.lazy) and
    (a.good = b.good) and (a.hbits = b.hbits) and (a.maxDist = b.maxDist) and (a.flags = b.flags) and
    (a.symEnd = b.symEnd) and (a.tree = b.tree);
end;

function SameRecipe(const a, b: TDeflRecipe): Boolean;
var k: SizeInt;
begin
  Result := (a.kind = b.kind) and (a.prm.level = b.prm.level) and (a.prm.strategy = b.prm.strategy) and
    (a.prm.memLevel = b.prm.memLevel) and (a.prm.wbits = b.prm.wbits) and (a.raw = b.raw) and
    (a.adlerOk = b.adlerOk) and (a.header[0] = b.header[0]) and (a.header[1] = b.header[1]) and
    (a.endPad = b.endPad) and Same(a.tail, b.tail) and (a.flow.variant = b.flow.variant) and
    (Length(a.flow.events) = Length(b.flow.events)) and SamePred(a.pred, b.pred) and Same(a.corr, b.corr) and
    (a.encoder = b.encoder) and (a.mz.flags = b.mz.flags) and (a.mz.variant = b.mz.variant) and
    (a.ldf.variant = b.ldf.variant) and (a.ldf.level = b.ldf.level) and
    (a.zop.variant = b.zop.variant) and (a.zop.iterations = b.zop.iterations) and (a.zop.flags = b.zop.flags) and
    (a.zop.bsMax = b.zop.bsMax);
  if Result then
    for k := 0 to High(a.flow.events) do
      if (a.flow.events[k].pos <> b.flow.events[k].pos) or (a.flow.events[k].kind <> b.flow.events[k].kind) or
         (a.flow.events[k].level <> b.flow.events[k].level) or (a.flow.events[k].strategy <> b.flow.events[k].strategy) then
        Exit(False);
end;

function FlowText(const r: TDeflRecipe): string;
const NAMES: array[ZE_SYNC..ZE_PARAMS] of string = ('sync', 'full', 'partial', 'block', 'params');
var c: array[ZE_SYNC..ZE_PARAMS] of Integer; k: SizeInt; i: Integer;
begin
  FillChar(c, SizeOf(c), 0);
  for k := 0 to High(r.flow.events) do Inc(c[r.flow.events[k].kind]);
  Result := Format(' zlib flushes %d:', [r.flow.variant]);
  for i := ZE_SYNC to ZE_PARAMS do if c[i] > 0 then Result := Result + Format(' %s %d', [NAMES[i], c[i]]);
  for k := 0 to High(r.flow.events) do
    if r.flow.events[k].kind = ZE_PARAMS then
      Result := Result + Format(' (@%d L%d s%d)', [r.flow.events[k].pos, r.flow.events[k].level, r.flow.events[k].strategy]);
end;

{ one stream: analysed; a recipe written, read back, rebuilt. Returns its
  status; kind, the recipe's kind (-1 without one) }
procedure TsvLine(const name: string; a, plain: SizeInt; kind: Integer; recipe: SizeInt; msA, msR: Int64);
begin
  if tsvOn then Writeln(tsv, Format('%s'#9'%d'#9'%d'#9'%d'#9'%d'#9'%d'#9'%d', [name, a, plain, kind, recipe, msA, msR]));
end;

{ a kind-3 recipe made again, and rebuilt, with the other code (ppacorr's
  hot loops in C or in Pascal): the same parameters, corrections, stream.
  And the other way: the parameters searched on 4 threads, the corrections
  and the rebuild without the longest matches FindRecipe keeps }
procedure CheckOtherCode(const a: TBytes; framing: TDeflFraming; const r: TDeflRecipe; const name: string);
var z: TZStream; was: Boolean; p2: TPredParams; c2, back: TBytes; r2: TDeflRecipe;
begin
  if not Parse(a, framing, MAX_PLAIN, z).Ok then begin Fail('diffc: does not parse: ' + name); Exit; end;
  was := UseCorrC;
  try
    UseCorrC := not was;
    CorrChooseParams(z, p2, 4);
    if not SamePred(p2, r.pred) then begin Fail('C and Pascal choose other kind-3 parameters: ' + name); Exit; end;
    c2 := CorrEncode(z, p2);
    if not Same(c2, r.corr) then begin Fail('C and Pascal make other kind-3 corrections: ' + name); Exit; end;
    r2 := r;
    if not Rebuild(z.plain, r2, back) or not Same(back, a) then Fail('kind 3 rebuilt by the other code differs: ' + name);
  finally
    UseCorrC := was;
  end;
end;

{ a kind-2 recipe (miniz) found again, and rebuilt, with the other code
  (ppaminiz's parse in C or in Pascal): the same flags, the same stream }
procedure CheckOtherMiniz(const a: TBytes; framing: TDeflFraming; const r: TDeflRecipe; const name: string);
var z: TZStream; was: Boolean; r2: TDeflRecipe; back: TBytes; st: TDeflStatus;
begin
  if not Parse(a, framing, MAX_PLAIN, z).Ok then begin Fail('diffc: does not parse: ' + name); Exit; end;
  was := UseMinizC;
  try
    UseMinizC := not was;
    st := FindRecipe(a, z, r2, maxKindArg);
    if (st <> dsOk) or not SameRecipe(r, r2) then begin Fail('C and Pascal find another kind-2 recipe: ' + name); Exit; end;
    if not Rebuild(z.plain, r, back) or not Same(back, a) then Fail('kind 2 rebuilt by the other code differs: ' + name);
  finally
    UseMinizC := was;
  end;
end;

function CheckStream(const a: TBytes; framing: TDeflFraming; const name: string; out kind: Integer): TDeflStatus;
var plain, rb, back: TBytes; r, r2: TDeflRecipe; pos: SizeInt; saveMin, saveSeg: SizeInt; t0: TDateTime;
  msA, msR: Int64;
begin
  Inc(nStreams);
  kind := -1;
  t0 := Now;
  Result := Analyze(a, framing, MAX_PLAIN, plain, r, maxKindArg);
  msA := MilliSecondsBetween(Now, t0);
  case Result of
    dsNotDeflate: begin Inc(nNotDeflate); if verbose then Writeln('  not deflate  ', name); TsvLine(name, Length(a), 0, -2, 0, msA, 0); Exit; end;
    dsNotTaken: begin Inc(nNotTaken); if verbose then Writeln('  not taken    ', name); TsvLine(name, Length(a), Length(plain), -1, 0, msA, 0); Exit; end;
  end;
  kind := r.kind;
  if r.kind = RECIPE_ZLIB then begin Inc(nKind0); Inc(bytesKind0, Length(a)); end
  else if r.kind = RECIPE_ZLIB_FLOW then begin Inc(nKind1); Inc(bytesKind1, Length(a)); end
  else if r.kind = RECIPE_ENCODER then begin Inc(nKind2); Inc(bytesKind2, Length(a)); end
  else begin Inc(nKind3); Inc(bytesKind3, Length(a)); end;
  if verbose then begin
    if r.kind = RECIPE_CORR then
      Write(Format('  kind 3: chain %d nice %d lazy %d good %d hbits %d maxDist %d flags %d symEnd %d%s  %d bytes, corrections %d',
        [r.pred.chain, r.pred.nice, r.pred.lazy, r.pred.good, r.pred.hbits, r.pred.maxDist, r.pred.flags, r.pred.symEnd,
         BoolToStr(r.raw, ' raw', ''), Length(a), Length(r.corr)]))
    else if (r.kind = RECIPE_ENCODER) and (r.encoder = ENC_ZOPFLI) then
      Write(Format('  kind 2: zopfli iterations %d flags %d bsMax %d variant %d%s  %d bytes', [r.zop.iterations, r.zop.flags,
        r.zop.bsMax, r.zop.variant, BoolToStr(r.raw, ' raw', ''), Length(a)]))
    else if (r.kind = RECIPE_ENCODER) and (r.encoder = ENC_LIBDEFLATE) then
      Write(Format('  kind 2: libdeflate level %d variant %d%s  %d bytes', [r.ldf.level, r.ldf.variant,
        BoolToStr(r.raw, ' raw', ''), Length(a)]))
    else if (r.kind = RECIPE_ENCODER) and (r.encoder = ENC_ZLIBNG) then
      Write(Format('  kind 2: zlib-ng level %d strategy %d memLevel %d wbits %d finSep %d out %d/%d runs %d variant %d%s  %d bytes',
        [r.zng.level, r.zng.strategy, r.zng.memLevel, r.zng.wbits, Ord(r.zng.finSep), r.zng.outMode, r.zng.outSize,
         Length(r.zng.runs), r.zng.variant, BoolToStr(r.raw, ' raw', ''), Length(a)]))
    else if r.kind = RECIPE_ENCODER then
      Write(Format('  kind 2: miniz flags %x variant %d%s  %d bytes', [r.mz.flags, r.mz.variant, BoolToStr(r.raw, ' raw', ''),
        Length(a)]))
    else
      Write(Format('  kind %d: level %d strategy %d memLevel %d wbits %d%s  %d bytes',
        [r.kind, r.prm.level, r.prm.strategy, r.prm.memLevel, r.prm.wbits, BoolToStr(r.raw, ' raw', ''), Length(a)]));
    if r.kind = RECIPE_ZLIB_FLOW then Write(FlowText(r));
    Writeln('  ', name);
  end;
  if not RecipeValid(r) then begin Fail('recipe not valid: ' + name); Exit; end;
  { kind 0: as codec stream version 2 writes it, and read back }
  if r.kind = RECIPE_ZLIB then begin
    rb := RecipeBytesV2(r);
    pos := 0;
    if (ReadRecipeV2(rb, pos, Length(a), r2) <> rrOk) or (pos <> Length(rb)) or not SameRecipe(r, r2) then begin
      Fail('recipe not read back (version 2): ' + name); Exit;
    end;
  end;
  { any kind in RecipeBytes' format }
  rb := RecipeBytes(r);
  HashRecipe(rb);
  pos := 0;
  if (ReadRecipe(rb, pos, Length(plain), Length(a), r2) <> rrOk) or (pos <> Length(rb)) or not SameRecipe(r, r2) then begin
    Fail('recipe not read back: ' + name); Exit;
  end;
  t0 := Now;
  if not Rebuild(plain, r2, back, 1) or not Same(back, a) then begin Fail('rebuild differs: ' + name); Exit; end;
  msR := MilliSecondsBetween(Now, t0);
  if r.kind = RECIPE_CORR then Inc(recipeKind3, Length(rb));
  TsvLine(name, Length(a), Length(plain), r.kind, Length(rb), msA, msR);
  if diffc and (r.kind = RECIPE_CORR) then CheckOtherCode(a, framing, r, name);
  { (libdeflate's is C only: libdeflate itself is the reference) }
  if diffc and (r.kind = RECIPE_ENCODER) and (r.encoder = ENC_MINIZ) then CheckOtherMiniz(a, framing, r, name);
  if r.kind = RECIPE_CORR then Exit;   { (one thread: segments are kind 0's) }
  { cut into segments (ppazlib's parallel rebuild) on 4 threads: the same }
  saveMin := ppazlib.PAR_MIN_BYTES; saveSeg := ppazlib.PAR_SEG_MIN;
  ppazlib.PAR_MIN_BYTES := 512; ppazlib.PAR_SEG_MIN := 128;
  try
    if not Rebuild(plain, r2, back, 4) or not Same(back, a) then Fail('rebuild on 4 threads differs: ' + name);
  finally
    ppazlib.PAR_MIN_BYTES := saveMin; ppazlib.PAR_SEG_MIN := saveSeg;
  end;
end;

{ ppacodec.Compress and maxVersion. By default a file is written in the
  oldest stream version that holds its images' recipes: 2 when each is
  kind 0, 3 when one is of kind 1 or 3 (or 2, miniz), 4 when one is kind
  2's libdeflate. With maxVersion 2 (ppa1's) it is version 2, and the very
  stream of the default when that is version 2; with maxVersion 3 (what
  0.3.0 reads) version 3 at most, and the default's stream when that is not
  version 4. A version 4 stream turned into a version 3 one (its first
  byte) is refused: libdeflate's recipe is not one version 3 holds. Version
  7 when an image of 16-bit samples takes the slow model (its 16-bit model
  is version 7's, as an image of 8 bits with the slow model takes its
  expected bytes) or the Adam7 model: with maxVersion 6, version 6 at most
  (the version the recipes need: what -minv3 to -minv6 count),
  and a version 7 stream read as version 6 does not give the file. Version
  8 when an interlaced image of 8 or 16 bits is coded flat: with maxVersion
  7, version 7 at most, the same stream as the default's when that is not
  version 8, and a version 8 stream read as version 7 does not give the
  file. Version 9 when the file's only palette has more than 16 colours:
  with maxVersion 8, version 8 at most, the same stream as the default's
  when that is not version 9, and a version 9 stream read as version 8
  does not give the file. Each stream, verified as it is made,
  decompresses to the file. }
procedure CheckCodec(const d: TBytes; const name: string);
var s0, s2, s3, s4, s5, s6, s7, s8, s8m, back: TBytes; why: string; stats: TCodecStats; t0, t2, t3, t4, t5, t6, t7, t8: Boolean;
begin
  t0 := Compress(d, s0, why, stats, True, 1);
  t7 := Compress(d, s7, why, stats, True, 1, -1, 7);
  if t0 <> t7 then Fail('Compress takes the file with maxVersion 7 and not by default: ' + name);
  if t7 and not (s7[0] in [2, 3, 4, 5, 6, 7]) then Fail('Compress with maxVersion 7 wrote another version: ' + name);
  if t0 and (s0[0] <= 7) and not Same(s0, s7) then Fail('a version 2 to 7 stream differs with maxVersion 7: ' + name);
  t8 := Compress(d, s8m, why, stats, True, 1, -1, 8);
  if t0 <> t8 then Fail('Compress takes the file with maxVersion 8 and not by default: ' + name);
  if t8 and not (s8m[0] in [2, 3, 4, 5, 6, 7, 8]) then Fail('Compress with maxVersion 8 wrote another version: ' + name);
  if t0 and (s0[0] <= 8) and not Same(s0, s8m) then Fail('a version 2 to 8 stream differs with maxVersion 8: ' + name);
  t2 := Compress(d, s2, why, stats, True, 1, -1, 2);
  t3 := Compress(d, s3, why, stats, True, 1, -1, 3);
  t4 := Compress(d, s4, why, stats, True, 1, -1, 4);
  t5 := Compress(d, s5, why, stats, True, 1, -1, 5);
  t6 := Compress(d, s6, why, stats, True, 1, -1, 6);
  if (t0 <> t2) or (t0 <> t3) or (t0 <> t4) or (t0 <> t5) or (t0 <> t6) then
    Fail('Compress takes the file with one maxVersion and not another: ' + name);
  if t6 and not (s6[0] in [2, 3, 4, 5, 6]) then Fail('Compress with maxVersion 6 wrote another version: ' + name);
  if t0 and (s0[0] <= 6) and not Same(s0, s6) then Fail('a version 2 to 6 stream differs with maxVersion 6: ' + name);
  if t5 and not (s5[0] in [2, 3, 4, 5]) then Fail('Compress with maxVersion 5 wrote another version: ' + name);
  if t0 and (s0[0] <= 5) and not Same(s0, s5) then Fail('a version 2 to 5 stream differs with maxVersion 5: ' + name);
  if t4 and not (s4[0] in [2, 3, 4]) then Fail('Compress with maxVersion 4 wrote another version: ' + name);
  if t0 and (s0[0] <= 4) and not Same(s0, s4) then Fail('a version 2 to 4 stream differs with maxVersion 4: ' + name);
  if t2 and (s2[0] <> 2) then Fail('Compress with maxVersion 2 wrote another version: ' + name);
  if t3 and not (s3[0] in [2, 3]) then Fail('Compress with maxVersion 3 wrote another version: ' + name);
  if t0 and not (s0[0] in [2, 3, 4, 5, 6, 7, 8, 9]) then Fail('Compress wrote a version other than 2 to 9: ' + name);
  if t0 and (s0[0] = 2) and not Same(s0, s2) then Fail('a version 2 stream differs with maxVersion 2: ' + name);
  if t0 and (s0[0] <= 3) and not Same(s0, s3) then Fail('a version 2 or 3 stream differs with maxVersion 3: ' + name);
  if t0 then begin
    if t6 then Inc(nCodecV[s6[0]]);
    if s0[0] >= 7 then Inc(nCodec7);
    if s0[0] = 8 then begin
      Inc(nCodec8);
      if not Decompress(s7, Length(d), back, why) or not Same(back, d) then Fail('the version 7 stream does not come back: ' + name);
      s8 := Copy(s0, 0, Length(s0));
      s8[0] := 7;
      if Decompress(s8, Length(d), back, why) and Same(back, d) then Fail('a version 8 stream read as version 7 gives the file: ' + name);
    end;
    if s0[0] = 9 then begin
      if not Decompress(s8m, Length(d), back, why) or not Same(back, d) then Fail('the version 8 stream does not come back: ' + name);
      s8 := Copy(s0, 0, Length(s0));
      s8[0] := 8;
      if Decompress(s8, Length(d), back, why) and Same(back, d) then Fail('a version 9 stream read as version 8 gives the file: ' + name);
    end;
    if not Decompress(s0, Length(d), back, why) or not Same(back, d) then Fail('the default stream does not come back: ' + name);
    if not Decompress(s2, Length(d), back, why) or not Same(back, d) then Fail('the version 2 stream does not come back: ' + name);
    if not Decompress(s3, Length(d), back, why) or not Same(back, d) then Fail('the version 3 stream does not come back: ' + name);
    if not Decompress(s4, Length(d), back, why) or not Same(back, d) then Fail('the version 4 stream does not come back: ' + name);
    if not Decompress(s5, Length(d), back, why) or not Same(back, d) then Fail('the version 5 stream does not come back: ' + name);
    if not Decompress(s6, Length(d), back, why) or not Same(back, d) then Fail('the version 6 stream does not come back: ' + name);
    if s7[0] = 7 then begin
      s6 := Copy(s7, 0, Length(s7));
      s6[0] := 6;
      if Decompress(s6, Length(d), back, why) and Same(back, d) then Fail('a version 7 stream read as version 6 gives the file: ' + name);
    end;
    if s0[0] = 5 then begin
      s4 := Copy(s0, 0, Length(s0));
      s4[0] := 4;
      if Decompress(s4, Length(d), back, why) then Fail('a version 5 stream read as version 4: ' + name);
    end;
    if s0[0] = 6 then begin
      s5 := Copy(s0, 0, Length(s0));
      s5[0] := 5;
      if Decompress(s5, Length(d), back, why) then Fail('a version 6 stream read as version 5: ' + name);
    end;
    if s0[0] = 4 then begin
      s3 := Copy(s0, 0, Length(s0));
      s3[0] := 3;
      if Decompress(s3, Length(d), back, why) then Fail('a version 4 stream read as version 3: ' + name);
    end;
  end;
  { ppa1's call (the zpaq-std plugin): version 2 }
  t2 := Compress(d, s2, why, stats, False, 1, MODE_STATIC, 2);
  if t2 and (s2[0] <> 2) then Fail('Compress (MODE_STATIC) with maxVersion 2 wrote another version: ' + name);
  if Compress(d, s2, why, stats, False, 1, -1, 1) or (s2 <> nil) then Fail('maxVersion 1 not refused: ' + name);
  if Compress(d, s2, why, stats, False, 1, -1, STREAM_VERSION + 1) then Fail('a maxVersion past STREAM_VERSION not refused: ' + name);
end;

{ ---------------------------------------------------------------- golden vectors }

procedure WriteBytes(const f: string; const b: TBytes); var st: TFileStream;
begin st := TFileStream.Create(f, fmCreate); try if Length(b) > 0 then st.WriteBuffer(b[0], Length(b)); finally st.Free; end; end;

{ tests/recipes: each deflate stream (NAME.raw bare, NAME.zlib zlib-framed)
  beside the recipe PPA's encoder made of it (NAME.recipe, RecipeBytes).
  -golden: each recipe, read back for the bytes its stream holds, must give
  that stream bit for bit, on 1 thread and in segments on 4, and write the
  same bytes again: what freezes a published recipe format, on every
  platform, C and Pascal. The encoder's own recipe is counted (it may
  change from release to release; what a recipe gives may not).
  -writegolden: make each stream's recipe (once per format, then committed). }
{ the runs a golden vector's name gives after -rows: SIZExCOUNT, joined by _ }
function NameRows(const base: string): TZngRuns;
var spec, t: string; k, x: Integer;
begin
  Result := nil;
  spec := Copy(base, Pos('-rows', base) + 5, MaxInt);
  while spec <> '' do begin
    k := Pos('_', spec);
    if k = 0 then begin t := spec; spec := ''; end
    else begin t := Copy(spec, 1, k - 1); Delete(spec, 1, k); end;
    x := Pos('x', t);
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].size := StrToInt(Copy(t, 1, x - 1));
    Result[High(Result)].count := StrToInt(Copy(t, x + 1, MaxInt));
  end;
end;

procedure Golden(const dir: string; write: Boolean; minimum: Integer);
var
  files: TStringList; sr: TSearchRec; i: Integer; name, base, ext: string;
  a, plain, rb, rb2, back: TBytes; z: TZStream; r: TDeflRecipe; pos: SizeInt;
  st: TDeflStatus; framing: TDeflFraming; n, nSame: Integer; kinds: array[0..RECIPE_KIND_LAST] of Integer;
  saveMin, saveSeg: SizeInt;

  { recipes no encoder made: a kind-3 recipe of the set with one predictor
    field changed (each tree builder, symEnd, the filters, the search), and
    the stream its rebuild gives (the same bytes, other deflate data): the
    decoder's paths the encoders here do not choose, frozen as well }
  procedure Crafts;
  const
    BASES: array[0..1] of string = ('rgba8-zopfli', 'drawing-ldf9');
    NV = 12;
    SUF: array[0..NV - 1] of string = ('tree0', 'tree1', 'tree2', 'tree3', 'tree4', 'symend300', 'filtered', 'toofar',
      'longest-lazy', 'greedy', 'chain1-hbits8', 'maxdist999');
  var b, v: Integer; r0, r1: TDeflRecipe; mf: TextFile; nm: string;
  begin
    AssignFile(mf, dir + '/MANIFEST.tsv'); Append(mf);
    for b := 0 to High(BASES) do begin
      a := ReadFile(dir + '/' + BASES[b] + '.raw');
      if not Parse(a, dfRaw, MAX_PLAIN, z).Ok then begin Fail('golden: ' + BASES[b]); Continue; end;
      plain := z.plain;
      if (Analyze(a, dfRaw, MAX_PLAIN, plain, r0) <> dsOk) or (r0.kind <> RECIPE_CORR) then begin
        Fail('golden: not kind 3: ' + BASES[b]); Continue;
      end;
      for v := 0 to NV - 1 do begin
        r1 := r0;
        with r1.pred do
          case v of
            0..4: tree := v;
            5: symEnd := 300;
            6: flags := flags xor PF_FILTERED;
            7: flags := flags xor PF_TOOFAR;
            8: begin flags := flags or PF_LONGEST; lazy := 32; end;
            9: begin flags := flags and not PF_LONGEST; lazy := 0; end;
            10: begin chain := 1; hbits := 8; end;
            11: maxDist := 999;
          end;
        if not RecipeValid(r1) or not Rebuild(plain, r1, back) then Continue;
        nm := BASES[b] + '~' + SUF[v];
        WriteBytes(dir + '/' + nm + '.raw', back);
        WriteBytes(dir + '/' + nm + '.recipe', RecipeBytes(r1));
        Writeln(mf, Format('%s.raw'#9'(%s.raw''s bytes)'#9'%d'#9'%d'#9'crafted: %s.raw''s recipe with %s, and its rebuild',
          [nm, BASES[b], Length(plain), Length(back), BASES[b], SUF[v]]));
        Inc(n); Inc(kinds[RECIPE_CORR]);
        Writeln(Format('%-36s kind 3 (crafted), %d bytes', [nm + '.raw', Length(back)]));
      end;
    end;
    CloseFile(mf);
  end;

begin
  files := TStringList.Create; files.Sorted := True;
  if FindFirst(dir + '/*', faAnyFile, sr) = 0 then begin
    repeat
      ext := ExtractFileExt(sr.Name);
      if ((sr.Attr and faDirectory) = 0) and ((ext = '.raw') or (ext = '.zlib')) then files.Add(sr.Name);
    until FindNext(sr) <> 0;
    FindClose(sr);
  end;
  n := 0; nSame := 0; FillChar(kinds, SizeOf(kinds), 0);
  for i := 0 to files.Count - 1 do begin
    name := files[i]; ext := ExtractFileExt(name); base := ChangeFileExt(name, '');
    if ext = '.raw' then framing := dfRaw else framing := dfZlib;
    a := ReadFile(dir + '/' + name);
    if not Parse(a, framing, MAX_PLAIN, z).Ok then begin Fail('golden: not a deflate stream: ' + name); Continue; end;
    plain := z.plain;
    { a vector is never made again: only a stream without one gets its recipe }
    if write and FileExists(dir + '/' + base + '.recipe') then Continue;
    if write then begin
      { a stream of libpng's feed: its rows in its name, as the codec
        gives zlib-ng's search an image's rows }
      if System.Pos('-rows', base) > 0 then begin
        st := FindRecipe(a, z, r, RECIPE_KIND_LAST, 1, ENC_LAST, AnalyzeZopMax, ZOPV_LAST, NameRows(base));
        plain := z.plain;
      end else
        st := Analyze(a, framing, MAX_PLAIN, plain, r);
      if st <> dsOk then begin Fail('golden: no recipe: ' + name); Continue; end;
      rb := RecipeBytes(r);
      WriteBytes(dir + '/' + base + '.recipe', rb);
      Inc(kinds[r.kind]); Inc(n);
      Writeln(Format('%-36s kind %d, %d recipe bytes', [name, r.kind, Length(rb)]));
      Continue;
    end;
    if not FileExists(dir + '/' + base + '.recipe') then begin Fail('golden: no .recipe for ' + name); Continue; end;
    rb := ReadFile(dir + '/' + base + '.recipe');
    pos := 0;
    if (ReadRecipe(rb, pos, Length(plain), Length(a), r) <> rrOk) or (pos <> Length(rb)) then begin
      Fail('golden: recipe not read: ' + base + '.recipe'); Continue;
    end;
    Inc(n); Inc(kinds[r.kind]);
    if not Rebuild(plain, r, back) or not Same(back, a) then Fail('golden: the recipe does not give its stream: ' + name);
    saveMin := ppazlib.PAR_MIN_BYTES; saveSeg := ppazlib.PAR_SEG_MIN;
    ppazlib.PAR_MIN_BYTES := 512; ppazlib.PAR_SEG_MIN := 128;
    try
      if not Rebuild(plain, r, back, 4) or not Same(back, a) then Fail('golden: on 4 threads the recipe does not give its stream: ' + name);
    finally
      ppazlib.PAR_MIN_BYTES := saveMin; ppazlib.PAR_SEG_MIN := saveSeg;
    end;
    rb2 := RecipeBytes(r);
    if not Same(rb2, rb) then Fail('golden: the recipe read back is written otherwise: ' + base + '.recipe');
    { the encoder today (with the rows a libpng-fed stream's name gives) }
    if System.Pos('-rows', base) > 0 then begin
      if (FindRecipe(a, z, r, RECIPE_KIND_LAST, 1, ENC_LAST, AnalyzeZopMax, ZOPV_LAST, NameRows(base)) = dsOk) and
        Same(RecipeBytes(r), rb) then Inc(nSame);
    end else if (Analyze(a, framing, MAX_PLAIN, plain, r) = dsOk) and Same(RecipeBytes(r), rb) then Inc(nSame);
  end;
  files.Free;
  if write and not FileExists(dir + '/rgba8-zopfli~tree0.recipe') then Crafts;
  if n < minimum then Fail(Format('golden: %d vectors < minimum %d', [n, minimum]));
  if write then Writeln(Format('%d recipes written: %d kind 0, %d kind 1, %d kind 2, %d kind 3; %d failures',
    [n, kinds[0], kinds[1], kinds[2], kinds[3], failures]))
  else Writeln(Format('golden: %d recipes (%d kind 0, %d kind 1, %d kind 2, %d kind 3) give their streams back, on 1 and 4 ' +
    'threads, and are written the same; the encoder makes %d of them again; %d failures',
    [n, kinds[0], kinds[1], kinds[2], kinds[3], nSame, failures]));
end;

{ ---------------------------------------------------------------- crafted cases }

var samples: array of TBytes;   { image streams with a kind-0 recipe, for the crafted cases }

procedure Ev(var f: TZlibFlow; pos: SizeInt; kind: Byte; lv: Byte = 0; sg: Byte = 0);
begin
  SetLength(f.events, Length(f.events) + 1);
  f.events[High(f.events)].pos := pos; f.events[High(f.events)].kind := kind;
  f.events[High(f.events)].level := lv; f.events[High(f.events)].strategy := sg;
end;

{ streams zlib's emulation makes with flushes and parameter changes, in
  each zlib version: Analyze must give each back (kind 1, or kind 0 where
  the flow happens to change nothing) }
procedure CraftedFlows;
var k, v, j, kind: Integer; z: TZStream; plain, a: TBytes; prm: TZlibParams; f: TZlibFlow; e: TZStream;
  n: SizeInt; good: SizeInt; st: TDeflStatus; made: Integer;
begin
  made := 0;
  for k := 0 to High(samples) do begin
    if not Parse(samples[k], dfAuto, MAX_PLAIN, z).Ok then Continue;
    { the first 64 KB of its bytes are enough (and keep it quick) }
    plain := Copy(z.plain, 0, 1 shl 16); n := Length(plain);
    if n < 2000 then Continue;
    for v := ZV_NEW to ZV_LAST do
      for j := 0 to 5 do begin
        prm.level := 6; prm.strategy := Z_DEFAULT_STRATEGY; prm.memLevel := 8; prm.wbits := 15;
        f := Default(TZlibFlow); f.variant := v;
        case j of
          0: begin Ev(f, n div 4, ZE_SYNC); Ev(f, n div 2, ZE_SYNC); Ev(f, 3 * n div 4, ZE_SYNC); end;
          1: begin prm.level := 9; Ev(f, n div 3, ZE_FULL); Ev(f, 2 * n div 3, ZE_SYNC); end;
          2: begin prm.level := 1; prm.memLevel := 7; Ev(f, n div 5, ZE_PARTIAL); Ev(f, n div 5 + 7, ZE_PARTIAL);
               Ev(f, n div 2, ZE_PARTIAL); Ev(f, n div 2 + 20, ZE_PARTIAL); end;
          3: begin Ev(f, 0, ZE_SYNC); Ev(f, n div 2, ZE_BLOCK); Ev(f, n div 2, ZE_PARAMS, 1, Z_DEFAULT_STRATEGY); end;
          4: begin prm.level := 9; Ev(f, n div 3, ZE_BLOCK); Ev(f, n div 3, ZE_PARAMS, 9, Z_FILTERED);
               Ev(f, 2 * n div 3, ZE_SYNC); Ev(f, 2 * n div 3, ZE_PARAMS, 4, Z_DEFAULT_STRATEGY); end;
          5: begin Ev(f, n div 3, ZE_PARTIAL); Ev(f, n div 3, ZE_SYNC); Ev(f, n - 1, ZE_FULL); Ev(f, n, ZE_SYNC); end;
        end;
        if not ZlibFlowValid(f, prm, n) then begin Fail(Format('crafted flow %d not valid', [j])); Continue; end;
        ZlibChoicesFlow(plain, prm, f, nil, e, good);
        e.raw := z.raw; e.header := z.header; e.adlerOk := z.adlerOk; e.endPad := 0; e.tail := nil;
        if e.raw then e.adlerOk := False;
        a := Encode(e);
        st := CheckStream(a, dfAuto, Format('crafted: flow %d zlib %d sample %d', [j, v, k]), kind);
        if st <> dsOk then Fail(Format('crafted flow %d (zlib flushes %d) of sample %d: not taken', [j, v, k]));
        Inc(made);
      end;
    if made >= 36 then Break;
  end;
  if (Length(samples) > 0) and (made = 0) then Fail('no crafted flow was made');
end;

{ zlib built with TOO_FAR = 32767 (pngcrush's): on each sample's bytes,
  the stream deflate_slow makes when it keeps a match of 3 however far (no
  flush), where that is not zlib's own, must come back as kind 1 with
  ZV_NO_TOO_FAR (kind 0 cannot say it) }
procedure TooFarFlows;
var a, back, plain: TBytes; i, j, k: SizeInt; kind: Integer; prm: TZlibParams; f: TZlibFlow; z, e, e2: TZStream;
  good: SizeInt; r: TDeflRecipe; st: TDeflStatus; sameToks: Boolean; made: Integer;
begin
  made := 0;
  for k := 0 to High(samples) do begin
    if not Parse(samples[k], dfAuto, MAX_PLAIN, z).Ok then Continue;
    plain := Copy(z.plain, 0, 1 shl 16);
    for j := 0 to 1 do begin
      prm.level := 6 + 3 * j; prm.strategy := Z_DEFAULT_STRATEGY; prm.memLevel := 8 + j; prm.wbits := 15;
      f := Default(TZlibFlow); f.variant := ZV_NEW or ZV_NO_TOO_FAR;
      ZlibChoicesFlow(plain, prm, f, nil, e, good);
      f.variant := ZV_NEW;
      ZlibChoicesFlow(plain, prm, f, nil, e2, good);
      sameToks := Length(e.tokLen) = Length(e2.tokLen);
      if sameToks then for i := 0 to High(e.tokLen) do if e.tokLen[i] <> e2.tokLen[i] then sameToks := False;
      if sameToks then Continue;
      e.raw := z.raw; e.header := z.header; e.adlerOk := z.adlerOk and not z.raw; e.endPad := 0; e.tail := nil;
      a := Encode(e);
      st := CheckStream(a, dfAuto, Format('crafted: TOO_FAR 32767, level %d, sample %d', [prm.level, k]), kind);
      if (st <> dsOk) or (kind <> RECIPE_ZLIB_FLOW) then
        Fail(Format('crafted TOO_FAR, level %d, sample %d: not kind 1 (kind %d)', [prm.level, k, kind]))
      else begin
        st := Analyze(a, dfAuto, MAX_PLAIN, back, r, RECIPE_ZLIB_FLOW);
        if (st <> dsOk) or (r.flow.variant and ZV_NO_TOO_FAR = 0) then Fail('crafted TOO_FAR: not ZV_NO_TOO_FAR');
      end;
      Inc(made);
    end;
    if made >= 4 then Break;
  end;
  { (samples with no match of 3 past 4096 make none: not a failure) }
  if verbose and (made = 0) then Writeln('  no crafted TOO_FAR stream: the samples have no match of 3 past 4096');
end;

{ a change of loop after a flush (deflate_fast or deflate_rle, then a
  filtered deflate_slow: it starts with prev_length 0, where zlib's
  longest_match wants the byte before each candidate the same as the byte
  before the scan): the C loop and the Pascal reference must make the
  same choices, at many places in each sample }
procedure LoopSwitchFlows;
var k, v, j, i: Integer; z, ec, ep: TZStream; plain: TBytes; prm: TZlibParams; f: TZlibFlow; n, q, good: SizeInt;
  was: Boolean; made: Integer;
begin
  made := 0;
  was := UseZlibC;
  for k := 0 to High(samples) do begin
    if k >= 4 then Break;
    if not Parse(samples[k], dfAuto, MAX_PLAIN, z).Ok then Continue;
    plain := Copy(z.plain, 0, 1 shl 16); n := Length(plain);
    if n < 2000 then Continue;
    for v := ZV_NEW to ZV_LAST do
      for j := 0 to 3 do
        for i := 1 to 8 do begin
          q := n * i div 9;
          prm.memLevel := 8; prm.wbits := 15;
          f := Default(TZlibFlow); f.variant := v;
          case j of
            0: begin prm.level := 1; prm.strategy := Z_DEFAULT_STRATEGY; Ev(f, q, ZE_BLOCK); Ev(f, q, ZE_PARAMS, 9, Z_FILTERED); end;
            1: begin prm.level := 6; prm.strategy := Z_RLE; Ev(f, q, ZE_SYNC); Ev(f, q, ZE_PARAMS, 6, Z_FILTERED); end;
            2: begin prm.level := 2; prm.strategy := Z_DEFAULT_STRATEGY; Ev(f, q, ZE_FULL); Ev(f, q, ZE_PARAMS, 8, Z_FILTERED); end;
            3: begin prm.level := 3; prm.strategy := Z_HUFFMAN_ONLY; Ev(f, q div 2, ZE_PARTIAL); Ev(f, q div 2, ZE_PARAMS, 3, 0);
                 Ev(f, q, ZE_SYNC); Ev(f, q, ZE_PARAMS, 9, Z_FILTERED); end;
          end;
          if not ZlibFlowValid(f, prm, n) then begin Fail(Format('loop switch flow %d not valid', [j])); Continue; end;
          try
            UseZlibC := True; ZlibChoicesFlow(plain, prm, f, nil, ec, good);
            UseZlibC := False; ZlibChoicesFlow(plain, prm, f, nil, ep, good);
          finally
            UseZlibC := was;
          end;
          if (Length(ec.tokLen) <> Length(ep.tokLen)) or (Length(ec.blocks) <> Length(ep.blocks)) or
             ((Length(ec.tokLen) > 0) and (not CompareMem(@ec.tokLen[0], @ep.tokLen[0], Length(ec.tokLen) * 2) or
              not CompareMem(@ec.tokVal[0], @ep.tokVal[0], Length(ec.tokVal) * 2))) then
            Fail(Format('loop switch flow %d (zlib flushes %d) at %d of sample %d: C and Pascal differ', [j, v, q, k]));
          Inc(made);
        end;
  end;
  if (Length(samples) > 0) and (made = 0) then Fail('no loop switch flow was made');
end;

{ kind-1 recipes damaged: each cut, each value of the first bytes;
  flows out of order, past the bytes, a loop changed without a flush, too
  many events: refused, or read and rebuilt without raising }
procedure DamagedFlows;
var z: TZStream; plain, rb, a, back: TBytes; r, r2: TDeflRecipe; n, pos: SizeInt; i, v: Integer; rr: TRecipeRead;
begin
  if Length(samples) = 0 then Exit;
  if not Parse(samples[0], dfAuto, MAX_PLAIN, z).Ok then Exit;
  { 4 KB of its bytes: every damaged recipe is rebuilt }
  plain := Copy(z.plain, 0, 4096); n := Length(plain);
  if n < 64 then Exit;
  r := Default(TDeflRecipe);
  r.kind := RECIPE_ZLIB_FLOW; r.prm.level := 6; r.prm.strategy := 0; r.prm.memLevel := 8; r.prm.wbits := 15;
  r.raw := True; r.tail := TBytes.Create(1, 2);
  Ev(r.flow, n div 3, ZE_SYNC); Ev(r.flow, n div 3, ZE_PARAMS, 2, 0); Ev(r.flow, n div 2, ZE_PARTIAL);
  Ev(r.flow, n div 2, ZE_BLOCK); Ev(r.flow, n div 2, ZE_PARAMS, 9, Z_FILTERED); Ev(r.flow, n, ZE_FULL);
  rb := RecipeBytes(r);
  pos := 0;
  if (ReadRecipe(rb, pos, n, 100, r2) <> rrOk) or not SameRecipe(r, r2) then Fail('a kind-1 recipe not read back');
  if not Rebuild(plain, r, back) then Fail('a kind-1 recipe not rebuilt');
  for i := 0 to Length(rb) - 1 do begin
    pos := 0;
    if ReadRecipe(Copy(rb, 0, i), pos, n, 100, r2) = rrOk then Fail('a cut kind-1 recipe was read: ' + IntToStr(i));
  end;
  pos := 0;
  if ReadRecipe(rb, pos, n div 3 - 1, 100, r2) = rrOk then Fail('a kind-1 recipe past its bytes was read');
  for i := 0 to Length(rb) - 1 do
    for v := 0 to 255 do begin
      a := Copy(rb, 0, Length(rb));
      a[i] := v;
      pos := 0;
      try
        rr := ReadRecipe(a, pos, n, 100, r2);
        if (rr = rrOk) and (not RecipeValid(r2) or not ZlibFlowValid(r2.flow, r2.prm, n)) then Fail('a kind-1 recipe read out of range');
        if rr = rrOk then Rebuild(plain, r2, back);
      except
        on e: Exception do Fail('damaged kind-1 recipe raised ' + e.ClassName);
      end;
    end;
  { a count of events no bytes hold: refused before it is kept }
  a := TBytes.Create(RECIPE_FORMAT, RECIPE_ZLIB_FLOW, 6, 0, 8, 15, 0, $FF, $FF, $FF, $FF, $07);
  pos := 0;
  if ReadRecipe(a, pos, MAX_PLAIN, 100, r2) = rrOk then Fail('a kind-1 recipe of 2^31 events was read');
  { flows Rebuild must refuse }
  r2 := r; r2.flow.events := Copy(r.flow.events, 0, Length(r.flow.events));
  r2.flow.events[0].pos := n div 2 + 1;
  if Rebuild(plain, r2, back) then Fail('events out of order rebuilt');
  { the writer says so, never writes it (a caller's bug) }
  try RecipeBytes(r2); Fail('RecipeBytes wrote a flow out of order'); except on e: Exception do ; end;
  r2.flow.events[0].pos := n div 3; r2.flow.variant := ZV_LAST + 1;
  try RecipeBytes(r2); Fail('RecipeBytes wrote an unknown variant'); except on e: Exception do ; end;
  r2 := r; r2.flow.events := Copy(r.flow.events, 0, Length(r.flow.events));
  r2.flow.events[High(r2.flow.events)].pos := n + 1;
  if Rebuild(plain, r2, back) then Fail('an event past the bytes rebuilt');
  r2 := r; r2.flow.events := nil; Ev(r2.flow, n div 2, ZE_PARAMS, 1, 0);
  if Rebuild(plain, r2, back) then Fail('deflate_slow to deflate_fast without a flush rebuilt');
  r2 := r; r2.flow.events := nil; Ev(r2.flow, n div 2, ZE_PARAMS, 6, Z_RLE);
  if Rebuild(plain, r2, back) then Fail('a strategy change without a flush rebuilt');
  r2 := r; r2.flow.events := nil; Ev(r2.flow, n div 2, ZE_PARAMS, 9, 0);
  if not Rebuild(plain, r2, back) then Fail('a level change of the same loop not rebuilt');
  r2 := r; r2.flow.variant := ZV_LAST + 1;
  if Rebuild(plain, r2, back) then Fail('an unknown zlib version rebuilt');
  r2 := r; r2.flow.variant := 8;
  if Rebuild(plain, r2, back) then Fail('an unknown variant flag rebuilt');
  r2 := r; r2.flow.variant := ZV_LAST or ZV_NO_TOO_FAR;
  if not Rebuild(plain, r2, back) then Fail('zlib built with TOO_FAR 32767 not rebuilt');
  r2 := r; r2.flow.events := Copy(r.flow.events, 0, Length(r.flow.events)); r2.flow.events[1].level := 0;
  if Rebuild(plain, r2, back) then Fail('a level 0 change rebuilt');
  r2 := r; r2.flow.events := Copy(r.flow.events, 0, Length(r.flow.events)); r2.flow.events[0].kind := 6;
  if Rebuild(plain, r2, back) then Fail('an unknown event rebuilt');
  r2 := r; r2.kind := RECIPE_ZLIB;
  if Rebuild(plain, r2, back) then Fail('a kind-0 recipe with events rebuilt');
  { at one position: a partial, a sync, a full flush and a change at most }
  r2 := r; r2.flow.events := nil;
  Ev(r2.flow, 10, ZE_PARTIAL); Ev(r2.flow, 10, ZE_SYNC); Ev(r2.flow, 10, ZE_FULL); Ev(r2.flow, 10, ZE_PARAMS, 1, 0);
  if not Rebuild(plain, r2, back) then Fail('four events at one position not rebuilt');
  Ev(r2.flow, 10, ZE_SYNC);
  if Rebuild(plain, r2, back) then Fail('five events at one position rebuilt');
end;

{ ---------------------------------------------------------------- kind 3 }

{ whether stream (bare deflate, or after its 2 header bytes when not raw)
  is one ppadeflate reads and holds plain: what a rebuild gives, whatever
  the recipe, must be }
function HoldsPlain(const stream, plain: TBytes; raw: Boolean): Boolean;
var z: TZStream;
begin
  if raw then Result := Parse(stream, dfRaw, MAX_PLAIN, z).Ok and Same(z.plain, plain)
  else Result := (Length(stream) > 2) and Parse(Copy(stream, 2, Length(stream)), dfRaw, MAX_PLAIN, z).Ok and Same(z.plain, plain);
end;

{ a kind-3 recipe damaged: every cut refused; every value of each byte
  (all of them for the first 24, a few for the rest) read and rebuilt, or
  refused, never raised on; corrections of random bytes on 64 KB of
  bytes, with each predictor: rebuilt or refused, never raised on }
procedure DamagedCorr(const a: TBytes);
var plain, rb, x, back, big: TBytes; r, r2: TDeflRecipe; i, v, k, nOk: Integer; pos: SizeInt; rr: TRecipeRead;
  z: TZStream; seed: LongWord;
begin
  if Analyze(a, dfRaw, MAX_PLAIN, plain, r) <> dsOk then begin Fail('damaged kind 3: no recipe'); Exit; end;
  if r.kind <> RECIPE_CORR then begin Fail('damaged kind 3: not kind 3'); Exit; end;
  rb := RecipeBytes(r);
  for i := 0 to Length(rb) - 1 do begin
    pos := 0;
    if ReadRecipe(Copy(rb, 0, i), pos, Length(plain), 100, r2) = rrOk then
      Fail(Format('a cut kind-3 recipe was read: %d of %d, corrections %d', [i, Length(rb), Length(r.corr)]));
  end;
  nOk := 0;
  for i := 0 to Length(rb) - 1 do
    for v := 0 to 255 do begin
      if (i >= 24) and (v mod 37 <> 0) then Continue;
      x := Copy(rb, 0, Length(rb));
      x[i] := v;
      pos := 0;
      try
        rr := ReadRecipe(x, pos, Length(plain), 100, r2);
        if (rr = rrOk) and not RecipeValid(r2) then Fail('a kind-3 recipe read out of range');
        if (rr = rrOk) and Rebuild(plain, r2, back) then begin
          Inc(nOk);
          if not HoldsPlain(back, plain, r2.raw) then Fail('a damaged kind-3 recipe rebuilt a stream of other bytes at ' + IntToStr(i));
        end;
      except
        on e: Exception do Fail('damaged kind-3 recipe raised ' + e.ClassName + ' at ' + IntToStr(i));
      end;
    end;
  if nOk = 0 then Fail('no damaged kind-3 recipe was rebuilt');
  { random corrections: on the first sample's bytes, or the stored stream's }
  big := plain;
  if (Length(samples) > 0) and Parse(samples[0], dfAuto, MAX_PLAIN, z).Ok then big := Copy(z.plain, 0, 1 shl 16);
  seed := 12345;
  for k := 0 to 199 do begin
    r2 := r;
    r2.corr := nil; SetLength(r2.corr, 1 + k mod 64);
    for i := 0 to High(r2.corr) do begin
      {$push}{$Q-}{$R-}
      seed := seed * 1103515245 + 12345;
      {$pop}
      r2.corr[i] := Byte(seed shr 16);
    end;
    r2.pred.lazy := (k mod 3) * 32;
    r2.pred.chain := 1 + (k * 37) mod PRED_MAX_CHAIN;
    r2.pred.symEnd := (k mod 5) * 100;
    r2.pred.hbits := 8 + k mod 9;
    r2.pred.tree := k mod (PRED_TREE_LAST + 1);
    r2.pred.flags := k mod (PF_ALL + 1);
    try
      if Rebuild(big, r2, back) and not HoldsPlain(back, big, r2.raw) then
        Fail('kind-3 random corrections rebuilt a stream of other bytes');
    except
      on e: Exception do Fail('kind-3 random corrections raised ' + e.ClassName);
    end;
  end;
end;

{ a distance past the rank walk's 4096 candidates: 4200 positions with the
  same 3 bytes, then a match (5 bytes) of the oldest; kind 3 must give it
  back, through the escape (its bits are counted) }
procedure RankEscape;
var e: TZStream; a, plain: TBytes; k, q, nT: SizeInt; kind: Integer; prm: TPredParams; corr: TBytes;
begin
  e := Default(TZStream);
  e.raw := True;
  plain := nil; SetLength(plain, 4200 * 5 + 5);
  q := 0;
  for k := 0 to 4200 do begin
    plain[q] := Ord('a'); plain[q + 1] := Ord('b'); plain[q + 2] := Ord('c');
    if k < 4200 then begin plain[q + 3] := k and 255; plain[q + 4] := k shr 8; end
    else begin plain[q + 3] := 0; plain[q + 4] := 0; end;
    Inc(q, 5);
  end;
  e.plain := plain;
  nT := 4200 * 5 + 1;
  SetLength(e.tokLen, nT); SetLength(e.tokVal, nT);
  for k := 0 to 4200 * 5 - 1 do begin e.tokLen[k] := 0; e.tokVal[k] := plain[k]; end;
  e.tokLen[nT - 1] := 5; e.tokVal[nT - 1] := 4200 * 5;
  SetLength(e.blocks, 1);
  e.blocks[0] := Default(TDeflateBlock);
  e.blocks[0].btype := btFixed; e.blocks[0].final := True; e.blocks[0].nTokens := nT;
  a := Encode(e);
  if (CheckStream(a, dfRaw, 'crafted: rank escape', kind) <> dsOk) or (kind <> RECIPE_CORR) then begin
    Fail('rank escape: no kind-3 recipe'); Exit;
  end;
  CorrChooseParams(e, prm);
  FillChar(CorrStat, SizeOf(CorrStat), 0);
  CorrStatOn := True;
  try corr := CorrEncode(e, prm); finally CorrStatOn := False; end;
  if CorrStat[6] < 15 then Fail(Format('rank escape: the distance cost %.1f bits, not escaped', [CorrStat[6]]));
end;

{ a match of 258 at distance 32768 (and as 284) past the rank walk's 4096
  candidates (8000 positions between with its first 3 bytes): the escape
  must be able to say 32768 }
procedure FarEscape;
var e: TZStream; a, plain: TBytes; k, q, nT: SizeInt; kind, v: Integer; seed: LongWord;
begin
  for v := 0 to 1 do begin
    e := Default(TZStream);
    e.raw := True;
    plain := nil; SetLength(plain, 32768 + 258);
    seed := 99;
    for k := 0 to 257 do begin
      {$push}{$Q-}{$R-} seed := seed * 1103515245 + 12345; {$pop}
      plain[k] := Byte(seed shr 16);
    end;
    q := 258;
    while q < 32768 do begin
      {$push}{$Q-}{$R-} seed := seed * 1103515245 + 12345; {$pop}
      plain[q] := plain[q mod 4];
      if q mod 4 = 3 then plain[q] := Byte(seed shr 16);
      Inc(q);
    end;
    for k := 0 to 257 do plain[32768 + k] := plain[k];
    e.plain := plain;
    nT := 32768 + 1;
    SetLength(e.tokLen, nT); SetLength(e.tokVal, nT);
    for k := 0 to 32767 do begin e.tokLen[k] := 0; e.tokVal[k] := plain[k]; end;
    if v = 0 then e.tokLen[nT - 1] := 258 else e.tokLen[nT - 1] := LEN_258_AS_284;
    e.tokVal[nT - 1] := 32768;
    SetLength(e.blocks, 1);
    e.blocks[0] := Default(TDeflateBlock);
    e.blocks[0].btype := btFixed; e.blocks[0].final := True; e.blocks[0].nTokens := nT;
    a := Encode(e);
    if (CheckStream(a, dfRaw, 'crafted: escape of 32768', kind) <> dsOk) or (kind <> RECIPE_CORR) then
      Fail(Format('escape of 32768 (%d): no kind-3 recipe', [v]));
  end;
end;

function LenSymOf(l: Integer): Integer;
const BASE: array[257..285] of Word = (3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258);
begin
  if l = LEN_258_AS_284 then Exit(284);
  if l = 258 then Exit(285);
  Result := 284;
  while BASE[Result] > l do Dec(Result);
end;

function DistSymOf(d: Integer): Integer;
const BASE: array[0..29] of Word = (1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577);
begin
  Result := 29;
  while BASE[Result] > d do Dec(Result);
end;

{ block b of e made dynamic with zlib's trees over its tokens }
procedure MakeDynamic(const e: TZStream; var b: TDeflateBlock);
var lf: array[0..285] of Integer; df: array[0..29] of Integer; t: SizeInt; fixedNoBigger: Boolean;
begin
  FillChar(lf, SizeOf(lf), 0); FillChar(df, SizeOf(df), 0);
  lf[256] := 1;
  for t := b.firstToken to b.firstToken + b.nTokens - 1 do
    if e.tokLen[t] = 0 then Inc(lf[e.tokVal[t]])
    else begin Inc(lf[LenSymOf(e.tokLen[t])]); Inc(df[DistSymOf(e.tokVal[t])]); end;
  ZlibTrees(lf, df, b, fixedNoBigger);
  b.btype := btDynamic;
end;

{ b's code lengths written again: hlit, hdist given; the run-length coding
  zlib's (rle 0), none (1), or zlib's on both trees at once (2); the
  code-length code zlib's, or flat (every symbol used 5 bits) }
procedure RewriteHeader(var b: TDeflateBlock; hlit, hdist, rle: Integer; flat: Boolean; hclen19: Boolean);
var lens: array[0..315] of Byte; dl: array[0..29] of Byte; seq, s2: array[0..316] of Word; n, n2, i, hc: Integer;
  f: array[0..18] of Integer; cl: array[0..18] of Byte;
begin
  for i := 0 to hlit - 1 do lens[i] := b.litLen[i];
  for i := 0 to hdist - 1 do begin lens[hlit + i] := b.distLen[i]; dl[i] := b.distLen[i]; end;
  n := 0;
  case rle of
    0: begin
      ZlibSendTree(lens, hlit, seq, n);
      n2 := 0; ZlibSendTree(dl, hdist, s2, n2);
      for i := 0 to n2 - 1 do seq[n + i] := s2[i];
      Inc(n, n2);
    end;
    1: for i := 0 to hlit + hdist - 1 do begin seq[n] := lens[i]; Inc(n); end;
  else ZlibSendTree(lens, hlit + hdist, seq, n);
  end;
  FillChar(f, SizeOf(f), 0);
  for i := 0 to n - 1 do Inc(f[seq[i] and $1F]);
  ZlibBlTree(f, cl, hc);
  if flat then begin
    for i := 0 to 18 do if f[i] > 0 then cl[i] := 5 else cl[i] := 0;
    hc := 19;
    while (hc > 4) and (cl[CLEN_ORDER_T[hc - 1]] = 0) do Dec(hc);
  end;
  if hclen19 then hc := 19;
  b.hlit := hlit; b.hdist := hdist; b.hclen := hc;
  for i := 0 to 18 do b.clen[i] := cl[i];
  SetLength(b.clenSeq, n);
  for i := 0 to n - 1 do b.clenSeq[i] := seq[i];
end;

{ Every field of a stream's blocks changed in turn, on a stream zlib makes
  of a sample's first 40 KB with runs and a period of 32768 added: each
  stream, written and decoded back to the same bytes, must have a recipe
  (kind 3 where kinds 0 and 1 cannot) that gives it back. }
procedure FieldFlips;
var
  z, e0, e, d: TZStream; plain, a: TBytes; prm: TZlibParams; i, j, k, kind, made, n3: Integer;
  t, n, q: SizeInt; b: TDeflateBlock; st: TDeflStatus; w: TDeflWriter; res: TZResult;

  procedure Check(const what: string);
  begin
    a := Encode(e);
    res := Decode(a, e.raw, MAX_PLAIN, d);
    if not res.Ok or not Same(d.plain, plain) then begin Fail('field flip ' + what + ': not the same bytes (' + res.Text + ')'); Exit; end;
    st := CheckStream(a, dfRaw, 'flip: ' + what, kind);
    if st <> dsOk then Fail('field flip ' + what + ': no recipe')
    else if kind = RECIPE_CORR then Inc(n3);
    Inc(made);
  end;

  procedure Fresh;
  var k: Integer;
  begin
    e := e0;
    e.blocks := Copy(e0.blocks, 0, Length(e0.blocks));
    for k := 0 to High(e.blocks) do e.blocks[k].clenSeq := Copy(e0.blocks[k].clenSeq, 0, Length(e0.blocks[k].clenSeq));
    e.tokLen := Copy(e0.tokLen, 0, Length(e0.tokLen));
    e.tokVal := Copy(e0.tokVal, 0, Length(e0.tokVal));
  end;

  { e with block i's tokens cut at token t (relative): two blocks, each dynamic }
  procedure SplitAt(i: Integer; t: SizeInt);
  var b1, b2: TDeflateBlock; k: Integer;
  begin
    b1 := e.blocks[i]; b2 := b1;
    b1.nTokens := t; b1.final := False;
    b2.firstToken := b1.firstToken + t; b2.nTokens := e.blocks[i].nTokens - t;
    b1.clenSeq := nil; b2.clenSeq := nil;
    MakeDynamic(e, b1); MakeDynamic(e, b2);
    SetLength(e.blocks, Length(e.blocks) + 1);
    for k := High(e.blocks) downto i + 2 do e.blocks[k] := e.blocks[k - 1];
    e.blocks[i] := b1; e.blocks[i + 1] := b2;
  end;

  procedure Insert(i: Integer; const nb: TDeflateBlock);
  var k: Integer;
  begin
    SetLength(e.blocks, Length(e.blocks) + 1);
    for k := High(e.blocks) downto i + 1 do e.blocks[k] := e.blocks[k - 1];
    e.blocks[i] := nb;
  end;

  { the plain position where block i starts }
  function PlainAt(i: Integer): SizeInt;
  var bb: Integer; tt: SizeInt;
  begin
    Result := 0;
    for bb := 0 to i - 1 do
      if e.blocks[bb].btype = btStored then Inc(Result, e.blocks[bb].storedLen)
      else for tt := e.blocks[bb].firstToken to e.blocks[bb].firstToken + e.blocks[bb].nTokens - 1 do
        if e.tokLen[tt] = 0 then Inc(Result) else if e.tokLen[tt] = LEN_258_AS_284 then Inc(Result, 258) else Inc(Result, e.tokLen[tt]);
  end;

  { the pad bits a stored block written as block i has }
  function PadBits(i: Integer): Integer;
  var bb: Integer;
  begin
    WriterBegin(w, e);
    for bb := 0 to i - 1 do WriterBlock(w, e, e.blocks[bb]);
    Result := WriterStoredPadBits(w);
  end;

  { block i (holding plain from pos q, len bytes) made stored blocks of the
    given sizes, pads all ones }
  procedure MakeStored(i: Integer; q: SizeInt; const sizes: array of SizeInt);
  var fin: Boolean; nb: TDeflateBlock; ss, k: Integer;
  begin
    fin := e.blocks[i].final;
    for k := i to High(e.blocks) - 1 do e.blocks[k] := e.blocks[k + 1];
    SetLength(e.blocks, Length(e.blocks) - 1);
    for ss := 0 to High(sizes) do begin
      nb := Default(TDeflateBlock);
      nb.btype := btStored; nb.plainPos := q; nb.storedLen := sizes[ss];
      nb.final := fin and (ss = High(sizes));
      nb.firstToken := 0;
      Insert(i + ss, nb);
      e.blocks[i + ss].pad := (1 shl PadBits(i + ss)) - 1;
      Inc(q, sizes[ss]);
    end;
  end;

var sz: array of SizeInt; total, far: SizeInt; kk: Integer;
begin
  if Length(samples) = 0 then Exit;
  { the sample with the most bytes }
  plain := nil;
  for i := 0 to High(samples) do
    if Parse(samples[i], dfAuto, MAX_PLAIN, z).Ok and (Length(z.plain) > Length(plain)) then plain := z.plain;
  { 36 KB: the sample's first 20 (repeated if it has fewer), 3000 zeros
    (matches of 258), and the first 13 KB again 32768 after they began
    (distance 32768) }
  if Length(plain) = 0 then Exit;
  n := Length(plain);
  SetLength(plain, 20000);
  for q := n to High(plain) do plain[q] := Byte(plain[q - n] + q div n);
  plain := Copy(plain, 0, 20000);
  n := Length(plain);
  SetLength(plain, n + 3000 + 13000);
  FillChar(plain[n], 3000, 0);
  for q := n + 3000 to High(plain) do if q >= 32768 then plain[q] := plain[q - 32768] else plain[q] := Byte(q * 7);
  prm.level := 6; prm.strategy := Z_DEFAULT_STRATEGY; prm.memLevel := 3; prm.wbits := 15;
  ZlibChoices(plain, prm, nil, e0);
  e0.raw := True; e0.adlerOk := False; e0.endPad := 0; e0.tail := nil; e0.header[0] := 0; e0.header[1] := 0;
  made := 0; n3 := 0;
  Fresh; Check('none');
  { the last block: an empty one after it, fixed, stored, dynamic }
  for j := 0 to 2 do begin
    Fresh;
    e.blocks[High(e.blocks)].final := False;
    b := Default(TDeflateBlock); b.final := True; b.firstToken := Length(e.tokLen);
    b.btype := TBlockType(j);
    if b.btype = btStored then b.plainPos := Length(plain);
    if b.btype = btDynamic then MakeDynamic(e, b);
    Insert(Length(e.blocks), b);
    Check('empty last block ' + IntToStr(j));
  end;
  { empty blocks in between, each type }
  for j := 0 to 2 do begin
    Fresh;
    b := Default(TDeflateBlock); b.firstToken := e.blocks[1].firstToken;
    b.btype := TBlockType(j);
    if b.btype = btStored then b.plainPos := PlainAt(1);
    if b.btype = btDynamic then MakeDynamic(e, b);
    Insert(1, b);
    if b.btype = btStored then e.blocks[1].pad := (1 shl PadBits(1)) - 1;
    Check('empty block ' + IntToStr(j));
  end;
  { types: one block fixed; all fixed; a fixed one made dynamic again with
    every header field changed }
  Fresh; e.blocks[0].btype := btFixed; Check('block 0 fixed');
  Fresh; for i := 0 to High(e.blocks) do e.blocks[i].btype := btFixed; Check('all fixed');
  for j := 0 to 7 do begin
    Fresh;
    i := Length(e.blocks) div 2;
    b := e.blocks[i];
    case j of
      0: RewriteHeader(b, 286, b.hdist, 0, False, False);
      1: RewriteHeader(b, b.hlit, 30, 0, False, False);
      2: RewriteHeader(b, b.hlit, b.hdist, 0, False, True);
      3: RewriteHeader(b, b.hlit, b.hdist, 0, True, False);
      4: RewriteHeader(b, b.hlit, b.hdist, 1, False, False);
      5: RewriteHeader(b, b.hlit, b.hdist, 2, False, False);
      6: begin   { the fixed codes' lengths as a dynamic block's }
           for k := 0 to 285 do if k < 144 then b.litLen[k] := 8 else if k < 256 then b.litLen[k] := 9
             else if k < 280 then b.litLen[k] := 7 else b.litLen[k] := 8;
           for k := 0 to 29 do b.distLen[k] := 5;
           RewriteHeader(b, 286, 30, 0, False, False);
         end;
      7: begin   { lengths one longer where there is room: incomplete codes }
           for k := 0 to b.hlit - 1 do if (b.litLen[k] > 0) and (b.litLen[k] < 15) then Inc(b.litLen[k]);
           RewriteHeader(b, b.hlit, b.hdist, 0, False, False);
         end;
    end;
    e.blocks[i] := b;
    Check('header field ' + IntToStr(j));
  end;
  { 258 as 284: in a fixed block (every code there), and in a dynamic one
    made for it }
  for j := 0 to 1 do begin
    Fresh;
    k := 0;
    for i := 0 to High(e.blocks) do
      for t := e.blocks[i].firstToken to e.blocks[i].firstToken + e.blocks[i].nTokens - 1 do
        if e.tokLen[t] = 258 then begin
          e.tokLen[t] := LEN_258_AS_284; Inc(k);
          if j = 0 then e.blocks[i].btype := btFixed else MakeDynamic(e, e.blocks[i]);
        end;
    if k = 0 then Fail('field flip: no match of 258 to write as 284');
    Check('258 as 284 ' + IntToStr(j));
  end;
  { block ends: one block cut in two, at its first token and in its middle }
  Fresh; SplitAt(0, 1); Check('block cut at 1');
  Fresh; SplitAt(Length(e.blocks) div 2, e.blocks[Length(e.blocks) div 2].nTokens div 3); Check('block cut in the middle');
  { stored: a block made stored, in pieces of 1000, 7 and the rest (non-zero
    pads), and the whole stream stored in blocks of at most 65535 }
  Fresh;
  i := 1; q := PlainAt(i);
  total := PlainAt(i + 1) - q;
  if total > 1007 then begin
    SetLength(sz, 3); sz[0] := 1000; sz[1] := 7; sz[2] := total - 1007;
    MakeStored(i, q, sz);
    Check('stored pieces');
  end;
  Fresh;
  e.blocks := nil; e.tokLen := nil; e.tokVal := nil;
  q := 0; sz := nil;
  while q < Length(plain) do begin
    SetLength(sz, Length(sz) + 1);
    sz[High(sz)] := Length(plain) - q; if sz[High(sz)] > 65535 then sz[High(sz)] := 65535;
    Inc(q, sz[High(sz)]);
  end;
  b := Default(TDeflateBlock); b.btype := btFixed; b.final := True;
  Insert(0, b);
  MakeStored(0, 0, sz);
  Check('stored only');
  { tokens: a match cut into a literal and a shorter match; a match moved to
    the farthest distance that holds it (32768 where it can); a run of
    literals where there was a match }
  for j := 0 to 2 do begin
    Fresh;
    i := Length(e.blocks) - 1; k := 0;
    q := PlainAt(i);
    SetLength(e.tokLen, Length(e.tokLen) + 300); SetLength(e.tokVal, Length(e.tokVal) + 300);
    t := e.blocks[i].firstToken;
    while (t < e.blocks[i].firstToken + e.blocks[i].nTokens) and (k < 40) do begin
      if (e.tokLen[t] >= 4) and (e.tokLen[t] <= 258) then begin
        case j of
          0: begin  { literal + match one shorter }
               Move(e.tokLen[t], e.tokLen[t + 1], (Length(e.tokLen) - t - 1) * 2);
               Move(e.tokVal[t], e.tokVal[t + 1], (Length(e.tokVal) - t - 1) * 2);
               e.tokLen[t] := 0; e.tokVal[t] := plain[q];
               Dec(e.tokLen[t + 1]);
               Inc(e.blocks[i].nTokens);
               Inc(q); Inc(t); Inc(k);
             end;
          1: begin  { the farthest distance it can have }
               far := 32768; if far > q then far := q;
               while far > e.tokVal[t] do begin
                 if CompareMem(@plain[q - far], @plain[q], e.tokLen[t]) then Break;
                 Dec(far);
               end;
               if far <> e.tokVal[t] then begin e.tokVal[t] := far; Inc(k); end;
             end;
          2: if e.tokLen[t] <= 8 then begin  { literals }
               n := e.tokLen[t];
               Move(e.tokLen[t + 1], e.tokLen[t + n], (Length(e.tokLen) - t - n) * 2);
               Move(e.tokVal[t + 1], e.tokVal[t + n], (Length(e.tokVal) - t - n) * 2);
               for kk := 0 to n - 1 do begin e.tokLen[t + kk] := 0; e.tokVal[t + kk] := plain[q + kk]; end;
               Inc(e.blocks[i].nTokens, n - 1);
               Inc(t, n - 1); Inc(q, n - 1); Inc(k);
             end;
        end;
      end;
      if e.tokLen[t] = 0 then Inc(q) else Inc(q, e.tokLen[t]);
      Inc(t);
    end;
    SetLength(e.tokLen, e.blocks[i].firstToken + e.blocks[i].nTokens);
    SetLength(e.tokVal, Length(e.tokLen));
    MakeDynamic(e, e.blocks[i]);
    Check('tokens ' + IntToStr(j));
  end;
  { framing: bytes after it, a pad after the last block }
  Fresh; e.tail := TBytes.Create(1, 2, 3); e.endPad := 0;
  WriterBegin(w, e); for i := 0 to High(e.blocks) do WriterBlock(w, e, e.blocks[i]);
  e.endPad := (1 shl WriterEndPadBits(w)) - 1;
  Check('end pad and tail');
  if made < 24 then Fail(Format('field flips: only %d made', [made]));
  if n3 = 0 then Fail('field flips: none kind 3');
end;

{ miniz's streams (ppaminiz's choices written: its levels, strategies and
  both builds) of bytes made here: each must come back as kind 2 (or 0, if
  zlib's are the same); and a kind-2 recipe damaged: each cut refused,
  each value of each byte refused or rebuilt, never raised on }
procedure CraftedMiniz;
const
  MZG = MZ_GREEDY;
  NMZ = 17;
  FL: array[0..NMZ - 1] of LongWord = (1 or MZG, 1 or MZG, 1, 6 or MZG, 32 or MZG, 16, 32, 128, 256, 1500, 128 or MZ_FILTER,
    128 or MZ_STATIC, 1 or MZG or MZ_STATIC, 128 or MZ_RLE, 0, MZ_RAW or MZG, 32 or MZ_RAW);
  VA: array[0..NMZ - 1] of Integer = (0, MZV_FAST, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, MZV_FAST, 0, 0, 0, 0);
var plain, a, rb, back: TBytes; e: TZStream; p: TMinizParams; r, r2: TDeflRecipe; i, j, v, kind: Integer;
  x: LongWord; st: TDeflStatus; pos: SizeInt; rr: TRecipeRead; first: Boolean;
begin
  if maxKindArg < RECIPE_ENCODER then Exit;
  { 40 KB: words, a table of records, noise, a run (two blocks at least) }
  SetLength(plain, 40000);
  x := 12345;
  for i := 0 to High(plain) do begin
    {$push}{$Q-}{$R-} x := x * 1103515245 + 12345; {$pop}
    case (i div 5000) mod 4 of
      0: plain[i] := Ord('a') + (x shr 16) mod 7;
      1: plain[i] := (i mod 37) xor ((x shr 20) and 1);
      2: plain[i] := x shr 24;
    else plain[i] := 0;
    end;
  end;
  first := True;
  for i := 0 to NMZ - 1 do begin
    p.flags := FL[i]; p.variant := VA[i];
    if not MinizChoices(plain, p, nil, True, e) then begin Fail(Format('crafted miniz %x: no choices', [p.flags])); Continue; end;
    e.raw := False; e.header[0] := $78; e.header[1] := $01; e.adlerOk := True;
    a := Encode(e);
    st := CheckStream(a, dfZlib, Format('crafted: miniz flags %x variant %d', [p.flags, p.variant]), kind);
    if (st <> dsOk) or ((kind <> RECIPE_ENCODER) and (kind <> RECIPE_ZLIB)) then
      Fail(Format('crafted miniz flags %x variant %d: not kind 2 (kind %d)', [p.flags, p.variant, kind]));
    if first and (st = dsOk) and (kind = RECIPE_ENCODER) and (Analyze(a, dfZlib, MAX_PLAIN, back, r) = dsOk) then begin
      first := False;
      rb := RecipeBytes(r);
      for v := 0 to Length(rb) - 1 do begin
        pos := 0;
        if ReadRecipe(Copy(rb, 0, v), pos, Length(plain), 100, r2) = rrOk then Fail('a cut kind-2 recipe was read: ' + IntToStr(v));
      end;
      for j := 0 to Length(rb) - 1 do
        for v := 0 to 255 do begin
          a := Copy(rb, 0, Length(rb));
          a[j] := v;
          pos := 0;
          try
            rr := ReadRecipe(a, pos, Length(plain), 100, r2);
            if (rr = rrOk) and not RecipeValid(r2) then Fail('a kind-2 recipe read out of range');
            if rr = rrOk then Rebuild(plain, r2, back);
          except
            on e: Exception do Fail('damaged kind-2 recipe raised ' + e.ClassName);
          end;
        end;
      r2 := r; r2.encoder := ENC_LAST + 1;
      if Rebuild(plain, r2, back) then Fail('a kind-2 recipe of an unknown encoder rebuilt');
      r2 := r; r2.mz.variant := MZV_LAST + 1;
      if Rebuild(plain, r2, back) then Fail('a kind-2 recipe of an unknown build rebuilt');
      r2 := r; r2.mz.flags := r2.mz.flags or $1000;
      if Rebuild(plain, r2, back) then Fail('a kind-2 recipe with an unknown flag rebuilt');
    end;
  end;
end;

{ libdeflate's streams (its compressor, every level) of the same bytes,
  zlib-framed as libdeflate's zlib wrapper frames them: each must come back
  as kind 2's libdeflate at a level that writes the same bytes (or kind 0,
  if zlib's are the same), and not as libdeflate's with kind 2's encoders
  up to miniz (codec stream version 3); and its recipe damaged: each cut
  refused, each value of each byte refused or rebuilt, never raised on }
procedure CraftedLibdeflate;
const FLG: array[1..12] of Byte = ($01, $5E, $5E, $5E, $5E, $9C, $DA, $DA, $DA, $DA, $DA, $DA);
var plain, a, rb, back, raw, raw2: TBytes; e, z: TZStream; p: TLdfParams; r, r2: TDeflRecipe; i, j, v, kind: Integer;
  x: LongWord; st: TDeflStatus; pos: SizeInt; rr: TRecipeRead; first: Boolean;
begin
  if maxKindArg < RECIPE_ENCODER then Exit;
  SetLength(plain, 40000);
  x := 54321;
  for i := 0 to High(plain) do begin
    {$push}{$Q-}{$R-} x := x * 1103515245 + 12345; {$pop}
    case (i div 5000) mod 4 of
      0: plain[i] := Ord('a') + (x shr 16) mod 7;
      1: plain[i] := (i mod 37) xor ((x shr 20) and 1);
      2: plain[i] := x shr 24;
    else plain[i] := 0;
    end;
  end;
  first := True;
  p.variant := LDFV_119;
  for i := LDF_LEVEL_MIN to LDF_LEVEL_MAX do begin
    p.level := i;
    if not LdfChoices(plain, p, e) then begin Fail(Format('crafted libdeflate %d: no choices', [i])); Continue; end;
    e.raw := False; e.header[0] := $78; e.header[1] := FLG[i]; e.adlerOk := True;
    a := Encode(e);
    st := CheckStream(a, dfZlib, Format('crafted: libdeflate level %d', [i]), kind);
    if (st <> dsOk) or ((kind <> RECIPE_ENCODER) and (kind <> RECIPE_ZLIB)) then
      Fail(Format('crafted libdeflate level %d: not kind 2 (kind %d)', [i, kind]));
    if (st <> dsOk) or (Analyze(a, dfZlib, MAX_PLAIN, back, r) <> dsOk) then Continue;
    if r.kind = RECIPE_ENCODER then begin
      if r.encoder <> ENC_LIBDEFLATE then Fail(Format('crafted libdeflate level %d: another encoder', [i]))
      else if (r.ldf.level <> i) and (not LdfDeflate(plain, r.ldf, raw) or not LdfDeflate(plain, p, raw2) or
        not Same(raw, raw2)) then Fail(Format('crafted libdeflate level %d: level %d, other bytes', [i, r.ldf.level]));
      { kind 2's encoders up to miniz (version 3): never libdeflate's }
      if Parse(a, dfZlib, MAX_PLAIN, z).Ok and (FindRecipe(a, z, r2, maxKindArg, 1, ENC_MINIZ) = dsOk) and
        (r2.kind = RECIPE_ENCODER) and (r2.encoder = ENC_LIBDEFLATE) then
        Fail(Format('crafted libdeflate level %d: libdeflate''s recipe with miniz''s encoders only', [i]));
    end;
    if first and (r.kind = RECIPE_ENCODER) then begin
      first := False;
      rb := RecipeBytes(r);
      for v := 0 to Length(rb) - 1 do begin
        pos := 0;
        if ReadRecipe(Copy(rb, 0, v), pos, Length(plain), 100, r2) = rrOk then Fail('a cut libdeflate recipe was read: ' + IntToStr(v));
      end;
      for j := 0 to Length(rb) - 1 do
        for v := 0 to 255 do begin
          a := Copy(rb, 0, Length(rb));
          a[j] := v;
          pos := 0;
          try
            rr := ReadRecipe(a, pos, Length(plain), 100, r2);
            if (rr = rrOk) and not RecipeValid(r2) then Fail('a libdeflate recipe read out of range');
            if rr = rrOk then Rebuild(plain, r2, back);
          except
            on e: Exception do Fail('damaged libdeflate recipe raised ' + e.ClassName);
          end;
        end;
      r2 := r; r2.ldf.variant := LDFV_LAST + 1;
      if Rebuild(plain, r2, back) then Fail('a libdeflate recipe of an unknown variant rebuilt');
      r2 := r; r2.ldf.level := 0;
      if Rebuild(plain, r2, back) then Fail('a libdeflate recipe of level 0 rebuilt');
      r2 := r; r2.ldf.level := LDF_LEVEL_MAX + 1;
      if Rebuild(plain, r2, back) then Fail('a libdeflate recipe of level 13 rebuilt');
    end;
  end;
end;

{ zlib-ng's streams (ppazlibng: each level, both strategies of matches,
  memLevel 8 and 9, and the feeds a recipe names: all at once; python-zlib-
  ng's; CPython's blocks; libpng's rows) of bytes made here, zlib-framed:
  each must come back as kind 2 (or kind 0 or 1 where zlib 1.3, or zlib
  without TOO_FAR, gives the same bytes) with parameters that write the same bytes, never as zlib-ng's
  with kind 2's encoders up to libdeflate (codec stream version 6); and a
  recipe with runs cut anywhere refused, each value of each byte refused or
  rebuilt, never raised on }
procedure CraftedZlibng;
const ROWS = 180; ROWB = 601;
var plain, a, rb, back, raw, raw2: TBytes; z: TZStream; p: TZngParams; r, r2: TDeflRecipe; runs: TZngRuns;
  i, j, v, kind, fd, nOk: Integer; x: LongWord; st: TDeflStatus; pos: SizeInt; rr: TRecipeRead; damaged: Boolean;
  name: string;
begin
  if maxKindArg < RECIPE_ENCODER then Exit;
  { an image's filtered rows: a photo's gradients and noise }
  SetLength(plain, ROWS * ROWB);
  x := 2026;
  for i := 0 to ROWS - 1 do begin
    plain[i * ROWB] := 1 + i mod 2;
    for j := 1 to ROWB - 1 do begin
      {$push}{$Q-}{$R-} x := x * 1103515245 + 12345; {$pop}
      plain[i * ROWB + j] := ((j * 3 + i * 2) shr 3 + (x shr 28)) and 255;
    end;
  end;
  SetLength(runs, 1); runs[0].count := ROWS; runs[0].size := ROWB;
  damaged := False; nOk := 0;
  p.variant := ZNGV_21; p.wbits := 15;
  for i := 1 to 9 do
    for fd := 0 to 4 do begin
      if (fd > 0) and not (i in [1, 5, 6]) then Break;
      p.level := i; p.strategy := 0; p.memLevel := 8; p.finSep := False; p.outMode := ZNG_OUT_ALL; p.outSize := 0;
      p.runs := nil;
      case fd of
        1: begin p.finSep := True; p.outMode := ZNG_OUT_DOUBLE; p.outSize := ZNG_PYTHON_OUT; end;
        2: begin p.finSep := True; p.outMode := ZNG_OUT_BLOCKS; end;
        3: begin p.finSep := True; p.outMode := ZNG_OUT_FIXED; p.outSize := ZNG_LIBPNG_OUT; p.runs := runs; end;
        4: begin p.memLevel := 9; p.strategy := 1; end;
      end;
      if i in [7, 8] then begin p.memLevel := 9; p.strategy := 1; end;
      name := Format('crafted zlib-ng level %d feed %d', [i, fd]);
      if not ZngDeflate(plain, p, False, a) then begin Fail(name + ': not made'); Continue; end;
      st := CheckStream(a, dfZlib, name, kind);
      { (libpng's feed is found only with the rows, which the codec gives) }
      if (st <> dsOk) or ((fd <> 3) and not (kind in [RECIPE_ZLIB, RECIPE_ZLIB_FLOW, RECIPE_ENCODER])) then
        Fail(Format('%s: not kind 2 (kind %d)', [name, kind]));
      if not Parse(a, dfZlib, MAX_PLAIN, z).Ok then Continue;
      if FindRecipe(a, z, r, maxKindArg, 1, ENC_LAST, 0, ZOPV_LAST, runs) <> dsOk then begin
        Fail(name + ': no recipe'); Continue;
      end;
      { (zlib's, or zlib's without TOO_FAR, as zlib-ng at 6 to 9 often is: kind 1) }
      if r.kind in [RECIPE_ZLIB, RECIPE_ZLIB_FLOW] then Continue;
      Inc(nOk);
      if (r.kind <> RECIPE_ENCODER) or (r.encoder <> ENC_ZLIBNG) then begin
        Fail(Format('%s: kind %d, not zlib-ng''s', [name, r.kind])); Continue;
      end;
      { (the deflate data: the zlib header, the framing's, gives the level the program asked for) }
      if not ZngDeflate(plain, r.zng, True, raw) or not ZngDeflate(plain, p, True, raw2) or not Same(raw, raw2) then
        Fail(Format('%s: its parameters (level %d strategy %d memLevel %d wbits %d finSep %d out %d/%d runs %d) ' +
          'write other bytes (%d, %d)', [name, r.zng.level, r.zng.strategy, r.zng.memLevel, r.zng.wbits,
          Ord(r.zng.finSep), r.zng.outMode, r.zng.outSize, Length(r.zng.runs), Length(raw), Length(raw2)]));
      { kind 2's encoders up to libdeflate (codec stream version 6): never zlib-ng's }
      if (FindRecipe(a, z, r2, maxKindArg, 1, ENC_LIBDEFLATE) = dsOk) and (r2.kind = RECIPE_ENCODER) and
        (r2.encoder = ENC_ZLIBNG) then Fail(name + ': zlib-ng''s recipe with the encoders up to libdeflate');
      if RecipeVersion(r) <> 7 then Fail(name + ': not recipe version 7');
      if not damaged and (Length(r.zng.runs) > 0) then begin
        damaged := True;
        rb := RecipeBytes(r);
        for v := 0 to Length(rb) - 1 do begin
          pos := 0;
          if ReadRecipe(Copy(rb, 0, v), pos, Length(plain), Length(a), r2) = rrOk then
            Fail('a cut zlib-ng recipe was read: ' + IntToStr(v));
        end;
        for j := 0 to Length(rb) - 1 do
          for v := 0 to 255 do begin
            a := Copy(rb, 0, Length(rb));
            a[j] := v;
            pos := 0;
            try
              rr := ReadRecipe(a, pos, Length(plain), 100000, r2);
              if (rr = rrOk) and not RecipeValid(r2) then Fail('a zlib-ng recipe read out of range');
              if rr = rrOk then Rebuild(plain, r2, back);
            except
              on e: Exception do Fail('damaged zlib-ng recipe raised ' + e.ClassName);
            end;
          end;
        r2 := r; r2.zng.variant := ZNGV_LAST + 1;
        if Rebuild(plain, r2, back) then Fail('a zlib-ng recipe of an unknown variant rebuilt');
        r2 := r; r2.zng.level := 0;
        if Rebuild(plain, r2, back) then Fail('a zlib-ng recipe of level 0 rebuilt');
        r2 := r; r2.zng.outMode := ZNG_OUT_LAST + 1;
        if Rebuild(plain, r2, back) then Fail('a zlib-ng recipe of an unknown out mode rebuilt');
        r2 := r; r2.zng.runs := Copy(r.zng.runs); r2.zng.runs[0].count := ROWS + 1;
        if Rebuild(plain, r2, back) then Fail('a zlib-ng recipe of more rows than its bytes rebuilt');
        r2.zng.runs[0].count := ROWS - 1;
        if Rebuild(plain, r2, back) then Fail('a zlib-ng recipe of fewer rows than its bytes rebuilt');
      end;
    end;
  if not damaged then Fail('crafted zlib-ng: no recipe with rows');
  if nOk < 12 then Fail(Format('crafted zlib-ng: %d kind-2 recipes, fewer than 12', [nOk]));
end;

{ zopfli's streams (its deflate with 15, 5 and 1 iterations, with and
  without block splitting) of bytes made here, zlib-framed: each must come
  back as kind 2's zopfli with options that write the same bytes, never
  with kind 2's encoders up to libdeflate (codec stream version 4) nor with
  zopfli's search off (zopMax 0); and its recipe (of 600 bytes: each
  rebuild runs zopfli) cut anywhere refused, each value of each byte
  refused or rebuilt, never raised on }
procedure CraftedZopfli;
const IT: array[0..3] of Integer = (15, 5, 1, 15); FL: array[0..3] of Integer = (ZOPF_SPLIT, ZOPF_SPLIT, ZOPF_SPLIT, 0);
var plain, small, a, rb, back, raw, raw2: TBytes; e, z: TZStream; p: TZopParams; r, r2: TDeflRecipe; i, j, v, kind: Integer;
  x: LongWord; st: TDeflStatus; pos: SizeInt; rr: TRecipeRead; was: SizeInt;
begin
  if maxKindArg < RECIPE_ENCODER then Exit;
  was := AnalyzeZopMax;
  AnalyzeZopMax := 1 shl 20;
  try
    SetLength(plain, 24000);
    x := 777;
    for i := 0 to High(plain) do begin
      {$push}{$Q-}{$R-} x := x * 1103515245 + 12345; {$pop}
      case (i div 3000) mod 4 of
        0: plain[i] := Ord('a') + (x shr 16) mod 7;
        1: plain[i] := (i mod 37) xor ((x shr 20) and 1);
        2: plain[i] := x shr 24;
      else plain[i] := 0;
      end;
    end;
    p.variant := ZOPV_103; p.bsMax := 15;
    for i := 0 to High(IT) do begin
      p.iterations := IT[i]; p.flags := FL[i];
      if not ZopChoices(plain, p, e) then begin Fail(Format('crafted zopfli %d/%d: no choices', [IT[i], FL[i]])); Continue; end;
      e.raw := False; e.header[0] := $78; e.header[1] := $DA; e.adlerOk := True;
      a := Encode(e);
      st := CheckStream(a, dfZlib, Format('crafted: zopfli iterations %d flags %d', [IT[i], FL[i]]), kind);
      { (zopfli's search assumes its default splitting: without it the
        stream may be kind 3, as before) }
      if (FL[i] = ZOPF_SPLIT) and ((st <> dsOk) or (kind <> RECIPE_ENCODER)) then
        Fail(Format('crafted zopfli iterations %d: not kind 2 (kind %d)', [IT[i], kind]));
      if (st <> dsOk) or (Analyze(a, dfZlib, MAX_PLAIN, back, r) <> dsOk) then Continue;
      if (r.kind = RECIPE_ENCODER) and (r.encoder = ENC_ZOPFLI) and (r.zop.iterations <> p.iterations) then
        if not ZopDeflate(plain, r.zop, raw) or not ZopDeflate(plain, p, raw2) or not Same(raw, raw2) then
          Fail(Format('crafted zopfli iterations %d: %d found, other bytes', [IT[i], r.zop.iterations]));
      { kind 2's encoders up to libdeflate (version 4), or zopfli's search off: never zopfli's }
      if Parse(a, dfZlib, MAX_PLAIN, z).Ok then begin
        if (FindRecipe(a, z, r2, maxKindArg, 1, ENC_LIBDEFLATE, 1 shl 20) = dsOk) and (r2.kind = RECIPE_ENCODER) and
          (r2.encoder = ENC_ZOPFLI) then Fail('crafted zopfli: zopfli''s recipe with the encoders up to libdeflate');
        if (FindRecipe(a, z, r2, maxKindArg, 1, ENC_LAST, 0) = dsOk) and (r2.kind = RECIPE_ENCODER) and
          (r2.encoder = ENC_ZOPFLI) then Fail('crafted zopfli: zopfli''s recipe with zopMax 0');
      end;
    end;
    { the Rust port (variant 1) on runs of one byte, text and noise, where it
      parts from 1.0.3 at 15 iterations: found as variant 1 (or 0 where the
      bytes are the same), never variant 1 with zopVariants 0 (version 5) }
    SetLength(small, 30000);
    x := 99; j := 0;
    while j < Length(small) do begin
      {$push}{$Q-}{$R-} x := x * 1103515245 + 12345; {$pop}
      v := 600 + (x shr 16) mod 2400;
      if (x shr 8) and 1 = 0 then begin
        for i := 0 to v - 1 do if j + i < Length(small) then small[j + i] := (x shr 24);
      end else
        for i := 0 to v div 4 - 1 do
          if j + i < Length(small) then begin
            {$push}{$Q-}{$R-} x := x * 1103515245 + 12345; {$pop}
            if (x shr 30) = 0 then small[j + i] := x shr 24 else small[j + i] := Ord('a') + (x shr 16) mod 26;
          end;
      if (x shr 8) and 1 = 0 then Inc(j, v) else Inc(j, v div 4);
    end;
    p.variant := ZOPV_RS08; p.iterations := 15; p.flags := ZOPF_SPLIT;
    if ZopChoices(small, p, e) then begin
      e.raw := False; e.header[0] := $78; e.header[1] := $DA; e.adlerOk := True;
      a := Encode(e);
      st := CheckStream(a, dfZlib, 'crafted: zopfli variant 1, iterations 15', kind);
      if (st <> dsOk) or (kind <> RECIPE_ENCODER) then Fail('crafted zopfli variant 1: not kind 2');
      if (Analyze(a, dfZlib, MAX_PLAIN, back, r) = dsOk) and (r.encoder = ENC_ZOPFLI) and (r.zop.variant <> ZOPV_RS08) then
        if not ZopDeflate(small, r.zop, raw) or not ZopDeflate(small, p, raw2) or not Same(raw, raw2) then
          Fail('crafted zopfli variant 1: another variant, other bytes');
      if Parse(a, dfZlib, MAX_PLAIN, z).Ok and (FindRecipe(a, z, r2, maxKindArg, 1, ENC_LAST, 1 shl 20, ZOPV_103) = dsOk) and
        (r2.kind = RECIPE_ENCODER) and (r2.encoder = ENC_ZOPFLI) and (r2.zop.variant <> ZOPV_103) then
        Fail('crafted zopfli: variant 1 with zopVariants 0');
    end else Fail('crafted zopfli variant 1: no choices');
    { the recipe damaged, on 600 bytes }
    small := Copy(plain, 0, 600);
    p.iterations := 5; p.flags := ZOPF_SPLIT;
    if not ZopChoices(small, p, e) then begin Fail('crafted zopfli: no choices for the damage'); Exit; end;
    e.raw := False; e.header[0] := $78; e.header[1] := $DA; e.adlerOk := True;
    a := Encode(e);
    if (Analyze(a, dfZlib, MAX_PLAIN, back, r) <> dsOk) or (r.kind <> RECIPE_ENCODER) or (r.encoder <> ENC_ZOPFLI) then begin
      Fail('crafted zopfli: the 600 bytes not kind 2''s zopfli'); Exit;
    end;
    rb := RecipeBytes(r);
    for v := 0 to Length(rb) - 1 do begin
      pos := 0;
      if ReadRecipe(Copy(rb, 0, v), pos, Length(small), 100, r2) = rrOk then Fail('a cut zopfli recipe was read: ' + IntToStr(v));
    end;
    for j := 0 to Length(rb) - 1 do
      for v := 0 to 255 do begin
        a := Copy(rb, 0, Length(rb));
        a[j] := v;
        pos := 0;
        try
          rr := ReadRecipe(a, pos, Length(small), 100, r2);
          if (rr = rrOk) and not RecipeValid(r2) then Fail('a zopfli recipe read out of range');
          if rr = rrOk then Rebuild(small, r2, back);
        except
          on e: Exception do Fail('damaged zopfli recipe raised ' + e.ClassName);
        end;
      end;
    r2 := r; r2.zop.variant := ZOPV_LAST + 1;
    if Rebuild(small, r2, back) then Fail('a zopfli recipe of an unknown variant rebuilt');
    r2 := r; r2.zop.iterations := 0;
    if Rebuild(small, r2, back) then Fail('a zopfli recipe of 0 iterations rebuilt');
    r2 := r; r2.zop.iterations := ZOP_ITER_MAX + 1;
    if Rebuild(small, r2, back) then Fail('a zopfli recipe of too many iterations rebuilt');
    r2 := r; r2.zop.flags := 4;
    if Rebuild(small, r2, back) then Fail('a zopfli recipe with an unknown flag rebuilt');
  finally
    AnalyzeZopMax := was;
  end;
end;

{ One encoding for each recipe (the freeze, 11/12/2026): a varint in a
  longer form than the shortest, bare deflate with an Adler-32 or with
  header bytes, an endPad with bits past the byte boundary: each refused }
procedure CraftedCanonical;
var plain, a, rb, rb2, back: TBytes; r, r2: TDeflRecipe; z: TZStream; i, k: Integer; pos: SizeInt;
begin
  SetLength(plain, 5000);
  for i := 0 to High(plain) do plain[i] := (i * 7 + i div 13) and 255;
  r := Default(TDeflRecipe);
  r.kind := RECIPE_ZLIB;
  r.prm.level := 6; r.prm.strategy := 0; r.prm.memLevel := 8; r.prm.wbits := 15;
  r.header[0] := $78; r.header[1] := $9C; r.adlerOk := True;
  if not Rebuild(plain, r, a) then begin Fail('canonical: the kind-0 recipe did not rebuild'); Exit; end;
  rb := RecipeBytes(r);
  pos := 0;
  if (ReadRecipe(rb, pos, Length(plain), 0, r2) <> rrOk) or (pos <> Length(rb)) then Fail('canonical: the recipe was not read');
  { the tail length, the last byte (0), as 80 00 }
  if rb[High(rb)] <> 0 then Fail('canonical: the recipe does not end in a tail length of 0')
  else begin
    rb2 := Copy(rb); rb2[High(rb2)] := $80; SetLength(rb2, Length(rb2) + 1); rb2[High(rb2)] := 0;
    pos := 0;
    if ReadRecipe(rb2, pos, Length(plain), 0, r2) = rrOk then Fail('canonical: a varint of 80 00 was read');
  end;
  { bare deflate with an Adler-32 }
  r2 := r; r2.raw := True; r2.adlerOk := True; r2.header[0] := 0; r2.header[1] := 0;
  pos := 0;
  if ReadRecipe(RecipeBytes(r2), pos, Length(plain), 0, r2) = rrOk then Fail('canonical: bare deflate with an Adler-32 was read');
  { bare deflate with header bytes; without them, read }
  r2 := r; r2.raw := True; r2.adlerOk := False;
  pos := 0;
  if ReadRecipe(RecipeBytes(r2), pos, Length(plain), 0, r2) = rrOk then Fail('canonical: bare deflate with header bytes was read');
  r2 := r; r2.raw := True; r2.adlerOk := False; r2.header[0] := 0; r2.header[1] := 0;
  pos := 0;
  if ReadRecipe(RecipeBytes(r2), pos, Length(plain), 0, r2) <> rrOk then Fail('canonical: bare deflate was not read');
  { endPad: its pad bits only }
  if not Parse(a, dfZlib, 1 shl 20, z).Ok then begin Fail('canonical: the stream does not parse'); Exit; end;
  for k := 0 to 7 do begin
    r2 := r; r2.endPad := 1 shl k;
    if Rebuild(plain, r2, back) then begin
      { a pad bit: the stream with it must parse back to it }
      if not Parse(back, dfZlib, 1 shl 20, z).Ok or (z.endPad <> r2.endPad) then
        Fail(Format('canonical: endPad %d rebuilt a stream that does not hold it', [r2.endPad]));
    end;
  end;
  { 8 bits never fit in the 0 to 7 to the boundary }
  r2 := r; r2.endPad := 255;
  if Rebuild(plain, r2, back) then Fail('canonical: an endPad of 255 rebuilt');
end;

procedure Crafted;
var a, rb, back, plain: TBytes; z, zf: TZStream; r, r2: TDeflRecipe; i, k, v, n, kind: Integer; pos: SizeInt;
  st: TDeflStatus; fixedNotTaken: Integer; rr: TRecipeRead;
begin
  { stored blocks of compressible bytes: deflate, never zlib's (it stores
    only what its codes would not make smaller) }
  n := 3000;
  a := nil; SetLength(a, 5 + n);
  a[0] := 1; a[1] := n and 255; a[2] := n shr 8; a[3] := not a[1]; a[4] := not a[2];
  for i := 0 to n - 1 do a[5 + i] := i mod 7;
  st := CheckStream(a, dfRaw, 'crafted: stored', kind);
  { (one final stored block: what miniz writes at level 0, kind 2) }
  if (maxKindArg >= RECIPE_CORR) and ((st <> dsOk) or ((kind <> RECIPE_CORR) and (kind <> RECIPE_ENCODER))) then
    Fail('crafted stored stream: not kind 2 or 3');
  { without kind 3: not taken }
  if Analyze(a, dfRaw, MAX_PLAIN, plain, r, RECIPE_ZLIB_FLOW) <> dsNotTaken then
    Fail('crafted stored stream: not reported as not taken by kinds 0 and 1');
  { the same bytes in two stored blocks (miniz stores 31 KB at least but
    for the last block): kind 3's recipe damaged }
  if flips and (maxKindArg >= RECIPE_CORR) then begin
    back := nil; SetLength(back, 10 + n);
    back[0] := 0; back[1] := (n div 2) and 255; back[2] := (n div 2) shr 8; back[3] := not back[1]; back[4] := not back[2];
    for i := 0 to n div 2 - 1 do back[5 + i] := i mod 7;
    k := 5 + n div 2;
    back[k] := 1; back[k + 1] := (n - n div 2) and 255; back[k + 2] := (n - n div 2) shr 8;
    back[k + 3] := not back[k + 1]; back[k + 4] := not back[k + 2];
    for i := n div 2 to n - 1 do back[k + 5 + i - n div 2] := i mod 7;
    DamagedCorr(back);
  end;
  { not deflate: block type 3; and nothing at all }
  a := nil; SetLength(a, 4); a[0] := 7;
  if CheckStream(a, dfRaw, 'crafted: block type 3', kind) <> dsNotDeflate then Fail('block type 3: not reported as not deflate');
  if CheckStream(nil, dfAuto, 'crafted: empty', kind) <> dsNotDeflate then Fail('empty: not reported as not deflate');
  a := nil; SetLength(a, 2); a[0] := $78; a[1] := $9C;
  if CheckStream(a, dfZlib, 'crafted: header only', kind) <> dsNotDeflate then Fail('header only: not reported as not deflate');

  { each sample's blocks written with fixed codes: deflate the bytes decode
    from, rarely zlib's choice (when it is, it must still round-trip) }
  fixedNotTaken := 0;
  for k := 0 to High(samples) do begin
    if not Parse(samples[k], dfAuto, MAX_PLAIN, z).Ok then begin Fail('sample does not parse'); Continue; end;
    zf := z;
    zf.blocks := Copy(z.blocks, 0, Length(z.blocks));
    for i := 0 to High(zf.blocks) do
      if zf.blocks[i].btype = btDynamic then zf.blocks[i].btype := btFixed;
    a := Encode(zf);
    st := CheckStream(a, dfAuto, 'crafted: fixed codes ' + IntToStr(k), kind);
    { zlib's choices but with fixed codes: kinds 0 and 1 cannot, kind 3 can
      (and kind 2: zlib-ng's level 1, deflate_quick, writes fixed codes) }
    if (st = dsNotTaken) or ((st = dsOk) and (kind in [RECIPE_ENCODER, RECIPE_CORR])) then Inc(fixedNotTaken)
    else if st = dsNotDeflate then Fail('fixed codes: not deflate');
    if (maxKindArg >= RECIPE_CORR) and (st <> dsOk) then Fail('fixed codes: no recipe');
    { the same stream with bytes after it, and with a wrong Adler-32: kind 0,
      the framing kept }
    a := Copy(samples[k], 0, Length(samples[k]));
    SetLength(a, Length(a) + 3); a[High(a)] := 1; a[High(a) - 1] := 2; a[High(a) - 2] := 3;
    if (CheckStream(a, dfAuto, 'crafted: tail ' + IntToStr(k), kind) <> dsOk) or (kind <> RECIPE_ZLIB) then
      Fail('a stream with a tail: not kind 0');
    if not z.raw and z.adlerOk and (Length(z.tail) = 0) then begin
      a := Copy(samples[k], 0, Length(samples[k]));
      a[High(a)] := a[High(a)] xor 1;
      if (CheckStream(a, dfAuto, 'crafted: bad adler ' + IntToStr(k), kind) <> dsOk) or (kind <> RECIPE_ZLIB) then
        Fail('a stream with a bad Adler-32: not kind 0');
    end;
  end;
  if (Length(samples) > 0) and (fixedNotTaken = 0) then Fail('no fixed-code stream was refused by kinds 0 and 1');

  { damaged recipes: every cut of one with a tail, every value of each of its
    first 8 bytes. Refused, or read and then rebuilt (or refused) without
    raising }
  if Length(samples) > 0 then begin
    Analyze(samples[0], dfAuto, MAX_PLAIN, plain, r);
    r.tail := TBytes.Create(9, 8, 7);
    rb := RecipeBytesV2(r);
    for n := 0 to Length(rb) - 1 do begin
      pos := 0;
      if ReadRecipeV2(Copy(rb, 0, n), pos, 100, r2) = rrOk then Fail('a cut recipe was read: ' + IntToStr(n));
    end;
    pos := 0;
    if ReadRecipeV2(rb, pos, 2, r2) = rrOk then Fail('a tail past maxTail was read');
    for i := 0 to 7 do
      for v := 0 to 255 do begin
        a := Copy(rb, 0, Length(rb));
        a[i] := v;
        pos := 0;
        try
          rr := ReadRecipeV2(a, pos, 100, r2);
          if (rr = rrOk) and not RecipeValid(r2) then Fail('parameters read out of range');
          if (rr = rrBadParams) and RecipeValid(r2) then Fail('parameters in range refused');
          if (i = 4) and (v > 3) and (rr = rrOk) then Fail('flags above 3 read');
          if rr = rrOk then Rebuild(Copy(plain, 0, 200), r2, back);
        except
          on e: Exception do Fail('damaged recipe raised ' + e.ClassName);
        end;
      end;
    r2 := r; r2.kind := 2;
    if Rebuild(plain, r2, back) or (back <> nil) then Fail('a recipe of an unknown kind rebuilt');
    r2 := r; r2.prm.level := 0;
    if Rebuild(plain, r2, back) then Fail('a recipe of level 0 rebuilt');
    { the same in RecipeBytes' format: each cut refused }
    rb := RecipeBytes(r);
    for n := 0 to Length(rb) - 1 do begin
      pos := 0;
      if ReadRecipe(Copy(rb, 0, n), pos, Length(plain), 100, r2) = rrOk then Fail('a cut recipe (format 1) was read: ' + IntToStr(n));
    end;
  end;
  CraftedFlows;
  if maxKindArg >= RECIPE_ZLIB_FLOW then TooFarFlows;
  LoopSwitchFlows;
  DamagedFlows;
  CraftedMiniz;
  CraftedLibdeflate;
  CraftedZlibng;
  CraftedZopfli;
  CraftedCanonical;
  if flips and (maxKindArg >= RECIPE_CORR) then begin FieldFlips; RankEscape; FarEscape; end;
end;

var
  files: TStringList; sr: TSearchRec; dir, name, ext, only: string; i, minimum, min1, minOk, minV3, minV4, minV5, minV6, kind: Integer;
  all0, none0, all01, all013, codec, noCrafted: Boolean; min3, min2: Integer; tsvName: string;
  d: TBytes; p: TPng; s: SizeInt; st: TDeflStatus; t0: TDateTime; framing: TDeflFraming;
  dirStreams, dirBytes0, dirBytes1, dirKind0, dirKind1, dirNotTaken, dirNotDeflate: Int64;
  dirKind3, dirBytes3, dirRecipe3, dirKind2, dirBytes2: Int64;

  procedure Expect(const what: string);
  begin
    if all0 and ((st <> dsOk) or (kind <> RECIPE_ZLIB)) then Fail('not kind 0: ' + what);
    if none0 and (st = dsOk) and (kind = RECIPE_ZLIB) then Fail('kind 0: ' + what);
    if all01 and (st <> dsOk) then Fail('no recipe: ' + what);
    if all013 and (st = dsNotTaken) then Fail('no recipe (kind 3 takes every deflate stream): ' + what);
  end;

begin
  dir := ParamStr(1); minimum := StrToIntDef(ParamStr(2), 1);
  { -zop counts for -golden and -writegolden too }
  for i := 2 to ParamCount - 1 do
    if ParamStr(i) = '-zop' then AnalyzeZopMax := StrToInt(ParamStr(i + 1));
  for i := 2 to ParamCount do
    if (ParamStr(i) = '-golden') or (ParamStr(i) = '-writegolden') then begin
      failures := 0;
      try
        Golden(dir, ParamStr(i) = '-writegolden', minimum);
      except
        on e: Exception do Fail('golden: ' + e.ClassName + ': ' + e.Message);
      end;
      if failures > 0 then Halt(1);
      Halt(0);
    end;
  all0 := False; none0 := False; all01 := False; all013 := False; codec := False; verbose := False; min1 := 0; minOk := 0; minV3 := 0; minV4 := 0; minV5 := 0; minV6 := 0;
  only := ''; min3 := 0; min2 := 0; tsvName := ''; diffc := False; flips := False; noCrafted := False;
  for i := 2 to ParamCount do
    if ParamStr(i) = '-all0' then all0 := True
    else if ParamStr(i) = '-none0' then none0 := True
    else if ParamStr(i) = '-all01' then all01 := True
    else if ParamStr(i) = '-all013' then all013 := True
    else if ParamStr(i) = '-max01' then maxKindArg := RECIPE_ZLIB_FLOW
    else if ParamStr(i) = '-diffc' then diffc := True
    else if ParamStr(i) = '-flips' then flips := True
    else if ParamStr(i) = '-nocrafted' then noCrafted := True
    else if (ParamStr(i) = '-min3') and (i < ParamCount) then min3 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-min2') and (i < ParamCount) then min2 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-tsv') and (i < ParamCount) then tsvName := ParamStr(i + 1)
    else if (ParamStr(i) = '-min1') and (i < ParamCount) then min1 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-only') and (i < ParamCount) then only := ParamStr(i + 1)
    else if (ParamStr(i) = '-minok') and (i < ParamCount) then minOk := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-minv3') and (i < ParamCount) then minV3 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-minv4') and (i < ParamCount) then minV4 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-minv5') and (i < ParamCount) then minV5 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-minv6') and (i < ParamCount) then minV6 := StrToInt(ParamStr(i + 1))
    else if (ParamStr(i) = '-zop') and (i < ParamCount) then AnalyzeZopMax := StrToInt(ParamStr(i + 1))
    else if ParamStr(i) = '-codec' then codec := True
    else if ParamStr(i) = '-v' then verbose := True;
  files := TStringList.Create; files.Sorted := True;
  if FindFirst(dir + '/*', faAnyFile, sr) = 0 then begin
    repeat
      if ((sr.Attr and faDirectory) = 0) and (sr.Name <> 'MANIFEST.tsv') and ((only = '') or (Pos(only, sr.Name) > 0)) then
        files.Add(dir + '/' + sr.Name);
    until FindNext(sr) <> 0;
    FindClose(sr);
  end;
  failures := 0; nStreams := 0; nKind0 := 0; nKind1 := 0; nNotDeflate := 0; nNotTaken := 0;
  bytesKind0 := 0; bytesKind1 := 0; nKind3 := 0; bytesKind3 := 0; recipeKind3 := 0; nKind2 := 0; bytesKind2 := 0;
  tsvOn := tsvName <> '';
  if tsvOn then begin AssignFile(tsv, tsvName); Rewrite(tsv); end;
  recipeHash := QWord($CBF29CE484222325);
  samples := nil;
  t0 := Now;
  for i := 0 to files.Count - 1 do begin
    name := ExtractFileName(files[i]);
    d := ReadFile(files[i]);
    try
      if ppapng.Decompose(d, p).Ok then begin
        for s := 0 to High(p.streams) do
          if p.streams[s].kind in [skIdat, skFdat] then begin
            st := CheckStream(p.streams[s].data, dfAuto, name + ' #' + IntToStr(s), kind);
            Expect(name + ' #' + IntToStr(s));
            if (st = dsOk) and (kind = RECIPE_ZLIB) and (Length(samples) < 8) and (Length(p.streams[s].data) < 1 shl 20) then begin
              SetLength(samples, Length(samples) + 1);
              samples[High(samples)] := p.streams[s].data;
            end;
          end;
        if codec then CheckCodec(d, name);
      end else begin
        ext := LowerCase(ExtractFileExt(name));
        if ext = '.raw' then framing := dfRaw else framing := dfAuto;
        st := CheckStream(d, framing, name, kind);
        Expect(name);
      end;
    except
      on e: Exception do Fail(e.ClassName + ': ' + e.Message + '  ' + name);
    end;
  end;
  { the directory's own counts; then the crafted cases' }
  dirStreams := nStreams; dirBytes0 := bytesKind0; dirBytes1 := bytesKind1; dirKind0 := nKind0; dirKind1 := nKind1;
  dirNotTaken := nNotTaken; dirNotDeflate := nNotDeflate; dirKind3 := nKind3; dirBytes3 := bytesKind3; dirRecipe3 := recipeKind3;
  dirKind2 := nKind2; dirBytes2 := bytesKind2;
  if tsvOn then CloseFile(tsv);
  tsvOn := False;
  Writeln(Format('recipes %.16x', [recipeHash]));
  if not noCrafted then try
    Crafted;
  except
    on e: Exception do Fail('crafted cases: ' + e.ClassName + ': ' + e.Message);
  end;
  if dirStreams < minimum then Fail(Format('%d streams < minimum %d', [dirStreams, minimum]));
  if dirKind1 < min1 then Fail(Format('%d kind 1 < minimum %d', [dirKind1, min1]));
  if dirKind3 < min3 then Fail(Format('%d kind 3 < minimum %d', [dirKind3, min3]));
  if dirKind2 < min2 then Fail(Format('%d kind 2 < minimum %d', [dirKind2, min2]));
  if nCodecV[3] < minV3 then Fail(Format('%d files in codec stream version 3 < minimum %d', [nCodecV[3], minV3]));
  if nCodecV[4] < minV4 then Fail(Format('%d files in codec stream version 4 < minimum %d', [nCodecV[4], minV4]));
  if nCodecV[5] < minV5 then Fail(Format('%d files in codec stream version 5 < minimum %d', [nCodecV[5], minV5]));
  if nCodecV[6] < minV6 then Fail(Format('%d files in codec stream version 6 < minimum %d', [nCodecV[6], minV6]));
  if codec then Writeln(Format('codec: %d files in stream version 2, %d in version 3, %d in version 4, %d in version 5, ' +
    '%d in version 6 with maxVersion 6; %d in version 7 or 8 by default, %d of them in 8 (each back, and in versions 2 to 7 too)',
    [nCodecV[2], nCodecV[3], nCodecV[4], nCodecV[5], nCodecV[6], nCodec7, nCodec8]));
  if dirKind0 + dirKind1 + dirKind2 + dirKind3 < minOk then
    Fail(Format('%d with a recipe < minimum %d', [dirKind0 + dirKind1 + dirKind2 + dirKind3, minOk]));
  Writeln(Format('%d streams: %d kind 0 (%d bytes), %d kind 1 (%d bytes), %d kind 2 (%d bytes), %d kind 3 (%d bytes, ' +
    'recipes %d bytes) (written, read and rebuilt the same), %d not taken, %d not deflate; crafted: %d kind 0, ' +
    '%d kind 1, %d kind 2, %d kind 3, %d not taken, %d not deflate; %.1f s; %d failures',
    [dirStreams, dirKind0, dirBytes0, dirKind1, dirBytes1, dirKind2, dirBytes2, dirKind3, dirBytes3, dirRecipe3, dirNotTaken,
     dirNotDeflate, nKind0 - dirKind0, nKind1 - dirKind1, nKind2 - dirKind2, nKind3 - dirKind3, nNotTaken - dirNotTaken,
     nNotDeflate - dirNotDeflate, SecondSpan(Now, t0), failures]));
  if failures > 0 then Halt(1);
end.
