# Auction house on the Forever client

Notes for the future ForeverForge auction module. Forever runs the **modern
(retail-style) auction house**, not the Classic Era one.

## Partial purchases of commodities (seen in game, 2026-09-23)

Stackable trade goods (cloth, enchanting materials and the like) are sold
as commodities: a buyer chooses how many to take. Jason posted a full stack;
one buyer took 1, another took 11, and 8 stayed listed. So:

- a listing's quantity goes down as it sells; it does not sell as a whole stack
- non-stackable items (gear) seem to still sell as a single listing
- price per unit is what matters for commodities, not price per stack

Build the module around per-unit pricing, and treat "sold" as possibly a
partial sale of a listing.

## Events (Gethe wow-ui-source, forever branch)

- `AUCTION_HOUSE_SHOW_NOTIFICATION (notification, formatArg)` and
  `AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION (notification, text, auctionID)`
  fire wherever you are.
- `Enum.AuctionHouseNotification`: BidPlaced 0, AuctionRemoved 1,
  AuctionWon 2, AuctionOutbid 3, AuctionSold 4, AuctionExpired 5.
- Blizzard's UI prints the chat line itself with
  `DEFAULT_CHAT_FRAME:AddMessage`, so **`CHAT_MSG_SYSTEM` does not fire** for
  auction notices. Listen for the notification events instead.
- Also available: `AUCTION_HOUSE_AUCTION_CREATED`, `AUCTION_CANCELED`,
  `AUCTION_HOUSE_AUCTIONS_EXPIRED`, `AUCTION_HOUSE_PURCHASE_COMPLETED`,
  `AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION`, and the throttled-message
  events. API docs: `Blizzard_APIDocumentationGenerated/AuctionHouseDocumentation.lua`.
- In the Blizzard_Game .toc, the Forever game type is named `camelot`.
