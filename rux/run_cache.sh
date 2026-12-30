RUX_GATE_CACHE=${RUX_GATE_CACHE-${HOME:+$HOME/.cache/rux-gate}}
export RUX_GATE_CACHE

gate_sum() { sha256sum | cut -c1-64; }

gate_store() {
  local t
  mkdir -p "$RUX_GATE_CACHE" 2> /dev/null || return 0
  t=$(mktemp "$RUX_GATE_CACHE/tmp.XXXXXX" 2> /dev/null) || return 0
  cp "$1" "$t" 2> /dev/null && mv "$t" "$RUX_GATE_CACHE/$2" 2> /dev/null || rm -f "$t"
}

run_key() { { echo run; gate_sum < "$1"; gate_sum < "$2"; } | gate_sum; }

cached_run() {
  local k= c code
  if [ -n "$RUX_GATE_CACHE" ]; then
    k=$(run_key "$1" "$2")
    for c in 0 61; do
      if [ -f "$RUX_GATE_CACHE/$k.$c" ] && cp "$RUX_GATE_CACHE/$k.$c" "$3" 2> /dev/null; then return $c; fi
    done
  fi
  timeout 50 "$1" < "$2" > "$3" 2> "$3.err"
  code=$?
  cat "$3.err" >&2
  if [ -n "$k" ] && [ ! -s "$3.err" ] && { [ $code = 0 ] || [ $code = 61 ]; } && [ "$k" = "$(run_key "$1" "$2")" ]; then
    gate_store "$3" "$k.$code"
  fi
  rm -f "$3.err"
  return $code
}

lean_key() {
  (cd "$1" && echo lean && find . -path ./.lake -prune -o -type f \( -name '*.lean' -o -name '*.toml' \
    -o -name lake-manifest.json -o -name lean-toolchain -o -name check_arena.sh \) -print | LC_ALL=C sort |
    while read -r f; do printf '%s %s\n' "$f" "$(gate_sum < "$f")"; done) | gate_sum
}

cached_lean() {
  local k=
  if [ -n "$RUX_GATE_CACHE" ]; then
    k=$(lean_key "$1")
    if [ -f "$RUX_GATE_CACHE/$k.lean" ] && cp "$RUX_GATE_CACHE/$k.lean" "$2" 2> /dev/null; then return 0; fi
  fi
  sh "$1/check_arena.sh" > "$2" 2>&1 || return $?
  if [ -n "$k" ] && [ "$k" = "$(lean_key "$1")" ]; then gate_store "$2" "$k.lean"; fi
}

gen_key() {
  local n p
  { echo gen; for n in rux asm vfy x64; do gate_sum < "$1/$n"; done; gate_sum < "$2"
    # a module found in the directory of the program is listed by a relative path
    printf '%s\n' "$3" | while read -r n p; do [ -z "$p" ] || { case $p in /*) ;; *) p="$(dirname "$2")/$p" ;; esac
      printf '%s %s ' "$n" "$p"; gate_sum < "$p"; }; done; } | gate_sum
}

cached_gen() {
  local k= u=
  # run in DIR: rux.rux finds its modules (rx/, module-state.md section 12) in the directory of the program
  if [ -n "$RUX_GATE_CACHE" ] && u=$(cd "$3" && "$1/rux" rux.rux --units "--lib=$2" < rux.rux 2> /dev/null); then
    k=$(gen_key "$1" "$3/rux.rux" "$u")
    if [ -n "$k" ] && [ -s "$RUX_GATE_CACHE/$k.gen" ] && cp "$RUX_GATE_CACHE/$k.gen" "$3/rux_mut" 2> /dev/null; then
      chmod +x "$3/rux_mut"
      return
    fi
  fi
  (cd "$3" && "$1/rux" rux.rux "--lib=$2" < rux.rux > low.rul 2> /dev/null) && "$1/asm" < "$3/low.rul" > "$3/m.rl" 2> /dev/null \
    && "$1/vfy" < "$3/m.rl" > "$3/m.vrl" 2> /dev/null && "$1/x64" < "$3/m.vrl" > "$3/rux_mut" 2> /dev/null && chmod +x "$3/rux_mut" || return 1
  if [ -n "$k" ] && [ "$k" = "$(gen_key "$1" "$3/rux.rux" "$u")" ]; then gate_store "$3/rux_mut" "$k.gen"; fi
}
