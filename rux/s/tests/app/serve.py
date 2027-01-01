#!/usr/bin/env python3
"""Build APP.sp with tools/app.py, run the server, send the requests of a .req file and print the
replies. A .req line is: VERB PATH [USER] [xN]  (xN sends it N times and prints the first reply of
each status).
    python3 serve.py APP.sp REQUESTS.req
"""
import os
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "..", "tools", "app.py")


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def send(port, verb, path, user):
    headers = {"X-User": user} if user else {}
    data = b"{}" if verb == "POST" else None
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=data, method=verb, headers=headers)
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(req, timeout=5) as r:
            return r.status, r.read().decode().strip()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode().strip()


def main():
    app, requests = sys.argv[1], sys.argv[2]
    port = free_port()
    with tempfile.TemporaryDirectory() as tmp:
        binary = os.path.join(tmp, "server")
        r = subprocess.run([sys.executable, TOOL, app, "--port", str(port), "--build", binary],
                           capture_output=True, text=True)
        if r.returncode != 0:
            print("build failed: " + r.stderr)
            return 1
        server = subprocess.Popen([binary], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            for _ in range(100):
                try:
                    socket.create_connection(("127.0.0.1", port), 0.2).close()
                    break
                except OSError:
                    time.sleep(0.05)
            for line in open(requests):
                words = line.split()
                if not words or words[0].startswith("#"):
                    continue
                times = 1
                if words[-1].startswith("x") and words[-1][1:].isdigit():
                    times = int(words.pop()[1:])
                user = words[2] if len(words) > 2 else None
                seen = set()
                for i in range(times):
                    status, body = send(port, words[0], words[1], user)
                    if status not in seen:
                        seen.add(status)
                        note = f" (request {i + 1} of {times})" if times > 1 else ""
                        print(f"{words[0]} {words[1]} {user or '-'}: {status} {body}{note}")
        finally:
            server.kill()
            server.wait()
    return 0


if __name__ == "__main__":
    sys.exit(main())
