#define X 1
#define XY 9
#define P(a,b) a##b
#define Q(a,b) P(a,b)
P(X,Y) Q(X,Y)
