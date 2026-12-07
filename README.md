# WoW Forever addons

Addons for WoW Forever:

- **ForeverForge Frost** with the ForeverForge addons it needs, and **FrostScraper**
- A modified copy of **LayerSwap**
- **Auctionator Undercut**, an add-on for Auctionator

## ForeverForge Frost

**ForeverForge Frost** (version 1.7.3) adds a **DE Values** tab to ForeverForge Auction. It shows live disenchant values for Uncommon armor and weapons (with the Arcane Salvager buff, after the 5% AH cut), priced from FrostScraper's Auction House scan. From those values it sets the max price of your level-range sniper targets in ForeverForge Auction. Slash command: `/fffrost`.

- **Profit of the next find:** the sniper's "Next:" line (Sniper tab and Live Board) shows the find's disenchant value minus its price before you buy it. It's for the whole listing once the count is known, and per item ("ea") until then.
- **Mats are scanned only when you ask:** press **RESCAN MATS** on the DE Values tab, or type `/frost scan`. Nothing scans by itself when the Auction House opens or when you open the Sniper or DE Values tab.

It needs these addons, which are all in this repo:

| Folder | What it is |
| --- | --- |
| `ForeverForgeFrost` | The DE Values tab and sniper prices. |
| `FrostScraper` | Records Auction House prices of enchanting materials, version 1.0.1. Slash command: `/frost`. It no longer scans by itself when the Auction House opens. |
| `ForeverForge` | Core of the ForeverForge suite, version 2.9.17, by **Walord**, with some defaults changed (see below). |
| `ForeverForge_Auction` | The ForeverForge auction house, version 2.8.19, by **Walord**. |

ForeverForge and ForeverForge Auction were written by Walord ([Discord](https://discord.gg/W25QqpFcXM), [Ko-fi](https://ko-fi.com/walord)). They're included here only so ForeverForge Frost works out of the box.

This copy of ForeverForge changes only the default of these settings, from on to off. You can turn any of them back on in its settings.

- Core extras
- Skins notice at login
- Alt + right-click opens settings
- Offer my setup on new characters
- Portrait flies in (NPC portraits)
- Sync with linked accounts automatically
- Small bug reporter
- Version checking
- Show who uses ForeverForge
- Help map WoW Forever
- Alt-aware features
- Share vendors with other ForeverForge users

### Install

1. Click the green **Code** button above, then **Download ZIP**.
2. Open the zip and copy the `ForeverForge`, `ForeverForge_Auction`, `ForeverForgeFrost` and `FrostScraper` folders into `World of Warcraft\_forever_\Interface\AddOns\`. Replace any folders you already have.
3. Start the game, or type `/reload` if it's already running.

## LayerSwap

LayerSwap was written by **Adam5288** (version 1.14.58). This copy only changes a few settings.

### What's changed

- **Swaps per hour:** up to 100 instead of 16. The game itself may still refuse a move after 16 in an hour.
- **Swapping in combat:** allowed. The original blocks requests during a fight and for 6 s after.
- **Hosting:** off by default. It turns off at every login and after every swap that works. You can still turn it on yourself with the Host button or `/ls host`.
- **Leaving the host's party:** 1.5 s after joining instead of 4 s.
- **No 10-minute wait to reuse a host:** the original skips a host that moved you for 10 minutes. Now a host is only skipped while you're still on their layer.
- **Host cycle:** every host that moves you is remembered. Each search asks players who haven't moved you before first, then your past hosts, starting with the one you used longest ago. So when no new host answers, it goes back to your first host, then the next, and round again. You can turn this on or off with the **Cycle past hosts** setting (on by default), next to "Swap button on the mini bar" in Options → AddOns → LayerSwap.

- **No wait after a swap that worked:** the original blocks a new request until 10 s after the last one started, which left about 5 s of waiting after a swap. After a swap that works, you can ask again as soon as you've left the host's party. A request nobody answered still has the 10 s wait.
- **No panel popup when a swap fails:** when a host was on your layer or the game didn't move you, LayerSwap says so in chat and no longer opens its panel.
- **Auto accept swaps (new setting, off by default):** in Options → AddOns → LayerSwap, next to "Your guild last". When it's ticked, the party invite from a host that answers your swap request is accepted for you. Only invites from hosts LayerSwap asked during that request are accepted. Hosts already known to be on your layer are skipped, and so are all other invites.

### Install

1. Click the green **Code** button above, then **Download ZIP**.
2. Open the zip and copy the `LayerSwap` folder into `World of Warcraft\_forever_\Interface\AddOns\`. If you already have LayerSwap, replace that folder.
3. Start the game, or type `/reload` if it's already running.

Updating LayerSwap from CurseForge will replace this copy with the original.

## Auctionator Undercut

**Auctionator Undercut** (version 1.1) adds three things to Auctionator's **Selling** tab. It needs [Auctionator](https://www.curseforge.com/wow/addons/auctionator).

- **Undercut button**, next to Post: sets the buyout to the current lowest Auction House price minus 1 copper and posts 5 of the item for 8 hours in one click (fewer if you have less). It uses Auctionator's normal Post, so its low-price warnings still apply. If you still have more of the item, it's selected again so you can click again.
- **Auto-refresh checkbox**, next to the refresh button: re-checks prices every 2 seconds while the tab is open, and plays an airhorn when someone lists the item cheaper than your cheapest auction. The airhorn sound comes from ForeverAuras; without it you hear the raid warning sound instead.
- **Ctrl+click buyout:** Ctrl+left-click a listing in the **Current Prices** list to buy that whole listing at once, with no confirmation. For stackable goods (cloth, ore and so on), the purchase only goes through if the server's total is no more than the listing showed. While this is on, it replaces Auctionator's Ctrl+click preview in that list.

You can change the undercut amount, how many items each click posts, the duration (2, 8 or 24 hours), the refresh pace and the airhorn in Options → AddOns → Auctionator Undercut, or with `/undercut`.

### Install

1. Click the green **Code** button above, then **Download ZIP**.
2. Open the zip and copy the `AuctionatorUndercut` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Start the game, or type `/reload` if it's already running.
