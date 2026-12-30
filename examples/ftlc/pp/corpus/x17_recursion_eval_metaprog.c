#define EMPTY()
#define DEFER(id) id EMPTY()
#define EXPAND(...) __VA_ARGS__
#define CAT(a,b) a##b
#define FOO() 1 DEFER(FOO_I)()
#define FOO_I() 2
EXPAND(FOO())
EXPAND(EXPAND(FOO()))
