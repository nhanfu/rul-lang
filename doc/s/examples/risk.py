import json, sys
for line in sys.stdin:
    user = json.loads(line)["args"][0]
    print(json.dumps({"ok": 1.0 / (1 + user["orders"])}), flush=True)
