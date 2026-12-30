// the intrinsic macros: a unit that includes an x86 header gets FTLC's _mm_* macros, which are not printed
#include <immintrin.h>
int f(__m128i s) { return _mm_extract_epi16(s, 4) + _mm_extract_epi8(s, 1); }
