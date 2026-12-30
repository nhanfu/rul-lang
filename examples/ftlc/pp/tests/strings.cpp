a\
b = 1;
#define S(x) # x
S( a  +   b /* c */ d ) S("q\n") S() S('\'')
#define X(x) S(x)
#define V 42
S(V) X(V)
#define CAT(a,b) a##b
int CAT(va, lue) = __LINE__; CAT(1, 2) CAT(, x) CAT(x, ) CAT(<, <)
#define CAT3(a,b,c) a ## b ## c
CAT3(p, q, r) CAT3(, , z)
#define XCAT(a,b) CAT(a,b)
XCAT(V, __LINE__)
