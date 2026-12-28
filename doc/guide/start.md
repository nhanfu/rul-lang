# start: a Rux program

A program declares its capabilities, its memory (regions) and `entry fn main`. Build with `rulc prog.rux out`
(proved and verified), or check with `rul check prog.rux` (`--json` for a tool).

```rux
cap STDIO

region msg: u8 slot 0 len 8

entry fn main() -> i64 {
  msg[0] = u8(72)
  msg[1] = u8(105)
  msg[2] = u8(10)
  sys_write(1, msg, 0, 3)
  sys_exit(0)
}
```

`sys_exit(n)` sets the exit status, 0 to 63 (a larger value gives 63). Without it the value that `main` returns is written to stdout as 8 bytes.

Other cards: `rul guide values regions control errors proofs modules packages test`.
