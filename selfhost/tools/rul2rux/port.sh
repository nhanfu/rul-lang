#!/bin/sh
# selfhost/tools/rul2rux/port.sh NAME: write the Rux source of a ported tool again from its last Rul text
# (the commit REF below), with the region names of its header comment, and check that
# `rux < NAME.rux | asm` gives the same bytes as `asm` of the old text. Writes selfhost/NAME.rux (or the path in the table).
# This is how the first Rux sources were made; after the cut-over the .rux files are edited by hand.
S=$(cd "$(dirname "$0")/../.." && pwd)
B=$S/build
REF=cf5a727
RUXREF=05356dc
case $1 in
  vfy)   OLD=vfy.rul;   NEW=vfy.rux;   R="image msg globals meta scope ctl funcs regdecl cdata linkmeta brspec ctspec brtab cttab shape chans ffi0 ffi1 ffi2 arg arenaver" ;;
  asm)   OLD=asm.rul;   NEW=asm.rux;   R="src out globals nodes proofs cdata strpool symtab toks linkmeta errmsg funsigs arenas bignum ffiimp ffilib export pool rawffi srcline arg" ;;
  x64)   OLD=x64.rul;   NEW=x64.rux;   R="image out globals funcs patches ctl fwd regdecl err" ;;
  aarch64) OLD=aarch64.rul; NEW=aarch64.rux; R="image out globals funcs patches ctl fwd regdecl err got" ;;
  cli)   OLD=cli.rul;   NEW=cli.rux;   R="args out globals argtab cmd file path drvdir scratch wbytes work digits benchstr" ;;
  tier0) OLD=tier0/tier0.rul; NEW=tier0/tier0.rux; R="image out globals funcs vals calls nodes regdesc regwords scan err stderr stdin arg" ;;
  graph) OLD=tools/graph/graph.rul; NEW=tools/graph/graph.rux; R="image out globals" ;;
  rux)   OLD=rux.rul;   NEW=rux.rux;   REF=$RUXREF; R="src hdr body globals toks ast vars funs regs consts args frames text names" ;;
  *) echo "port.sh: unknown name $1"; exit 1 ;;
esac
T=${TMPDIR:-/tmp}/port.$$
mkdir -p "$T"
git -C "$S" show "$REF:selfhost/$OLD" > "$T/old.rul" || exit 1
{ echo "#! regions $R"; cat "$T/old.rul"; } | "$B/rul2rux" > "$T/new.rux" || exit 1
"$B/rux" "$(basename "$NEW")" < "$T/new.rux" > "$T/new.rul" || { echo "port.sh: rux rejects $NEW"; exit 1; }
a=$("$B/asm" < "$T/old.rul" | sha256sum)
b=$("$B/asm" < "$T/new.rul" | sha256sum)
[ "$a" = "$b" ] || { echo "port.sh: $NEW differs from $OLD"; exit 1; }
cp "$T/new.rux" "$S/$NEW"
echo "$NEW: $(wc -l < "$S/$NEW") lines, $(grep -c '^ *#' "$S/$NEW") comment lines (old $(grep -c '^ *#' "$T/old.rul"))"
rm -f "$T/old.rul" "$T/new.rux" "$T/new.rul"; rmdir "$T"
