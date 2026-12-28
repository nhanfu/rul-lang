# errors: errors are values

Nothing throws and nothing is caught. An error from outside (a missing file, a short read) is a value that the program
must handle: a `SysResult` is matched exactly once, and its `Err` arm exits or returns the error.

A trap (bounds, division by zero, a loop past its bound) is a bug that the compiler refuses before the program runs.

```rux
cap STDIO|FS_READ

region path: u8 slot 0 len 8

entry fn main() -> i64 {
  path[0] = u8(47)
  path[1] = u8(0)
  let r = res_open_at(AT_FDCWD, path, 0, 1, O_RDONLY, 0)
  switch r {
    SysResult.Ok(fd) => {
      sys_close(fd)
    }
    SysResult.Err(e) => {
      sys_exit(3)
    }
  }
  sys_exit(0)
}
```
