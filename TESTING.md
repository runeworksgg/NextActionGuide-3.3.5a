# Testing and fixing a guide with Claude

Claude can't play the game. You test in game, and Claude fixes what you
report. This page is the loop for that. [CONTRIBUTING.md](CONTRIBUTING.md) has
the full detail.

## Setup

- Clone the repo. You need Python 3 and Lua 5.1 or later, with no packages.
- Start Claude Code in the repo folder. Tell it to read `README.md`,
  `CONTRIBUTING.md` and `PORTING.md` first. PORTING.md lists the traps on this
  client, and most of them fail without any error.
- **Never push to `master`.** Make a branch for each guide
  (`git checkout -b fix-marcell-feral`), then open a pull request.

## Testing a guide in game

1. `/nagimport <key>`, for example `marcell_feral`. Have BugSack installed to
   catch Lua errors.
2. Type `/naglog on`, then on a target dummy play the opener plus about 60
   seconds of steady rotation. Type `/naglog off`, then `/reload`. That writes
   a log of what the guide showed and what you cast.
3. The log is at `WTF/Account/<your account>/SavedVariables/NextActionGuide.lua`.
   Copy it into `scratch/` in the repo (git ignores that folder) and point
   Claude at it.
4. Tell Claude exactly what went wrong: "at 0:14 it showed Shred, it should
   have been Rip, because I had 5 combo points and Rip was off the target."
   Exact cases like this get fixed. "Feels off" doesn't.
5. If the problem involves talents or spell casts, also paste what
   `/nagtalents` and `/nagcast` print.

## Rules for fixes

Point Claude at these.

- Leave the guide's aura string exactly as it is. Every fix goes in a patch
  file, `NextActionGuide/patches/<author>.lua`, with a test, so it's easy to
  see what we changed from the author's version. `patches/fonsas.lua` and
  `tests/test_importpatch.lua` show how.
- Read a guide's internals with `python3 tools/wa.py decode <key>`.
- Before each commit, run all the tests listed at the end of CONTRIBUTING.md.
  They have to pass.
- After a fix, `/reload`, `/nagimport <key>` again, and retest on the dummy.
- Once it plays right, set its status to what you actually saw, for example
  `--status "signed off on a dummy, <server>, 80, <gear>"`. CONTRIBUTING.md
  has the command.
- One guide per pull request.

## Optional: check against the sim

`python3 tools/wa.py to-apl <key> --into settings.json` turns the guide into a
wowsims rotation. Load it in the web sim at
[wowsims.github.io/wotlk](https://wowsims.github.io/wotlk/) and compare its
DPS with the sim's own rotation for the spec. A big gap means the guide is
suggesting the wrong things somewhere.

## Don'ts

- Don't paste Wago strings into the in-game import box. Big ones freeze the
  client and can disconnect you.
- Guides that count enemies through nameplates (CATALOG.md's *Checks* column
  says so) need the awesome_wotlk client patch for AoE, and some servers ban
  it. Without it, test single target only.

## A starter prompt

> Read README, CONTRIBUTING, PORTING and TESTING. I'm testing `marcell_feral`
> on 3.3.5a. Here's my /naglog from a dummy fight:
> `scratch/NextActionGuide.lua`. At 0:14 it suggested Shred when Rip should
> have been next (5 combo points, no Rip on the target). Find out why, and fix
> it in a patch file with a test. Don't touch the aura string. Run the tests
> when done.
