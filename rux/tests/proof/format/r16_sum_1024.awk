function ob(n) { print "obligation " n "\nat a\nwhat w\nnote n\nhelp h" }
function form(p, n,   i, s) {
  s = ""
  for (i = 0; i < n; i++) s = s (i ? " " : "") "1*" p sprintf("%c", 97 + i)
  return s
}
BEGIN {
  for (i = 0; i < 15; i++) for (j = 0; j < 3; j++) {
    a = "p" sprintf("%c", 97 + i)
    b = "q" sprintf("%c", 97 + j)
    print "mono mono$2$" a "$" b " " a " " b
  }
  ob(1)
  print "hyp guard " form("p", 15)
  print "hyp guard " form("q", 3)
  for (i = 0; i < 62; i++) print "hyp guard " form("p", (i == 0) ? 13 : 15)
  print "goal " form("p", 15)
  s = "rule R16 1 2 1"
  for (i = 0; i < 63; i++) s = s " 0"
  print s " 1 0"
}
