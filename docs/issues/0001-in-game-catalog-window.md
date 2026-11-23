# 0001 — In-game catalog window

**Type:** HITL (built AFK, accepted in game) · **Status:** open · opened 2026-11-21

## What to build

`/nag` opens a window for browsing and installing the 52 guides without typing
keys. `/nagimport <key>` keeps working exactly as it does now.

Repo: this one, branch `master`.
Work directly on master. Commit only when asked.

### Read first

- `README.md`, and skim `PORTING.md`
- `NextActionGuide/Import.lua`: the guide list and the install pipeline (decode,
  patch, delete the old copy leaves first, `WeakAuras.Import`)
- `NextActionGuide/NextActionGuide.toc`
- one file in `NextActionGuide/auras/`, for a guide's fields (`key`, `class`,
  `name`, `title`, `author`, `source`, `built`, `status`, `checks`, `patch`,
  `icons`, `string`)
- `tools/add_guide.py`, `tests/test_import.lua`, `tests/test_decode.py`

### The window

- Classes down the left, only the ones that have guides. Opens on the player's
  class.
- The selected class's guides as a list: spec name, author, what it was built for
  (3.3.5a or Wrath Classic) and status. The installed one is marked.
- **Origin tag** from the existing `built` field (no new data): a coloured
  badge per row, e.g. green `3.3.5a` / orange `Classic`. Native guides sort
  first within a class. A checkbox above the list hides Classic guides.
  ponytail: one tag (origin) only; more tags (generated, patched, signed off)
  when someone asks for them.
- Selecting a guide shows its details:
  - the Wago title and author
  - the source URL in a read-only edit box, so it can be copied (the client
    cannot open links)
  - status
  - `checks` (what still needs a person, e.g. "needs awesome_wotlk")
- **Install** runs the same path as `/nagimport <key>`. `WeakAuras.Import` then
  shows WA's own confirmation dialog.
- **Remove** deletes an installed guide's group, leaves first, through the same
  `deleteGroup` that `Import.lua` uses.
- Two rotation guides for one class would both draw. If one is already installed
  when installing another for the same class, say so: warn, or offer to remove it.
  Implementer's call, keep it simple.
- Movable; closes with Escape (`UISpecialFrames`).

### Detecting an installed guide

A guide's top-level group id is `data.d.id` of its decoded string. Do **not**
decode 52 strings (up to 82 KB each) at login to find it. Instead:

- `tools/add_guide.py` writes a `group = "<id>"` field into each aura file.
- Backfill the existing 52 files with the offline decoder already in
  `add_guide.py` (`decode()`, pinned by `tests/test_decode.py`). Do **not**
  refetch from Wago: that pulls newer versions and changes the strings.
- Installed means `WeakAurasSaved.displays[guide.group]` exists.
- `tests/test_decode.py` asserts `group` equals the decoded `d.id` for every guide.

## Constraints

- Plain 3.3.5a FrameXML API and Lua 5.1. No Ace3 or any other new library; no XML
  unless clearly shorter.
- **Do not exist on 3.3.5a:** `BackdropTemplate` (`frame:SetBackdrop` is built
  in), any `C_*` namespace except the `C_Timer` shim in `Shims.lua`,
  `Mixin`/`CreateFromMixins`, `ScrollBox`.
- **Do exist:** `FauxScrollFrameTemplate`, `UIPanelScrollFrameTemplate`,
  `UIPanelButtonTemplate`, `UIPanelCloseButton`, `InputBoxTemplate`, `GameTooltip`.
- Unsure whether an API exists? Grep a local checkout of WeakAuras-WotLK
  (a working 3.3.5a addon) for a use of it.
- Logic stays out of frame code. Picking, sorting, grouping guides and detecting
  what is installed go in `Import.lua` as plain functions, each with a check in
  `tests/test_import.lua`. Frame code is verified in game.
- The window lives in a new file, `NextActionGuide/UI.lua`, listed in the `.toc`
  after `Import.lua`.
- Bump `## Version:` in the `.toc` (currently `1.2.1`). It prints on load and is
  how we tell what the client is actually running.
- Never hand-edit `NextActionGuide/auras/*.lua` or `CATALOG.md`; they change only
  through `tools/add_guide.py`. The `group` backfill is a one-off script that
  writes only that field — the hand-off must say so.
- Mark deliberate shortcuts with a `ponytail:` comment naming the limit.
- Update the Commands table and the Install section in `README.md`.

## Acceptance criteria

- [ ] `/nag` opens the window on the player's class; only classes with guides are listed
- [ ] Guide list shows spec, author, built-for and status; the installed guide is marked
- [ ] Each row has an origin badge (3.3.5a / Classic); native sorts first; a checkbox hides Classic guides
- [ ] Details show Wago title, author, copyable read-only source URL, status, `checks`
- [ ] Install goes through the `/nagimport` path and reaches WA's confirmation dialog
- [ ] Remove deletes the group leaves-first via `Import.lua`'s `deleteGroup`
- [ ] Installing a second guide for a class that already has one warns (or offers removal)
- [ ] Window is movable and closes with Escape
- [ ] `/nagimport <key>` behaves exactly as before
- [ ] Every aura file has `group`, backfilled offline; `test_decode.py` asserts it equals decoded `d.id`
- [ ] `add_guide.py` writes `group` for new guides
- [ ] Selection/sort/grouping/installed-detection are plain functions in `Import.lua`, covered in `test_import.lua`
- [ ] `lua tests/test_*.lua` (each file) and `python3 tests/test_decode.py` pass
- [ ] `UI.lua` added to the `.toc` after `Import.lua`; `## Version:` bumped
- [ ] `README.md` Commands table and Install section updated
- [ ] In-game check by the owner passes

## Hand-off

The in-game check is the owner's. On finishing, say exactly what to copy and what
to look at. The client's AddOns folder may be reachable over SMB (see the
"Client disk" row in the owner's notes): if mounted, copy
`NextActionGuide/` there; otherwise tell the owner to.
