# 0004 — Spell IDs from the client's Spell.dbc, so guides sim whole

**Type:** AFK · **Status:** open · opened 2026-11-21, widened the same day

## Why

`wa.py sim` mostly measures what `to-apl` lost, not how good a guide is. The DK
guides sim 57–69% under wowsims' own rotation, `kira_unholy` came through as
Horn of Winter only, and Fonsas and every generated guide sim as auto-attacks
(1704 dps). Three causes, one fix each:

1. **~200 aura triggers name the aura but carry no spell ID.** Those lines go
   to the sim switched off (`"hide": true`).
2. **The cast spell is the first trigger's ID** (`sid = sid or s` in
   `to_apl`). An icon that shows when Blood Plague is missing becomes "Cast
   Blood Plague", which the sim can't cast: `fonsas_dk`'s only enabled lines
   in the web sim were "Cast Blood Plague" / "Cast Frost Fever", and
   nispodzianka's Scorch icon became Improved Scorch. The icon's **texture**
   says what to press (Plague Strike's picture).
3. **Generated guides are all custom Lua.** `to-apl` reads none of it, though
   we wrote it: `aura_env.priority` is `from-apl`'s output.

See `docs/handoff/2026-11-21-01-wowsims-guide-tooling.md`.

Repo: this one, branch `master`.
Work directly on master. Commit only when asked.

## What to build

### The data: the client's own Spell.dbc

Everyone running these guides has a 3.3.5a client, and its `Spell.dbc` is the
truth for their server (a private server's patch MPQs can change it). The
local `wowsim/` holds only built binaries. The wowsims source is at
`wow-sim-wotlk` (a local checkout) (with
`assets/db_inputs/wowhead_spell_tooltips.csv`): use it for the other half,
which IDs wowsims knows, not as the 3.3.5a name source.

Runeworks (the runeworks repo) already reads these tables from
the same client. Reuse what it found rather than rediscovering it:

- **Columns** (`docs/RESEARCH.md`, "3.3.5a spell visuals"): `Spell.dbc` has
  234 columns, `SpellIconID` at 133 and the enUS name at 136; `SpellIcon.dbc`
  is `id, path` (`Interface\Icons\…`). `server/src/wotlk_visuals.rs` names them
  `THEIR_ICON` / `THEIR_NAME`.
- **The MPQ reader**: `server/src/mpq.rs` (325 lines of Rust: Storm's hash and
  crypt tables, hash/block tables, zlib sectors). Port the reading half to
  Python with `struct` and `zlib`, stdlib only. 3.3.5a patch archives hold
  whole files (no PTCH deltas), so the first archive in the chain that has the
  file wins.
- **Archive order**: `chain()` and `locale_chain()` in `server/src/wotlk.rs`.
  `Spell.dbc` sits in the locale chain (`Data/enUS/patch-enUS-3.MPQ` first,
  `locale-enUS.MPQ` last), but a private server may also ship one in
  `Data/patch-?.MPQ` (the owner's client has `patch-w` and `patch-y`): check
  which archive actually holds it on the owner's client and write it down.
- **Path**: `--client-data` or env `NAG_CLIENT_DATA`. The owner's client is
  on the owner's machine. A smaller test
  input is runeworks' `deploy/wotlk-subset/enUS/locale-enUS.MPQ` (63 MB,
  repacked from that client; gitignored there, may be absent).
- **Cache** the two tables, `id → (name, icon path)`, under `tools/.cache/`
  like the listfile, so a run reads 30 MB of MPQ once.

### Two clients: the guide's IDs are 3.3.5a's, the sim's are Wrath Classic's

wowsims' WotLK sim models Wrath Classic (3.4.x), not 3.3.5a. Most spell IDs
are shared, but not all: Classic renumbered talents (handled for guides in
`patches/talents.lua`, see PORTING.md) and added or reworked spells. So Spell.dbc says
what a guide *means* on this client, and the resolved ID must then be one
wowsims knows.

- First find out what `wowsimcli` does with an APL line whose spell it
  doesn't know (a warning in its output, an error, or silence; unchecked).
  Then switch such lines off and list them on stderr. Don't guess a Classic ID from the
  name; list it, and add a small hand-checked 3.3.5a → Classic table only
  for the IDs that turn up.
- The same applies the other way for `from-apl`: a preset's Classic ID may
  not exist on 3.3.5a. Spell.dbc can now say so; warn at generation time.

### 1. Aura names → IDs

Wherever a trigger has `auranames` but no usable ID, look the name up.
**Choosing among IDs that share a name** is the hard part (ranks, NPC copies,
a talent vs the buff it grants). Prefer an ID some guide's spell trigger
already names (`known_names()`), then one whose icon is the trigger's or the
icon's texture, then the highest ID; list every ambiguous pick on stderr.
Don't pair `auranames` with `auraspellids`: one list is often stale, and this
produced wrong IDs once (see the `spell_names` docstring).

### 2. The cast spell from the icon's texture

Take the line's spell from the texture the icon draws (manual `displayIcon`,
or the trigger `iconSource` points at), mapped through `SpellIcon` → the
spells that use it, narrowed to the ones the guide's class can cast (same
tie-breaks as above). Fall back to today's first-trigger ID only when the
texture maps to nothing; say so on stderr. The aura triggers stay as the
line's conditions.

### 3. Generated guides read back (parked)

> Parked 2026-11-21: the owner doesn't want work on generated guides
> (wowsims handoff, "Direction"). Build parts 1–2 only.


When a guide's custom code holds `aura_env.priority = { … }` (the shape
`from-apl` writes; see CONTRIBUTING, "Generated guides"), parse it back into
an APL: each `{spellId, function() return … end}` → a `castSpell` with its
condition. `from-apl` writes only a known set of condition shapes, so the
parser covers those and switches a line off when it meets anything else
(the owner edits these by hand). Round-trip test: `from-apl` → `to-apl`
gives back the preset's castable lines.

## Constraints

- `to-apl`'s rule stays: a line that lost a deciding condition is imported
  switched off rather than widened. Resolving a name turns a line back on;
  failing to resolve leaves it off.
- Stdlib only. Without `--client-data` / the cache, `to-apl` works as today
  and says once on stderr that names and textures weren't resolved.
- TDD in `tests/test_wa.py`: a known aura name → its ID, an ambiguous name →
  listed on stderr, a Plague Strike texture → Plague Strike (not Blood
  Plague), and the `from-apl` round trip. The DBC reader gets one check on a
  tiny hand-built WDBC; the MPQ reader is checked against the real client
  when present and skipped when not.

## Acceptance criteria

- [ ] `to-apl` resolves aura names through Spell.dbc; unresolved ones stay switched off
- [ ] A line's cast spell comes from the icon's texture; `fonsas_dk` and nispodzianka no longer cast auras
- [ ] Ambiguous picks are listed on stderr; IDs wowsims doesn't know are switched off and listed
- [ ] The hidden-line count across all guides drops; report before/after in the commit
- [ ] `wa.py sim` on `kira_unholy` with the owner's unholy export simulates more than Horn of Winter
- [ ] CONTRIBUTING section 4 says where the client data comes from
- [ ] All `tests/*.lua` and `tests/*.py` pass
