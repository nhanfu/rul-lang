# S: the spec language

- `LANGUAGE.md`: the language (v2 draft).
- `parse.py`: reference reader, `python3 parse.py [-v] FILE.sp` prints the tree.
- `examples/`: programs in S; `GAPS.md` lists what they could not say. `library.fill` and `shop.fill` are
  the code for their `ai` holes; `shop.seed` and `libs/auth.sp` are the data and the users of the trial
  server (`rux/s/README.md`, "The trial server").
- The pre-compiler is `rux/s/`; it does not cover all of the language yet.
