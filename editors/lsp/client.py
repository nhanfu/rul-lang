import json
import os
import queue
import subprocess
import sys
import threading
import time
from pathlib import Path

SERVER = Path(__file__).with_name("rux_lsp.py")


class Client:
    def __init__(self, env=None, options=None, server=SERVER):
        self.process = subprocess.Popen(
            [sys.executable, server], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env={**os.environ, **(env or {})})
        self.inbox, self.seen, self.next_id, self.versions = queue.Queue(), [], 1, {}
        threading.Thread(target=self._read, daemon=True).start()
        self.capabilities = self.request("initialize", {
            "processId": os.getpid(), "rootUri": None, "capabilities": {}, "initializationOptions": options or {},
        })["result"]["capabilities"]
        self.notify("initialized", {})

    def _read(self):
        stream = self.process.stdout
        while True:
            size = 0
            while (line := stream.readline()) not in (b"\r\n", b""):
                name, value = line.split(b":", 1)
                if name.lower() == b"content-length":
                    size = int(value)
            if not line:
                self.inbox.put(None)
                return
            self.inbox.put(json.loads(stream.read(size)))

    def send(self, message):
        body = json.dumps({"jsonrpc": "2.0", **message}).encode()
        self.process.stdin.write(b"Content-Length: %d\r\n\r\n%s" % (len(body), body))
        self.process.stdin.flush()

    def notify(self, method, params):
        self.send({"method": method, "params": params})

    def request(self, method, params, timeout=20):
        number, self.next_id = self.next_id, self.next_id + 1
        self.send({"id": number, "method": method, "params": params})
        return self.wait(lambda m: m.get("id") == number and "method" not in m, timeout)

    def wait(self, wanted, timeout=60):
        limit = time.monotonic() + timeout
        for i, message in enumerate(self.seen):
            if wanted(message):
                return self.seen.pop(i)
        while True:
            try:
                message = self.inbox.get(timeout=max(0, limit - time.monotonic()))
            except queue.Empty:
                raise TimeoutError("no such message from the server; seen: " + json.dumps(self.seen)[:400]) from None
            if message is None:
                raise EOFError("the server ended")
            if wanted(message):
                return message
            self.seen.append(message)

    def open(self, path):
        path = Path(path)
        self.versions[path] = 1
        self.notify("textDocument/didOpen", {"textDocument": {
            "uri": path.as_uri(), "languageId": path.suffix[1:], "version": 1,
            "text": path.read_bytes().decode("utf-8", "replace")}})

    def change(self, path, text):
        path = Path(path)
        self.versions[path] += 1
        path.write_text(text)
        self.notify("textDocument/didChange", {
            "textDocument": {"uri": path.as_uri(), "version": self.versions[path]}, "contentChanges": [{"text": text}]})

    def save(self, path):
        self.notify("textDocument/didSave", {"textDocument": {"uri": Path(path).as_uri()}})

    def diagnostics(self, path, timeout=60):
        uri = Path(path).as_uri()
        message = self.wait(lambda m: m.get("method") == "textDocument/publishDiagnostics" and m["params"]["uri"] == uri, timeout)
        return message["params"]["diagnostics"]

    def check(self, path, timeout=60):
        self.open(path)
        self.save(path)
        return self.diagnostics(path, timeout)

    def close(self):
        if self.process.poll() is None:
            self.request("shutdown", None)
            self.notify("exit", None)
        self.process.stdin.close()
        return self.process.wait(20)
