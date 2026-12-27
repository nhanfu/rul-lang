import json
import os
import re
import signal
import subprocess
import tempfile
import threading
import time
from pathlib import Path

from messages import ERROR, INFORMATION, WARNING, Report, parse
from source import Source
import tokens

WORDS = tokens.WORDS
TOOLS = ("", "hdr", "opt", "tier0", "tier2", "proof", "tools/decompile", "tools/link")
OPEN = {b"(": 1, b"[": 1, b"{": 1, b")": -1, b"]": -1, b"}": -1}


class Stopped(Exception):
    pass


class TimeOver(Exception):
    pass


def _group(name):
    return {w.encode() for w in WORDS["rux"][name]}


def package_root(path):
    """The folder of rux.toml for the file of a package (NAME.rux beside a package.toml of that name), else None.

    A package finds its modules from the folder of the program's rux.toml, as rulc does (review C2 of 9e8c2df8).
    Without rux.toml above it, the folder above the package's folder stands in for it."""
    path = Path(path).resolve()
    folder, manifest = path.parent, path.parent / "package.toml"
    if not manifest.is_file():
        return None
    name = re.search(r'(?m)^name *= *"([^"\\]*)" *$', manifest.read_text("utf-8", "replace"))
    if not name or name.group(1) != path.stem:
        return None
    for above in folder.parents:
        if (above / "rux.toml").is_file():
            return above
    return folder.parent


def part_owner(path):
    """The program that names this file as a part (`part DIR.FILE`, doc/design/module-state.md), else None.

    A part is DIR/FILE.rux beside its program, so the program is a .rux file in the folder above DIR."""
    path = Path(path).resolve()
    line = re.compile(rb"(?m)^part +%s\.%s *$" % (re.escape(path.parent.name.encode()), re.escape(path.stem.encode())))
    for program in sorted(path.parent.parent.glob("*.rux")):
        try:
            if line.search(program.read_bytes()):
                return program
        except OSError:
            pass
    return None


def kind_of(source):
    if source.path.suffix == ".rul":
        return "rul"
    fn, entry = _group("fn_item"), _group("entry_item")
    link = _group("cap_item") | _group("item_modifier") | _group("extern_item") | _group("chan_item") | _group("data_item")
    items = link | fn | _group("item") | _group("use_item") | _group("type_item") | _group("region_item")
    depth, linked, before = 0, False, b""
    for token, after in zip(source.tokens, source.tokens[1:]):
        text = source.data[token.start:token.end]
        if token.kind == tokens.IDENT and depth == 0:
            if text in entry and source.data[after.start:after.end] in fn:
                return "program"
            if text in link and before not in items and after.kind in (tokens.IDENT, tokens.STRING, tokens.INT):
                linked = True
        depth += OPEN.get(text, 0)
        before = text
    if package_root(source.path) is not None:
        return "package"
    return "link" if linked else "module"


class Check:
    def __init__(self, home, path, libraries, limit, folder):
        self.home, self.path, self.libraries, self.limit, self.folder = home, Path(path), libraries, limit, folder
        self.build = home / "rux/build"
        self.lock, self.process, self.stopped, self.deadline = threading.Lock(), None, False, 0
        self.work = None

    def stop(self):
        with self.lock:
            self.stopped = True
            self._kill()

    def _kill(self):
        if self.process:
            try:
                os.killpg(self.process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass

    def run(self, command, source=None, output=None):
        env = {**os.environ, "TMPDIR": self.work, "RUX_OBLIG_CACHE": ""}
        log = open(Path(self.work) / "messages", "w+b")
        with log, open(source or os.devnull, "rb") as stdin, open(output or os.devnull, "wb") as stdout:
            with self.lock:
                if self.stopped:
                    raise Stopped
                process = self.process = subprocess.Popen(
                    [str(c) for c in command], stdin=stdin, stdout=stdout, stderr=log, env=env,
                    cwd=self.path.parent, start_new_session=True)
            try:
                code = process.wait(max(0, self.deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                raise TimeOver from None
            finally:
                with self.lock:
                    self._kill()
                    self.process = None
                process.wait()
            if self.stopped:
                raise Stopped
            log.seek(0)
            return code, log.read().decode("utf-8", "replace")

    def results(self):
        owner = part_owner(self.path)
        if owner is None:
            return self._results()
        part, self.path = self.path, owner
        try:
            result = self._results()
        finally:
            self.path = part
        result.setdefault(part, [])
        return result

    def _results(self):
        source = Source(self.path)
        self.deadline = time.monotonic() + self.limit
        with tempfile.TemporaryDirectory(dir=self.folder) as self.work:
            main = str(self.path)
            try:
                kind = kind_of(source)
                if kind == "rul":
                    found = self.rul(source)
                else:
                    main, code, text = getattr(self, kind)()
                    found = parse(text, main)
                    if code and not any(r.severity == ERROR for r in found):
                        found.append(Report(main, 1, 0, f"the check ended with code {code} and without an error message", ERROR))
                    if kind == "link" and not code:
                        found.append(Report(main, 1, 0, "a link module: names and types are checked, no proof was tried", INFORMATION))
                files = self.files(main, {r.file for r in found}) if found else {}
            except TimeOver:
                text = f"the check did not finish in {self.limit:g} s and was stopped; the errors of this file are unknown"
                found, files = [Report(main, 1, 0, text, WARNING)], {main: self.path}
        return self.publishable(found, files, source)

    def libs(self, *first):
        folders = [*first, *self.libraries, self.home / "stdlib", self.home / "rux/rux", self.home]
        return [f"--lib={folder}" for folder in folders]

    def program(self):
        flags = [f"--lib={folder}" for folder in self.libraries]
        tools = [self.home / "rux" / name for name in TOOLS]
        if self.path.parent in tools:
            flags = ["--no-kernel", f"--lib={self.home / 'rux'}", *flags]
        code, text = self.run([self.build / "rulc", *flags, self.path, Path(self.work) / "program"])
        return str(self.path), code, text

    def module(self):
        name, first = f"{self.path.parent.name}/{self.path.name}", self.path.parent.parent
        command = [self.build / "rux", name, "--module", *self.libs(first)]
        code, text = self.run(command, self.path)
        facts = Path(self.work) / "facts"
        if not code:
            code, text = self.run([*command, "--oblig"], self.path, facts)
        if not code:
            code, more = self.run([self.build / "oblig"], facts)
            text += more
        return name, code, text

    def package(self):
        root = package_root(self.path)
        command = [self.build / "rux", self.path, "--package", *self.libs(root)]
        code, text = self.run(command, self.path)
        facts = Path(self.work) / "facts"
        if not code:
            code, text = self.run([*command, "--oblig"], self.path, facts)
        if not code:
            code, more = self.run([self.build / "oblig"], facts)
            text += more
        return str(self.path), code, text

    def link(self):
        code, text = self.run([self.build / "rux", self.path, *self.libs(self.path.parent)], self.path)
        return str(self.path), code, text

    def rul(self, source):
        main, answer = str(self.path), Path(self.work) / "answer"
        words = {w.encode() for w in WORDS["rul"]["link_line"]}
        module = any(row.split()[:1] and row.split()[0] in words for row in source.data.splitlines())
        flags = ["--module"] if module else []
        code, text = self.run([self.build / "rul", "check", *flags, "--json", self.path], None, answer)
        text = answer.read_text("utf-8", "replace") + text
        if not code:
            return []
        try:
            error = json.loads(text.splitlines()[0])
        except (ValueError, IndexError):
            return [Report(main, 1, 0, text.strip() or f"rul check ended with code {code}", ERROR)]
        detail = error.get("diagnostic") or {}
        line = detail.get("line")
        if line is None and detail.get("node_idx") is not None:
            table = Path(self.work) / "lines"
            self.run([self.build / "asm", "--lines"], self.path, table)
            rows = table.read_text().split()
            line = int(rows[detail["node_idx"]]) if detail["node_idx"] < len(rows) else None
        message = error["error"]
        if detail.get("repair_hint"):
            message += f"\nhelp: {detail['repair_hint']}"
        return [Report(main, line or 1, 0, message, ERROR)]

    def files(self, main, names):
        known = {main: self.path}
        if names - set(known):
            table = Path(self.work) / "units"
            name = main if main != str(self.path) else self.path
            first = self.path.parent if main == str(self.path) else self.path.parent.parent
            flags = [] if main == str(self.path) else ["--module"]
            root = package_root(self.path)
            if root is not None and main == str(self.path):
                first, flags = root, ["--package"]
            self.run([self.build / "rux", name, *flags, "--units", *self.libs(first)], self.path, table)
            for row in table.read_text("utf-8", "replace").splitlines():
                unit, _, file = row.partition(" ")
                known.setdefault(unit, self.path.parent / file)
            for unit in names - set(known):
                for folder in (first, *self.libraries, self.home / "stdlib", self.home / "rux/rux", self.home):
                    if (Path(folder) / unit).is_file():
                        known[unit] = Path(folder) / unit
                        break
        return known

    def publishable(self, found, files, source):
        sources, result = {self.path: source}, {self.path: []}
        for report in found:
            path = Path(os.path.normpath(files.get(report.file, self.path)))
            text = report.text
            if report.file not in files:
                text, report = f"{report.file}:{report.line}:{report.column}: {text}", report._replace(line=1, column=0)
            if path not in sources:
                sources[path] = Source(path)
            where = sources[path]
            area = where.token_range(report.line, report.column) if report.column else where.line_range(report.line)
            name = "rul" if self.path.suffix == ".rul" else "rulc"
            item = {"range": area, "severity": report.severity, "source": name, "message": text}
            if item not in result.setdefault(path, []):
                result[path].append(item)
        return result
