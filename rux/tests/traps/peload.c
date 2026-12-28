/* peload.c: runs a PE32+ image of the Windows backend on Linux x86_64, for the tests of the trap lines: maps the image at
 * its preferred base, gives it Linux versions of the few functions that a program without files calls (it gets no
 * arguments), and jumps to its entry. It is not Windows: a function it does not have ends the run with 99.
 * Usage: peload PROGRAM.exe   (the exit code is the one of the program) */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#define W __attribute__((ms_abi))

static W void w_exit(uint32_t code) { _exit(code); }
static W void *w_std(uint32_t n) { return (void *)(intptr_t)(-10 - (int32_t)n); }
static W int w_write(void *h, const void *p, uint32_t n, uint32_t *done, void *o) {
  ssize_t r = write((int)(intptr_t)h, p, n);
  if (!done && !o) { fprintf(stderr, "peload: WriteFile without a place for the count\n"); _exit(98); }
  if (done) *done = r < 0 ? 0 : (uint32_t)r;
  return r >= 0;
}
static W int w_read(void *h, void *p, uint32_t n, uint32_t *done, void *o) {
  ssize_t r = read((int)(intptr_t)h, p, n);
  if (done) *done = r < 0 ? 0 : (uint32_t)r;
  return r >= 0;
}
static W void *w_alloc(void *at, size_t n, uint32_t type, uint32_t prot) {
  void *p = mmap(at, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
  return p == MAP_FAILED ? 0 : p;
}
static W int w_protect(void *p, size_t n, uint32_t prot, uint32_t *old) {
  *old = 4;
  return mprotect(p, n, prot == 1 ? PROT_NONE : PROT_READ | PROT_WRITE) == 0;
}
/* a command line without arguments: the name of the program alone */
static uint16_t name[] = {'p', 0};
static W uint16_t *w_cmdline(void) { return name; }
static W uint16_t **w_argv(const uint16_t *line, int *n) { static uint16_t *v[2] = {name, 0}; *n = 1; return v; }
static W int w_narrow(uint32_t cp, uint32_t fl, const uint16_t *w, int n, char *out, int room, void *d, void *u) {
  int i = 0;
  for (; n < 0 ? i == 0 || w[i - 1] : i < n; i++) if (out && i < room) out[i] = (char)w[i];
  return i;
}
static W void *w_free(void *p) { return 0; }
static W void w_missing(void) { write(2, "peload: a function that peload has not\n", 39); _exit(99); }

static struct { const char *name; void *f; } fns[] = {
  {"ExitProcess", w_exit}, {"GetStdHandle", w_std}, {"WriteFile", w_write}, {"ReadFile", w_read},
  {"VirtualAlloc", w_alloc}, {"VirtualProtect", w_protect},
  {"GetCommandLineW", w_cmdline}, {"CommandLineToArgvW", w_argv}, {"WideCharToMultiByte", w_narrow}, {"LocalFree", w_free},
  {0, 0}};

static uint32_t u4(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t u8at(const uint8_t *p) { uint64_t v; memcpy(&v, p, 8); return v; }

int main(int argc, char **argv) {
  static uint8_t f[1 << 24];
  FILE *in = argc > 1 ? fopen(argv[1], "rb") : 0;
  size_t n = in ? fread(f, 1, sizeof f, in) : 0;
  if (n < 512 || f[0] != 'M' || f[1] != 'Z') { fprintf(stderr, "peload: no image\n"); return 97; }
  uint8_t *pe = f + u4(f + 60), *opt = pe + 24;
  int nsec = pe[6] | pe[7] << 8;
  uint8_t *sec = opt + (pe[20] | pe[21] << 8);
  uint8_t *base = (uint8_t *)u8at(opt + 24);
  uint32_t size = u4(opt + 56);
  uint8_t *m = mmap(base, size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
  if (m != base) { fprintf(stderr, "peload: the base is taken\n"); return 96; }
  for (int i = 0; i < nsec; i++, sec += 40) memcpy(m + u4(sec + 12), f + u4(sec + 20), u4(sec + 16));
  for (uint8_t *d = m + u4(opt + 120); u4(d + 12); d += 20) {
    uint8_t *names = m + u4(d), *slots = m + u4(d + 16);
    for (; u8at(names); names += 8, slots += 8) {
      const char *want = (const char *)m + u8at(names) + 2;
      void *g = w_missing;
      for (int k = 0; fns[k].name; k++) if (!strcmp(fns[k].name, want)) g = fns[k].f;
      memcpy(slots, &g, 8);
    }
  }
  ((W void (*)(void))(m + u4(opt + 16)))();
  return 95;
}
