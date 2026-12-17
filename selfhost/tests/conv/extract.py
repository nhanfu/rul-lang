# selfhost/tests/conv/extract.py OUTDIR RUSTFILE...: writes every complete Rul program that a Rust test file
# embeds as a string literal (normal or raw) to OUTDIR/<stem>_<n>.rul, one file per distinct text. A program
# is a literal with a `cap` header line and a `node` or `output` line, and no `{`/`}` (format templates).
# Only the sources are taken from the Rust tests; the expected results come from the Rust oracle (make_cases.py).
import re, sys, os, hashlib
outdir = sys.argv[1]
os.makedirs(outdir, exist_ok=True)

def scan(src):
    i = 0; n = len(src); out = []
    while i < n:
        c = src[i]
        if c == '/' and i + 1 < n and src[i+1] == '/':
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if c == '/' and i + 1 < n and src[i+1] == '*':
            j = src.find('*/', i + 2); i = n if j < 0 else j + 2; continue
        if c == "'" :  # char literal or lifetime: skip conservatively
            m = re.match(r"'(\\.|[^'\\])'", src[i:i+6])
            i += len(m.group(0)) if m else 1; continue
        if c == 'b' and i + 1 < n and src[i+1] == '"':
            i += 1; c = '"'
        if c == 'r' and re.match(r'r#*"', src[i:i+4]):
            m = re.match(r'r(#*)"', src[i:])
            hashes = m.group(1); close = '"' + hashes
            j = src.find(close, i + m.end())
            out.append(('raw', src[i + m.end():j])); i = j + len(close); continue
        if c == '"':
            j = i + 1; buf = []
            while src[j] != '"':
                if src[j] == '\\':
                    buf.append(src[j:j+2]); j += 2
                else:
                    buf.append(src[j]); j += 1
            out.append(('norm', ''.join(buf))); i = j + 1; continue
        i += 1
    return out

def decode(lit):
    res = []; i = 0
    while i < len(lit):
        c = lit[i]
        if c == '\\':
            n = lit[i+1]
            if n == '\n':
                i += 2
                while i < len(lit) and lit[i] in ' \t\r\n': i += 1
                continue
            if n == '\r' and i + 2 < len(lit) and lit[i+2] == '\n':
                i += 3
                while i < len(lit) and lit[i] in ' \t\r\n': i += 1
                continue
            m = {'n': '\n', 't': '\t', '"': '"', '\\': '\\', "'": "'", '0': '\0', 'r': '\r'}
            if n in m: res.append(m[n]); i += 2; continue
            return None
        res.append(c); i += 1
    return ''.join(res)

seen = {}
for path in sys.argv[2:]:
    stem = os.path.basename(path)[:-3]
    src = open(path, encoding='utf-8').read()
    k = 0
    for kind, raw in scan(src):
        text = raw if kind == 'raw' else decode(raw)
        if text is None: continue
        if not re.search(r'^cap ', text, re.M): continue
        if not re.search(r'^(node |output )', text, re.M): continue
        if '{' in text or '}' in text: continue   # format templates or Rust-side composition
        h = hashlib.sha256(text.encode()).hexdigest()[:16]
        if h in seen: continue
        k += 1
        name = f'{stem}_{k:03d}.rul'
        seen[h] = name
        with open(os.path.join(outdir, name), 'w', encoding='utf-8') as f:
            f.write(text)
        print(path, os.path.join(outdir, name))
