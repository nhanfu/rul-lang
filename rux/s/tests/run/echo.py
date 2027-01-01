# The other side of the from process tests: one JSON request per line, one reply per line.
import json
import sys

for line in sys.stdin:
    req = json.loads(line)
    fn, args = req["fn"], req["args"]
    if fn == "echo_text":
        reply = {"ok": args[0] + " é \u0001\n"}
    elif fn == "twice":
        n, money, flag, tags = args
        reply = {"ok": 2 * n if n < 1000 else 0}
        if n < 1000:
            assert money == 2.5 and flag is True and tags == {"who": {"name": "z", "orders": 9}, "paid": 1.05, "ok": False}
    else:
        user = args[0]
        if user["name"] == "garbage":
            print("not json", flush=True)
            continue
        if user["orders"] == 0:
            reply = {"error": "Blocked"}
        elif user["orders"] < 0:
            reply = {"error": "Surprise"}
        elif user["orders"] > 50:
            reply = {"ok": 100.5}
        else:
            reply = {"ok": 1.0 / (1 + user["orders"])}
    print(json.dumps(reply), flush=True)
