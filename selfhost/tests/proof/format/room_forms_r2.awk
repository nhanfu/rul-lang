BEGIN {
  for (i = 0; i < 64; i++) one = one " 0"
  print "cell c1 reg 0 1*i\ncell c2 reg 1 1*i"
  for (n = 1; n <= 4096; n++) {
    print "obligation " n "\nat a\nwhat w\nnote n\nhelp h"
    print "hyp ssa 1*a\nhyp ssa -1*a"
    for (i = 0; i < 62; i++) print "hyp ssa 0"
    print "goal 0"
    print n == 1 ? "rule R1" one " 1" : "rule R2 1 2 0 1"
  }
}
