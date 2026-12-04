# ForeverForge Auction

A faster, simpler auction house for WoW: Forever, part of the ForeverForge
suite. Needs the ForeverForge core addon.

Talk to an auctioneer and the ForeverForge window opens in place of
Blizzard's. **BLIZZARD UI** in the header switches to Blizzard's window, and
its **ForeverForge AH** button switches back. The window you used last opens
next time (Settings » Auction » Window).

## Browse

- Search box, level range, **Rarity** (check any; ALL / NONE), **Filters**
  (usable, upgrades, uncollected, current expansion - the client's own
  server-side filters) and **Suffix** ("of the Bear", "of the Eagle"... check
  as many as you like, CLEAR resets).
- Blizzard's category list on the left. Click to search, click again to
  unselect.
- Results show item level, how many are for sale, the lowest price, and the
  **upgrade columns**: `+5 | +3 | -1.4` against what you're wearing, on the
  three stats you rank in settings. "DPS / Armor" uses DPS for weapons and
  armor for everything else. Rings, trinkets and dual-wielded one-handers
  compare with the weaker of your two. Click a column heading to sort.
- Click an item and its listings open right under it (click it again to
  close them). The upgrade columns work on each listing too.
  - **BUY (NO VERIFY PURCHASE POPUP)** in the bar at the bottom buys the
    listing you clicked, or the cheapest. Turn the popup back on in settings
    and it reads **BUY**.
  - **Double-click** a listing to buy it (asks first unless you turn that off).
  - Cloth, ore and other stackables take a **quantity** in the bottom bar:
    type any amount and it buys the cheapest first, highlighting the price
    tiers it uses and showing the total. It always starts at 1. If someone
    beats you to the cheap ones and the price goes up, it asks first.

## Sniper

Spin to win. Build **targets** - a search (optional, EXACT for one item
only), a category (**Armor + Weapons** covers all gear), rarity, level
range, a **max price each**, how much to **spend up to** and optionally
**how many** - and ADD them. **PRESETS** fills in the usual buys for you:
Linen Cloth, greens to disenchant, or anything under vendor price.

**Under vendor** (beside the price box): buys anything listed for less than a
vendor pays for it. The price box becomes **min profit per buy** - a purchase
only goes through when selling it all to a vendor makes at least that much
(40 Linen Cloth at 3c under vendor is 1s 20c).

Press **GO**, then spin the mouse wheel - anywhere, either direction. Each
notch buys the cheapest thing waiting that fits a target; with nothing
waiting the notch does nothing, so just keep spinning. It stops by itself
when every target has spent its money or bought its amount, and the wheel
goes back to normal.

**While GO is on, the mouse wheel only buys.** Chat windows and anything
else that scrolls won't scroll with it, so a spin over chat still buys.
Press STOP to get normal scrolling back.

- Finds aren't listed - just counted - so nothing slows the loop down.
- It looks only at the cheapest page of each target, as fast as the
  server allows, and only searches items that are new, got cheaper or
  gained listings.
- Stackables (cloth, ore) buy everything at or under your price in one
  notch, and never above it.
- Purchases don't wait for the last one's answer. If someone beats you to
  one, it counts as missed and that item is looked at again.

## Posting

**SCAN BAGS** starts fresh and lists everything you can post with how many,
the price each and what set it (the tab stays empty until you press it).
While prices come in, every button waits; then **POST NEXT** posts the line
you clicked (or the first ready one) - one per press - and carries on down
the list. **SKIP** moves the line to **WON'T POST** for now - click it there
to put it back, and SCAN BAGS brings every skipped line back.

- Type over the **quantity** or the **price** on any line; Tab moves between
  them on that line. A typed price shows as "Your price" and beats every
  condition.
- The side panel has two tabs. **WON'T POST**: held back by your posting
  conditions (below your minimum, no price data...), a SKIP or your ignore
  list - click one to post it anyway, or take it off the ignore list.
  **CAN'T POST**: what the auction house won't take at all (soulbound, quest
  items, your hearthstone, protected tools), with the reason.
- Right-click a line to add the item to your ignore list.
- With **ForeverForge Bags**, a section set to *Post on the auction house*
  is posted when you open the AH: the tab opens with just those items, and
  anything your conditions turn down is offered one at a time afterwards.
- Profession tools (skinning knife, mining pick, enchanting rods...) are never
  posted. With ForeverForge Bags installed this follows its Professions and
  "Protect profession tools" settings.

Prices come from **Posting conditions** (Settings » Auction): three columns -
minimum, normal and maximum - each an ordered list of conditions (lowest on
the AH, average seen, vendor price, fixed amount), each with an optional
multiplier. The first condition in a column that has a price is used.

The **posting ignore list** takes items dragged from your bags; right-click
to take one out, CLEAR ALL to empty it.

## My auctions

Everything you have up, with your price, the cheapest from anyone else, time
left and whether you've been **undercut**. Sold auctions count down to the
money arriving in your mail (an hour after the sale). **CANCEL NEXT UNDERCUT** (or your
key binding) cancels them one per press; **CANCEL SELECTED** or a
double-click cancels the one you picked.

## Item tooltips

Every item's tooltip gets your auction house's numbers under a divider:
**Lowest now** (and how old it is), **Post all** (lowest less your
undercut, times how many you have), **Vendor** (one and all), what it
**disenchants** into, and a **Recommendation**: Vendor, Disenchant or Post
on AH (or Hold, when it usually sells higher). The 5% cut comes off, and
so do the deposits of the postings that expire before one sells (the one
that sells gets its deposit back) - how many is the **Advice style**
setting: Cautious, Balanced (from how well it sells), Optimistic or Raw
numbers. It says Vendor if that's less than the vendor price, with the AH
value beside it when it's close. **Hold Ctrl** (a setting) for the going rate, how many
are listed, the 14-day range and each disenchant result's value.

Prices come from a **full scan** that runs by itself when you open the
auction house and the server allows it (every 15 minutes per account,
about 10 seconds). They are shared by all your characters. Settings »
Auction » Tooltip & prices.

## Mail gold

A small panel with the gold in your mailbox and the gold on its way from
sold auctions, with countdowns. Click its title to see each item. One column
for this character and one for each alt you check (Settings > Mail gold); it
has its own scale. Amounts marked ~ are estimates until you visit a mailbox,
which makes them exact.

## One press per purchase or post

The server needs a real click or key press for every purchase and every
post - Blizzard's own buttons work the same way, and no addon can get round
it. To go faster, bind a key: Key Bindings » AddOns » ForeverForge Auction »
*Post next / buy next / cancel next undercut*. It acts on whichever tab is
open: Posting, Sniper or My auctions.

## Why it's fast

Searching uses the same single browse request as Blizzard's window, so
results arrive as quickly. Per-item lookups (listings, posting prices) are
limited by the server to 100 a minute; this addon queues them and only sends
when the server says it's ready, so none are dropped and retried.

## Slash commands

- `/ffah` - settings
- `/ffah blizzard`, `/ffah show` - switch windows
- `/ffah reset` - move the window back to the middle

## License

Copyright 2026 Walord. All rights reserved - see `LICENSE`.
