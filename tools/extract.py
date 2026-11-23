#!/usr/bin/env python3
"""Dump every custom Lua snippet in a WeakAuras export to lua/<child>/<slot>.lua.

    python3 tools/extract.py <wago id>        e.g. O0_GmmhMG, fetched decoded
    python3 tools/extract.py export.json      a decoded export already on disk

Grep lua/ for the APIs in PORTING.md before deciding a WA needs a patch.
"""
import json, pathlib, re, sys, urllib.request

src = sys.argv[1]
out = pathlib.Path("lua")


def snippets(c):
    """Yield (slot, code) for every custom Lua field in one aura."""
    trigs = c.get("triggers") or {}
    # ponytail: exports use either a dict keyed "1","2" or a plain list
    if isinstance(trigs, list):
        trigs = {str(i + 1): v for i, v in enumerate(trigs)}
    for k, v in trigs.items():
        if not isinstance(v, dict):
            continue  # activeTriggerMode etc.
        for part in ("trigger", "untrigger"):
            code = (v.get(part) or {}).get("custom")
            if code:
                yield f"trigger{k}-{part}", code
        code = (v.get("trigger") or {}).get("customDuration")
        if code:
            yield f"trigger{k}-duration", code
    for slot in ("init", "finish", "start"):
        code = ((c.get("actions") or {}).get(slot) or {}).get("custom")
        if code:
            yield f"action-{slot}", code
    for slot in ("customText", "customTextUpdate"):
        code = c.get(slot)
        if isinstance(code, str) and code.strip():
            yield slot, code
    for i, cond in enumerate(c.get("conditions") or []):
        code = ((cond.get("check") or {}).get("value"))
        if isinstance(code, str) and "function" in code:
            yield f"condition{i}", code


if pathlib.Path(src).exists():
    d = json.load(open(src))
else:
    # Wago serves the decoded table as a JSON string inside the code lookup.
    # Wago answers urllib's default User-Agent with a 403.
    def get(url):
        req = urllib.request.Request(url, headers={"User-Agent": "nag-extract"})
        return json.load(urllib.request.urlopen(req))
    api = "https://data.wago.io"
    d = json.loads(get(api + get(f"{api}/lookup/wago?id={src}")["codeURL"])["json"])
total = 0
for c in [d["d"]] + d["c"]:
    safe = re.sub(r"[^\w.-]+", "_", c["id"])[:80]
    for slot, code in snippets(c):
        p = out / safe / f"{slot}.lua"
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(code)
        total += len(code)
        print(f"{len(code):7d}  {p}")
print(f"\n{total} chars of Lua", file=sys.stderr)
