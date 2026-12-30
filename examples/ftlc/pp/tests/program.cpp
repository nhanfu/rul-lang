#include <cstdio>
#include <string>
#define LIMIT 10
int main() {
	for (int i = 0; i < LIMIT; ++i) printf("%d\n", i);
	return INT_MAX != 0 ? 0 : (int)sizeof(size_t);
}
