# Pins the offline decoder and encoder in tools/add_guide.py. Run from the repo root:
#   python3 tests/test_decode.py
#
# Every shipped string decodes, and finds the same numeric icons as Wago's own
# decoded JSON did when the guide was added (the file's icon table, plus any the
# listfile could not resolve). A decoder bug shifts or drops fields, and the
# icon sets stop matching. Encoding each one and decoding it again gives back
# the same table.
import pathlib, re, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import add_guide as g

files = sorted((g.ADDON / "auras").glob("*.lua"))
for p in files:
    text = p.read_text(encoding="utf-8")
    data = g.decode(re.search(r"\[==\[(.*?)\]==\]", text, re.S).group(1))
    ids = g.icon_ids([data["d"]] + (data.get("c") or []))
    icons = {int(i) for i in re.findall(r"^\s+\[(\d+)\] = ", text, re.M)}
    assert icons <= ids, f"{p.stem}: icons in the file that the decoder does not see"
    if "icons unresolved" not in g.fields(p).get("checks", ""):
        assert icons == ids, f"{p.stem}: decoder sees icons Wago's JSON did not"
    assert g.decode(g.encode(data)) == data, f"{p.stem}: encode does not round-trip"
print(f"ok: {len(files)} guides decode and re-encode")

# The scan flags the Classic API traps from docs/handoff/2026-11-21-01-classic-api-traps.md.
code = lambda s: [{"custom": "function() " + s + " end"}]
assert "UnitCastingInfo" in g.scan(code('return select(5,UnitCastingInfo("player"))'), "classic", None)
assert "GetSpellInfo" in g.scan(code("local t = select(4, GetSpellInfo(1))"), "classic", None)
assert "GetSpellInfo" in g.scan(code("local _, _, _, castTime = GetSpellInfo(1)"), "classic", None)
assert "GUID" in g.scan(code('local _,_,_,_,_, id = strsplit("-", UnitGUID("target"))'), "335", None)
assert g.scan(code("local n = GetSpellInfo(1)"), "classic", None) == ""
print("ok: scan flags the Classic API traps")
