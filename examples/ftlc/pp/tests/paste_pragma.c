#define C(x,y) x %:%: y
C(a,b) C(1,2)
#define E(x) x ##
E(q)
#define S(x) ## x
S(r)
#define BF __BASE_FILE__
BF
#ident "v1"
after
#define DEF defined
