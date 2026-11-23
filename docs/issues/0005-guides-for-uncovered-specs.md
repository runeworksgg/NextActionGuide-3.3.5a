# 0005 — Generated guides for specs the catalog lacks

**Type:** AFK build, HITL sign-off per spec · **Status:** parked 2026-11-21 · opened 2026-11-21

> **Parked:** the owner treats wowsims as the ideal-play reference, not a
> source of guides (wowsims handoff, "Direction"). Reopen only if they ask.

## Why

wowsims ships APL presets for specs the catalog has no guide for: Beast
Mastery hunter, Destruction warlock, Arms warrior, Protection warrior,
Protection paladin. `wa.py from-apl` turns a preset into a working guide; the
generated frost DK guide runs in game (worse than Fonsas, but it works). See
`docs/handoff/2026-11-21-01-wowsims-guide-tooling.md` and CONTRIBUTING
sections 4–5.

Repo: this one, branch `master`.
Work directly on master. Commit only when asked.

## What to build

For each spec: `wa.py from-apl` on its wowsims preset, review the stderr
notes, and add it with `tools/add_guide.py` (status `untested`, `checks`
naming what was skipped).

## Blocked by / do after

- ~~The engine step pointer for sequences~~: built; strict sequences run
  whole. Waits on the frost guide's in-game trace confirming it.
- ~~Issue 0002 (combat transcript)~~: done. Judge each generated guide from
  a `/naglog` trace of a fight that follows it.
- Prot specs: the season-2 patched sim exists for tanks
  (`wowsim/check_season2.py`); tank guides need the owner's call on what
  "good" means (threat vs survival) before generating them.

## Acceptance criteria

- [ ] One guide per spec in `auras/`, added through `add_guide.py`, with honest `status`/`checks`
- [ ] Each imports and suggests on a dummy, signed off per spec by the owner
- [ ] All `tests/*.lua` and `tests/*.py` pass
