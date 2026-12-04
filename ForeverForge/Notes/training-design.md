# ForeverForge Training — design (draft for review)

A new module, **ForeverForge Training** (`ForeverForge_Training`, key
`training`, `/fftrain`, All Rights Reserved). Class and profession trainers,
talents, recipes and disenchanting. The profession levelling guide and
shopping list are **on hold** (see the end).

Everything below was checked in game with the Training Probe (2026-09-27)
unless marked *untested*.

---

## 1. Straight to training

- Talking to a trainer whose chat has a "train me" option (book icon,
  132058) opens training at once. Holding the pause key (Shift, the same one
  the Automations use) shows the chat as normal.
- Setting: **Straight to training** (on). Its own setting, on this module's
  page, so vendors and trainers can be switched separately.

## 2. The trainer window

Opens in place of Blizzard's trainer, in the ForeverForge look, with the same
swap as the shop window: **WOW UI** on ours, **ForeverForge** under
Blizzard's. Setting **Trainer window**: ForeverForge (default) / The one I
used last / Blizzard's. Class and profession trainers use the same window.

### Tabs

| Tab | Class trainer | Profession trainer |
|---|---|---|
| **Train** | What you can learn now, then what unlocks with it | Recipes you can learn now |
| **Upcoming** | Every spell and rank still to come, by level, with its cost | Recipes by the skill they need |
| **Known** | What you already have | Recipes you already have |

- Each row: icon, name and rank, level or skill needed, cost. Red = can't
  afford; grey = not yet (level/skill shown).
- Hover = the spell's tooltip. Mouse wheel scrolls.
- **Upcoming** groups by level: "Level 22 — Frostbolt (Rank 5) 2g,
  Arcane Explosion (Rank 3) 2g". Its data comes from the trainer itself
  (the spellbook on Forever lists no future spells), so it fills in the first
  time you visit a trainer of your class and is kept per class after that.

### Train all

Two buttons, each showing its cost:

- **TRAIN AVAILABLE (5) — 2g 40s**
- **TRAIN EVERYTHING (8) — 3g 90s** — includes ranks that only unlock once
  the rank before is learned (the case where the old Leatrix button needed
  several presses). Greyed out when nothing is nested.

Either one opens a confirm box that shows the total **large and in gold**, how
much you have, and what's left afterwards. When you can't afford it all, the
box says how many fit and trains cheapest-first up to your gold — or you
cancel.

Training happens one purchase at a time, a moment apart, re-reading the
trainer after each so newly unlocked ranks are picked up. It stops on any
error and says what it got through. *(Nested-rank loop untested in game —
the probe's harness passes it; test when a character has stacked ranks.)*

### Reset talents

Two buttons: **RESET CLASS TALENTS** and **RESET LEGACY TALENTS**.

- The game only allows a reset from the trainer's **chat** (checked: it does
  not work once the trainer window is open). So the button says "Talk to
  the trainer again" and arms itself; on the next conversation with any
  class trainer the addon picks both chat pages for you and shows **our**
  confirm with the cost in large gold text. Yes = reset (checked: our confirm
  works). The trainer window then opens as usual.
- With **Straight to training** off, the trainer's chat window gets the two
  reset buttons directly.

### Talents beside the trainer

Setting **Show talents beside the trainer** (on). A panel attached to the
trainer window with two tabs:

**Live talents** — your real talents: spend points, see the tree, then use
Train all / Train everything for the spells they bring. Uses the game's own
talent calls (checked: the addon can buy and save a talent anywhere out of
combat, no talent window needed).

**Pre-pick talents** — plan ahead:

- The same tree, drawn by us from the game's tree data (positions, links,
  "X points spent" requirements — all readable, checked). All three specs
  are one tree on Forever; the three spec sections are shown side by side.
- Click talents in the order you will take them. A text box at the top
  explains: *each pick is one point at one level; the order matters because
  of the points-spent requirements; picks are bought for you as you level.*
- A **side list**: `Level 10 — Improved Fireball (1/5)`, `Level 11 — Improved
  Fireball (2/5)` … Each pick checks the requirements at that level, so the
  plan can't contain an impossible step.
- **UNDO LAST** (one step back), **RESET PLAN** (with a confirm), and **LOCK
  IN**. A locked plan can only be changed by unlocking it.
- Plan as far as you like — the next two levels or all the way to the level
  cap. The cap is read from the game, never hard-coded (20 in the beta now,
  30 next, 60 at launch), so the planner grows with each cap raise.
  Levels without a pick spend normally (by hand, in the Live tab or the game's
  talent window).
- **When you level up:** the next pick is bought and saved at once and chat
  says `Level 23: bought Improved Fireball (3/5).` If you ding in combat, it
  happens the moment the fight ends. If a pick can't be bought (you spent the
  point by hand, or the tree changed) chat says so and the plan stops there
  until you fix it. *(Buying on the ding itself is armed and waiting for your
  next level-up; buying from the addon is checked.)*
- The plan is kept per character, in the settings store, so Carry my setup
  can copy it to an alt of the same class.
- The Pre-pick tab also opens away from trainers: `/fftrain talents`, and a
  line in the minimap button menu.

## 3. Trainer finder

- A **TRAINERS** dropdown (on our trainer window, on the shop window, and
  under `/fftrain`) listing trainers by type: your class, each profession,
  weapon masters, pet trainers — with the zone and how far away when it's on
  your map.
- Click one: a map pin and the tracking arrow (checked: works).
- Filled two ways:
  1. **Built-in list** we ship, from your data-collection runs.
  2. **Recorded as you go:** every trainer you open is saved with its place
     (checked).
- Setting **Trainer finder** (on) and **Show trainers for other classes** (off).

## 4. Recipes

In Blizzard's profession window (and our own list if we build one later):

- **Unlearned recipes** show with where to get them. The game lists every
  recipe, learned or not, with reagents and the skill where it goes grey
  (checked) — but it has **no source text** on Forever (checked: empty for
  all), so "where to get it" comes from our data:
  - **Trainer:** "Taught by Lucan Cordell, Stormwind (53, 74) — skill 40,
    1s" — from trainer reads (the trainer lists every recipe it teaches, with
    skill and cost; checked).
  - **Vendor:** recorded automatically when our shop window shows a recipe
    for sale: "Sold by X, zone, price".
  - **Drop / quest / unknown:** "Not taught by any trainer or sold by any
    vendor we've seen — likely a drop or quest." Filled in later from a
    source we have permission to use, or by hand.
- Tooltip on the recipe item (in bags, on the AH, on a vendor) says whether
  you know it, and the skill it needs.
- Settings: **Show unlearned recipes' sources** (on), **Recipe item
  tooltips** (on).

## 5. Enchanting: disenchant

A **Disenchant** tab (a panel beside the Enchanting window, and `/fftrain
de`):

- Every green, blue and purple weapon and armour piece in your bags, **cheapest
  vendor value first**.
- **Click** = disenchant it (checked: one click works). The list moves on to
  the next.
- **Right-click** = skip it this session.
- **Shift+right-click** = always ignore it.
- Settings page: the **always-ignore list** (remove one; clear all with a
  confirm), and **Blues and purples**: list them / ask first (default) /
  leave them off.
- Never in combat (the game forbids it); the list waits and says so.
- Soulbound and bind-on-equip both listed; items you're wearing never.

## 6. Data collection

A `/fftrain collect` mode for your data character (off for everyone else):

- Open each profession window → every recipe saved (reagents, grey point).
- Open each trainer → every service saved (level or skill, cost, trainer,
  place).
- Open vendors → recipes they sell saved.
- Results land in SavedVariables; Claude turns them into the module's
  built-in data file. Redo after Forever patches (it's still in beta).

Plan for the data character: learn Cooking, First Aid and Fishing, and two
primaries at a time; open each window; visit each profession's trainer in a
capital; drop and learn the next two. Class trainers: one visit per class
(any alt) fills Upcoming for that class.

## 7. Settings page (Training)

| Setting | Default |
|---|---|
| Straight to training | On |
| Trainer window | ForeverForge |
| Show talents beside the trainer | On |
| Pre-picks: buy on level-up | On |
| Pre-picks: say it in chat | On |
| Train all: confirm box | Always (can't be switched off) |
| Trainer finder / other classes' trainers | On / Off |
| Unlearned recipe sources / recipe tooltips | On / On |
| Disenchant: blues and purples | Ask first |
| Disenchant: always-ignore list | (list editor) |
| Window scale / reset position | 100% |

Everything lives in the core settings store (per-character where it's a
plan), so Carry my setup and Import & export cover it.

## 8. Build order

1. Module shell, settings, straight to training, trainer window with Train /
   Upcoming / Known, Train all (both), reset flow.
2. Disenchant tab + ignore list.
3. Live talents panel, then Pre-pick planner + buy on ding.
4. Trainer finder + pins; data collection; first data file.
5. Recipe sources in the profession window and tooltips.

Each step is a release you can test.

## On hold

**Levelling guide + shopping list.** Needs each recipe's yellow and green
points, which the game doesn't give (only the learn skill from trainers and
the grey point). Options when we come back to it: permission from a Forever
database site, or recording colour changes as players level. When it comes:
skill range picker, extra-for-yellow setting, per-level recipe, AH
shift-click search.

## Questions for you

1. **Trainer window default:** ForeverForge, like the shop? (Assumed yes.)
2. **Disenchant blues/purples default:** ask first? (Assumed.)
3. **Pre-pick with a finished plan:** when you ding past the end of the plan,
   remind in chat ("Level 31: no pre-pick — spend your point")? (Assumed yes.)
4. **Trainer finder on the shop window** too, or trainer window only?
5. **Build order** above OK — or disenchant first, since it's the quickest win?
