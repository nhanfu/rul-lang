import sys


class Report:
    def __init__(self, part):
        self.part, self.passed, self.failed = part, 0, 0

    def check(self, name, good, detail=""):
        if good:
            self.passed += 1
            print(f"PASS {name}")
        else:
            self.failed += 1
            print(f"FAIL {name}" + (f": {detail}" if detail else ""))
        return good

    def finish(self):
        print(f"editor {self.part}: pass={self.passed} fail={self.failed}")
        sys.exit(1 if self.failed else 0)
