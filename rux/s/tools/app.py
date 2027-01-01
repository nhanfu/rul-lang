#!/usr/bin/env python3
"""The app layer of S (role, allow, every, endpoint) as a trial HTTP server.

    python3 rux/s/tools/app.py APP.sp [--port N] [--build OUT]

APP.fill and APP.seed beside APP.sp are read when they exist. The app lines are turned into plain S:
a main that keeps the seed data in memory and serves the endpoints through the built-in module
`server` (tools/server.rux.in), so the names, the types and the proof cover the routing too. Without
--build that S program is written to stdout; with it, it is compiled to the binary OUT.

It is a trial: the caller is whoever the X-User header names, data lives until the process ends, one
request runs at a time, and it listens on 127.0.0.1 only. See rux/s/README.md, "The trial server".
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
RUXC = ROOT / "rux" / "build" / "ruxc"

EXTERNS = [("listen", "port: int"), ("next", ""), ("route", "pattern: text"), ("arg", ""),
           ("user", "name: text"), ("limit", "max: int, key: int"), ("send", "status: int, body: text")]


class Refused(Exception):
    pass


def refuse(path, n, why):
    raise Refused(f"{path.name} line {n}: {why}")


def read_app(path):
    """The core lines of the file, and its app lines: libs, roles, allows, every, endpoints."""
    app = {"roles": [], "allow": {}, "login": False, "limit": None, "endpoints": [], "libs": []}
    core, every = [], None
    for n, line in enumerate(path.read_text().splitlines(), 1):
        bare = line.split("#")[0].rstrip() if '"' not in line else line.rstrip()
        if every is not None:
            if bare.startswith((" ", "\t")):
                every_line(path, n, every, bare.strip(), app)
                core.append("")
                continue
            if bare:
                every = None
        word = bare.split(" ")[0] if bare and not bare.startswith((" ", "\t")) else ""
        if m := re.fullmatch(r'use (\w+) from "([^"]+)"', bare):
            app["libs"].append(m.group(2))
        elif m := re.fullmatch(r"role (\w+)", bare):
            app["roles"].append(m.group(1))
        elif m := re.fullmatch(r"allow (\w+) to (\w+)(?: if (.+))?", bare):
            if m.group(1) not in app["roles"]:
                refuse(path, n, f"unknown role: {m.group(1)}")
            app["allow"].setdefault(m.group(2), []).append((m.group(1), m.group(3)))
        elif word == "every":
            if not re.fullmatch(r"every endpoint|every action changing \w+", bare):
                refuse(path, n, "only `every endpoint` and `every action changing X` are served")
            every = bare
        elif word == "endpoint":
            m = re.fullmatch(r"endpoint (GET|POST|PUT|DELETE) (/\S*) runs (\w+)\((.*)\)", bare)
            if not m:
                refuse(path, n, "an endpoint is: endpoint VERB /path runs action(args)")
            app["endpoints"].append((n, m.group(1), m.group(2), m.group(3),
                                     [a.strip() for a in m.group(4).split(",") if a.strip()]))
        elif word in ("allow", "role", "rewrite", "use") and not re.fullmatch(r"use \w+", bare):
            refuse(path, n, f"`{word}` line is not served: {bare}")
        else:
            core.append(line)
            continue
        core.append("")
    return core, app


def every_line(path, n, every, text, app):
    if not text:
        return
    if every == "every endpoint" and text == "with auth.require_login()":
        app["login"] = True
    elif every == "every endpoint" and (m := re.fullmatch(r"with auth\.limit\((\d+), auth\.caller\(\)\)", text)):
        app["limit"] = int(m.group(1))
    elif every.startswith("every action") and text == "with db.transaction()":
        pass  # one request runs at a time and an action is all or nothing already
    else:
        refuse(path, n, f"not served under `{every}`: {text}")


def actions_of(core):
    """name -> (params [(name, type)], changes, error names), from the text of the actions."""
    out, name = {}, None
    for line in core:
        if line and not line.startswith((" ", "\t", "#")):
            name = None
            if m := re.match(r"action (\w+)\((.*?)\)", line):
                name = m.group(1)
                params = [tuple(x.strip() for x in p.split(":", 1)) for p in m.group(2).split(",") if p.strip()]
                out[name] = (params, [], [])
        elif name:
            if m := re.match(r"\s*changes (.+)", line):
                out[name][1].extend(c.strip() for c in m.group(1).split(","))
            for m in re.finditer(r"^\s*(?:reject (\w+)|(?:require|ensure) .* else (\w+))", line):
                err = m.group(1) or m.group(2)
                if err != "none" and err not in out[name][2]:
                    out[name][2].append(err)
            if re.match(r"\s*add ", line) and "Full" not in out[name][2]:
                out[name][2].append("Full")
    return out


def records_of(text):
    """record name -> {field: type}."""
    out, name = {}, None
    for line in text:
        if m := re.match(r"type (\w+) = record", line):
            name = m.group(1)
            out[name] = {}
        elif name and (m := re.match(r"\s+(\w+): (.+?)(?: check .*| max \d+.*)?$", line)):
            out[name][m.group(1)] = m.group(2).strip()
        elif line and not line.startswith((" ", "\t")):
            name = None
    return out


def holds_text(records, tp, seen=()):
    if tp.rstrip("?").split(" ")[-1] == "text":
        return True
    last = tp.split(" ")[-1]
    if last in records and last not in seen:
        return any(holds_text(records, t, seen + (last,)) for t in records[last].values())
    return False


def scalar_changes(records, params, changes):
    """The changed places that can be printed: int, money, bool and variant fields, no list on the way."""
    out = []
    types = dict(params)
    for c in changes:
        parts = c.split(".")
        tp = types.get(parts[0])
        for field in parts[1:]:
            tp = records.get(tp, {}).get(field)
        if tp and not tp.startswith(("list ", "map ", "text")) and tp not in records:
            out.append(c)
    return out


def check_texts(path, records, actions):
    """server.next releases the texts of the last request, so no action may keep a new one."""
    for name, (params, changes, _) in actions.items():
        types = dict(params)
        for c in changes:
            parts = c.split(".")
            tp = types.get(parts[0])
            for field in parts[1:]:
                if tp and tp.startswith("list of "):
                    tp = tp[len("list of "):]
                tp = records.get(tp, {}).get(field)
            if tp and holds_text(records, tp):
                raise Refused(f"{path.name}: action {name} changes a text ({c}): the trial server cannot keep it")


def serve(path, port):
    core, app = read_app(path)
    libs = []
    for lib in app["libs"]:
        f = path.parent / (lib + ".sp")
        if f.exists():
            libs += f.read_text().splitlines()
    fill = path.with_suffix(".fill")
    seed_file = path.with_suffix(".seed")
    if not app["endpoints"]:
        raise Refused(f"{path.name} has no endpoint")
    if not seed_file.exists():
        raise Refused(f"{seed_file.name} is missing: the server needs its data (a main with let lines)")
    seed = [x for x in seed_file.read_text().splitlines() if x and not x.startswith("#")]
    if not seed or seed[0] != "main":
        raise Refused(f"{seed_file.name} must be a main with let lines")
    names = [m.group(1) for x in seed[1:] if (m := re.match(r"\s+let (\w+) =", x))]
    users = [x[len("user_"):] for x in names if x.startswith("user_")]
    records = records_of(core + libs)
    actions = actions_of(core)
    check_texts(path, records, actions)
    if len(users) > 60:
        raise Refused("at most 60 users")

    out = [x for x in core + [""] + libs if not re.match(r"use \w+$", x)]
    out = ["use io", ""] + out + [""]
    for name, params in EXTERNS:
        out += [f"extern function http_{name}({params}) -> int", f'    from rux "server.{name}"']
    out += ["", "main"] + seed[1:]
    out += [f"    let server_up = http_listen({port})",
            f'    io.print("serving on http://127.0.0.1:{port}")',
            "    while server_up == 1",
            "        let got = http_next()"]
    if users:
        out += ["        let who = 0"]
        for i, u in enumerate(users, 1):
            out += [f'        if http_user("{u}") == 1', f"            set who = {i}"]
        # the caller is a copy, written back after the request
        out += [f"        let caller = user_{users[0]}"]
        for i, u in enumerate(users[1:], 2):
            out += [f"        if who == {i}", f"            set caller = user_{u}"]
    out += ["        let done = 0"]
    for n, verb, route, action, args in app["endpoints"]:
        out += endpoint(path, n, verb, route, action, args, app, actions, records, names, users)
    out += ["        if done == 0", '            http_send(404, "no such endpoint")']
    for i, u in enumerate(users, 1):
        out += [f"        if who == {i}", f"            set user_{u} = caller"]
    text = "\n".join(out) + "\n"
    if fill.exists():
        text += "\n" + fill.read_text()
    return text


def endpoint(path, n, verb, route, action, args, app, actions, records, names, users):
    if action not in actions:
        refuse(path, n, f"an endpoint runs an action; there is no action {action}")
    params, changes, errors = actions[action]
    if len(args) != len(params):
        refuse(path, n, f"{action} takes {len(params)} arguments")
    keys = re.findall(r"\{(\w+)\}", route)
    if len(keys) > 1:
        refuse(path, n, "at most one {name} in a path")
    key = keys[0] if keys else None
    rows = []
    if key:
        rows = sorted(int(x[len(key) + 1:]) for x in names if re.fullmatch(key + r"_\d+", x))
        if not rows:
            refuse(path, n, f"the seed has no {key}_1 for {{{key}}}")
    # the row of the path is copied here and written back, so the action is called in one place
    # however many rows there are
    row = f"picked{n}"

    def place(expr):
        """expr with auth.caller() as the caller and the path name as the picked row."""
        if "auth.caller()" in expr and not users:
            refuse(path, n, "auth.caller() needs users in the seed (let user_NAME = ...)")
        expr = expr.replace("auth.caller()", "caller")
        if key:
            expr = re.sub(rf"(?<![\w.]){key}\b", row, expr)
        return expr

    def run(pad):
        actual = [place(a) for a in args]
        shown = []
        for c in scalar_changes(records, params, changes):
            head, _, rest = c.partition(".")
            i = [p for p, _ in params].index(head)
            shown.append(f"{c}={{{actual[i]}{'.' + rest if rest else ''}}}")
        body = [f"try {action}({', '.join(actual)})",
                f'    http_send(200, "{" ".join(["ok"] + shown)}")']
        for e in errors:
            body += [f"else {e}", f'    http_send(409, "{e}")']
        body += ["else", '    http_send(409, "rejected")']
        return [pad + x for x in body]

    def guarded(pad):
        rules = app["allow"].get(action)
        if not app["roles"]:
            return run(pad)
        if not rules:
            return [pad + 'http_send(403, "not allowed")']
        if not users:
            refuse(path, n, "roles need users in the seed (let user_NAME = ...)")
        may = f"may{n}"
        lines = [pad + f"let {may} = 0"]
        for role, cond in rules:
            lines += [pad + f'if caller.role == "{role}"']
            if cond:
                # users are the same when their names are
                c = re.sub(r"([\w.]+) (==|!=) caller\b", r"\1.name \2 caller.name", place(cond))
                lines += [pad + f"    if {c}", pad + f"        set {may} = 1"]
            else:
                lines += [pad + f"    set {may} = 1"]
        lines += [pad + f"if {may} == 0", pad + '    http_send(403, "not allowed")', pad + "else"]
        return lines + run(pad + "    ")

    pattern = route.replace("{", "\\{")
    out = [f'        if http_route("{verb} {pattern}") == 1', "            set done = 1"]
    pad = " " * 12
    checks = []
    if app["login"] or app["limit"] is not None or app["roles"]:
        checks.append(("who == 0", 'http_send(401, "log in")'))
    if app["limit"] is not None:
        checks.append((f"http_limit({app['limit']}, who) == 0", 'http_send(429, "too many requests")'))
    word = "if"
    for test, reply in checks:
        out += [pad + f"{word} {test}", pad + f"    {reply}"]
        word = "else if"
    if checks:
        out += [pad + "else"]
        pad += "    "
    if not key:
        return out + guarded(pad)
    out += [pad + f"let id{n} = http_arg()", pad + f"let known{n} = 0", pad + f"let {row} = {key}_{rows[0]}"]
    for r in rows:
        out += [pad + f"if id{n} == {r}", pad + f"    set known{n} = 1"]
        if r != rows[0]:
            out += [pad + f"    set {row} = {key}_{r}"]
    out += [pad + f"if known{n} == 0", pad + f'    http_send(404, "no such {key}")', pad + "else"]
    out += guarded(pad + "    ")
    for r in rows:
        out += [pad + f"if id{n} == {r}", pad + f"    set {key}_{r} = {row}"]
    return out


def run_sp(text):
    """Build the pre-compiler and emit text; returns the Rux."""
    tmp = Path(tempfile.mkdtemp(prefix="sapp-"))
    env = dict(os.environ, RUL_LANG=str(ROOT))
    sp = tmp / "sp"
    r = subprocess.run([str(RUXC), str(ROOT / "rux" / "s" / "main.rux"), str(sp)], env=env,
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise Refused("cannot build the pre-compiler:\n" + r.stdout + r.stderr)
    for mode in ("", "emit"):
        r = subprocess.run([str(sp)] + ([mode] if mode else []), input=text, capture_output=True, text=True)
        if r.returncode != 0:
            numbered = tmp / "app.sp"
            numbered.write_text(text)
            raise Refused(f"{r.stderr.strip()}\n(lines of the generated program, {numbered})")
    return r.stdout, tmp, env


def main(argv):
    args = argv[1:]
    port, build = 8080, None
    files = []
    while args:
        a = args.pop(0)
        if a == "--port" and args:
            port = int(args.pop(0))
        elif a == "--build" and args:
            build = args.pop(0)
        else:
            files.append(a)
    if len(files) != 1 or not 0 < port < 65536:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        text = serve(Path(files[0]), port)
        if build is None:
            sys.stdout.write(text)
            return 0
        rux, tmp, env = run_sp(text)
        (tmp / "app.rux").write_text(rux)
        r = subprocess.run([str(RUXC), str(tmp / "app.rux"), str(Path(build).resolve())], env=env,
                           capture_output=True, text=True)
        if r.returncode != 0:
            why = r.stdout + r.stderr
            if "too many regions and record values" in why:
                why = ("too much sample data: Rux holds 64 record values in one program, and every record in the "
                       f"seed takes one. Put fewer rows in the .seed file.\n{why}")
            raise Refused(why)
        print(f"built {build}: run it, then send requests to http://127.0.0.1:{port}")
        return 0
    except Refused as e:
        print(str(e), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
