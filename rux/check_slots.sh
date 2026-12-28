#!/bin/sh
# rux/check_slots.sh: no two globals of one program share a slot (doc/design/chore-plan.md, B7).
# A program keeps its globals in one region, a word for each `const G_NAME = N`. The constants are spread over the modules
# of the program, so two modules can take the same N without an error. For each program below, of the constants that index
# the region (`REGION[G_NAME`, `gget(REGION, defs::G_NAME`): every N has one name, and N is inside the region. Then two changed
# copies of the x64 backend show that the check fails. Not seen: a global of several words (`REGION[G_NAME + i]`) that runs
# into the next one.
# Usage: rux/check_slots.sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
slots() { # slots NAME REGION MAIN DIR...: MAIN is the file that declares REGION, DIR the directories of its modules
  name=$1; reg=$2; main=$3; shift 3
  size=$(sed -nE "s/^region $reg: i64 .*(max|len) ([0-9]+).*/\\2/p" "$main")
  [ -n "$size" ] || { echo "FAIL $name: no region $reg in $main"; return 1; }
  find "$main" "$@" -name '*.rux' > "$W/files"
  xargs grep -ohE "\\b$reg(\\[|, )([a-z0-9_]+::)?G_[A-Z0-9_]+" < "$W/files" | sed -E "s/.*[^A-Z0-9_]//" | sort -u > "$W/used"
  xargs grep -HE '^const G_[A-Z0-9_]+ *= *[0-9]+' < "$W/files" |
    sed -E 's|^(.*):const (G_[A-Z0-9_]+) *= *([0-9]+).*|\3 \2 \1|' | sort -k1,1n -k2,2 |
    awk -v p="$name" -v size="$size" -v used="$W/used" '
      BEGIN { while ((getline x < used) > 0) use[x] = 1 }
      !($2 in use) { next }
      { sub(/.*\/rux\//, "", $3); n++ }
      !($1 in at) { at[$1] = $2; file[$1] = $3 }
      at[$1] != $2 { print "FAIL " p ": slot " $1 " is " at[$1] " (" file[$1] ") and " $2 " (" $3 ")"; bad = 1 }
      size + 0 <= $1 + 0 { print "FAIL " p ": slot " $1 " (" $2 ", " $3 ") is outside the region, " size " words"; bad = 1 }
      END { if (n == 0) { print "FAIL " p ": no slots found"; bad = 1 } else if (!bad) print "PASS " p ": " n " slots of " size; exit bad }'
}
S=$R/rux
count() { if "$@"; then pass=$((pass+1)); else fail=$((fail+1)); fi; }
count slots x64 r_globals "$S/x64.rux" "$S/x6"
count slots aarch64 r_globals "$S/aarch64.rux" "$S/a64"
count slots asm r_globals "$S/asm.rux" "$S/am"
count slots cli r_globals "$S/cli.rux" "$S/cl"
count slots rux r_globals "$S/rux.rux" "$S/rx"
count slots vfy r_globals "$S/vfy.rux" "$S/vf"
count slots tier0 r_globals "$S/tier0/tier0.rux" "$S/tier0/t0"
count slots opt r_g "$S/opt/opt.rux" "$S/opt/o"
count slots wasm glob "$S/wasm/wasm.rux" "$S/wasm/w"
count slots link r_g "$S/tools/link/link.rux" "$S/tools/link/lk"
count slots decompile r_g "$S/tools/decompile/decompile.rux" "$S/tools/decompile/dc"
mutant() { # mutant NAME SED: the x64 backend with defs.rux changed must fail
  rm -rf "$W/m" && mkdir -p "$W/m/rux" && cp "$S/x64.rux" "$W/m/rux/" && cp -r "$S/x6" "$W/m/rux/" &&
    sed -i "$2" "$W/m/rux/x6/defs.rux"
  if cmp -s "$S/x6/defs.rux" "$W/m/rux/x6/defs.rux"; then echo "FAIL $1: the change does not apply"; fail=$((fail+1))
  elif slots x64 r_globals "$W/m/rux/x64.rux" "$W/m/rux/x6" > /dev/null; then echo "FAIL $1"; fail=$((fail+1))
  else echo "PASS $1"; pass=$((pass+1)); fi
}
mutant "two names of one slot are found" 's/^const G_PRT_PATH = .*/const G_PRT_PATH = 40/'
mutant "a slot outside the region is found" 's/^const G_PRT_PATH = .*/const G_PRT_PATH = 9000/'
echo "slots: pass=$pass fail=$fail"
[ $fail -eq 0 ]
