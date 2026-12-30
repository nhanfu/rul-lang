#define V(a, ...) g(a __VA_OPT__(,) __VA_ARGS__)
V(1) V(1,2,3) V(1, 2,  3) V(1,)
#define G(f, ...) f(0, ##__VA_ARGS__)
G(h) G(h, 1) G(h,) G(h,1,2)
#define C(...) __VA_ARGS__
C() C(a,b) [C( a , b )]
#define N(args...) n(args)
N(1,2)
