#!/usr/bin/env python3
"""Write FILE.rux from an S spec (FILE.sp) and build it. See README.md.

    python3 rux/sai/spc.py FILE.sp            write FILE.rux (sp, else haiku), build, run
    python3 rux/sai/spc.py --check FILE.rux   verify a committed FILE.rux: no AI, no pre-compiler
"""
import difflib
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SAI = Path(__file__).resolve().parent
ROOT = SAI.parent.parent
RUXC = ROOT / "rux" / "build" / "ruxc"
S_SRC = ROOT / "rux" / "s"
CACHE = Path(os.environ.get("TMPDIR") or tempfile.gettempdir()) / "sai-s"
SP = CACHE / "sp"
OUT = SAI / "out"
MODEL = "haiku"
RETRIES = 3          # claude is asked again at most this many times after a bad answer
FILL_ATTEMPTS = 2    # of those calls, the first ask for fill blocks only, when the spec has holes
BY_AI = "# written by ai"   # first line of a FILE.fill that spc.py wrote, and may replace
RUN_TIMEOUT = 10     # seconds
# The capabilities a program may declare. DIVERGE is not an I/O effect: S loops and recursion are
# unbounded, and the pre-compiler declares DIVERGE for every program (cap STDIO|DIVERGE), so
# refusing it would refuse all of its output. Anything else (FFI, NET, ...) is refused.
CAPS_OK = {"STDIO", "DIVERGE"}
EXAMPLE_SPEC = (
    "use io\n\nfunction add_one(n: int) -> int\n    return n + 1\n\n"
    'main\n    io.print("{add_one(41)}")\n'
)
PROMPT = """You write one program in Rux, a language that compiles to a native binary.
Write the program that the S spec below means.

S is the spec language. Each `ai "..."` hole (also `return ai "..."`) is a value that a model
decides: write it as Rux code that does what the hole's prompt says. Everything else in the spec
must be written as the spec says.

Rules, all required:
- Output only the Rux program: no prose, no markdown.
- Declare `cap STDIO|DIVERGE` as the reference does. Declare no other capability.
- No `extern`. Use only the forms the reference example uses.
- The output must match the expected output exactly.

S spec ({name}):
<<<
{spec}
>>>

Its ai holes (line, enclosing signature, expected type, prompt), as JSON:
{holes}

Expected output (stdout, then the exit code as rc=N):
<<<
{expect}
>>>

{state}
Reference: the pre-compiler's Rux for a small spec, to show the form of a program:
<<<
{example}
>>>
"""

FILL_PROMPT = """The S spec below has holes: `ai "..."` values and `ai do "..."` statements. Write the S
code for each hole as a fill block. The compiler puts the block where the hole is, then checks it.

A fill block is a line `fill "TEXT"`, TEXT copied exactly as the hole's quoted text in the spec,
followed by S statements indented four spaces. For an `ai "..."` hole the block ends with `return`.
For an `ai do` hole write statements that change only your own locals and the places in its "changes".
Use only S as the language text describes it. Output only fill blocks: no prose, no markdown.

The S language:
<<<
{language}
>>>

S spec ({name}):
<<<
{spec}
>>>

Its holes, as JSON:
{holes}

The program must print (stdout, then the exit code as rc=N):
<<<
{expect}
>>>
{state}"""


class Fail(Exception):
    pass


calls = 0  # claude calls made in this run


def base_env():
    env = dict(os.environ)
    env.pop("CLAUDECODE", None)
    return env


def rux_env():
    env = base_env()
    env["RUL_LANG"] = str(ROOT)
    return env


def tail(text, lines=60):
    return "\n".join(text.splitlines()[-lines:])


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def ensure_sp():
    """Build the pre-compiler once, from a copy of rux/s (the working copy is being edited)."""
    if SP.exists():
        return
    CACHE.mkdir(parents=True, exist_ok=True)
    src = CACHE / "src"
    if not src.exists():
        tmp = CACHE / "src.tmp"
        shutil.rmtree(tmp, ignore_errors=True)
        shutil.copytree(S_SRC, tmp)
        tmp.rename(src)
    part = Path(str(SP) + ".tmp")
    r = subprocess.run([str(RUXC), str(src / "main.rux"), str(part)], env=rux_env(),
                       capture_output=True, text=True, errors="replace")
    if r.returncode != 0 or not part.exists():
        raise Fail("cannot build the pre-compiler from " + str(src) + ":\n"
                   + tail(r.stdout + r.stderr))
    part.rename(SP)


def sp_run(mode, spec_text):
    ensure_sp()
    r = subprocess.run([str(SP), mode], input=spec_text, capture_output=True, text=True,
                       errors="replace", timeout=120)
    return r.returncode, r.stdout, r.stderr


def sp_holes(spec_text):
    rc, out, _ = sp_run("holes", spec_text)
    return out.strip() if rc == 0 and out.strip() else "[]"


def sp_example():
    rc, out, _ = sp_run("emit", EXAMPLE_SPEC)
    return out.strip() if rc == 0 else "(none)"


def header(name, digest, source, fill=None):
    extra = f"# fill-sha256: {sha256(fill)}\n" if fill is not None else ""
    return f"# source: {name}\n# sha256: {digest}\n{extra}# generated by {source}\n"


def fill_current(rux_text, fill):
    """1 when the .rux was made from this FILE.fill (or both have none)."""
    m = re.search(r"^# fill-sha256: ([0-9a-f]{64})$", rux_text, re.M)
    if not m:
        return not fill.exists()
    return fill.exists() and m.group(1) == sha256(fill)


def with_fill(spec_text, fills):
    return spec_text.rstrip("\n") + "\n\n" + fills


def fill_problems(fills):
    """A reply may hold fill blocks only: anything else at the top level would change the spec."""
    for line in fills.splitlines():
        if line.strip() and line[0] not in " \t#" and not line.startswith('fill "'):
            return ["only fill blocks may be written, not: " + line]
    return []


def generate_fills(spec, text, digest, fill, state):
    """Ask for fill blocks; sp writes the Rux. Returns (message or None, calls used)."""
    expect = spec.with_suffix(".expect")
    stdin_file = spec.with_suffix(".stdin")
    language = (ROOT / "doc" / "s" / "LANGUAGE.md").read_text()
    holes = sp_holes(text)
    for n in range(1, FILL_ATTEMPTS + 1):
        print(f"fill attempt {n}/{FILL_ATTEMPTS}: asking claude ({MODEL})", file=sys.stderr)
        reply, cerr = ask(FILL_PROMPT.format(language=language, name=spec.name, spec=text.rstrip("\n"),
                                             holes=holes, expect=expect.read_text().rstrip("\n"),
                                             state=state))
        if reply is None:
            print("claude failed: " + (cerr or ""), file=sys.stderr)
            continue
        body = extract(reply)
        problems = fill_problems(body)
        if not problems:
            rc, out, err = sp_run("emit", with_fill(text, body))
            if rc != 0:
                problems = ["the compiler refuses it (lines count from the top of the spec): " + err.strip()]
        if not problems:
            new = fill.with_name(fill.name + ".new")
            new.write_text(f"{BY_AI} ({MODEL}) for {spec.name}\n{body}")
            full = header(spec.name, digest, f"sp, fills by ai ({MODEL})", new) + out
            problems = verify(full, spec.stem, expect, stdin_file)
            if not problems:
                new.replace(fill)
                spec.with_suffix(".rux").write_text(full)
                return f"wrote {fill.name} (ai ({MODEL}), attempt {n}) and {spec.stem}.rux (by sp)", n
            new.unlink()
        state = ("Your previous answer:\n<<<\n" + body.strip() + "\n>>>\nIt fails:\n<<<\n"
                 + "\n".join(problems)[:4000] + "\n>>>\n")
    return None, FILL_ATTEMPTS


def policy(code):
    """The rules a program must keep: caps only STDIO, no extern. `code` has no header lines."""
    problems = []
    for line in code.splitlines():
        m = re.match(r"cap\s+(.*)$", line)
        if m:
            extra = [c.strip() for c in m.group(1).split("|") if c.strip() not in CAPS_OK]
            if extra:
                problems.append("declares capability " + "|".join(extra)
                                + " beyond STDIO: " + line.strip())
    if re.search(r"\bextern\b", code):
        problems.append("uses extern")
    return problems


def build(rux, binary):
    """Build with the proof on (no --allow-unverified). Returns an error text, or None."""
    binary.unlink(missing_ok=True)
    r = subprocess.run([str(RUXC), str(rux), str(binary)], env=rux_env(),
                       capture_output=True, text=True, errors="replace", timeout=900)
    log = r.stdout + r.stderr
    if r.returncode != 0 or not binary.exists() or "NOT VERIFIED" in log:
        return tail(log) or ("ruxc exit " + str(r.returncode))
    return None


def norm(text):
    return "\n".join(line.rstrip() for line in text.splitlines()).strip("\n")


def check_run(binary, expect, stdin_file):
    lines = expect.read_text().splitlines()
    rc = 0
    if lines and re.fullmatch(r"rc=-?\d+", lines[-1].strip()):
        rc = int(lines[-1].strip()[3:])
        lines = lines[:-1]
    want = norm("\n".join(lines))
    stdin = open(stdin_file, "rb") if stdin_file.exists() else subprocess.DEVNULL
    try:
        r = subprocess.run([str(binary)], stdin=stdin, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, timeout=RUN_TIMEOUT)
    except subprocess.TimeoutExpired:
        return [f"the program did not end within {RUN_TIMEOUT} s"]
    finally:
        if stdin is not subprocess.DEVNULL:
            stdin.close()
    got = norm(r.stdout.decode(errors="replace"))
    problems = []
    if got != want:
        diff = difflib.unified_diff(want.splitlines(), got.splitlines(),
                                    "expected", "got", lineterm="")
        problems.append("output differs:\n" + "\n".join(diff))
    if r.returncode != rc:
        problems.append(f"exit code {r.returncode}, expected {rc}")
    return problems


def verify(text, stem, expect, stdin_file):
    """Policy, proof-on build and run check of a whole .rux text. Returns the problems
    (empty when it passes). A passing program's binary is kept in OUT/stem."""
    code = "\n".join(line for line in text.splitlines() if not line.startswith("#"))
    problems = policy(code)
    tmp = Path(tempfile.mkdtemp(prefix="sai-"))
    try:
        rux = tmp / f"{stem}.rux"
        rux.write_text(text)
        binary = tmp / stem
        err = build(rux, binary)
        if err is not None:
            problems.append("build failed:\n" + err)
        else:
            problems += check_run(binary, expect, stdin_file)
        if not problems:
            OUT.mkdir(exist_ok=True)
            shutil.copy2(binary, OUT / stem)
        return problems
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def ask(prompt):
    """One call of the local claude CLI (haiku, no tools). Returns (text, error)."""
    global calls
    try:
        r = subprocess.run(["claude", "-p", "--model", MODEL, "--tools", ""], input=prompt,
                           capture_output=True, text=True, errors="replace", env=base_env(),
                           timeout=900)
    except OSError as e:  # not started: no call was made
        return None, str(e)
    except subprocess.TimeoutExpired as e:
        calls += 1
        return None, str(e)
    calls += 1
    if r.returncode != 0:
        return None, tail(r.stdout + r.stderr, 20)
    return r.stdout, None


def extract(reply):
    m = re.search(r"```[A-Za-z]*\n(.*?)```", reply, re.S)
    return (m.group(1) if m else reply).strip() + "\n"


def ai_prompt(name, spec_text, holes, expect_text, state, example):
    return PROMPT.format(name=name, spec=spec_text.rstrip("\n"), holes=holes,
                         expect=expect_text.rstrip("\n"), state=state, example=example)


def generate(spec):
    text = spec.read_text()
    digest = sha256(spec)
    stem = spec.stem
    rux = spec.with_suffix(".rux")
    expect = spec.with_suffix(".expect")
    stdin_file = spec.with_suffix(".stdin")
    if not expect.exists():
        raise Fail(f"{expect.name} is missing: the expected output is needed to accept a Rux")

    fill = spec.with_suffix(".fill")
    old = rux.read_text() if rux.exists() else ""
    m = re.search(r"^# sha256: ([0-9a-f]{64})$", old, re.M)
    if m and m.group(1) == digest and fill_current(old, fill):
        problems = verify(old, stem, expect, stdin_file)
        if problems:
            raise Fail(f"{rux.name} matches the spec but fails:\n" + "\n".join(problems))
        return f"kept {rux.name}: hash matches, no AI call; built and checked"

    used = fill if fill.exists() else None
    rc, out, err = sp_run("emit", with_fill(text, fill.read_text()) if used else text)
    if rc == 0:
        full = header(spec.name, digest, "sp", used) + out
        problems = verify(full, stem, expect, stdin_file)
        if not problems:
            rux.write_text(full)
            return f"wrote {rux.name} (generated by sp, no AI call)"
        state = ("The pre-compiler writes the Rux below, and it fails:\n<<<\n" + out.strip()
                 + "\n>>>\nErrors:\n<<<\n" + "\n".join(problems)[:4000] + "\n>>>\n")
    else:
        print("pre-compiler: " + err.strip(), file=sys.stderr)
        state = ("The pre-compiler refuses this spec, so it writes no Rux for it:\n"
                 + err.strip() + "\n")

    holes = sp_holes(text)
    attempts = RETRIES + 1
    first = 1
    # fills first: sp still writes the program. A FILE.fill written by hand is never replaced
    if holes.strip("[] \n") and (used is None or fill.read_text().startswith(BY_AI)):
        note = "" if used is None else "An earlier fill fails:\n<<<\n" + fill.read_text() + "\n>>>\n" + state
        message, spent = generate_fills(spec, text, digest, fill, note)
        if message:
            return message
        first = spent + 1
    example = sp_example()
    last_error = None
    for n in range(first, attempts + 1):
        print(f"attempt {n}/{attempts}: asking claude ({MODEL})", file=sys.stderr)
        reply, cerr = ask(ai_prompt(spec.name, text, holes, expect.read_text(), state, example))
        if reply is None:
            last_error = "claude failed: " + (cerr or "")
            continue
        body = extract(reply)
        full = header(spec.name, digest, f"ai ({MODEL})") + body
        problems = verify(full, stem, expect, stdin_file)
        if not problems:
            rux.write_text(full)
            return f"wrote {rux.name} (generated by ai ({MODEL}), attempt {n})"
        last_error = "\n".join(problems)[:4000]
        state = ("Your previous answer:\n<<<\n" + body.strip() + "\n>>>\nIt fails:\n<<<\n"
                 + last_error + "\n>>>\n")
    raise Fail(f"no accepted Rux after {attempts} attempts; last problem:\n{last_error}")


def check_committed(rux):
    spec = rux.with_suffix(".sp")
    expect = rux.with_suffix(".expect")
    text = rux.read_text()
    m = re.search(r"^# sha256: ([0-9a-f]{64})$", text, re.M)
    if not m:
        raise Fail(f"{rux.name} has no sha256 header")
    if m.group(1) != sha256(spec):
        raise Fail(f"{rux.name} is stale: {spec.name} has changed")
    if not fill_current(text, rux.with_suffix(".fill")):
        raise Fail(f"{rux.name} is stale: {rux.stem}.fill has changed")
    problems = verify(text, rux.stem, expect, rux.with_suffix(".stdin"))
    if problems:
        raise Fail(f"{rux.name} fails:\n" + "\n".join(problems))
    return f"ok {rux.name}"


def main(argv):
    if len(argv) == 3 and argv[1] == "--check":
        target, action = Path(argv[2]).resolve(), check_committed
    elif len(argv) == 2:
        target, action = Path(argv[1]).resolve(), generate
    else:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        print(action(target))
        status = 0
    except Fail as e:
        print("FAIL: " + str(e), file=sys.stderr)
        status = 1
    if action is generate:
        print(f"claude calls: {calls}")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv))
