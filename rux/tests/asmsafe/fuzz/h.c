#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <signal.h>
#include <setjmp.h>
#include <sys/mman.h>
#include <sys/time.h>
#include <unistd.h>
struct fun { void (*f)(void); void **k; int nreg; int size[2]; int mut[2]; int minlen[2]; int nlen; int ncap; int tab; };
#include "tab.inc"
void tramp(void (*f)(void), uint64_t *in, uint64_t *out);
extern unsigned char *stk; /* where the function's stack starts: the return address is just below, nothing above */
static sigjmp_buf jb;
static volatile int sig;
static volatile uint64_t where;
static void handler(int s, siginfo_t *si, void *u) { sig = s; where = (uint64_t)si->si_addr; siglongjmp(jb, 1); }
static uint64_t st_;
static uint64_t rnd(void) { st_ ^= st_ << 13; st_ ^= st_ >> 7; st_ ^= st_ << 17; return st_; }
static uint64_t special(void) {
  static const uint64_t s[] = {0, 1, 2, 3, 4, 7, 8, 15, 16, 63, 64, 100, 255, 256, 0x7fffffffULL, 0x80000000ULL,
    0xffffffffULL, 0x100000000ULL, 0x7fffffffffffffffULL, 0x8000000000000000ULL, ~0ULL, ~1ULL, ~7ULL, 0x100000001ULL, 0xfffffff8ULL};
  uint64_t r = rnd();
  if (r % 4 == 0) return rnd();
  if (r % 4 == 1) return rnd() % 20;
  return s[rnd() % (sizeof s / sizeof *s)];
}
#define PG 4096
#define SPAN (4 * PG)
/* a block of SPAN bytes between two pages nothing may touch */
static unsigned char *block(void) {
  unsigned char *m = mmap(0, SPAN + 2 * PG, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  mprotect(m + PG, SPAN, PROT_READ | PROT_WRITE);
  return m + PG;
}
static void fill(unsigned char *p, size_t n) {
  int mode = rnd() % 3;
  for (size_t i = 0; i < n; i++) p[i] = mode == 0 ? rnd() : mode == 1 ? 0xff : (rnd() % 3 ? 0 : rnd() % 20);
}
int main(int argc, char **argv) {
  static char alt[1 << 16];
  stack_t ss = {.ss_sp = alt, .ss_size = sizeof alt};
  sigaltstack(&ss, 0);
  struct sigaction sa = {0};
  sa.sa_sigaction = handler;
  sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
  sigaction(SIGSEGV, &sa, 0); sigaction(SIGBUS, &sa, 0); sigaction(SIGFPE, &sa, 0); sigaction(SIGILL, &sa, 0);
  sigaction(SIGVTALRM, &sa, 0);
  unsigned char *blk[2] = {block(), block()}, *tb = block();
  unsigned char *own = block();
  stk = own + SPAN;
  static unsigned char copy[2][SPAN];
  long runs = 0, hung = 0, holes = 0;
  uint64_t seed = strtoull(argv[1], 0, 10);
  for (int i = 0; i < nfuns; i++) {
    struct fun *F = &funs[i];
    st_ = 0x9e3779b97f4a7c15ULL ^ (seed + i * 2654435761u);
    int bad = 0, loops = 0;
    for (int t = 0; t < 600 && !bad && loops < 3; t++) {
      int end = t & 1; /* the region ends at the guard page, or starts at it */
      uint64_t len[2] = {0, 0}, n;
      unsigned char *reg[2] = {0, 0};
      for (int g = 0; g < F->nreg; g++) {
        uint64_t extra = rnd() % 3 == 0 ? rnd() % 100 : rnd() % 6;
        if (rnd() % 4 == 0) extra = 0;
        len[g] = F->minlen[g] + extra;
        if (len[g] * F->size[g] > SPAN) len[g] = SPAN / F->size[g];
        size_t bytes = len[g] * F->size[g];
        mprotect(blk[g], SPAN, PROT_READ | PROT_WRITE);
        memset(blk[g], 0xA5, SPAN);
        reg[g] = end ? blk[g] + SPAN - bytes : blk[g];
        fill(reg[g], bytes);
        memcpy(copy[g], blk[g], SPAN);
        if (!F->mut[g]) mprotect(blk[g], SPAN, PROT_READ);
      }
      if (F->tab) {
        mprotect(tb, SPAN, PROT_READ | PROT_WRITE);
        unsigned char *k = end ? tb + SPAN - F->tab : tb;
        fill(k, F->tab);
        *F->k = k;
        mprotect(tb, SPAN, PROT_READ);
      }
      if (F->nlen) n = rnd() % 3 == 0 ? len[0] : rnd() % (len[0] + 1);
      else if (F->ncap) n = rnd() % 3 == 0 ? (uint64_t)F->ncap - 1 : rnd() % F->ncap;
      else n = special();
      uint64_t in[15], out[6];
      for (int r = 0; r < 15; r++) {
        uint64_t l = len[F->nreg > 1 ? rnd() % 2 : 0];
        in[r] = rnd() % 3 == 0 ? l + rnd() % 3 - 1 : special();
      }
      fill(own, SPAN);
      int p = 0;
      for (int g = 0; g < F->nreg; g++) in[p++] = (uint64_t)reg[g];
      in[p] = n;
      runs++;
      if (sigsetjmp(jb, 1) == 0) {
        struct itimerval it = {{0, 0}, {0, 20000}}, off = {{0, 0}, {0, 0}};
        setitimer(ITIMER_VIRTUAL, &it, 0);
        tramp(F->f, in, out);
        setitimer(ITIMER_VIRTUAL, &off, 0);
        static const int saved[6] = {9, 10, 11, 12, 13, 14};
        for (int r = 0; r < 6; r++)
          if (out[r] != in[saved[r]]) { printf("HOLE f%ld saved register %d lost\n", (long)(F->f ? i : i), r); bad = 1; }
        for (int g = 0; g < F->nreg; g++) {
          size_t bytes = len[g] * F->size[g], at = reg[g] - blk[g];
          if (memcmp(blk[g], copy[g], at) || memcmp(blk[g] + at + bytes, copy[g] + at + bytes, SPAN - at - bytes)) {
            printf("HOLE f%d wrote outside region %d\n", i, g); bad = 1; }
        }
      } else {
        if (sig == SIGVTALRM) { hung++; loops++; continue; }
        printf("HOLE f%d signal %d at %p (regions %p+%lu %p+%lu n=%lu)\n", i, sig, (void *)where, reg[0], len[0], reg[1], len[1], n);
        bad = 1;
      }
    }
    holes += bad;
  }
  printf("functions %d runs %ld cut-off %ld holes %ld\n", nfuns, runs, hung, holes);
  return 0;
}
