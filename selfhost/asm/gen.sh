#!/bin/sh
# selfhost/asm/gen.sh: join the parts of the Rul assembler into selfhost/asm.rul.
#
# The parts are plain Rul; this script only adds what is tedious by hand: the keyword and
# opcode tables (gen_tables.py, from opcodes.txt) at the end of the strings segment, the
# message texts written in place as `@"text"` (gen_lits.py, after the tables), the function
# table (export / func_sig / func_region_effect for every `Func as::name  # (arity)`,
# placed before the first function so calls may go forward), and `%x = 0` after every
# `local %x = N` (the verifier wants every local written on every path before a read).
# The generated asm.rul is checked in, so a bootstrap needs neither this script nor Python.
set -e
D=$(cd "$(dirname "$0")" && pwd)
B=$(mktemp)
L=$(mktemp)
trap 'rm -f "$B" "$L"' EXIT
cat "$D"/[1-9]_*.rul | sed -E 's/^(local (%[a-z0-9_]+) = [0-9]+)$/\1\n\2 = 0/' > "$B"
python3 "$D/gen_lits.py" "$B" "$L"
{
  cat "$D/0_head.rul" "$D/strings.rul"
  python3 "$D/gen_tables.py" "$D/opcodes.txt"
  cat "$L"
  echo "}"
  python3 "$D/gen_header.py" < "$B"
  echo
  cat "$B"
} > "$D/../asm.rul"
