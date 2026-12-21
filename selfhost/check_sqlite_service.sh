#!/bin/bash
# selfhost/check_sqlite_service.sh: the sqlite_service program (HTTP/1.1 + SQLite3 + libcrypto SHA-256
# ledger server) built natively and compared with the original Rul program.
#
# The reference is the original perf/v0_9_exit/sqlite_service.rul (commit 360f169) linked with the
# original stdlib modules (io.rul, http.rul, sqlite.rul, from the commits that ported them to Rux) and
# built with `rul build` (the Rust AOT path). The subject is perf/v0_9_exit/sqlite_service.rux when it
# exists, linked with stdlib/{io,http,sqlite}.rux (rux, then vfy and x64 to a native binary). Both
# binaries run the same scenarios: a server with a fresh database (argv: db path, port) is driven over
# TCP (one connection per request, the request ended by a half-close, which the program reads to EOF),
# the server is stopped with POST /shutdown, and the transcript of every response, stdout, stderr and
# exit code must be identical. The command-line error paths run without a server.
#
# Usage: selfhost/check_sqlite_service.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
V=$R/perf/v0_9_exit
REF_SVC=360f169:perf/v0_9_exit/sqlite_service.rul
REF_IO=918d333^:stdlib/io.rul
REF_HTTP=f0cd737^:stdlib/http.rul
REF_SQL=2752496^:stdlib/sqlite.rul
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

fail() { echo "FAIL: $1"; exit 1; }

# Reference: the original program and its original stdlib, linked and built natively.
mkdir -p ref && cd ref || exit 1
git -C "$R" show "$REF_SVC" > svc.rul || fail "git show $REF_SVC"
git -C "$R" show "$REF_IO" > io.rul || fail "git show $REF_IO"
git -C "$R" show "$REF_HTTP" > http.rul || fail "git show $REF_HTTP"
git -C "$R" show "$REF_SQL" > sqlite.rul || fail "git show $REF_SQL"
"$B/rul" link svc.rul io.rul http.rul sqlite.rul -o ref.rl --entry sqlite_svc::main > link.txt 2>&1 \
  || fail "rul link of the original: $(head -n 1 link.txt)"
"$B/rul" build ref.rl -o refbin > build.txt 2>&1 || fail "rul build of the original: $(head -n 1 build.txt)"
cd "$T" || exit 1

# Subject: the port (Rux) when it exists. Before the port the subject is the missing file.
[ -f "$V/sqlite_service.rux" ] || fail "perf/v0_9_exit/sqlite_service.rux is missing (the port is not written)"
mkdir -p sub && cd sub || exit 1
for m in io http sqlite; do
  "$B/rux" $m.rux < "$R/stdlib/$m.rux" > $m.rul 2> err.txt || fail "rux on stdlib/$m.rux: $(head -n 1 err.txt)"
done
"$B/rux" svc.rux < "$V/sqlite_service.rux" > svc.rul 2> err.txt || fail "rux on sqlite_service.rux: $(head -n 1 err.txt)"
"$B/rul" link svc.rul io.rul http.rul sqlite.rul -o sub.rl --entry sqlite_svc::main > link.txt 2>&1 \
  || fail "rul link of the port: $(head -n 1 link.txt)"
"$B/vfy" < sub.rl > sub.vrl 2> err.txt || fail "vfy: $(head -n 1 err.txt)"
"$B/x64" < sub.vrl > subbin 2> err.txt || fail "x64: $(head -n 1 err.txt)"
chmod +x subbin
cd "$T" || exit 1

export T REFBIN="$T/ref/refbin" SUBBIN="$T/sub/subbin"
python3 -I - <<'PY' || exit 1
import os, re, socket, subprocess, sys, time, tempfile

T = os.environ["T"]
BINS = {"ref": os.environ["REFBIN"], "sub": os.environ["SUBBIN"]}

def free_port():
    s = socket.socket(); s.bind(("127.0.0.1", 0)); p = s.getsockname()[1]; s.close(); return p

def exchange(port, raw, half_close=True):
    """One connection: send raw, half-close, read to EOF. Returns the bytes or a timeout marker."""
    s = socket.create_connection(("127.0.0.1", port), timeout=3)
    try:
        if isinstance(raw, list):
            for part in raw:
                s.sendall(part); time.sleep(0.05)
        else:
            s.sendall(raw)
        if half_close:
            s.shutdown(socket.SHUT_WR)
        data = b""
        while True:
            c = s.recv(65536)
            if not c:
                break
            data += c
        return data
    except socket.timeout:
        return b"<TIMEOUT>" + data
    finally:
        s.close()

def req(method, path, body=b"", extra=b""):
    head = method.encode() + b" " + path.encode() + b" HTTP/1.1\r\nHost: t\r\n" + extra
    if body or method in ("PUT", "POST"):
        head += b"Content-Length: " + str(len(body)).encode() + b"\r\n"
    return head + b"\r\n" + body

def wait_ready(port, proc):
    end = time.time() + 5
    while time.time() < end:
        if proc.poll() is not None:
            return False
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.2).close()
            return True
        except OSError:
            time.sleep(0.05)
    return False

def server_run(name, binp, scenario):
    d = tempfile.mkdtemp(dir=T)
    db = os.path.join(d, "ledger.db")
    port = free_port()
    out = open(os.path.join(d, "out"), "wb"); err = open(os.path.join(d, "err"), "wb")
    proc = subprocess.Popen([binp, db, str(port)], stdout=out, stderr=err, cwd=d)
    transcript = []
    if not wait_ready(port, proc):
        transcript.append(b"<NOT READY>")
    else:
        for raw in scenario:
            transcript.append(exchange(port, raw))
        transcript.append(exchange(port, req("POST", "/shutdown")))
    try:
        code = proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill(); code = "<KILLED>"
    out.close(); err.close()
    # The only run-specific text is the port in the READY line.
    stdout = port_text(open(os.path.join(d, "out"), "rb").read())
    stderr = open(os.path.join(d, "err"), "rb").read()
    return {"transcript": transcript, "stdout": stdout, "stderr": stderr, "exit": code}

def port_text(b):
    # The READY line names the port the server bound, which differs between runs.
    return re.sub(rb"READY [0-9]+", b"READY <PORT>", b)

def cli_run(binp, args):
    d = tempfile.mkdtemp(dir=T)
    try:
        p = subprocess.run([binp] + args, cwd=d, capture_output=True, timeout=3)
    except subprocess.TimeoutExpired as e:
        # A program that keeps serving (port 0 is a valid ephemeral bind) is compared as a timeout.
        return {"stdout": port_text(e.stdout or b""), "stderr": e.stderr or b"", "exit": "<RUNNING>"}
    return {"stdout": port_text(p.stdout), "stderr": p.stderr, "exit": p.returncode}

big = bytes(range(256)) * 256  # 65536 bytes
scenarios = {
  "health": [req("GET", "/health")],
  "kv_roundtrip": [req("PUT", "/kv/a", b"hello"), req("GET", "/kv/a"),
                   req("PUT", "/kv/a", b"world"), req("GET", "/kv/a"),
                   req("DELETE", "/kv/a"), req("GET", "/kv/a"), req("DELETE", "/kv/a")],
  "empty_value": [req("PUT", "/kv/empty", b""), req("GET", "/kv/empty")],
  "binary_value": [req("PUT", "/kv/bin", bytes(range(256))), req("GET", "/kv/bin")],
  "stats": [req("GET", "/stats"), req("PUT", "/kv/k1", b"x" * 10), req("PUT", "/kv/k2", b"y" * 300), req("GET", "/stats")],
  "errors": [req("PATCH", "/kv/a"), req("GET", "/nope"), b"HELLO\r\n\r\n",
             req("GET", "/kv/" + "k" * 600), req("POST", "/health", b"")],
  "big_value": [req("PUT", "/kv/big", big), req("GET", "/kv/big")],
  "oversize_value": [req("PUT", "/kv/huge", big + b"z" * 4096)],
  "split_request": [[b"PUT /kv/s HTTP/1.1\r\nHost: t\r\nContent-Length: 5\r\n\r\nab", b"cde"], req("GET", "/kv/s")],
  "sql_text_key": [req("PUT", "/kv/x%27%3B%20DROP%20TABLE%20ledger%3B--", b"v"), req("GET", "/kv/x%27%3B%20DROP%20TABLE%20ledger%3B--")],
}
ok = 0; bad = 0
for name, sc in scenarios.items():
    got = {k: server_run(k, BINS[k], sc) for k in ("ref", "sub")}
    if got["ref"] == got["sub"]:
        ok += 1
    else:
        bad += 1
        for k in ("transcript", "stdout", "stderr", "exit"):
            if got["ref"][k] != got["sub"][k]:
                print("DIFF %s %s: ref=%r sub=%r" % (name, k, str(got["ref"][k])[:300], str(got["sub"][k])[:300]))

cli_cases = {
  "no_args": [], "one_arg": [os.path.join(T, "x.db")], "port_zero": [os.path.join(T, "x.db"), "0"],
  "port_too_big": [os.path.join(T, "x.db"), "65536"], "port_not_number": [os.path.join(T, "x.db"), "abc"],
  "bad_dir": ["/nonexistent-dir-xyz/x.db", str(free_port())],
}
for name, args in cli_cases.items():
    a = cli_run(BINS["ref"], args); b = cli_run(BINS["sub"], args)
    if a == b:
        ok += 1
    else:
        bad += 1
        print("DIFF cli %s: ref=%r sub=%r" % (name, a, b))

print("sqlite_service: %d same, %d different" % (ok, bad))
sys.exit(0 if bad == 0 else 1)
PY
