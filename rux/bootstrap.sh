#!/bin/bash
# rux/bootstrap.sh: build the Rul toolchain from its Rul sources, without Rust.
#
# Starts from the seed binaries in rux/seed (asm: .rul -> .rl, x64: .rl -> x86_64 ELF).
# Stage 1 builds the assembler, the verifier and the backend from source with the seeds
# (the seeds have no verifier, so stage 1 images are not verified). Stage 2 builds all three
# again with the stage 1 tools, now with every image going through the stage 1 verifier,
# and stage 3 does the same with the stage 2 tools. Stage 2 and stage 3 must be byte for
# byte the same (stage 1 can differ when the sources generate different code than the
# seeds; rux/seed can then be refreshed from rux/build). The tools land in
# rux/build. `rux/build/rulc prog.rul out` then compiles a program:
# asm | vfy | x64 (the fourth tool, rux, is the Rux compiler: rux < x.rux > x.rul). rux/build/rul is the `rul` command itself (rux/cli.rux).
# Usage: rux/bootstrap.sh [seed_dir]
#
# On Windows (Git Bash, MSYS, Cygwin) the seeds cannot run: they are x86_64 Linux programs. The script
# then runs itself in the default WSL distribution (wsl.exe) and leaves the results in rux/build of this
# checkout, which Windows and WSL share. The build itself needs no change: it is the Linux build.
case $(uname -s) in
  MINGW*|MSYS*|CYGWIN*)
    if [ -z "${RUX_BOOTSTRAP_IN_WSL-}" ]; then
      command -v wsl.exe > /dev/null 2>&1 || { echo "bootstrap: the seeds are Linux programs: install WSL (wsl.exe) to build on Windows" >&2; exit 1; }
      R=$(cd "$(dirname "$0")/.." && pwd)
      WR=$(wsl.exe -e wslpath -a "$(cygpath -w "$R")" | tr -d '\r')
      WA=
      if [ $# -gt 0 ]; then WA=$(wsl.exe -e wslpath -a "$(cygpath -w "$1")" | tr -d '\r'); fi
      exec wsl.exe -e env RUX_BOOTSTRAP_IN_WSL=1 bash -c "cd '$WR' && exec bash rux/bootstrap.sh '$WA'"
    fi
    ;;
esac
set -eu
S=$(cd "$(dirname "$0")" && pwd)
SEED=${1:-$S/seed}
O=$S/build
mkdir -p "$O"
src_of() { # the source of tool $1: rux/<name>.rux when it exists (built through the rux of the same stage), else rux/<name>.rul
  case $1 in
    hdr) echo "$S/hdr/hdr.rux" ;;
    *) if [ -f "$S/$1.rux" ]; then echo "$S/$1.rux"; else echo "$S/$1.rul"; fi ;;
  esac
}
step() { # asm vfy x64 name stage -> $O/name.<stage>; vfy may be "-" (no verifier)
  src=$(src_of "$4")
  case $src in
    *.rux) if [ "$4" = rux ]; then
             case $5 in s1) RUXC=$S/seed-rux/rux ;; s2) RUXC=$O/rux.s1 ;; *) RUXC=$O/rux.s2 ;; esac
           else RUXC=$O/rux.$5; fi
           "$RUXC" "$4.rux" "--lib=$S/../stdlib" "--lib=$S" < "$src" > "$O/$4.lowered.rul" || { echo "bootstrap: rux fails on $src"; exit 1; }
           "$1" < "$O/$4.lowered.rul" > "$O/$4.rl"; rm -f "$O/$4.lowered.rul" ;;
    *) "$1" < "$src" > "$O/$4.rl" ;;
  esac
  if [ "$2" != - ]; then
    "$2" < "$O/$4.rl" > "$O/$4.vrl" || { echo "bootstrap: $4 does not verify"; exit 1; }
    mv "$O/$4.vrl" "$O/$4.rl"
  fi
  "$3" < "$O/$4.rl" > "$O/$4.$5"
  chmod +x "$O/$4.$5"
}
for t in rux asm vfy x64 hdr; do step "$SEED/asm" - "$SEED/x64" $t s1; done
for t in rux asm vfy x64 hdr; do step "$O/asm.s1" "$O/vfy.s1" "$O/x64.s1" $t s2; done
for t in rux asm vfy x64 hdr; do step "$O/asm.s2" "$O/vfy.s2" "$O/x64.s2" $t s3; done
for t in asm vfy x64 hdr rux; do
  cmp -s "$O/$t.s2" "$O/$t.s3" || { echo "bootstrap: $t stage 2 and stage 3 differ"; exit 1; }
done
for t in asm vfy x64 hdr rux; do mv "$O/$t.s3" "$O/$t"; rm -f "$O/$t.s1" "$O/$t.s2" "$O/$t.rl"; done
cat > "$O/rulc" <<'SH'
#!/bin/sh
# rulc [--shared] [--no-kernel] [--dev] [--allow-unverified] [--lib=DIR ...] prog.rul|prog.rux out: compile a Rul program (a .rux file goes through rux first) to an x86_64 Linux executable
# (assemble, verify, generate code; stops at the first step that fails). --shared builds a shared
# object from the export table, as `rul build --shared` does; without it the program is an executable.
# --dev is for quick edit loops: no obligations and no kernel check, and a warning that the program is not proved.
# For a .rux file a verifier error `node #N` is reported as `prog.rux:LINE: ...`, using the `# prog.rux:LINE`
# comments that rux writes before each statement.
set -e
D=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp)
V=$(mktemp)
X=$(mktemp)
E=$(mktemp)
trap 'rm -f "$T" "$V" "$X" "$E"' EXIT
SH=
NK=
DEV=
AU=
L=
NL='
'
rux() { (IFS=$NL; set -f; exec "$D/rux" "$@" $L "--lib=$D/../../stdlib" "--lib=$D/../rux" "--lib=$D/../.."); }
sum() { sha256sum | cut -c1-64; }
key() {
  rux "$1" $MK --units "--lib=$2" < "$3" > "$P.d" 2> /dev/null || return 1
  { printf '%s\n' "$RH" "$D" "$L" "$1" "$2"; sum < "$3"
    while read -r n p; do printf '%s %s\n' "$n" "$p"; sum < "$p" || return 1; done < "$P.d"; } | sum
}
obligations() {
  K=
  if [ -n "$C" ]; then
    K=$(key "$1" "$2" "$3") || K=
    if [ -n "$K" ] && [ -s "$C/$K" ] && cp "$C/$K" "$P.n" 2> /dev/null; then return 0; fi
  fi
  rux "$1" $MK --oblig "--lib=$2" < "$3" > "$P.n" 2> /dev/null || return 1
  if [ -n "$K" ] && [ "$K" = "$(key "$1" "$2" "$3")" ] && mkdir -p "$C" 2> /dev/null; then
    cp "$P.n" "$C/tmp.$$.$I" 2> /dev/null && mv "$C/tmp.$$.$I" "$C/$K" 2> /dev/null || rm -f "$C/tmp.$$.$I"
  fi
}
module() {
  if obligations "$1" "$2" "$3"; then
    if "$D/oblig" < "$P.n" > /dev/null 2> "$P.e"; then echo proved; else echo refused; fi
  else
    echo alone
  fi > "$P.s"
}
unit() {
  I=$((I + 1)); MK=--module; W=module
  case $m in package) MK=--package; W=package; m=${f%% *}; f=${f#* } ;; esac
}
merged() {
  [ -z "$MF" ] || return 0
  U=$(sed -n 's/^use \([A-Za-z_][A-Za-z0-9_]*\)$/\1/p' "$1")
  if [ -n "$U" ]; then
    sh "$D/../proof/merge_use.sh" "$D/../../packages/math" $U < "$O" > "$O.m" 2> "$E" && mv "$O.m" "$O"
  fi
}
while :; do
  case $1 in
    --shared) SH=--shared; shift ;;
    --no-kernel) NK=1; shift ;;
    --dev) NK=1; DEV=1; shift ;;
    --allow-unverified) AU=1; shift ;;
    --lib=*) L="$L$NL$1"; shift ;;
    *) break ;;
  esac
done
[ -z "$DEV" ] || echo "rulc: warning: --dev: $1 is NOT PROVED: no obligations and no proof kernel; do not release this program" >&2
PR=
NV=
MF=
[ ! -f "$(dirname "$1")/rux.toml" ] || MF=1
case $1 in
  *.rux)
    if [ -z "$NK" ] && [ -n "$SH" ]; then NV="a --shared library gets no proof obligations"; fi
    if [ -z "$NK" ] && [ -z "$SH" ]; then
      if [ ! -x "$D/oblig" ]; then echo "rulc: the proof kernel $D/oblig is missing (build it first, or pass --no-kernel)" >&2; exit 1; fi
      O=$(mktemp)
      trap 'rm -f "$T" "$V" "$X" "$E" "$O" "$O".*' EXIT
      C=${RUX_OBLIG_CACHE-${HOME:+$HOME/.cache/rux-oblig}}
      J=$(nproc 2> /dev/null) || J=1
      ( if rux "$1" --oblig < "$1" > "$O" 2> "$O.g"; then echo proved; else echo none; fi > "$O.s" ) &
      if [ -n "$MF" ] || grep -q 'use  *[A-Za-z_][A-Za-z0-9_]*\.' "$1"; then
        rux "$1" --units < "$1" > "$O.u"
        if [ -n "$C" ]; then RH=$(sum < "$D/rux"); fi
        I=0
        while read -r m f; do
          unit
          P=$O.$I
          module "$m" "$(dirname "$1")" "$f" &
          if [ $((I % J)) = 0 ]; then wait; fi
        done < "$O.u"
        wait
        I=0
        while read -r m f; do
          unit
          case $(cat "$O.$I.s") in
            proved) ;;
            refused) echo "rulc: the $W $m is refused by the proof kernel" >&2; cat "$O.$I.e" >&2; exit 1 ;;
            alone) rux "$m" $MK "--lib=$(dirname "$1")" < "$f" ;;
            *) echo "rulc: the check of the $W $m did not finish" >&2; exit 1 ;;
          esac
        done < "$O.u"
      fi
      wait
      if [ "$(cat "$O.s")" = proved ]; then
        if ! merged "$1"; then cat "$E" >&2; exit 1; fi
        if ! "$D/oblig" < "$O" > /dev/null 2> "$E"; then cat "$E" >&2; exit 1; fi
        PR=--proved
      elif [ "$(head -n 1 "$1")" = "# proof_index" ]; then
        if ! rux "$1" --oblig-jumps < "$1" > "$O" 2> "$O.g"; then cat "$O.g" >&2; exit 1; fi
        if ! merged "$1" || ! "$D/oblig" < "$O" > /dev/null 2> "$E"; then cat "$E" >&2; exit 1; fi
        PR=--proved
      else
        NV="the proof obligations cannot be written"
        if ! rux "$1" --oblig-data < "$1" > "$O" 2> "$O.g"; then
          NV="$NV: $(grep -v '^warning:' "$O.g" | head -n 1)"
        elif ! merged "$1"; then
          NV="$NV: $(head -n 1 "$E")"
        elif "$D/oblig" < "$O" > /dev/null 2> "$E"; then
          NV=; PR=--proved
        else
          cp "$E" "$O.g"
          NV="the proof kernel refuses the obligations: $(head -n 1 "$E"), $(sed -n 's/^ *--> //p' "$E" | head -n 1)"
        fi
      fi
    fi
    if ! rux "$1" $PR --mark-narrowing < "$1" > "$X" 2> "$E"; then
      cat "$E" >&2
      if [ -n "$NV" ] && grep -q ' needs a proved program$' "$E"; then echo "rulc: NOT VERIFIED: $1: $NV" >&2; fi
      exit 1
    fi
    cat "$E" >&2
    if [ -z "$NK" ] && [ -z "$PR" ] && grep -q '^# sized integers:' "$X"; then
      echo "rulc: $1 uses a sized integer type and must be proved" >&2
      [ -z "$SH" ] && cat "$O.g" >&2
      exit 1
    fi
    "$D/asm" < "$X" > "$T" ;;
  *) "$D/asm" < "$1" > "$T" ;;
esac
if ! "$D/vfy" $SH < "$T" > "$V" 2> "$E"; then
  n=$(sed -n 's/.*node #\([0-9][0-9]*\).*/\1/p' "$E" | head -n 1)
  case $1 in
    *.rux)
      if [ -n "$n" ]; then
        l=$("$D/asm" --lines < "$X" | sed -n "$((n + 1))p")
        c=$(awk -v L="$l" 'NR <= L && /^# .*:[0-9]+$/ { c = $0 } END { sub(/^# /, "", c); print c }' "$X")
        [ -n "$c" ] && { printf '%s: ' "$c" >&2; }
      fi ;;
  esac
  case $1 in
    *.rux)
      # the node number, the proof index and the capability bits are internal: the messages of the
      # kinds below are written in Rux terms; any other kind is printed as the verifier writes it
      sed -E 's/verify error at node #[0-9]+: /verify error: /' "$E" > "$E.m"
      for s in $(sed -n 's/.*slot: \([0-9][0-9]*\).*/\1/p' "$E.m" | sort -u); do
        r=$(sed -n "s/^region \([A-Za-z_][A-Za-z0-9_]*\): [a-z0-9]* slot $s\\b.*/\1/p" "$1" | head -n 1)
        [ -n "$r" ] && sed -i "s/slot: $s\\b/region $r/g" "$E.m"
      done
      sed -E -i 's/verify error: InvalidRefinementProof \{ proof_idx: [0-9]+, bound_hi: ([0-9]+), arena_len: ([0-9]+) \}$/verify error: the index bound proof is refused (bound \1 for a region of \2 elements); the index must stay below the region length/' "$E.m"
      sed -E -i 's/verify error: ShapeMismatch \{ left: ([A-Za-z]+) .*, right: ([A-Za-z]+) \}$/verify error: the operands have different shapes: \1 and \2/' "$E.m"
      cap=$(sed -n 's/^verify error: MissingCapability { required: \([0-9]*\), actual: [0-9]* }$/\1/p' "$E.m")
      if [ -n "$cap" ]; then
        case $cap in 8) n=DIVERGE ;; 16) n=FS_READ ;; 32) n=FS_WRITE ;; 64) n=NET ;; 256) n=STDIO ;; 512) n=TASK ;; 1024) n=FFI ;; *) n= ;; esac
        if [ -n "$n" ]; then sed -i "s/^verify error: MissingCapability.*/verify error: the program needs the capability $n (add \`cap $n\`) or a bound for each loop/" "$E.m"
        else sed -i "s/^verify error: MissingCapability.*/verify error: the program needs a capability it does not declare/" "$E.m"; fi
      fi
      sed -E -f "$D/verr_rux.sed" "$E.m" | awk -f "$D/verr_rux_fn.awk" "$X" - > "$E.n" || cp "$E.m" "$E.n"
      cat "$E.n" >&2
      rm -f "$E.m" "$E.n" ;;
    *) cat "$E" >&2 ;;
  esac
  exit 1
fi
if [ -n "$NV" ]; then
  if [ -z "$AU" ]; then
    echo "rulc: NOT VERIFIED: $1: $NV" >&2
    echo "rulc: nothing is written; --allow-unverified builds it with the run-time checks and without a proof" >&2
    exit 1
  fi
  echo "rulc: warning: NOT VERIFIED: $1: $NV" >&2
fi
"$D/x64" $SH < "$V" > "$2"
chmod +x "$2"
SH
cp "$S/verr_rux.sed" "$S/verr_rux_fn.awk" "$O/"
chmod +x "$O/rulc"
# the other backends and tools, which the `rul` command driver runs from its own directory
sed 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/' "$S/x64.rux" > "$O/x64w.rux"
sed 's/^const TARGET_DARWIN = 0$/const TARGET_DARWIN = 1/' "$S/aarch64.rux" > "$O/aarch64_macos.rux"
# report-issue: its parts (rux/issue/parts/*.rux, in name order) are joined into one program here (not committed)
cat "$S"/issue/parts/*.rux > "$O/report_issue.rux"
for t in "x64w $O/x64w.rux" "a64 $S/aarch64.rux" "a64m $O/aarch64_macos.rux" "opt $S/opt/opt.rux" \
    "tier0 $S/tier0/tier0.rux" "tier2 $S/tier2/tier2.rux" "decompile $S/tools/decompile/decompile.rux" \
    "report_issue $O/report_issue.rux" \
    "link $S/tools/link/link.rux" "rl_reader $S/rl_reader.rux" "oblig $S/proof/oblig.rux"; do
  set -- $t
  "$O/rulc" --no-kernel "--lib=$S" "$2" "$O/$1" || { echo "bootstrap: $1 does not build"; exit 1; }
done
rm -f "$O/x64w.rux" "$O/aarch64_macos.rux"
# the `rul` command driver
"$O/rulc" --no-kernel "$S/cli.rux" "$O/rul"
# rul-bench: the same driver with BENCH = 1 (the bench functions of rux/cli.rux)
sed 's/^const BENCH = 0$/const BENCH = 1/' "$S/cli.rux" > "$O/bench.rux"
"$O/rulc" --no-kernel "--lib=$S" "$O/bench.rux" "$O/rul-bench" || { echo "bootstrap: rul-bench does not build"; exit 1; }
rm -f "$O/bench.rux"
echo "bootstrap: ok, asm $(wc -c < "$O/asm") bytes, vfy $(wc -c < "$O/vfy") bytes, x64 $(wc -c < "$O/x64") bytes, stage 2 == stage 3"
