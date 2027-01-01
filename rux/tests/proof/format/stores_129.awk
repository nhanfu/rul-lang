BEGIN {
  for (i = 0; i <= 128; i++) print "store reg " i " " i + 1 " s 0"
}
