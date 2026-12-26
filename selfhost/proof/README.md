# selfhost/proof: the kernel of the Rux proof pipeline

Design: `selfhost/design/rux-proof.md` (D-P10 layers, D-M1..D-M8 for this slice).
Pipeline and tests: `selfhost/check_proof.sh`, tests in `selfhost/tests/proof`.

    rux NAME.rux --oblig < NAME.rux > NAME.oblig     front end (layer 1): writes the obligations
    oblig < NAME.oblig                              kernel (layer 3): checks them
    oblig --print < NAME.oblig                      prints the canonical IR (round trip)

The kernel reads only the `.oblig` text. It does not read Rux source and does not search: it checks.

## The IR (`.oblig`, version 1)

A file starts with its declarations, in this order (D-M28, D-M32): `spec NAME C1 C2 C0 V0 V1` and `src ...`
for each spec fn, `app NAME F LIN` for each app atom, and `mono NAME A B` for each monomial (NAME = A * B, D-M32).
Each `spec` line needs its `src` line, also when the file ends after the `spec` lines: such a file is malformed.
Then, after the monos (D-P46): `cell NAME REG VER LIN` for each cell atom (NAME is REG[LIN] in state VER, a natural number),
then `store REG V W S LIN` for each store (region REG written at the index name S with the value LIN, from state V to W = V + 1;
one store per (REG, V)). All cell lines come before all store lines.
A monomial is named after its pair: `mono$LEN$A$B`, LEN the number of bytes of A, no leading zero (D-P96). The kernel compares the
name with the pair of the line, so a product cannot carry the name of another pair.
The declarations are definitions (D-P97): a name is declared once over app, mono, cell and rapp lines, and no declaration depends on its
own value, through any chain of arguments, pairs, indices, store indices and stored values. Then values for the undeclared names
always give values for the declared ones, so a declaration alone cannot make a false goal true.
Then the obligations. Each obligation is exactly these lines, in this order:

    obligation N           N = 1, 2, 3, ... in file order (consecutive, from 1)
    at TEXT                source position, free text to end of line
    what TEXT              headline of a refusal
    note TEXT              second line of a refusal
    help TEXT              third line of a refusal
    hyp TAG LIN            zero or more; each hypothesis is LIN >= 0, with its source TAG (D-M17):
                           req, inv, guard, ssa, cell or ens; no tag or another word is a malformed file
    goal LIN               exactly one; the claim is LIN >= 0
    pair LIN               optional (D-M35), after goal, only before `rule R3`: the partner claim H of a pair induction
    rule R1 C1 ... CK      K = (number of hyp lines) + 1; natural numbers
    rule R3 VAR B S        VAR a name, B and S obligation numbers; with a pair line: rule R3 VAR B S PB PS (five numbers)
    rule R4 VAR HI BODY    VAR a name, HI a LIN, BODY an obligation number

Every line ends with one newline. No blank lines, no comments, no leading spaces.

A linear form LIN is one or more terms separated by a single space, or the single word `0`:
- a term is `COEF*NAME` (COEF a signed integer, written without `+`) or a plain integer (the constant);
- a NAME matches `[A-Za-z_$#][A-Za-z0-9_$#]*`;
- canonical: the names are in strictly increasing bytewise order, no name repeats, no coefficient is 0, a
  constant comes last and is omitted when 0, and integers have no leading `+`, no leading zero, no `-0`.
- A non-canonical LIN is refused, not rewritten.
- Limits: |integer| <= 2^24, at most 15 terms per LIN, at most 64 hyp lines per obligation, at most 4096 obligations.

Bounds of the kernel. Every integer read from the file is |x| <= 2^24 (LIMIT). A linear form has
at most 15 terms, so a tightened atom has at most 15 coefficients, each at most 2^24 after the division by
its gcd d >= 1. A check sums at most 65 atoms (64 hyps and the negated goal), each weighted by a
certificate of at most 2^24. Therefore every coefficient of the sum is below 65 * 2^24 * 2^24 < 2^55 and
every constant is below 65 * 2^24 * (2^24 + 1) < 2^55: no intermediate value leaves i64.

Region sizes follow from the same limits and from the 4 MiB input cap (INPUT_MAX; the kernel
stops reading above it and prints a message, whatever the size of the file). A term takes at
least 4 bytes of input (`C*x` plus one separator or newline), so at most 2^20 terms fit (MAXTERM).
Names are interned, so there are at most MAXTERM names plus one VAR per obligation (MAXNAME).
An obligation has at most 64 hyps, one goal and one HI form, and the declarations have at most 384 forms, so a file has at most
4096 * 66 + 384 = 270720 forms. MAXLIN = 271360 leaves 640 for the forms that one rule computes; they are thrown away after each obligation.
An R1 rule has at most 65 certificate coefficients, so MAXCOEF = 4096 * 66.

Meaning:
- R1 (linear, over the integers, with tightening). Let H be the hyps and g the goal. Use -g-1 (the negated goal). Tighten
  each atom a (a LIN >= 0): let d be the gcd of its variable coefficients (d = 1 when there are none); the atom becomes
  (each coefficient / d) and the constant floor(constant / d). The certificate C1..CK (K = H+1) is accepted when
  C1*h1 + ... + CH*hH + C(H+1)*(-g-1), with the tightened atoms, has no variable and a negative constant.
- R4 (bounded forall). `rule R4 VAR HI BODY` on an obligation with goal G and hyps H claims: for all VAR with
  0 <= VAR < HI, G holds. Accepted when: VAR does not occur in any hyp of H or in HI; BODY < this number and BODY was
  accepted; the goal of BODY equals G; every hyp of H is a hyp of BODY; BODY has the hyp `1*VAR` and the hyp `HI - 1 - VAR`
  (after canonical form), and no other hyp.
- R2 (equality substitution, D-M19, D-M32). `rule R2 I J K BODY`: hyps I and J are X >= 0 and -X >= 0; BODY < this number
  and accepted; goal - goal(BODY) - K * X is identically zero. Each hyp of BODY is a hyp of this obligation, or the image
  of one under the substitution A := B, where X = 1*A - 1*B (no constant): A is renamed to B in the linear terms, and a
  monomial whose pair (declared by `mono`) contains A is renamed to the declared monomial of the new pair (refused when
  that monomial is not declared). The kernel reads the pair from the name of the monomial (D-P96).
- R3 (induction over the naturals, D-M19). `rule R3 VAR BASE STEP`: VAR is in no hyp; BASE and STEP < this number and
  accepted; goal(BASE) = goal - a*VAR and goal(STEP) = goal + a, a the coefficient of VAR in goal; the hyps of BASE are
  hyps of this obligation; the hyps of STEP are exactly the hyps of this obligation, the goal, and `1*VAR`.
- R3 in pair form (D-M35). With a `pair H` line, `rule R3 VAR B S PB PS`: the goal G(VAR) and the partner H(VAR) are proved
  together. B and PB < this number and accepted, with goal G(0) and H(0); S and PS < this number and accepted, with goal G(VAR+1)
  and H(VAR+1), where the substitution VAR := VAR+1 (or := 0) replaces VAR in the terms and in the arguments of the app atoms
  (an app of the same spec fn at the new argument must be declared, else refused; an argument with an app atom is refused).
  The hyps of B and PB are hyps of this obligation; the hyps of S and PS are exactly the hyps of this obligation, G, H and `1*VAR`;
  VAR is in no hyp of this obligation. The two claims are one induction (simultaneous, so a step may use either one).
- R9 (spec fn unfolding, D-M28, D-M35). A base obligation (`rule R9 A` followed by the certificate) has as goal a linear form
  whose terms are all app atoms with constant argument 0 or 1 (A is one of them). The certificate has the hyps, then the two
  derived facts (value - V and V - value) of each atom in the order of the goal's terms, then the negated goal.
- R11 (instance of a universal fact, D-P14). `rule R11 VAR BODY W`: BODY < this number and accepted, of rule R3 (single or
  pair form) with universal variable VAR. Accepted when `1*W >= 0` is a hyp of this obligation, every hyp of BODY is a hyp of
  this obligation, and the goal of this obligation is the goal of BODY with VAR renamed to W (an app of VAR in its argument
  is replaced by the declared app of the same spec fn at the renamed argument; a monomial with VAR, or W already in the
  goal, is refused). Claim: for every VAR >= 0, the hyps imply the goal, so the instance at W holds.
- R12 (monomial equality, D-P18). `rule R12 I J K BODY`: the arguments and hyp conditions of R2. The goal of this
  obligation is renamed under A := B (the substitution of X = A - B, monomials by their declared pairs), and the renamed
  goal must equal goal(BODY) + K * X. Accepted only when every name of the goal has its image declared (mono).
- R13 (square of a linear form, D-P25). `rule R13 K L`: K is an integer >= 0 and L a canonical linear form. The kernel
  expands L * L over the declared monomials (a pair of names must have a `mono` line, either order) and accepts when
  goal - L * L - K is identically zero. Claim: goal = L * L + K >= 0. The hyps are not read. Used for `use NAME(e)` of the
  lemma `lemma NAME(x: i64) ensures x * x >= 0 {}` (the generator's item F). The pair of a `mono` line is read from its name (D-P96).
- R16 (product of two hyps, D-D16 of rux-data-types-plan.md). `rule R16 I J C1 ... CK`: K = (number of hyp lines) + 2. I and J are hyp numbers
  (1-based, between 1 and the number of hyps). The kernel expands hyp I * hyp J over the declared monomials (refused when a pair has no
  `mono` line) and checks the certificate as in R1, with the product as a last atom that is not tightened; its coefficient is CK.
- R14 (cell frame and write, D-P46). `rule R14 CASE DIR OLD NEW`: OLD and NEW are cells of one region with the same index form K;
  OLD is at version V of a store (S, VAL), NEW at version W. CASE 0 (K < S) or 1 (K > S): the case fact `S - K - 1 >= 0` (resp.
  `K - S - 1 >= 0`) is a hyp of this obligation; CASE 2 (K = S, the write): the hyps `K - S >= 0` and `S - K >= 0` are both there.
  The goal must be identically NEW - OLD (CASE 0, 1) or NEW - VAL (CASE 2) when DIR 0, and the negative of that when DIR 1 (an exact
  sum, xzero). Claim: the goal holds, since the store leaves R[K] unchanged for K < S and K > S, and writes VAL at K = S.
  Trust: the `cell` and `store` lines state the meaning of the atoms and the store; the kernel checks their use, not their source
  (the generator writes them). A frame at K = S (a store name S with no other index) is accepted only when the hyps are
  contradictory, which is vacuous. Refused: the same atom before and after a store (the versions must be V and V + 1).
- Cell hyps (D-P47, run 21; D-P51, run 23). A hyp tagged `cell` is taken without a check of its own, so the kernel checks its
  link: it must be the goal (the same linear form) of an accepted rule R14 obligation that comes earlier in the file, AND the
  case fact of that R14 (its hyp CASE 0/1, or both hyps of CASE 2; none for a constant store index) must be a hyp of the
  obligation that uses the cell hyp. Otherwise the obligation is refused (ob::cells_backed, ob::case_in, run in check_all after
  the rule). Before D-P51 the case was not required: a cell fact of i <> j was used where i = j (mutants/cell_scope). The generator writes the two R14 obligations
  of a link (the frame, or the write) before the two facts of the link. Tests: accept/cell_link (linked), mutants/cell_unbacked.
- R3, R4 and R11 (D-P14 note, D-P97): VAR must not be a declared name, and a hyp or a goal that depends on VAR through a monomial, a cell
  (its index or a store of its region) or a sum is refused, at any depth. The pair form of R3 still takes an app with VAR in its argument.
- Region reads in contracts (D-P54, run 26; the kernel is unchanged). A requires may read a region at a symbolic index: the
  read is the cell of the state at entry (a base cell, an atom with no fact), and an ensures reads its regions as the body
  does (the frame links R14 are written at the return). A call's requires are checked before the cells are forgotten, and
  their index is substituted by the arguments. A cell line names the function it belongs to (the name offset is f * 2^20),
  so the names are unique over the program. Tests: accept/ and mutants are in tests/proof: ok_req_index, ok_frame_req,
  ok_same_index, ok_cells_two_fns; bad_frame_req, bad_same_atom, bad_req_index, bad_call_req.
- Case split of an ensures on a symbolic index (D-P55, run 26; the kernel is unchanged). A region read after a store at a
  symbolic index is split by R5 on the read index against the store index (LIN and -LIN-1, both children). Each R5 parent
  has the window of its entry; the children carry the split facts and the cell facts. A walk that ends at a version with no
  store returns the cell of the current version, the same atom in every case. Tests: ok_split_frame (proved 26),
  bad_split_frame (refused).
- R5 (case split, D-M19). `rule R5 LIN B1 B2`: B1 and B2 < this number and accepted; both goals equal the goal; the hyps
  of B1 are hyps of this obligation or equal LIN; the hyps of B2 are hyps of this obligation or equal -LIN - 1. A hyp
  tagged `cell` (D-P53, run 25) may be a hyp of a child only (not of this obligation): the child is then checked by
  cells_backed like any obligation, so its R14 and that R14's case fact must be hyps listed in the child itself (the child's
  own hyps, not the parent's). Tests: accept/cell_child; mutants/cell_child_nor14 (no R14 for the cell),
  mutants/cell_child_nocase (the case fact is missing from the child).
- A BODY, BASE, STEP or case child of R2, R3, R4, R5 and R12 holds for every value of its names: an obligation of rule R3
  (single or pair form) or R4 holds only on its domain and is refused there (only R11 takes one).
- An obligation is accepted when its rule holds. Obligations are checked in file order and a rule may refer only to
  earlier obligations, so there are no cycles.

## What the kernel takes on trust (D-P98)

The kernel does not read the program. An accepted file says: the goals follow from the hyps. It does not say that the hyps and the
goals describe the program. Per kind of line:

| Line | Checked by the kernel | Taken on trust |
|---|---|---|
| `mono` | the name gives the pair; one meaning per name; no cycle | nothing |
| `app`, `spec`, `src` | `spec` equals `src`; one meaning per name; no cycle | that `src` is the recurrence written in the program (the generator writes both lines) |
| `cell`, `store`, `rapp` | versions, one store per state, one meaning per name; no cycle; the case fact of each use | that the lines are the writes of the program: none missing, in order, with the index and value of the statement |
| hyp `cell` | it is the goal of an accepted R14 or R15, with its case fact | nothing more than the `cell` and `store` lines |
| hyp `req`, `ens`, `inv` | nothing; they are listed (`assume`) | that each one is proved where the generator says: at the calls, at the returns, on entry and at each back edge |
| hyp `guard` | nothing; not listed | that the path has this condition |
| hyp `ssa` | nothing; not listed | assignments, products as forms, sizes and lengths, facts of operators, joins of paths, `i <= n - 1` from `i <= n` and `i != n` |
| goal, `at`, `what` | nothing | that every index, call, return and loop has its obligation, with the right form |

`rulc` leaves out only the run-time checks of `requires` in a proved program (`--proved`); the bounds check of a region access and the
verifier (`vfy`) do not use the obligations.

## Kernel behaviour

- `oblig < F`: checks every obligation. If all are accepted, prints one `assume TAG LIN` line for each distinct
  hypothesis tagged req or inv (D-M17, a superset of the undischarged ones, see rux-proof.md), then `proved N` to
  stdout (N = count), and exits 0.
  Otherwise prints nothing to stdout, prints one block per refused obligation to stderr, and exits 1.
  A refused obligation prints exactly:
      error: WHAT
        --> AT
         | NOTE
         = help: HELP
- A malformed file: prints `oblig: line L: REASON` to stderr, prints nothing to stdout, exits 1 and stops. Reasons used by
  the tests: `linear form is not canonical`, `certificate coefficient is not a natural number`.
- `oblig --print < F`: prints the parsed file in the canonical form above. For a file in canonical form the output is
  byte for byte the input (`ir/*.oblig`).

## Header `use` (D-P42, D-P43, run 18)

A program may name a library certificate in its header, one `use NAME` item per line (before or between the functions,
no arguments). The harness (`selfhost/check_proof.sh`) merges `packages/math/NAME.oblig` in front of the program's
obligations with `merge_use.sh`; a missing file is refused by the merge (NAME.merr). The names bit 1 `fib_bound` and bit 2
`fib_nonneg` also make the generator write the lemma instances at the recurrence of a sum F(L) + F(L + 1) (rule R11, with the
bounds of the argument as obligations). The claims are the generator's table; the kernel checks each instance against the
library's claim (the goal of R11 is the renamed goal of its body). Tests: `ok_fib_use`, `bad_fib_use_90`, `bad_use_missing`,
`bad_fib_nouse`, `mutants/fib_use_arg`.
