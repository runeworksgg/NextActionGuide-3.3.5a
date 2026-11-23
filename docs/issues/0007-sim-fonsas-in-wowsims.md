# 0007 — Sim the Fonsas frost guide in wowsims, against the ideal rotation

**Type:** AFK build in phases, HITL sign-off · **Status:** open · opened 2026-11-21

## Why

The owner wants to know how close a real guide gets to wowsims' ideal play:
put Fonsas' frost guide through the sim and compare its DPS with the preset
rotation (`frost_bl_pesti`, 10416 dps on the owner's gear, wotlk5 build).
`to-apl` can't do it: Fonsas decides everything in custom Lua, so it
translates to auto-attacks (1704). wowsims is the yardstick, not something to
tune (wowsims handoff, "Direction").

## The bigger goal: an agent tuning loop

Tuning a guide today means edit → `/reload` → play → judge by feel. If the
sim runs the guide's *own Lua* and plays like the owner does, an agent can
do the loop alone: edit a guide (its author options first, then its code),
sim it, keep what raises DPS beyond noise, and hand the owner only the
winner to playtest. That only works if **sim and game agree** about a
guide, so fidelity is the core requirement, not a detail:

- **Same decisions:** replaying `/naglog` states through the sim-side Lua
  gives the icons the game showed (phase 0).
- **Same pace:** the sim presses instantly; the owner doesn't. Model the
  player's delay, calibrated from traces. First measurement (Fonsas trace,
  2026-11-21, 36 GCD casts): mean gap between GCD casts **1.57 s** against
  a 1.5 s GCD, so ~0.07 s per GCD (Fonsas' own `reaction` option defaults to
  50 ms). That alone is ~4.5% fewer GCD actions than the sim.
- **Same result:** in-game dummy DPS for a guide close to its sim DPS on the
  same gear. Source: **Recount**, already installed; its per-character
  SavedVariables (`WTF/Account/<ACCOUNT>/<realm>/<character>/
  SavedVariables/Recount.lua`, `RecountPerCharDB.combatants.<name>.Fights.
  CurrentFightData` / `LastFightData`, `.Attacks[spell] = {amount, count}`;
  the pet is its own combatant, `Risen Ghoul <character>`) give per-spell damage
  and hit counts per fight. No `/naglog` change needed.
- **Matched conditions:** the sim must model the solo dummy fight, not a
  raid. First comparison (2026-11-21, Fonsas fight, 60.6 s): Recount 279,516
  + ghoul 13,024 ≈ **4,800 dps**. The owner's frost export sims 10,416 with
  raid buffs and debuffs, 7,891 solo, 7,160 also without Kings/Might, but the
  export is a **2H** set (Caress of Insanity) while the fight was dual wield
  (79 melee hits), so a current gear export is needed before the numbers
  mean anything. The dummy's armor and level on wotlk5 are unknown; the per-
  hit damage of white hits (Recount vs sim) can calibrate it.
- **Matched, second try** (2026-11-21): the character from `/nagprobe`
  (gear, glyphs, talents, Orc, Engineering/Enchanting, Blood Presence) in
  `scratch/dk_frost_namo.json`: the preset solo, no Army or potion, 65 s.
  The neck (3896) and trinket (3889) enchants aren't in the sim's database
  and were left out. Sim **5,145 + ghoul 256**; the second Fonsas fight (64.9
  s active) Recount **4,283 + ghoul 239**. Per hit the two agree (white swing
  858 vs 826, disease ticks within 8%, Obliterate and Frost Strike within
  sample noise), so dummy and gear are calibrated. The gap is actions: 12
  Obliterates in both fights against the sim's 15.2 per 65 s, about 35k of
  the 56k difference. Fonsas plus the player wastes ~5 runes a minute; the
  sim-side Fonsas with human pace has to reproduce that.

Fonsas is the first guide because its decision is one variable. A second
guide (generated or another author's) would need the generic part: WeakAuras
custom-trigger emulation and "which icon is shown" as the decision.

## What makes it feasible

Measured on `auras/fonsas_dk.lua`:

- The whole frost brain is one aura, **"Rotation manager - frost"**: ~2600
  lines of Lua (init + 9 custom event triggers), no other aura decides.
- Its decision is one variable, `aura_env.nextAction`:
  `OB FS PES BS HB IT PS HOW RD BT_full clear`. The ~100 icons only display
  it (they listen to `WeakAuras.ScanEvents("fonsas_action", …)`).
- Its triggers: `PLAYER_TARGET_CHANGED, PLAYER_AURAS_CHANGED,
  WA_FONSAS_THROTTLER` / `RUNE_POWER_UPDATE` / `UNIT_SPELLCAST_SUCCEEDED:player`
  / `fonsas_action` / `ENCOUNTER_START|END` / talent and gear changes.
- Its API surface is small: `GetRuneType` (64 calls), `GetTime`, `UnitPower`,
  `GetSpellCooldown`, `GetTalentInfo`, `UnitAura`, `GetCombatRatingBonus`,
  `GetHitModifier`, `GetExpertise`, `IsEquippedItem`, `GetGlyphSocketInfo`,
  `UnitHealth(Max)`, `UnitGUID`, `UnitCanAttack`, `UnitAffectingCombat`,
  `GetRuneCooldown`; WeakAuras: `ScanEvents` (361), `WatchGCD`,
  `CalculatedGcdDuration`, `CheckRange`, `IsClassicEra`.
- wowsims already has the hook: the APL action `customRotation` (no proto
  fields) calls `agent.ExecuteCustomRotation(sim)`
  (`sim/core/apl_actions_misc.go:166`). The DPS DK doesn't implement it yet,
  so no proto regeneration is needed.

## Where the code lives

The sim source is the owner's wotlk5-patched fork at
`wow-sim-wotlk` (a local checkout) (another repo; `wowsim/wowsimcli`
here is built from it). The Go change lives there; this repo gets the
driver in `tools/wa.py` and the docs. Other contributors would need the same
patch on their checkout (CONTRIBUTING section 4): keep it one self-contained
file plus a few hook lines, so it applies to stock wowsims too.

## Phases

### 0. Spike: Fonsas outside WoW (plain `lua`, no Go)

Run the rotation manager's init and triggers under a mocked 3.3.5a API, the
way `tests/test_wa.py` runs the engine, with the import patches applied
(`patches/fonsas.lua`, `patches/classic.lua`). Script a few states and check
that `nextAction` changes sensibly. Output: the list of API calls and events
it really needs at runtime, and anything that blocks (e.g. a global it
expects). **Stop and report before phase 1.**

**Validation data already exists:** the owner's `/naglog` trace of a fight
following Fonsas (wowsims handoff, "First trace") logs, at every icon change
and cast, the runes, runic power, diseases and buffs, and which Fonsas icon
showed. It was overwritten by later fights (`/naglog clear`): ask the owner
for a fresh one, following Fonsas. Feeding
those states to the harness and matching its `nextAction` with the icons shown
in game tests the emulation, not the sim.

### 1. Lua inside the sim

- Embed a Lua 5.1 VM in Go: `github.com/yuin/gopher-lua` (pure Go, 5.1, no
  cgo). Needs network once for `go get`; ask before adding the dependency
  to the fork.
- `sim/deathknight/dps/fonsas.go`: `ExecuteCustomRotation` runs the Lua, reads
  `nextAction`, casts the mapped spell if castable, else waits (schedule the
  next check, e.g. on rune regen or the GCD end).
- Fake API backed by sim state: `GetTime` = sim time; runes, runic power,
  spell and GCD cooldowns (61304) from the DK; `UnitAura` over the sim's
  auras, names from `assets/db_inputs/wowhead_spell_tooltips.csv`;
  talents/glyphs/gear from the player proto; stats from the character.
- Events: `UNIT_SPELLCAST_SUCCEEDED` (3.3.5a payload, as patched),
  `RUNE_POWER_UPDATE` on rune spend/regen, `PLAYER_AURAS_CHANGED`,
  `WA_FONSAS_THROTTLER` on a timer (find its period in the guide),
  `ScanEvents` dispatched to the triggers that listen.
- Rotation JSON: the preset's prepull, `customRotation`, and nothing else.

### 2. Cooldowns

Fonsas signals off-GCD cooldowns (Unbreakable Armor, Blood Tap, ERW, racials,
trinkets) through other `ScanEvents` (`fonsas_UA_PES`, `fonsas_ERWfrost`, …)
read by their own icons. Phase 1 can leave them to the preset's cooldown
lines (say so in the report); phase 2 reads Fonsas' signals so the whole run
is Fonsas.

### 2b. Human pace

A delay before each GCD action (start: 0.07 s, the measured mean; later per
spell or a distribution from traces), as a sim option of the bridge, so a
guide is tuned for the owner, not a robot.

### 3. Driver

`python3 tools/wa.py sim fonsas_dk settings.json --lua` (or a `fonsas`
subcommand): builds the rotation, runs wowsimcli, prints Fonsas vs the
preset. Fonsas' `config.reaction` keeps its 50 ms default; the bridge's human pace
(2b) is reported with the result.

## Risks

- Emulation errors read as "Fonsas is worse". Phase 0's trace replay is the
  guard; keep a debug log of `nextAction` per decision to compare with
  `/naglog`.
- Event order and timing (rune regen ticks, the throttler) may matter to
  Fonsas' rune bookkeeping (`aura_env.runes[i].when`).
- The fork differs from stock wowsims; numbers are the wotlk5 build's.

## Acceptance criteria

- [ ] Phase 0 report: Fonsas runs under the mocked API; its decisions on the logged states match the in-game icons, mismatches explained
- [ ] `wa.py` prints Fonsas' DPS next to the preset's on the owner's frost export
- [ ] A debug run's Fonsas decisions look like the in-game trace (owner sign-off)
- [ ] Tests pin the Lua side (mocked API) and the action mapping
- [ ] Sim DPS with human pace within a few % of in-game dummy DPS (Recount) on the same gear, solo conditions

## Phase 0 report (2026-11-21)

**Done:** `tests/fonsas_harness.lua` loads "Rotation manager - frost" the way
`/nagimport` installs it (decoded by `add_guide.decode`, then
`NAG_ImportPatch.apply`), runs the patched init and all 9 custom triggers in a
WeakAuras-like sandbox (`load` with an env whose `aura_env` is the aura's
own, falling through to a fake 3.3.5a `_G`), and reads the decision as the
last `fonsas_action` it scanned, i.e. which icon the game shows. Config is
the export's own (`hitRating 9`, `RDencounter true`, `reaction 50`).

- `lua tests/fonsas_harness.lua [NextActionGuide.lua] [--hit N] [--exp N] [--phase S] [--reaction MS] [-v]`
  replays every Boss Training Dummy fight of a `/naglog` file (default: the
  owner's share) and prints the match, the misses, the API calls and events.
- `lua tests/test_fonsas.lua` pins 9 scripted states (IT, HOW, PS, OB, BS,
  FS, HB, PES out of / in combat), FSRP = 40, trigger 3 recognising casts by
  name, and that no undefined global but `pesDrop` is read.

Nothing in Fonsas needed a 5.1 shim under Lua 5.5 (no `unpack`, `setfenv`,
`loadstring`, `#` on holes); only the harness uses 5.2+ `load(..., env)`.

### Match with the game (both fights, 132 s)

| measure | result |
| --- | --- |
| same icon, share of combat time | **90%** (90 / 90 per fight) |
| game's icon changes the harness also makes within ±0.3 s | **55 / 58** (27/27, 28/31) |
| strict per log line | 201 / 288 (lines cluster at icon changes, so a 0.1 s offset costs a whole group) |

Robust to the throttler: 90.0–90.9% for phases 0, 0.05, 0.1, 0.15 s and a
0.217 s period. Every divergence is about *when* to switch between two
suggestions the game also showed around that moment, not a suggestion the
game never made.

**Mismatches and causes.**

1. *Knife-edge thresholds fed by data the log rounds or lacks* (f1 11.8–13.3
   and 21.4–23.0 harness FS vs game OB; f2 49.8–51.2 BS vs OB; f2 18.0–19.6 FS
   vs PES). Fonsas waits for Obliterate only while
   `max(obWhen, tolerance) <= fixedGCD + 2*reaction`; the harness missed it by
   0.01–0.18 s (1.70 vs 1.60, 1.70 vs 1.69, 1.83 vs 1.65). Its inputs are the
   runes' `when` (the log has only ready / not ready, at 0.1 s) and
   `gcdReactionNormalized`, Fonsas' own running mean of the player's delay
   after each GCD, measured from cast times the log rounds to 0.1 s. Shifting
   every rune `when` by −0.1 s fixes f2 49.8 (56/58); the reaction floor
   (`--reaction`) at 75 ms gives 56/58, at 100 ms 57/58 and 93% of the time.
   Missing log info, not an emulation gap.
2. *State arrives when it is logged* (0.2 s blips at f2 4.2, 33.8): a proc or
   a disease refresh is known to the harness at the line that shows it; the
   game's throttler saw it up to a tick earlier.
3. *Unexplained, after the fight* (f2 61.6–63.2, game PS, harness BS then IT):
   the diseases had dropped at 59.5 and the owner had stopped. The game's PS
   needs Fonsas' `runes[2].when` ≥ ~60 although the log shows that death rune
   ready since 48.0. Either the client fires a `RUNE_POWER_UPDATE(2, false)`
   the harness doesn't (on 3.3.5a the 2nd argument is likely FrameXML's
   `isEnergize`, not "usable"; `/nagrunes watch` would tell) or
   `GetRuneCooldown` of a ready rune returns a future end. Doesn't touch the
   rotation itself.

**Rune model the log implies.** Pass 1 rebuilds each spend from the line where
a rune goes lower case (always a cast line) and returns it 10 s later unless a
line shows it earlier. Every first spend after idling out of combat fits
exactly 10 s (9 cases, tightest bound 9.9–10.0 s: no haste scaling, no idle
credit); 32 later in-combat rune
returns came 0.3–2.2 s early with no Blood Tap or ERW to explain it: a grace
mechanic Fonsas encodes as its −2.45 s clamp and `obTimer = 2.45 + cd`, whose
exact rule this log can't pin. The next trace would settle it, and remove
mismatch class 1, if `/naglog` wrote each rune's `GetRuneCooldown`
start+duration and cast times at 0.01 s.

**Assumptions** (not in the log): Horn of Winter up all fight (2 min buffs
aren't logged; the HOW icon never showed, which the code would after 25 s
without it); `desyncFlag` off (hit from rating unknown; `--hit 12` turns it on
and fits worse: 88%, 54/58); dummy at full health (TTD 8888); pull = Icy Touch
at −0.05 s.

### What Fonsas really hits at runtime (one 72 s fight)

**Events:** `WA_FONSAS_THROTTLER` (trigger 1 and 9, 509×: a 0.2 s
`C_Timer.NewTicker` in the separate "Fonsas Throttler - By Foji" aura),
`RUNE_POWER_UPDATE` (trigger 2, 66×), `UNIT_SPELLCAST_SUCCEEDED:player`
(trigger 3, 42×), `fonsas_action` (trigger 4, from trigger 1 on every change),
`PLAYER_TARGET_CHANGED` (trigger 1 and 5, once). Never on 3.3.5a:
`PLAYER_AURAS_CHANGED` (gone since 3.0, so trigger 1 runs only on the
throttler), `ENCOUNTER_START/END` (5.x; `encounter` stays false),
`PLAYER_TALENT_UPDATE` / `UNIT_INVENTORY_CHANGED` (respec or gear only).

**API calls:** `GetTime` 8.7k, `UnitAura` 15k (buffs and debuffs walked 3×
per tick), `UnitExists` 5.6k / `UnitCanAttack` 5.4k (trigger 9 sweeps
focus/target/mouseover/nameplate1-40 every `fixedGCD/2`), `GetRuneType` 5.3k,
`GetSpellCooldown` 1.4k (61304, 47568, 46584, 57330; 51271 and 45529 in init),
`UnitAffectingCombat` 510, `UnitPower` 274, `UnitGUID` 256, `UnitHealth(Max)`
128, `GetRuneCooldown` 33 (spends only), `NAG_335_SpellID` 42,
`GetGlyphSocketInfo` 6, `GetTalentInfo` 3, `IsEquippedItem` 20 (T9 check),
`GetCombatRatingBonus`, `GetHitModifier`, `GetExpertise` once each;
WeakAuras `ScanEvents` 10.6k, `WatchGCD`, `CalculatedGcdDuration`,
`IsClassicEra` once each. `CheckRange` runs only for an attackable nameplate
(the harness has none; in game the dummy's own plate counts as one mob).

### Blockers and traps for phase 1

- **Globals beyond the API:** `CR_HIT_MELEE` (6), `NAG_335_SpellID` (Shims;
  patched trigger 3 asks it for the cast's ID by name: OB 51425, PES 50842,
  BS 49930, IT 49909, PS 49921, HoW 57623, UA 51271, BT 45529, ERW 47568,
  Army 42650), `GetHitModifier` (Shims, 0). `pesDrop` is read but never set
  (a trigger-1 local used out of scope): nil, harmless.
- **3.3.5a return shapes decide behaviour:** `UnitAura` with rank in slot 2
  (the import wrapper drops it); `GetGlyphSocketInfo` with no tooltip index,
  so Fonsas reads the icon as the glyph ID and **FSRP stays 40** despite
  Glyph of Frost Strike (latent port bug; the sim must reproduce it to match
  the game, or both get fixed together); `GetTalentInfo(3,5)` is Morbidity
  here, so `subUH` is false.
- **Rune `when` bookkeeping:** set only at a spend (from `GetRuneCooldown`
  start+duration at that moment) and at ERW (trigger 3). A Blood Tap'd rune
  keeps its old `when`, so Fonsas treats it as recharging. The fake
  `GetRuneCooldown` must return the sim's real ready time *including* its
  rune grace, or the OB-wait thresholds above flip.
- **Reaction feeds back:** `reactionTimeNew = max(config.reaction,
  gcdReactionNormalized)`, the latter from `GetSpellCooldown(61304)` start at
  each cast. The human pace of phase 2b therefore changes Fonsas' own
  decisions, as in game. Quirk: an off-GCD cast while no GCD runs counts as a
  0.01 s reaction.
- **Timing:** 0.2 s throttle (phase doesn't matter); TTD sampling every
  `fixedGCD/2` (dummy at 100% → 8888, keep it so for the dummy fight).
- **Cost:** ~300 trigger-1 runs per minute, each ~30 `UnitAura` calls and ~20
  `ScanEvents`. For gopher-lua, run trigger 1 on the sim's own decision points
  plus a 0.2 s ticker only while waiting, and make `ScanEvents` a table write
  for everything but `fonsas_action`.

### What phase 1's fake API must provide

`GetTime`; `GetRuneType(1..6)`; `GetRuneCooldown(i)` = start, duration, ready
with start+duration the true ready time; `UnitPower("player")` (runic power);
`UnitAura(unit, i, filter)` in 3.3.5a order for `target` + `PLAYER|HARMFUL`
(Frost Fever, Blood Plague) and `player` + `HELPFUL` (Killing Machine,
Freezing Fog, Unbreakable Armor, Blood Tap, Horn of Winter, optionally Speed,
Unholy Might, Strength of Earth); `GetSpellCooldown(id)` for 61304 (GCD),
47568, 46584, 51271, 45529, 57330 with the GCD folded into on-GCD spells;
`UnitAffectingCombat`; `UnitExists`/`UnitCanAttack`/`UnitGUID` true only for
`target`; `UnitHealth(Max)`; `GetTalentInfo`, `GetGlyphSocketInfo`,
`IsEquippedItem`, `GetCombatRatingBonus`, `GetExpertise`, `GetHitModifier`
(0), `CR_HIT_MELEE`; `NAG_335_SpellID(name)`; `WeakAuras.ScanEvents` (dispatch
`fonsas_action` and `WA_FONSAS_THROTTLER` to the manager, record the rest),
`WatchGCD`, `CalculatedGcdDuration` (1.5), `CheckRange`, `IsClassicEra`
(true). Events: `RUNE_POWER_UPDATE(i, false)` at each spend (ready events
change nothing: trigger 1 recomputes cd from `when`),
`UNIT_SPELLCAST_SUCCEEDED("player", name, rank)` after the rune spend, the
0.2 s throttler, `PLAYER_TARGET_CHANGED` once. Init runs before the pull with
every cooldown ready. Phase 2's signals are already scanned and recorded:
`fonsas_UA`, `fonsas_UA_full`, `fonsas_UA_PES`, `fonsas_ERW_frost`,
`fonsas_ERW_PLUS`, `fonsas_BT_full_new`, `fonsas_CANCEL_BT`, `fonsas_RD2`.

### Follow-ups (2026-11-21, after the report)

- **Glyph fixed for every guide.** `NAG_335_GlyphSocketInfo` (in
  `patches/classic.lua`) gives Wrath Classic's slot 4: the glyph's rune as a
  FileDataID (`UI-Glyph-Rune-12` → 237635) instead of this client's texture
  path. `NAG_Classic.apply` points every `GetGlyphSocketInfo(` in a guide at
  it; `patches/fonsas.lua` does the same for the frost manager. FSRP is now 32
  with Glyph of Frost Strike. The replay drops to 89%, 54/58: the logged
  fights ran the old FSRP 40. To check on the client: `/nagimport` Fonsas
  again, `/nagprobe`, and read `probe glyph socket 1` (slot 4 should be a
  `UI-Glyph-Rune-N` path) and `probe glyph shim 1` (237635). Confirmed on
  the owner's client the same day: `1, 1, 58647,
  Interface\Spellbook\UI-Glyph-Rune-12` raw, `237635` through the shim, and
  the re-imported frost manager calls the shim.
- **The early runes are rune grace.** A rune spent t s after it came back
  regenerates min(t, 2.5) s faster; a rune that was full out of combat gets
  none. The log fits: runes that sat ready 2.5 s or more came back after
  7.8–7.9 s (7.5 plus the log's lag in spotting a ready rune), the opener's
  in exactly 10 s. wowsims models the same rule (`CurrentRuneGrace` in
  `sim/core/runic_power.go`, none for pre-pull spends), so phase 1's
  `GetRuneCooldown` reads the sim's regen times and models nothing itself.
- Phase 1 is issue 0008.
- **Third fight** (2026-11-21, first with the glyph fix, 60.9 s; owner's own
  opener macro, then Fonsas; Blood Fury and Hyperspeed forgotten): Recount
  260,635 + ghoul ~13.4k ≈ **4,270 + 220**, level with fight 2. 11 OB, 12 FS
  (now at 32 RP), 3 BS, 4 PES, no Howling Blast (0 Rime procs, 2 in each
  earlier fight). Replay 86%, 25/29; the misses are the same classes (OB-wait
  knife edge, end-of-fight PS). RP sat at 125+ for 8 s (9 and 11 s before):
  Fonsas keeps OB over FS at the cap (6.5–9.2 s, 14.4–16.8 s), a tuning
  question for the sim loop.

## Phase 2b report: human pace (2026-11-21)

**Done.** `wa.py pace` measures the owner's pace from `/naglog` fights;
`wa.py sim fonsas_dk settings.json --lua --pace <ms | file>` makes the sim's
Fonsas press that late. The delay comes from the logs, not from fitting DPS.

```
python3 tools/wa.py pace [NextActionGuide.lua] [--out scratch/pace_namo.txt] [-v]
python3 tools/wa.py sim fonsas_dk scratch/dk_frost_namo.json --lua --pace scratch/pace_namo.txt
python3 tools/wa.py sim fonsas_dk scratch/dk_frost_namo.json --lua --pace 112   # constant mean
```

### What is measured

For each GCD press, the delay from "could have pressed" to the cast line.
"Could have pressed" is the latest of three times:

- **The GCD's end.** The previous GCD cast + 1.5 s after a strike. After a
  spell (Pestilence, Howling Blast, Raise Dead, Icy Touch), spell haste
  shortens it: haste from rating as `/nagprobe` reads it (10.2%), and
  Hyperspeed when its buff is in the line. wowsims does the same. The logs
  show it: after a spell the next press came 1.2–1.4 s later in 11 of 19
  cases; after a strike, never under 1.5 s. With a flat 1.5 s, 10 delays came out negative
  (down to −0.3 s); with the spell GCD, only 2 do (−0.03, −0.06), which is
  rounding.
- **The icon.** A Fonsas icon (name ending in a number) with the cast's
  texture is showing. An icon hidden in the same 0.1 s as the cast still
  counts: the RD and UA icons hide as their cooldown starts, one poll before
  the cast line.
- **The runes.** The runes the cast spent are back. A rune returns 10 s after
  its spend, minus the time it sat ready, up to 2.5 s (rune grace). A rune
  full since before the pull gets no grace. A line showing it back sooner
  (Blood Tap, ERW) wins. If another rune of the same letter was ready
  earlier, its time counts instead.

**Excluded:**

- **The opener**, every cast up to and including the first Pestilence (the
  owner's macro): 10 casts.
- **3 off-icon casts.** These are Frost Strikes pressed while Fonsas showed
  something else (f1 27.9 and 34.3, f3 10.7): the owner's choice, not a
  reaction to an icon.
- **1 fumble over 1 s.** f3 13.8, Blood Strike, 1.6 s after it could have
  been pressed, while "CANCEL BT" also showed.

### The owner's pace (3 fights, 89 GCD presses, logged at 0.1 s)

| mean | stdev | p10 | p25 | median | p75 | p90 | min | max |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **0.112 s** | 0.084 | 0.00 | 0.07 | 0.10 | 0.20 | 0.20 | −0.06 | 0.40 |

The per-fight means are 0.10, 0.11 and 0.12 s, so the owner's pace stayed
the same across the three fights. 86 of 89 presses were bound by the GCD and 3
by the runes: the owner presses within 0.1–0.2 s of the GCD.
The longer gaps between casts in game are Fonsas waiting for runes, which
the sim already models, plus this delay.

**Off-GCD cooldowns**, where the logs allow:

- **ERW**, 3 presses outside the opener: 0.4, 0.1 and 0.2 s after the GCD
  cast just before it, but 1.6–1.8 s after its icon showed. The owner
  finishes the GCD press, then hits ERW.
- **UA, Blood Fury and gloves** show up only in the opener, 0.3–1.1 s after
  the previous GCD cast.

These are not modelled; the cooldowns stay on the preset's lines.

### How the sim uses it

`FONSAS_PACE` (in `fonsas.go`) holds a delay in ms or a file of delays.
`wa.py pace --out` writes the kept delays with negatives as 0, mean 0.113 s.
When Fonsas first shows a spell that can be cast with the GCD free, the
player's press is due after a delay:

- **From a file:** one of the file's delays, picked with the sim's RNG, so
  runs stay seeded.
- **From a number:** that delay, the same every time.

At the press, the sim casts whatever Fonsas shows by then. If Fonsas shows
nothing castable at the press, the next castable spell starts a new delay.
The pull is not delayed.

Fonsas' own reaction measurement (`gcdReactionNormalized`, from the GCD start
of each cast) sees the delay and shifts its decisions, as in game. Without
`FONSAS_PACE`, or with `--pace 0`, the sim plays exactly as before: 4,766.

**Round trip:** `wa.py pace` run on the sim's own `/naglog` (500 fights)
measures 0.104 s with the pace file and −0.004 s without it.

### Result (owner's character, solo dummy, 65 s, dps without ghoul)

| | dps | OB | OB per active min | mean GCD gap | RP 125+ |
| --- | --- | --- | --- | --- | --- |
| preset, 3000 it | 5,145 | | | | |
| Fonsas, no pace, 3000 it | 4,766 | | | | |
| Fonsas, no pace, 500 fights | 4,764 (sd 226) | 14.0 | 13.1 | 1.50 s | 4.8 s |
| **Fonsas, pace file, 3000 it** | **4,607** | 13.9 | | | |
| **Fonsas, pace file, 500 fights** | **4,563** (sd 220; p10 4,274, p90 4,851) | 13.3 | 12.4 | 1.60 s | 3.4 s (p90 7.9) |
| Fonsas, pace 112 ms, 500 fights | 4,571 | 13.3 | 12.5 | 1.60 s | 3.3 s |
| game f1 (60.6 s Recount) | 4,610 | 12 | 12.8 | 1.57 s | 9.0 s |
| game f2 (64.9 s) | 4,283 | 12 | 12.5 | 1.65 s | 11.0 s |
| game f3 (60.9 s) | 4,273 | 11 | 12.3 | 1.68 s | 7.9 s |

How each column is measured:

- **"500 fights"** are 500 one-iteration runs (seeds 1–500), each logged and
  read by `wa.py pace`.
- **OB per active minute** counts the Obliterates up to the last GCD cast.
- **Mean GCD gap** is (last GCD cast − first) / (casts − 1).
- **RP 125+** is the logged RP held at 125+ until the last GCD cast. The
  sim's logs have more lines (`rune N`), so they see it more precisely.

**With pace, the rotation's tempo matches.** The GCD gaps come out at 1.60
against 1.57–1.68 in game. The Obliterate rate is 12.4 per minute against
12.3–12.8. The DPS of 4,563 is 1% under fight 1 and 6–7% over fights 2 and 3,
whose 4,28x sit at the sim's p10. Without pace the sim was 3–11.5% over.

### What still explains the gap to fights 2 and 3

1. **Idle tail.** The owner stopped pressing 4.2 s (f1), 7.5 s (f2) and 7.2
   s (f3) before Recount's fight time ended. The sim presses for the whole
   65 s. GCD spells are 69% of the sim's damage; white hits and diseases are
   31%. A tail of 2.7 / 6.0 / 5.7 s past the last GCD therefore costs about
   3% / 6% / 6.5% of the DPS. Corrected that way, the game comes out at about
   4,750 / 4,580 / 4,570, level with the sim. This is a rough figure: it
   ignores whether diseases and auto attacks kept running in the tail. A
   fair test is a fight where the owner presses until Recount stops.
2. **RP waste.** The game held RP at 125+ for 8–11 s, against 3.4 s in the
   sim (p90 7.9 s).
   - f1 and f2 ran FS at 40 RP (before the glyph fix); the sim runs 32.
   - f3 kept OB over FS at the cap; 0007's follow-ups note the same.
   - The sim's Fonsas has the same rule, so the rest is luck or a
     difference in RP income. Still open.
3. **Proc luck, and forgotten cooldowns in f3.** f3 had no Rime procs and no
   Blood Fury or gloves. Each game fight is one sample; the sim's spread per
   fight is sd 220, p10–p90 4,274–4,851.
4. **Raise Dead.** In game RD costs one GCD of ~36; the sim never casts it
   (ghoul excluded on both sides). That gives the sim about 1 extra press.
5. **Starting runic power in the sim's multi-iteration runs** (a sim
   finding, not fixed). wowsims never resets runic power between iterations
   (`runicPowerBar.reset` resets runes only). Every iteration after the
   first starts with the previous fight's leftover RP:
   - before the prepull Horn of Winter: about 50 RP for the preset and for
     unpaced Fonsas, about 70 RP for paced Fonsas;
   - in game the owner pulls at 0–7 RP.

   With pace this costs 44 dps: 4,607 at 3000 iterations against 4,563 for
   fresh one-iteration fights. Without pace both give 4,766, so the error
   doesn't show there. It also moves the iteration-to-iteration RNG check:
   iteration n of seed s no longer always equals iteration n−1 of seed s+1.
   Fixing it moves the preset's 5,145, so it was left for the owner to decide.

   **Fixed** (owner's call, same day): `reset` sets RP back to the
   configured starting value. The preset stays at 5,145 on
   `dk_frost_namo.json`; Fonsas goes 4,766 → 4,755 unpaced and 4,607 →
   **4,566** paced, matching the fresh-fight 4,563. The fork's TestFrost,
   TestFrostUH and TestUnholy baselines were refreshed for it; TestBlood and
   TestBloodTank were already failing and were left alone.

**Run time.** 3000 iterations with pace take 3.4 ms per iteration (10.5 s),
against 2.9 ms without.

### Tests

- `go test --tags=with_db ./sim/deathknight/dps -run Fonsas`: `TestFonsasPace`
  checks that the first Obliterate after the pull comes exactly the drawn
  delay late, both for a constant (300 ms) and for a file of samples. It
  also checks file parsing, with comments, commas and negatives read as 0.
- `python3 tests/test_wa.py`: a hand-made `/naglog` fight pins the pace
  measurement. The fight has one press bound by each of GCD, runes and icon,
  the spell-hasted GCD after Pestilence, the opener, an off-icon cast, a
  fumble, an ERW press, the fight stats and the `--out` file.
