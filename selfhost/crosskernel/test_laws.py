import collections
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
STILL_TRUE = os.path.join(HERE, "laws_true.txt")


def main():
    try:
        import laws
    except ImportError:
        print("FAIL no laws.py: no law of the table is checked")
        print("laws: checked=0 fail=1")
        return 1
    table = laws.read()
    fail = 0
    missing = sorted(set(laws.USED) - {law["name"] for law in table})
    for name in missing:
        fail += 1
        print("FAIL the law %s is used and is not in the table" % name)
    known = {}
    for line in open(STILL_TRUE, encoding="utf-8"):
        text, reason = line.rstrip("\n").split(" ~ ")
        known[text] = reason
    points = 0
    count = collections.Counter()
    seen = set()
    for law in table:
        tried, fault = laws.search(law["name"], law["tree"])
        points += tried
        if fault:
            fail += 1
            print("FAIL the law %s is false at %s" % (law["name"], fault))
        if not tried:
            fail += 1
            print("FAIL the conditions of %s never hold on the ranges" % law["name"])
        for kind, tree in laws.wrong(law["tree"]):
            text = "%s: %s" % (law["name"], laws.text(tree))
            fault = laws.search(law["name"], tree)[1]
            if fault:
                count[kind] += 1
                if text in known:
                    fail += 1
                    print("FAIL %s is listed as true and is false at %s" % (text, fault))
            elif text in known:
                count["still true"] += 1
                seen.add(text)
            else:
                fail += 1
                print("FAIL not caught (%s): %s" % (kind, text))
    for text in sorted(set(known) - seen):
        fail += 1
        print("FAIL listed and not made: " + text)
    kinds = " ".join("%s=%d" % (kind.replace(" ", "-"), number) for kind, number in sorted(count.items()))
    print("laws: checked=%d points=%d wrong versions: %s fail=%d" % (len(table), points, kinds, fail))
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())
