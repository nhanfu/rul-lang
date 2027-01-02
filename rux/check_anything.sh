#!/bin/sh
# rux/check_anything.sh: the pilot of rux-anything (doc/design/rux-anything.md, B1): examples/crc32 as a C library
# (run-time checks) and as a program (proved), compared with zlib.
R=$(cd "$(dirname "$0")/.." && pwd)
command -v python3 > /dev/null || { echo "anything: python3 is needed"; exit 2; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
# a --shared library gets no proof obligations: it is built unproved and keeps the run-time checks
"$R/rux/build/ruxc" --shared --allow-unverified "$R/examples/crc32/crc32.rux" "$W/crc32.so" 2> "$W/err" || { echo "FAIL the library does not build"; exit 1; }
"$R/rux/build/ruxc" "$R/examples/crc32/crc32_cli.rux" "$W/crc32" || { echo "FAIL the program does not build"; exit 1; }
python3 "$R/examples/crc32/check.py" "$W/crc32.so" "$W/crc32" || exit 1

# a wrong index inside a library is the status 71 of the call, never a wild read or a crash of the caller
cat > "$W/at.rux" <<'RUX'
cap auto
arena data: u8 slot 0 min 0 max 1000000
export fn at(i: i64) -> i64 effects(slots 0 leased->leased) @c_export("rux_at", "buf_ro(0),i64") {
  return i64(data[i])
}
RUX
"$R/rux/build/ruxc" --shared --allow-unverified "$W/at.rux" "$W/at.so" 2> "$W/err" || { echo "FAIL the index test does not build"; exit 1; }
python3 -I - "$W/at.so" <<'PY'
import ctypes
import sys


class Result(ctypes.Structure):
    _fields_ = [("status", ctypes.c_int32), ("reserved", ctypes.c_uint32), ("value", ctypes.c_int64)]


call = ctypes.CDLL(sys.argv[1]).rux_at
call.restype = Result
call.argtypes = [ctypes.c_char_p, ctypes.c_int64, ctypes.c_int64]
got = [call(b"abc", 3, i).status for i in (2, 3, -1, 1 << 40)]
print("library index test:", "ok" if got == [0, 71, 71, 71] else "FAIL %r" % got)
sys.exit(0 if got == [0, 71, 71, 71] else 1)
PY
