#define V(a,...) f(a __VA_OPT__(,) __VA_ARGS__)
V(1) V(1,) V(1,2) V(1,2,3)
