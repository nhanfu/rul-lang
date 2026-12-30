#if 1 + 2 * 3 == 7 && defined(X) == 0
yes
#else
no
#endif
#ifdef __cplusplus
__cplusplus
#endif
#ifndef Q
q
#elif 1
r
#endif
#if 0
it's skipped
# if 1
nested
# endif
#elif -1 < 0u
unsigned wrong
#elif (5 > 3 ? 'a' : 0) == 97 && 0x10 == 16 && 010 == 8 && 100'000 == 100000
chosen
#else
other
#endif
#if __GNUC__ > 4 && __x86_64__ && !defined(__nothing__)
gnu
#endif
#define VER 201703L
#if VER >= 201103L && (1 << 40) > 0 && -7 / 2 == -3 && -7 % 2 == -1
math
#endif
