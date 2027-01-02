# blob.py: assembles sys.S (mkblob.sh) and writes K_RTSYS, K_RTSCHED and the RTE_*, RTS_* offsets into rux/x64.rux and rux/x6/*.rux.
# With --check it writes nothing and exits 1 when they are not the ones of sys.S.
# Usage: python3 -I rux/rt/blob.py [--check]
import glob, os, re, subprocess, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = subprocess.run(["sh", R + "/rt/mkblob.sh"], check=True, capture_output=True, text=True).stdout
blobs = dict(re.findall(r'(K_RTSYS|K_RTSCHED) = "(.*)"', out))
rte = dict(re.findall(r"const (RT[ES]_\w+) = (\d+)", out))
old, seen, written = [], set(), set()
def data(m):
    written.add(m.group(1))
    return '%s = "%s"' % (m.group(1), blobs[m.group(1)])
def entry(m):
    seen.add(m.group(1))
    return "const %s = %s" % (m.group(1), rte[m.group(1)])
for f in [R + "/x64.rux"] + sorted(glob.glob(R + "/x6/*.rux")):
    s = open(f).read()
    t = re.sub(r'^(K_RTSYS|K_RTSCHED) = "[^"]*"', data, s, flags=re.M)
    t = re.sub(r"^const (RT[ES]_\w+) = \d+", entry, t, flags=re.M)
    if t != s:
        old.append(os.path.relpath(f, R))
        if "--check" not in sys.argv:
            open(f, "w").write(t)
if set(rte) != seen:
    sys.exit("blob: entries without a constant: %s" % sorted(set(rte) - seen))
if set(blobs) != written:
    sys.exit("blob: data without a line: %s" % sorted(set(blobs) - written))
print("blob: %d+%d bytes, %d entries, %s %s" % (len(blobs["K_RTSYS"]) // 4, len(blobs["K_RTSCHED"]) // 4, len(rte), "differs in" if "--check" in sys.argv else "changed", old))
sys.exit(1 if old and "--check" in sys.argv else 0)
