# Contributing

There are three ways to help, from least to most work:

1. **Test a guide** and report what you saw.
2. **Add a guide** that someone already published.
3. **Build a new guide** and add it, by hand, from a wowsims rotation
   (section 4), or with Claude (section 5).

Every change goes in as a pull request. You need Python 3 and Lua 5.1 or later.
Neither needs any packages.

## 1. Test a guide

Most guides in [CATALOG.md](CATALOG.md) say `untested`. Install one with
`/nagimport <key>` and play it on a target dummy: the opener, then about 60
seconds of steady rotation. Then open an issue or a PR that changes its status
(see *Status* below). "Works on my machine" is useful. "Suggests X when it
should press Y" is better. [TESTING.md](TESTING.md) is the loop for testing
and fixing a guide with Claude.

## 2. Add a published guide

**From Wago:**

```
python3 tools/add_guide.py --class DRUID --name "Feral" --built classic \
    --key you_feral -- <wago id>
```

**From an export string**, if the guide is not on Wago. Save the `!WA:2!`
string to a file, one line, then:

```
python3 tools/add_guide.py --file export.txt --author "<who made it>" \
    --source "<link to where it lives>" --class DRUID --name "Feral" \
    --built 335 --key you_feral
```

`--source` is required: every guide links back to its author or its origin.
For your own guide, your GitHub profile is enough.

Both forms write `NextActionGuide/auras/<key>.lua`, add it to the `.toc`,
resolve numeric icons, scan for the traps in [PORTING.md](PORTING.md), and
regenerate `CATALOG.md`. Don't edit those files by hand. Rerun the command
instead.

`--built` is where the guide was made:

- `335` means it was built on a 3.3.5a client with the WeakAuras backport. It
  imports untouched.
- `classic` means it was exported from Wrath Classic (3.4.x). It gets
  `patches/classic.lua` on import, and you should read the trap list in
  [PORTING.md](PORTING.md) before calling it working.

Only add guides whose authors published them openly, and keep the string
verbatim. If a guide needs fixes, they go in a patch file (see PORTING.md), so
that the difference from the original stays readable.

## 3. Build a new guide

Build it in game, on 3.3.5a, with
[WeakAuras-WotLK](https://github.com/NoM0Re/WeakAuras-WotLK) 5.21.9. A guide
built on 3.3.5a needs no patches.

**Shape.** Make one top-level group, named the way you want it to appear in
the catalog. Each child is one icon that shows the spell to press. Most guides
use a dynamic group, so that the highest-priority icon that is currently true
comes first. Copy the layout of a guide you like:
`/nagimport <key>`, then open it in `/wa`.

**Or start from the template.** This prints a group holding one icon:

```
python3 tools/wa.py new --title "My Guide" --class MAGE > export.txt
```

The icon runs [tools/engine.lua](tools/engine.lua) and a priority list you
edit in `/wa`, under the icon's **Actions**, **On Init**. Each line is a spell
ID and a condition, highest priority first, written with the engine's helpers:

```lua
aura_env.priority = {
    { 47867, function() return not active("target", 47867, true) and ttd() > 22 end },
    { { 50842, 51271 }, function() return runeDeath(1) end },  -- cast in order
    { 47838 },
}
```

A list of spells is a sequence: once it starts, the icon shows each step
until you cast it. When nothing is usable, the icon shows the next spell
greyed out.

The engine already avoids the traps below. Import the string through
WeakAuras' import box: the template is small enough to paste.

**Traps on this client.** All of these fail without any error. The full list,
with reasons, is in [PORTING.md](PORTING.md).

- Match spells by **name**, not by exact spell ID. One ID is one rank.
- Set icons by **path**, like `Interface\Icons\Spell_Nature_Starfall`. A
  numeric fileID paints a red square.
- In talent load options, check indices with `/nagtalents`. To drop a talent
  gate, clear it. Don't leave an empty one: an empty gate loads for nobody.
- Custom triggers can't use `PLAYER_EQUIPMENT_CHANGED` or `ENCOUNTER_START`
  or `ENCOUNTER_END`. A bare `COMBAT_LOG_EVENT_UNFILTERED` registers nothing,
  so name a subevent: `COMBAT_LOG_EVENT_UNFILTERED:SPELL_DAMAGE`.
- `UnitAura` has `rank` in slot 2, and `UNIT_SPELLCAST_SUCCEEDED` sends a name
  and a rank, not a spell ID. `/nagcast` prints the real payload.
- `nameplate1..40` exist only with the awesome_wotlk client patch. If you count
  enemies that way, the guide must still work on single target without the
  patch.

**Keep it clean.** No chat messages, ads, whispers, emotes, or code paths that
only run for you.

**Test it**, before and after it goes through the tool:

1. Play it in `/wa` on a dummy, with BugSack on. No errors is necessary but
   not enough: watch that each icon appears when it should.
2. Export it: in `/wa`, select the group, choose **Export to string**, and
   save the string to `export.txt`.
3. Add it with the `--file` command above, using `--built 335`.
4. Delete your copy in `/wa`, `/reload`, and run `/nagimport <key>`. Check
   that it installs and behaves the same.

If you also publish it on Wago, you can add it by its Wago ID instead. Rerun
the same command for each new version.

## 4. Start from a wowsims rotation

[wowsims](https://wowsims.github.io/wotlk/) simulates WotLK DPS from a
rotation written as a priority list, called an APL. It ships one or more APLs
for every spec, including the specs this catalog has no guide for yet: Beast
Mastery, Destruction, Arms, and both Protection specs. `tools/wa.py` converts
between an APL and a guide in both directions. Neither direction is exact.
Both give you a rough idea, and both list on stderr everything they left out.

**From the sim to a guide.** Build or pick a rotation in the sim, then export
the settings (**Export**, **JSON**) to `settings.json`. A preset from the
wowsims repo, `ui/<spec>/apls/*.apl.json`, works too.

```
python3 tools/wa.py from-apl settings.json --title "Destruction (wowsims)" > export.txt
```

The output is the template above, with the APL compiled into its priority
list. The converter skips potions, trinkets, prepull actions, waits, and the
few sim-only values that have no in-game equivalent. Each one it skips is
listed on stderr. Some values are approximate:

- The time left in the fight is a guess from how fast the target is losing
  health. On a dummy it never runs out.
- The target count comes from nameplates, so it is always 1 without
  awesome_wotlk.

**From a guide to the sim.** This reads a guide's icons, in priority order,
into an APL:

```
python3 tools/wa.py to-apl <key> --into settings.json > sim.json
```

`--into` takes settings you exported from the sim and replaces their
rotation. Import `sim.json` back (**Import**, **JSON**) and compare its DPS
with the sim's own rotation. Spell cooldowns, auras on you and the target, and
resource, combo point and target health checks all translate. Range checks,
combat state and forms are dropped, because the sim does not need them.

Custom Lua, procs from the combat log, and auras the guide names without an
ID can't be translated. Dropping one of several required conditions widens
a line, and a wide line high in the list starves every line under it. So those
lines are imported switched off: they show in the sim's rotation editor
greyed out, and you can switch them back on. Guides built on native triggers,
such as Zwox's, come through almost whole. Guides driven by custom Lua, such
as Mirash's, mostly do not.

**Simming from the command line.** The web sim needs nothing installed. For
`wowsimcli`, bring your own checkout of
[wowsims/wotlk](https://github.com/wowsims/wotlk), or of a fork patched for
your server, and build it there:

```
make proto && go build --tags=with_db -o wowsimcli ./cmd/wowsimcli
```

Keep it in `wowsim/` in this repo, which git ignores. Different checkouts give
different numbers, so name yours when you quote a DPS. Then:

```
python3 tools/wa.py sim <key> settings.json
```

sims the exported settings twice, with their own rotation and with the
guide's, and prints both. Pick a preset rotation in the sim's Rotation tab
before exporting: wowsimcli cannot sim **Auto**. Lines `to-apl` switched off
are not simmed, so a guide with many of them sims low for that reason alone.

`python3 tools/wa.py sim fonsas_dk settings.json --lua` runs Fonsas' own
frost Lua inside the sim instead (issue 0008). That needs a patched sim: copy
`sim/deathknight/dps/fonsas.go` from the owner's fork, add its five hook lines
in `dps_deathknight.go` and `go get github.com/yuin/gopher-lua`, then build as
above.

## 5. Build a guide with Claude

This repo has what Claude needs to write a guide: the client's traps
([PORTING.md](PORTING.md)), the engine and its helpers, every shipped guide in
readable form (`python3 tools/wa.py decode <key>`), and tests. What it can't do
is play the game. You test in game, and Claude fixes what you report.

1. Start from the sim: `wa.py from-apl` on the spec's wowsims APL. Then
   Claude works on a rotation that has already been simmed, not one from
   memory.
2. Ask Claude to fill the gaps that `from-apl` listed, and to check the result
   against PORTING.md. To edit the guide, decode it to JSON, change the
   priority list in the icon's `actions.init.custom`, and encode it:

   ```
   python3 tools/wa.py decode export.txt > guide.json
   python3 tools/wa.py encode guide.json > export.txt
   ```

3. Add it with `add_guide.py --file`, using `--built 335`, and play it on a
   dummy (section 3, *Test it*). Tell Claude what it suggested and what it
   should have suggested. `/nagcast`, `/nagtalents` and BugSack output help.
4. Run `wa.py to-apl` on the result and sim it. A guide whose sim DPS is well
   below the sim's own rotation is suggesting the wrong things somewhere.

A prompt that works:

> Build a Beast Mastery hunter guide for 3.3.5a. Start from wowsims'
> `ui/hunter/apls/bm.apl.json` with `tools/wa.py from-apl`, fill whatever it
> could not translate, and check the priority list against PORTING.md. Then
> add it with `tools/add_guide.py --file`, using `--built 335` and
> `--status untested`, and run the tests.

## Status

`--status` is what a person saw in game, not what they expect. Say where and
how:

```
--status "signed off on a dummy, Warmane Icecrown, 80, T9 gear"
```

Leave it `untested` until someone has played it.

## Before opening the PR

```
lua tests/test_import.lua
lua tests/test_classic.lua
lua tests/test_importpatch.lua
lua tests/test_timer.lua
lua tests/test_log.lua
python3 tests/test_decode.py
python3 tests/test_wa.py
```

- One guide per PR, so that each can be reviewed and reverted on its own.
- The diff should be your `auras/<key>.lua`, a `.toc` line, and `CATALOG.md`,
  plus a patch and its test if the guide needs one.
- In the PR description, say what you tested, on which server, and with which
  class, spec and level.
