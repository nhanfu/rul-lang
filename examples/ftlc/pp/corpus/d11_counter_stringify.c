#define S(a) #a
#define XS(a) S(a)
XS(__COUNTER__) XS(__COUNTER__)
