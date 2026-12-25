function r(n) { return int(rand() * n) }
function op(k, a, b) { print k, a, b; ops++ }
function who() { return rand() < 0.5 ? r(6) : r(70) }
function add(a, n) { op(20 + n, a, r(200)) }
function look() { op(9, 0, 0); op(10, 0, 0); op(11, 0, 0) }
function exact(a, n) { op(7, a, 0); add(a, n); op(1, a, n + 1); op(1, a, n + 2) }
function last(a, b, c) { op(4, a, b); op(0, a, c); op(0, b, c + 1); op(5, a, b); op(5, b, a) }
function some() { return rand() < 0.4 ? 64 * (1 + r(8)) : rand() < 0.8 ? 1 + r(200) : 1 + r(3000) }
function wide(  i) {
  for (i = 0; i < 1100; i++) op(0, i, i % 256)
  look(); op(12, 1100, 0); look()
  op(4, 1050, 7); op(4, 9, 7); add(5, 64); add(5, 1)
  for (i = 0; i < 1024; i += 3) op(7, i, 0)
  look(); add(1030, 64); add(1030, 1); op(8, 0, 0); look()
  add(1030, 1); add(1031, 500); op(5, 1030, 1031); op(4, 2, 1031); op(1, 1031, 500)
  for (i = 1032; i < 1100; i++) add(i, 64)
  op(8, 0, 0); look()
}
function full() {
  op(0, 0, 1); add(1, 65600); look(); add(0, 80); op(4, 0, 1); op(4, 2, 1); op(5, 0, 1)
  op(1, 1, 65473); op(1, 1, 65474); op(7, 0, 0); op(8, 0, 0); look(); add(1, 70); look(); op(7, 1, 0); look(); op(8, 0, 0); look()
}
BEGIN {
  srand(seed)
  if (seed == "wide") { wide(); exit }
  if (seed == "full") { full(); exit }
  look()
  for (i = 0; i < 70; i++) add(i, 64 * (1 + i % 3))
  op(7, 3, 0); op(4, 69, 5); op(4, 3, 5); op(6, 3, 5); look(); op(8, 0, 0); look(); op(8, 0, 0)
  exact(9, 65); exact(8, 128); last(8, 9, 7); last(9, 10, 7)
  while (ops < n) {
    if (rand() < 0.01) for (j = 0; j < 70; j++) if (rand() < 0.5) op(7, j, 0); else add(j, some())
    x = rand()
    a = who(); b = who()
    if (x < 0.12) op(0, a, r(256))
    else if (x < 0.20) op(1, a, rand() < 0.7 ? r(12) : r(3000))
    else if (x < 0.23) op(2, a, 0)
    else if (x < 0.27) op(3, a, 0)
    else if (x < 0.38) op(4, a, b)
    else if (x < 0.46) op(5, a, b)
    else if (x < 0.54) op(6, a, b)
    else if (x < 0.70) op(7, a, 0)
    else if (x < 0.74) op(8, 0, 0)
    else if (x < 0.78) look()
    else if (x < 0.80) exact(a, some())
    else if (x < 0.82) last(a, a == b ? 69 - a : b, r(200))
    else add(a, some())
  }
}
