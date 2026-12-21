#!/bin/bash
# selfhost/check_http_kv_server.sh: the http_kv_server program (thread-per-worker HTTP/1.1 key-value
# server with SO_REUSEPORT, epoll and channels) built natively and compared with the original Rul
# program.
#
# The reference is the original perf/v0_8_exit/http_kv_server.rul (commit f2c0d9f) linked with the
# original stdlib modules (io.rul, http.rul, from the commits that ported them to Rux) and built with
# `rul build`. The subject is perf/v0_8_exit/http_kv_server.rux when it exists, linked with
# stdlib/{io,http}.rux (rux, then vfy and x64 to a native binary). Both binaries run the same scenarios
# with the same arguments: a server (argv: port, workers) is driven over TCP and the transcript of every
# response, stdout, stderr and exit code must be identical. The command-line error paths run without a
# server.
#
# Scenarios run with one worker only. The x64 runtime runs spawned workers as cooperative tasks on the
# main OS thread (selfhost/rt/sys.S, rt_task_spawn); the main worker blocks in epoll_wait, which never
# yields to a spawned worker, so with two or more workers the connections of the spawned workers hang
# in both the original and the port (a runtime limit, not a property of the program). For 2 and 4
# workers the check compares only the start-up: the READY line, stderr and that the process runs
# until it is killed.
#
# Usage: selfhost/check_http_kv_server.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
V=$R/perf/v0_8_exit
REF_SVC=f2c0d9f:perf/v0_8_exit/http_kv_server.rul
REF_IO=918d333^:stdlib/io.rul
REF_HTTP=f0cd737^:stdlib/http.rul
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

fail() { echo "FAIL: $1"; exit 1; }

# Reference: the original program and its original stdlib, linked and built natively.
mkdir -p ref && cd ref || exit 1
git -C "$R" show "$REF_SVC" > svc.rul || fail "git show $REF_SVC"
git -C "$R" show "$REF_IO" > io.rul || fail "git show $REF_IO"
git -C "$R" show "$REF_HTTP" > http.rul || fail "git show $REF_HTTP"
"$B/rul" link svc.rul io.rul http.rul -o ref.rl --entry http_kv::main > link.txt 2>&1 \
  || fail "rul link of the original: $(head -n 1 link.txt)"
"$B/rul" build ref.rl -o refbin > build.txt 2>&1 || fail "rul build of the original: $(head -n 1 build.txt)"
cd "$T" || exit 1

# Subject: the port (Rux) when it exists. Before the port the subject is the missing file.
[ -f "$V/http_kv_server.rux" ] || fail "perf/v0_8_exit/http_kv_server.rux is missing (the port is not written)"
mkdir -p sub && cd sub || exit 1
for m in io http; do
  "$B/rux" $m.rux < "$R/stdlib/$m.rux" > $m.rul 2> err.txt || fail "rux on stdlib/$m.rux: $(head -n 1 err.txt)"
done
"$B/rux" svc.rux < "$V/http_kv_server.rux" > svc.rul 2> err.txt || fail "rux on http_kv_server.rux: $(head -n 1 err.txt)"
"$B/rul" link svc.rul io.rul http.rul -o sub.rl --entry http_kv::main > link.txt 2>&1 \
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
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=3)
    except OSError as e:
        return b"<CONNECT " + type(e).__name__.encode() + b">"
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
    except OSError as e:
        return b"<RESET " + type(e).__name__.encode() + b">" + data
    finally:
        s.close()

def req(method, path, body=b"", extra=b"", version=b"HTTP/1.1"):
    head = method.encode() + b" " + path.encode() + b" " + version + b"\r\nHost: t\r\n" + extra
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

def port_text(b):
    # The READY line names the port the server bound, which differs between runs.
    return re.sub(rb"READY [0-9]+", b"READY <PORT>", b)

def server_run(binp, workers, scenario):
    d = tempfile.mkdtemp(dir=T)
    port = free_port()
    out = open(os.path.join(d, "out"), "wb"); err = open(os.path.join(d, "err"), "wb")
    proc = subprocess.Popen([binp, str(port), str(workers)], stdout=out, stderr=err, cwd=d)
    transcript = []
    if not wait_ready(port, proc):
        transcript.append(b"<NOT READY>")
    elif workers > 1:
        # Start-up only (see the header): the process must still run; it is stopped here.
        time.sleep(0.2)
        transcript.append(b"<RUNNING>" if proc.poll() is None else b"<EXITED>")
        proc.kill()
    else:
        for raw in scenario:
            transcript.append(exchange(port, raw))
        transcript.append(exchange(port, req("POST", "/shutdown")))
    try:
        code = proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill(); code = "<KILLED>"
    if workers > 1:
        code = "<killed or exited>"
    out.close(); err.close()
    stdout = port_text(open(os.path.join(d, "out"), "rb").read())
    stderr = open(os.path.join(d, "err"), "rb").read()
    return {"transcript": [port_text(t) for t in transcript], "stdout": stdout, "stderr": stderr, "exit": code}

def cli_run(binp, args):
    d = tempfile.mkdtemp(dir=T)
    try:
        p = subprocess.run([binp] + args, cwd=d, capture_output=True, timeout=3)
    except subprocess.TimeoutExpired as e:
        # A program that keeps serving (port 0 is a valid ephemeral bind) is compared as a timeout.
        return {"stdout": port_text(e.stdout or b""), "stderr": e.stderr or b"", "exit": "<RUNNING>"}
    return {"stdout": port_text(p.stdout), "stderr": p.stderr, "exit": p.returncode}

big = bytes(range(256)) * 256  # 65536 bytes
keys = ["k%d" % i for i in range(12)]
multi = []
for k in keys:
    multi.append(req("PUT", "/kv/" + k, k.encode() * 3))
for k in keys:
    multi.append(req("GET", "/kv/" + k))
multi.append(req("DELETE", "/kv/k3")); multi.append(req("GET", "/kv/k3"))

scenarios = {
  "health": [req("GET", "/health")],
  "health_close": [req("GET", "/health", extra=b"Connection: close\r\n")],
  "health_http10": [req("GET", "/health", version=b"HTTP/1.0")],
  "kv_roundtrip": [req("PUT", "/kv/a", b"hello"), req("GET", "/kv/a"),
                   req("PUT", "/kv/a", b"world"), req("GET", "/kv/a"),
                   req("DELETE", "/kv/a"), req("GET", "/kv/a"), req("DELETE", "/kv/a")],
  "empty_value": [req("PUT", "/kv/empty", b""), req("GET", "/kv/empty")],
  "binary_value": [req("PUT", "/kv/bin", bytes(range(256))), req("GET", "/kv/bin")],
  "errors": [req("PATCH", "/kv/a"), req("GET", "/nope"), req("GET", "/shutdown"), b"HELLO\r\n\r\n",
             req("GET", "/kv/" + "k" * 600), req("POST", "/health", b""), req("GET", "/kv/bad%20key")],
  "big_value": [req("PUT", "/kv/big", big), req("GET", "/kv/big")],
  "oversize_value": [req("PUT", "/kv/huge", big + b"z" * 4096)],
  "split_request": [[b"PUT /kv/s HTTP/1.1\r\nHost: t\r\nContent-Length: 5\r\n\r\nab", b"cde"], req("GET", "/kv/s")],
  "pipelined": [req("PUT", "/kv/p1", b"one") + req("GET", "/kv/p1") + req("DELETE", "/kv/p1") + req("GET", "/kv/p1")],
  "keep_alive_split_header": [[b"GET /health HTTP/1.1\r\nHost: ", b"t\r\n\r\n"]],
  "bad_content_length": [b"PUT /kv/x HTTP/1.1\r\nHost: t\r\nContent-Length: 1x\r\n\r\n"],
  "transfer_encoding": [b"PUT /kv/x HTTP/1.1\r\nHost: t\r\nTransfer-Encoding: chunked\r\n\r\n"],
  "sql_text_key": [req("PUT", "/kv/x%27%3B%20DROP%20TABLE%20ledger%3B--", b"v"), req("GET", "/kv/x%27%3B%20DROP%20TABLE%20ledger%3B--")],
  "multi_keys": [multi],
  "shutdown_only": [],
}
cli_cases = {
  "no_args": [], "one_arg": [str(free_port())], "port_zero": ["0", "1"],
  "port_too_big": ["65536", "1"], "port_not_number": ["abc", "1"],
  "workers_zero": [str(free_port()), "0"], "workers_nine": [str(free_port()), "9"],
  "workers_not_number": [str(free_port()), "x"],
}

ok = 0; bad = 0
for wk in (1, 2, 4):
    for name, sc in (scenarios.items() if wk == 1 else [("startup", [])]):
        got = {k: server_run(BINS[k], wk, sc) for k in ("ref", "sub")}
        if got["ref"] == got["sub"]:
            ok += 1
        else:
            bad += 1
            for k in ("transcript", "stdout", "stderr", "exit"):
                if got["ref"][k] != got["sub"][k]:
                    print("DIFF w=%d %s %s: ref=%r sub=%r" % (wk, name, k, str(got["ref"][k])[:300], str(got["sub"][k])[:300]))

for name, args in cli_cases.items():
    a = cli_run(BINS["ref"], args); b = cli_run(BINS["sub"], args)
    if a == b:
        ok += 1
    else:
        bad += 1
        print("DIFF cli %s: ref=%r sub=%r" % (name, a, b))

print("http_kv_server: %d same, %d different" % (ok, bad))
sys.exit(0 if bad == 0 else 1)
PY
