# packages/math: the finite lemma set (D-M36)

One certificate file per lemma, named after the lemma: `NAME.oblig` is the IR file of the kernel
(`selfhost/proof/oblig.rux`, format in `selfhost/proof/README.md`) and `NAME.out` its expected output
(`proved N`). `selfhost/check_proof.sh` checks every listed lemma: the kernel must accept the file, its
stdout must be `NAME.out`, and the file must be canonical (`oblig --print` reproduces it byte for byte).
A `.oblig` file that is not listed here is a failure of the same check.

Certificates are written by hand in this run: the generator has no producer for the pair induction
(`pair` lines, rule R3 of D-M35). Each `spec` and `src` line of a certificate must equal the spec fn of the
source it certifies; the kernel checks the two lines against each other, not against the Rux source.

lemmas: fib_nonneg fib_mono divmod_256 divmod_256_upper
