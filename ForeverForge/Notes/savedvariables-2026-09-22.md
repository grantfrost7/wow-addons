# SavedVariables are not restored on the Forever client

Status as of 2026-09-22 23:13 local. **Unresolved. No workaround installed yet
— by Jason's decision.** Core is at 1.5.2, which diagnoses but does not fix.

## The verdict, from `/forge status`

    at ADDON_LOADED:  nil,   0 keys, 0 characters, loadCount nil
    at PLAYER_LOGIN:  table, 5 keys, 0 characters, loadCount 1

The table present at PLAYER_LOGIN is **ours**, created by `Config:Initialize()`
at ADDON_LOADED — `loadCount 1` and `0 characters` prove it holds nothing the
client restored. So this is the "never arrived" case, not "arrived late". A
deferred-initialize fix would change nothing.

## Why it is destructive rather than merely broken

Writes work; only reads fail. So each session:

1. the global is nil at ADDON_LOADED, so the addon boots from a blank table
2. schema defaults are applied over that blank
3. at logout WoW serialises the global — the blank — over the real file

Settings are not failing to load so much as being **overwritten by the blank we
started from**. Evidence, twenty-five seconds apart:

    ForeverForge.lua.bak  23:04:48   chars = { Walord Icyhot = { bags.layout.slotSize = 30 } }
    ForeverForge.lua      23:05:13   chars = { }

`loadCount` reads 1 in both. It is `(d.loadCount or 0) + 1`, so it can only
stay at 1 if the global is empty on every read.

## This is a client bug, not ours, and others already work around it

Visible in Jason's own chat frame at login:

    Custom Info Panel: loaded 2 bar(s), 16 item(s) from the StartupProfile.lua
    Forever Skill Tracker: loaded 2 group(s), 8 skill(s) from the StartupProfile.lua

Two unrelated addons announcing that they load settings from a hand-written
`StartupProfile.lua` instead of SavedVariables. That is the same workaround
ForeverForge carried until 1.4.0 and deleted after a test suggested reads had
started working — a test that has since been contradicted. Reported to Blizzard
via the in-game issue reporter on this date.

## What was preserved

The `.bak` files still held the settings the live files had lost. Archived to
`/home/claude/forge/_recovered/`:

- `ForeverForgeDB-account-2026-09-22.lua`  — `bags.layout.slotSize = 30`
- `ForeverForgeCharDB-Icyhot-2026-09-22.lua` — `lastModule = "bags"`

Not restored: writing them into a running client would be wiped at logout.

## Picking this up

The decision to make first is whether to reinstate the StartupProfile bake.
Against it: it was deleted for good reasons and Jason has not asked for it back.
For it: without it, every session silently discards his settings, which makes
testing anything settings-shaped useless.

An option worth weighing that the old workaround did not have: the probe in
1.5.2 already knows, at PLAYER_LOGIN, that the read failed. The addon could
refuse to write on a failed-read session — it cannot stop WoW serialising the
global, but it can keep a mirror file that only a good session replaces.

Before writing any of it, re-run `/forge status`. If a later client build fixes
the read, the probe says so and none of this is needed.

## Unrelated, still open

- Categories: default set, custom categories, assignment popup, per-category
  toggles. Not started. This is the next real block of work.
- Unverified in game: vendor sell cursor, dragging a bag into the free-space
  tile, ctrl+shift profession combo (bags 0.9.2/0.9.3, never yet seen working
  because the load error masked it).
