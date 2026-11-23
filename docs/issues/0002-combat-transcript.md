# 0002 — Combat transcript: what the guide showed, what was pressed

**Type:** HITL (built AFK, accepted in game) · **Status:** done 2026-11-21 (addon 1.3.0, seen in game)

## Why

Judging a guide in game today means the owner remembering, mid-fight, what it
suggested and what went wrong ("it suggested Pestilence at 5 s, then Blood
Strike straight after"; "it let diseases drop"). A transcript written to
SavedVariables lets Claude read the real sequence over the client share
instead of a recollection, and compare a guide's suggestions with what was
cast and with the game state at that moment.

Repo: this one, branch `master`.
Work directly on master. Commit only when asked.

## What to build

`/naglog on|off|clear` in NextActionGuide. **Off by default**: the addon ships
to other players. While on, and only in combat, it appends one line per event
to `NextActionGuideLog`, a SavedVariable:

- **Combat start / end**, with the target's name.
- **A guide icon appears, disappears, or changes texture.** Works for any guide,
  not just generated ones: Fonsas draws ~100 icons, each shown when its
  condition holds ("OB 5", "FS 5", "PES 4"…), while a `wa.py` guide has one
  icon whose texture changes. Log the region id and the texture's file name.
- **A cast lands** (`UNIT_SPELLCAST_SUCCEEDED`, player): spell name and texture
  file name, so suggestions and casts can be matched by texture.
- Each line carries the state that decides a rotation: seconds since combat
  start, power, the player's debuffs on the target with time left, the
  player's short buffs (duration <= 30 s: Killing Machine, Rime/Freezing Fog),
  and for a DK the six runes (type letter B/U/F/D, upper case if ready).

Lines are plain strings, so the SavedVariables file reads as a transcript:

```
12.4 show "Test Frost (wowsims) - next" spell_deathknight_empowerruneblade2 | rp 45 runes BBuuFf | tgt Frost Fever 8.2, Blood Plague 9.0 | me Killing Machine 9.5
12.6 cast Obliterate spell_deathknight_classicon | rp 60 runes BBuuff | ...
```

### Finding the icons

- `Private.regions` is not public. Enumerate `WeakAurasSaved.displays`
  (id → data), keep `regionType == "icon"`, and get each frame with
  `WeakAuras.GetRegion(id)` (`WeakAuras.lua:3360`); the texture is
  `region.icon:GetTexture()` (`RegionTypes/Icon.lua:303`). Rescan the id list
  on combat start, not every frame.
- Poll visibility and texture on a throttled OnUpdate (~0.05 s), in combat
  only, and log changes only.
- ponytail: every visible WA icon is logged, not just guides; filter when
  reading. Clones (`cloneId`) are ignored unless a guide turns out to use them.

### Probes

Claude also needs to check API assumptions in game without the owner playing
(see "Engine assumptions" in `docs/handoff/2026-11-21-01-wowsims-guide-tooling.md`).
`/reload` re-reads existing `.lua` files but not the `.toc`, so the probe file
ships in the same `.toc` change as `Log.lua` and later probes need only `/reload`.

- New file `NextActionGuide/Probe.lua`: a list of `{name, fn}` that Claude edits
  over the share. Ships empty or near-empty; nothing runs at load.
- `/nagprobe` runs every probe and appends `probe <name> = <result>` lines to
  `NextActionGuideLog`, regardless of `/naglog on|off`. Wrap each `fn` in
  `pcall` so one failing probe logs its error and the rest still run
  (debug-only path, so the engine's no-pcall rule doesn't apply).
- Round trip: Claude edits `Probe.lua` → owner `/reload`, `/nagprobe` (in the
  right state: combat, runes spent…), `/reload` → Claude reads the file.
- First probes, from the handoff: `GetSpellCooldown` for an unknown spell
  name, `IsUsableSpell(name)`, `UnitPower("player")` with some rage,
  `GetRuneType(1..6)`, and the rune count with a death rune up.

## Constraints

- Plain 3.3.5a API, Lua 5.1, no new library. New files `NextActionGuide/Log.lua`
  and `NextActionGuide/Probe.lua`, listed in the `.toc` after `Import.lua`, plus
  `## SavedVariables: NextActionGuideLog`. A `.toc` change needs a full client
  restart, not `/reload`: say so in the hand-off.
- Cap the log (e.g. the last 20 000 lines) so a forgotten `on` cannot grow the
  file without bound.
- Existing debug commands live in `Shims.lua` (`/nagcast`, `/nagrunes`);
  reuse their payload knowledge (`/nagcast` documents the real
  `UNIT_SPELLCAST_SUCCEEDED` arguments on this client).
- Formatting a line (state → string) is a plain function with a check in a
  `tests/*.lua` file; the frame and polling are verified in game.
- Bump `## Version:` (currently `1.2.1`). Add `/naglog` to the README Commands
  table.

## Reading it

SavedVariables are flushed only on `/reload` or logout. The file is
`<client>/WTF/Account/<ACCOUNT>/SavedVariables/NextActionGuide.lua`
once the share is mounted (see the "Client disk" row in
the owner's notes; ask the owner for the VM's IP).

## Acceptance criteria

- [x] `/naglog on`, a fight on a dummy, `/reload`: the file holds combat start/end,
      icon show/hide/texture lines and cast lines, each with the state above
- [x] Works with Fonsas (many icons) and a `wa.py` guide (one icon, texture changes)
- [x] Nothing is logged out of combat or while off; off is the default
- [x] `/naglog clear` empties it; the cap holds
- [x] `/nagprobe` logs one `probe` line per probe; a probe that errors logs the error and the others still run
- [x] Editing `Probe.lua` and `/reload` (no restart) runs the new probes
- [x] Line formatting has a test; all `tests/*.lua` and `tests/*.py` pass
- [x] `.toc` lists `Log.lua`, `Probe.lua` and the SavedVariable; version bumped; README updated
- [x] In-game check by the owner passes

## Result, 2026-11-21

Built as `NextActionGuide/Log.lua` and `Probe.lua`, pinned by
`tests/test_log.lua`. The owner's first fight (dummy, followed Fonsas, the
generated frost guide loaded beside it) logged 119 lines: Fonsas' many icons
showing and hiding, the generated guide's one icon changing texture, every
cast, and two probe lines. Known gap: an item's use spell (Hyperspeed
Acceleration) logs its texture as `-`, since `GetSpellInfo` by name doesn't
find it.
