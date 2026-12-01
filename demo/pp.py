import sys, json, re
from decimal import Decimal
raw = sys.stdin.read()
try:
    d = json.loads(raw, parse_float=lambda s: "\x00NUM" + s + "\x00", parse_int=lambda s: "\x00NUM" + s + "\x00")
except Exception:
    print(raw); sys.exit()
out = json.dumps(d, ensure_ascii=False, indent=4)
out = re.sub(r'"\\u0000NUM([^"\\]*)\\u0000"', r'\1', out)
print(out)
