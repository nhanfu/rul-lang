import json
import os
import signal
import sys
import tempfile
import threading
import time
import traceback
from pathlib import Path
from urllib.parse import unquote, urlsplit

sys.dont_write_bytecode = True
from checks import Check, Stopped
import index as names
import complete

COMMAND = "sh rux/bootstrap.sh"
SOURCES = {"rux": "rux/rux.rux", "oblig": "rux/proof/oblig.rux"}
NOT_FOUND, BAD_REQUEST, NOT_READY, INTERNAL = -32601, -32600, -32002, -32603


class Server:
    def __init__(self, reader, writer):
        self.reader, self.writer = reader, writer
        self.home = Path(os.environ.get("RUX_HOME") or Path(__file__).resolve().parents[3]).absolute()
        self.limit = float(os.environ.get("RUX_LSP_TIMEOUT") or 30)
        self.log_file = os.environ.get("RUX_LSP_LOG")
        self.libraries, self.told = [], set()
        self.write_lock, self.lock = threading.Lock(), threading.RLock()
        self.slots = threading.Semaphore(2)
        self.versions, self.running, self.threads, self.shown = {}, {}, set(), {}
        self.texts, self.indexes = {}, {}
        self.state = "new"

    def log(self, text):
        if self.log_file:
            with open(self.log_file, "a") as file:
                file.write(f"{time.strftime('%H:%M:%S')} {text}\n")

    def send(self, message):
        body = json.dumps({"jsonrpc": "2.0", **message}).encode()
        with self.write_lock:
            self.writer.write(b"Content-Length: %d\r\n\r\n%s" % (len(body), body))
            self.writer.flush()

    def receive(self):
        size = None
        while (line := self.reader.readline()) not in (b"\r\n", b"\n"):
            if not line:
                return None
            name, _, value = line.partition(b":")
            if name.strip().lower() == b"content-length":
                size = int(value)
        return json.loads(self.reader.read(size)) if size is not None else {}

    def tell(self, key, text, kind):
        with self.lock:
            if key in self.told:
                return
            self.told.add(key)
        self.send({"method": "window/showMessage", "params": {"type": kind, "message": text}})

    def path_of(self, uri):
        parts = urlsplit(uri)
        path = Path(os.path.normpath(unquote(parts.path)))
        return path if parts.scheme == "file" and path.suffix in (".rux", ".rul") else None

    def built(self):
        build = self.home / "rux/build"
        if not all((build / tool).exists() for tool in ("ruxc", "rux", "oblig", "asm", "rul")):
            self.tell("build", f"No Rux compiler in {build}. Build it with: {COMMAND}", 1)
            return False
        for tool, source in SOURCES.items():
            # rux.rux with its modules and parts in rux/rx (doc/design/module-state.md section 12)
            paths = [self.home / source] + sorted((self.home / source).parent.glob("rx/*.rux") if tool == "rux" else [])
            for path in paths:
                if path.exists() and path.stat().st_mtime > (build / tool).stat().st_mtime:
                    name = path.relative_to(self.home)
                    self.tell("old", f"The Rux compiler in {build} is older than {name}. Build it again with: {COMMAND}", 2)
                    break
        return True

    def save(self, path):
        if not self.built() or not path.is_file():
            return
        check = Check(self.home, path, self.libraries, self.limit, self.folder)
        with self.lock:
            old = self.running.get(path)
            self.running[path] = check
            thread = threading.Thread(target=self.work, args=(check, self.versions.get(path)))
            self.threads.add(thread)
        if old:
            old.stop()
        thread.start()

    def work(self, check, version):
        try:
            with self.slots:
                start = time.monotonic()
                result = check.results()
            self.log(f"{check.path}: {time.monotonic() - start:.2f} s, {sum(map(len, result.values()))} diagnostics")
            self.publish(check, version, result)
        except Stopped:
            self.log(f"{check.path}: stopped")
        except Exception as error:
            self.log(traceback.format_exc())
            if not check.stopped:
                self.send({"method": "window/logMessage", "params": {"type": 1, "message": f"rux_lsp: {check.path}: {error!r}"}})
        finally:
            with self.lock:
                if self.running.get(check.path) is check:
                    del self.running[check.path]
                self.threads.discard(threading.current_thread())

    def publish(self, check, version, result):
        with self.lock:
            if self.running.get(check.path) is not check:
                return
            old = {file for file, parts in self.shown.items() if check.path in parts}
            self.shown[check.path] = {}
            for file in sorted(old | set(result)):
                parts = self.shown.setdefault(file, {})
                parts.pop(check.path, None)
                if result.get(file):
                    parts[check.path] = result[file]
                unique = {json.dumps(d, sort_keys=True): d for part in parts.values() for d in part}
                params = {"uri": file.as_uri(), "diagnostics": list(unique.values())}
                if file == check.path and version is not None:
                    params["version"] = version
                self.send({"method": "textDocument/publishDiagnostics", "params": params})

    def notice(self, method, params):
        if method == "exit":
            return False
        if self.state != "ready" or not method.startswith("textDocument/"):
            return True
        document = params["textDocument"]
        path = self.path_of(document["uri"])
        if path and method in ("textDocument/didOpen", "textDocument/didChange"):
            self.versions[path] = document.get("version")
            text = document["text"] if method == "textDocument/didOpen" else params["contentChanges"][-1]["text"]
            self.texts[path] = text.encode("utf-8", "replace")
        elif path and method == "textDocument/didClose":
            self.versions.pop(path, None)
            self.texts.pop(path, None)
        elif path and method == "textDocument/didSave":
            self.save(path)
        return True

    def read(self, path):
        """the index of a file, of the open text when the editor has it; kept until the text changes"""
        data = self.texts.get(path)
        if data is None:
            data = path.read_bytes()
        kept = self.indexes.get(path)
        if kept is None or kept.data != data:
            kept = self.indexes[path] = names.Index(path, data)
        return kept

    def at(self, params):
        """(program, index, byte offset) of a request with a position in a .rux file, or None"""
        path = self.path_of(params["textDocument"]["uri"])
        if not path or path.suffix != ".rux":
            return None
        index = self.read(path)
        search = self.libraries + [self.home / "stdlib", self.home / "rux/rux", self.home]
        program = names.Program(self.read, search)
        position = params["position"]
        return program, index, index.offset(position["line"], position["character"])

    def find(self, params):
        at = self.at(params)
        return at and at[0].lookup(at[1], at[2])

    def answer(self, method, params):
        if method == "initialize" and self.state == "new":
            options = params.get("initializationOptions") or {}
            self.libraries = [Path(folder) for folder in options.get("libraries") or []]
            self.state = "ready"
            sync = {"openClose": True, "change": 1, "save": {"includeText": False}}
            capabilities = {"textDocumentSync": sync, "hoverProvider": True, "definitionProvider": True,
                            "completionProvider": {"triggerCharacters": [".", ":", "@"]}}
            return {"result": {"capabilities": capabilities, "serverInfo": {"name": "rux_lsp"}}}
        if self.state != "ready":
            code = NOT_READY if self.state == "new" else BAD_REQUEST
            return {"error": {"code": code, "message": f"the server is {self.state}"}}
        if method == "textDocument/hover":
            found = self.find(params)
            value = found and {"contents": {"kind": "markdown", "value": names.hover_text(found)}}
            return {"result": value}
        if method == "textDocument/definition":
            place = names.place(self.find(params))
            return {"result": place and {"uri": place[0].as_uri(), "range": place[1]}}
        if method == "textDocument/completion":
            at = self.at(params)
            return {"result": complete.complete(*at) if at else []}
        if method == "shutdown":
            self.state = "stopped"
            self.stop()
            return {"result": None}
        return {"error": {"code": NOT_FOUND, "message": f"unknown method {method}"}}

    def stop(self):
        with self.lock:
            checks, threads = list(self.running.values()), list(self.threads)
        for check in checks:
            check.stop()
        for thread in threads:
            thread.join()

    def handle(self, message):
        method, number = message.get("method"), message.get("id")
        params = message.get("params") or {}
        try:
            if number is None:
                return self.notice(method or "", params)
            if method:
                self.send({"id": number, **self.answer(method, params)})
        except Exception as error:
            self.log(traceback.format_exc())
            if number is not None:
                self.send({"id": number, "error": {"code": INTERNAL, "message": repr(error)}})
        return True

    def serve(self):
        with tempfile.TemporaryDirectory(prefix="rux-lsp-") as self.folder:
            try:
                while (message := self.receive()) is not None:
                    if not self.handle(message):
                        break
            finally:
                self.stop()
        return 0 if self.state == "stopped" else 1


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    output, sys.stdout = sys.stdout.buffer, sys.stderr
    sys.exit(Server(sys.stdin.buffer, output).serve())
