# packages/math: the finite lemma set (D-M36)

One certificate file per lemma, named after the lemma: `NAME.oblig` is the IR file of the kernel
(`selfhost/proof/oblig.rux`, format in `selfhost/proof/README.md`) and `NAME.out` its expected output
(`proved N`). `selfhost/check_proof.sh` checks every listed lemma: the kernel must accept the file, its
stdout must be `NAME.out`, and the file must be canonical (`oblig --print` reproduces it byte for byte).
A `.oblig` file that is not listed here is a failure of the same check.

Certificates are written by hand in this run: the generator has no producer for the pair induction
(`pair` lines, rule R3 of D-M35). Each `spec` and `src` line of a certificate must equal the spec fn of the
source it certifies; the kernel checks the two lines against each other, not against the Rux source.

lemmas: fib_nonneg fib_mono divmod_256 divmod_256_upper fib_bound

`fib_bound.oblig` (D-P40, run 17) is the table of the fib upper bound: for every v with 0 <= v < 37, fib(v) <= 16777216 (2^24).
Its producer is `gen_fib_bound.py` (`python3 packages/math/gen_fib_bound.py > fib_bound.oblig`; arguments HI and M, default
37 and 2^24). The shape is a binary case split (R5) over v, one R9 congruence with a constant index per leaf, and the bounded
forall (R4) at the root. The last obligation of the file is the claim (obligation 74). A use of it at a variable index is an
R11 instance of that obligation (D-P14, D-P36, D-P39); the lemma is merged by name, see selfhost/proof/merge_use.sh.
