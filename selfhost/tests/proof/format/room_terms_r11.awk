function form(c, k,   i, s) {
  for (i = 0; i < 14; i++) s = s (i ? " " : "") c "*" sprintf("%c", 97 + i)
  return s (k ? " " k : "")
}
BEGIN {
  h = "\nat a\nwhat w\nnote n\nhelp h"
  print "obligation 1" h "\nhyp ssa " form(2) " -1*v -1\nhyp ssa 1*v\ngoal 1*v\nrule R1 0 1 1"
  print "obligation 2" h "\ngoal 1*v\nrule R4 v " form(2) " 1"
  for (n = 3; n <= 4096; n++) {
    print "obligation " n h
    for (i = 0; i < 12; i++) print "hyp ssa " form(1)
    print "hyp ssa " form(1, -1)
    print "goal " form(1)
    print "rule R11 v 2 " form(1)
  }
}
