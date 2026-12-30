// the include of an x86 header is in a file that this file includes
#include "intr_nest.h"
int c(__m128i s) { return _mm_extract_epi64(s, 1); }
