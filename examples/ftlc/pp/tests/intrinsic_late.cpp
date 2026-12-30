// FTLC enables the macros for the whole unit: a use before the include, and an include in a skipped group
int a(__m128i s) { return _mm_extract_epi16(s, 2); }
#if 0
#include <emmintrin.h>
#endif
#include <immintrin.h>
int b(__m128i s) { return _mm_extract_epi32(s, 1); }
