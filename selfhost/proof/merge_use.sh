#!/bin/sh
# selfhost/proof/merge_use.sh LIBDIR NAME... < PROGRAM.oblig > MERGED.oblig  (D-P28, D-P41: the `use` merge, run 17)
#
# The harness of the `use` certificates. Each NAME is a library certificate LIBDIR/NAME.oblig (for example
# packages/math). The output is one .oblig file for the kernel: the declarations of all files (spec, src, app, mono; a
# declaration of the same name must be the same line in every file, else refused), then the obligations of the libraries
# in the order named, then the obligations of the program. Obligation k of a file is numbered offset + k, where offset is
# the number of obligations of the files before it. Every rule reference of a file is shifted by its offset: the BODY of
# R2, R3 (B, S and the pair PB, PS), R4, R5 (B1, B2), R11 and R12. A reference written @NAME in a rule line stands for the
# last obligation of the library NAME (its claim, by convention); it is refused when NAME is not one of the used libraries.
#
# The merge is not part of the trusted base: the kernel checks the merged file. A wrong numbering can only make the
# kernel refuse. A missing library file is refused here (exit 1, stderr names the file).
set -u
LIB=${1:?usage: merge_use.sh LIBDIR NAME... < PROGRAM.oblig}
shift
if [ $# -eq 0 ]; then
  echo "merge_use: no lemma named" >&2
  exit 1
fi
files=""
for n in "$@"; do
  case $n in
    *[!A-Za-z0-9_]*|"") echo "merge_use: bad lemma name $n" >&2; exit 1 ;;
  esac
  if [ ! -f "$LIB/$n.oblig" ]; then
    echo "merge_use: use of a missing lemma file $n.oblig" >&2
    exit 1
  fi
  files="$files $LIB/$n.oblig"
done
# the program is read from stdin ("-"), after the libraries
awk -v names="$*" '
function fail(msg) { print "merge_use: " msg > "/dev/stderr"; failed = 1; exit 1 }
function shiftref(tok, off,    nm) {
  if (tok ~ /^[0-9]+$/) return tok + off
  if (tok ~ /^@/) {
    nm = substr(tok, 2)
    if (!(nm in endof)) fail("reference to " nm " which is not a used lemma")
    return endof[nm]
  }
  return tok
}
function rulefix(line, off,    n, t, i, kind, res) {
  n = split(line, t, " ")
  kind = t[2]
  if (kind == "R2" || kind == "R12" || kind == "R4") {
    t[n] = shiftref(t[n], off)
  } else if (kind == "R3") {
    for (i = 4; i <= n; i++) t[i] = shiftref(t[i], off)
  } else if (kind == "R5") {
    t[n - 1] = shiftref(t[n - 1], off)
    t[n] = shiftref(t[n], off)
  } else if (kind == "R11") {
    t[4] = shiftref(t[4], off)
  } else {
    for (i = 3; i <= n; i++) if (t[i] ~ /^@/) t[i] = shiftref(t[i], off)
  }
  res = t[1]
  for (i = 2; i <= n; i++) res = res " " t[i]
  return res
}
function costfix(line, off,    n, t, i, res) {
  n = split(line, t, " ")
  if (t[1] == "total") t[3] += off
  if (t[1] == "part" && (t[3] == "alt" || t[3] == "iter")) { t[6] += off; t[7] += off }
  if (t[1] == "part" && t[3] == "call") { t[5] += off; t[6] += off }
  res = t[1]
  for (i = 2; i <= n; i++) res = res " " t[i]
  return res
}
function decl(kind, line,    key) {
  key = kind SUBSEP $2
  if (key in declline) {
    if (declline[key] != line) fail("declaration " kind " " $2 " differs between files")
    return
  }
  declline[key] = line
  dorder[++ndecl] = key
}
function finish(   ) {
  # the file that just ended: its obligation count is lastnum; the library gets its end number
  if (cur != "" && curlib) endof[cur] = base + lastnum
  base = base + lastnum
  lastnum = 0
}
BEGIN {
  nlib = split(names, nm_arr, " ")
  fileidx = 0
  base = 0
  lastnum = 0
  nout = 0
  cur = ""
  curlib = 0
}
FNR == 1 {
  if (fileidx > 0) finish()
  fileidx++
  if (fileidx <= nlib) { cur = nm_arr[fileidx]; curlib = 1 }
  else { cur = "program"; curlib = 0 }
  off = base
}
/^spec / { decl("spec", $0); next }
/^src /  { decl("src", $0); next }
/^app /  { decl("app", $0); next }
/^mono / { decl("mono", $0); next }
/^ilog2 / { decl("ilog2", $0); next }
/^min / { decl("min", $0); next }
/^(cost|part|total) / { costs[++ncost] = costfix($0, off); next }
/^obligation / {
  lastnum = $2
  body[++nout] = "obligation " (off + $2)
  next
}
/^rule / { body[++nout] = rulefix($0, off); next }
{ body[++nout] = $0 }
END {
  if (failed) exit 1
  finish()
  split("spec src app mono ilog2 min", order, " ")
  for (o = 1; o <= 6; o++)
    for (d = 1; d <= ndecl; d++) {
      split(dorder[d], kp, SUBSEP)
      if (kp[1] == order[o]) print declline[dorder[d]]
    }
  for (k = 1; k <= nout; k++) print body[k]
  for (k = 1; k <= ncost; k++) print costs[k]
}
' $files -
