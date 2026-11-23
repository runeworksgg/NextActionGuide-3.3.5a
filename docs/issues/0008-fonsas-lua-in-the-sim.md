# 0008 — Run Fonsas' frost Lua inside wowsims (0007 phase 1)

**Type:** AFK build, HITL sign-off · **Status:** open · opened 2026-11-21

## Why

Issue 0007's goal: an agent tunes a real guide by simming it, so the sim
has to run the guide's own Lua and play like the owner. Phase 0 showed the
Lua runs outside WoW and picks the game's icon 90% of the time (0007, "Phase
0 report"). Next: the same Lua deciding what the sim casts.

Targets, owner's character, solo dummy, 65 s (`scratch/dk_frost_namo.json`):
the preset sims 5,145 + ghoul 256; the owner following Fonsas does 4,283 +
239 (Recount). Fonsas in the sim should land between, nearer the owner once
human pace (0007 phase 2b) is on.

## Before starting

Ask the owner before adding `github.com/yuin/gopher-lua` (pure Go, Lua 5.1,
needs network once) to the fork at `wow-sim-wotlk` (a local checkout).

## What to build

- `sim/deathknight/dps/fonsas.go` in the fork: the DPS DK's
  `ExecuteCustomRotation` (hook: the APL action `customRotation`,
  `sim/core/apl_actions_misc.go:166`) runs the frost manager and casts the
  spell its last `fonsas_action` names (OB FS PES BS HB IT PS HOW RD; `clear`
  = wait), else waits for the next rune regen, GCD end or 0.2 s tick. Keep it
  one file plus hook lines, so the patch applies to stock wowsims too.
- The Lua it runs: the frost manager exactly as `/nagimport` installs it
  (decoded and patched, as `tests/fonsas_harness.lua` builds it), handed to
  the sim as a file, not compiled in. A `wa.py` helper writes that file.
- The fake API and events: the list in 0007 "What phase 1's fake API must
  provide", backed by sim state. Take the harness's mocks as the reference
  for return shapes (3.3.5a order, `NAG_335_GlyphSocketInfo`, `NAG_335_SpellID`).
  `GetRuneCooldown` returns the sim's real ready time, rune grace included.
- Cooldowns (UA, BT, ERW, racials, trinkets) stay on the preset's APL lines
  for now (0007 phase 2); say so in the output.
- Driver: `python3 tools/wa.py sim fonsas_dk settings.json --lua` prints
  Fonsas' DPS next to the preset's, both from wowsimcli.
- A debug mode that logs each decision in `/naglog`'s line format, so a sim
  fight reads like a game fight and can go through the harness.

## Constraints

- No change to the guide's Lua beyond the import patches; a gap in the sim
  side is fixed in the fake API.
- No human pace yet (0007 phase 2b): Fonsas' own `reaction` 50 ms only.
- Cost: run trigger 1 at the sim's decision points, not every 0.2 s of a
  3000-iteration run when nothing changed.

## Acceptance criteria

- [x] Owner OK'd the gopher-lua dependency
- [x] `wa.py sim fonsas_dk scratch/dk_frost_namo.json --lua` prints Fonsas vs preset DPS
- [ ] A debug run's decision log, replayed through `tests/fonsas_harness.lua`'s scorer, matches the sim's own casts (the Lua and the fake API agree)
- [ ] The debug log looks like the owner's `/naglog` fights (owner sign-off)
- [x] A Go test pins the action mapping and one scripted decision
- [ ] All `tests/*.lua` and `tests/*.py` pass; the fork's `go test ./sim/deathknight/...` passes

## Done / how to run (2026-11-21)

```
python3 tools/wa.py sim fonsas_dk scratch/dk_frost_namo.json --lua [--log scratch/fonsas-sim-fight.lua]
lua tests/fonsas_harness.lua scratch/fonsas-sim-fight.lua -v
```

On the owner's character (3000 iterations, seed 1): preset **5,145**, Fonsas'
own Lua **4,766** (−7.4%), in game 4,270–4,500. About 3.5 ms per iteration
(10 s for 3000; the preset alone takes 0.3 s).

**How it works.** `tools/wa.py` writes the frost manager as `/nagimport`
installs it (built by `tests/fonsas_harness.lua`), with the harness's
`NAG_335_SpellID` table and `patches/classic.lua`, to a Lua file; wowsimcli
reads it from `FONSAS_LUA`. The sim fork's `sim/deathknight/dps/fonsas.go`
(plus five hook lines in `dps_deathknight.go` and gopher-lua in `go.mod`) runs
it behind the APL action `customRotation`:

- Fake 3.3.5a API over sim state, in the harness's shapes. `GetRuneCooldown`
  is the sim's own ready time (rune grace included); `GetSpellCooldown(61304)`
  is the GCD of Fonsas' last cast, so its reaction measurement sees the sim's
  real timing; hit and expertise are the character's (10.06% from rating,
  expertise 14: `desyncFlag` stays off, by one point of expertise).
- Events: `RUNE_POWER_UPDATE` for each rune spent or back, then
  `UNIT_SPELLCAST_SUCCEEDED` (name only, as on 3.3.5a) for Fonsas' casts and
  for the APL's (seen by their cooldown, prepull Horn of Winter included).
- The throttler (trigger 1 and 9) runs when the GCD is free, right after each
  cast (the icon for the next GCD, as the game shows it), and every 0.2 s or
  at the next rune while Fonsas waits. Not on every auto attack.
- The decision is the last `fonsas_action` scanned; `clear`, `BT_full` or a
  spell that can't be cast yet means wait.
- Rotation: the preset's prepull and cooldown lines, then `customRotation`.
  A strict sequence keeps only its cooldown steps, held until both diseases
  are up (the preset's disease lines outrank its sequences); ERW also waits
  until no rune is ready. The preset's other GCD lines are dropped.
- `FONSAS_LOG` (`--log`) writes iteration 1 as `/naglog` SavedVariables, plus
  one line kind the game can't log: `rune N` when a rune comes back.

**Debug run vs the harness.** Replaying the sim fight through the harness:
same icon 91% of the time, 27/30 icon changes (the owner's fights: 86–90%).
Misses: Horn of Winter at 5.6 (the harness never sees the prepull HoW), and
the last 2 s. Without the `rune N` lines it was 73%: the log otherwise learns
a rune is back only at its next line, and the OB-wait thresholds flip.

**Next to the owner's fights** (65 s): 15 Obliterate, 16 Frost Strike, 5
Pestilence, 3 Blood Strike, 2 Howling Blast, mean 1.51 s between GCD casts.
Game: 11–12 Obliterate, 12–14 Frost Strike, 1.57–1.68 s. No Raise Dead: in
game it comes from the `RD 2 3` icon (`fonsas_RD2`, phase 2). The preset's
prepull Blood Presence costs a blood rune at the pull that the owner doesn't
spend, and its PES+UA line, left as UA alone, can take a death rune Fonsas
wanted.

**Tests.** `go test --tags=with_db ./sim/deathknight/dps -run Fonsas`
(mapping, scripted decision). `TestBlood` and `TestBloodTank` fail in the fork
with or without this change (identical failures; the wotlk5 patches moved
blood numbers); without `--tags=with_db` no DK test finds its items.
