#!/usr/bin/env python3
# packages/math/gen_fib_bound.py [HI [M]]: writes the certificate fib_bound.oblig (D-P40, run 17) on stdout.
#
# The lemma: for every v with 0 <= v < HI, fib(v) <= M. The producer is outside the trusted base: the kernel
# (selfhost/proof/oblig.rux) checks every line it writes. The shape is a binary case split on v (rule R5) over the
# interval [lo, hi), with the hyps v - lo >= 0 and hi - 1 - v >= 0 at every node; each leaf [c, c+1) is one R9
# congruence with the constant index c (the value fact of F(c), D-P37), and the root is a bounded forall (rule R4).
# The defaults are the table of the proof of ok_fib_iter: HI = 37 (v <= 36) and M = 2^24 (the limit LIMIT).
import sys

HI = int(sys.argv[1]) if len(sys.argv) > 1 else 37
M = int(sys.argv[2]) if len(sys.argv) > 2 else 16777216

# fib(c) for the declared spec (C1 = 1, C2 = 1, C0 = 0, V0 = 0, V1 = 1), as the kernel evaluates it
def fib(c):
    p, q = 0, 1
    if c == 0:
        return p
    for _ in range(1, c):
        p, q = q, p + q
    return q

def lin_v(coef, const):
    # the linear form coef*v + const in canonical text (constant last, omitted when 0)
    s = "%d*v" % coef if coef != 1 else "1*v"
    if coef == 0:
        s = ""
    if const != 0:
        s = (s + " " if s else "") + str(const)
    return s if s else "0"

out = []
count = [0]

def emit(lines):
    count[0] += 1
    n = count[0]
    out.append("obligation %d" % n)
    out.extend(lines)
    return n

def head(what, note, helptext):
    return ["at fib_bound.oblig:1:1", "what " + what, "note " + note, "help " + helptext]

GOAL = "-1*fv %d" % M

def node(lo, hi):
    # returns the number of the obligation that proves the goal on [lo, hi)
    if hi - lo == 1:
        c = lo
        hyps = [lin_v(1, -c), lin_v(-1, c)]
        lines = head("fib(v) <= M for v = %d" % c,
                     "cannot show %d - fib(v) >= 0 at v = %d" % (M, c),
                     "fib(%d) by congruence with v = %d, and the value of fib(%d)" % (c, c, c))
        lines += ["hyp guard " + h for h in hyps]
        lines += ["goal " + GOAL, "rule R9 fv f%d 1 2 0 0 0 1 0 1 1" % c]
        return emit(lines)
    m = (lo + hi) // 2
    left = node(lo, m)
    right = node(m, hi)
    lines = head("case split on v >= %d inside v in [%d, %d)" % (m, lo, hi),
                 "cannot show %d - fib(v) >= 0 on both sides of the split" % M,
                 "split on v - %d >= 0 (node %d) and %d - v >= 0 (node %d)" % (m, right, m - 1, left))
    lines += ["hyp guard " + lin_v(1, -lo), "hyp guard " + lin_v(-1, hi - 1)]
    lines += ["goal " + GOAL, "rule R5 %s %d %d" % (lin_v(1, -m), right, left)]
    return emit(lines)

root = node(0, HI)
body = root
r4 = emit(head("for every v in [0, %d) fib(v) <= %d" % (HI, M),
               "cannot show %d - fib(v) >= 0 for all v in the domain" % M,
               "bounded forall over the case split (obligation %d)" % body)
          + ["goal " + GOAL, "rule R4 v %d %d" % (HI, body)])

decls = ["spec fib 1 1 0 0 1", "src fib 1 1 0 0 1", "app fv fib 1*v"]
decls += ["app f%d fib %d" % (c, c) for c in range(HI)]

sys.stdout.write("\n".join(decls + out) + "\n")
