#!/bin/sh
# rux/check_rux_comments.sh: the Rux source of every cut-over tool keeps all the comment lines of the Rul text it
# replaced (git history: commit cf5a727, and 05356dc for rux.rul). Per file it prints the lines and the comment lines
# old and new, and the converted ops; it fails when a comment line of the old text is missing from the new source.
# Two expected changes: trap_if's `cc` is the parameter p0 now (the slot alias was removed), so its comment says p0;
# the header line naming the removed generator rux/cli/gen.py is dropped (the generator does not exist).
# Usage: rux/check_rux_comments.sh
S=$(cd "$(dirname "$0")" && pwd)
export LC_ALL=C
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
# Comment lines of the old Rul text that are not expected any more: the code they describe was removed (raw asm
# blocks, op_/nd_/st_/un_ calls, helpers replaced by the std library, the old --shared runtime, cooperative tasks) or
# changed, and its comment was rewritten with it. They are not lost. Add a line here only in one of these two cases.
cat > "$T/removed" <<'REMOVED'
# c_vnode(i): AVX2 code of loop column node `i` (4 elements at rcx)
# rdx = (r11 & 1) * 32 picks accumulator lanes 0..3 or 4..7 for sums; r11 += 1
# vzeroupper; r11 counts elements from here on (shl r11, 2)
# and the closing brace token; returns the position after the `}`. The block ends at a line holding only `}`
# emit_raw(tok, mode): the lines of a raw `asm` text; mode 0 writes only the header directives to the header,
# is_header_word(start, len): 1 when the word is a header directive of .rul text
# lex_raw(p): the text of an `asm { ... }` block starting right after the `{` at p-1; pushes the raw text token
# lower_rawop(n, dest, start, end): `op_Name(a, b)` is exactly the node `Name a b`
# mode 1 only the other lines to the body, mode 2 every line to the body
# once nested `{` ... `}` lines (such as a `data seg` block) are balanced.
# parse_asm(kind): `asm { raw text }`
# put_node_attrs(n): ` name=value` for every `@name(value)` after the call, the value text without blanks
# result_ty(name start, end, first operand type): the type of a raw `op_Name(...)` result
# skip_blanks(p): the position of the first byte at or after p that is not a space or tab
# verb_lane(n): Y_U8 / Y_F64 when the argument node n is the string "u8x1" / "f64x1", else 0
# ffi_flag(n): 1 when node `n` is an FfiBuf slice descriptor (word 64 + 5 n of region 17)
# bl64(x): number of significant bits of x (x >= 0)
# isdigit(c)
#   .dynamic, .shstrtab and the section header table.
#   0..64 ELF header, 64..232 three program headers (PT_LOAD, PT_DYNAMIC, PT_GNU_STACK),
#   232..240 zero, 240 LAND (saved rbp of the innermost export wrapper, for traps),
#   248 RT (runtime block pointer), 256 STK (top of the Rul stack), 264 shared epilogue,
#   then init, the Rul functions, one wrapper per export, rodata, DT_HASH, .dynsym, .dynstr,
# (coroutines on one thread: each task has its own stack and runtime block; a blocked channel op or join
# (init), switches to the Rul stack, calls the Rul function and returns. A trap in shared mode
# finish_so(ro): shared-object tail: hash, symbols, names, dynamic section, header, patches.
# in rax, bits in rdx). It saves the C callee-saved registers, initialises the runtime once
# ILT of kernel32: the used imports 0..7 in order, then 0
# SysExit. Refused: arena, columnar RCOL/RCOLST, SysOpenAt/Read/Write/Stat/Clock/Close (no Win32 file or
# clock lowering yet), sockets, channels, tasks, FFI and table-call opcodes.
# jumps to the shared epilogue with rax = trap code and rdx = 0.
# pass 5: the accumulators of each reduction start at +0.0
# sh_init(): once per process: runtime block, Rul stack, constant base
# shared object: data slots at file offsets, code starts at SH_HDRSZ
# shared object: mov rbp,[rip+LAND]; lea rsp,[rbp-40]; mov eax,code; xor edx,edx; jmp epilogue
# switches to another task). g_spawn passes the worker's entry address and its arguments in the block.
# ad_lc(c): ASCII lower case
# fz_ugt(a, b): 1 when a > b as u64
# low(b): ASCII lower case of byte `b`
# fn_dense(i): the function id of table entry i (extern functions have no id)
REMOVED
# whole FILE: FILE and the modules of this repository that it uses (`use DIR.NAME` with the file DIR/NAME.rux in the
# directory of FILE, such as rux/a64/enc.rux, else at the root of the repository, such as rux/softf64.rux): code taken out
# of a tool into a module keeps its comments there
whole() {
  cat "$1"
  d=$(dirname "$1")
  sed -n 's/^use \([A-Za-z_][A-Za-z0-9_]*\)\.\([A-Za-z_][A-Za-z0-9_]*\)$/\1\/\2.rux/p' "$1" | while read -r m; do
    if [ -f "$d/$m" ]; then f="$d/$m"; elif [ -f "$S/../$m" ]; then f="$S/../$m"; else continue; fi
    cat "$f"
    # the parts of a module (module-state.md D-N42), found as its file is
    sed -n 's/^part \([A-Za-z_][A-Za-z0-9_]*\)\.\([A-Za-z_][A-Za-z0-9_]*\)$/\1\/\2.rux/p' "$f" | while read -r q; do
      if [ -f "$d/$q" ]; then cat "$d/$q"; elif [ -f "$S/../$q" ]; then cat "$S/../$q"; fi
    done
  done
}
printf '%-18s %8s %8s %8s %8s %6s %6s %6s %6s\n' file old_lines new_lines old_cmt new_cmt op_ st_ un_ nd_
while read -r ref old new; do
  git -C "$S" show "$ref:selfhost/$old" > "$T/old" 2>/dev/null || { echo "check_rux_comments: no $old at $ref"; fail=1; continue; }
  grep '^ *#' "$T/old" | sed 's/^ *//' | sed 's,selfhost/,rux/,g' | sed 's/(cc \^ 1 inverts/(p0 ^ 1 inverts/' | grep -v '^# Generated by rux/cli/gen.py' \
    | grep -vxF -f "$T/removed" | sort > "$T/a"
  whole "$S/$new" > "$T/new"
  grep '^ *#' "$T/new" | sed 's/^ *//' | sort > "$T/b"
  lost=$(comm -23 "$T/a" "$T/b" | wc -l)
  oc=$(wc -l < "$T/a"); nc=$(wc -l < "$T/b")
  printf '%-18s %8s %8s %8s %8s %6s %6s %6s %6s\n' "$new" "$(wc -l < "$T/old")" "$(wc -l < "$S/$new")" "$oc" "$nc" \
    "$(grep -c 'op_' "$S/$new")" "$(grep -c 'st_' "$S/$new")" "$(grep -c 'un_' "$S/$new")" "$(grep -c 'nd_' "$S/$new")"
  if [ "$lost" -ne 0 ] || [ "$nc" -lt "$oc" ]; then
    echo "check_rux_comments: $new lost $lost comment lines of $old"; comm -23 "$T/a" "$T/b" | head -5; fail=1
  fi
done <<LIST
cf5a727 vfy.rul vfy.rux
cf5a727 asm.rul asm.rux
cf5a727 x64.rul x64.rux
cf5a727 cli.rul cli.rux
cf5a727 aarch64.rul aarch64.rux
cf5a727 tier0/tier0.rul tier0/tier0.rux
05356dc rux.rul rux.rux
LIST
[ "$fail" -eq 0 ] && echo "rux comments: ok" || { echo "rux comments: FAIL"; exit 1; }
