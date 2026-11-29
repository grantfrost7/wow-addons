# WoW Forever addons

A modified copy of **LayerSwap** for WoW Forever.

LayerSwap was written by **Adam5288** (version 1.14.58). This copy only changes a few settings.

## What's changed

- **Swaps per hour:** up to 100 instead of 16. The game itself may still refuse a move after 16 in an hour.
- **Swapping in combat:** allowed. The original blocks requests during a fight and for 6 s after.
- **Hosting:** off by default. It turns off at every login and after every swap that works. You can still turn it on yourself with the Host button or `/ls host`.
- **Leaving the host's party:** 1.5 s after joining instead of 4 s.
- **No 10-minute wait to reuse a host:** the original skips a host that moved you for 10 minutes. Now a host is only skipped while you're still on their layer.
- **Host cycle:** every host that moves you is remembered. Each search asks players who haven't moved you before first, then your past hosts, starting with the one you used longest ago. So when no new host answers, it goes back to your first host, then the next, and round again.

## Install

1. Click the green **Code** button above, then **Download ZIP**.
2. Open the zip and copy the `LayerSwap` folder into `World of Warcraft\_forever_\Interface\AddOns\`. If you already have LayerSwap, replace that folder.
3. Start the game, or type `/reload` if it's already running.

Updating LayerSwap from CurseForge will replace this copy with the original.
