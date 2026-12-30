/* a header whose include is in a branch that is false on x86_64 */
#if !defined __x86_64__
# include <gnu/stubs-32.h>
#endif
int stubs_like;
