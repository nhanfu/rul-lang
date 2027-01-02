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
# rux/build. `rux/build/ruxc prog.rul out` then compiles a program:
# asm | vfy | x64 (the fourth tool, rux, is the Rux compiler: rux < x.rux > x.rul). rux/build/rul is the `rul` command itself (rux/cli.rux).
# Usage: rux/bootstrap.sh [--quick] [seed_dir]
# What does not depend on each other is built at the same time.
# --quick: for work on the compiler or its tools. The tools already in rux/build build the new ones, in one stage:
# no seeds, and no check that two stages give the same bytes. Run the full bootstrap before a commit.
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
      Q=
      if [ "${1-}" = --quick ]; then Q=--quick; shift; fi
      if [ $# -gt 0 ]; then WA=$(wsl.exe -e wslpath -a "$(cygpath -w "$1")" | tr -d '\r'); fi
      exec wsl.exe -e env RUX_BOOTSTRAP_IN_WSL=1 bash -c "cd '$WR' && exec bash rux/bootstrap.sh $Q '$WA'"
    fi
    ;;
esac
set -eu
QUICK=0
if [ "${1-}" = --quick ]; then QUICK=1; shift; fi
S=$(cd "$(dirname "$0")" && pwd)
SEED=${1:-$S/seed}
O=$S/build
mkdir -p "$O"
# all PID...: wait for every job, then stop when one of them failed
all() {
  local p bad=0
  for p in "$@"; do wait "$p" || bad=1; done
  [ $bad = 0 ] || exit 1
}
src_of() { # the source of tool $1: rux/<name>.rux when it exists (built through the rux of the same stage), else rux/<name>.rul
  case $1 in
    hdr) echo "$S/hdr/hdr.rux" ;;
    *) if [ -f "$S/$1.rux" ]; then echo "$S/$1.rux"; else echo "$S/$1.rul"; fi ;;
  esac
}
# The sources of the compiler and its tools write their regions without `mut`: seed-rux, which lowers rux.rux in stage 1,
# does not know the mark yet. Their one warning for it is left out here; every other line of stderr is kept.
quiet_mut() {
  local failed=$O/failed.$BASHPID
  rm -f "$failed"
  { { "$@" 2>&1 >&3 3>&- || : > "$failed"; } | { grep -v 'warning: .* is written by the called function: write `mut' >&2 || true; }; } 3>&1
  [ ! -e "$failed" ] || { rm -f "$failed"; return 1; }
}
step() { # asm vfy x64 name stage -> $O/name.<stage>; vfy may be "-" (no verifier)
  src=$(src_of "$4")
  case $src in
    *.rux) if [ "$4" = rux ]; then
             case $5 in q) RUXC=$O/rux ;; s1) RUXC=$S/seed-rux/rux ;; s2) RUXC=$O/rux.s1 ;; *) RUXC=$O/rux.s2 ;; esac
           else RUXC=$O/rux.$5; fi
           quiet_mut "$RUXC" "$4.rux" "--lib=$S/../stdlib" "--lib=$S" < "$src" > "$O/$4.lowered.rul" || { echo "bootstrap: rux fails on $src"; exit 1; }
           # the seed asm does not know the `wrap` mark (D-N54), and stage 1 tools run without --overflow-trap
           if [ "$5" = s1 ]; then sed -i 's/ pol=wrap$//' "$O/$4.lowered.rul"; fi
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
# stage ASM VFY X64 NAME: every tool built with those three; rux first, the other sources are lowered by it
stage() {
  local t pids=()
  step "$1" "$2" "$3" rux "$4"
  for t in asm vfy x64 hdr; do step "$1" "$2" "$3" $t "$4" & pids+=($!); done
  all "${pids[@]}"
}
if [ $QUICK = 1 ]; then
  for t in rux asm vfy x64; do [ -x "$O/$t" ] || { echo "bootstrap: --quick needs rux/build/$t: run a full bootstrap first"; exit 1; }; done
  stage "$O/asm" "$O/vfy" "$O/x64" q
  for t in asm vfy x64 hdr rux; do mv "$O/$t.q" "$O/$t"; rm -f "$O/$t.rl"; done
else
  stage "$SEED/asm" - "$SEED/x64" s1
  stage "$O/asm.s1" "$O/vfy.s1" "$O/x64.s1" s2
  stage "$O/asm.s2" "$O/vfy.s2" "$O/x64.s2" s3
  for t in asm vfy x64 hdr rux; do
    cmp -s "$O/$t.s2" "$O/$t.s3" || { echo "bootstrap: $t stage 2 and stage 3 differ"; exit 1; }
  done
  for t in asm vfy x64 hdr rux; do mv "$O/$t.s3" "$O/$t"; rm -f "$O/$t.s1" "$O/$t.s2" "$O/$t.rl"; done
fi
cat > "$O/ruxc" <<'SH'
#!/bin/sh
# ruxc [--lock] [--shared] [--no-kernel] [--dev] [--allow-unverified] [--wgsl=FILE] [--spirv=FILE] [--gpu=wgpu|vulkan] [--gpu-order=..] [--gpu-fail=..] [--ir] [--lib=DIR ...] prog.rul|prog.rux out: compile a Rul program (a .rux file goes through rux first) to an x86_64 Linux executable
# (assemble, verify, generate code; stops at the first step that fails). --shared builds a shared
# object from the export table, as `rul build --shared` does; without it the program is an executable.
# --ir writes the verified image to out instead, for another backend (rux/wasm).
# --dev is for quick edit loops: no obligations and no kernel check, and a warning that the program is not proved.
# --report-all (a .rux file only) lists every refused obligation and every obligation the front end did not write, grouped by
# file and by kind (rux/report_all.awk), on stdout; it writes no program, and exits 0 only when nothing is refused or unwritten.
# --wgsl=FILE also writes the WGSL of the gpu kernels of a .rux program, only when the program is proved;
# --spirv=FILE writes their SPIR-V module for Vulkan the same way.
# --gpu-order=reverse|interleave runs the simulator's invocations in another order; --gpu-fail=noadapter|lost@N|oom@N
# makes gpu_open fail, or the Nth GPU operation (and, for lost, every later one), to test the Err branches.
# --gpu=wgpu builds gpu_open and the other calls against librux_gpu.so (rux/gpu/host) instead of the CPU simulator;
# the program must be proved, and it needs that library at run time (LD_LIBRARY_PATH). --gpu=vulkan is the same with the
# kernels as SPIR-V, run directly on Vulkan by the librux_gpu.so of rux/gpu/host/build_vk.sh.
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
WG=
SPV=
GPU=
SIM=
IR=
LK=
RA=
L=
NL='
'
rux() { (IFS=$NL; set -f; exec "$D/rux" "$@" $GPU $SIM $L "--lib=$D/../../stdlib" "--lib=$D/../rux" "--lib=$D/../.."); }
sum() { sha256sum | cut -c1-64; }
key() {
  rux "$1" $MK --units "--lib=$2" < "$3" > "$P.d" 2> /dev/null || return 1
  ! grep -q '^package ' "$P.d" || return 1
  { printf '%s\n' "$RH" "$D" "$L" "$1" "$2" "$GPU" "$SIM"; cat "$P.d"
    { printf '%s\n' "$3"; sed 's/^[^ ]* //' "$P.d"; } | tr '\n' '\0' | xargs -0 sha256sum || echo failed; } > "$P.k"
  ! grep -qx failed "$P.k" || return 1
  sum < "$P.k"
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
# ra_report SRC OBLIGATIONS: the report of --report-all for SRC. The stderr of the front end and of the kernel is in $O.ra;
# it is grouped by file and kind (rux/report_all.awk). The report goes to stdout. Exits 1 when an obligation is refused or
# not written, 0 otherwise (all proved).
ra_report() {
  s=$1
  T=$(cat "$2" 2> /dev/null | grep -c '^obligation ' || :)
  [ -e "$O.ra" ] || : > "$O.ra"
  TAB=$(printf '\t')
  awk -v mode=rows -f "$D/report_all.awk" "$O.ra" | LC_ALL=C sort -t "$TAB" -k1,1 -k2,2 -k3,3n -k4,4n > "$O.rows"
  if [ -s "$O.rows" ]; then
    awk -v mode=group -v SRC="$s" -v T="$T" -F "$TAB" -f "$D/report_all.awk" "$O.rows"
    exit 1
  fi
  if [ -s "$O.ra" ]; then cat "$O.ra"; exit 1; fi
  echo "--report-all: $s: $T obligations, all proved; no program is written"
  exit 0
}
# store SRC NAME: put a copy of the file SRC in the cache of the whole program (beside the module cache), atomically
store() {
  mkdir -p "$PC" 2> /dev/null && cp "$1" "$PC/tmp.$$" 2> /dev/null && mv "$PC/tmp.$$" "$PC/$2" 2> /dev/null || rm -f "$PC/tmp.$$"
}
# kernel FILE ERR: the proof kernel on the obligations FILE; its stderr goes to ERR. Only an acceptance is kept, under the
# digest of the obligations and of the kernel, so a hit is the same answer the kernel would give.
kernel() {
  KK=
  if [ -n "$PC" ]; then
    KK=k.$({ printf '%s\n' "$KH"; sum < "$1"; } | sum)
    if [ -f "$PC/$KK" ]; then : > "$2"; return 0; fi
  fi
  "$D/oblig" < "$1" > /dev/null 2> "$2" || return 1
  if [ -n "$KK" ]; then store /dev/null "$KK"; fi
}
# generate MODE NAME OUT ERR: the obligations of the whole program (MODE --oblig, --oblig-data or --oblig-jumps). A
# result that was written is kept under the digest of every source that goes into it (the units list), the rux binary,
# rux.toml and the mode; a failure is never kept.
generate() {
  GK=
  P=$O.main
  if [ -n "$PC" ]; then
    MK=
    GK=$(key "$2" "$(dirname "$2")" "$2") && GK=p.$({ printf '%s %s\n' "$1" "$GK"; [ -z "$MF" ] || sum < "$(dirname "$2")/rux.toml"; } | sum) || GK=
    if [ -n "$GK" ] && [ -s "$PC/$GK" ] && cp "$PC/$GK" "$3" 2> /dev/null; then : > "$4"; return 0; fi
  fi
  rux "$2" $1 < "$2" > "$3" 2> "$4" || return 1
  if [ -n "$GK" ] && [ -s "$3" ]; then
    MK=
    NOW=$(key "$2" "$(dirname "$2")" "$2") && NOW=p.$({ printf '%s %s\n' "$1" "$NOW"; [ -z "$MF" ] || sum < "$(dirname "$2")/rux.toml"; } | sum) || NOW=
    if [ "$GK" = "$NOW" ]; then store "$3" "$GK"; fi
  fi
}
# module NAME ROOT FILE: the obligations of one module and the kernel. A module without obligations is type checked
# here too; its output and exit code are kept, and replayed in module order
module() {
  if obligations "$1" "$2" "$3"; then
    if kernel "$P.n" "$P.e"; then echo proved; else echo refused; fi
  elif rux "$1" $MK "--lib=$2" < "$3" > "$P.o" 2> "$P.a"; then
    echo alone 0
  else
    echo alone $?
  fi > "$P.s"
}
unit() {
  I=$((I + 1)); MK=--module; W=module
  case $m in package) MK=--package; W=package; m=${f%% *}; f=${f#* } ;; esac
}
# after a refusal by the kernel: a program with a typed hole `?NAME: T` also names the hole, since the refusal is
# about what the hole must satisfy
holes() {
  grep -q '?' "$1" || return 0
  rux "$1" < "$1" > /dev/null 2> "$E" || grep 'this hole is not filled' "$E" >&2 || :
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
    --wgsl=*) WG=${1#--wgsl=}; shift ;;
    --spirv=*) SPV=${1#--spirv=}; shift ;;
    --gpu=wgpu|--gpu=vulkan) GPU=$1; shift ;;
    --gpu-order=reverse|--gpu-order=interleave|--gpu-fail=noadapter|--gpu-fail=lost@[1-9]*|--gpu-fail=oom@[1-9]*) SIM="$SIM${SIM:+$NL}$1"; shift ;;
    --gpu-order=*|--gpu-fail=*) echo "ruxc: unknown $1 (--gpu-order=reverse|interleave, --gpu-fail=noadapter|lost@N|oom@N)" >&2; exit 1 ;;
    --ir) IR=1; shift ;;
    --lock) LK=1; shift ;;
    --report-all) RA=1; shift ;;
    --lib=*) L="$L$NL$1"; shift ;;
    *) break ;;
  esac
done
# --lock prog.rux: write rux.lock next to the program, from its rux.toml and packages (rux/rx/lock.rux); nothing is built
if [ -n "$LK" ]; then
  case $1 in *.rux) ;; *) echo "ruxc: --lock: $1 is not a .rux program" >&2; exit 2 ;; esac
  LT=$(dirname "$1")/rux.lock
  if rux "$1" --lock < "$1" > "$LT.tmp.$$" && mv "$LT.tmp.$$" "$LT"; then exit 0; fi
  rm -f "$LT.tmp.$$"
  exit 1
fi
[ -z "$DEV" ] || echo "ruxc: warning: --dev: $1 is NOT PROVED: no obligations and no proof kernel; do not release this program" >&2
if [ -n "$RA" ]; then
  case $1 in *.rux) ;; *) echo "ruxc: --report-all: $1 is not a .rux program: only a .rux program has proof obligations" >&2; exit 2 ;; esac
  [ -z "$NK" ] && [ -z "$SH" ] || { echo "ruxc: --report-all reports the proof: drop --dev, --no-kernel and --shared" >&2; exit 2; }
fi
PR=
NV=
MF=
[ ! -f "$(dirname "$1")/rux.toml" ] || MF=1
case $1 in
  *.rux)
    if [ -z "$NK" ] && [ -n "$SH" ]; then NV="a --shared library gets no proof obligations"; fi
    if [ -z "$NK" ] && [ -z "$SH" ]; then
      if [ ! -x "$D/oblig" ]; then echo "ruxc: the proof kernel $D/oblig is missing (build it first, or pass --no-kernel)" >&2; exit 1; fi
      O=$(mktemp)
      trap 'rm -f "$T" "$V" "$X" "$E" "$O" "$O".*' EXIT
      C=${RUX_OBLIG_CACHE-${HOME:+$HOME/.cache/rux-oblig}}
      J=$(nproc 2> /dev/null) || J=1
      PC=
      if [ -n "$C" ]; then PC=$C-program; RH=$(sum < "$D/rux"); KH=$(sum < "$D/oblig"); fi
      ( if generate --oblig "$1" "$O" "$O.g"; then echo proved; else echo none; fi > "$O.s" ) &
      # --report-all checks the whole program only (the report is the whole program's refusals, not one module at a time)
      if [ -z "$RA" ] && { [ -n "$MF" ] || grep -q 'use  *[A-Za-z_][A-Za-z0-9_]*\.' "$1"; }; then
        rux "$1" --units < "$1" > "$O.u"
        # a part of a module (`part DIR.FILE`) is not checked alone, where it has no arenas: it is checked with its module
        PT=$(while read -r m f; do sed -n 's/^part  *\([A-Za-z0-9_]*\)\.\([A-Za-z0-9_]*\).*/\1\/\2.rux/p' "${f##* }"; done < "$O.u" | tr '\n' ' ')
        awk -v P="$PT" '{ n = split(P, a, " "); for (i = 1; i <= n; i++) if ($NF == a[i] || substr($NF, length($NF) - length(a[i])) == "/" a[i]) next; print }' "$O.u" > "$O.w" && mv "$O.w" "$O.u"
        # J jobs at a time, the biggest module first. A job starts when it gets one of the J lines of the pipe, and
        # puts a line back when it ends
        I=0
        while read -r m f; do
          unit
          printf '%s %s %s %s %s\n' "$(wc -c < "$f")" "$I" "$MK" "$m" "$f"
        done < "$O.u" | sort -k1,1nr -k2,2n > "$O.b"
        mkfifo "$O.q"
        exec 3<> "$O.q"
        j=0
        while [ $j -lt "$J" ]; do echo >&3; j=$((j + 1)); done
        while read -r _ I MK m f; do
          read -r _ <&3
          P=$O.$I
          ( trap 'echo >&3' EXIT; module "$m" "$(dirname "$1")" "$f" ) &
        done < "$O.b"
        wait
        exec 3>&-
        I=0
        while read -r m f; do
          unit
          r=$(cat "$O.$I.s" 2> /dev/null) || r=
          case $r in
            proved) ;;
            refused) echo "ruxc: the $W $m is refused by the proof kernel" >&2; cat "$O.$I.e" >&2; exit 1 ;;
            alone\ *) cat "$O.$I.o"; cat "$O.$I.a" >&2; [ "$r" = "alone 0" ] || exit "${r#alone }" ;;
            *) echo "ruxc: the check of the $W $m did not finish" >&2; exit 1 ;;
          esac
        done < "$O.u"
      fi
      wait
      if [ "$(cat "$O.s")" = proved ]; then
        if ! merged "$1"; then cat "$E" >&2; exit 1; fi
        if ! kernel "$O" "$E"; then [ -z "$RA" ] || { cat "$E" >> "$O.ra"; ra_report "$1" "$O"; }; cat "$E" >&2; holes "$1"; exit 1; fi
        PR=--proved
      elif [ "$(head -n 1 "$1")" = "# proof_index" ]; then
        if ! generate --oblig-jumps "$1" "$O" "$O.g"; then cat "$O.g" >&2; exit 1; fi
        if ! merged "$1" || ! kernel "$O" "$E"; then [ -z "$RA" ] || { cat "$E" >> "$O.ra"; ra_report "$1" "$O"; }; cat "$E" >&2; exit 1; fi
        PR=--proved
      else
        NV="the proof obligations cannot be written"
        if ! generate --oblig-data "$1" "$O" "$O.g"; then
          NV="$NV: $(grep -v '^warning:' "$O.g" | head -n 1)"
        elif ! merged "$1"; then
          NV="$NV: $(head -n 1 "$E")"
        elif kernel "$O" "$E"; then
          NV=; PR=--proved
        else
          cp "$E" "$O.g"
          NV="the proof kernel refuses the obligations: $(head -n 1 "$E"), $(sed -n 's/^ *--> //p' "$E" | head -n 1)"
        fi
      fi
      if [ -n "$RA" ]; then
        if [ -n "$NV" ]; then
          grep -v '^warning:' "$O.g" >> "$O.ra" 2> /dev/null || :
          [ -s "$O.ra" ] || printf '%s:0:0: %s\n' "$1" "$NV" >> "$O.ra"
          ra_report "$1" "$O"
        fi
        ra_report "$1" "$O"
      fi
    fi
    if ! rux "$1" $PR --mark-narrowing < "$1" > "$X" 2> "$E"; then
      cat "$E" >&2
      if [ -n "$NV" ] && grep -q ' needs a proved program$' "$E"; then echo "ruxc: NOT VERIFIED: $1: $NV" >&2; fi
      exit 1
    fi
    cat "$E" >&2
    if [ -z "$NK" ] && [ -z "$PR" ] && grep -q '^# sized integers:' "$X"; then
      echo "ruxc: $1 uses a sized integer type and must be proved" >&2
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
        r=$(sed -n "s/^arena \([A-Za-z_][A-Za-z0-9_]*\): [a-z0-9]* slot $s\\b.*/\1/p" "$1" | head -n 1)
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
    echo "ruxc: NOT VERIFIED: $1: $NV" >&2
    if [ -n "$SH" ]; then W="a library keeps the run-time checks (a trap is the status of the call)"; else W="the code has no run-time checks"; fi
    echo "ruxc: nothing is written; --allow-unverified builds it without a proof; $W" >&2
    exit 1
  fi
  echo "ruxc: warning: NOT VERIFIED: $1: $NV" >&2
fi
if [ -n "$IR" ]; then cat "$V" > "$2"; exit 0; fi
if [ -n "$GPU" ] && [ -n "$SIM" ]; then
  echo "ruxc: --gpu-order and --gpu-fail are for the CPU simulator, not $GPU" >&2
  exit 1
fi
if [ -n "$WG$SPV$GPU" ] && [ -z "$PR" ]; then
  echo "ruxc: --wgsl, --spirv and --gpu need a proved .rux program: the GPU does not check an index" >&2
  exit 1
fi
# a library gets no proof obligations, so it keeps the run-time checks: a wrong index is a status, not a wild access
"$D/x64" $SH ${SH:+--checks} < "$V" > "$2"
chmod +x "$2"
if [ -n "$WG" ]; then rux "$1" --wgsl < "$1" > "$WG" 2> "$E" || { cat "$E" >&2; exit 1; }; fi
if [ -n "$SPV" ]; then rux "$1" --spirv < "$1" > "$SPV" 2> "$E" || { cat "$E" >&2; exit 1; }; fi
SH
cp "$S/verr_rux.sed" "$S/verr_rux_fn.awk" "$S/report_all.awk" "$O/"
chmod +x "$O/ruxc"
cp "$S/rewrite.sh" "$O/rul-rewrite" && chmod +x "$O/rul-rewrite"
# the other backends and tools, which the `rul` command driver runs from its own directory
sed 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/' "$S/x64.rux" > "$O/x64w.rux"
sed 's/^const TARGET_DARWIN = 0$/const TARGET_DARWIN = 1/' "$S/aarch64.rux" > "$O/aarch64_macos.rux"
# report-issue: its parts (rux/issue/parts/*.rux, in name order) are joined into one program here (not committed)
cat "$S"/issue/parts/*.rux > "$O/report_issue.rux"
pids=()
for t in "x64w $O/x64w.rux" "a64 $S/aarch64.rux" "a64m $O/aarch64_macos.rux" "opt $S/opt/opt.rux" \
    "tier0 $S/tier0/tier0.rux" "tier2 $S/tier2/tier2.rux" "decompile $S/tools/decompile/decompile.rux" \
    "report_issue $O/report_issue.rux" \
    "link $S/tools/link/link.rux" "diag $S/tools/diag/diag.rux" "rl_reader $S/rl_reader.rux" "oblig $S/proof/oblig.rux"; do
  set -- $t
  { quiet_mut "$O/ruxc" --no-kernel "--lib=$S" "$2" "$O/$1" || { echo "bootstrap: $1 does not build"; exit 1; }; } &
  pids+=($!)
done
# the `rul` command driver
{ quiet_mut "$O/ruxc" --no-kernel "$S/cli.rux" "$O/rul" || { echo "bootstrap: rul does not build"; exit 1; }; } &
pids+=($!)
# rul-bench: the same driver with BENCH = 1 (the bench functions of rux/cli.rux)
sed 's/^const BENCH = 0$/const BENCH = 1/' "$S/cli.rux" > "$O/bench.rux"
{ quiet_mut "$O/ruxc" --no-kernel "--lib=$S" "$O/bench.rux" "$O/rul-bench" || { echo "bootstrap: rul-bench does not build"; exit 1; }; } &
pids+=($!)
all "${pids[@]}"
rm -f "$O/x64w.rux" "$O/aarch64_macos.rux" "$O/bench.rux"
echo "bootstrap: ok, asm $(wc -c < "$O/asm") bytes, vfy $(wc -c < "$O/vfy") bytes, x64 $(wc -c < "$O/x64") bytes, $([ $QUICK = 1 ] && echo "--quick: one stage, not compared" || echo "stage 2 == stage 3")"
