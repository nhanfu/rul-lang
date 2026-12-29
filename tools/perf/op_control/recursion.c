/* Func, Call, Return in a recursion (fib): the checks of the call stack stay */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
static u64 fib(i64 n) { if (n < 2) return n; return fib(n - 1) + fib(n - 2); }

int main(int argc, char **argv) {
  (void)argv;
  u64 s = fib(34 + argc - 1);
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
