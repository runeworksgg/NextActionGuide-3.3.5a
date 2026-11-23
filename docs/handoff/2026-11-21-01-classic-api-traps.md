# Handoff: Wrath Classic API traps not yet handled

## Where things stand

The user asked what Wrath Classic (3.4.x) changed that matters when running its
guides on 3.3.5a. The answer is mostly in the repo already: read
[PORTING.md](../../PORTING.md) (the trap list) and
[NextActionGuide/patches/classic.lua](../../NextActionGuide/patches/classic.lua)
(the automatic fixes). Talent renumbering landed in commit `64e6a3c`.

This session decoded all 29 guides with `built = "Wrath Classic"` and searched
their custom Lua for API differences that neither PORTING.md nor the patch
covers. The findings are below.

**Status, 2026-11-21:** the missing haste APIs are shimmed and seen in game
(`bbe72cb`, see the end of this file). The confirmed silent breaks below are
ticketed as `docs/issues/0003-classic-api-guide-patches.md`: per-guide
patches, `scan()` checks and PORTING.md entries. Nothing else from this file
has been acted on.

## Confirmed silent breaks (found in the shipped guides)

| API (Classic → 3.3.5a) | Guide and code | Effect here |
|---|---|---|
| `UnitAura`/`UnitBuff`/`UnitDebuff`: Classic has no `rank` and puts `spellId` at slot 10. On 3.3.5a slot 10 is `shouldConsolidate` and `spellId` is slot 11. | `wasperfect_feral` (12 reads, a 10-name `local name, icon, … spellID = UnitAura(...)`), `mirash_warrior` (`select(10, UnitDebuff(unit, i))`) | Spell-ID matches never succeed. |
| `GetSpellInfo`: castTime is slot 4 on Classic and slot 7 on 3.3.5a (`name, rank, icon, cost, isFunnel, powerType, castTime, minRange, maxRange`). | `ian_elemental`: `select(4, GetSpellInfo(60043))` and `select(4, GetSpellInfo("Chain Lightning"))` | Reads mana cost as cast time. |
| `UnitCastingInfo`/`UnitChannelInfo`: 3.3.5a has `nameSubtext` at slot 2, so every later field is one slot further on. | `zwox_mm`, `zwox_survival`: `select(5, …)` is used as end time and `select(4, …)` as start time | Slot 5 is the start time here. Slot 4 is the texture string, so `/1000` throws a Lua error. |
| GUID format: Classic is `Creature-0-…-npcID-…`, 3.3.5a is hex `0xF130…` | `mirash_druid`: `local _,_,_,_,_, id = strsplit("-", UnitGUID("target"))` | `id` is nil. |

**Not a bug:** `mirash_dk` and `mirash_warrior` use
`local castName,_,_,_,_,castEnd = UnitCastingInfo("player")`. Slot 6 is the end
time on 3.3.5a, so this is correct here (and wrong on Classic). A blanket
positional rewrite in `classic.lua` would break it, so the fixes must be per
guide.

## Unverified

- `GetMeleeHaste` (`fonsas_dk`), `GetRangedHaste` (`zwox_mm`, `zwox_survival`)
  and `UnitSpellHaste` (`zwox_feral_tank`) may not exist on 3.3.5a. Ask the user
  to run `/run print(GetMeleeHaste, GetRangedHaste, UnitSpellHaste)` in game.
  The Fonsas guide is signed off on a dummy, so check `patches/fonsas.lua` for
  how it handles `GetMeleeHaste`.
- CLEU payload: 3.3.5a lacks `hideCaster`, `sourceRaidFlags` and
  `destRaidFlags`, so a Classic-layout positional read of `...` after `subevent`
  is one to three slots off. No guide calls `CombatLogGetCurrentEventInfo`, but
  nobody has searched for positional `select(n, ...)` reads in CLEU handlers.
- Icons: `resolve_icons()` maps any listfile path, including art added after
  3.3.5, which draws blank here and isn't caught by `/nagicons`. Probably rare,
  and not checked.
- Items: Classic-only items (for example Titan-Runed heroic gear) never match
  in equip checks. The only equip reads are in `fonsas_dk` (already ported) and
  `dora_enhancement` (it reads the main-hand weapon only for an icon).

## Rerunning the search

The script was in the session scratchpad, which may be gone. To rebuild it, run
from the repo root. It imports `decode`/`walk` from `tools/add_guide.py` and
`read_string` from `tools/wa.py`, which is uncommitted:

```python
import sys, re, pathlib
sys.path.insert(0, "tools")
from add_guide import decode, walk
from wa import read_string
PATS = {  # extend as needed
    "UnitAura by slot": r"\bUnit(Aura|Buff|Debuff)\s*\(",
    "GetSpellInfo slot>3": r"select\(\s*[4-9]\s*,\s*GetSpellInfo",
    "Unit(Casting|Channel)Info": r"Unit(Casting|Channel)Info",
    "GUID strsplit": r"strsplit\(\s*[\"']-[\"']",
    "haste APIs": r"UnitSpellHaste|\bGetHaste\b|GetMeleeHaste|GetRangedHaste",
    "CombatLogGetCurrentEventInfo": r"CombatLogGetCurrentEventInfo",
}
for p in sorted(pathlib.Path("NextActionGuide/auras").glob("*.lua")):
    if "Wrath Classic" not in p.read_text():
        continue
    code = "\n".join(v for k, v in walk(decode(read_string(p.stem)))
                     if isinstance(v, str) and "function" in v)
    for name, pat in PATS.items():
        if (n := len(re.findall(pat, code))):
            print(p.stem, name, n)
```

To see the code that matched, filter `code.splitlines()` with the same
pattern. `tools/extract.py <wago id>` also dumps every snippet to `lua/`.

## Suggested skills

- `tdd`: for each per-guide patch, write the failing marker test first
  (`tests/test_importpatch.lua` is the model).
- `diagnose`: if the user reports a guide misbehaving in game after these
  fixes.
- `code-review`: on the patch diff before committing.

## In-game results, 2026-11-21 (wotlk5)

`/run print(GetMeleeHaste, GetRangedHaste, UnitSpellHaste)` printed
`nil nil nil`: none of the three exist here. That breaks `fonsas_dk`
(GetMeleeHaste), `zwox_mm` and `zwox_survival` (GetRangedHaste) and
`zwox_feral_tank` (UnitSpellHaste). None of the calls is guarded:

- `fonsas_dk`: `aura_env.gattackspeed = 2 / (1 + GetMeleeHaste() / 100)`
- `zwox_mm`: `castTime / 1000 / (1+GetRangedHaste()/100) / 1.15`
- `zwox_feral_tank`: `string.format("%.2f%%", UnitSpellHaste("player"))`

**Done, seen in game** (1.2.1: melee 13.28, ranged and spell 10.22; the owner
reports `fonsas_dk` works): `Shims.lua` defines all three from
`GetCombatRatingBonus(CR_HASTE_MELEE / CR_HASTE_RANGED / CR_HASTE_SPELL)`,
pinned in `tests/test_timer.lua`; addon bumped to 1.2.1 and copied to the
client. Ceiling: rating only, so haste buffs (Bloodlust, Icy Talons,
presences) are missed and these read low.
