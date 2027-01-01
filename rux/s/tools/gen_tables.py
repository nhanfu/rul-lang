#!/usr/bin/env python3
"""Writes rux/s/sp/tables.rux: the words, messages and output pieces of the S compiler.

Run from anywhere: python3 rux/s/tools/gen_tables.py. check.sh fails when the file is stale.
Each table is one data block; W_*/M_*/O_* are the indexes; wstart/wend (and m*/o*) give the
byte range of entry k. Output pieces may use '~' for a newline, '^' for '|' and '`' for a double quote.
"""
import os
import re, sys

WORDS = """use from const type record public function action extern main limits default rewrite role
allow to if every endpoint with changes note hint let else add at remove while stop skip for each in
where parallel changing match case try reject require return ai do using example keeps old not any all sum map
list of max check set increase decrease by ensure when into and or io invariant raises
 text count values keys true false none int float bool money print tune strings
length split join read_line read_all char_at slice fill first range dedup""".split()
OPS = [("->", "ARROW"), ("==", "EQ"), ("!=", "NE"), ("<=", "LE"), (">=", "GE"), ("<", "LT"), (">", "GT"),
       ("=", "EQUALS"), ("+", "PLUS"), ("-", "MINUS"), ("*", "STAR"), ("/", "SLASH"), ("%", "PCT"),
       ("&", "AMP"), (".", "DOT"), (",", "COMMA"), (":", "COLON"), ("(", "LPAREN"), (")", "RPAREN"),
       ("[", "LBRACK"), ("]", "RBRACK"), ("|", "BAR"), ("?", "QMARK")]

MSGS = [
 "line ", ": ", "expected ", ", got ", "unknown keyword ", "bad character ", "extra ", "unexpected ",
 "expected a name, got ", "bad limit", "bad endpoint", "more", "None", "source larger than 262144 bytes",
 "too many tokens", "too many lines", "too many nodes", "not supported yet: ", "unknown name ",
 "write to ", " which is not in changes", "write in a function", "reject or require after a write",
 "stopped: ", "ok", "ok, ", " top items", "unknown type ", "use of ", " before it is defined",
 "tune must come first in a function or action", "tune takes a text", "no field ",
 "wrong number of fields in ", "note: list reserves ", " items", "list of records is not supported yet", "note: for each in parallel runs in order",
 "an extern function needs one from line", "from needs c, process or rux", "expected a quoted name",
 "an extern function takes only from, reject, timeout and ensure",
 "not in raises: ", "not an error of the callee: ",
 "too many error names or actions", "too many holes",
 "a list of lists holds at most 4096 items (set max on both lists)",
 "a fill must match the text of exactly one hole",
 "a fill of ai do writes only what its changes line names",
 "unexpected indented line",
 "the emitted program is larger than 1 MiB",
]
MSG_NAMES = ["LINE", "COLON", "EXPECTED", "GOT", "UNKNOWN_KW", "BADCHAR", "EXTRA", "UNEXPECTED",
 "NAME", "BADLIMIT", "BADENDPOINT", "MORE", "NONE", "SRCBIG", "TOKBIG", "LINEBIG", "NODEBIG",
 "UNSUP", "UNKNOWN_NAME", "WRITE_TO", "NOT_IN_CHANGES", "WRITE_FN", "AFTER_WRITE", "STOPPED",
 "OK", "OK_COMMA", "TOP_ITEMS", "UNKNOWN_TYPE", "USE_OF", "BEFORE_DEF",
 "TUNE_POS", "TUNE_TEXT", "NOFIELD", "ARITY", "RESERVE", "ITEMS", "LISTREC", "PARA",
 "EXTERN_FROM", "FROM_KIND", "QUOTED", "EXTERN_ONLY",
 "NOT_RAISED", "NOT_CALLEE", "ERRLIM", "HOLES_MANY", "LOLBIG", "FILL_HOLE", "FILL_WRITE", "INDENT", "OUT_FULL"]
assert len(MSG_NAMES) == len(MSGS)
# the words after the keywords are builtin names; names are checked against them

PIECES = [
 ("FN", "fn "), ("RBRACE", "}"), ("ELSE", "} else {"), ("HASH", "# "),
 ("CONST", "const "), ("EQ", " = "), ("VAR", "var "), ("RET", "return "), ("IF", "if "),
 ("OPEN", " {"), ("WHILE", "while "), ("COMMA", ", "), ("MAIN", "entry fn main() -> i64 {"),
 ("EXIT", "  sys_exit(0)"), ("PCT", "rem_s("), ("SLASH", "div_s("), ("PQ", "pq"), ("INDENT", "  "),
 ("VARPQ", "var pq"), ("ZERO", " = 0"), ("NUMF", " = pr_num("), ("MONEYF", " = pr_money("), ("CLOSE", ")"), ("BYTE", " = pr_byte("),
 ("NEWBYTE", ", 10)"), ("FLUSH", "  pr_flush("), ("OPENP", "("), ("NL", "~"),
 ("PRELUDE", open(os.path.join(os.path.dirname(__file__), "prelude.txt")).read()),
 ("STRUCT", "struct "), ("OPENS", " { "), ("CLOSES", " }"), ("COLONSP", ": "), ("TYI64", "i64"),
 ("LST", "Lst"), ("LSTDECL", "struct Lst"), ("LSTMID", " { n: i64, a: [i64; "), ("LSTEND", "] }"),
 ("LSTZERO", " { n: 0, a: [0; "), ("ZEROEND", "] }"), ("LET", "let "), ("TO", " -> "), ("PLUS", " + "),
 ("GE", " >= "), ("LT", " < "), ("TUNEPFX", "# tune "), ("NS", "s"), ("NT", "t"), ("NFI", "fe_i"),
 ("NFN", "fe_n"), ("NLC", "lc"), ("STOPFULL", "stop_full("), ("STOPLIM", "stop_limit("),
 ("EQ0", " = 0"), ("AND", " && "), ("NAD", "ad"),
 ("BREAK", "break"), ("CONTINUE", "continue"), ("MINUS", " - "), ("EQEQ", " == "), ("NEQ", " != "), ("TAGF", "tag: "), ("TAG", "tag"),
 ("NRR", "rr"), ("NCNT", "n"), ("NWI", "wi"), ("NOE", "oe"), ("OUTP", "Out_"), ("ERRF", "err: "), ("ERRN", "err"),
 ("STOPUNH", "stop_unhandled("), ("NRV", "rv"), ("NRF", "rf"),
 ("NRK", "rk"), ("NRQ", "rq"), ("NRP", "rp"),
 ("OF", "of"), ("RLOPEN", " { n: i64"), ("RLZOPEN", " { n: 0"), ("RLFLD", ": [i64; "),
 ("RLZFLD", ": [0; "), ("RLARRC", "]"), ("RLEN", "len"), ("TIMES", " * "), ("RLCLOSE", " }"), ("ARRA", "a"),
 ("RETF", "ret: "), ("NRET", "ret"), ("STOPINV", "stop_invariant("),
 ("TXLIT", "tx_lit("), ("TXLEN", "tx_len("), ("TXREAD", "tx_read_all("), ("TXRLINE", "tx_read_line("),
 ("TXINT", "tx_int("), ("TXSPLIT", "tx_split("), ("TXJOIN", "tx_join("), ("TXLCNT", "tx_lcount("),
 ("TXPR", "tx_pr("), ("TXOK", "tx_ok()"), ("TXDLEN", "const TXDLEN = "), ("TXDATA", "data txdata {"),
 ("TXDT", "  T = "), ("TXLEQ0", " == 0"),
 ("TXPUT", "tx_put("), ("TXNUM", "tx_num("), ("TXMONEY", "tx_money("), ("TXAPP", "tx_app("),
 ("TXBEG", "tx_begin("), ("TXEQF", "tx_eq("), ("TXCHARF", "tx_char_at("), ("TXSLICEF", "tx_slice("), ("NTK", "tk"),
 ("STOPMISS", "stop_missing("), ("MAPDECL", "struct Map1024 { n: i64, k: [i64; 1024], v: [i64; 1024] }"),
 ("MAPLIT", "Map1024 { n: 0, k: [0; 1024], v: [0; 1024] }"), ("NMK", "mk"), ("NMF", "mf"), ("NMI", "mi"),
 ("NMX", "mx"), ("NMN", "mn"),
 ("CAPPLAIN", "cap STDIO^DIVERGE"), ("CAPFFI", "cap STDIO^DIVERGE^FFI"),
 ("CAPFILE", "^FS_READ"), ("LINES", open(os.path.join(os.path.dirname(__file__), "lines.txt")).read()),
 ("PROC", open(os.path.join(os.path.dirname(__file__), "proc.txt")).read()),
 ("SRVPRE", "srv_"),
 ("PJBEGIN", "pj_begin()"), ("PJB", "pj_b("), ("PJC", "pj_c("), ("PJNUM", "pj_num("), ("PJMONEY", "pj_money("),
 ("PJBOOL", "pj_bool("), ("PJSTR", "pj_str("), ("PJRUN", "pj_run("), ("PJSTART", "pj_start()"),
 ("PJEND", "pj_end()"), ("PJINT", "pj_int()"), ("PJCENTS", "pj_cents()"), ("PJBOOLV", "pj_boolv()"),
 ("PJTEXT", "pj_text("), ("PJFLOAT", "pj_float()"), ("PJKIND", "kind"), ("PJST", "st"), ("RESULT", "result"),
 ("TXBYTE", "tx_byte("), ("DOTZ", ".0"), ("OROR", " ^^ "), ("USE", "use ext."), ("MODSEP", "::"),
 ("RBUF", "txb, o"), ("TXSN", "n"), ("F64", "f64"), ("CAPAUTO", "cap auto"), ("ARGA", "a"),
 ("LNOPEN", "ln_open("), ("LNNEXT", "ln_next("), ("LNMARK", "ln_mark()"), ("LNREL", "ln_release()"),
 ("LNCLOSE", "sys_close("), ("TXKEEP", "tx_keep("), ("NLS", "ls"),
 ("EXTERN", "extern "), ("EXTFN", " fn "), ("EXITF", "sys_exit("), ("TOI64", "i64("), ("NAMEPR", "pr_"), ("NAMETX", "tx_"),
 ("NAMERQ", "(q: i64, tag: i64) -> i64 {~var r = q"), ("NAMERT", "(line: i64, tag: i64) -> i64 {"),
 ("LINEV", "line"), ("NLK", "lk"), ("NOUT", "out"), ("NIX", "ix"),
 ("STOPIDX", "stop_index("), ("CONTAINS", "tx_contains("), ("TXLGET", "tx_lget("), ("TXLHAS", "tx_lhas("), ("DOTN", ".n"), ("ADDS", "add_s("), ("SUBS", "sub_s("), ("MULS", "mul_s("), ("TXLFROM", "tx_lfrom("), ("OR", " ^^ "), ("STOPCHK", "stop_check("), ("BOOLF", " = pr_bool("), ("TXBOOL", "tx_bool("), ("NMAP", "Map1024"), ("MAPZERO", " { n: 0, k: [0; 1024]"), ("MAPZV", ", v: [0; 1024]"),
 ("MAPZF", ": [0; 1024]"), ("MAPDECLO", " { n: i64, k: [i64; 1024]"), ("MAPDECLF", ": [i64; 1024]"), ("TXEQ1", " == 1"), ("GT", " > "), ("RQSET", "r = pr_byte(r, "), ("NRNAME", "r"),
 ("HL_LINE", "line"), ("HL_SIG", "signature"), ("HL_EXP", "expected"), ("HL_PROMPT", "prompt"),
 ("HL_NULL", "null"), ("HL_SEP", ": "), ("HL_LIST", "list of "), ("HL_MAP", "map of "),
 ("HL_TO", " to "), ("HL_MAX", " max "), ("HL_STMTS", "statements"), ("HL_CHANGES", "changes"),
]

def server_piece():
    """tools/server.rux.in as one piece: @put("text") becomes the appends of its bytes."""
    out = []
    for line in open(os.path.join(os.path.dirname(__file__), "server.rux.in")).read().split("\n"):
        m = re.match(r'(\s*)@put\("(.*)"\)$', line)
        if m:
            data = m.group(2).encode().decode("unicode_escape")
            out += [f"{m.group(1)}q = srv_b(q, {b})" for b in data.encode()]
        else:
            if line.lstrip().startswith("#"):
                continue
            assert not set("~^`") & set(line), line
            out.append(line.replace("|", "^").replace('"', "`"))
    return "~".join(out)

def esc(s):
    assert '"' not in s and "\n" not in s, s
    return s

def spans(parts):
    out, start, pos = [], [], 0
    text = ""
    for p in parts:
        start.append(pos); text += p; pos += len(p)
    return text, start, [s + len(p) for s, p in zip(start, parts)]

def gen_fn(name, starts, ends):
    lines = [f"fn {name}start(k: i64) -> i64 {{"]
    for k, s in enumerate(starts):
        lines.append(f"  if k == {k} {{ return {s} }}")
    lines.append("  return 0\n}\n")
    lines.append(f"fn {name}end(k: i64) -> i64 {{")
    for k, e in enumerate(ends):
        lines.append(f"  if k == {k} {{ return {e} }}")
    lines.append("  return 0\n}\n")
    return "\n".join(lines)

def main():
    out = ["# GENERATED by rux/s/tools/gen_tables.py: do not edit. The S compiler's words, messages",
           "# and output pieces. Each data block is read with the function of its name.", ""]
    # words
    wparts = WORDS + [o for o, _ in OPS]
    wtext = " ".join(wparts)
    wstarts, wends = [], []
    pos = 0
    for w in wparts:
        wstarts.append(pos); wends.append(pos + len(w)); pos += len(w) + 1
    out.append("# one data block: a module reads only its first data block, so the three texts share it")
    out.append(f"const WLEN = {len(wtext)}\n")
    for i, w in enumerate(WORDS):
        out.append(f"const W_{w.upper()} = {i}")
    for i, (o, n) in enumerate(OPS):
        out.append(f"const T_{n} = {len(WORDS) + i}")
    out.append("")
    out.append(f"const WCOUNT = {len(wparts)}\n")
    # messages: '|' separates the pieces, so the table is index k -> piece k
    mtext = "|".join(MSGS)
    mstarts, mends = [], []
    pos = 0
    for m in MSGS:
        mstarts.append(pos); mends.append(pos + len(m)); pos += len(m) + 1
    for m in MSGS:
        assert "|" not in m

    out.append(f"const MLEN = {len(mtext)}\n")
    for i, n in enumerate(MSG_NAMES):
        out.append(f"const M_{n} = {i}")
    out.append("")
    # output pieces, joined by '|'
    PIECES.append(("SERVER", server_piece()))
    otext = "|".join(p for _, p in PIECES)
    ostarts, oends = [], []
    pos = 0
    for _, p in PIECES:
        ostarts.append(pos); oends.append(pos + len(p)); pos += len(p) + 1
    out.append("data tb {\n  T = \"" + esc(wtext + mtext + otext) + "\"\n}\n")
    out.append(f"const MBASE = {len(wtext)}")
    out.append(f"const OBASE = {len(wtext) + len(mtext)}")
    out.append(f"const TOTAL = {len(wtext) + len(mtext) + len(otext)}\n")
    out.append(f"const OLEN = {len(otext)}\n")
    for i, (n, _) in enumerate(PIECES):
        out.append(f"const P_{n} = {i}")
    out.append("")
    out.append("fn wdat(i: i64) -> i64 {\n  if i >= 0 && i < WLEN {\n    return i64(tb[i])\n  }\n  return 0\n}\n")
    out.append("fn mdat(i: i64) -> i64 {\n  let j = i + MBASE\n  if j >= 0 && j < TOTAL && i < MLEN {\n    return i64(tb[j])\n  }\n  return 0\n}\n")
    out.append("fn odat(i: i64) -> i64 {\n  let j = i + OBASE\n  if j >= 0 && j < TOTAL && i < OLEN {\n    return i64(tb[j])\n  }\n  return 0\n}\n")
    out.append(gen_fn("w", wstarts, wends))
    out.append(gen_fn("m", mstarts, mends))
    out.append(gen_fn("o", ostarts, oends))
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "sp", "tables.rux")
    with open(path, "w") as f:
        f.write("\n".join(out))
    print("wrote", os.path.normpath(path), "words", len(wparts), "msgs", len(MSGS), "pieces", len(PIECES))

if __name__ == "__main__":
    main()
