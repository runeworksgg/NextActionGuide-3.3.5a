# 0006 — How often a custom-Lua guide agrees with wowsims, from a transcript

**Type:** AFK build, HITL fight · **Status:** open · opened 2026-11-21

## Why

Guides driven by custom Lua (Fonsas, Mirash, Cadd) can't be translated to an
APL: their decisions live in code `to-apl` can't read, so `wa.py sim` scores
them as auto-attacks. Issue 0004 fixes built-in triggers and our generated
guides, not these. The only way to get a real DPS number would be running the
guide's Lua inside wowsims (an embedded interpreter, the client API faked from
sim state, WeakAuras' trigger evaluation in Go): weeks of work, not planned.

What we can get cheaply is a comparison: run a custom-Lua guide and a
wowsims-generated guide side by side in a fight, log both, and report where
they disagree. "Fonsas says Pestilence at 5 s, wowsims says Obliterate, and
the diseases had 2 s left" says which choices differ and when, which a DPS
number doesn't.

Repo: this one, branch `master`.
Work directly on master. Commit only when asked.

## Blocked by

Issue 0002 (combat transcript): this reads its `NextActionGuideLog`, which
already logs every WA icon's show/hide/texture with the game state, and the
casts.

## What to build

`python3 tools/wa.py agree <log> --guide <region id prefix> --ref <region id>`:
reads the transcript, and for each moment the reference guide (the generated
one, one icon whose texture changes) shows a suggestion, finds what the other
guide showed at that moment and what was cast next. Prints:

- agreement %, overall and per reference spell;
- each disagreement: time, both suggestions, the cast, the state line;
- how often the player followed each guide.

Fonsas shows many icons at once (one per condition, keybind text on each);
take the one it ranks first. How it ranks them is the open question:
read its code (`tools/extract.py`) before building, and write down what was
found. If no ranking exists, report "any of its shown icons agrees".

## Acceptance criteria

- [ ] A fight on a dummy with `fonsas_dk` and the generated frost guide both loaded gives a report
- [ ] The report names the Pestilence and disease-drop moments the owner described, if they recur
- [ ] Parsing has a test on a hand-written transcript; all `tests/*.lua` and `tests/*.py` pass
