import json
import os
import random
import subprocess
import sys

TOP = 999999999999999999


def text(rng, most):
    pick = rng.random()
    if pick < 0.05:
        return "n" * most
    return "".join(rng.choice('ab "\\/{}[],:\n\t\x01\x7fé漢😀') for _ in range(rng.randint(1, 12)))


def line(employee):
    cells = [str(employee["id"]).encode()]
    for key in ("name", "role"):
        cells.append(bytes(63 if c < 32 or c == 127 else c for c in employee[key].encode()))
    cells.append(str(employee["salary"]).encode())
    return b"\t".join(cells) + b"\n"


def start(rng):
    staff = []
    for _ in range(rng.choice([0, 1, 5, 7, 8, 9, 16, 17, 30])):
        employee = {
            "id": rng.randint(0, 40),
            "name": text(rng, 1000),
            "role": text(rng, 500),
            "salary": rng.choice([0, 7, -9, TOP, rng.randint(0, 9999)]),
        }
        if rng.random() < 0.3:
            employee["team"] = {"id": 5, "x": [1, "]}", None]}
        items = list(employee.items())
        rng.shuffle(items)
        staff.append(dict(items))
    return staff


def rejected(rng):
    return rng.choice([
        ["add", "x", "Ann", "dev", "1"],
        ["add", "50", "", "dev", "1"],
        ["add", "50", "Ann", "dev", "-1"],
        ["add", "50", "Ann", "dev", "1" + "0" * 18],
        ["add", "50", "n" * 1001, "dev", "1"],
        ["add", "50", "Ann", "r" * 501, "1"],
        ["update", "5", "id", "6"],
        ["update", "5", "salary", "1.5"],
        ["remove", ""],
        ["total"],
    ])


def main():
    program, seed = os.path.abspath(sys.argv[1]), int(sys.argv[2])
    rng = random.Random(seed)
    path = "model.json"
    for _ in range(12):
        staff = start(rng)
        with open(path, "w") as out:
            json.dump(staff, out, ensure_ascii=rng.random() < 0.5, indent=rng.choice([None, 2]))
        for _ in range(25):
            with open(path, "rb") as old:
                before = old.read()
            command = rng.choice(["add", "find", "update", "remove", "list", "rejected"])
            number = rng.randint(0, 45)
            hits = [e for e in staff if e["id"] == number]
            want, shown = 0, b""
            if command == "add":
                new = {"id": number, "name": text(rng, 1000), "role": text(rng, 500), "salary": rng.choice([0, TOP, rng.randint(0, 9999)])}
                args = ["add", str(number), new["name"], new["role"], str(new["salary"])]
                if hits:
                    want = 1
                else:
                    staff.append(new)
            elif command == "find":
                args = ["find", str(number)]
                want, shown = (0 if hits else 1), b"".join(map(line, hits))
            elif command == "list":
                args = ["list"]
                shown = b"".join(map(line, staff))
            elif command == "remove":
                args = ["remove", str(number)]
                want = 0 if hits else 1
                staff = [e for e in staff if e["id"] != number]
            elif command == "update":
                key = rng.choice(["name", "role", "salary"])
                value = {"name": text(rng, 1000), "role": text(rng, 500), "salary": rng.randint(0, TOP)}[key]
                args = ["update", str(number), key, str(value)]
                want = 0 if hits else 1
                for employee in hits:
                    employee[key] = value
            else:
                args, want = rejected(rng), 2
            got = subprocess.run([program, path] + args, stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
            with open(path, "rb") as new_file:
                after = new_file.read()
            wrong = None
            if got.returncode != want:
                wrong = "exit %d, not %d" % (got.returncode, want)
            elif got.stdout != shown:
                wrong = "other output"
            elif (want != 0 or command in ("find", "list")) and after != before:
                wrong = "the file changed"
            elif json.loads(after) != staff:
                wrong = "the file does not hold the expected employees"
            elif os.path.exists(path + ".tmp"):
                wrong = "the temporary file is left"
            if wrong:
                print("seed %d: %s: %s" % (seed, wrong, " ".join(args)[:200]))
                return 1
            if command == "list" and sum(int(l.rsplit(b"\t", 1)[1]) for l in got.stdout.splitlines()) != sum(e["salary"] for e in staff):
                print("seed %d: the sum of the salaries differs" % seed)
                return 1
    return 0


sys.exit(main())
