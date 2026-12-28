#!/usr/bin/env python3
"""Run one command once and print its wall time, peak memory and exit code.

Usage: python3 -I tools/perf/measure.py STDIN STDOUT STDERR CMD [ARG...]

  STDIN   file read as the command's standard input, or `-` for /dev/null
  STDOUT  file that receives standard output (created or truncated), or `-` for /dev/null
  STDERR  file that receives standard error, or `-` for /dev/null
  CMD     the program to run; ARG... are its arguments (CMD is argv[0] too)

Prints one line, tab separated: `wall_seconds<TAB>peak_rss_kib<TAB>exit_code`.
Wall time runs from just before fork() to wait4() returning. Peak RSS is the child's own
ru_maxrss (kiB on Linux), so it is not mixed up with the memory of this script. A child killed
by a signal gets a negative exit code (-signal), as subprocess reports it.
"""
import os
import sys
import time


def main():
    if len(sys.argv) < 5:
        sys.exit("usage: measure.py STDIN STDOUT STDERR CMD [ARG...]")
    stdin_p, stdout_p, stderr_p = sys.argv[1:4]
    argv = sys.argv[4:]
    files = []
    fd_in = fd_out = fd_err = None
    if stdin_p == "-":
        fd_in = os.open(os.devnull, os.O_RDONLY)
    else:
        fd_in = os.open(stdin_p, os.O_RDONLY)
    for path in (stdout_p, stderr_p):
        if path == "-":
            files.append(os.open(os.devnull, os.O_WRONLY))
        else:
            files.append(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644))
    fd_out, fd_err = files

    t0 = time.perf_counter()
    pid = os.fork()
    if pid == 0:  # child: wire the three descriptors, then become the command
        try:
            os.dup2(fd_in, 0)
            os.dup2(fd_out, 1)
            os.dup2(fd_err, 2)
            os.execv(argv[0], argv)
        except OSError as e:
            os.write(2, f"measure.py: cannot run {argv[0]}: {e}\n".encode())
            os._exit(127)
    _, status, usage = os.wait4(pid, 0)
    wall = time.perf_counter() - t0
    for fd in (fd_in, fd_out, fd_err):
        os.close(fd)
    if os.WIFSIGNALED(status):
        code = -os.WTERMSIG(status)
    else:
        code = os.WEXITSTATUS(status)
    print(f"{wall:.6f}\t{usage.ru_maxrss}\t{code}")


if __name__ == "__main__":
    main()
