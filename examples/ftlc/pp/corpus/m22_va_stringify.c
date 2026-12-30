#define S(...) #__VA_ARGS__
S(a,b) S() S( a , b )
