#!/bin/sh
# rux/check_proof.sh [NAME...]: the memory-safety proof pipeline (doc/design/rux-proof.md, D-P10, D-M1).
#
# The kernel rux/proof/oblig.rux is built with ruxc. Then, for every rux/tests/proof/NAME.rux (or the NAMEs given):
#   NAME.rerr   plain `rux` must fail with exactly this stderr and an empty stdout
#   otherwise   plain `ruxc` must build the program; `rux NAME.rux --oblig` must write the obligations; the kernel must
#               accept them: stdout = NAME.out, exit 0. With NAME.err the kernel must refuse them instead: stderr =
#               NAME.err, stdout empty, exit 1. NAME.oblig (when it exists) must equal the obligations byte for byte.
# For every rux/tests/proof/ir/NAME.oblig: `oblig --print` must reproduce the file byte for byte (IR round trip).
# For every rux/tests/proof/mutants/NAME.oblig: the kernel must refuse it: stdout empty, exit 1, stderr = mutants/NAME.err.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
T=$R/rux/tests/proof
. "$R/rux/run_cache.sh"
ok() { echo "@ok"; }
bad() { echo "FAIL $1: $2"; }
test_one() {
for n in "$1"; do
  src=$T/$n.rux
  [ -f "$src" ] || { bad "$n" "missing $src"; continue; }
  ok=1
  if [ -f "$T/$n.rerr" ]; then
    if (cd "$T" && "$B/rux" "$n.rux" < "$src" > "$W/out" 2> "$W/err"); then bad "$n" "rux accepted a program that must fail"; continue; fi
    [ -s "$W/out" ] && { bad "$n" "stdout not empty on error"; continue; }
    cmp -s "$W/err" "$T/$n.rerr" || { bad "$n" "error text differs: $(head -n 1 "$W/err")"; continue; }
    ok
    continue
  fi
  nk=; [ -f "$T/$n.err" ] || [ -f "$T/$n.gerr" ] || [ -f "$T/$n.merr" ] && nk=--no-kernel
  if ! (cd "$T" && "$B/ruxc" $nk "$n.rux" "$W/$n.exe") > /dev/null 2> "$W/err"; then
    bad "$n" "ruxc rejects the program: $(head -n 1 "$W/err")"; continue
  fi
  if [ -f "$T/$n.gerr" ]; then
    # D-M31: the generator itself refuses the program (the proof_index switch): stdout empty, stderr = NAME.gerr
    if (cd "$T" && "$B/rux" "$n.rux" --oblig < "$src") > "$W/out" 2> "$W/err"; then bad "$n" "rux --oblig accepted a program that must fail"; continue; fi
    [ -s "$W/out" ] && { bad "$n" "stdout not empty on generator refusal"; continue; }
    cmp -s "$W/err" "$T/$n.gerr" || { bad "$n" "generator text differs: $(head -n 1 "$W/err")"; continue; }
    ok
    continue
  fi
  if ! (cd "$T" && "$B/rux" "$n.rux" --oblig < "$src") > "$W/obl" 2> "$W/err"; then
    bad "$n" "rux --oblig failed: $(head -n 1 "$W/err")"; continue
  fi
  # D-P42 (run 18): a header `use NAME` names a library certificate (packages/math/NAME.oblig). The merge (merge_use.sh)
  # puts it in front of the program's obligations; a missing file is refused there (NAME.merr = its stderr).
  uses=$(sed -n 's/^use \([A-Za-z_][A-Za-z0-9_]*\)$/\1/p' "$src")
  if [ -n "$uses" ]; then
    if ! sh "$R/rux/proof/merge_use.sh" "$R/packages/math" $uses < "$W/obl" > "$W/merged" 2> "$W/merr"; then
      if [ -f "$T/$n.merr" ] && cmp -s "$W/merr" "$T/$n.merr"; then ok; else bad "$n" "merge refused: $(head -n 1 "$W/merr")"; fi
      continue
    fi
    [ -f "$T/$n.merr" ] && { bad "$n" "the merge accepted a use that must fail"; continue; }
    mv "$W/merged" "$W/obl"
  fi
  if [ -f "$T/$n.oblig" ]; then
    cmp -s "$W/obl" "$T/$n.oblig" || { bad "$n" "obligations differ from $n.oblig"; continue; }
  fi
  if [ -f "$T/$n.err" ]; then
    if "$W/oblig" < "$W/obl" > "$W/out" 2> "$W/err"; then bad "$n" "kernel accepted the obligations"; continue; fi
    [ -s "$W/out" ] && { bad "$n" "stdout not empty on refusal"; continue; }
    cmp -s "$W/err" "$T/$n.err" || { bad "$n" "refusal text differs: $(head -n 1 "$W/err")"; continue; }
  else
    if ! "$W/oblig" < "$W/obl" > "$W/out" 2> "$W/err"; then bad "$n" "kernel refuses: $(head -n 1 "$W/err")"; continue; fi
    cmp -s "$W/out" "$T/$n.out" || { bad "$n" "kernel output differs"; continue; }
  fi
  ok
done
}
j_ir() {
for f in "$T"/ir/*.oblig; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .oblig)
  if ! "$W/oblig" --print < "$f" > "$W/p" 2> "$W/err"; then bad "ir/$n" "kernel rejects the IR: $(head -n 1 "$W/err")"; continue; fi
  cmp -s "$W/p" "$f" || { bad "ir/$n" "round trip differs"; continue; }
  ok
done
}
j_accept() {
# For every rux/tests/proof/accept/NAME.oblig (D-M19): the kernel must accept it, stdout = NAME.out, and the file
# must be canonical (`oblig --print` reproduces it byte for byte).
for f in "$T"/accept/*.oblig; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .oblig)
  if ! "$W/oblig" < "$f" > "$W/out" 2> "$W/err"; then bad "accept/$n" "kernel refuses: $(head -n 1 "$W/err")"; continue; fi
  cmp -s "$W/out" "$T/accept/$n.out" || { bad "accept/$n" "kernel output differs"; continue; }
  if ! "$W/oblig" --print < "$f" > "$W/p" 2> "$W/err"; then bad "accept/$n" "kernel rejects the IR: $(head -n 1 "$W/err")"; continue; fi
  cmp -s "$W/p" "$f" || { bad "accept/$n" "round trip differs"; continue; }
  ok
done
}
j_mutants() {
for f in "$T"/mutants/*.oblig; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .oblig)
  if "$W/oblig" < "$f" > "$W/out" 2> "$W/err"; then bad "mutant/$n" "kernel accepted a mutant"; continue; fi
  [ -s "$W/out" ] && { bad "mutant/$n" "stdout not empty on refusal"; continue; }
  cmp -s "$W/err" "$T/mutants/$n.err" || { bad "mutant/$n" "refusal text differs: $(head -n 1 "$W/err")"; continue; }
  ok
done
}
# gen_copy DIR SEDSCRIPT: a copy of the generator (rux/rux.rux and its modules in rux/rx, module-state.md section 12)
# with the sed script applied to each of its files, built by the bootstrap steps into DIR/rux_mut. Status 2 when the
# script changes no file, else that of the build. (Each `/^fn NAME(/` of these scripts names one function of one file.)
gen_copy() {
  local n= o= f=
  rm -rf "$1"; mkdir -p "$1/rx"
  n=0
  for f in "$R/rux/rux.rux" "$R"/rux/rx/*.rux; do
    case $f in */rx/*) o="$1/rx/$(basename "$f")" ;; *) o="$1/rux.rux" ;; esac
    sed "$2" "$f" > "$o"
    cmp -s "$o" "$f" || n=$((n+1))
  done
  [ "$n" = 0 ] && return 2
  cached_gen "$B" "$R/stdlib" "$1"
}
j_selfcheck() {
# D-M26: the generator checks that every call of a function with requires has its obligation (ob_call_reqs). A copy of
# the generator whose loop of ob_call_reqs skips the first goal of each requires must refuse ok_encode (a call with a requires),
# and the real generator must accept it. The copy is built by the bootstrap steps (rux, asm, vfy, x64).
# D-P56 (run 27): the goal loop of ob_call_reqs starts at 0 (`var i = 0`); the mutation is on that line.
M=$W/gen_mut
mkdir -p "$M"
gen_copy "$M" '/^fn ob_call_reqs(/,/^}/ s/^    var i = 0$/    var i = 1/'; gc=$?
if [ "$gc" = 2 ]; then
  bad "selfcheck" "the mutation did not apply to one function of rux/rux.rux and rux/rx"
elif [ "$gc" != 0 ]; then
  bad "selfcheck" "the mutant generator does not build"
else
  if (cd "$T" && "$M/rux_mut" ok_encode.rux --oblig < "$T/ok_encode.rux") > /dev/null 2> "$M/err"; then
    bad "selfcheck" "the mutant generator accepted a call without its obligation"
  elif ! grep -q "self-check" "$M/err"; then
    bad "selfcheck" "the mutant refused for another reason: $(head -n 1 "$M/err")"
  else
    ok
  fi
  if ! (cd "$T" && "$B/rux" ok_encode.rux --oblig < "$T/ok_encode.rux") > /dev/null 2>&1; then
    bad "selfcheck" "the real generator refuses ok_encode"
  else
    ok
  fi
fi
}
j_switch() {
# D-M31: the proof_index switch. A copy of the generator whose check in ob_emit never runs (the header test compares with 9
# instead of 1) must write the obligations of bad_proof_index.rux, and the kernel must refuse them; the real generator
# must refuse it with NAME.gerr (checked above).
M2=$W/gen_pi
mkdir -p "$M2"
gen_copy "$M2" '/^fn ob_emit(/,/^}/ s/r_globals\[defs::G_OBPI\] == 1 {/r_globals[defs::G_OBPI] == 9 {/'; gc=$?
if [ "$gc" = 2 ]; then
  bad "switch" "the mutation did not apply to one function of rux/rux.rux and rux/rx"
elif [ "$gc" != 0 ]; then
  bad "switch" "the mutant generator does not build"
else
  if ! (cd "$T" && "$M2/rux_mut" bad_proof_index.rux --oblig < "$T/bad_proof_index.rux") > "$M2/obl" 2> "$M2/err"; then
    bad "switch" "the mutant generator refused bad_proof_index.rux: $(head -n 1 "$M2/err")"
  elif "$W/oblig" < "$M2/obl" > /dev/null 2> /dev/null; then
    bad "switch" "the kernel accepted the obligations of the mutant generator"
  else
    ok
  fi
fi
}
j_r13() {
# D-P25 (run 13): a copy of the generator whose ob_r13_try never sets the flag of rule R13 gives ok_amgm_bound only the search,
# which has no certificate: the kernel must refuse it. The real generator writes R13 for it (checked by the test above).
M4=$W/gen_r13
mkdir -p "$M4"
gen_copy "$M4" '/^fn ob_r13_try(/,/^}/ s/r_globals\[defs::G_OBR13\] = 1$/r_globals[defs::G_OBR13] = 0/'; gc=$?
if [ "$gc" = 2 ]; then
  bad "r13" "the mutation did not apply to one function of rux/rux.rux and rux/rx"
elif [ "$gc" != 0 ]; then
  bad "r13" "the mutant generator does not build"
else
  if ! (cd "$T" && "$M4/rux_mut" ok_amgm_bound.rux --oblig < "$T/ok_amgm_bound.rux") > "$M4/obl" 2> /dev/null; then
    bad "r13" "the mutant generator refused ok_amgm_bound"
  elif "$W/oblig" < "$M4/obl" > /dev/null 2> /dev/null; then
    bad "r13" "the kernel accepted ok_amgm_bound without rule R13"
  else
    ok
  fi
fi
}
j_nosig() {
# D-M32: the substitution of rule R2 inside products. A copy of the kernel whose xadd_sig never rewrites a monomial (its lookup
# of the monomial is forced to -1; D-P76 replaced the function sig by xadd_sig) must refuse accept/sum_exit.oblig, which needs that renaming; the real kernel accepts it
# (accept/ check above). The copy is compiled by ruxc, the kernel's own compiler.
M3=$W/kern_nosig
mkdir -p "$M3"
sed '/^fn ob::xadd_sig(/,/^}/ s/  let m = ob::mono_index(ni)/  let m = -1/' "$R/rux/proof/oblig.rux" > "$M3/oblig.rux"
if cmp -s "$M3/oblig.rux" "$R/rux/proof/oblig.rux"; then
  bad "nosig" "the mutation did not apply to rux/proof/oblig.rux"
elif ! "$B/ruxc" --allow-unverified "--lib=$R/rux" "$M3/oblig.rux" "$M3/oblig" > /dev/null 2> "$M3/err"; then
  bad "nosig" "the mutant kernel does not build: $(head -n 1 "$M3/err")"
elif "$M3/oblig" < "$T/accept/sum_exit.oblig" > /dev/null 2> /dev/null; then
  bad "nosig" "the kernel without the monomial substitution accepted sum_exit"
elif "$M3/oblig" < "$T/accept/r10_const.oblig" > /dev/null 2> /dev/null || "$M3/oblig" < "$T/accept/r10_shift.oblig" > /dev/null 2> /dev/null; then
  bad "nosig" "the kernel without the monomial substitution accepted r10_const or r10_shift (D-P76)"
else
  ok
fi
}
j_relation() {
# D-M34: the R9 facts are selected by relation (ob_select_x). A copy of the generator whose selection ignores the relation
# (every fact of the window is taken, the most recent first) must not prove ok_r9_window_bound.rux: its side fact n >= 0 sits
# before thirteen lets. The copy is built by the bootstrap steps (rux, asm, vfy, x64).
M4=$W/gen_r9
mkdir -p "$M4"
gen_copy "$M4" '/^fn ob_select_np(/,/^}/ s/if ob_row_marked(r_ob, r_ob\[defs::OB_FACT + f\], ep) == 1 {/if 1 == 1 {/'; gc=$?
if [ "$gc" = 2 ]; then
  bad "relation" "the mutation did not apply to one function of rux/rux.rux and rux/rx"
elif [ "$gc" != 0 ]; then
  bad "relation" "the mutant generator does not build"
else
  if (cd "$T" && "$M4/rux_mut" ok_r9_window_bound.rux --oblig < "$T/ok_r9_window_bound.rux") > "$M4/obl" 2> /dev/null \
     && "$W/oblig" < "$M4/obl" > /dev/null 2> /dev/null; then
    bad "relation" "the generator without the relation filter still proves ok_r9_window_bound"
  else
    ok
  fi
fi
}
# D-P11 (D-M39): the Fin bound of a parameter. A copy of the generator whose call does not emit the obligations of a Fin
# argument (ob_call_fin) must accept bad_fin_call.rux, which passes an unproven value; the real generator refuses it (checked above).
# A copy whose body does not get the facts of a Fin parameter (ob_fin_facts) must not prove ok_fin.rux, whose reads need them.
mkgen() { # mkgen DIR SEDSCRIPT: a copy of the generator built by the bootstrap steps; prints nothing, sets $? 0 when built
  gen_copy "$1" "$2"
}
j_fin_call() {
M5=$W/gen_fin_call
mkgen "$M5" '/^fn ob_call(/,/^}/ s/ob_call_fin(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, f, ct)/r_globals[G_OBMD] = r_globals[G_OBMD]/'
case $? in
  2) bad "fin-call" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$M5/rux_mut" bad_fin_call.rux --oblig < "$T/bad_fin_call.rux") > "$M5/obl" 2> /dev/null \
        && "$W/oblig" < "$M5/obl" > /dev/null 2> /dev/null; then ok
     else bad "fin-call" "the generator without the Fin check does not accept bad_fin_call"; fi ;;
  *) bad "fin-call" "the mutant generator does not build" ;;
esac
}
j_fin_facts() {
M6=$W/gen_fin_facts
mkgen "$M6" '/^fn oblig_fn(/,/^}/ s/ob_fin_facts(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_text, r_ob, r_path, r_mod, f)/r_globals[2109] = r_globals[2109]/'
case $? in
  2) bad "fin-facts" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$M6/rux_mut" ok_fin.rux --oblig < "$T/ok_fin.rux") > "$M6/obl" 2> /dev/null \
        && "$W/oblig" < "$M6/obl" > /dev/null 2> /dev/null; then
       bad "fin-facts" "the generator without the Fin facts still proves ok_fin"
     else ok; fi ;;
  *) bad "fin-facts" "the mutant generator does not build" ;;
esac
}
j_r12() {
# D-P22 (run 12, item 2): the renaming of rule R12. A copy of the generator whose producer does not rename the goal (G' = G)
# must not prove ok_sum_to_bound.rux, whose exit obligations need the substitution i := n; the real generator proves it (below).
M7=$W/gen_r12
mkgen "$M7" '/^fn ob_r12_find(/,/^}/ s/var g2 = ob_rename(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, goal, a, b)/var g2 = goal/;/^fn ob_r12_find(/,/^}/ s/return ob_r12_gen(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_nm, r_path, r_mod, goal, h0, nh)$/return 0/'
case $? in
  2) bad "r12-rename" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$M7/rux_mut" ok_sum_to_bound.rux --oblig < "$T/ok_sum_to_bound.rux") > "$M7/obl" 2> /dev/null \
        && "$W/oblig" < "$M7/obl" > /dev/null 2> /dev/null; then
       bad "r12-rename" "the generator without the renaming still proves ok_sum_to_bound"
     else ok; fi ;;
  *) bad "r12-rename" "the mutant generator does not build" ;;
esac
}
# H1 (D-P65): a copy of the generator that drops the bounds obligations of the indexes in one kind of contract must accept
# the fixture of that kind (the real generator refuses each one: the .err checks above).
ctr_mutant() { # ctr_mutant NAME FIXTURE SEDSCRIPT
  mkgen "$W/gen_ctr_$1" "$3"
  case $? in
    2) bad "ctr-$1" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
    0) if (cd "$T" && "$W/gen_ctr_$1/rux_mut" "$2.rux" --oblig < "$T/$2.rux") > "$W/gen_ctr_$1/obl" 2> /dev/null \
          && "$W/oblig" < "$W/gen_ctr_$1/obl" > /dev/null 2> /dev/null; then ok
       else bad "ctr-$1" "the generator without the obligations does not accept $2"; fi ;;
    *) bad "ctr-$1" "the mutant generator does not build" ;;
  esac
}
j_ctr_mutant_all() {
ctr_mutant all bad_ctr_req '/^fn ob_ctr_idx(/,/^}/ s/obc::ob_bounds(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, e, 0, 1)$/obc::ob_bounds(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, e, 0, 0)/'
}
j_ctr_mutant_requires() {
ctr_mutant requires bad_ctr_req '/^fn oblig_fn(/,/^}/ s/ob7::ob_ctr_list(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, r_ob\[defs::OB_REQ + f\], 1)$/r_globals[2109] = r_globals[2109]/'
}
j_ctr_mutant_ensures() {
ctr_mutant ensures bad_ctr_ens '/^fn ob_ens_ret(/,/^}/ s/ob7::ob_ctr_list(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, c, 3)$/r_globals[2109] = r_globals[2109]/'
}
j_ctr_mutant_invariant() {
ctr_mutant invariant bad_ctr_inv '/^fn ob_stmt(/,/^}/ s/ob7::ob_ctr_walk(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, r_ast\[(inv << 3) + defs::A_A\])$/r_globals[2109] = r_globals[2109]/'
}
j_ctr_mutant_over_all() {

# D-P71: a copy of the generator that drops the overflow obligations of contracts (all operations; the body of a forall;
# only the right operand) must accept the fixture that needs them.
ctr_mutant over-all bad_ctr_over_ens '/^fn ob_ctr_fit(/,/^}/ s/^  let sm = r_globals\[defs::G_OBMATH\]$/  if 0 <= x {\n    return 0\n  }\n&/'
}
j_ctr_mutant_over_forall() {
ctr_mutant over-forall bad_ctr_over_forall '/^fn ob_ctr_idx(/,/^}/ s/ob_ctr_forall(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, e)$/r_globals[2109] = r_globals[2109]/'
}
j_ctr_mutant_range_all() {

# H3 (D-P66): a copy of the generator without the range obligations of the syscalls or of the FFI buffers (all of them, one
# kind of call, one of the three goals) must accept the fixture that needs them (the real generator refuses it: the .err
# checks above). The last one widens the constant ranges that are decided without obligations.
ctr_mutant range-all bad_sys_len '/^fn ob_call(/,/^}/ s/ob_call_ranges(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, ct, ab, na)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_range_sys() {
ctr_mutant range-sys bad_sys_off '/^fn ob_sys_range(/,/^}/ s/ob_range(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, ct, .*)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_range_ffi() {
ctr_mutant range-ffi bad_ffi_range '/^fn ob_call_ranges(/,/^}/ s/ob_ffi_range(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, x, .*)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_range_off() {
ctr_mutant range-off bad_sys_neg '/^fn ob_range(/,/^}/ s/ob_emit(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, 16, at, off, at)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_range_len() {
ctr_mutant range-len bad_sys_negn '/^fn ob_range(/,/^}/ s/ob_emit(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, 16, at, ob1::ob_lin_sum(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, n, .*)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_range_end() {
ctr_mutant range-end bad_sys_end '/^fn ob_range(/,/^}/ s/ob_emit(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, 16, at, end, at)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_range_const() {
ctr_mutant range-const bad_sys_len '/^fn ob_range(/,/^}/ s/ \&\& b <= lo - a {$/ {/'
}
# Ranged arenas (rux-ranges.md): a copy of the generator without one or both store obligations must accept the fixture that
# needs them; a copy that no longer visits the store must refuse ok_rng by the self-check of rng::done.
j_rng_hi() {
ctr_mutant rng-hi bad_rng_store '/^fn ob_range_store(/,/^}/ s/ob_sum_try(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, hi, v, -1)/ob_sum_try(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, v, v, -1)/;/^fn ob_range_store(/,/^}/ s/ob1::ob_lin_sum(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, hi, v, -1)/ob1::ob_lin_sum(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, v, v, -1)/'
}
j_rng_lo() {
ctr_mutant rng-lo bad_rng_store_low '/^fn ob_range_store(/,/^}/ s/ob1::ob_lin_sum(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, v, lo, -1)/ob1::ob_lin_sum(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, v, v, -1)/'
}
j_rng_miss() {
mkgen "$W/gen_rng_miss" '/^fn ob_stmt(/,/^}/ s/ob_range_store(r_src, .*)$/r_globals[2109] = r_globals[2109]/'
case $? in
  2) bad "rng-miss" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$W/gen_rng_miss/rux_mut" ok_rng.rux --oblig < "$T/ok_rng.rux") > /dev/null 2> "$W/gen_rng_miss/err"; then
       bad "rng-miss" "a store without its obligation was not refused"
     elif ! grep -q "did not reach" "$W/gen_rng_miss/err"; then bad "rng-miss" "refused for another reason: $(head -n 1 "$W/gen_rng_miss/err")"
     else ok; fi ;;
  *) bad "rng-miss" "the mutant generator does not build" ;;
esac
}
opm() {
  mkgen "$W/gen_opm_$1" "$4"
  case $? in
    2) echo "the mutation did not apply to one function of rux/rux.rux and rux/rx"; return ;;
    0) ;;
    *) echo "the mutant generator does not build"; return ;;
  esac
  for x in $3; do
    got=refuse
    if (cd "$T" && "$W/gen_opm_$1/rux_mut" "$x.rux" --oblig < "$T/$x.rux") > "$W/gen_opm_$1/$x" 2> /dev/null \
      && "$W/oblig" < "$W/gen_opm_$1/$x" > /dev/null 2> /dev/null; then got=accept; fi
    [ $got = "$2" ] || echo "the mutant generator: $x is $got, want $2"
  done
}
j_opm_unchecked() {
opm unchecked refuse "$OPS" "$NN" > "$W/opm.unchecked"
if [ -s "$W/opm.unchecked" ]; then bad "op-unchecked" "$(head -n 1 "$W/opm.unchecked")"; else ok; fi
}
j_opm_premises() {
opm premises accept "bad_div_neg bad_bit_and bad_bit_xor bad_shift_neg bad_wrap_add bad_wrap_sub" "$NN;$PE" > "$W/opm.premises"
if [ -s "$W/opm.premises" ]; then bad "op-premises" "$(head -n 1 "$W/opm.premises")"; else ok; fi
}
j_opm_float() {
opm float accept bad_float_guard '/^fn ob_cond(/,/^}/ s/r_ast\[(c << 3) + defs::A_E\] == defs::Y_F64 || //' > "$W/opm.float"
if [ -s "$W/opm.float" ]; then bad "op-float" "$(head -n 1 "$W/opm.float")"; else ok; fi
}
j_opm_reqrest() {
opm reqrest accept "bad_req_ne bad_req_or" '/^fn ob_call_reqs(/,/^}/ s/ob_req_rest(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, fe, 0, ct, c)$/unm = 0/' > "$W/opm.reqrest"
if [ -s "$W/opm.reqrest" ]; then bad "op-reqrest" "$(head -n 1 "$W/opm.reqrest")"; else ok; fi
}
j_opm_ensparam() {
opm ensparam accept "bad_ens_param bad_ens_spec_old bad_ens_or_old" '/^fn ob_ens_names(/,/^}/ s/return 1 - ob_cnt_touches(r_src, r_toks, r_ast, .*)$/return 1/' > "$W/opm.ensparam"
if [ -s "$W/opm.ensparam" ]; then bad "op-ensparam" "$(head -n 1 "$W/opm.ensparam")"; else ok; fi
}
j_opm_orcase() {
# O1: a copy of the generator that writes only the first side of a disjunction must accept bad_ens_or; one whose records of
# disjunctions stay after their call is out of scope must accept bad_ens_or_scope.
opm orcase accept bad_ens_or '/^fn dj_go(/,/^}/ s/break if s == 2 /break if s == 1 /' > "$W/opm.orcase"
if [ -s "$W/opm.orcase" ]; then bad "op-orcase" "$(head -n 1 "$W/opm.orcase")"; else ok; fi
}
j_opm_orscope() {
opm orscope accept bad_ens_or_scope '/^fn dj_next(/,/^}/ s/if r_ob\[defs::OB_MARK + r_ob\[d + 7\]\] == ep {/if 1 == 1 {/;/^fn dj_next(/,/^}/ s/if ob1::ob_lin_same(r_ob, .*) == 1 {$/if 1 == 1 {/' > "$W/opm.orscope"
if [ -s "$W/opm.orscope" ]; then bad "op-orscope" "$(head -n 1 "$W/opm.orscope")"; else ok; fi
}
j_opm_enscall() {
opm enscall refuse "ok_ens_call ok_ens_rec" '/^fn ob_call(/,/^}/ s/ob_call_ens(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, g, res)$/r_globals[G_OBMD] = r_globals[G_OBMD]/' > "$W/opm.enscall"
if [ -s "$W/opm.enscall" ]; then bad "op-enscall" "$(head -n 1 "$W/opm.enscall")"; else ok; fi
}
j_opm_r12gen() {
opm r12gen refuse "ok_pin_exit ok_pin_big ok_pin_shift" '/^fn ob_r12_find(/,/^}/ s/return ob_r12_gen(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_nm, r_path, r_mod, goal, h0, nh)$/return 0/' > "$W/opm.r12gen"
if [ -s "$W/opm.r12gen" ]; then bad "op-r12gen" "$(head -n 1 "$W/opm.r12gen")"; else ok; fi
}
j_opm_lpscale() {
opm lpscale refuse ok_sum_thousand '/^fn ob_lp(/,/^}/ s/sc == 12/sc == 0/' > "$W/opm.lpscale"
if [ -s "$W/opm.lpscale" ]; then bad "op-lpscale" "$(head -n 1 "$W/opm.lpscale")"; else ok; fi
}
j_wrap() {
mkdir -p "$W/kern_wrap"
sed '/^fn ob::xprod(/,/^}/ s/if cp > 268435456 || cp < -268435456 {/if cp != cp {/' "$R/rux/proof/oblig.rux" > "$W/kern_wrap/oblig.rux"
if cmp -s "$W/kern_wrap/oblig.rux" "$R/rux/proof/oblig.rux"; then
  bad "r12-wrap" "the mutation did not apply to rux/proof/oblig.rux"
elif ! "$B/ruxc" --allow-unverified "--lib=$R/rux" "$W/kern_wrap/oblig.rux" "$W/kern_wrap/oblig" > /dev/null 2> "$W/kern_wrap/err"; then
  bad "r12-wrap" "the mutant kernel does not build: $(head -n 1 "$W/kern_wrap/err")"
elif "$W/kern_wrap/oblig" < "$T/mutants/r12_wrap.oblig" > /dev/null 2> /dev/null; then ok
else bad "r12-wrap" "the kernel without the bound refuses r12_wrap"; fi
if "$W/kern_wrap/oblig" < "$T/mutants/r16_wrap.oblig" > /dev/null 2> /dev/null; then ok
else bad "r16-wrap" "the kernel without the bound refuses r16_wrap"; fi
}
j_r16() {
mkdir -p "$W/kern_r16"
sed '/^fn ob::r1(/,/^}/ s/r_ob\[b + OB_BODY\] <= nh \&\& /r_ob[b + OB_BODY] <= nh + 1 \&\& /' "$R/rux/proof/oblig.rux" > "$W/kern_r16/oblig.rux"
if cmp -s "$W/kern_r16/oblig.rux" "$R/rux/proof/oblig.rux"; then
  bad "r16-range" "the mutation did not apply to rux/proof/oblig.rux"
elif ! "$B/ruxc" --allow-unverified "--lib=$R/rux" "$W/kern_r16/oblig.rux" "$W/kern_r16/oblig" > /dev/null 2> "$W/kern_r16/err"; then
  bad "r16-range" "the mutant kernel does not build: $(head -n 1 "$W/kern_r16/err")"
elif "$W/kern_r16/oblig" < "$T/mutants/r16_goal_as_hyp.oblig" > /dev/null 2> /dev/null; then ok
else bad "r16-range" "the kernel without the range check refuses r16_goal_as_hyp"; fi
}
j_kern() {
# H3 (D-P68): the columns of a kernel fn. rux/tests/proof/kern/NAME.rux are programs that ruxc does not build (a
# requires in a columnar kernel fn is a branch, which vfy refuses; a whole-region `col(R)` traps in x64), so only the
# generator and the kernel see them: NAME.out = accepted with this stdout, NAME.err = refused with this stderr.
for f in "$T"/kern/*.rux; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .rux)
  if ! (cd "$T/kern" && "$B/rux" "$n.rux" --oblig < "$n.rux") > "$W/obl" 2> "$W/err"; then bad "kern/$n" "rux --oblig failed: $(head -n 1 "$W/err")"; continue; fi
  if [ -f "$T/kern/$n.err" ]; then
    if "$W/oblig" < "$W/obl" > "$W/out" 2> "$W/err"; then bad "kern/$n" "kernel accepted the obligations"; continue; fi
    [ -s "$W/out" ] && { bad "kern/$n" "stdout not empty on refusal"; continue; }
    cmp -s "$W/err" "$T/kern/$n.err" || { bad "kern/$n" "refusal text differs: $(head -n 1 "$W/err")"; continue; }
  else
    if ! "$W/oblig" < "$W/obl" > "$W/out" 2> "$W/err"; then bad "kern/$n" "kernel refuses: $(head -n 1 "$W/err")"; continue; fi
    cmp -s "$W/out" "$T/kern/$n.out" || { bad "kern/$n" "kernel output differs"; continue; }
  fi
  ok
done
}
j_ctr_mutant_col_all() {
# H3 (D-P68): a copy of the generator without the column obligations (all of them; the later columns; the equality of
# whole-region columns) must accept the fixture that needs them.
ctr_mutant col-all bad_col_len '/^fn ob_call_ranges(/,/^}/ s/ob_col_range(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, ct, ab, na)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_ctr_mutant_col_later() {
ctr_mutant col-later bad_col_second '/^fn ob_col_range(/,/^}/ s/^  let mode = r_globals\[defs::G_OBCOLM\]$/&\n  if mode != 0 {\n    return 0\n  }/'
}
kern_mutant() { # kern_mutant NAME FIXTURE SEDSCRIPT: as ctr_mutant, for a fixture of kern/
  mkgen "$W/gen_kern_$1" "$3"
  case $? in
    2) bad "kern-$1" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
    0) if (cd "$T/kern" && "$W/gen_kern_$1/rux_mut" "$2.rux" --oblig < "$2.rux") > "$W/gen_kern_$1/obl" 2> /dev/null \
          && "$W/oblig" < "$W/gen_kern_$1/obl" > /dev/null 2> /dev/null; then ok
       else bad "kern-$1" "the generator without the obligations does not accept $2"; fi ;;
    *) bad "kern-$1" "the mutant generator does not build" ;;
  esac
}
j_kern_mutant_col_equal() {
kern_mutant col-equal bad_col_long '/^fn ob_col_range(/,/^}/ s/ob_emit(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_funs, r_regs, r_consts, r_text, r_ob, r_nm, r_path, r_mod, 17, ct, diff, ct)$/r_globals[G_OBMD] = r_globals[G_OBMD]/'
}
j_math() {
# D-M36: packages/math. README.md lists the lemmas (line `lemmas: NAME...`). Each listed NAME has NAME.oblig, which the
# kernel must accept with stdout NAME.out and which must be canonical. Every NAME.oblig in the directory must be listed.
MT=$R/packages/math
if [ -f "$MT/README.md" ]; then
  lemmas=$(sed -n 's/^lemmas: //p' "$MT/README.md")
  for n in $lemmas; do
    f=$MT/$n.oblig
    if [ ! -f "$f" ]; then bad "math/$n" "missing certificate $n.oblig"; continue; fi
    if ! "$W/oblig" < "$f" > "$W/out" 2> "$W/err"; then bad "math/$n" "kernel refuses: $(head -n 1 "$W/err")"; continue; fi
    [ -f "$MT/$n.out" ] && cmp -s "$W/out" "$MT/$n.out" || { bad "math/$n" "kernel output differs from $n.out"; continue; }
    if ! "$W/oblig" --print < "$f" > "$W/p" 2> "$W/err"; then bad "math/$n" "kernel rejects the IR: $(head -n 1 "$W/err")"; continue; fi
    cmp -s "$W/p" "$f" || { bad "math/$n" "round trip differs"; continue; }
    ok
  done
  for f in "$MT"/*.oblig; do
    [ -f "$f" ] || continue
    n=$(basename "$f" .oblig)
    case " $lemmas " in
      *" $n "*) ;;
      *) bad "math/$n" "certificate not listed in packages/math/README.md" ;;
    esac
  done
fi
}
j_fib() {
# D-P40 (run 17): packages/math/fib_bound.oblig is the output of its producer packages/math/gen_fib_bound.py (default
# arguments). The producer is outside the trusted base (the kernel checks the file); this keeps the two in step. Skipped
# when python3 is not installed (the kernel check above still runs).
if command -v python3 > /dev/null 2>&1; then
  if python3 "$R/packages/math/gen_fib_bound.py" | cmp -s - "$R/packages/math/fib_bound.oblig"; then
    ok
  else
    bad "math/fib_bound" "fib_bound.oblig differs from gen_fib_bound.py"
  fi
fi
}
j_merge() {
# D-P41 (run 17): the `use` merge, rux/proof/merge_use.sh (D-P28). Each rux/tests/proof/merge/NAME.oblig is a
# program; NAME.use lists the library lemmas it uses (packages/math). The merge must succeed and the kernel must check the
# merged file: stdout = NAME.out, or refusal text = NAME.err. NAME.merr is the refusal of the merge itself (exit 1, stderr
# = NAME.merr). A program without its NAME.use, or a merge that accepts a program with a .merr, is a failure.
MT=$R/packages/math
MG=$T/merge
MU=$R/rux/proof/merge_use.sh
for f in "$MG"/*.oblig; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .oblig)
  names=$(cat "$MG/$n.use" 2> /dev/null)
  [ -n "$names" ] || { bad "merge/$n" "no $n.use"; continue; }
  if [ -f "$MG/$n.merr" ]; then
    if sh "$MU" "$MT" $names < "$f" > "$W/mg" 2> "$W/err"; then bad "merge/$n" "merge accepted a program that must be refused"; continue; fi
    [ -s "$W/mg" ] && { bad "merge/$n" "stdout not empty on merge refusal"; continue; }
    cmp -s "$W/err" "$MG/$n.merr" || { bad "merge/$n" "merge text differs: $(head -n 1 "$W/err")"; continue; }
    ok
    continue
  fi
  if ! sh "$MU" "$MT" $names < "$f" > "$W/mg" 2> "$W/err"; then bad "merge/$n" "merge refuses: $(head -n 1 "$W/err")"; continue; fi
  if [ -f "$MG/$n.err" ]; then
    if "$W/oblig" < "$W/mg" > "$W/out" 2> "$W/err2"; then bad "merge/$n" "kernel accepted the merged file"; continue; fi
    [ -s "$W/out" ] && { bad "merge/$n" "stdout not empty on refusal"; continue; }
    cmp -s "$W/err2" "$MG/$n.err" || { bad "merge/$n" "refusal text differs: $(head -n 1 "$W/err2")"; continue; }
  else
    if ! "$W/oblig" < "$W/mg" > "$W/out" 2> "$W/err2"; then bad "merge/$n" "kernel refuses: $(head -n 1 "$W/err2")"; continue; fi
    cmp -s "$W/out" "$MG/$n.out" || { bad "merge/$n" "kernel output differs from $n.out"; continue; }
  fi
  ok
done
}
j_rf_case() {
# D-P47 (run 21): the frame links of a region read (rf_case, rf_read). A copy of the generator whose case takes the fact
# K > S for K < S (rf_case returns 0 for the case fact of K > S) must not prove ok_frame2, which reads above its store index;
# a copy whose frame takes the cell of the store's own version (the atom before and after the store is one atom) must not
# prove ok_frame, whose read crosses a store. The real generator proves both (the .out checks above).
M8=$W/gen_rf_case
mkgen "$M8" '/^fn rf_case(/,/^}/ s/^      return 1$/      return 0/'
case $? in
  2) bad "rf-case" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$M8/rux_mut" ok_frame2.rux --oblig < "$T/ok_frame2.rux") > "$M8/obl" 2> /dev/null \
        && "$W/oblig" < "$M8/obl" > /dev/null 2> /dev/null; then
       bad "rf-case" "the generator with the swapped case still proves ok_frame2"
     else ok; fi ;;
  *) bad "rf-case" "the mutant generator does not build" ;;
esac
}
j_rf_same() {
M9=$W/gen_rf_same
mkgen "$M9" '/^fn rf_read(/,/^}/ s/^    let old = ob5::rf_cell(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_nm, r_path, r_mod, ri, kk, vs)$/    let old = cur/'
case $? in
  2) bad "rf-same" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$M9/rux_mut" ok_frame.rux --oblig < "$T/ok_frame.rux") > "$M9/obl" 2> /dev/null \
        && "$W/oblig" < "$M9/obl" > /dev/null 2> /dev/null; then
       bad "rf-same" "the generator with the same atom before and after a store still proves ok_frame"
     else ok; fi ;;
  *) bad "rf-same" "the mutant generator does not build" ;;
esac
}
j_r15() {
# D-P52 (run 23): the rule R15 pair of a region spec app. A copy of the generator that makes no R15 pair (rapp_r15 never runs)
# must not prove ok_region_sum.rux, whose ensures needs the sum of the cells; the real generator proves it (the .out check above).
M10=$W/gen_r15
mkgen "$M10" '/^fn rapp_atom(/,/^}/ s/^  rapp_r15(r_src, r_hdr, r_body, r_globals, r_toks, r_ast, r_regs, r_text, r_ob, r_nm, r_path, r_mod, n, tok)$/  r_globals[defs::G_OBTAG] = r_globals[defs::G_OBTAG]/'
case $? in
  2) bad "r15" "the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
  0) if (cd "$T" && "$M10/rux_mut" ok_region_sum.rux --oblig < "$T/ok_region_sum.rux") > "$M10/obl" 2> /dev/null \
        && "$W/oblig" < "$M10/obl" > /dev/null 2> /dev/null; then
       bad "r15" "the generator without the R15 pair still proves ok_region_sum"
     else ok; fi ;;
  *) bad "r15" "the mutant generator does not build" ;;
esac
}
desc_mutant() {
  D=$W/gen_desc_$1; r=ok; n=$(basename "$2")
  mkgen "$D" "$3"
  case $? in
    2) r="the mutation did not apply to one function of rux/rux.rux and rux/rx" ;;
    0) if ! "$D/rux_mut" "$n" --oblig < "$2" > "$D/obl" 2> "$D/err"; then r="the mutant generator refuses the program"
       elif "$W/oblig" < "$D/obl" > /dev/null 2> "$D/err"; then r="the kernel accepts the wrong descriptor"
       elif ! head -n 1 "$D/err" | grep -q 'descriptor of a type'; then r="refused for another reason: $(head -n 1 "$D/err")"
       elif ! "$D/rux_mut" "$n" < "$2" 2> /dev/null | "$B/asm" > "$D/i.rl" 2> /dev/null; then r="the image does not assemble"
       elif "$B/vfy" < "$D/i.rl" > /dev/null 2> "$D/err"; then r="the verifier accepts the wrong descriptor"
       elif ! head -n 1 "$D/err" | grep -q 'type descriptor'; then r="the verifier refused for another reason: $(head -n 1 "$D/err")"
       fi ;;
    *) r="the mutant generator does not build" ;;
  esac
  echo "$r" > "$D.res"
}
j_desc_size() {
desc_mutant size "$RX" '/^fn gn_put(/,/^}/ s/defs::DS_SIZE\] = size$/defs::DS_SIZE] = size + 7/'
r=$(cat "$W/gen_desc_size.res")
if [ "$r" = ok ]; then ok; else bad "desc-size" "$r"; fi
}
j_desc_align() {
desc_mutant align "$FX" '/^fn gn_put(/,/^}/ s/defs::DS_ALIGN\] = al$/defs::DS_ALIGN] = al + al/'
r=$(cat "$W/gen_desc_align.res")
if [ "$r" = ok ]; then ok; else bad "desc-align" "$r"; fi
}
j_desc_payload() {
desc_mutant payload "$FX" '/^fn gn_put(/,/^}/ s/defs::DS_PAY\] = pay$/defs::DS_PAY] = pay + 8/'
r=$(cat "$W/gen_desc_payload.res")
if [ "$r" = ok ]; then ok; else bad "desc-payload" "$r"; fi
}
j_desc_kind() {
desc_mutant kind "$FX" '/^fn gn_head(/,/^}/ s/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, kind)$/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, kind + 1)/'
r=$(cat "$W/gen_desc_kind.res")
if [ "$r" = ok ]; then ok; else bad "desc-kind" "$r"; fi
}
j_desc_count() {
desc_mutant count "$FX" '/^fn gn_head(/,/^}/ s/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, count)$/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, count + 1)/'
r=$(cat "$W/gen_desc_count.res")
if [ "$r" = ok ]; then ok; else bad "desc-count" "$r"; fi
}
j_desc_number() {
desc_mutant number "$FX" '/^fn gn_head(/,/^}/ s/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, gn_ord(r_globals, targ))$/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, gn_ord(r_globals, targ) + 1)/'
r=$(cat "$W/gen_desc_number.res")
if [ "$r" = ok ]; then ok; else bad "desc-number" "$r"; fi
}
j_desc_offset() {
desc_mutant offset "$FX" '/^fn gn_record(/,/^}/ s/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, at)$/gn_push(r_src, r_hdr, r_body, r_globals, r_toks, r_text, r_ob, r_path, r_mod, at + 1)/'
r=$(cat "$W/gen_desc_offset.res")
if [ "$r" = ok ]; then ok; else bad "desc-offset" "$r"; fi
}
NN='/^fn ob_nn3(/,/^}/ s/^  let nl = r_globals\[defs::G_OBNL\]$/  if 0 <= row {\n    return 1\n  }\n&/'
PE='/^fn ob_prem_emit(/,/^}/ s/^  let sv = r_globals\[defs::G_OBSELP\]$/  if 0 <= row {\n    return 0\n  }\n&/'
OPS="bad_div_neg bad_div_var bad_div_quot bad_bit_and bad_bit_or bad_bit_or_pow bad_bit_xor bad_shift_var bad_shift_neg bad_shift_down bad_shift_hash bad_wrap_add bad_wrap_sub bad_wrap_abs bad_wrap_mul bad_wrap_guard"
RX=$R/rux/tests/rux/gen_desc_mutant.rux; FX=$T/gen_desc_fields.rux
if [ "$1" = --job ]; then
  W=$(mktemp -d "$PROOF_W/j.XXXXXX")
  ln -s "$PROOF_W/oblig" "$W/oblig"
  case $2 in
    test:*) test_one "${2#test:}" ;;
    *) "j_$2" ;;
  esac
  echo @done
  rm -rf "$W"
  exit 0
fi

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0

if ! "$B/ruxc" --allow-unverified "--lib=$R/rux" "$R/rux/proof/oblig.rux" "$W/oblig" > /dev/null 2> "$W/kerr"; then
  echo "FAIL kernel: $(head -n 1 "$W/kerr")"
  echo "proof tests: pass=0 fail=1"
  exit 1
fi

if [ $# -gt 0 ]; then names=$*; else names=$(cd "$T" && ls *.rux | sed 's/\.rux$//'); fi
jobs=
for n in $names; do jobs="$jobs test:$n"; done
jobs="$jobs ir accept mutants selfcheck switch r13 nosig relation fin_call fin_facts r12 ctr_mutant_all ctr_mutant_requires ctr_mutant_ensures ctr_mutant_invariant ctr_mutant_over_all ctr_mutant_over_forall ctr_mutant_range_all ctr_mutant_range_sys ctr_mutant_range_ffi ctr_mutant_range_off ctr_mutant_range_len ctr_mutant_range_end ctr_mutant_range_const rng_hi rng_lo rng_miss opm_unchecked opm_premises opm_float opm_reqrest opm_ensparam opm_orcase opm_orscope opm_enscall opm_r12gen opm_lpscale wrap r16 kern ctr_mutant_col_all ctr_mutant_col_later kern_mutant_col_equal math fib merge rf_case rf_same r15 desc_size desc_align desc_payload desc_kind desc_count desc_number desc_offset"
i=0
for j in $jobs; do i=$((i+1)); printf '%s\n%s\n' "$W/out.$i" "$j"; done \
  | PROOF_W=$W xargs -n 2 -P "${JOBS:-8}" sh -c 'sh "$0" --job "$2" > "$1" 2>&1' "$R/rux/check_proof.sh"
i=0
for j in $jobs; do
  i=$((i+1))
  grep -v '^@ok$\|^@done$' "$W/out.$i"
  pass=$((pass + $(grep -c '^@ok$' "$W/out.$i")))
  fail=$((fail + $(grep -c '^FAIL ' "$W/out.$i")))
  grep -q '^@done$' "$W/out.$i" || { echo "FAIL $j: the job did not end"; fail=$((fail+1)); }
done
echo "proof tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
