# pp against `ftlc -E`: disagreements

Run: `sh run.sh [-v] [-s] FTLC PP` in this directory (`-s` adds the open-source headers of system.txt).
Last run: 252 cases, 182 same, 52 disagreements, 18 where both fail.
Local cases: 236 (235 `.c`/`.cpp` files here plus chain/main.c). System headers: 16.

| kind | local | system | meaning |
|---|---|---|---|
| diff | 25 | 8 | both accept, output differs |
| ftlc-error | 7 | 0 | FTLC rejects, pp accepts |
| pp-error | 6 | 6 | FTLC accepts, pp rejects |
| both-error | 18 | | not counted as disagreement |

"gcc" below is GCC 15 (`gcc -E`, `g++ -E`), checked by hand on each case. It is not the reference here, only a tie-breaker. Where gcc agrees with pp and not with FTLC, the cause is most likely on the FTLC side (section B).

## A. pp differs from FTLC, and gcc agrees with FTLC

1. **`#include_next` is not supported** (pp-error). Cases: `chain/main.c` (with `chain/a/x.h`, `chain/b/x.h`), `x07_include_next_in_main.c`, and system headers zlib.h, png.h, uv.h, libxml2 parser.h, c++/15/string, c++/15/algorithm.
   Minimal repro: `#define __GNUC__ 16` then `#include <limits.h>`, with `-I /usr/include`. FTLC prints `INT_MAX` fine; pp fails with `bad preprocessor directive` on `limits.h`. The glibc header uses `# include_next <limits.h>` in that branch. (In `x07` FTLC treats it as `#include` and gcc warns, so pp should do the same.)
2. **`__has_builtin` is not supported** (`x31_has_builtin.cpp`). FTLC and gcc: `__has_builtin(__is_array)` and `__has_builtin(__builtin_expect)` are true. pp: false. This is why `vector` and `map` differ in the type_traits branch (`is_array` partial specializations instead of `__is_array`).
3. **`__has_attribute` is not supported** (`x03_has_attribute.c`): FTLC and gcc true for `noreturn`, pp false.
4. **`__has_cpp_attribute` is not supported** (`c25_has_cpp_attr.cpp`): FTLC and gcc true for `nodiscard`, pp false.
5. **A macro that expands to `defined` is not evaluated** (`x01_defined_from_macro.c`): `#define D defined(X)`, `#if D`. FTLC and gcc take the branch; pp does not.
6. **Multi-character constants in `#if`** (`c12_multichar.c`): `#if 'ab' == 24930` is true in FTLC and gcc; pp says false.
7. **Comma operator in `#if`** (`c23_comma_in_if.c`): `#if (1, 0)` is false in FTLC and gcc; pp takes it as true.
8. **`#ifdef` with no name is accepted** (`c44_ifdef_no_name.c`, ftlc-error): FTLC and gcc both reject it; pp accepts.
9. **Unterminated `/*` is accepted** (`l17_unterminated_comment.c`, ftlc-error): FTLC and gcc reject it; pp accepts.
10. **Ill-formed macro definitions are accepted** (ftlc-error): `v07` `#define F(1) x`, `v11` `#define F(x,x) x`, `v16` `#define F(...,x) x`. FTLC and gcc reject all three.
11. **A missing `<...>` include is passed through silently** (`x06_missing_angle_include.c`, ftlc-error). pp prints `#include <no_such_zz_angle.h>` as text and exits 0. FTLC errors (`file not found`), gcc errors. A missing `"..."` include fails in both. This also hides real include failures, so the libxml2 case appeared only because pp passed the missing `libxml/xmlversion.h` through.
12. **`#ident` is not supported** (`l30_ident_directive.c`, `l31_ident_with_macro.c`, pp-error). FTLC accepts it and prints no line for it (`x`, nothing else). gcc prints `#ident "v1"`. So FTLC and gcc differ here too; pp is the odd one out.
13. **`%:%:` (digraph paste) is not a paste** (`l19_digraph_paste_stringify.c`): `#define C(a,b) a %:%: b` with `C(x,y)` gives `x %:%: y` from pp, `xy` from FTLC and gcc. `%:` stringify does work.
14. **`_Pragma` is not handled** (`m52_pragma_op_plain.c`): `a _Pragma("weak foo") b` prints the operator unchanged. FTLC prints `a`, then `#pragma weak foo` on its own line. gcc also prints the pragma on its own line. Also `m51_pragma_in_macro.c`: a `_Pragma` inside a macro body is not expanded.
15. **`__BASE_FILE__` is not defined** (`m49_include_level_base.c`): pp leaves the identifier. FTLC and gcc give the main file name in quotes.
16. **`#pragma push_macro` / `pop_macro` are not implemented** (`l37_push_pop_macro.c`): pp echoes the pragmas and keeps the value 2 after pop. FTLC prints `2` then `1`.
17. **`#line` does not expand macros** (`d03_line_macro.c`): `#define L 50` then `#line L` gives `__LINE__` = 0 from pp, 50 from FTLC. gcc agrees with FTLC.
18. **GNU line markers `# N` / `# N "file"` are ignored** (`d04_line_gnu_marker.c`, `x05_line_marker_noname.c`): pp keeps counting the old line numbers. FTLC and gcc take 42 as the new line.
19. **`#line` filename escapes are doubled** (`d08_line_file_escape.c`): `#line 3 "a\\b.c"` gives `"a\\\\b.c"` from pp, `"a\\b.c"` from FTLC and gcc.
20. **Backslash, spaces, then newline is not a splice** (`l03_splice_trailing_space.c`): pp keeps a stray `\` token. FTLC and gcc join the lines.
21. **Splices are applied inside C++ raw strings** (`x14_raw_string_splice_cpp.cpp`): `R"(a\` newline `b)"` gives `R"(ab)"` from pp; FTLC and gcc keep the raw spelling.
22. **Layout of a splice across lines** (`l07_line_after_splices.c`): pp prints `a b` on one line. FTLC keeps `a`, then the blank lines, then `b` on its own line. gcc prints ` b` with a leading space on its own line. pp differs from both.
23. **Indentation after a multi-line comment** (`l06_splice_in_block_comment.c`): pp puts `c` after 10 spaces, FTLC and gcc after 5.
24. **Extra line marker after `#line 0`** (`d05_line_bad_zero.c`): pp prints `# 0 "file"`; FTLC and gcc print none.
25. **`##` at the end or start of a body** (`v14_paste_at_end.c`, `v15_paste_at_start.c`): pp prints `1 # #` and ` #"1"`; FTLC prints `1`. gcc rejects both (ill-formed input), so only the outputs differ.

## B. FTLC differs from pp, and gcc agrees with pp

1. **FTLC prints `#include` lines for a false branch** (`x33_stubs_false_include.c`, `inc/stubs_like.h`). The header has `#if !defined __x86_64__` around `# include <gnu/stubs-32.h>`, and FTLC prints `#include <gnu/stubs-32.h>` and `#include <gnu/stubs-x32.h>` verbatim. gcc and pp print nothing. This causes most of the system header diffs: lzma.h, yaml.h, expat.h, hiredis.h, gcrypt.h, stl_vector.h. In vector and map FTLC also prints `#include <stddef.h>`, `<omp.h>`, `<math.h>` and others verbatim, which gcc resolves. After removing the stubs lines, yaml, expat, hiredis, gcrypt and stl_vector match pp exactly; lzma.h differs only by one more verbatim `#include <limits.h>` from FTLC.
2. **`#define DEF defined` then `#if DEF(DEF)`** (`x21_ifdef_macro_defined_in_expansion.c`, ftlc-error): FTLC says `operator 'defined' requires an identifier`. gcc and pp accept and take the branch.
3. **`a/**/+/**/b`** (`l14_adjacent_comment.c`): FTLC prints `a+b`. gcc and pp print `a + b`. The comment counts as white space for gcc and pp.
4. **`#undef __LINE__` and `__FILE__`** (`x24_undef_builtin.c`): FTLC still expands them (`2`, `"x24_undef_builtin.c"`). gcc and pp leave the identifiers after the undefine.

## Not covered

- `-D`, `-U`, `-include`, `-I` order and `-std=` options: run.sh always uses `--predef` from FTLC's own `-dM` plus `-I inc`.
- `__has_include_next`, `#elifdef`, `#elifndef`, `#embed`, `#assert`/`#unassert`, `__has_c_attribute`, `__TIMESTAMP__`, `__DATE__`, `__FILE_NAME__`.
- Encoding edge cases beyond the BOM, invalid UTF-8 in identifiers, and very large files or deep macro expansion time limits (the run has a 20 s timeout per file, none hit it).
- Diagnostics: only whether each side accepts or rejects is compared, not the text or position of an error.
- The layout rules for blank lines around skipped groups and multi-line macro invocations were compared only through the byte-for-byte tests above; no minimal cases were built for them.
- System headers: only 16 headers, and most C++ coverage is libstdc++ top-level headers. Headers that need `-D` flags or other include dirs (for example, libxml2 needs `-I /usr/include/libxml2`, which system.txt sets) are covered only where they run.
