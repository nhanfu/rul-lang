# Goldens are frozen

The expected outputs in this directory were produced once by the Rust oracle (`target/release/rul`, the
Rust toolchain that is no longer installed). The regeneration scripts that called it have been removed; they
are in git history before this commit.

- `check.sh` and the `check_*.sh` gates only compare against these files. They do not run Rust.
- To change an expected output, edit the golden file in the same commit as the change that justifies it, and
  review the diff. Do not regenerate from the Rux or Rul tools in this tree, because that would only
  compare the tools with themselves.
