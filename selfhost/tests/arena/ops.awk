function r(n) { return int(rand() * n) }
function op(k, a, b) { print k, a, b }
function who() { return rand() < 0.5 ? r(6) : r(70) }
BEGIN {
  srand(seed)
  op(1, 0, 2)
  for (i = 0; i < 70; i++) op(0, i, 32 + i)
  op(7, 3, 0); op(4, 69, 5); op(4, 68, 5); op(4, 3, 5); op(6, 3, 5)
  op(1031, 1, r(200)); op(1, 1, 1025); op(1, 1, 1026); op(4, 2, 1); op(5, 2, 1); op(1, 2, 1025)
  op(1029, 4, 1); op(0, 4, 2); op(2, 4, 0); op(0, 4, 3); op(2, 4, 0)
  for (i = 0; i < 70; i++) if (rand() < 0.6) op(7, i, 0)
  for (i = 0; i < n; i++) {
    if (i % 400 == 399) for (j = 0; j < 70; j++) op(rand() < 0.5 ? 0 : 7, j, r(256))
    x = rand()
    a = who(); b = who()
    if (x < 0.20) op(0, a, r(256))
    else if (x < 0.32) op(1, a, rand() < 0.7 ? r(12) : r(1030))
    else if (x < 0.36) op(2, a, 0)
    else if (x < 0.42) op(3, a, 0)
    else if (x < 0.56) op(4, a, b)
    else if (x < 0.68) op(5, a, b)
    else if (x < 0.78) op(6, a, b)
    else if (x < 0.92) op(7, a, 0)
    else if (x < 0.98) op(8 + r(40), a, r(200))
    else op(8 + r(1100), a, r(200))
  }
}
