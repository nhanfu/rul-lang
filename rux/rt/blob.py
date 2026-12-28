# blob.py: assembles sys.S (mkblob.sh) and writes K_RTSYS and the RTE_* offsets into rux/x64.rux and rux/x6/*.rux.
# With --check it writes nothing and exits 1 when they are not the ones of sys.S.
# Usage: python3 -I rux/rt/blob.py [--check]
import glob, os, re, subprocess, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = subprocess.run(["sh", R + "/rt/mkblob.sh"], check=True, capture_output=True, text=True).stdout
blob = re.search(r'K_RTSYS = "(.*)"', out).group(1)
rte = dict(re.findall(r"const (RTE_\w+) = (\d+)", out))
old, seen = [], set()
def entry(m):
    seen.add(m.group(1))
    return "const %s = %s" % (m.group(1), rte[m.group(1)])
for f in [R + "/x64.rux"] + sorted(glob.glob(R + "/x6/*.rux")):
    s = open(f).read()
    t = re.sub(r'^K_RTSYS = "[^"]*"', lambda m: 'K_RTSYS = "' + blob + '"', s, flags=re.M)
    t = re.sub(r"^const (RTE_\w+) = \d+", entry, t, flags=re.M)
    if t != s:
        old.append(os.path.relpath(f, R))
        if "--check" not in sys.argv:
            open(f, "w").write(t)
if set(rte) != seen:
    sys.exit("blob: entries without a constant: %s" % sorted(set(rte) - seen))
print("blob: %d bytes, %d entries, %s %s" % (len(blob) // 4, len(rte), "differs in" if "--check" in sys.argv else "changed", old))
sys.exit(1 if old and "--check" in sys.argv else 0)
