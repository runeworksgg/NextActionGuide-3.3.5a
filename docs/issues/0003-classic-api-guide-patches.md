# 0003 — Patch the Wrath Classic API breaks in shipped guides

**Type:** AFK build, HITL sign-off per class · **Status:** open · opened 2026-11-21

## Why

Six shipped guides call Wrath Classic APIs whose return layout differs on
3.3.5a. Nothing errors at import; they advise wrong, or throw while you play.
Found by reading the decoded code (see
`docs/handoff/2026-11-21-01-classic-api-traps.md`); none is seen in game yet.

| Guide | Code | Classic → 3.3.5a | Effect here |
|---|---|---|---|
| `zwox_mm`, `zwox_survival` | `select(5, UnitCastingInfo(…))` as end time, `select(4, …)` as start | 3.3.5a has `nameSubtext` at slot 2, so every later field is one slot on | Slot 4 is the texture string: `/1000` throws a **Lua error** while casting |
| `wasperfect_feral` | 12 reads; a 10-name `local name, icon, … spellID = UnitAura(...)` | `spellId` is slot 10 on Classic, 11 here (`rank` in slot 2, `shouldConsolidate` in 10) | Spell-ID matches never succeed |
| `mirash_warrior` | `select(10, UnitDebuff(unit, i))` | same | same |
| `ian_elemental` | `select(4, GetSpellInfo(60043))`, `select(4, GetSpellInfo("Chain Lightning"))` | castTime is slot 4 on Classic, 7 here | Reads mana cost as cast time |
| `mirash_druid` | `local _,_,_,_,_, id = strsplit("-", UnitGUID("target"))` | Classic GUIDs are `Creature-0-…-npcID-…`; 3.3.5a's are hex `0xF130…` | `id` is nil |

**Not a bug, leave alone:** `mirash_dk` and `mirash_warrior` read
`local castName,_,_,_,_,castEnd = UnitCastingInfo("player")`. Slot 6 is the end
time on 3.3.5a. A blanket positional rewrite in `patches/classic.lua` would
break them, so every fix is per guide.

Repo: this one, branch `master`.
Work directly on master. Commit only when asked.

## What to build

1. **One patch per guide**, applied at import like `patches/fonsas.lua`: exact
   string markers, each asserted to match exactly once, or the import aborts
   loudly. Wire it through the guide's `patch` field. Several of these guides
   already carry `patch = NAG_Classic.apply`; chain, don't replace.
   - For the `UnitAura` reads, prefer the local wrapper pattern in
     `patches/fonsas.lua` (`UNITAURA_WRAPPER`) over editing each call.
   - For the GUID, parse the NPC ID out of the hex GUID
     (3.3.5a: `tonumber(guid:sub(9, 12), 16)` for creatures; verify against
     the client before relying on it, see "Probes" in issue 0002).
     Read in game (`/nagprobe`, 2026-11-21): the Boss Training Dummy is
     `0xF1300079AA001344`, and `0x0079AA` = 31146, its known NPC ID; the
     Execute Training Dummy is `0xF13089569E001343` (entry `0x89569E`, a
     wotlk5 custom NPC). So the entry is **24 bits, `tonumber(guid:sub(7,
     12), 16)`**; `sub(9, 12)` only works for entries below 65536.
2. **`scan()` in `tools/add_guide.py`** flags these patterns, so CATALOG.md's
   Checks column shows them for new guides: positional `select(n, …)` /
   multi-assign reads of `UnitCastingInfo`, `UnitChannelInfo`, `GetSpellInfo`
   slot > 3, `UnitAura` by slot (exists for `built = classic`, extend), and
   `strsplit("-", UnitGUID(…))`.
3. **PORTING.md**, *Client differences*: add the four traps.
4. Guides stay byte-identical on disk; `auras/*.lua` and `CATALOG.md` change
   only through `tools/add_guide.py`.

## Constraints

- Lua 5.1. Patches run in the addon, so `pcall` is fine there; code injected
  *into* a guide runs in WeakAuras' sandbox, where `pcall`/`xpcall` are blocked
  (PORTING.md, WeakAuras traps).
- Pin each patch with a test like `tests/test_importpatch.lua`: the marker
  matches once on the shipped string, and the patched code reads the right slot
  under a mocked 3.3.5a API.
- Update each guide's `status`/`checks` only to say what someone saw.

## Acceptance criteria

- [ ] Each of the six guides imports with its patch; a missing marker aborts the import
- [ ] Tests pin every patch; all `tests/*.lua` and `tests/*.py` pass
- [ ] `scan()` flags the four patterns; CATALOG.md regenerated through `add_guide.py`
- [ ] PORTING.md lists the four traps
- [ ] In game, per class as the owner gets to it: `zwox_mm` casts Steady Shot
      with no Lua error; the others suggest sensibly
