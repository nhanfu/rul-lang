// OPTS: -std=c17
#include <stdbool.h>
#include <stdalign.h>
#include <threads.h>
int a = bool; int b = true; int c = false; alignas(8) int d; thread_local int e; int f = alignof(int);
