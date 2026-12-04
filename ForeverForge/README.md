# ForeverForge

The core of the ForeverForge suite for the **WoW: Forever** client: the shared
theme, the settings window every module appears in, the module registry, and
the settings storage layer. Core also carries a handful of standalone
features of its own: auto quest, an auction sale sound, movable Blizzard bags
and a minimap button.

Install a module such as **ForeverForge Bags** and it registers itself here.

## Commands

| Command | What it does |
|---|---|
| `/forge` or `/ff` | Open the settings window on Core, or close it (the minimap button does the same) |
| `/forge quests` | Open the Auto quest settings |
| `/forge bags` | Unlock or lock Blizzard's bag windows for moving (`/forge bags reset` puts them back) |
| `/forge sale` | Play the auction sale sound |
| `/forge discord` | Show the Discord invite link |
| `/forge usage` | Print each ForeverForge addon's memory and CPU use in chat |
| `/forge export` | Export all settings as a string (one addon: Core » Import & export) |
| `/forge import` | Paste a settings string to import |
| `/forge status` | Version, settings source, save scope, module count, this character's key |
| `/forge versions` | Registered modules and any newer version seen |
| `/ffv` | Shop window settings (`/ffv blizzard`, `/ffv show` switch windows; `/ffv reset` moves it back; `/ffv prices` lists the vendor prices learned from your sales) |

## Core settings

Everything below is in the settings window (`/forge`, or the minimap button),
under **Core**.

**General**
- **Minimap button** — show the ForeverForge button on the minimap. Click to
  open settings, drag to move it around the rim. *(on)*
- **Close with Escape** — Escape closes the settings window. *(on)*
- **Window scale** — size of the settings window, 70–130%. *(100%)*
- **Settings text size** — Compact fits more options on each page; Roomy is
  the larger layout from before 1.17. The page list on the left keeps its
  size either way. *(Compact)*

**Auto quest** — picks up and hands in quests when you talk to an NPC.
- **Automate quests** — the master switch. *(off)*
  - **Accept new quests** — stops and tells you when your quest log is full. *(on)*
  - **Turn in finished quests** — unfinished quests are skipped so they
    never block the rest of the NPC's list. *(on)*
  - **Forever's new quests** — quests Forever added that were not in the
    original game: *Leave to me*, *Turn in only*, or *Accept and turn in*.
    *(Leave to me)*
  - **Reward choice** — when there's a choice of rewards: *Let me pick* or
    *Highest sell price*. *(Let me pick)*
  - **Skip gray quests** — don't pick up quests that are trivial for your
    level. *(off)*
  - **Open the vendor afterwards** — at a vendor who also has quests, sort
    the quests out first, then open the shop. *(on)*
  - **Hold to pause** — hold Shift, Ctrl or Alt while talking to an NPC to
    handle their quests yourself. *(Shift)*
  - **Explain in chat** — print what auto quest is doing and why. *(off)*

**Updates**
- **Version checking** — compare versions with guild and group members and
  flag when someone has a newer build. *(on)*
- **Announce in chat** — also print a chat line when a newer version is
  seen. *(off)*

**Auction house**
- **Cash register when an auction sells** — plays wherever you are when one
  of your auctions sells. *(on)*
- **Sound** — the ForeverForge cash register or Blizzard's coin jingle.
  *(Cash register)*
- **Volume channel** — Master (plays even with sound effects off) or Sound
  effects. *(Master)*
- **Test the sound** — play it now.

**Blizzard bags**
- **Unlock bags to move them** — drag any Blizzard bag window to move the
  whole stack; turn off to lock it. *(off)*
- **Reset bag position** — back to Blizzard's bottom-right corner.

**Search**
- **Include modules I don't have** — search results also show settings from
  suite modules that aren't installed. *(on)*

**Footer**
- **Save scope** — whether a change applies to this character, the default
  for new characters, or every character. **Reset** puts the current
  module's settings back to defaults at that scope.

## Shop window

Talk to a merchant and the ForeverForge shop window opens in place of
Blizzard's. **WOW UI** in its header switches to Blizzard's window, and the
**ForeverForge** button under Blizzard's (beside its Merchant / Buyback tabs)
switches back. It opens with ours by default; set **Shop window** to "The one I
used last" to have it remember. Its settings are on
**Core » Automations**, under the vendor automations.

- Blizzard's two-column grid in the suite's look. Red = can't use, gray =
  sold out, (n) = limited stock; **USABLE ONLY** hides the red ones. The
  **mouse wheel turns the pages**; rows per page is a setting (default 6).
- **Right-click** buys one (one stack of things sold in stacks). Something
  expensive asks first (150 gold by default, like Blizzard).
- **AMOUNT** (on the item you point at, or shift-click) opens the quantity window: any amount,
  past the one-stack limit, bought in as many goes as it takes. Things sold
  in stacks (water in 5s, arrows in 200s) round down to whole stacks with a
  flashing warning ("23 becomes 20"). Capped at what you can afford and
  what's in stock; warns when your bags won't hold it.
- **Left-click / drag** picks up, **ctrl-click** tries on, shift-click into
  an open chat line links it.
- **Buyback** tab: the game's last 12 sales.
- **SELL JUNK** (asks first only when automatic Sell junk is off),
  **REPAIR**, **GUILD**, **ONE** (repair one item), your gold. Drop an item
  on the window to sell it.

## Save scope

Every change you make is written at one of three scopes, chosen in the footer:

- **This character** — only this character.
- **Default for new characters** — becomes the starting point; existing
  characters keep what they have.
- **Default and every character** — overwrites all characters, including
  edits they made themselves.

## Import & export

**Core » Import & export** (or `/forge transfer`):

- **Copy from another character** — pick a character, then either all its
  settings or one addon's. Only what you pick is replaced: copying another
  character's Bags settings leaves your quest, skill and other settings as
  they are. A character is listed once it has logged in with 1.15.0.
- **Share as text** — *Export* makes a string of all settings or one addon's;
  *Import...* takes a pasted string, shows who it's from and what's in it,
  and imports all of it or one addon from it.
- **Undo** — the last import can be undone.

Imports always apply to the character you're on, whatever the footer's save
scope says. Window and bar positions are never included. Pasted strings are
read by a plain parser, never run as code.

## Settings storage

Settings resolve from three layers, last one winning: the module's schema
defaults, the account-wide defaults, then this character's own settings.

This character's settings live in the per-character SavedVariables file
(`ForeverForgeCharDB`), which the client keeps apart by character, so loading
them never depends on the character's name. That matters on Forever:
characters have surnames, several can share a first name, and `UnitName`
only reports the surname some of the time. Up to 1.14 settings were keyed by
first name, which gave every "Walord" the same settings.

The account file keeps a copy of each character's settings under its full
name ("Walord Icyhot-ClassicBetaPvE"), which is what *Copy from another
character* reads. *Default and every character* also leaves a note there, so
characters that weren't logged in pick the change up next time they load.

Earlier versions carried a baked `StartupProfile.lua`, because the Forever
client wrote SavedVariables but did not read them back when addons loaded.
That was fixed in the September 2026 client and the workaround was removed in
1.2.0. `/forge status` reports a load count that can only increase if the
client is reading the file back, which is the quickest way to tell if that
ever regresses.

## Licensing

ForeverForge core is Copyright 2026 Walord, all rights reserved — see
`LICENSE`. So are the Skill Tracker, Custom Info Panels, LFG Bulletin Board
and Auction modules.

**ForeverForge Bags is the exception: it is GPL v3**, because it derives from
AdiBags. Each module folder carries its own LICENSE file, and the core
contains no code from any GPL-licensed project.

## Modules

| Module | Status |
|---|---|
| ForeverForge_Bags | In development |
| ForeverForge_SkillTracker | Released (formerly Forever Skill Tracker) |
| ForeverForge_CustomInfoPanels | Released (formerly Custom Info Panel) |
| ForeverForge_LFGBulletinBoard | Released (formerly Improved LFG Bulletin Board); also runs without the core |
| ForeverForge_Auction | Planned |
| ForeverForge_UnitFrames | Planned |
| ForeverForge_Tweaks | Planned |
