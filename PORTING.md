# Porting a Wrath Classic WeakAura to 3.3.5a

Every entry below was found the hard way while porting Fonsas' DK guide (see
`patches/fonsas.lua`). Most of them fail **silently**: there is no
Lua error, just an icon that never shows or a suggestion that is never made. So
"no errors in BugSack" proves nothing. Go through this list.

The WeakAuras line numbers are from
[NoM0Re/WeakAuras-WotLK](https://github.com/NoM0Re/WeakAuras-WotLK) 5.21.9.

## Workflow

1. `python3 tools/add_guide.py ... --built classic -- <wago id>` adds the
   guide with `patches/classic.lua` applied, an icon table, and a `checks`
   summary of what is left. Then `python3 tools/extract.py <wago id>` dumps
   every custom Lua snippet to `lua/<aura>/<slot>.lua`; grep that for the APIs
   below.
2. Anything a missing global can fix goes in `Shims.lua`. An aura's sandbox
   falls through to `_G` (`AuraEnvironment.lua:590`), so a global you define is
   visible inside every aura. Define only what is missing, so that a real API
   always wins.
3. Already handled for every Classic guide: talent numbers in load gates and
   Talent Known triggers, exact spell IDs on cooldown triggers,
   `UNIT_POWER_UPDATE`/`UNIT_POWER_FREQUENT`/`PLAYER_EQUIPMENT_CHANGED` in
   custom triggers, `GetGlyphSocketInfo`'s rune icon as a FileDataID
   (`patches/classic.lua`), and numeric icons, `C_Timer`,
   `AuraUtil.FindAura`/`FindAuraByName`, `IsClassicEra` (`Shims.lua`).
   Also `UnitCastingInfo`/`UnitChannelInfo` times and `GetSpellInfo` cast time
   read by slot (`patches/classic.lua`).
4. Anything else inside the aura's own data (trigger code, load options, events)
   goes in a `patch` function in `patches/<author>.lua`. Find each target by an
   exact string marker, and **assert that every marker matched exactly once**.
   A patch that silently skips gives you an aura that looks fine and gives bad
   advice.
5. Pin the patch with a plain-Lua test (`tests/test_importpatch.lua` is the
   model).
6. Sign off by eye on a dummy: an opener, then about 60 seconds of steady state.
   Then set the guide's `--status`.

## Client differences

- **`UnitAura` returns `rank` in slot 2.** Classic 3.4.3 dropped ranks, so
  every positional read after slot 1 is off by one. `expirationTime` reads as
  `duration`, and `spellId` reads as the next field over. Symptom: a debuff
  always reads as expired, and the rotation loops its refresh forever. Fix it
  with a *local* wrapper prepended to the aura's init. A global override would
  break every other addon on the client.
- **`UnitCastingInfo` and `UnitChannelInfo` have `nameSubtext` in slot 2**,
  so every later field sits one slot further on. `select(5, …)` is the start
  time here, not the end time, and `select(4, …)` is the texture string, so
  `/1000` throws. `patches/classic.lua` shifts `select(4|5, …)`; a longer
  destructure still needs a hand port.
- **`GetSpellInfo`'s cast time is slot 7**
  (`name, rank, icon, cost, isFunnel, powerType, castTime, …`), not slot 4.
  `select(4, GetSpellInfo(id))` reads the mana cost. `patches/classic.lua`
  rewrites `select(4, …)` and `_, _, _, x = GetSpellInfo(…)` to slot 7.
- **GUIDs are hex** (`0xF130…`), not `Creature-0-…-npcID-…`.
  `strsplit("-", UnitGUID(unit))` gives nil for the NPC ID. Found in
  `mirash_druid`.
- **`UNIT_SPELLCAST_SUCCEEDED` carries no spell ID.** It sends
  `(unit, spellName, rank, lineID)`, not `(unit, castGUID, spellID)`. Code
  that reads `a3` as a spell ID compares `"Rank 4"` to a number forever.
  `NAG_335_SpellID(name, rank)` resolves an ID through the spellbook. The
  backport's own `APIDocumentation` documents a `spellID` field that does not
  arrive; trust `/nagcast`, which prints the real payload.
- **An exact spell ID means one rank.** `use_exact_spellName` on a
  `Cooldown Progress (Spell)` trigger skips the ID-to-name conversion
  (`Prototypes.lua:3823`). A rank the character does not know reports as not
  known, `GetSpellCooldown` returns nil, and the icon is never chosen. Clear
  the flag. `Action Usable` always converts, and `Combat Log` matches by name,
  so both of those are safe.
- **Icons are numeric fileIDs.** 3.3.5a has none, and `SetTexture(<number>)`
  paints a solid red square. `Shims.lua` hooks the Texture metatable and maps
  each guide's icon table, which `tools/add_guide.py` builds from the
  community listfile. Anything unmapped draws a question mark; `/nagicons`
  lists those.
- **Hardcoded `GetTalentInfo(tab, index)` pairs name the wrong talents.** The
  index order differs from 3.4.3 (see *A talent index* below). Swap them for
  `NAG_335_Talent("<name>")`, which returns exactly what `GetTalentInfo`
  returns.
- **`RUNE_POWER_UPDATE` fires for runes 7 and 8**, which are phantom slots.
  Guard any table indexed by rune.
- **No `SpellQueueWindow` CVar.** `GetCVar("SpellQueueWindow")/1000` throws.
  `patches/mirash.lua` reads it as 0.
- **Missing APIs:** `C_Timer` (shimmed), `C_Map` (shimmed to return map 0),
  `GetSpellPowerCost` (shimmed from `GetSpellInfo`), `WeakAuras.IsClassic`
  (shimmed to `true`, like `IsClassicEra`),
  `GetHitModifier` (shimmed to 0), `IsInGroup`, `C_Spell`, `C_UnitAuras`,
  `ItemLocation`, and `boss1`–`boss5` unit tokens. `WeakAuras.IsClassicEra()`
  is shimmed to `true`, because Classic code uses it to mean "this client has
  no boss tokens".
- **Nameplate unit tokens** (`nameplate1..40`) exist only with the
  awesome_wotlk client patch. Enemy counting returns 0 without it.

## WeakAuras traps

- **Unknown events fail silently.** Registration is wrapped in `pcall`
  (`GenericTrigger.lua:1555`), so the trigger simply never runs.
  `ENCOUNTER_START`, `ENCOUNTER_END` and `PLAYER_EQUIPMENT_CHANGED` do not
  exist here. Rewrite the last one to `UNIT_INVENTORY_CHANGED`.
- **A bare `COMBAT_LOG_EVENT_UNFILTERED` registers nothing.** A custom
  trigger only gets CLEU if at least one subevent is named after a colon:
  `COMBAT_LOG_EVENT_UNFILTERED:SPELL_CAST_START` (`GenericTrigger.lua:1903`).
  The handler is `(event, timestamp, subevent, ...)`.
- **Talent load gates are tri-state, twice over.**
  - `use_talent`: `nil` means no gate, `true` is single-select, and `false` is
    **multi-select** (`GenericTrigger.lua:210`). The talent option is
    `multiAll`, so every index listed must be present.
  - Each entry in `multi` is tri-state too: `true` means "must have" and
    `false` means "must **not** have" (`WeakAuras.lua:735`). A `false` key
    still exists, so `pairs` sees it.
  - An empty `multi` with `use_talent = false` compiles to `(false)` and loads
    for nobody. To drop a gate, set `use_talent = nil`.
  - In Lua, `x and false or nil` is always `nil`.
- **A talent index carries no name, and Wrath Classic numbers differently.**
  The index is `(tab - 1) * 40 + n`, where `n` is `GetTalentInfo`'s order.
  3.3.5a orders a tree by tier and column; Wrath Classic does not, so its 48 is
  Howling Blast and ours is Lichborne. `patches/talents.lua` maps one onto the
  other by tree position, from the tables both WeakAuras ship, and
  `patches/classic.lua` renumbers every gate with it. `tools/talent_map.lua`
  regenerates it.
  - The map is checked against Fonsas' unholy code, which names five of the
    talents it reads, and against `/nagtalents` on a real client.
  - **A guide uploaded from a 3.3.5 backport can still be a Classic export
    underneath**, with Classic talent numbers. Sattva's feral gate read as
    "Improved Mangle, not Primal Gore" here, and as "Berserk, not Natural
    Reaction" in Classic numbering, which is the cat-not-bear gate it meant.
    If a guide's gates name the wrong talents on `/nagtalents`, add it with
    `--built classic`.
- **An unsatisfied load condition says nothing.** The aura just never appears.
- **`pcall` and `xpcall` are blocked in custom code**
  (`AuraEnvironment.lua:163`). Reading either gives a function that raises a
  "Forbidden function" warning on the aura and returns nothing, so
  `local ok, res = pcall(f)` is `nil, nil` and reads as a failure. Plain Lua
  tests miss this; block both in the mock (`tests/test_wa.py` does).
- **`WeakAuras.Import` takes a decoded table** (`Transmission.lua:538`), and
  that is the whole trick behind patching at import time. LibDeflate and
  LibSerialize ship inside WeakAuras as `LibStub` libraries.
- **Importing over a live copy adds a second group.** `/nagimport` deletes the
  old group first, leaves before parents. `WeakAuras.Delete` reparents a
  group's children instead of removing them.

## Things to strip

Read every aura before shipping it. Fonsas' export carried `support`, which
`/kneel`s at a hardcoded list of the author's supporters and filters the chat
line out, and `Fonsas welcome`, which fakes whispers advertising a Discord.
Both also called APIs this client lacks. Check for dev-only branches too: the
unholy engine checks `C_Map.GetBestMapForUnit("player") == 1423`, the author's
test zone, in ten places.
