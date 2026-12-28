# rux/report_all.awk: the report of `rulc --report-all` (the rulc wrapper of rux/bootstrap.sh calls it).
#
# mode rows (default): reads $O.ra, the stderr of the front end and of the proof kernel, and writes one row per item,
# TAB-separated: FILE, KIND, LINE, COL, HEADLINE.
#   a kernel refusal is a 4-line block: `error: HEADLINE`, `  --> FILE:LINE:COL`, `   | DETAIL`, `   = help: HINT`;
#   an obligation the front end did not write is a line `FILE:LINE:COL: MESSAGE` (KIND `not written`).
# mode group: reads those rows, sorted by the caller (FILE, KIND, LINE, COL), and writes the report grouped by file and by
# kind, then the totals. KIND is the trap code the refusal is about (doc/design/crash-proof-plan.md, 1.1), `requires`,
# `not written` or `other`.
BEGIN { FS = "\t" }

function kind_of(h) {
  if (h ~ /past its max/) return "74 grow past max"
  if (h ~ /divisor of this division/) return "72 division by zero"
  if (h ~ /range given to|may be out of range/) return "71 index or range"
  if (h ~ /may not meet its requires/) return "requires"
  return "other"
}

mode == "rows" && /^error: / {
  if (pend) print "?\t" kind_of(head) "\t0\t0\t" head
  head = substr($0, 8)
  pend = 1
  next
}

mode == "rows" && pend && /^ *--> / {
  loc = $0
  sub(/^ *--> /, "", loc)
  file = loc
  sub(/:[0-9]+:[0-9]+$/, "", file)
  line = loc
  sub(/:[0-9]+$/, "", line)
  sub(/.*:/, "", line)
  col = loc
  sub(/.*:/, "", col)
  print file "\t" kind_of(head) "\t" line "\t" col "\t" head
  pend = 0
  next
}

mode == "rows" && /^[^ ]+:[0-9]+:[0-9]+: / {
  t = $0
  file = t
  sub(/:[0-9]+:[0-9]+: .*/, "", file)
  rest = substr(t, length(file) + 2)
  line = rest
  sub(/:.*/, "", line)
  col = rest
  sub(/^[0-9]+:/, "", col)
  sub(/:.*/, "", col)
  msg = t
  sub(/^[^ ]+:[0-9]+:[0-9]+: /, "", msg)
  print file "\tnot written\t" line "\t" col "\t" msg
  next
}

mode == "group" { n++; F[n] = $1; K[n] = $2; L[n] = $3; C[n] = $4; H[n] = $5; next }

END {
  if (mode == "rows") {
    if (pend) print "?\t" kind_of(head) "\t0\t0\t" head
    exit
  }
  if (mode != "group") exit
  split("71 index or range|72 division by zero|74 grow past max|requires|not written|other", ORD, "|")
  printf "--report-all: %s: %s obligations\n", SRC, T
  for (i = 1; i <= n; i++) {
    fk[F[i] SUBSEP K[i]]++
    fc[F[i]]++
    tk[K[i]]++
    if (K[i] == "not written") nw++
  }
  for (i = 1; i <= n; i++) {
    if (i == 1 || F[i] != F[i - 1]) printf "%s: %d\n", F[i], fc[F[i]]
    if (i == 1 || F[i] != F[i - 1] || K[i] != K[i - 1]) printf "  %s: %d\n", K[i], fk[F[i] SUBSEP K[i]]
    printf "    %s:%s  %s\n", L[i], C[i], H[i]
  }
  printf "by kind:\n"
  for (j = 1; j <= 6; j++) if (ORD[j] in tk) printf "  %s: %d\n", ORD[j], tk[ORD[j]]
  printf "total: %d items (refused %d, not written %d) of %s obligations\n", n, n - nw, nw + 0, T
}
