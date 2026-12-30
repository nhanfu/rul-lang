#define P _Pragma("omp parallel") x
P
_Pragma("weak foo") b
#define V 1
#pragma push_macro("V")
#undef V
#define V 2
V
#pragma pop_macro("V")
V
#undef __LINE__
__LINE__
#define X(a,b) a b
X(1,2)
