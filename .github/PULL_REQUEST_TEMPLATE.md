## Summary

<!-- Briefly describe the problem solved or mechanism introduced by this PR. -->

Closes #<!-- Issue number (or link to the approved GitHub Discussion) -->

## Changes

- 

## Verification & Quality Gates

- [ ] `sh selfhost/bootstrap.sh` passes (stage 2 == stage 3)
- [ ] `selfhost/golden/cap`: `cap.py check` and `cli.py check` report 0 different
- [ ] The other checks in `selfhost/TESTS.md` report 0 different
- [ ] Verifier invariants (`O(N)` single-pass bounds, SSA dominance, and affine token discipline) are preserved
