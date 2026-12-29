#!/usr/bin/env python3
"""Cost of the OS, channel, task and FFI opcodes of .rl against the same C calls (x86_64 Linux).

    python3 tools/perf/opsys.py [--runs=5] [--insns] [--only=a,b] [--other=name=BUILD_DIR]

Every case is one Rux program and one C program that do the same N calls and print the same result.
The Rux program is built with `rulc --dev` (no proof step; the run-time checks stay), the C one with
`gcc -O2`. Only local files, /dev/null, /dev/zero and loopback sockets are used. `--insns` also counts user
space instructions per loop turn with callgrind. `--other` adds a column for the tools of another checkout.
"""
import os
import re
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

C_HEAD = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
/* a Rux program writes the value of main to stdout as 8 bytes; the C one does the same */
static int done(long v) { if (write(1, &v, 8) != 8) return 1; return 0; }
static struct sockaddr_in loop_addr(void) {
  struct sockaddr_in a; memset(&a, 0, sizeof a);
  a.sin_family = AF_INET; a.sin_addr.s_addr = htonl(0x7f000001); return a;
}
/* a bounded MPMC queue, as a C program would write it */
typedef struct { pthread_mutex_t m; pthread_cond_t ne, nf; long head, n, cap, closed, v[64]; } chan;
#define CHAN_INIT(c) { PTHREAD_MUTEX_INITIALIZER, PTHREAD_COND_INITIALIZER, PTHREAD_COND_INITIALIZER, 0, 0, c, 0, {0} }
__attribute__((noinline)) static long ch_send(chan *q, long v, int wait) {
  pthread_mutex_lock(&q->m);
  while (q->n == q->cap) { if (!wait) { pthread_mutex_unlock(&q->m); return -11; } pthread_cond_wait(&q->nf, &q->m); }
  if (q->closed) { pthread_mutex_unlock(&q->m); return -32; }
  q->v[(q->head + q->n) % q->cap] = v; q->n++;
  pthread_cond_signal(&q->ne); pthread_mutex_unlock(&q->m); return 0;
}
__attribute__((noinline)) static long ch_recv(chan *q, long *v, int wait) {
  pthread_mutex_lock(&q->m);
  while (q->n == 0) {
    if (q->closed) { pthread_mutex_unlock(&q->m); return 0; }
    if (!wait) { pthread_mutex_unlock(&q->m); return -11; }
    pthread_cond_wait(&q->ne, &q->m);
  }
  *v = q->v[q->head]; q->head = (q->head + 1) % q->cap; q->n--;
  pthread_cond_signal(&q->nf); pthread_mutex_unlock(&q->m); return 1;
}
"""

# address bytes of 127.0.0.1:0 into the arena `addr`, and a listener that knows its port
SOCK_ARENAS = """const AF_INET = 2
const SOCK_STREAM = 1
const SOCK_DGRAM = 2
arena addr: u8 slot 0 len 32
arena peer: u8 slot 1 len 32
arena buf: u8 slot 2 len 64
"""
SET_ADDR = """
  addr[0] = u8(2)
  addr[4] = u8(127)
  addr[7] = u8(1)
"""


def path_prog(name, body, extra=""):
    """A Rux program with the path `name` in the arena `path`."""
    n = len(name)
    fill = "".join("  path[%d] = u8(%d)\n" % (k, ord(c)) for k, c in enumerate(name))
    return ("cap FS_READ | FS_WRITE | DIVERGE\narena path: u8 slot 0 len %d\narena buf: u8 slot 1 len 64\narena st: i64 slot 2 len 8\n"
            "entry fn main() -> i64 {\n%s%s  var bad = 0\n  var i = 0\n  while i < N {\n%s    i += 1\n  }\n"
            "  return bad\n}\n" % (n, fill, extra, body))


def sock_prog(setup, body, arenas=""):
    return ("cap auto\n%s%sentry fn main() -> i64 {\n%s%s  var bad = 0\n  var i = 0\n  while i < N {\n%s"
            "    i += 1\n  }\n  return bad\n}\n" % (SOCK_ARENAS, arenas, SET_ADDR, setup, body))


def c_prog(setup, body, glob=""):
    return ("%s\nint main(int argc, char **argv) {\n  long bad = 0; (void)argc; (void)argv;\n%s\n"
            "  for (long i = 0; i < N; i++) {\n%s\n  }\n  return done(bad & 63);\n}\n" % (glob, setup, body))


TCP_PAIR_RUX = """  let ls = sys_socket(AF_INET, SOCK_STREAM, 0)
  let b1 = sys_bind(ls, addr, 0, 16)
  let l1 = sys_listen(ls, 16)
  let g1 = sys_getsockname(ls, peer, 0, 16)
  let cl = sys_socket(AF_INET, SOCK_STREAM, 0)
  let c1 = sys_connect(cl, peer, 0, 16)
  let sv = sys_accept(ls, addr, 0, 0)
"""
TCP_PAIR_C = """  struct sockaddr_in a = loop_addr(); socklen_t l = sizeof a;
  int ls = socket(AF_INET, SOCK_STREAM, 0); bind(ls, (void *)&a, sizeof a); listen(ls, 16);
  getsockname(ls, (void *)&a, &l);
  int cl = socket(AF_INET, SOCK_STREAM, 0); connect(cl, (void *)&a, sizeof a);
  int sv = accept(ls, 0, 0);
"""

CASES = []


def case(name, ops, n, rux, c, **kw):
    CASES.append(dict(name=name, ops=ops, n=n, rux=rux, c=c, **kw))


case("argc", "SysArgc", 100000000,
     "cap auto\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n    s += sys_argc()\n    i += 1\n  }\n  return s & 63\n}\n",
     c_prog('  __asm__("" : "+r"(argc));', '    long x = argc - 1; __asm__("" : "+r"(x)); bad += x;'), args=["a", "b"])
case("argv", "SysArgv", 20000000,
     "cap auto\narena buf: u8 slot 0 len 64\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n    s += sys_argv(0, buf, 0, 64)\n    i += 1\n  }\n  return s & 63\n}\n",
     c_prog("  char buf[64];", '    size_t len = strlen(argv[1]); if (len > 64) len = 64; memcpy(buf, argv[1], len); __asm__("" :: "r"(buf) : "memory"); bad += len;'),
     args=["sixteen-bytes-ab"])
case("clock", "SysClockGettime", 2000000,
     "cap auto\nentry fn main() -> i64 {\n  var bad = 0\n  var last = 0\n  var i = 0\n  while i < N {\n    let t = sys_clock(1)\n    if t < last {\n      bad = 1\n    }\n    last = t\n    i += 1\n  }\n  return bad\n}\n",
     c_prog("  long last = 0; struct timespec ts;", "    clock_gettime(CLOCK_MONOTONIC, &ts); long t = ts.tv_sec * 1000000000L + ts.tv_nsec; if (t < last) bad = 1; last = t;"))
case("write", "SysWrite (file)", 1000000,
     path_prog("/dev/null", "    if sys_write(fd, buf, 0, 64) != 64 {\n      bad = 1\n    }\n",
               "  let fd = sys_open_at(AT_FDCWD, path, 0, 9, 1, 0)\n"),
     c_prog('  char buf[64] = {0}; int fd = open("/dev/null", O_WRONLY);', "    if (write(fd, buf, 64) != 64) bad = 1;"))
case("read", "SysRead (file)", 1000000,
     path_prog("/dev/zero", "    if sys_read(fd, buf, 0, 64) != 64 {\n      bad = 1\n    }\n",
               "  let fd = sys_open_at(AT_FDCWD, path, 0, 9, 0, 0)\n"),
     c_prog('  char buf[64]; int fd = open("/dev/zero", O_RDONLY);', "    if (read(fd, buf, 64) != 64) bad = 1;"))
case("open_close", "SysOpenAt + SysClose", 200000,
     path_prog("/dev/null", "    let fd = sys_open_at(AT_FDCWD, path, 0, 9, 0, 0)\n    if fd < 0 {\n      bad = 1\n    }\n    if sys_close(fd) != 0 {\n      bad = 1\n    }\n"),
     c_prog("", '    int fd = openat(AT_FDCWD, "/dev/null", O_RDONLY | O_CLOEXEC); if (fd < 0) bad = 1; if (close(fd)) bad = 1;'))
case("stat", "SysStat (path)", 500000,
     path_prog("/dev/null", "    if sys_stat(AT_FDCWD, path, 0, 9, 0, st, 0) != 0 {\n      bad = 1\n    }\n"),
     c_prog("  struct stat s; long st[8];", '    if (fstatat(AT_FDCWD, "/dev/null", &s, 0)) bad = 1; st[0] = s.st_size; st[1] = s.st_mode; st[4] = s.st_ino; __asm__("" :: "r"(st) : "memory");'))
case("fstat", "SysStat (fd)", 1000000,
     path_prog("/dev/null", "    if sys_fstat(fd, st, 0) != 0 {\n      bad = 1\n    }\n",
               "  let fd = sys_open_at(AT_FDCWD, path, 0, 9, 0, 0)\n"),
     c_prog('  struct stat s; long st[8]; int fd = open("/dev/null", O_RDONLY);', '    if (fstat(fd, &s)) bad = 1; st[0] = s.st_size; st[1] = s.st_mode; st[4] = s.st_ino; __asm__("" :: "r"(st) : "memory");'))
case("socket_close", "SysSocket + SysClose", 100000,
     sock_prog("", "    let fd = sys_socket(AF_INET, SOCK_STREAM, 0)\n    if fd < 0 {\n      bad = 1\n    }\n    if sys_close(fd) != 0 {\n      bad = 1\n    }\n"),
     c_prog("", "    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0); if (fd < 0) bad = 1; if (close(fd)) bad = 1;"))
case("setsockopt", "SysSetsockopt", 1000000,
     sock_prog("  let fd = sys_socket(AF_INET, SOCK_STREAM, 0)\n", "    if sys_setsockopt(fd, 1, 1) != 0 {\n      bad = 1\n    }\n"),
     c_prog("  int fd = socket(AF_INET, SOCK_STREAM, 0); int one = 1;", "    if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)) bad = 1;"))
case("bind_listen", "SysSocket + SysBind + SysListen + SysClose", 50000,
     sock_prog("", "    let fd = sys_socket(AF_INET, SOCK_STREAM, 0)\n    if sys_bind(fd, addr, 0, 16) != 0 {\n      bad = 1\n    }\n    if sys_listen(fd, 8) != 0 {\n      bad = 1\n    }\n    let c = sys_close(fd)\n"),
     c_prog("  struct sockaddr_in a = loop_addr();", "    int fd = socket(AF_INET, SOCK_STREAM, 0); if (bind(fd, (void *)&a, sizeof a)) bad = 1; if (listen(fd, 8)) bad = 1; close(fd);"))
case("getsockname", "SysGetsockname", 1000000,
     sock_prog("  let fd = sys_socket(AF_INET, SOCK_STREAM, 0)\n", "    if sys_getsockname(fd, peer, 0, 16) != 16 {\n      bad = 1\n    }\n"),
     c_prog("  int fd = socket(AF_INET, SOCK_STREAM, 0); struct sockaddr_in a;", "    socklen_t l = sizeof a; if (getsockname(fd, (void *)&a, &l)) bad = 1;"))
case("connect_accept", "SysConnect + SysAccept (+ 2 socket/close)", 10000,
     sock_prog("""  let ls = sys_socket(AF_INET, SOCK_STREAM, 0)
  let b1 = sys_bind(ls, addr, 0, 16)
  let l1 = sys_listen(ls, 16)
  let g1 = sys_getsockname(ls, peer, 0, 16)
""", """    let cl = sys_socket(AF_INET, SOCK_STREAM, 0)
    if sys_connect(cl, peer, 0, 16) != 0 {
      bad = 1
    }
    let sv = sys_accept(ls, addr, 0, 0)
    if sv < 0 {
      bad = 1
    }
    let x = sys_close(cl)
    let y = sys_close(sv)
"""),
     c_prog("""  struct sockaddr_in a = loop_addr(); socklen_t l = sizeof a;
  int ls = socket(AF_INET, SOCK_STREAM, 0); bind(ls, (void *)&a, sizeof a); listen(ls, 16); getsockname(ls, (void *)&a, &l);""",
            "    int cl = socket(AF_INET, SOCK_STREAM, 0); if (connect(cl, (void *)&a, sizeof a)) bad = 1; int sv = accept(ls, 0, 0); if (sv < 0) bad = 1; close(cl); close(sv);"))
case("udp", "SysSendTo + SysRecvFrom", 200000,
     sock_prog("""  let fd = sys_socket(AF_INET, SOCK_DGRAM, 0)
  let b1 = sys_bind(fd, addr, 0, 16)
  let g1 = sys_getsockname(fd, peer, 0, 16)
""", """    if sys_sendto(fd, buf, 0, 64, peer, 0, 16) != 64 {
      bad = 1
    }
    if sys_recvfrom(fd, buf, 0, 64, addr, 0, 16) != 64 {
      bad = 1
    }
"""),
     c_prog("""  struct sockaddr_in a = loop_addr(), from; socklen_t l = sizeof a; char buf[64] = {0};
  int fd = socket(AF_INET, SOCK_DGRAM, 0); bind(fd, (void *)&a, sizeof a); getsockname(fd, (void *)&a, &l);""",
            "    if (sendto(fd, buf, 64, MSG_NOSIGNAL, (void *)&a, sizeof a) != 64) bad = 1; socklen_t fl = sizeof from; if (recvfrom(fd, buf, 64, 0, (void *)&from, &fl) != 64) bad = 1;"))
case("tcp", "SysWrite + SysRead (socket)", 200000,
     sock_prog(TCP_PAIR_RUX, "    if sys_write(cl, buf, 0, 64) != 64 {\n      bad = 1\n    }\n    if sys_read(sv, buf, 0, 64) != 64 {\n      bad = 1\n    }\n"),
     c_prog(TCP_PAIR_C + "  char buf[64] = {0};", "    if (send(cl, buf, 64, MSG_NOSIGNAL) != 64) bad = 1; if (read(sv, buf, 64) != 64) bad = 1;"))
case("epoll_create", "SysEpollCreate + SysClose", 200000,
     sock_prog("", "    let ep = sys_epoll_create(0)\n    if ep < 0 {\n      bad = 1\n    }\n    let c = sys_close(ep)\n"),
     c_prog("", "    int ep = epoll_create1(EPOLL_CLOEXEC); if (ep < 0) bad = 1; close(ep);"))
case("epoll_ctl", "SysEpollCtl (ADD + DEL)", 500000,
     sock_prog("  let ep = sys_epoll_create(0)\n  let ev = sys_eventfd(0, 0)\n", "    if sys_epoll_ctl(ep, 1, ev, 1, 7) != 0 {\n      bad = 1\n    }\n    if sys_epoll_ctl(ep, 2, ev, 0, 0) != 0 {\n      bad = 1\n    }\n"),
     c_prog("  int ep = epoll_create1(0), ev = eventfd(0, 0);", "    struct epoll_event e = { EPOLLIN, { .u64 = 7 } }; if (epoll_ctl(ep, EPOLL_CTL_ADD, ev, &e)) bad = 1; if (epoll_ctl(ep, EPOLL_CTL_DEL, ev, 0)) bad = 1;"))
case("epoll_wait", "SysEpollWait (1 event)", 1000000,
     sock_prog("  let ep = sys_epoll_create(0)\n  let ev = sys_eventfd(1, 0)\n  let c0 = sys_epoll_ctl(ep, 1, ev, 1, 7)\n",
               "    if sys_epoll_wait(ep, evs, 0, 8, 0) != 1 {\n      bad = 1\n    }\n    if evs[1] != 7 {\n      bad = 1\n    }\n",
               "arena evs: i64 slot 3 len 16\n"),
     c_prog("""  int ep = epoll_create1(0), ev = eventfd(1, 0); struct epoll_event e = { EPOLLIN, { .u64 = 7 } }, got[8]; long evs[16];
  epoll_ctl(ep, EPOLL_CTL_ADD, ev, &e);""", '    if (epoll_wait(ep, got, 8, 0) != 1) bad = 1; evs[0] = got[0].events; evs[1] = got[0].data.u64; __asm__("" :: "r"(evs) : "memory"); if (evs[1] != 7) bad = 1;'))
case("eventfd_create", "SysEventfd + SysClose", 200000,
     sock_prog("", "    let ev = sys_eventfd(0, 0)\n    if ev < 0 {\n      bad = 1\n    }\n    let c = sys_close(ev)\n"),
     c_prog("", "    int ev = eventfd(0, 0); if (ev < 0) bad = 1; close(ev);"))
case("eventfd_rw", "SysWrite + SysRead (eventfd)", 500000,
     sock_prog("  let ev = sys_eventfd(0, 0)\n  buf[0] = u8(1)\n", "    if sys_write(ev, buf, 0, 8) != 8 {\n      bad = 1\n    }\n    if sys_read(ev, buf, 0, 8) != 8 {\n      bad = 1\n    }\n"),
     c_prog("  int ev = eventfd(0, 0); uint64_t v = 1;", "    if (write(ev, &v, 8) != 8) bad = 1; if (read(ev, &v, 8) != 8) bad = 1;"))

# channels without worker tasks: the cost of one operation on the one thread
CH = "cap auto\nchan q: cap 8 kind i64\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n%s    i += 1\n  }\n  return s & 63\n}\n"
case("chan_try", "ChanTrySend + ChanTryRecv + ChanRecvVal", 5000000,
     CH % "    s += try_send(q, i)\n    s += try_recv(q)\n    s += recv_val(q)\n",
     c_prog("  static chan q = CHAN_INIT(8); long v = 0;", "    bad += ch_send(&q, i, 0); bad += ch_recv(&q, &v, 0); bad += v;"))
case("chan_block", "ChanSend + ChanRecv + ChanRecvVal", 5000000,
     CH % "    s += send(q, i)\n    s += recv(q)\n    s += recv_val(q)\n",
     c_prog("  static chan q = CHAN_INIT(8); long v = 0;", "    bad += ch_send(&q, i, 1); bad += ch_recv(&q, &v, 1); bad += v;"))
case("chan_eagain", "ChanTryRecv (empty, EAGAIN)", 5000000,
     CH.replace("  while", "  s += try_send(q, 1)\n  s += try_recv(q)\n  while") % "    s += try_recv(q)\n",
     c_prog("  static chan q = CHAN_INIT(8); long v = 0; bad += ch_send(&q, 1, 0); bad += ch_recv(&q, &v, 0);", "    bad += ch_recv(&q, &v, 0);"))
case("chan_close", "ChanClose", 5000000,
     CH % "    s += close(q)\n",
     c_prog("  static chan q = CHAN_INIT(8);", "    pthread_mutex_lock(&q.m); q.closed = 1; pthread_cond_broadcast(&q.ne); pthread_cond_broadcast(&q.nf); pthread_mutex_unlock(&q.m);"))
case("chan_region", "ChanSend + ChanRecv (region, 64 f64)", 2000000,
     """cap auto
chan frames: cap 2 kind arena f64 max 64
arena fbuf: f64 slot 0 min 0 max 64
entry fn main() -> i64 effects(slot 0 owned->owned) {
  var s = 0
  grow(fbuf, 64)
  var i = 0
  while i < N {
    fbuf[0] = f64(i)
    s += send(frames, fbuf)
    s += recv(frames, fbuf)
    if fbuf[0] != f64(i) {
      s += 1
    }
    i += 1
  }
  return s & 63
}
""",
     c_prog("""  static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER; static double ring[2][64]; double a[64] = {0}; long h = 0, n = 0;""",
            """    a[0] = i;
    pthread_mutex_lock(&m); memcpy(ring[(h + n) % 2], a, sizeof a); n++; pthread_mutex_unlock(&m);
    pthread_mutex_lock(&m); memcpy(a, ring[h], sizeof a); h = (h + 1) % 2; n--; pthread_mutex_unlock(&m);
    bad += 1; if (a[0] != i) bad += 1;"""))
REGION_C = c_prog("""  static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER; static double ring[2][64]; double a[64] = {0}; long h = 0, n = 0;""",
                  """    a[0] = i;
    pthread_mutex_lock(&m); memcpy(ring[(h + n) % 2], a, sizeof a); n++; pthread_mutex_unlock(&m);
    pthread_mutex_lock(&m); memcpy(a, ring[h], sizeof a); h = (h + 1) % 2; n--; pthread_mutex_unlock(&m);
    bad += 1; if (a[0] != i) bad += 1;""")
for res, ops in (("res_recv", "ChanSend + ChanRecvRes (region, 64 f64)"), ("res_try_recv", "ChanSend + ChanTryRecvRes (region, 64 f64)")):
    case("chan_" + res, ops, 2000000,
         """cap auto
chan frames: cap 2 kind arena f64 max 64
arena fbuf: f64 slot 0 min 0 max 64
entry fn main() -> i64 effects(slot 0 owned->owned) {
  var s = 0
  grow(fbuf, 64)
  var i = 0
  while i < N {
    if 0 < len(fbuf) {
      fbuf[0] = f64(i)
    }
    s += send(frames, fbuf)
    let r = %s(frames, fbuf)
    switch r {
      SysResult.Ok(n) => { s += n }
      SysResult.Err(e) => { sys_exit(3) }
    }
    if 0 < len(fbuf) {
      if fbuf[0] != f64(i) {
        s += 1
      }
    }
    i += 1
  }
  return s & 63
}
""" % res, REGION_C)
case("chan_bind", "ChanBindEventfd", 2000000,
     "cap auto\nchan q: cap 8 kind i64\nentry fn main() -> i64 {\n  let ev = sys_eventfd(0, 0)\n  var s = 0\n  var i = 0\n  while i < N {\n    s += bind_eventfd(q, ev)\n    i += 1\n  }\n  return s & 63\n}\n",
     c_prog("  static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER; static int bound; int ev = eventfd(0, 0);", "    pthread_mutex_lock(&m); bound = ev; pthread_mutex_unlock(&m);"))

# worker tasks
case("spawn_join", "TaskSpawn + TaskJoin", 5000,
     "cap auto\nworker fn leaf(x: i64) -> i64 {\n  return x + 1\n}\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n    let h = spawn(leaf, i)\n    s += join(h)\n    i += 1\n  }\n  return s & 63\n}\n",
     c_prog("", "    pthread_t t; void *r; pthread_create(&t, 0, leaf, (void *)i); pthread_join(t, &r); bad += (long)r;",
            "static void *leaf(void *x) { return (void *)((long)x + 1); }"))
case("chan_threads", "ChanSend + ChanRecv (2 threads, cap 64)", 500000,
     """cap auto
chan q: cap 64 kind i64
worker fn produce(n: i64) -> i64 {
  var k = 0
  while k < n {
    send(q, k)
    k += 1
  }
  close(q)
  return 0
}
entry fn main() -> i64 {
  let h = spawn(produce, N)
  var s = 0
  loop {
    break if recv(q) != 1
    s += recv_val(q)
  }
  let r = join(h)
  return s & 63
}
""",
     """static chan q = CHAN_INIT(64);
static void *produce(void *a) {
  for (long k = 0; k < (long)a; k++) ch_send(&q, k, 1);
  pthread_mutex_lock(&q.m); q.closed = 1; pthread_cond_broadcast(&q.ne); pthread_mutex_unlock(&q.m); return 0;
}
int main(void) {
  pthread_t t; long s = 0, v;
  pthread_create(&t, 0, produce, (void *)(long)N);
  while (ch_recv(&q, &v, 1) == 1) s += v;
  pthread_join(t, 0); return done(s & 63);
}
""")
case("task_self", "TaskSelf", 50000000,
     "cap auto\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n    s += task_self()\n    i += 1\n  }\n  return s & 63\n}\n",
     c_prog("", "    long x = self_id; __asm__(\"\" : \"+r\"(x)); bad += x;", "static __thread long self_id;"))
case("cpu_count", "SysCpuCount", 500000,
     "cap auto\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n    s += cpu_count()\n    i += 1\n  }\n  return s & 63\n}\n",
     c_prog("", "    cpu_set_t set; sched_getaffinity(0, sizeof set, &set); bad += CPU_COUNT(&set);"))

# FFI: calls into a small library that the script builds (libopsys.so)
LIB_C = r"""
long ops_add(long a, long b) { return a + b; }
long ops_six(long a, long b, long c, long d, long e, long f) { return a + b + c + d + e + f; }
double ops_fadd(double a, double b) { return a + b; }
long ops_first(const unsigned char *p, long n) { return n > 0 ? p[0] : 0; }
void ops_poke(unsigned char *p, long n) { if (n > 0) p[0]++; }
"""
EXT = 'extern "libopsys.so" fn '
FFI = "cap auto\n%s\nentry fn main() -> i64 {\n%s  var s = 0\n  var i = 0\n  while i < N {\n%s    i += 1\n  }\n  return s & 63\n}\n"
case("ffi_i64", "FfiCall (2 x i64)", 100000000,
     FFI % (EXT + "ops_add(i64, i64) -> i64", "", "    s += ops_add(i, 1)\n"),
     c_prog("", "    bad += ops_add(i, 1);", "long ops_add(long, long);"), lib=True)
case("ffi_six", "FfiCall (6 x i64)", 50000000,
     FFI % (EXT + "ops_six(i64, i64, i64, i64, i64, i64) -> i64", "", "    s += ops_six(i, 1, 2, 3, 4, 5)\n"),
     c_prog("", "    bad += ops_six(i, 1, 2, 3, 4, 5);", "long ops_six(long, long, long, long, long, long);"), lib=True)
case("ffi_f64", "FfiCall (2 x f64 -> f64)", 100000000,
     (FFI % (EXT + "ops_fadd(f64, f64) -> f64", "  var x = 0.0\n", "    x = ops_fadd(x, 1.0)\n")).replace("return s & 63", "return i64(x) & 63"),
     c_prog("  double x = 0;", "    x = ops_fadd(x, 1.0);", "double ops_fadd(double, double);").replace("return done(bad & 63)", "return done((long)x & 63)"), lib=True)
case("ffi_buf_ro", "FfiBuf ro + FfiCall", 50000000,
     FFI % ("arena b: u8 slot 0 len 64\n" + EXT + "ops_first(ro, i64) -> i64", "  b[0] = u8(3)\n", "    s += ops_first(ro(b, 0, 64), 64)\n"),
     c_prog("  unsigned char b[64] = {3};", "    bad += ops_first(b, 64);", "long ops_first(const unsigned char *, long);"), lib=True)
case("ffi_buf_mut", "FfiBuf mut + FfiCall", 50000000,
     FFI % ("arena b: u8 slot 0 len 64\n" + EXT + "ops_poke(mut, i64) -> void", "", "    ops_poke(mut(b, 0, 64), 64)\n    s += i64(b[0])\n"),
     c_prog("  unsigned char b[64] = {0};", "    ops_poke(b, 64); bad += b[0];", "void ops_poke(unsigned char *, long);"), lib=True)

# a plain loop in a program that also has one channel operation: before this work the channel node sent the whole
# program to the unoptimized generator
case("loop_with_chan", "vòng tính + 1 ChanTrySend", 200000000,
     "cap auto\nchan q: cap 8 kind i64\nentry fn main() -> i64 {\n  var s = 0\n  var i = 0\n  while i < N {\n    s = (s + (i ^ (s >> 3))) & 1048575\n    i += 1\n  }\n  let r = try_send(q, s)\n  return s & 63\n}\n",
     c_prog("  long s = 0; static chan q = CHAN_INIT(8);", "    s = (s + (i ^ (s >> 3))) & 1048575;\n  }\n  ch_send(&q, s, 0); bad = s;\n  for (; 0;) {"))


def sh(*cmd, **kw):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kw)
    return p


def build_rux(tools, work, c, n, tag):
    src = os.path.join(work, "%s_%s_%d.rux" % (c["name"], tag, n))
    exe = src[:-4]
    with open(src, "w") as f:
        f.write(re.sub(r"\bN\b", str(n), c["rux"]))
    p = sh(os.path.join(tools, "rulc"), "--dev", src, exe)
    if p.returncode:
        return None, p.stderr.decode().strip().splitlines()[-1]
    return exe, ""


def build_c(work, c, n):
    src = os.path.join(work, "%s_c_%d.c" % (c["name"], n))
    exe = src[:-2]
    with open(src, "w") as f:
        f.write(C_HEAD + c["c"])
    cmd = ["gcc", "-O2", "-fno-builtin", "-DN=%dL" % n, src, "-o", exe, "-pthread"]
    if c.get("lib"):
        cmd += ["-L" + work, "-lopsys"]
    p = sh(*cmd)
    if p.returncode:
        sys.exit(p.stderr.decode())
    return exe


def timed(exe, c, env, runs):
    ts, code = [], None
    for _ in range(runs):
        t = time.perf_counter()
        p = sh(exe, *c.get("args", []), env=env)
        ts.append(time.perf_counter() - t)
        if code is not None and (p.returncode, p.stdout) != code:
            sys.exit("%s: the result changes between runs" % exe)
        code = (p.returncode, p.stdout)
    ts.sort()
    return ts[len(ts) // 2], code


def insns(exe, c, env):
    p = sh("valgrind", "--tool=callgrind", "--callgrind-out-file=/dev/null", exe, *c.get("args", []), env=env)
    m = re.search(rb"Collected : (\d+)", p.stderr)
    return int(m.group(1)) if m else None


def main():
    runs, only, count, others = 5, None, False, []
    for a in sys.argv[1:]:
        if a.startswith("--runs="):
            runs = int(a[7:])
        elif a.startswith("--only="):
            only = a[7:].split(",")
        elif a == "--insns":
            count = True
        elif a.startswith("--other="):
            others.append(a[8:].split("=", 1))
        else:
            sys.exit(__doc__)
    tools = others + [["rux", os.path.join(ROOT, "rux", "build")]]
    with tempfile.TemporaryDirectory() as work:
        with open(os.path.join(work, "lib.c"), "w") as f:
            f.write(LIB_C)
        if sh("gcc", "-O2", "-shared", "-fPIC", os.path.join(work, "lib.c"), "-o", os.path.join(work, "libopsys.so")).returncode:
            sys.exit("cannot build libopsys.so")
        env = dict(os.environ, LD_LIBRARY_PATH=work)
        head = ["case", "opcodes", "C ns"] + ["%s ns" % t[0] for t in tools] + ["rux - C ns", "rux / C"]
        if count:
            head += ["C insns"] + ["%s insns" % t[0] for t in tools]
        print("| " + " | ".join(head) + " |")
        print("|" + "---|" * len(head))
        for c in CASES:
            if only and c["name"] not in only:
                continue
            n = c["n"]
            cexe = build_c(work, c, n)
            ct, cc = timed(cexe, c, env, runs)
            row = [c["name"], c["ops"], "%.1f" % (ct * 1e9 / n)]
            last = None
            for tag, d in tools:
                exe, err = build_rux(d, work, c, n, tag)
                if not exe:
                    row.append("không dựng được")
                    last = None
                    continue
                t, code = timed(exe, c, env, runs)
                if code != cc:
                    sys.exit("%s (%s): result %r, C gives %r" % (c["name"], tag, code, cc))
                row.append("%.1f" % (t * 1e9 / n))
                last = t
            row += ["%.1f" % ((last - ct) * 1e9 / n), "%.2f" % (last / ct)] if last else ["-", "-"]
            if count:
                small = max(n // 1000, 1000)
                a0, a1 = build_c(work, c, small), build_c(work, c, 2 * small)
                i0, i1 = insns(a0, c, env), insns(a1, c, env)
                row.append("%.0f" % ((i1 - i0) / small) if i0 and i1 else "-")
                for tag, d in tools:
                    e0 = build_rux(d, work, c, small, tag)[0]
                    e1 = build_rux(d, work, c, 2 * small, tag)[0]
                    i0 = insns(e0, c, env) if e0 else None
                    i1 = insns(e1, c, env) if e1 else None
                    row.append("%.0f" % ((i1 - i0) / small) if i0 and i1 else "-")
            print("| " + " | ".join(row) + " |", flush=True)


if __name__ == "__main__":
    main()
