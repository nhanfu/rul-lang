#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
RULC=${RULC:-$R/rux/build/rulc}
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
export RUX_OBLIG_CACHE=
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
build() { rm -f "$W/out"; (cd "$W" && "$RULC" "$@" out) > "$W/log" 2> "$W/err"; code=$?; }
refused() {
  [ "$code" != 0 ] || bad "$1: exit 0"
  grep -q "^rulc: NOT VERIFIED: $2" "$W/err" || bad "$1: no NOT VERIFIED line: $(head -n 1 "$W/err")"
  [ ! -e "$W/out" ] && ok || bad "$1: an output file is written"
}
allowed() {
  [ "$code" = 0 ] && [ -x "$W/out" ] || { bad "$1: does not build: $(head -n 1 "$W/err")"; return; }
  grep -q "^rulc: warning: NOT VERIFIED: $2" "$W/err" && ok || bad "$1: no warning"
}
cat > "$W/loop.rux" <<'EOF'
cap STDIO | DIVERGE

entry fn main() -> i64 {
  var i = 0
  loop {
    break if i == 3
    i += 1
  }
  sys_exit(i)
  return 0
}
EOF
cat > "$W/gap.rux" <<'EOF'
cap STDIO

entry fn main() -> i64 {
  switch sys_argc() {
    0 => { sys_exit(3) }
    2 => { sys_exit(4) }
  }
  return 0
}
EOF
cat > "$W/proved.rux" <<'EOF'
entry fn main() -> i64 {
  return 0
}
EOF
cat > "$W/shared.rux" <<'EOF'
export fn twice(x: i64) -> i64 @c_export("twice") {
  return x + x
}

entry fn main() -> i64 {
  return 0
}
EOF
cat > "$W/sized.rux" <<'EOF'
cap STDIO | DIVERGE

entry fn main() -> i64 {
  var x: u8 = sys_argc()
  var i = 0
  loop {
    break if i == 3
    i += 1
  }
  sys_exit(i64(x))
  return 0
}
EOF
cat > "$W/data.rux" <<'EOF'
cap STDIO

data words {
  A = "ab\ncd\x41"
}

arena out: u8 slot 0 len 16

entry fn main() -> i64 {
  var i = 0
  while i < A.len && i < 16 @bound(16) {
    if 0 <= i && i < 16 {
      out[i] = words[A.off + i]
    }
    i += 1
  }
  sys_write(1, out, 0, 6)
  sys_exit(0)
  return 0
}
EOF
cat > "$W/data_oob.rux" <<'EOF'
cap STDIO

data words {
  A = "abc"
}

entry fn main() -> i64 {
  sys_exit(i64(words[sys_argc() + 3]))
  return 0
}
EOF
cat > "$W/data_gap.rux" <<'EOF'
cap STDIO

data words {
  A = "abc"
}

arena out: u8 slot 0 len 16

entry fn main() -> i64 {
  out[sys_argc()] = words[0]
  return 0
}
EOF
build data.rux
[ "$code" = 0 ] && ! grep -q 'NOT VERIFIED' "$W/err" && [ "$("$W/out" | od -An -tx1 | tr -d ' \n')" = 61620a636441 ] && ok || bad "a proved program that reads data: $(head -n 1 "$W/err")"
build data_oob.rux
[ "$code" = 0 ] && { "$W/out"; [ $? = 71 ]; } && ok || bad "a read past the data is not stopped by the run-time check: $(head -n 1 "$W/err")"
build data_gap.rux; refused "data_gap" data_gap.rux
grep -q 'the proof kernel refuses' "$W/err" && ok || bad "data_gap: the kernel message is missing"
build --allow-unverified data_gap.rux; allowed "data_gap allowed" data_gap.rux
build gap.rux; refused "gap" gap.rux
grep -q 'the proof obligations cannot be written: gap.rux:4:3: the cases leave a gap' "$W/err" && ok || bad "gap: the reason is missing"
build --allow-unverified gap.rux; allowed "gap allowed" gap.rux
[ -x "$W/out" ] && { "$W/out"; [ $? = 3 ] && ok || bad "gap: wrong exit code"; }
build loop.rux
[ "$code" = 0 ] && ! grep -q 'NOT VERIFIED' "$W/err" && { "$W/out"; [ $? = 3 ]; } && ok || bad "a proved loop: $(head -n 1 "$W/err")"
build proved.rux
[ "$code" = 0 ] && [ -x "$W/out" ] && ! grep -q 'NOT VERIFIED' "$W/err" && ok || bad "a proved program: $(head -n 1 "$W/err")"
build --shared shared.rux; refused "shared" shared.rux
build --shared --allow-unverified shared.rux; allowed "shared allowed" shared.rux
build --allow-unverified sized.rux
[ "$code" != 0 ] && grep -q 'must be proved' "$W/err" && ok || bad "a sized integer program is built without a proof"
build --no-kernel loop.rux
[ "$code" = 0 ] && ok || bad "--no-kernel: $(head -n 1 "$W/err")"
# the slots of rux.rux and of its modules (rux/rx, module-state.md section 12)
D=$(sed -n 's/^const \(G_[A-Z0-9_]*\) = \([0-9][0-9]*\)$/\2/p' "$R/rux/rux.rux" "$R"/rux/rx/*.rux | sort | uniq -d)
[ -z "$D" ] && ok || bad "rux.rux gives two G_ slots the value $D"
echo "unverified: pass=$pass fail=$fail"
[ $fail -eq 0 ]
