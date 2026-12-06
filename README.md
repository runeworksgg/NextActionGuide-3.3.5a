# Next Action Guide 3.3.5a

A catalog of next-action rotation helpers for WoW 3.3.5a (build 12340): WeakAuras
that show the spell to press next. The addon carries **52 guides for all ten
classes**, by many authors, and installs any of them with one command. It also
carries the shims and patches that let guides written for Wrath Classic run on
3.3.5a.

**[CATALOG.md](CATALOG.md)** lists every guide with a link to its author's
original on Wago, what it was built for, its status, and what the automatic
scan found.

Most guides have not been run by anyone on this project. **Status** is what a
person has actually seen in game, and most entries say `untested`. Fonsas'
frost DK is signed off on a dummy, and Ki Ra's unholy is reported working on
Warmane.

**Not sure which to pick?** The catalog's
[Start here](CATALOG.md#start-here) list has the guides most likely to work:
little or no custom Lua and nothing flagged by the scan. Guides with a lot of
Lua, or with a known break in *Checks*, are riskier.

**Patches welcome.** Only frost DK has been tested here. If a guide suggests the wrong spell, throws
an error, or just works, open an issue or a pull request: a status update, a
fix in `patches/`, or a better guide for your spec. [CONTRIBUTING.md](CONTRIBUTING.md)
and [TESTING.md](TESTING.md) show how.

Guides come in two kinds:

- **Built for 3.3.5a** on a WeakAuras backport. These ship exactly as their
  authors published them.
- **Built for Wrath Classic** (3.4.x). These ship verbatim too, but at import
  time they get `patches/classic.lua`, the fixes for traps this client hits
  without any error. One of those renumbers their talent gates: Wrath Classic
  numbers talents in a different order, so a Classic guide's gate would
  otherwise check the wrong talent. The shims fill in APIs 3.3.5a lacks. Fonsas' DK guide
  goes further with its own patch, `patches/fonsas.lua`.

## Install

1. Install [WeakAuras for WotLK](https://github.com/NoM0Re/WeakAuras-WotLK).
   Tested with 5.21.9.
2. Copy the `NextActionGuide/` folder into `Interface/AddOns/`.
3. Log in and run `/nagimport`. Confirm the WeakAuras import window.

`/nagimport` installs the guide for your class. If your class has more than one
guide (every class does), it lists them, and you pick one with
`/nagimport <key>`. `/nagimport list` shows every guide.

Running `/nagimport` again replaces the old copy instead of adding a second one.
Anything you changed in `/wa` is lost when that happens.

**Do not paste a guide's Wago string into the import box by hand.** The 3.3.5a
edit box slows down on large pastes, and an 82 KB string freezes the client
long enough to disconnect you. A paste also skips the patches that some guides
need.

### Optional

- **AoE detection.** Several guides count enemies through `nameplate1..40` unit
  tokens; their *Checks* column says so. Stock 3.3.5a does not have these
  tokens, so without the [awesome_wotlk](https://github.com/FrostAtom/awesome_wotlk)
  client patch those guides stay on single target. It also needs enemy
  nameplates switched on. **Some servers ban client patches**, Warmane among
  them, so check yours first.
- **DBM.** Some guides read DBM's pull timer for pre-pull suggestions.
- **BugGrabber / BugSack**, to catch Lua errors on a first run.

## Commands

| | |
|---|---|
| `/nagimport` | install the guide for your class (`list`, or a key) |
| `/nagbinds` | the action-bar keybinds that Fonsas' icons draw in their corner |
| `/nagicons` | every icon fileID mapped, and any that drew a question mark |
| `/nagtalents` | `index  tree: name rank/max` for every talent; read this before editing a talent load gate |
| `/nagcast` | prints the real `UNIT_SPELLCAST_SUCCEEDED` payload |
| `/nagrunes` | rune cooldown and type dump (`watch` to trace) |
| `/naglog` | `on`/`off`/`clear`: a combat transcript in SavedVariables (what the guides showed, what you cast); off by default, written to disk on `/reload` |
| `/nagprobe` | runs the checks in `Probe.lua` into the same log |

## Adding a guide

[TESTING.md](TESTING.md) is the short version of testing and fixing a guide
with Claude. [CONTRIBUTING.md](CONTRIBUTING.md) covers testing a guide, adding one from Wago
or from an export string, and building a new one: by hand, from a
[wowsims](https://wowsims.github.io/wotlk/) rotation with `tools/wa.py`, or
with Claude. In short, one command
fetches a guide from Wago and does the rest:

```
python3 tools/add_guide.py --class DRUID --name "Feral" --built classic \
    --key you_feral -- <wago id>
```

- It writes `NextActionGuide/auras/<key>.lua` with the export string exactly as
  Wago serves it, and adds the file to the `.toc`.
- It resolves every numeric icon to its real icon path through the
  [community listfile](https://github.com/wowdev/wow-listfile). 3.3.5a has no
  fileIDs and paints them as red squares; a fileID the listfile does not know
  draws a question mark.
- It scans the guide for the traps in [PORTING.md](PORTING.md) and writes what
  is left for a person into `checks`.
- It regenerates `CATALOG.md`.

`--built classic` applies `patches/classic.lua`. `--built 335` imports the
guide untouched. Use `classic` for anything exported from Wrath Classic, even
if it was re-uploaded from a 3.3.5 client: its talent gates are still in
Classic numbering (see PORTING.md). `--status` is for what you saw in game, for example
`--status "signed off on a dummy"`. Rerun the same command to pick up an
author's new version.

Your own guide works the same way. Build it in `/wa`, publish it on Wago, and
add it by its ID. Then run the tests.

A guide that needs more than the generic patch gets a patch of its own. See
`patches/fonsas.lua` and [PORTING.md](PORTING.md). Keep strings verbatim: a
guide's difference from what its author published should be readable in a
patch file, not hidden in a re-encoded blob.

## Tests

```
lua tests/test_import.lua
lua tests/test_classic.lua
lua tests/test_importpatch.lua
lua tests/test_timer.lua
lua tests/test_log.lua
lua tests/test_smoke.lua
python3 tests/test_decode.py
python3 tests/test_wa.py
```

Plain Lua 5.1 or later and Python 3, with no dependencies. `test_import.lua` fails if a
guide is missing from the `.toc`, if two guides share a key, if a guide names a
patch that does not exist (Lua would quietly import it unpatched), or if an
icon table is malformed.

`test_smoke.lua` runs every guide's custom Lua, patched as `/nagimport`
installs it, in a fake 3.3.5a client, and prints per guide the Lua errors,
undefined globals and events that never fire here. It catches a guide that
throws or is half-dead, not one that gives bad advice. Today's findings are
pinned in its `KNOWN` table, so the test fails when any guide's line changes.
`-v` names the auras, and `lua tests/test_smoke.lua <key>` runs one guide.

## Credits

Every guide belongs to its author. Each one was published openly on Wago, and
each file and each row of [CATALOG.md](CATALOG.md) links back to the original.
Thank you to all of them. If you are an author and want a guide removed or
updated, open an issue.

The shims, the import pipeline, the patches and the tools are under the
[MIT license](LICENSE).
