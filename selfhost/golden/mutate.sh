#!/bin/sh
# selfhost/golden/mutate.sh SRC DST SEED: POSIX sh port of selfhost/vfy/mutate.py (no Python). Writes a deterministic single-field mutant of the .rl image SRC to DST, rehashed like mutate.py; SEED "-" only rehashes SRC.
set -u
cp "$1" "$2" || exit 1
f=$2 g=$2.tmp P=1099511628211 B=-3750763034362895579
seed=$3
s=1; [ "$seed" != "-" ] && s=$((seed + 1))
rnd() { s=$(( (s * 1103515245 + 12345) & 2147483647 )); R=$(( (s >> 16) % $1 )); }
rd() { set -- $(od -An -v -tu1 -j "$1" -N "$2" "$f"); V=0; m=1; for c; do V=$((V + c * m)); m=$((m * 256)); done; }
le() { o=""; i=0; while [ $i -lt $2 ]; do o="$o $(( ($1 >> (8 * i)) & 255 ))"; i=$((i + 1)); done; echo $o; }
put() { o=$1; shift; esc=""; n=0
  for v in "$@"; do esc="$esc\\0$((v / 64))$((v / 8 % 8))$((v % 8))"; n=$((n + 1)); done
  { head -c "$o" "$f"; printf '%b' "$esc"; tail -c +$((o + n + 1)) "$f"; } > "$g" && mv "$g" "$f"; }
fold() { for c in $(od -An -v -tu1 -j "$1" -N "$2" "$f"); do h=$(( (h ^ c) * P )); done; }
rehash() {
  rd 24 4; na=$V; rd 28 4; np=$V; rd 32 4; nn=$V
  rd 40 4; cdl=$V; rd 44 4; lkl=$V; rd 48 4; ffl=$V; rd 52 4; exl=$V
  cd=$((64 + 16 * (na + np + nn))); h=$B
  fold 64 $((cd - 64)); off=$cd
  for pair in 213:$cdl 214:$lkl 215:$ffl 216:$exl; do
    t=${pair%%:*}; l=${pair#*:}
    if [ "$l" -ne 0 ]; then
      h=$(( (h ^ t) * P )); for x in $(le "$l" 8); do h=$(( (h ^ x) * P )); done
      fold "$off" "$l"
    fi
    off=$((off + l))
  done
  put 8 $(le "$h" 8)
}
if [ "$seed" != "-" ]; then
  rnd 1; rnd 1; rnd 1
  rd 24 4; na=$V; rd 28 4; np=$V; rd 32 4; nn=$V
  nb=$((64 + 16 * (na + np)))
  rnd "$nn"; i=$R; o=$((nb + 16 * i))
  rnd 8; kind=$R
  if [ $kind -eq 6 ] && [ "$np" -eq 0 ]; then kind=7; fi
  case $kind in
    0|1) rd $((o + 8 + 4 * kind)) 4; v=$V; rnd 6
      case $R in 0) d=-2;; 1) d=-1;; 2) d=1;; 3) d=2;; 4) d=7;; 5) d=40;; esac
      if [ $kind -eq 1 ]; then case $R in 5) d=65536;; esac; fi
      x=$((v + d)); [ $x -lt 0 ] && x=0; x=$((x & 4294967295)); put $((o + 8 + 4 * kind)) $(le "$x" 4) ;;
    2) rnd 6; set -- 17 33 49 81 36 40; shift $R; put $((o + 1)) "$1" ;;
    3) rd $((o + 3)) 1; x=$V; rnd 6
      case $R in 0|1|2|3) x=$R;; 4) x=$((x + 1));; 5) [ $x -gt 0 ] && x=$((x - 1)) || x=0;; esac
      put $((o + 3)) $((x & 255)) ;;
    4) set -- 2 5 6 7 8 9 16 17 19 20 22 24 25 37 40 41 42 44 46 56 57 80 81 82 83 84 85 86 87 88 89 90 96 97 98 99 100 101 102 103 104 105 112 113 115 116 120
      rnd $#; shift $R; put $o "$1" ;;
    5) j=$((i + 1)); [ $j -gt $((nn - 1)) ] && j=$((nn - 1)); oj=$((nb + 16 * j))
      set -- $(od -An -v -tu1 -j "$o" -N 16 "$f"); RA="$*"
      set -- $(od -An -v -tu1 -j "$oj" -N 16 "$f"); RB="$*"
      put "$o" $RB; put "$oj" $RA ;;
    6) rnd "$np"; k=$R; po=$((64 + 16 * na + 16 * k)); rnd 4
      case $R in 0) f2=2;; 1) f2=4;; 2) f2=8;; 3) f2=12;; esac
      if [ $f2 -eq 2 ]; then rnd 12; put $((po + 2)) $(le "$R" 2)
      else rd $((po + f2)) 4; v=$V; rnd 5
        case $R in 0) d=-1;; 1) d=1;; 2) d=3;; 3) d=-3;; 4) d=100;; esac
        x=$((v + d)); [ $x -lt 0 ] && x=0; x=$((x & 4294967295)); put $((po + f2)) $(le "$x" 4); fi ;;
    7) rnd 2
      if [ $R -eq 0 ]; then rnd 6; set -- 0 8 256 264 16 32; shift $R; put 16 $(le "$1" 8)
      else rnd $((nn + 2)); put 36 $(le "$R" 4); fi ;;
  esac
fi
rehash
rm -f "$g"
