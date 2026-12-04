--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/LiveBoard.lua

    LIVE BOARD (Parzival 11-14 / Walord): "I want to SEE what the sniper
    sees, live, while I snipe with my own targets and the wheel."

    A panel docked UNDER the auction window, as wide as it - the way
    POSTING BESIDE docks to its side (UI/SoldView.lua). LIVE BOARD beside
    GO on the Sniper tab, or in the window's header, opens and closes it
    (or its own X); remembered per character (A.CharDB().liveBoard), and it
    closes with the auction house.

    A grid of tiles, up to sniper.board.rows rows (3), as many across as
    fit. One tile per target and item: an EXACT target its one item; a
    broad one (words, or none - "Everything" - and any price rule) up to
    sniper.board.tiles items (twice that with no words): what it would buy
    now, then what's under its price, then what it found or bought this
    session, then - with room left - the cheapest (Sniper.BoardPick;
    Walord 11-14: four 1c arrows crowded out the Linen Cloth "Everything,
    under vendor" was buying). While GO runs every running target has a
    tile and says why when it has no numbers; before GO there are no empty
    tiles, and switched-off targets have none. Each tile: the item, the
    lowest price and its change, how many are listed and how that moved,
    how many the wheel would take right now ("N under"), and how old the
    reading is. A tile whose reading moved lights up for a second (setting
    sniper.board.pulse); a 1c price says it's the floor. SELL targets show
    the lowest price against your minimum and how many you carry. A
    target's eye in the Sniper list hides its tiles.

    WATCH LIST (Parzival 11-14 / Walord: "you select items to watch"): the
    + WATCH box on the board's top line adds any item - type 2+ letters for
    a pick list (Enter asks the auction house), drop an item on it, or
    Shift+click one while the box has the cursor. Watched items get tiles
    of their own with an eye - never bought (Sniper.Watch / Sniper.Unwatch;
    kept for all your characters). A watched item a running exact target
    covers is one tile: the target's, with the eye.

    The controls (the "?" on the board's top line lists them):
      - hover: the tile's prices; left-click keeps its price list open, as
        a list of its own under the tile - several can be open at once,
        click again to close (Parzival 11-14, round 4);
      - right-click: the sniper's very next look is that tile's - hold the
        button and it keeps looking at it every cycle (Sniper.LookAgain /
        Sniper.HoldLook: through the usual looking, never a look on the
        side; one queued per tile however often it's clicked);
      - X: a watched item stops being watched; a target's tile hides until
        the next GO (back by itself if there's something to buy);
      - the small arrow that shows on hover: that target in the Sniper list;
      - ARRANGE: arrows to order the tiles (A.DB().boardOrder);
      - CLEAR BOARD: this session's readings off the board (the watch list
        stays);
      - UNDER THE HOOD: the sniper's last 200 messages, with the time of
        day to the millisecond, beside the auction window.

    Round 5 (Parzival on test.7): an open price list hangs under its tile,
    as wide as it; the hover tooltip sits right beside the tile; tooltips
    leave out what the tile shows (sniper.board.concise); CLEAR is a menu
    (the sniper's tiles, the watched items' readings, or both); a right-
    click also asks for the item's listings; UNDER THE HOOD scrolls with a
    real scrollbar and can show the time since the line before.

    Round 6 (Parzival on test.8): LOOP on a tile (left of the go-to arrow)
    keeps that tile's look - and one item's listings - coming every cycle,
    one tile at a time (Sniper.SetLoop); a right-click's look goes out even
    while a find waits to be bought; an item's last listings stay up until
    the new ones arrive; CLEAR is one button again (every tile off, like
    its X); short tooltips are just the name, its rule, the age and the
    prices; UNDER THE HOOD closes with the auction house and sits under the
    Mail gold panel when that's up.

    Round 7 (Parzival, 11-15): a right-click on one item's tile (exact,
    SELL, watched) is ONE search of its listings, through the usual search
    queue - GO or not - and that search updates the tile's lowest price and
    count too ("x~500": the first page of many, until the next look); a
    broad tile's right-click is its look (its own with GO off). Holding the
    right button or EXCLUSIVE LOOP sends the next one only after the last
    answer (Sniper.TilePump). Right-click works on an open price list too.
    Switched-off targets with their eye on show as "watching" tiles. CLEAR
    takes the watched items off (your targets' tiles stay - their eye
    decides). UNDER THE HOOD sits clear of the auction window, the Mail
    gold window and the chat, and has its own CLEAR. Any search of an item
    on the board - the Market tab's too - updates its tiles.

    Round 8 (Parzival, 11-15): a right-click or a held right button on
    another tile takes over from EXCLUSIVE LOOP for a moment, then the loop
    goes on (it stays on). While GO runs, a loop or hold stops the
    sniper's usual looks and its search is the sniper's own search for
    that item (Sniper.AdoptSearch). An open price list grows down toward
    the bottom of the screen on hover (sniper.board.expand; up to 40
    prices are kept, 8 shown). UNDER THE HOOD: its button is in the auction
    window's header (reachable with the board closed), it sits at the
    auction window's strata (no longer over the Settings window), and it
    lists every message any window sends the auction house, with who sent
    it ("who sent it" tick box).

    Round 10 (Parzival, 11-15): a held or looping tile's next search goes
    as soon as the last is answered and the server's lock is open (the
    looks' pace, ~80 a minute). EXCLUSIVE LOOP is now LOOP: several tiles
    can loop, taking turns (a right-click or hold still goes first).
    UNDER THE HOOD: its two tick boxes side by side at the top, CLEAR and
    a new COPY (the whole list as text, like COPY on the BOUGHT list) at
    the bottom.

    Item tooltip (Lazerdiller 11-20: "I would like to see vendor price,
    minimum price, market value etc."): pointing at a tile's item part
    (its icon and name) shows the item's own tooltip - suffix-aware, with
    Auction's price lines (Tooltip.lua) - and a "Sniper target" section
    under it: the target, its mode, the most it pays now, how many it buys,
    the vendor check and the tile's status. Drawn on entering and when the
    tile's data changes, not on every refresh. The rest of the tile keeps
    the price tooltip; no new frame takes the mouse, so clicks are as before.

    Fed only by what the sniper reads anyway (Sniper.board, Sniper.ladders):
    it never sends anything to the server (the + WATCH box's Enter is your
    own search; a right-click only reorders the sniper's own looks). With
    GO off it keeps the last readings and their ages grow. While GO is on
    the wheel never scrolls it.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so
local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local Sniper = A.Sniper

local LB = { tiles = {}, page = 0, pins = {}, pinOrder = {} }
A.LiveBoard = LB

local TILE_W, TILE_H, GAP, PAD = 150, 58, 6, 10
local DOCK_GAP = 4
local PULSE = 1            -- seconds a tile lights up when its reading moves
local PICK_ROWS, PICK_ROW_H = 8, 22
local UP, DOWN = "\226\150\178", "\226\150\188"
local EYE = "Interface\\Icons\\INV_Misc_Eye_01"
LB.EYE = EYE

--- Rows of tiles (Auction » Sniper: 1 to 3).
local function boardRows()
    return math.max(1, math.min(3, math.floor(tonumber(A.Get("sniper.board.rows", 3)) or 3)))
end

--- "0.4s ago" (tenths under 10 s - Parzival 11-14), "12s ago", "3m ago".
local function ago(at)
    if not at then return "" end
    local d = math.max(0, GetTime() - at)
    if d < 10 then return string.format("%.1fs ago", math.floor(d * 10) / 10) end
    local s = math.floor(d)
    if s < 60 then return s .. "s ago" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    return math.floor(s / 3600) .. "h ago"
end
LB.Ago = ago

-- The price arrows (Parzival 11-14: a rectangle showed where the arrow
-- should be - the font hasn't got it). Measured once against a character
-- no font has: a real arrow is a different width from the "missing" box.
-- Without one, "+" and "-".
local arrowsOK
function LB.Arrows()
    if LB.glyphs ~= nil then return LB.glyphs end   -- (tests)
    if arrowsOK ~= nil then return arrowsOK end
    arrowsOK = false
    local ok = pcall(function()
        local fs = M:Label(UIParent, "", "mono", 11, M.color.text)
        fs:Hide()
        fs:SetText(UP)
        local a = fs.GetStringWidth and fs:GetStringWidth()
        fs:SetText("\238\128\128")   -- a private-use character: never in a font
        local b = fs.GetStringWidth and fs:GetStringWidth()
        arrowsOK = type(a) == "number" and type(b) == "number" and a > 0 and math.abs(a - b) > 0.5
    end)
    if not ok then arrowsOK = false end
    return arrowsOK
end

--- A price change: green up, red down (as markets show it).
local function priceChange(c)
    if not c or c == 0 then return "" end
    local arrows = LB.Arrows()
    local mark = arrows and (c > 0 and UP or DOWN) or (c > 0 and "+" or "-")
    return A.ccRole(c > 0 and "green" or "danger") .. mark .. A.MoneyPlain(math.abs(c)) .. "|r"
end
LB.PriceChange = priceChange

--- 227144 -> "227,144".
local function thousands(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local sign, digits = s:match("^(%-?)(%d+)$")
    if not digits then return s end
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    grouped = grouped:gsub("^,", "")
    return sign .. grouped
end
LB.Thousands = thousands

local function itemName(key, fallback)
    local ok, info = pcall(A.KeyInfo, key)
    if ok and info and info.name then return info.name end
    local byID = C_Item and C_Item.GetItemNameByID
    if key and key.itemID and byID then
        local ok2, n = pcall(byID, key.itemID)
        if ok2 and type(n) == "string" and n ~= "" then return n end
    end
    return fallback
end

local function iconOf(tile)
    local key = tile.item and tile.item.key
    local ok, info = pcall(A.KeyInfo, key)
    if ok and info and info.icon then return info.icon end
    local id = (key and key.itemID) or tile.itemID
    local get = C_Item and C_Item.GetItemIconByID
    if id and get then
        local ok2, icon = pcall(get, id)
        if ok2 and icon then return icon end
    end
    return 134400
end

--- Light a tile? Something to buy now - or, watching only, the look's
--- lowest price under the target's (only while GO runs: never stuck on).
local function lit(tile)
    if tile.watching then return false end   -- (a switched-off target: never bought)
    if (tile.under or 0) > 0 then return true end
    return Sniper.running and Sniper.WatchOnly and Sniper.WatchOnly() and tile.item and tile.item.under and true or false
end
LB.Lit = lit

-- Vendor safety (Sniper.VendorHold) on a tile: short enough for line 2.
LB.VENDOR_TEXT = {
    check = "sell 1 to a vendor",
    unsellable = "a vendor won't buy this",
}
LB.VENDOR_TIP = {
    check = "Vendor check: the sniper bought " .. (Sniper.VENDOR_TRY_MAX or 2)
        .. " to make sure a vendor really pays its price - sell one to a vendor and it buys more.",
    unsellable = "A vendor refused this item, so the sniper never buys it under vendor price.",
}

--- Is vendor safety holding this tile's item back? "check" (only while
--- it's under the target's price), "unsellable", or nil.
function LB.VendorHold(tile)
    local item = tile and tile.item
    if not (item and item.key and item.key.itemID) or tile.sell or tile.watch or tile.watching then return nil end
    if not Sniper.VendorHold then return nil end
    local hold = Sniper.VendorHold(tile.def, item.key.itemID)
    if hold == "check" and not item.under then return nil end
    return hold
end

--- A tile's text, on two lines under its name (Parzival 11-14): line 1
--- the price and its change (age on the right), line 2 how many are
--- listed and how that moved ("N under" on the right). Returns title,
--- line 1, the right of line 2, the age, line 2, the target's name for a
--- broad target. (Tests read these.)
--- LB.TileParts: the same, with each change apart from what it follows (the
--- tile shows the changes in their own text, to fade them - 2.8.12):
--- { title, price, priceTail, priceDelta, under, age, count, countDelta,
--- group } - line 1 is price .. priceDelta .. priceTail, line 2 count ..
--- countDelta.
function LB.TileParts(tile)
    local def, item = tile.def, tile.item
    local dim, faint = A.ccRole("textDim"), A.ccRole("textFaint")
    local name = (item and itemName(item.key)) or (type(def.search) == "string" and def.search ~= "" and def.search)
        or Sniper.Describe(def)
    local title = (tile.sell and (A.ccRole("accent") .. "SELL|r ") or "") .. name
    -- 1c is the floor: nothing can be listed for less.
    local floor = (item and item.price == 1) and (faint .. " lowest|r") or ""
    local change = item and priceChange(item.change) or ""
    if change ~= "" then change = "  " .. change end
    local price, tail = "", ""
    if tile.sell then
        price = item and (A.MoneyPlain(item.price) .. floor) or (faint .. "none listed|r")
        tail = dim .. " / min " .. A.MoneyPlain(tile.min or 0) .. "|r"
        if not item then change = "" end
    elseif item then
        price = A.MoneyPlain(item.price) .. floor
    else
        -- No numbers yet: why.
        price = faint .. (tile.why or (tile.at and "none listed") or "waiting for its first look") .. "|r"
        change = ""
    end
    -- How many are listed, and how that moved since the last look.
    local count, countDelta = "", ""
    if item then
        local qc = item.qtyChange
        -- "~": the count from a search's first page of many - at least
        -- that many, until the next look says exactly (Parzival 11-15).
        count = dim .. "x" .. (item.approx and "~" or "") .. thousands(item.qty or 0) .. "|r"
        countDelta = (qc and qc ~= 0) and (A.ccRole(qc > 0 and "green" or "danger") .. " (" .. (qc > 0 and "+" or "-") .. thousands(math.abs(qc)) .. ")|r") or ""
    end
    local under
    local hold = LB.VendorHold(tile)
    if tile.watch or tile.watching then
        under = dim .. "watching|r"
    elseif tile.sell then
        under = (tile.under or 0) > 0 and (A.ccRole("green") .. tile.under .. " to post|r")
            or (dim .. "hold " .. (tile.held or 0) .. "|r")
    elseif (tile.under or 0) > 0 then
        under = A.ccRole("green") .. tile.under .. " under|r"
    elseif hold then
        -- Vendor safety holds it back (Lulweeb 11-19): say so, not
        -- "under your price" / "bought 2" with no reason.
        under = A.ccRole("amber") .. LB.VENDOR_TEXT[hold] .. "|r"
    elseif tile.kept and (tile.kept.bought or 0) > 0 then
        under = dim .. "bought " .. thousands(tile.kept.bought) .. "|r"
    elseif tile.kept and tile.kept.found then
        under = dim .. "found|r"
    elseif item and item.under then
        under = A.ccRole("accent") .. "under your price|r"
    elseif item then
        under = dim .. "0 under|r"
    else
        under = ""
    end
    -- A broad target's tiles carry its name ("Everything").
    local group = tile.group and (faint .. tile.group .. "|r") or ""
    return { title = title, price = price, priceTail = tail, priceDelta = change, under = under,
        age = ago((item and item.at) or tile.at), count = count, countDelta = countDelta, group = group }
end

function LB.TileText(tile)
    local p = LB.TileParts(tile)
    return p.title, p.price .. p.priceDelta .. p.priceTail, p.under, p.age, p.count .. p.countDelta, p.group
end

--- An item's price list from the sniper's last search, with the prices
--- padded to one width so the amounts line up (Parzival 11-14):
--- { { price, qty }, ... } and the width.
--- `max`: how many prices (Sniper.LADDER_ROWS, 8, unless an open list
--- grows on hover).
function LB.LadderRows(ladder, max)
    local rows, width = {}, 0
    max = max or Sniper.LADDER_ROWS or 8
    for i, r in ipairs(ladder and ladder.rows or {}) do
        if i > max then break end
        local p = A.MoneyPlain(r.price)
        if #p > width then width = #p end
        rows[#rows + 1] = { price = p, qty = "x" .. thousands(r.qty or 0) .. (r.own and "  (yours)" or "") }
    end
    for _, r in ipairs(rows) do r.price = r.price .. string.rep(" ", width - #r.price) end
    return rows, width
end

--- HELD BACK on a tile's hover (2.8.13, Yugitoe / a CurseForge user
--- 11-22: listings under the max price on the board, never offered): why
--- its limit is lower than the target's own (tile.maxWhy - Sniper.FindMax)
--- and why what it shows under that isn't taken (tile.heldWhy -
--- Sniper.TileHeldWhy). `maxWhy`: the limit's reason worked out afresh.
function LB.HeldLines(tile, add, maxWhy)
    if not tile or tile.watch or tile.watching or tile.sell then return end
    local mw = maxWhy or tile.maxWhy
    if mw then add("Its limit is lower: " .. mw .. ".", "tipMuted") end
    local hw = tile.heldWhy
    if hw == nil and Sniper.TileHeldWhy then
        local ok, w = pcall(Sniper.TileHeldWhy, tile)
        hw = ok and w or nil
    end
    if hw and hw ~= mw then add("Not taken: " .. hw .. ".", "tipMuted") end
end

--- The tooltip's lines for a tile: { text, role [, right = column 2] }.
--- The short tooltip (sniper.board.concise, on): the item, its rule, how
--- old the prices are, the prices - nothing the tile shows already.
local function shortLines(tile, add, maxRows)
    local def, item = tile.def, tile.item
    local name = (item and itemName(item.key)) or (type(def.search) == "string" and def.search ~= "" and def.search)
        or Sniper.Describe(def)
    add(name, "tipTitle")
    if tile.watching then
        add("Switched off - watching only, never bought.", "tipMuted")
    elseif tile.watch then
        add("Watching - never bought.", "tipMuted")
    elseif tile.sell then
        add("Posts at " .. A.MoneyPlain(tile.min or 0) .. " or more, never under it.")
    elseif tile.max and tile.max >= 1 then
        add("Buys at or under " .. A.MoneyPlain(tile.max) .. " each.")
    end
    LB.HeldLines(tile, add)
    local hold = LB.VendorHold(tile)
    if hold then add(LB.VENDOR_TIP[hold], "tipMuted") end
    local ladder = item and Sniper.Ladder(item.key)
    if ladder and #ladder.rows > 0 then
        add(ago(ladder.at), "tipMuted")
        for _, r in ipairs(LB.LadderRows(ladder, maxRows)) do add(r.price, "tipBody", r.qty) end
    elseif item and item.at then
        add(ago(item.at), "tipMuted")
    end
end

--- `maxRows`: prices in the list (default 8; more in an open list on hover).
function LB.TipLines(tile, maxRows)
    local def, item = tile.def, tile.item
    local out = {}
    local function add(text, role, right) out[#out + 1] = { text, role or "tipBody", right = right } end
    if A.Get("sniper.board.concise", true) ~= false then
        shortLines(tile, add, maxRows)
        return out
    end
    if tile.watch then
        add("Watching: " .. tostring(def.search or "?"), "tipTitle")
        add("On your live board only - never bought. The sniper looks at it while GO is on.")
    else
        add("Target: " .. Sniper.Describe(def), "tipTitle")
    end
    -- Short (sniper.board.concise, on): nothing the tile already shows.
    local full = A.Get("sniper.board.concise", true) == false
    if full and tile.why then add(tile.why:sub(1, 1):upper() .. tile.why:sub(2) .. ".", "tipMuted") end
    if tile.watching then add("Switched off in the Sniper list - shown as watching, never bought.", "tipMuted") end
    if full and tile.kept and (tile.kept.bought or 0) > 0 then
        add("Bought " .. thousands(tile.kept.bought) .. " this session.")
    elseif full and tile.kept and tile.kept.found then
        add("Found this session.")
    end
    if tile.sell then
        add("Posts it when the cheapest other seller asks " .. A.MoneyPlain(tile.min or 0)
            .. " or more - your undercut under them, never under " .. A.MoneyPlain(tile.min or 0) .. ".")
        local held = tile.held or 0
        add("You carry " .. held .. ((tonumber(def.sellQty) or 0) > 0 and (" - posting up to " .. def.sellQty) or " - posting all of it"))
        local run = tile.run
        if run and (run.posted or 0) > 0 then add("Posted so far: " .. run.posted) end
        if held > 0 and tile.itemID then
            local want = math.min(held, (tonumber(def.sellQty) or 0) > 0 and tonumber(def.sellQty) or held)
            add("Deposit for " .. want .. ": " .. A.MoneyPlain(Sniper.DepositFor(tile.itemID, want)), "tipMuted")
        end
        if run and run.sellMine then add("The cheapest listing is yours - nothing to post.", "tipMuted") end
    elseif tile.max and tile.max >= 1 and not tile.watching then
        add("Buys at or under " .. A.MoneyPlain(tile.max) .. " each.")
    elseif item and not (tile.watch or tile.watching) and LB.VendorHold(tile) ~= "unsellable" then
        add("No price for this item yet (its value isn't known) - not bought.", "tipMuted")
    end
    LB.HeldLines(tile, add)
    local hold = LB.VendorHold(tile)
    if hold then add(LB.VENDOR_TIP[hold], "tipMuted") end
    if item and full then
        add((item.approx and "At least " or "") .. thousands(item.qty or 0) .. " listed" .. ((item.qtyChange and item.qtyChange ~= 0)
            and (" (" .. (item.qtyChange > 0 and "+" or "-") .. thousands(math.abs(item.qtyChange)) .. " since the last look)") or ""))
    end
    if item and item.price == 1 then add("1c each is the lowest an item can be listed for.", "tipMuted") end
    local ladder = item and Sniper.Ladder(item.key)
    if ladder and #ladder.rows > 0 then
        add(" ")
        add("Listings at the sniper's last search (" .. ago(ladder.at) .. "):", "tipTitle")
        for _, r in ipairs(LB.LadderRows(ladder, maxRows)) do add(r.price, "tipBody", r.qty) end
    elseif item then
        add(" ")
        add("Lowest price only - right-click the tile for its full listings.", "tipMuted")
    end
    if tile.alsoWatched then add("Also on your watch list - one tile for both.", "tipMuted") end
    -- One line of help; the rest is under "?" on the board (Parzival 11-14).
    add("Click: keep this list open.  ? on the board: more.", "tipHint")
    return out
end

--- The board's controls, for its "?" button.
LB.HELP = "Hover a tile: its prices.\n\n"
    .. "Point at a tile's icon or name: the item's own tooltip (vendor price, lowest now, what you paid - hold the detail key for more), with the tile's sniper target under it.\n\n"
    .. "Click a tile: keep its price list open under it - several can be open at once. Click it again to close it.\n\n"
    .. "Right-click a tile (or its open price list): one search of that item's listings - its lowest price, how many are listed and its price list all update. Works with GO off too. A word search's tiles work the same way, each on its own (a word search with no item on the board yet gets a fresh look instead). Hold the right button and it asks again each time the answer is back, until you let go. (Purchases always go first.)\n\n"
    .. "The small arrow on a tile (when you point at it): that target in the Sniper's list.\n\n"
    .. "X on a tile: a watched item stops being watched; a target's tile hides until the next GO (it comes back by itself if there's something to buy).\n\n"
    .. "ARRANGE: arrows on the tiles to put them in your order - kept for all your characters.\n\n"
    .. "CLEAR: takes your watched items off the board. Your targets' tiles stay - their eye in the Sniper list shows or hides them.\n\n"
    .. "LOOP on a tile (the circle, left of the arrow): like holding the right button, until you click it again - GO or not. Several tiles can loop: they take turns, one search each. A right-click (or hold) on any tile goes first for a moment, then the loops go on. While GO runs, the sniper's usual looks wait while a tile loops or is held: that tile's search is the sniper's search for it - anything under its target's price (any target: exact, word search, category, under vendor, usual or next price, SELL) is queued for the wheel as usual. A tile showing a price under its target's that the sniper won't take says why when you point at it (and the LOG says HELD BACK).\n\n"
    .. "Point at an open price list and it grows down with more prices (Auction \194\187 Sniper).\n\n"
    .. "+ WATCH: put any item on the board - never bought.\n\n"
    .. "UNDER THE HOOD (in the auction window's header): every message sent to the auction house, by any window, with who sent it and how long each took. Only calls that reach the server are listed."

------------------------------------------------------------------ Tiles

local lastWhy, lastWhyAt = nil, 0
--- Say why an asked-for look waits - once, not for every click.
local function sayOnce(msg)
    if not msg then return end
    if msg == lastWhy and GetTime() - lastWhyAt < 10 then return end
    lastWhy, lastWhyAt = msg, GetTime()
    A.Say(msg)
end

-- The item part of a tile (Lazerdiller 11-20): its top row - the icon and
-- the name, up to the name's right edge. Read from where the mouse is, not
-- with a frame of its own: a frame over the icon would take the tile's
-- clicks (open list, right-click hold).
local ITEM_ROW = 28        -- the icon's row: 18 high, 6 from the top, a little under
local ITEM_POLL = 0.05     -- seconds between checks while the mouse is on a tile

--- Is the mouse on this tile's item part (and has it an item to show)?
local function overItem(t)
    if LB.arrange or not (t and t.tile and LB.TipKey(t.tile)) then return false end
    if not t.IsMouseOver then return false end
    local h = (t.GetHeight and t:GetHeight()) or TILE_H
    if type(h) ~= "number" or h <= 0 then h = TILE_H end
    local right = t.GetRight and t:GetRight()
    local nameRight = t.name and t.name.GetRight and t.name:GetRight()
    local cut = 0
    if type(right) == "number" and type(nameRight) == "number" and nameRight < right then cut = right - nameRight end
    return t:IsMouseOver(0, math.max(0, h - ITEM_ROW), 0, -cut) and true or false
end
LB.OverItem = overItem   -- (tests)

--- While the mouse is on a tile: did it move onto or off the item part?
--- Only a change redraws the tooltip.
local function itemPoll(t, elapsed)
    t.itemPollT = (t.itemPollT or 0) + (elapsed or 0)
    if t.itemPollT < ITEM_POLL then return end
    t.itemPollT = 0
    local on = overItem(t)
    if on ~= (LB.hoverItem == t) then
        LB.hoverItem = on and t or nil
        LB:UpdateTip()
    end
end
LB.ItemPoll = itemPoll   -- (tests)

local function makeTile(index)
    local t = F.NewFrame("Button", nil, LB.grid)
    t:SetSize(TILE_W, TILE_H)
    M:CreatePanel(t, "inset")
    -- Left clicks only: the right button is read on its own, down and up,
    -- so holding it can keep a tile coming (Parzival 11-14 - the right
    -- click never reached the tile in the game).
    if t.RegisterForClicks then t:RegisterForClicks("LeftButtonUp") end
    -- Lit when the wheel would take some right now.
    local g = M.color.green or M.color.accent
    t.lit = t:CreateTexture(nil, "BACKGROUND", nil, 1)
    t.lit:SetTexture(M.texture.blank)
    t.lit:SetVertexColor(g[1], g[2], g[3], 0.14)
    t.lit:SetPoint("TOPLEFT", t, "TOPLEFT", 1, -1)
    t.lit:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -1, 1)
    t.lit:Hide()
    -- A moment's glow when the reading moves (price or count).
    local ac = M.color.accent
    t.pulse = t:CreateTexture(nil, "BACKGROUND", nil, 2)
    t.pulse:SetTexture(M.texture.blank)
    t.pulse:SetVertexColor(ac[1], ac[2], ac[3], 0.22)
    t.pulse:SetPoint("TOPLEFT", t, "TOPLEFT", 1, -1)
    t.pulse:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -1, 1)
    t.pulse:Hide()
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.icon:SetSize(18, 18)
    t.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    t.icon:SetPoint("TOPLEFT", t, "TOPLEFT", 6, -6)
    -- X on every tile: a watched item stops being watched; a target's
    -- tile hides until the next GO.
    t.x = F.NewFrame("Button", nil, t)
    t.x:SetSize(14, 14)
    t.x:SetPoint("TOPRIGHT", t, "TOPRIGHT", -3, -3)
    t.x.text = M:Label(t.x, "\195\151", "body", 12, M.color.textMuted)
    t.x.text:SetPoint("CENTER", t.x, "CENTER", 0, 0)
    t.x:SetScript("OnClick", function(self) LB:CloseTile(self:GetParent()) end)
    W.AttachTooltip(t.x, "Off the board", function()
        local tile = t.tile
        if tile and tile.watch then return "Stops watching this item - it comes off your live board." end
        return "Hides this tile until the next GO. It comes back by itself if there's something to buy."
    end)
    t.x:Hide()
    -- Go to its target in the Sniper list: only while you point at the
    -- tile (Parzival 11-14 - a click no longer does it).
    t.go = F.NewFrame("Button", nil, t)
    t.go:SetSize(16, 14)
    t.go:SetPoint("RIGHT", t.x, "LEFT", -2, 0)
    t.go.text = M:Label(t.go, "\194\187", "body", 13, M.color.accent)
    t.go.text:SetPoint("CENTER", t.go, "CENTER", 0, 0)
    t.go:SetScript("OnClick", function() LB:GoToTarget(t) end)
    W.AttachTooltip(t.go, "Go to target", "Shows this target in the Sniper's list.")
    t.go:SetScript("OnLeave", function()
        if not (t.IsMouseOver and t:IsMouseOver()) then LB:HoverOff(t) end
    end)
    t.go:SetScript("OnEnter", function() t.hovered = true end)
    t.go:Hide()
    -- LOOP (Parzival 11-14): this tile's look - and one item's listings -
    -- every cycle until switched off; one tile at a time.
    t.loop = F.NewFrame("Button", nil, t)
    t.loop:SetSize(14, 14)
    t.loop:SetPoint("RIGHT", t.go, "LEFT", -2, 0)
    t.loop.icon = t.loop:CreateTexture(nil, "ARTWORK")
    t.loop.icon:SetAllPoints(t.loop)
    t.loop.icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
    t.loop:SetScript("OnClick", function() LB:ToggleLoop(t) end)
    W.AttachTooltip(t.loop, "Loop", function()
        local tile = t.tile
        if tile and Sniper.IsLooping(tile.def, tile.item and tile.item.key) then
            local n = Sniper.Loops and #Sniper.Loops() or 1
            if n > 1 then
                return "Looping: this tile's prices are checked again and again, taking turns with the other " .. (n - 1) .. " looping tile" .. (n == 2 and "" or "s") .. ". Click to stop."
            end
            return "Looping: this tile's prices are checked again each time the answer is back. Click to stop."
        end
        return "Checks this tile's prices again and again - the next check as soon as the last answer is back and the server is ready - until you click again. Loop several tiles and they take turns. Works with GO off too."
    end)
    t.loop:SetScript("OnLeave", function()
        if not (t.IsMouseOver and t:IsMouseOver()) then LB:HoverOff(t) end
    end)
    t.loop:Hide()
    -- ARRANGE: move this tile's group (its target, or the watched item).
    local function move(delta) LB:MoveTile(t, delta) end
    if W.ArrowButtons then
        t.arrows = W:ArrowButtons(t, function() move(-1) end, function() move(1) end, 14)
    end
    if t.arrows then
        t.arrows:SetPoint("TOPLEFT", t, "TOPLEFT", 3, -3)
        if t.arrows.up and t.arrows.up.SetTooltip then
            t.arrows.up:SetTooltip("Earlier", "Moves this tile (with the rest of its target's) one place earlier on the board. Kept for all your characters.")
            t.arrows.down:SetTooltip("Later", "Moves this tile (with the rest of its target's) one place later on the board.")
        end
        t.arrows:Hide()
    end
    t.eye = t:CreateTexture(nil, "OVERLAY")
    t.eye:SetSize(12, 12)
    t.eye:SetTexture(EYE)
    t.eye:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    t.eye:SetPoint("RIGHT", t.x, "LEFT", -2, 0)
    t.eye:Hide()
    t.group = M:Label(t, "", "mono", 9, M.color.textFaint)
    t.group:SetPoint("RIGHT", t.x, "LEFT", -2, 0)
    t.group:SetJustifyH("RIGHT")
    t.group:SetWordWrap(false)
    t.group:SetWidth(64)
    t.name = M:Label(t, "", "body", 11, M.color.text)
    t.name:SetPoint("LEFT", t.icon, "RIGHT", 5, 0)
    t.name:SetPoint("RIGHT", t, "RIGHT", -6, 0)
    t.name:SetJustifyH("LEFT")
    t.name:SetWordWrap(false)
    -- Two lines under the name: the price and its change with the age on
    -- the right; the count and its change with "N under" on the right.
    t.age = M:Label(t, "", "mono", 9, M.color.textFaint)
    t.age:SetPoint("TOPRIGHT", t, "TOPRIGHT", -6, -29)
    t.age:SetJustifyH("RIGHT")
    t.price = M:Label(t, "", "mono", 11, M.color.text)
    t.price:SetPoint("TOPLEFT", t.icon, "BOTTOMLEFT", 0, -5)
    t.price:SetPoint("RIGHT", t.age, "LEFT", -4, 0)
    t.price:SetJustifyH("LEFT")
    t.price:SetWordWrap(false)
    t.change = M:Label(t, "", "body", 10, M.color.textDim)   -- "N under", right of line 2
    t.change:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -6, 6)
    t.change:SetJustifyH("RIGHT")
    t.change:SetWordWrap(false)
    t.count = M:Label(t, "", "mono", 10, M.color.textDim)
    t.count:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 6, 6)
    t.count:SetPoint("RIGHT", t.change, "LEFT", -4, 0)
    t.count:SetJustifyH("LEFT")
    t.count:SetWordWrap(false)
    -- The changes ("▼3c", "(+20)") in their own text right after the price
    -- and the count, so they can fade (Parzival 11-20 - CHANGE MARKERS).
    t.priceDelta = M:Label(t, "", "mono", 11, M.color.text)
    t.priceDelta:SetJustifyH("LEFT")
    t.priceDelta:SetWordWrap(false)
    t.countDelta = M:Label(t, "", "mono", 10, M.color.textDim)
    t.countDelta:SetJustifyH("LEFT")
    t.countDelta:SetWordWrap(false)
    t.more = M:Label(t, "", "body", 12, M.color.textMuted)
    t.more:SetPoint("CENTER", t, "CENTER", 0, 0)
    t:SetScript("OnClick", function(self, button) LB:Click(self, button) end)
    t:SetScript("OnMouseDown", function(self, button) if button == "RightButton" then LB:RightDown(self) end end)
    t:SetScript("OnMouseUp", function(self, button) if button == "RightButton" then LB:RightUp(self) end end)
    t:SetScript("OnEnter", function(self)
        -- Your mouse wins over a find's tooltip (that find stays unpinned).
        if LB.pinnedFind and LB.tipTile ~= self then LB.pinSkip = LB.pinnedFind end
        LB.hovering = self
        LB.hoverItem = overItem(self) and self or nil
        LB:HoverOn(self)
        self.itemPollT = 0
        self:SetScript("OnUpdate", itemPoll)
        LB:UpdateTip()
    end)
    t:SetScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        if LB.hoverItem == self then LB.hoverItem = nil end
        if LB.hovering == self then LB.hovering = nil end
        local onChild = (self.go:IsShown() and self.go.IsMouseOver and self.go:IsMouseOver())
            or (self.loop:IsShown() and self.loop.IsMouseOver and self.loop:IsMouseOver())
        if not onChild then LB:HoverOff(self) end
        LB:UpdateTip()
    end)
    LB.tiles[index] = t
    return t
end

--- A tile whose reading just moved lights up for PULSE seconds - once per
--- change (unless switched off: sniper.board.pulse).
local function pulse(t, item)
    local at, seq = item and item.changedAt, item and item.changeSeq
    if not (at and seq) or t.pulsedFor == seq then return end
    t.pulsedFor = seq
    if A.Get("sniper.board.pulse", true) == false then return end
    if GetTime() - at > PULSE then return end
    t.pulse:Show()
    local token = {}
    t.pulseToken = token
    if C_Timer and C_Timer.After then
        C_Timer.After(PULSE, function() if t.pulseToken == token then t.pulse:Hide() end end)
    end
end

-- CHANGE MARKERS (Parzival 11-20, 11-21): a tile's price and count
-- changes ("-3c", "(+20)") stay in full for as long as what they mark is
-- still the tile's latest reading - a LOOP's next reading with nothing
-- moved keeps them, however long that is. Once the tile's reading moves
-- again (a new change: a marker the new change doesn't replace fades) or
-- its item is gone, they fade out over DELTA_FADE. One shared clock
-- (LB.fader) runs only while a marker is fading - no tile has its own,
-- and nothing runs while they're all steady or gone.
LB.DELTA_FADE = 1.5
LB.fading = {}   -- tile frame -> true, while one of its markers fades

--- How visible a marker that started fading at `fadeAt` is now (1 to 0);
--- 1 while it isn't fading (fadeAt nil).
function LB.DeltaAlpha(fadeAt, t)
    if not fadeAt then return 1 end
    local a = 1 - ((t or GetTime()) - fadeAt) / LB.DELTA_FADE
    if a > 1 then return 1 end
    return a > 0 and a or 0
end

-- Each marker's state on its tile: t.marks.price / t.marks.count =
-- { text, seq = the change it belongs to, fadeAt = when it began fading }.
local function marksOf(t)
    if not t.marks then t.marks = { price = {}, count = {} } end
    return t.marks
end
LB.MarksOf = marksOf   -- (tests)

--- One marker at its alpha now: true while it's still fading.
local function paintMark(fs, m, at)
    if not m.text then
        fs:SetText("")
        return false
    end
    local a = LB.DeltaAlpha(m.fadeAt, at)
    if a <= 0 then
        fs:SetText("")
        m.text, m.fadeAt = nil, nil   -- (m.seq stays: that change isn't shown again)
        return false
    end
    fs:SetAlpha(a)
    return m.fadeAt ~= nil
end

--- A tile's markers at their alpha now: true while one is still fading.
local function paintDelta(t, at)
    local marks = marksOf(t)
    local p = paintMark(t.priceDelta, marks.price, at)
    local c = paintMark(t.countDelta, marks.count, at)
    return p or c
end

local fader = CreateFrame("Frame")
LB.fader = fader
local fadeTick = 0
local function fadeStep(_, elapsed)
    fadeTick = fadeTick + (elapsed or 0)
    if fadeTick < 0.03 then return end   -- (about 30 steps a second is smooth)
    fadeTick = 0
    local at = GetTime()
    for t in pairs(LB.fading) do
        if not (t:IsVisible() and paintDelta(t, at)) then LB.fading[t] = nil end
    end
    if next(LB.fading) == nil then fader:SetScript("OnUpdate", nil) end
end
LB.FadeStep = function(elapsed) fadeStep(nil, elapsed or 1) end   -- (tests)

--- A change's text right after the text it belongs to (inside its line).
local function placeDelta(fs, base)
    local w = base.GetStringWidth and base:GetStringWidth() or 0
    local room = base.GetWidth and base:GetWidth() or 0
    if room > 0 and w > room then w = room end
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", base, "LEFT", w, 0)
    fs:SetPoint("RIGHT", base, "RIGHT", 0, 0)
end

--- One marker from the tile's reading: a new change shows it in full; the
--- same change keeps it in full; a newer change without this marker, or
--- no reading any more, starts it fading - from when that happened
--- (`from`), so one that stopped being current while the board was shut
--- is already gone when it opens.
local function fillMark(fs, m, item, seq, text, from)
    if item and text ~= "" then
        local mark = seq or ("?" .. text)
        if mark ~= m.seq then
            m.seq, m.text, m.fadeAt = mark, text, nil
            fs:SetText(text)
        end
    elseif m.text and not m.fadeAt and (not item or seq == nil or seq ~= m.seq) then
        m.fadeAt = from
    end
end

--- A tile frame showing another tile (or none): its markers start over.
local function clearDelta(t)
    t.marks, t.marksFor = nil, nil
    t.priceDelta:SetText("")
    t.countDelta:SetText("")
    LB.fading[t] = nil
end

--- Whose markers a tile's are: a one-item tile's (EXACT, SELL, a watched
--- item) by its group, so they fade when its item is gone ("none listed")
--- instead of vanishing; a word search's tile by its item.
local function marksKey(tile)
    if tile.watch or (tile.def and not Sniper.BroadTarget(tile.def)) then return tile.groupKey or tile.key end
    return tile.key
end

--- The tile's markers from its reading (see CHANGE MARKERS above).
local function fillDelta(t, tile, p)
    local item = tile.item
    local mk = marksKey(tile)
    if t.marksFor ~= mk then
        clearDelta(t)
        t.marksFor = mk
    end
    -- (Which change: its number - or, without one, when it was read.)
    local seq = item and (item.changeSeq or item.changedAt)
    local marks, at = marksOf(t), GetTime()
    local from = math.min(at, tonumber(item and item.changedAt or tile.at) or at)
    fillMark(t.priceDelta, marks.price, item, seq, p.priceDelta, from)
    fillMark(t.countDelta, marks.count, item, seq, p.countDelta, from)
    placeDelta(t.priceDelta, t.price)
    placeDelta(t.countDelta, t.count)
    if paintDelta(t, at) then
        if not LB.fading[t] then
            LB.fading[t] = true
            fader:SetScript("OnUpdate", fadeStep)
        end
    else
        LB.fading[t] = nil
    end
end

local function fillTile(t, tile)
    if t.tile and t.tile.key ~= tile.key then
        t.pulse:Hide()
        t.pulsedFor = nil
    end
    t.tile, t.moreCount = tile, nil
    t.more:SetText("")
    local p = LB.TileParts(tile)
    local title, change, age, group = p.title, p.under, p.age, p.group
    t.ageAt = (tile.item and tile.item.at) or tile.at
    t.group:SetText(group)
    t.groupOn = group ~= "" and not tile.watch
    t.icon:SetTexture(iconOf(tile))
    t.icon:Show()
    t.name:SetText(title)
    t.price:SetText(p.price .. p.priceTail)
    t.count:SetText(p.count)
    fillDelta(t, tile, p)
    t.change:SetText(change)
    t.age:SetText(age)
    t.lit:SetShown(lit(tile))
    t.eyeOn = (tile.watch or tile.alsoWatched) and true or false
    t.x:Show()
    local hovered = t.hovered and true or false
    t.eye:SetShown(t.eyeOn and not hovered)
    t.group:SetShown(t.groupOn and not hovered)
    -- LOOP: shown while you point at the tile, or while it loops (lit).
    -- (A word search's tiles loop one by one - Parzival 11-18.)
    local looping = Sniper.IsLooping(tile.def, tile.item and tile.item.key)
    t.loop:SetShown(hovered or looping)
    t.loop.icon:SetVertexColor(1, 1, 1, looping and 1 or 0.45)
    t.name:ClearAllPoints()
    t.name:SetPoint("LEFT", t.icon, "RIGHT", 5, 0)
    if t.loop:IsShown() then
        t.name:SetPoint("RIGHT", t.loop, "LEFT", -3, 0)
    elseif t.eyeOn then
        t.name:SetPoint("RIGHT", t.eye, "LEFT", -3, 0)
    elseif t.groupOn then
        t.name:SetPoint("RIGHT", t.group, "LEFT", -3, 0)
    else
        t.name:SetPoint("RIGHT", t.go, "LEFT", -3, 0)
    end
    if t.arrows then
        t.arrows:SetShown(LB.arrange and true or false)
        t.icon:SetShown(not LB.arrange)
    end
    pulse(t, tile.item)
end

local function fillMore(t, n)
    t.tile, t.moreCount = nil, n
    t.icon:Hide()
    t.group:Hide()
    t.eye:Hide()
    t.go:Hide()
    t.loop:Hide()
    if t.arrows then t.arrows:Hide() end
    t.x:Hide()
    t.pulse:Hide()
    t.name:SetText("")
    t.price:SetText("")
    t.count:SetText("")
    clearDelta(t)
    t.change:SetText("")
    t.age:SetText("")
    t.lit:Hide()
    t.more:SetText("+" .. n .. " more")
end

--- Pointing at a tile: its go-to-target arrow shows (a target's tile).
function LB:HoverOn(t)
    if not t.tile then return end
    t.hovered = true
    t.go:SetShown(not t.tile.watch)
    t.loop:Show()
    t.eye:Hide()
    t.group:Hide()
end

function LB:HoverOff(t)
    t.hovered = nil
    t.go:Hide()
    if t.tile then
        t.loop:SetShown(Sniper.IsLooping(t.tile.def, t.tile.item and t.tile.item.key))
        t.eye:SetShown(t.eyeOn and true or false)
        t.group:SetShown(t.groupOn and true or false)
    end
end

--- LOOP on or off for a tile (several may loop - they take turns).
function LB:ToggleLoop(t)
    local tile = t and t.tile
    if not tile then return end
    local on = not Sniper.IsLooping(tile.def, tile.item and tile.item.key)
    local ok, why = Sniper.SetLoop(tile.def, tile.watch, tile.item and tile.item.key, on)
    if on and not ok then sayOnce(why) end
    self:Refresh()
end

--- The go-to arrow: the tile's target in the Sniper list.
function LB:GoToTarget(t)
    local tile = t and t.tile
    if tile and not tile.watch and A.SniperUI and A.SniperUI.Focus then A.SniperUI.Focus(tile.def) end
end

------------------------------------------------------- + WATCH and its pick list

local function say(msg) if msg then A.Say(msg) end end

--- Watch an item (the pick list, a drop, Shift+click, Browse's WATCH).
function LB:AddWatch(itemID, name, suffix)
    local ok, why = Sniper.Watch(itemID, name, suffix)
    if ok then
        if self.watchBox then self.watchBox:SetText("") end
        self:HidePicks()
        say((name or "That item") .. " is on your live board - never bought, looked at while GO is on.")
    else
        say(why)
    end
    self:Refresh()
    return ok
end

function LB:BuildPicks()
    local pick = F.NewFrame("Frame", nil, self.frame)
    pick:SetFrameStrata("DIALOG")
    pick:SetToplevel(true)
    pick:EnableMouse(true)
    M:CreatePanel(pick, "menu")
    pick:SetPoint("TOPRIGHT", self.watchBox, "BOTTOMRIGHT", 0, -2)
    pick:SetWidth(340)
    pick.rows = {}
    for i = 1, PICK_ROWS + 1 do
        local r = F.NewFrame("Button", nil, pick)
        r:SetHeight(PICK_ROW_H)
        r:SetPoint("TOPLEFT", pick, "TOPLEFT", 6, -6 - (i - 1) * PICK_ROW_H)
        r:SetPoint("RIGHT", pick, "RIGHT", -6, 0)
        local hl = r:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints(r)
        hl:SetTexture(M.texture.blank)
        local soft = M.color.blueSoft or M.color.accent
        hl:SetVertexColor(soft[1], soft[2], soft[3], soft[4] or 0.25)
        hl:Hide()
        r.hl = hl
        r.left = M:Label(r, "", "body", 12, M.color.text)
        r.left:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.left:SetPoint("RIGHT", r, "RIGHT", -100, 0)
        r.left:SetJustifyH("LEFT")
        r.left:SetWordWrap(false)
        r.right = M:Label(r, "", "mono", 11, M.color.textMuted)
        r.right:SetPoint("RIGHT", r, "RIGHT", -6, 0)
        r.right:SetJustifyH("RIGHT")
        r:SetScript("OnEnter", function(b) if b.pickItem then b.hl:Show() end end)
        r:SetScript("OnLeave", function(b) b.hl:Hide() end)
        r:SetScript("OnClick", function(b)
            local e = b.pickItem
            if not e then return end
            if e.watching then say((e.name or "That item") .. " is already on your live board.") return end
            LB:AddWatch(e.itemID, e.name, e.suffix)
        end)
        pick.rows[i] = r
    end
    pick:Hide()
    self.pick = pick
end

--- The pick list: `list` of { itemID, name, watching, bags, price }, with
--- `note` (a line that can't be clicked) under them.
function LB:ShowPicks(list, note)
    local pick = self.pick
    if not pick then return end
    local n = 0
    for i, r in ipairs(pick.rows) do
        local e = list[i]
        if e and i <= PICK_ROWS then
            n = i
            r.pickItem = e
            r.left:SetText((e.watching and A.ccRole("textDim") or "") .. (e.name or ("item " .. e.itemID)) .. (e.watching and "|r" or ""))
            local right
            if e.watching then right = "watching"
            elseif (e.bags or 0) > 0 then right = e.bags .. " in bags"
            elseif e.price then right = "from " .. A.MoneyPlain(e.price) end
            r.right:SetText(right or "")
            r:Show()
        else
            r.pickItem = nil
            r:Hide()
        end
    end
    if note then
        n = n + 1
        local r = pick.rows[n]
        r.pickItem = nil
        r.left:SetText(A.ccRole("textDim") .. note .. "|r")
        r.right:SetText("")
        r:Show()
    end
    if n == 0 then pick:Hide() return end
    pick:SetHeight(n * PICK_ROW_H + 12)
    pick:Show()
end

function LB:HidePicks()
    if self.pick then self.pick:Hide() end
end

--- Typing in + WATCH: the items you could mean (2+ letters).
function LB:Suggest(text)
    local q = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #q < 2 then self:HidePicks() return end
    local list = Sniper.WatchSuggest(q, PICK_ROWS)
    self:ShowPicks(list, #list == 0 and "No item by that name known yet - press Enter to search the auction house." or nil)
end

--- Enter in + WATCH: ask the auction house (a search of your own, like
--- Browse's); its answer becomes the pick list.
function LB:SearchAH(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if not A.IsOpen() then say("open the auction house first.") return false end
    if #text < 2 then say("type at least 2 letters.") return false end
    self.ahSearch = text
    A.Browse:Send({ searchString = text, filters = {}, itemClassFilters = {} }, false, "watchpick")
    self:ShowPicks({}, "Searching the auction house...")
    return true
end

A:On("BROWSE_UPDATED", function(results)
    if A.Browse.owner ~= "watchpick" or not LB.ahSearch then return end
    local list, seen = {}, {}
    for _, r in ipairs(results or {}) do
        local key = r.itemKey
        local id = key and key.itemID
        local k = key and A.KeyId(key)
        if id and not seen[k] then
            seen[k] = true
            local suffix = (key.itemSuffix or 0) ~= 0 and key.itemSuffix or nil
            list[#list + 1] = { itemID = id, suffix = suffix, name = itemName(key, "item " .. id),
                watching = Sniper.IsWatched(id, suffix), price = r.minPrice }
        end
    end
    LB:ShowPicks(list, #list == 0 and ("Nothing listed by that name right now.") or nil)
end)

--- Shift+click (UI/Browse.lua sends it here while the box has the cursor).
function LB:TakeLink(link)
    if type(link) ~= "string" then return false end
    local id = tonumber(link:match("item:(%-?%d+)"))
    if not id then return false end
    local suffix = tonumber(link:match("item:%-?%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)"))
    local name = link:match("%[(.+)%]")
    return self:AddWatch(id, name, (suffix and suffix ~= 0) and suffix or nil)
end

--- An item held on the cursor dropped on the box.
function LB:TakeCursor()
    if not GetCursorInfo then return false end
    local kind, id, link = GetCursorInfo()
    if kind ~= "item" or not id then return false end
    if ClearCursor then ClearCursor() end
    if type(link) == "string" then return self:TakeLink(link) end
    return self:AddWatch(id)
end

--- Is the + WATCH box being typed in? (Shift+click then watches.)
function LB:HasWatchFocus()
    local box = self.watchBox and self.watchBox.editBox
    return box and box.HasFocus and box:HasFocus() and true or false
end

------------------------------------------------ Hover tooltip, open price lists

--- Is this one of the board's tiles?
local function ours(frame)
    for _, t in ipairs(LB.tiles) do if t == frame then return true end end
    return false
end

--- Show a tile's tooltip. `kind`: nil (your mouse) or "find" (put there by
--- the board for a find waiting to be bought).
--- Right beside the tile (Parzival 11-14: it opened far off to the right)
--- - on its left when the tile is in the screen's right half. (The owner
--- is set already, with ANCHOR_NONE.)
local function placeBeside(t)
    GameTooltip:ClearAllPoints()
    local right = t.GetRight and t:GetRight()
    local width = UIParent.GetWidth and UIParent:GetWidth()
    local scale = (t.GetEffectiveScale and t:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    if type(right) == "number" and type(width) == "number" and right * scale > width * 0.6 then
        GameTooltip:SetPoint("TOPRIGHT", t, "TOPLEFT", -2, 0)
        LB.tipSide = "left"
    else
        GameTooltip:SetPoint("TOPLEFT", t, "TOPRIGHT", 2, 0)
        LB.tipSide = "right"
    end
end

function LB:ShowTip(t, kind)
    if not (t and t:IsShown()) then return end
    if kind then
        GameTooltip:SetOwner(t, "ANCHOR_BOTTOMLEFT")
    else
        GameTooltip:SetOwner(t, "ANCHOR_NONE")
        placeBeside(t)
    end
    if t.moreCount then
        GameTooltip:SetText(t.moreCount .. " more on the board", 1, 1, 1)
        Kit.TipLine("Click: the next tiles." .. (Sniper.running and "" or " The mouse wheel works too while GO is off."), "tipHint", true)
    elseif t.tile then
        for i, line in ipairs(LB.TipLines(t.tile)) do
            if i == 1 then
                GameTooltip:SetText(line[1], 1, 1, 1)
            elseif line.right and GameTooltip.AddDoubleLine then
                -- A price and its amount: two columns, lined up.
                local r, g, b = Kit.TipRGB(line[2])
                GameTooltip:AddDoubleLine(line[1], line.right, r, g, b, r, g, b)
            else
                Kit.TipLine(line[1] .. (line.right and ("  " .. line.right) or ""), line[2], true)
            end
        end
        if kind == "find" then
            Kit.TipLine(Sniper.WatchOnly and Sniper.WatchOnly() and "Found - watching only, nothing is bought."
                or "Ready to buy - spin the wheel. PASS (over the board) lets it go.", "tipHint", true)
        end
    end
    GameTooltip:Show()
    self.tipTile, self.tipPinned = t, kind
end

--- The tile on the board now with this key, or nil.
local function frameFor(key)
    for _, t in ipairs(LB.tiles) do
        if t:IsShown() and t.tile and t.tile.key == key then return t end
    end
end

--- The tile showing a queued find, or nil.
local function tileFor(e)
    for _, t in ipairs(LB.tiles) do
        local tile = t:IsShown() and t.tile
        local it = tile and tile.item
        if it and e.run and (tile.def == e.run.def or tile.def == e.run.newDef)
            and (it.keyId == e.keyId or (e.commodity and it.key and it.key.itemID == e.itemID)) then
            return t
        end
    end
end

--- The hover tooltip, kept live: the tile your mouse is on (one whose list
--- is open already shows nothing more); else the find waiting to be bought,
--- under its tile - until it's bought or gone, or you point at another.
function LB:UpdateTip()
    local find = Sniper.running and Sniper.queue[1] or nil
    if self.pinnedFind ~= find then self.pinnedFind = nil end
    local h = self.hovering
    if h and h:IsShown() and (h.tile or h.moreCount) then
        if h.tile and self.hoverItem == h and LB.TipKey(h.tile) then
            -- On its icon or name: the item's own tooltip (Lazerdiller
            -- 11-20) - its list being open doesn't matter, it says more.
            self:ShowItemTip(h)
        elseif h.tile and self.pins[h.tile.key] then
            -- Its list is open already: nothing more.
            if self.tipTile then
                self.tipTile, self.tipPinned = nil, nil
                GameTooltip:Hide()
            end
        else
            self:ShowTip(h, nil)
        end
        return
    end
    if find and self.pinSkip ~= find then
        -- Never over someone else's tooltip (a bag item you're pointing at).
        local owner = GameTooltip.GetOwner and GameTooltip:GetOwner()
        if not (GameTooltip:IsShown() and owner and not ours(owner)) then
            local t = tileFor(find)
            if t and not self.pins[t.tile.key] then
                self.pinnedFind = find
                self:ShowTip(t, "find")
                return
            end
        end
    end
    if self.tipTile then
        self.tipTile, self.tipPinned = nil, nil
        GameTooltip:Hide()
    end
end

------------------------------------- The item's own tooltip (Lazerdiller 11-20)

--- The item key a tile's item tooltip shows (suffix and level from the
--- tile's reading), or nil: a tile with no item yet keeps its price tooltip.
function LB.TipKey(tile)
    if not tile then return nil end
    local key = tile.item and tile.item.key
    if key and key.itemID then return key end
    local e = tile.entry
    local id = tile.itemID or (e and e.itemID)
    if not id then return nil end
    return { itemID = id, itemLevel = 0, itemSuffix = (e and e.suffix) or 0, battlePetSpeciesID = 0 }
end

--- "Buy: Usual 60%", "Buy: Under vendor", "Sell" - the Sniper list's mode.
local function modeLine(def)
    if def.sell then return "Sell" end
    local ui = A.SniperUI and A.SniperUI.ModeText
    local ok, m = false, nil
    if ui then ok, m = pcall(ui, def) end
    if not (ok and type(m) == "string") then return nil end
    return "Buy: " .. (m:gsub(": ", " "))
end

--- How many a target buys: "Buys up to 20 (12 left), spending up to 2g."
local function qtyLine(def, r)
    local n = tonumber(def.maxQty)
    -- COUNT DOWN: the run's own limit (its purchases already came off the
    -- saved HOW MANY - counted once).
    if r and Sniper.QtyCap then n = Sniper.QtyCap(r) or n end
    local s
    if def.countDown and n == 0 and not def.sell then
        s = "Counted down to 0 - set HOW MANY again to buy more"
    elseif n and n > 0 then
        local done = r and ((r.have or 0) + (r.bought or 0)) or 0
        s = "Buys up to " .. thousands(n) .. (done > 0 and (" (" .. thousands(math.max(0, n - done)) .. " left)") or "")
    else
        s = "Buys every one at or under that price"
    end
    local cap = tonumber(def.spendCap)
    if cap and cap > 0 then s = s .. ", spending up to " .. A.MoneyPlain(cap) end
    return s .. "."
end

--- Is this tile's item the find the wheel buys next?
local function isNext(tile)
    local e = Sniper.running and Sniper.queue and Sniper.queue[1]
    local it = tile.item
    if not (e and it and e.run) then return false end
    return (tile.def == e.run.def or tile.def == e.run.newDef)
        and (it.keyId == e.keyId or (e.commodity and it.key and it.key.itemID == e.itemID)) and true or false
end

--- The "Sniper target" section under a tile's item tooltip: { text, role }.
--- (Tests read these.)
function LB.TargetLines(tile)
    local out = {}
    local function add(text, role) out[#out + 1] = { text, role or "tipBody" } end
    if not tile then return out end
    local def, item = tile.def or {}, tile.item
    if tile.watch then
        add("Watched item", "tipTitle")
        add("On your live board only - never bought.", "tipMuted")
    else
        add("Sniper target", "tipTitle")
        add("Target: " .. Sniper.Describe(def))
        local mode = modeLine(def)
        if mode then add(mode) end
        if tile.watching then
            add("Switched off - watching only, never bought.", "tipMuted")
        elseif tile.sell then
            add("Posts at " .. A.MoneyPlain(tile.min or 0) .. " or more, never under it.")
            local want = tonumber(def.sellQty)
            add("You carry " .. thousands(tile.held or 0) .. ((want and want > 0) and (" - posting up to " .. thousands(want)) or " - posting all of it") .. ".")
        else
            local key = item and item.key
            local id = (key and key.itemID) or tile.itemID
            -- (2.8.13: the limit the find check uses - Sniper.FindMax.)
            local ok, max, mwhy, before = pcall(Sniper.FindMax, def, id, key and key.itemSuffix)
            if not ok then max, mwhy, before = tile.max, nil, nil end
            if max and max >= 1 then
                add("Pays up to " .. A.MoneyPlain(max) .. " each now"
                    .. (before and " (a copper under what a vendor sells it for)" or "") .. ".")
            elseif max and mwhy then
                -- (Capped to nothing - an Exact target with no known price:
                -- HeldLines below says so.)
            elseif LB.VendorHold(tile) ~= "unsellable" then
                add("No price for this item yet (its value isn't known) - not bought.", "tipMuted")
            end
            add(qtyLine(def, tile.run))
            LB.HeldLines(tile, add, mwhy)
        end
        local hold = LB.VendorHold(tile)
        if hold then add(LB.VENDOR_TIP[hold], "tipMuted") end
        -- The tile's own status, as the tile says it.
        local _, _, under = LB.TileText(tile)
        if under and under ~= "" and not tile.watching then
            add("Now: " .. under .. (isNext(tile) and (A.ccRole("green") .. " - next on the wheel|r") or ""))
        end
    end
    if tile.why then add(tile.why:sub(1, 1):upper() .. tile.why:sub(2) .. ".", "tipMuted") end
    if tile.alsoWatched then add("Also on your watch list - one tile for both.", "tipMuted") end
    return out
end

--- The section, added to the item tooltip - by the game's tooltip
--- post-call (after Tooltip.lua's price lines, so a redraw for the detail
--- key or a name arriving keeps it), or straight after when that didn't run.
local function addSection(tip)
    local t = LB.tipTile
    if tip ~= GameTooltip or LB.tipPinned ~= "item" or not (t and t.tile) then return end
    if not (tip.GetOwner and tip:GetOwner() == t) then return end
    LB.sectionDrawn = true
    local lines = LB.TargetLines(t.tile)
    if #lines == 0 then return end
    tip:AddLine(" ")
    for _, l in ipairs(lines) do Kit.TipLine(l[1], l[2], true) end
    tip:Show()
end

-- Registered on the first item tooltip, so it runs after Tooltip.lua's
-- (which loads after this file).
local postHooked = false
local function hookPost()
    if postHooked then return end
    local P, T = TooltipDataProcessor, Enum and Enum.TooltipDataType
    if not (P and P.AddTooltipPostCall and T and T.Item) then return end
    postHooked = true
    P.AddTooltipPostCall(T.Item, function(tip)
        if LB.tipPinned ~= "item" then return end
        local ok, err = pcall(addSection, tip)
        if not ok and not LB.sectionErrored then
            LB.sectionErrored = true
            if A.ReportError then
                A.ReportError(err, "liveboard tooltip", { friendly = "The live board couldn't add its target lines to an item tooltip." })
            end
        end
    end)
end

--- What the item tooltip shows, as one string: the same string, no redraw.
local function itemSig(t)
    local tile = t.tile
    local key = LB.TipKey(tile)
    local item = tile.item
    local parts = { tostring(tile.key), tostring(key and key.itemID), tostring(key and key.itemSuffix),
        tostring(key and key.itemLevel), tostring(item and item.price), tostring(item and item.qty) }
    for _, l in ipairs(LB.TargetLines(tile)) do parts[#parts + 1] = l[1] end
    return table.concat(parts, "\n")
end

--- The item's own tooltip for a tile, beside it: drawn on entering and
--- when the tile's data changes - not on every board refresh.
function LB:ShowItemTip(t)
    local key = t and t.tile and LB.TipKey(t.tile)
    if not key then return end
    local sig = itemSig(t)
    local owner = GameTooltip.GetOwner and GameTooltip:GetOwner()
    if self.tipTile == t and self.tipPinned == "item" and self.itemSig == sig
        and GameTooltip:IsShown() and owner == t then
        return
    end
    self.itemSig = sig
    self.tipTile, self.tipPinned = t, "item"
    self.itemDraws = (self.itemDraws or 0) + 1   -- (tests)
    hookPost()
    self.sectionDrawn = nil
    Kit.ItemTooltip(t, nil, key, false, function() placeBeside(t) end)
    -- No post-call ran (none in this client, or no item data yet): add it now.
    if not self.sectionDrawn then addSection(GameTooltip) end
end

--- An open price list's lines: plain text, the amounts lined up in the
--- list's fixed-width font. (Tests read these.)
function LB.PinText(tile, maxRows)
    local lines = {}
    local title
    -- Short: only how old the prices are, above them (the tile shows the rest).
    if A.Get("sniper.board.concise", true) ~= false then
        for i, line in ipairs(LB.TipLines(tile, maxRows)) do
            if i == 1 then
                title = line[1]
            elseif line.right or line[2] == "tipMuted" and line[1]:find("ago$") then
                lines[#lines + 1] = line.right and (line[1] .. "  " .. line.right) or line[1]
            end
        end
        return title or "", lines
    end
    for i, line in ipairs(LB.TipLines(tile, maxRows)) do
        if i == 1 then
            title = line[1]
        elseif not (line[2] == "tipHint") then
            lines[#lines + 1] = line.right and (line[1] .. "  " .. line.right) or line[1]
        end
    end
    return title or "", lines
end

local function makePin()
    local p = F.NewFrame("Frame", nil, LB.frame)
    -- The board's own strata, over its tiles (round 8: never over the
    -- Settings window).
    p:SetFrameStrata((LB.frame and LB.frame:GetFrameStrata()) or "HIGH")
    p:SetToplevel(true)
    M:CreatePanel(p, "menu")
    p.title = M:Label(p, "", "body", 12, M.color.text)
    p.title:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -6)
    p.title:SetPoint("RIGHT", p, "RIGHT", -22, 0)
    p.title:SetJustifyH("LEFT")
    p.title:SetWordWrap(false)
    p.body = M:Label(p, "", "mono", 11, M.color.text)
    p.body:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -4)
    p.body:SetPoint("RIGHT", p, "RIGHT", -8, 0)
    p.body:SetJustifyH("LEFT")
    p.body:SetJustifyV("TOP")
    p.body:SetWordWrap(true)
    p.close = F.NewFrame("Button", nil, p)
    p.close:SetSize(14, 14)
    p.close:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -4)
    p.close.text = M:Label(p.close, "\195\151", "body", 12, M.color.textMuted)
    p.close.text:SetPoint("CENTER", p.close, "CENTER", 0, 0)
    p.close:SetScript("OnClick", function() if p.key then LB:Unpin(p.key) end end)
    -- Right-click and hold work on the open list as on its tile (Parzival 11-15).
    p:EnableMouse(true)
    p:SetScript("OnMouseDown", function(self, button)
        if button ~= "RightButton" then return end
        local t = self.key and frameFor(self.key)
        if t then LB:RightDown(t) end
    end)
    p:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then LB:RightUp() end
    end)
    -- Pointing at it: it grows down with more prices (round 8).
    p:SetScript("OnEnter", function(self)
        self.hover = true
        LB:RefreshPins()
    end)
    p:SetScript("OnLeave", function(self)
        if self.IsMouseOver and self:IsMouseOver() then return end   -- (on its X)
        self.hover = nil
        LB:RefreshPins()
    end)
    p:Hide()
    return p
end

--- How many prices an open list shows: 8, or - pointed at, with the
--- setting on - as many as fit down to the bottom of the screen (at most
--- what the sniper keeps).
function LB.PinRows(p, t)
    local base = Sniper.LADDER_ROWS or 8
    if not (p and p.hover) or A.Get("sniper.board.expand", true) == false then return base end
    local most = Sniper.LADDER_KEEP or 40
    local bottom = t and t.GetBottom and t:GetBottom()
    if type(bottom) ~= "number" then return most end
    local scale = (t.GetEffectiveScale and t:GetEffectiveScale() or 1) / ((p.GetEffectiveScale and p:GetEffectiveScale()) or 1)
    local room = bottom * scale - 44
    local fit = math.floor(room / 13) - 2
    return math.max(base, math.min(most, fit))
end

--- Draw the open price lists, each under its own tile (one opened later
--- sits over an earlier one). A list whose tile isn't on this page waits,
--- hidden.
function LB:RefreshPins()
    self.pinsDirty = nil
    self.pinPasses = (self.pinPasses or 0) + 1   -- (tests)
    for i, key in ipairs(self.pinOrder) do
        local p = self.pins[key]
        local t = frameFor(key)
        if p and t and t.tile then
            local title, lines = LB.PinText(t.tile, LB.PinRows(p, t))
            p.title:SetText(title)
            p.body:SetText(table.concat(lines, "\n"))
            local h = (p.body.GetStringHeight and p.body:GetStringHeight()) or (#lines * 13)
            if type(h) ~= "number" or h <= 0 then h = #lines * 13 end
            p:SetHeight(h + 34)
            -- The tile, opened downward: as wide as it, over what's below.
            p:ClearAllPoints()
            p:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, 1)
            p:SetPoint("TOPRIGHT", t, "BOTTOMRIGHT", 0, 1)
            if p.SetFrameLevel and t.GetFrameLevel then p:SetFrameLevel((t:GetFrameLevel() or 1) + 20 + i) end
            p:Show()
        elseif p then
            p:Hide()
        end
    end
end

--- Open a tile's price list (several can be open). Closed lists' frames
--- are reused: a frame is never freed in the game, and a new one for every
--- click piled up (round 8 sweep).
LB.pinPool = {}
function LB:Pin(key)
    if not key or self.pins[key] then return end
    local p = table.remove(self.pinPool)
    if p then p.hover = nil end
    self.pins[key] = p or makePin()
    self.pins[key].key = key
    self.pinOrder[#self.pinOrder + 1] = key
    -- (The item's own tooltip stays: the list doesn't say what it does.)
    if self.tipTile and self.tipTile.tile and self.tipTile.tile.key == key and self.tipPinned ~= "item" then
        self.tipTile, self.tipPinned = nil, nil
        GameTooltip:Hide()
    end
    self:RefreshPins()
end

--- Close one (nil: all).
function LB:Unpin(key)
    for i = #self.pinOrder, 1, -1 do
        local k = self.pinOrder[i]
        if key == nil or k == key then
            local p = self.pins[k]
            if p then
                p:Hide()
                p.key, p.hover = nil, nil
                self.pinPool[#self.pinPool + 1] = p
            end
            self.pins[k] = nil
            table.remove(self.pinOrder, i)
        end
    end
    self:UpdateTip()
end

function LB:IsPinned(key) return key and self.pins[key] ~= nil or false end

------------------------------------------------------------------ Clicks

--- A left click: open or close this tile's price list - nothing else
--- (Parzival 11-14). "+N more": the next tiles.
function LB:Click(t, button)
    if button == "RightButton" then return end   -- (read on its own: RightDown)
    if t.moreCount then
        self.page = self.page + 1
        self:Refresh()
        return
    end
    local tile = t.tile
    if not tile then return end
    -- Ctrl/Shift+click on the icon or name: try it on / link it (Wohee 11-22).
    if overItem(t) then
        if A.ModifiedItemClick(function()
            local key = LB.TipKey(tile)
            return key and A.LinkFromKey(key)
        end) then return end
    end
    if self.pins[tile.key] then self:Unpin(tile.key) else self:Pin(tile.key) end
end

--- The right button down: that tile is looked at next - and again every
--- cycle while the button stays down. Clicking it again and again still
--- only ever queues one look for it.
function LB:RightDown(t)
    local tile = t and t.tile
    if not tile then return end
    self.holding = t
    local ok, why = Sniper.HoldLook(tile.def, tile.watch, tile.item and tile.item.key)
    if not ok then
        self.holding = nil
        sayOnce(why)
    else
        sayOnce(why)   -- (only when it has to wait: why)
    end
end

function LB:RightUp(t)
    if self.holding then
        self.holding = nil
        Sniper.HoldLook(nil)
    end
end

--- A tile's X: stop watching a watched item; hide a target's tile until
--- the next GO.
function LB:CloseTile(t)
    local tile = t and t.tile
    if not tile then return end
    self:Unpin(tile.key)
    if tile.watch and tile.entry then
        Sniper.Unwatch(tile.entry.itemID, tile.entry.suffix)
    else
        Sniper.HideTile(tile)
    end
    self:Refresh()
end

--- ARRANGE: move a tile's group one place on the board.
function LB:MoveTile(t, delta)
    local tile = t and t.tile
    if not (tile and tile.groupKey) then return end
    if Sniper.MoveBoardGroup(tile.groupKey, delta, self.groupKeys or {}) then self:Refresh() end
end

--- ARRANGE on or off: arrows on the tiles.
function LB:SetArrange(on)
    self.arrange = on and true or false
    if self.arrangeB then
        if W.SetButtonActive then W.SetButtonActive(self.arrangeB, self.arrange) end
        if self.arrangeB.SetText then self.arrangeB:SetText(self.arrange and "DONE" or "ARRANGE") end
    end
    self:Refresh()
end

--- CLEAR (Parzival 11-15, round 7): every tile not tied to a sniper
--- target off the board - your watched items. Your targets' tiles stay
--- (their eye in the Sniper list shows or hides them).
function LB:Clear()
    for i = #self.pinOrder, 1, -1 do
        local k = self.pinOrder[i]
        if type(k) == "string" and k:sub(1, 2) == "w:" then self:Unpin(k) end
    end
    local n = Sniper.ClearBoard()
    if n > 0 then
        A.Say(n .. " watched item" .. (n == 1 and "" or "s") .. " off the live board. Your targets' tiles stay.")
    end
    self:Refresh()
end

------------------------------------------------------------------ Frame

function LB:Build()
    if self.frame then return self.frame end
    local main = A.Window and A.Window.frame
    if not (main and W.Window) then return nil end
    local f = W:Window({
        name = "ForeverForgeAuctionLiveBoard",
        width = main:GetWidth(), height = 240,
        strata = main:GetFrameStrata() or "HIGH", movable = false, clamp = false,
        title = A.BLIZZ and "Live board - what the sniper sees, as it looks"
            or "LIVE BOARD - what the sniper sees, as it looks",
        getPos = function() return nil end, setPos = function() end,
        escClose = false,
        onClose = function() LB:Toggle(false) end,
    })
    f:SetScale(main:GetScale())
    local top = f:ContentTop() + 4
    self.frame, self.top = f, top
    -- + WATCH: add any item to the board (Parzival 11-14 / Walord).
    local box = W:SearchBox(f, {
        placeholder = "+ WATCH an item",
        onChange = function(t) LB:Suggest(t) end,
        onEnter = function(t) LB:SearchAH(t) end,
        onEscape = function() LB:HidePicks() end,
    })
    box:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(top - 4))
    box:SetSize(220, 22)
    self.watchBox = box
    local eb = box.editBox
    if eb then
        if eb.SetScript then eb:SetScript("OnReceiveDrag", function() LB:TakeCursor() end) end
        if eb.HookScript then
            eb:HookScript("OnMouseDown", function() LB:TakeCursor() end)
            eb:HookScript("OnEditFocusLost", function()
                -- A click on a pick row lands before the focus goes.
                if C_Timer and C_Timer.After then
                    C_Timer.After(0.2, function() if not eb:HasFocus() then LB:HidePicks() end end)
                end
            end)
        end
    end
    W.AttachTooltip(box, "Watch an item",
        "Puts any item on the live board - never bought, just watched while GO is on. Type 2 or more letters to pick it (Enter searches the auction house), drop an item here, or Shift+click one while this box has the cursor. One exact item each. X on its tile takes it off. Kept for all your characters.")
    self:BuildPicks()
    -- (UNDER THE HOOD's button is in the auction window's header - round 8.)
    -- ARRANGE (Parzival 11-14): arrows on the tiles to put them in your order.
    local arrangeB = W:Button(f, "ARRANGE", "ghost", 80, 20)
    arrangeB:SetPoint("RIGHT", box, "LEFT", -6, 0)
    arrangeB:SetScript("OnClick", function() LB:SetArrange(not LB.arrange) end)
    W.AttachTooltip(arrangeB, "Arrange",
        "Shows arrows on the tiles: move a target's tiles (or a watched item) earlier or later on the board. Your order is kept for all your characters; new ones go at the end. Click again when done.")
    self.arrangeB = arrangeB
    -- CLEAR (Parzival 11-15): the watched items off; target tiles stay.
    local clearB = W:Button(f, "CLEAR", "ghost", 60, 20)
    clearB:SetPoint("RIGHT", arrangeB, "LEFT", -6, 0)
    clearB:SetScript("OnClick", function() LB:Clear() end)
    W.AttachTooltip(clearB, "Clear the board",
        "Takes every watched item off the board (they come off your watch list). Your sniper targets' tiles stay - their eye in the Sniper list shows or hides them.")
    self.clearB = clearB
    -- "?": every control, in one place (tile tooltips keep one line).
    local help = W:Button(f, "?", "ghost", 22, 20)
    help:SetPoint("RIGHT", clearB, "LEFT", -6, 0)
    W.AttachTooltip(help, "The live board", LB.HELP)
    self.helpB = help
    -- PASS (JackaMok 11-19): the find the wheel would buy next - the one
    -- the board points at - let go; the next one is offered. Shown while
    -- there's one.
    local passB = W:Button(f, "PASS", "ghost", 54, 20)
    passB:SetPoint("RIGHT", help, "LEFT", -6, 0)
    passB:SetScript("OnClick", function() Sniper.PassFind() end)
    W.AttachTooltip(passB, "Pass", function()
        local e = Sniper.CurrentFind and Sniper.CurrentFind()
        local V = A.SniperView
        local what = e and V and V.FindWords and V.FindWords(e)
        return (what and ("Next up: " .. what .. ".\n\n") or "") .. Sniper.PASS_TIP
    end)
    passB:Hide()
    self.passB = passB
    -- What a cycle of looks is (Parzival 11-14 / Walord): why word
    -- searches slow things down.
    local round = M:Label(f, "", "body", 11, M.color.textDim)
    round:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 2, -top)
    round:SetPoint("RIGHT", passB, "LEFT", -10, 0)
    round:SetJustifyH("LEFT")
    round:SetWordWrap(false)
    self.round = round
    local roundHit = F.NewFrame("Frame", nil, f)
    roundHit:SetAllPoints(round)
    roundHit:EnableMouse(true)
    W.AttachTooltip(roundHit, "Each cycle of looks", function()
        local info = Sniper.running and Sniper.FindInfoText and Sniper.FindInfoText() or nil
        return (info and ("Next find: " .. info .. "\n\n") or "") .. "Every target that has Exact ticked and names one item - cloth, ore, herbs, ammo - is looked at together with the others like it, in one combined look. Each word search, gear or other target takes a look of its own, every cycle, so each one you add makes every target come round a little slower.\n\nTick Exact on a target to fold it into the combined look."
    end)
    local grid = F.NewFrame("Frame", nil, f)
    grid:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(top + 24))
    grid:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
    grid:SetHeight(TILE_H)
    -- Pages of tiles, while GO is off (while it's on, the wheel buys).
    grid:SetScript("OnMouseWheel", function(_, delta)
        LB.page = math.max(0, LB.page - delta)
        LB:Refresh()
    end)
    self.grid, self.hint = grid, round
    -- Ages keep counting, with GO on or off: tenths of a second ten times
    -- a second, the whole board once a second.
    local tick, fast = 0, 0
    f:SetScript("OnUpdate", function(_, e)
        tick, fast = tick + e, fast + e
        if fast >= 0.1 then
            fast = 0
            for _, t in ipairs(LB.tiles) do
                if t:IsShown() and t.tile and t.ageAt then t.age:SetText(ago(t.ageAt)) end
            end
            -- Open price lists keep the same steady pace as the tiles
            -- (their age line, and prices that just came in - Parzival 11-17).
            if #LB.pinOrder > 0 then LB:RefreshPins() end
        end
        if tick < 1 then return end
        tick = 0
        LB:Refresh()
    end)
    return f
end

--- Under the auction window, as wide as it; above it when the screen has
--- no room below.
local function place()
    local f, main = LB.frame, A.Window and A.Window.frame
    if not (f and main) then return end
    f:ClearAllPoints()
    local below = (main:GetBottom() or 0) * (main:GetEffectiveScale() or 1)
    local above = ((UIParent:GetTop() or 0) * (UIParent:GetEffectiveScale() or 1))
        - (main:GetTop() or 0) * (main:GetEffectiveScale() or 1)
    local need = ((f:GetHeight() or 0) + DOCK_GAP) * (f:GetEffectiveScale() or 1)
    if below >= need or below >= above then
        f:SetPoint("TOPLEFT", main, "BOTTOMLEFT", 0, -DOCK_GAP)
        f:SetPoint("TOPRIGHT", main, "BOTTOMRIGHT", 0, -DOCK_GAP)
    else
        f:SetPoint("BOTTOMLEFT", main, "TOPLEFT", 0, DOCK_GAP)
        f:SetPoint("BOTTOMRIGHT", main, "TOPRIGHT", 0, DOCK_GAP)
    end
end
LB.Place = place

-- ONE REDRAW A FRAME (2.8.13, Parzival 11-22): the sniper's events come in
-- bursts - one search answer alone sends SNIPER_LADDER, SNIPER_BOARD and
-- SNIPER_CHANGED, and its 0.1 s check can send SNIPER_TICK and
-- SNIPER_CHANGED together - and each used to redraw the whole board.
-- Now they only mark it as needing a redraw (LB.dirty; LB.pinsDirty for a
-- new price list alone) and ONE redraw runs on the next frame (only one
-- timer is ever waiting: LB.flushPending). A redraw from anywhere else
-- (a click, opening the board, the once-a-second redraw) does it at
-- once, and the waiting one then has nothing to do. A hidden board does
-- no work: it stays marked, and opening it redraws it.

--- Mark the board for a redraw on the next frame (`pinsOnly`: only the
--- open price lists).
function LB:RequestRefresh(pinsOnly)
    if pinsOnly then self.pinsDirty = true else self.dirty = true end
    if not self:IsShown() or self.flushPending then return end
    if not (C_Timer and C_Timer.After) then return self:Flush() end
    self.flushPending = true
    C_Timer.After(0, function()
        LB.flushPending = nil
        LB:Flush()
    end)
end

--- The waiting redraw: the whole board, or only the open price lists, or
--- nothing when a redraw ran since it was asked for.
function LB:Flush()
    if not self:IsShown() then return end
    if self.dirty then self:Refresh() end   -- (it draws the price lists too)
    if self.pinsDirty and #self.pinOrder > 0 then self:RefreshPins() end
    self.pinsDirty = nil
end

function LB:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then
        self.dirty = true   -- (opening it redraws it)
        return
    end
    self.dirty, self.pinsDirty = nil, nil
    self.refreshes = (self.refreshes or 0) + 1   -- (tests)
    if self.passB then self.passB:SetShown((Sniper.CurrentFind and Sniper.CurrentFind()) ~= nil) end
    local nRows = boardRows()
    local height = self.top + 24 + nRows * (TILE_H + GAP) + PAD
    if math.abs((f:GetHeight() or 0) - height) > 0.5 then
        f:SetHeight(height)
        place()
    end
    self.grid:SetHeight(nRows * (TILE_H + GAP))
    local list = Sniper.BoardList()
    -- The groups in board order (ARRANGE moves them).
    self.groupKeys, self.groupIndex = {}, {}
    for _, tl in ipairs(list) do
        local k = tl.groupKey
        if k and not self.groupIndex[k] then
            self.groupKeys[#self.groupKeys + 1] = k
            self.groupIndex[k] = #self.groupKeys
        end
    end
    local w = self.grid:GetWidth() or 0
    if w <= 0 then w = (f:GetWidth() or 900) - 2 * PAD end
    local cols = math.max(1, math.floor((w + GAP) / (TILE_W + GAP)))
    local tw = math.floor((w - (cols - 1) * GAP) / cols)
    local cap = cols * nRows
    -- More than fit: the last place says how many more (a click shows them).
    local per, pages = cap, 1
    if #list > cap then
        per = math.max(1, cap - 1)
        pages = math.ceil(#list / per)
    end
    self.page = self.page % pages
    local first = self.page * per
    local shown = math.max(0, math.min(per, #list - first))
    local used = shown + (pages > 1 and 1 or 0)
    for i = 1, math.max(used, #self.tiles) do
        local t = self.tiles[i]
        if i <= used and not t then t = makeTile(i) end
        if t then
            if i <= used then
                local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", self.grid, "TOPLEFT", col * (tw + GAP), -row * (TILE_H + GAP))
                t:SetSize(tw, TILE_H)
                if i <= shown then fillTile(t, list[first + i]) else fillMore(t, #list - shown) end
                t:Show()
                if t.arrows and t.tile and t.arrows.SetEnds then
                    local gi = self.groupIndex and self.groupIndex[t.tile.groupKey] or 1
                    t.arrows:SetEnds(gi > 1, gi < #(self.groupKeys or {}))
                end
            else
                t.tile = nil
                t:Hide()
            end
        end
    end
    -- (Watch only: the wheel pages it as with GO off - Parzival 11-17.)
    self.grid:EnableMouseWheel(not (Sniper.WheelTaken and Sniper.WheelTaken()) and pages > 1)
    self.count, self.pages, self.shown = #list, pages, shown   -- (tests)
    -- FIND INFO (Parzival 11-19): while a find waits, this line names it -
    -- item, price each, how many and the whole price ("qty checking..."
    -- while the search after a look is out) and its target - then the
    -- cycle, as before.
    local info = Sniper.running and Sniper.FindInfoText and Sniper.FindInfoText() or nil
    self.findText = info   -- (tests)
    if self.round then
        local cycle = Sniper.RoundText and Sniper.RoundText() or ""
        if info then
            self.round:SetText("|cff55ff55Next:|r  " .. info .. (cycle ~= "" and ("   |   " .. cycle) or ""))
        else
            self.round:SetText(cycle)
        end
    end
    self:RefreshPins()
    self:UpdateTip()
end

function LB:IsShown() return self.frame and self.frame:IsShown() or false end

function LB:Show()
    if not A.IsOpen() then return end
    local f = self:Build()
    if not f then return end
    f:Show()
    place()
    self:Refresh()
    -- Opened while GO is on: the wheel still only buys, and the side
    -- mouse button bound to buy next works over it too.
    if Sniper.MuteWheelOn then Sniper.MuteWheelOn(f) end
    if Sniper.running and Sniper.HookSideButtons then pcall(Sniper.HookSideButtons) end
    self:DockHood()
end

function LB:Hide()
    self:HidePicks()
    self:Unpin(nil)
    self.hovering, self.hoverItem = nil, nil
    if self.holding then self:RightUp(self.holding) end
    -- LOOP ends with the board (round 8): its switch is only on the board,
    -- and while it runs the sniper's usual looks wait - a loop you can't
    -- see would hold them up. (Round 10: every looping tile.)
    local n = Sniper.StopLoops and Sniper.StopLoops() or 0
    if n > 0 and self.frame and self.frame:IsShown() and A.IsOpen() then
        A.Say("LOOP is off - it ends when the live board closes.")
    end
    if self.tipTile then
        self.tipTile, self.tipPinned = nil, nil
        GameTooltip:Hide()
    end
    if self.frame then self.frame:Hide() end
    self:DockHood()
end

--- LIVE BOARD on or off (nil: the other way), remembered per character.
function LB:Toggle(on)
    if on == nil then on = not self:IsShown() end
    A.CharDB().liveBoard = on and true or false
    if on then self:Show() else self:Hide() end
end

--------------------------------------------------------- Under the hood

-- UNDER THE HOOD (Parzival 11-14): the sniper's last 1000 messages (Sniper.REQ_MAX) to the
-- server, newest at the bottom, with the time of day to the millisecond -
-- and, ticked on its title line, the time since the line before
-- (A.CharDB().hoodGaps). A real list with a scrollbar (core's VirtualList):
-- it follows the newest unless you scroll up; JUMP TO LATEST follows again.
-- Narrow, clear of the auction window, the Mail gold window and the chat
-- (LB.HoodSpot), with its own CLEAR.
local HOOD_ROW, HOOD_W, HOOD_H, HOOD_MIN = 15, 340, 440, 200
local HOOD_TOP = 48        -- the title and the line under it
local HOOD_FOOT = 36       -- CLEAR, COPY and JUMP TO LATEST
-- (Round 10, Parzival: the two tick boxes side by side on one line at the
-- top; CLEAR and COPY at the bottom left, JUMP TO LATEST bottom right.)
local HOOD_TICKS = 34      -- the tick boxes' line
LB.IDLE_SHOW = 0.15        -- "idle 0.42s" on a line: the lock stood open at least this long first

--- One line of the list. `older`: the line before it (for the time since
--- it, with `gaps`); `from`: who sent it ("[Market]") before what it was.
--- After what was asked and its answer time comes "idle 0.23s" (with
--- `gaps`): the server was ready that long before this went out - time
--- spent on our side, not the server's. (Parzival 11-20: in front of the
--- call's name it read as part of the clock.)
--- A line's text is kept on its entry and made again only when something
--- it shows changed: with 1000 lines kept, the list redraws without
--- formatting every line each time (Parzival 11-20).
local function hoodLine(e, older, gaps, from)
    local idle = (gaps and type(e.idle) == "number" and e.idle >= LB.IDLE_SHOW) and e.idle or nil
    -- (Its open seen by our 10-a-second check, not the server's event: "~".)
    local polled = (idle and e.idleBy == "poll") and true or nil
    local gap = (gaps and older and older.sent and e.sent) and math.max(0, e.sent - older.sent) or nil
    local src = from and (e.from or "other") or nil
    local stuck = e.stuck and true or nil
    local stuckFor = (stuck and type(e.stuckFor) == "number") and e.stuckFor or nil
    local c = e.hoodText
    -- (No clock of the day: its "12s ago" moves - never kept.)
    if c and e.clock and c.took == e.took and c.how == e.how and c.gap == gap and c.idle == idle
        and c.src == src and c.what == e.what and c.kind == e.kind and c.stuck == stuck
        and c.polled == polled and c.stuckFor == stuckFor then
        return c.line
    end
    local took = e.took and (e.how and e.how or string.format("%.2fs", e.took)) or "waiting"
    local clock = (Sniper.ClockText and e.clock) and Sniper.ClockText(e.clock, e.fine) or ago(e.sent)
    if gap then clock = clock .. string.format(" (+%.3fs)", gap) end
    -- How long the server's lock stood open before it went (Parzival
    -- 11-17): only when worth a look - a step that waited on us.
    -- (2.8.13: "idle 0.23s~" when our ticker saw the lock open - the
    -- server's ready event didn't come - so it may be up to 0.1 s low.)
    if idle then took = took .. string.format("  idle %.2fs%s", idle, polled and "~" or "") end
    -- The server never said "ready": it went anyway after 1.2 s / 2 s / 4 s
    -- (Query.lua's back-off) - "lock stuck 1.2s" says how long it waited.
    if stuck then
        took = took .. (stuckFor and string.format("  lock stuck %.1fs", stuckFor) or "  lock stuck")
    end
    local what = e.what or ""
    if src then what = "[" .. tostring(src) .. "] " .. what end
    local line = string.format("%s %-12s %-7s %s", clock, e.kind or "?", took, what)
    e.hoodText = { line = line, took = e.took, how = e.how, gap = gap, idle = idle, src = src, what = e.what,
        kind = e.kind, stuck = stuck, polled = polled, stuckFor = stuckFor }
    return line
end
LB.HoodLine = hoodLine

--- The list's lines, oldest first (newest at the bottom); `gaps`: the
--- time since the line before after each time. (Tests read these.)
--- `from`: who sent each one ("[Market]") before what it was. `into`: a
--- table to fill (emptied first) instead of a new one.
function LB.HoodLines(gaps, from, into)
    if gaps == nil then gaps = A.CharDB().hoodGaps and true or false end
    if from == nil then from = A.CharDB().hoodFrom and true or false end
    local out = into or {}
    if into then wipe(into) end
    local log = Sniper.reqLog or {}
    for i = #log, 1, -1 do
        out[#out + 1] = hoodLine(log[i], log[i + 1], gaps, from)
    end
    return out
end

--- Pointing at a line: all of it (a long item name is cut at the window's
--- edge), and what "idle" on it means.
function LB.HoodLineTip(row, line)
    if type(line) ~= "string" or line == "" then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:AddLine(line, 1, 1, 1, true)
    local idle, tilde = line:match("idle (%d+%.%d+)s(~?)")
    if idle then
        GameTooltip:AddLine("idle " .. idle .. "s: the server was ready for the next message " .. idle
            .. " s before this one went out - time spent on our side (waiting for the last answer, or the game's"
            .. " frame rate), not the server's.", 0.7, 0.7, 0.7, true)
        if tilde == "~" then
            GameTooltip:AddLine("~ = measured by our 10-a-second check because the server's ready event didn't come;"
                .. " may be up to 0.1s low.", 0.7, 0.7, 0.7, true)
        end
    end
    if line:find("  lock stuck", 1, true) then
        local waited = line:match("lock stuck (%d+%.?%d*)s")
        GameTooltip:AddLine("lock stuck: the server never said it was ready for the next message, so this one was sent"
            .. (waited and (" after " .. waited .. " s anyway") or " anyway")
            .. " - the wait was the server's (or the connection's), not ours. The wait starts at "
            .. tostring(A.STUCK_FIRST or 1.2) .. " s; when the one sent like this gets no answer it grows to 2 s, then "
            .. tostring(A.STUCK_MAX or 4) .. " s, and any answer brings it back.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

--- Where UNDER THE HOOD goes (Parzival 11-15: it covered part of the
--- auction window under the Mail gold window): never on the auction
--- window, the Mail gold window, the chat, the live board or Posting
--- beside - right of the auction window if it fits on screen, else left of
--- it, else above it; shorter (down to HOOD_MIN) when that's what fits;
--- always on screen. Screen pixels throughout: `screen` { width, height },
--- rects { left, bottom, right, top }, `w` / `h` / `min` the hood's width
--- and most / least height. Returns left, top, height, side.
function LB.HoodSpot(screen, main, avoid, w, h, min)
    local gap = DOCK_GAP
    local function overlap(l, b, r, t)
        local area = 0
        for _, a in ipairs(avoid) do
            local x = math.min(r, a[3]) - math.max(l, a[1])
            local y = math.min(t, a[4]) - math.max(b, a[2])
            if x > 0 and y > 0 then area = area + x * y end
        end
        return area
    end
    local heights = { h }
    if min < h then heights[2] = math.floor((h + min) / 2) heights[3] = min end
    local best
    for _, side in ipairs({ "right", "left", "above" }) do
        for _, hh in ipairs(heights) do
            local l, t
            if side == "right" then
                l, t = main[3] + gap, main[4]
            elseif side == "left" then
                l, t = main[1] - gap - w, main[4]
            else
                l, t = main[1], main[4] + gap + hh
            end
            -- On screen: across as placed (a side that doesn't fit isn't
            -- one), up and down slid in.
            local fits = l >= 0 and l + w <= screen[1] and t <= screen[2] and t - hh >= 0
            local cl = math.max(0, math.min(screen[1] - w, l))
            local ct = math.max(hh, math.min(screen[2], t))
            local area = overlap(cl, ct - hh, cl + w, ct)
            if fits and area == 0 then return cl, ct, hh, side end
            -- Nothing clear: the least covered, a side that fits first.
            local score = area + (fits and 0 or w * hh * 4)
            if not best or score < best.score then best = { cl, ct, hh, side, score = score } end
        end
    end
    return best[1], best[2], best[3], best[4]
end

--- A frame's rect in screen pixels, or nil (not shown / not placed).
local function screenRect(f)
    if not (f and f.IsShown and f:IsShown()) then return nil end
    local l, b, r, t = f:GetLeft(), f:GetBottom(), f:GetRight(), f:GetTop()
    if type(l) ~= "number" or type(b) ~= "number" or type(r) ~= "number" or type(t) ~= "number" then return nil end
    local k = f.GetEffectiveScale and f:GetEffectiveScale() or 1
    return { l * k, b * k, r * k, t * k }
end
LB.ScreenRect = screenRect

--- Where you dragged UNDER THE HOOD (Parzival 11-17), kept for all your
--- characters: { x, y } - its top-left corner from the screen's top-left,
--- in screen units (the suite's "topleft" window format). nil: it docks
--- by itself, clear of the other windows (LB.HoodSpot).
function LB.HoodPos()
    local p = A.DB().hoodPos
    local x, y = type(p) == "table" and tonumber(p.x), type(p) == "table" and tonumber(p.y)
    if x and y then return { x = x, y = y } end
    return nil
end
function LB.SetHoodPos(pos)
    A.DB().hoodPos = (type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y)) and { x = pos.x, y = pos.y } or nil
end

--- DOCK: forget where it was dragged - it docks by itself again.
function LB:ResetHoodPosition()
    LB.SetHoodPos(nil)
    self.hoodSpot = nil
    if self.hoodWin then
        if self.hoodWin.dock then self.hoodWin.dock:Hide() end
        self:DockHood()
    end
end

function LB:DockHood()
    local w = self.hoodWin
    if not w then return end
    -- Dragged somewhere: it stays there (on screen - the window is clamped).
    if LB.HoodPos() then
        if w.dock then w.dock:Show() end
        return
    end
    local main = A.Window and A.Window.frame
    if not main then return end
    local mainRect = screenRect(main)
    local ws = w:GetEffectiveScale() or 1
    if ws <= 0 then ws = 1 end
    local avoid = {}
    if mainRect then avoid[#avoid + 1] = mainRect end
    local others = { A.MailPanel and A.MailPanel.frame, _G.ChatFrame1, self.frame, A.SoldView and A.SoldView.pop }
    for i = 1, 4 do
        local r = screenRect(others[i])
        if r then avoid[#avoid + 1] = r end
    end
    local us = UIParent:GetEffectiveScale() or 1
    local screen = { (UIParent:GetWidth() or 0) * us, (UIParent:GetHeight() or 0) * us }
    local spot
    if mainRect and screen[1] > 0 and screen[2] > 0 then
        local l, t, h, side = LB.HoodSpot(screen, mainRect, avoid, HOOD_W * ws, HOOD_H * ws, HOOD_MIN * ws)
        spot = { math.floor(l + 0.5), math.floor(t + 0.5), math.floor(h + 0.5), side }
    end
    local last = self.hoodSpot
    if spot and last and last[1] == spot[1] and last[2] == spot[2] and last[3] == spot[3] then return end
    self.hoodSpot = spot
    w:ClearAllPoints()
    if spot then
        w:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", spot[1] / ws, spot[2] / ws)
        w:SetHeight(spot[3] / ws)
        self.hoodSide = spot[4]
    else
        w:SetPoint("TOPLEFT", main, "TOPRIGHT", DOCK_GAP, 0)
        w:SetHeight(HOOD_H)
        self.hoodSide = "right"
    end
    if w.list and w.list.Refresh then w.list:Refresh() end
end

--- UNDER THE HOOD on or off (its header button).
function LB:ToggleHood()
    if self.hoodWin and self.hoodWin:IsShown() then
        self.hoodWin:Hide()
    else
        self:ShowHood()
    end
end

function LB:ShowHood()
    if not A.IsOpen() then return end
    if not self.hoodWin then
        local w = W:Window({
            -- The auction window's strata, like the live board and Posting
            -- beside (round 8: DIALOG kept it over the Settings window).
            name = "ForeverForgeSniperHood", width = HOOD_W, height = HOOD_H,
            strata = (A.Window and A.Window.frame and A.Window.frame:GetFrameStrata()) or "HIGH",
            -- Movable (Parzival 11-17): drag its title bar; where you put it
            -- is kept for all your characters and it stays on screen. DOCK
            -- puts it back beside the auction window.
            title = A.BLIZZ and "Under the hood" or "UNDER THE HOOD", movable = true, clamp = true,
            posFormat = "topleft", getPos = LB.HoodPos, setPos = LB.SetHoodPos,
            onMoved = function()
                LB.hoodSpot = nil
                if LB.hoodWin and LB.hoodWin.dock then LB.hoodWin.dock:Show() end
            end,
            escClose = true,
        })
        local top = w:ContentTop() + 4
        -- The time since the line before, ticked here.
        local gaps = W:Toggle(w, function(on)
            A.CharDB().hoodGaps = on and true or false
            LB:FillHood()
        end)
        gaps:SetPoint("TOPLEFT", w, "TOPLEFT", 10, -top)
        gaps:SetChecked(A.CharDB().hoodGaps and true or false, true)
        -- CLEAR (Parzival 11-15): the list starts again from now. Bottom
        -- left (round 10), with COPY beside it.
        local clear = W:Button(w, "CLEAR", "ghost", 60, 22)
        clear:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", 10, 8)
        clear:SetScript("OnClick", function() LB:ClearHood() end)
        W.AttachTooltip(clear, "Clear the list", "Wipes this list - it starts again with the next message.")
        w.clear = clear
        -- COPY (round 10): the whole list as text, selected, for Ctrl+C -
        -- like COPY on the BOUGHT list.
        local copy = W:Button(w, "COPY", "ghost", 60, 22)
        copy:SetPoint("LEFT", clear, "RIGHT", 6, 0)
        copy:SetScript("OnClick", function() LB:CopyHood() end)
        W.AttachTooltip(copy, "Copy the list", "Opens the whole list as text, already selected - press Ctrl+C and paste it anywhere (Discord, a note). The tick boxes above choose what each line shows.")
        w.copy = copy
        -- DOCK (Parzival 11-17): shown once it's been dragged somewhere.
        local dock = W:Button(w, "DOCK", "ghost", 60, 22)
        dock:SetPoint("LEFT", copy, "RIGHT", 6, 0)
        dock:SetScript("OnClick", function() LB:ResetHoodPosition() end)
        W.AttachTooltip(dock, "Dock it again", "You dragged this window: it stays where you put it. DOCK puts it back beside the auction window, clear of your other windows.")
        dock:SetShown(LB.HoodPos() ~= nil)
        w.dock = dock
        local gapLabel = M:Label(w, "time since the line before", "body", 11, M.color.textDim)
        gapLabel:SetPoint("LEFT", gaps, "RIGHT", 4, 0)
        W.AttachTooltip(gaps, "Time since the line before",
            "Adds how long after the line above each message went out - \"(+0.312s)\" - to see the sniper's rhythm. "
            .. "\"idle 0.23s\" after a line's answer time: the server was ready that long before the message went out - "
            .. "time spent on our side, not the server's (\"0.23s~\": measured by our own check, the server's ready "
            .. "event didn't come). Point at a line to read all of it.")
        w.gaps = gaps
        -- Who sent each message (round 8): [Sniper], [Live board], [Market],
        -- [Posting], [Browse], [My auctions], [Full scan], [other] (another
        -- addon or Blizzard's own window).
        local fromBox = W:Toggle(w, function(on)
            A.CharDB().hoodFrom = on and true or false
            LB:FillHood()
        end)
        fromBox:SetPoint("LEFT", gapLabel, "RIGHT", 14, 0)
        fromBox:SetChecked(A.CharDB().hoodFrom and true or false, true)
        local fromLabel = M:Label(w, "who sent it", "body", 11, M.color.textDim)
        fromLabel:SetPoint("LEFT", fromBox, "RIGHT", 4, 0)
        W.AttachTooltip(fromBox, "Who sent it",
            "Shows which part sent each message: [Sniper], [Live board], [Market], [Posting], [Browse], [My auctions], [Full scan] - or [other]: another addon or Blizzard's own window.")
        w.fromBox = fromBox
        local list = W:VirtualList(w, {
            rowHeight = HOOD_ROW, wheelStep = 3,
            -- (Only the rows in view are drawn - 1000 lines kept.)
            enter = function(row, line) LB.HoodLineTip(row, line) end,
            build = function(row)
                row.text = M:Label(row, "", "mono", 10, M.color.text)
                row.text:SetPoint("LEFT", row, "LEFT", 2, 0)
                row.text:SetPoint("RIGHT", row, "RIGHT", -2, 0)
                row.text:SetJustifyH("LEFT")
                row.text:SetWordWrap(false)
            end,
            update = function(row, line) row.text:SetText(line) end,
        })
        list:SetPoint("TOPLEFT", w, "TOPLEFT", 8, -(top + HOOD_TICKS))   -- (room under the tick boxes)
        list:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -8, HOOD_FOOT)
        w.list = list
        local latest = W:Button(w, "JUMP TO LATEST", "primary", 130, 22)
        latest:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -10, 8)
        latest:SetScript("OnClick", function() LB:HoodToLatest() end)
        latest:Hide()
        w.latest = latest
        -- New lines show the moment they're logged (Parzival 11-17: a fixed
        -- 0.25 s redraw made a steady 0.7 s rhythm look like a stutter):
        -- the log's change count is checked every frame - a number, nothing
        -- else - and the list redrawn only when it moved. Once a second
        -- anyway (the "waiting" lines' clocks), and placed again.
        local seen, slow, placeTick = -1, 0, 0
        w:SetScript("OnUpdate", function(_, e)
            slow, placeTick = slow + e, placeTick + e
            local v = Sniper.reqVersion or 0
            if v ~= seen or slow >= 1 then
                seen, slow = v, 0
                LB:FillHood()
            end
            -- Out of the way again when a window opens or moves (Mail gold...).
            if placeTick >= 1 then
                placeTick = 0
                LB:DockHood()
            end
        end)
        self.hoodWin = w
    end
    self.hoodWin:Show()
    self.hoodSpot = nil
    if LB.HoodPos() and self.hoodWin.ApplyPosition then self.hoodWin:ApplyPosition() end
    self:DockHood()
    self:FillHood()
    self:HoodToLatest()
    if Sniper.MuteWheelOn then Sniper.MuteWheelOn(self.hoodWin) end
    self:RaiseHood()
end

--------------------------------------------------- Which window is on top

-- Parzival 11-17: the SOLD window (Posting beside) sometimes covered UNDER
-- THE HOOD. Both sit at the auction window's strata; a window's parts can
-- carry frame levels far above the window itself, so raising the hood's
-- own frame wasn't enough. Now the window you clicked last (or the hood when
-- it opens) is put above every part of the others.
LB.LEVEL_CAP = 9000   -- frame levels top out at 10000: room for the window's own parts
local function deepestLevel(f, depth)
    local best = (f.GetFrameLevel and f:GetFrameLevel()) or 0
    if depth > 0 and f.GetChildren then
        for _, c in ipairs({ f:GetChildren() }) do
            if type(c) == "table" and c.IsShown and c:IsShown() then
                local l = deepestLevel(c, depth - 1)
                if l > best then best = l end
            end
        end
    end
    return best
end
LB.DeepestLevel = deepestLevel   -- (tests)

--- Put `f` above every part of `others` that shares its strata and is on
--- screen. True when it was moved up.
function LB.RaiseOver(f, others)
    if not (f and f.SetFrameLevel and f.GetFrameLevel and f:IsShown()) then return false end
    local strata = f:GetFrameStrata()
    local top = 0
    for _, o in ipairs(others or {}) do
        if type(o) == "table" and o ~= f and o.IsShown and o:IsShown() and o.GetFrameStrata and o:GetFrameStrata() == strata then
            local l = deepestLevel(o, 12)
            if l > top then top = l end
        end
    end
    local mine = f:GetFrameLevel() or 0
    if top < mine then return false end
    f:SetFrameLevel(math.min(top + 1, LB.LEVEL_CAP))
    return true
end

--- The windows UNDER THE HOOD shares the screen with.
function LB.HoodNeighbors()
    return { A.Window and A.Window.frame, A.SoldView and A.SoldView.pop, LB.frame, A.MailPanel and A.MailPanel.frame }
end

function LB:RaiseHood()
    local w = self.hoodWin
    if not (w and w:IsShown()) then return false end
    return LB.RaiseOver(w, LB.HoodNeighbors())
end

--- A click: the window under the mouse (the hood, or Posting beside with
--- its SOLD list) goes over the other.
function LB.OnGlobalMouseDown()
    local w = LB.hoodWin
    if not (w and w:IsShown()) then return end
    local pop = A.SoldView and A.SoldView.pop
    if w:IsMouseOver() then
        LB:RaiseHood()
    elseif pop and pop:IsShown() and pop:IsMouseOver() then
        LB.RaiseOver(pop, { w })
    end
end
do
    local clicks = CreateFrame("Frame")
    if pcall(clicks.RegisterEvent, clicks, "GLOBAL_MOUSE_DOWN") then
        clicks:SetScript("OnEvent", function() pcall(LB.OnGlobalMouseDown) end)
    end
end

--- UNDER THE HOOD as plain text (its COPY - round 10): every line kept,
--- oldest first, as the list shows them (the tick boxes' choices). With
--- 1000 lines kept (Parzival 11-20) the copy box could be asked for more
--- than it holds: past COPY_MAX bytes the oldest lines are left out, and
--- the first line says how many.
LB.COPY_MAX = 300000   -- (the copy box takes 400000 - UI/CopyList.lua)
--- How the server's lock was seen to open since the last CLEAR (2.8.13,
--- Parzival 11-22: how often is the ready event missing on Forever?):
--- "event" = the server's ready event saw it first, "poll" = our
--- 10-a-second check did ("~" on a line's idle); "later" = the event came
--- after our check's open; "sent before the event" = a message had already
--- gone off our check's "ready" when the event came (Query.lua).
function LB.LockOpensText()
    local c = A.lockOpens or {}
    local ev, poll = c.event or 0, c.poll or 0
    return string.format("Lock opened %d time%s: %d by the server's ready event, %d by our 10-a-second check (~)"
        .. " - the event came later on %d, sent before the event: %d",
        ev + poll, (ev + poll == 1) and "" or "s", ev, poll, c.late or 0, c.sentFirst or 0)
end
function LB.HoodText()
    local lines = LB.HoodLines()
    local first, size = 1, 0
    for i = #lines, 1, -1 do
        size = size + #lines[i] + 1
        if size > LB.COPY_MAX then first = i + 1 break end
    end
    local kept = #lines - first + 1
    local head = "ForeverForge Auction - under the hood (" .. kept .. " message" .. (kept == 1 and "" or "s") .. ", oldest first"
        .. (first > 1 and (", the oldest " .. (first - 1) .. " left out") or "") .. ")"
    local out = { head, LB.LockOpensText(), "" }
    for i = first, #lines do out[#out + 1] = lines[i] end
    if #lines == 0 then out[#out + 1] = "Nothing sent since the last CLEAR." end
    return table.concat(out, "\n"), kept
end

--- UNDER THE HOOD's COPY: the copy window (UI/CopyList.lua), text selected.
function LB:CopyHood()
    if A.CopyList and A.CopyList.Show then return A.CopyList.Show("hood") end
end

--- UNDER THE HOOD's CLEAR: the log wiped.
function LB:ClearHood()
    if Sniper.ClearRequestLog then Sniper.ClearRequestLog() end
    if A.ResetLockOpens then A.ResetLockOpens() end
    self.hoodOldest = nil
    self:FillHood()
    self:HoodToLatest()
end

--- Is the list showing its last line?
local function atEnd(list)
    local n = list.VisibleCount and list:VisibleCount() or 1
    return (list.offset or 0) >= math.max(0, #(list.items or {}) - n)
end

--- JUMP TO LATEST: the newest line, and following again.
function LB:HoodToLatest()
    local w = self.hoodWin
    if not w then return end
    local list = w.list
    local n = list.VisibleCount and list:VisibleCount() or 1
    list.offset = math.max(0, #(list.items or {}) - n)
    if list.Refresh then list:Refresh() end
    w.latest:Hide()
end

--- Scroll by `by` lines (+ older). (The wheel and the scrollbar do this
--- too; tests use it.)
function LB:ScrollHood(by)
    local w = self.hoodWin
    if not w then return end
    local list = w.list
    local n = list.VisibleCount and list:VisibleCount() or 1
    local most = math.max(0, #(list.items or {}) - n)
    list.offset = math.max(0, math.min(most, (list.offset or 0) - by))
    if list.Refresh then list:Refresh() end
    w.latest:SetShown(not atEnd(list))
    self.hoodFirst = (list.offset or 0) + 1
    self.hoodLast = math.min(#(list.items or {}), (list.offset or 0) + n)   -- (tests)
end

function LB:FillHood()
    local w = self.hoodWin
    if not w then return end
    local list = w.list
    -- Following when the last line was in view; else what you read stays
    -- put - even as the oldest lines drop off the top (Sniper.REQ_MAX kept).
    local follow = atEnd(list)
    local log = Sniper.reqLog or {}
    local oldest = log[#log] and log[#log].seq or 0
    if not follow and self.hoodOldest and oldest > self.hoodOldest then
        list.offset = math.max(0, (list.offset or 0) - (oldest - self.hoodOldest))
    end
    self.hoodOldest = oldest
    -- (One table, filled again each time; the lines' text is kept on each
    -- entry, so only new or answered lines are formatted.)
    self.hoodBuf = self.hoodBuf or {}
    list:SetItems(LB.HoodLines(nil, nil, self.hoodBuf), true)
    if follow then
        self:HoodToLatest()
    else
        w.latest:Show()
    end
    if list.EnableMouseWheel then
        list:EnableMouseWheel(not (Sniper.WheelTaken and Sniper.WheelTaken()))
    end
    local n = list.VisibleCount and list:VisibleCount() or 1
    self.hoodFirst = (list.offset or 0) + 1
    self.hoodLast = math.min(#(list.items or {}), (list.offset or 0) + n)   -- (tests)
end

------------------------------------------------------------------ Hooks

-- (One redraw on the next frame for a burst of them - LB:RequestRefresh.)
for _, ev in ipairs({ "SNIPER_BOARD", "SNIPER_CHANGED", "SNIPER_TICK" }) do
    A:On(ev, function() LB:RequestRefresh() end)
end
-- An item's listings just came in: open price lists redraw on the next
-- frame, not at the board's next whole redraw (Parzival 11-17) - with the
-- board's own redraw when the same answer moved a tile too.
A:On("SNIPER_LADDER", function()
    if LB:IsShown() and #LB.pinOrder > 0 then LB:RequestRefresh(true) end
end)
A:On("CLOSED", function()
    LB:Hide()
    if LB.hoodWin then LB.hoodWin:Hide() end   -- closes with the auction house
end)

--- A target saved again (SAVE TARGET - Sniper.ReplaceDef, Parzival round
--- 9): its open price lists move to the new copy's tiles.
function LB:RekeyGroup(oldGroup, newGroup)
    if not (oldGroup and newGroup) or oldGroup == newGroup then return end
    local prefix = oldGroup .. "|"
    for i, k in ipairs(self.pinOrder) do
        if k:sub(1, #prefix) == prefix then
            local nk = newGroup .. k:sub(#oldGroup + 1)
            if not self.pins[nk] then
                local p = self.pins[k]
                self.pins[k] = nil
                self.pins[nk] = p
                if p then p.key = nk end
                self.pinOrder[i] = nk
            end
        end
    end
    if self:IsShown() then self:Refresh() end
end
A:On("SNIPER_DEF_REPLACED", function(oldGroup, newGroup) LB:RekeyGroup(oldGroup, newGroup) end)

if F.Registry and F.Registry.On then
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= nil and moduleKey ~= "auction" then return end
        if path and not tostring(path):find("^sniper%.board") then return end
        if LB:IsShown() then LB:Refresh() end
    end)
end

--- Follows the auction window: opens with it when it was left open, hides
--- with it, keeps its scale.
function LB:HookWindow()
    local f = A.Window and A.Window.frame
    if not f or self.hooked then return end
    self.hooked = true
    f:HookScript("OnShow", function()
        if A.CharDB().liveBoard then
            C_Timer.After(0, function() if f:IsShown() then LB:Show() end end)
        end
    end)
    f:HookScript("OnHide", function()
        LB:Hide()
        if LB.hoodWin then LB.hoodWin:Hide() end
    end)
    -- LIVE BOARD in the window's header, beside POSTING BESIDE: from any
    -- tab (Parzival 11-14). The Sniper tab's button does the same.
    if f.AddHeaderButton then
        self.headerButton = f:AddHeaderButton("LIVE BOARD", 110, function() LB:Toggle() end,
            "Live board", "Opens (or closes) the sniper's live board under the auction window - from any tab.")
        -- UNDER THE HOOD (round 8: from the board's top line to here, so it
        -- opens with the board closed too).
        self.hoodButton = f:AddHeaderButton("UNDER THE HOOD", 130, function() LB:ToggleHood() end,
            "Under the hood", "Every message sent to the auction house - by the sniper, the live board, the Market tab, Posting, Browse, My auctions, the full scan, another addon or Blizzard's window - with the time, who sent it and how long each took to answer. Only calls that reach the server (and count against its limit) are listed. Opens beside the auction window.")
    end
    if f:IsShown() and A.CharDB().liveBoard then LB:Show() end
end

hooksecurefunc(A.Window, "Build", function() LB:HookWindow() end)
hooksecurefunc(A.Window, "ApplyScale", function()
    if LB.frame and A.Window.frame then
        LB.frame:SetScale(A.Window.frame:GetScale())
        place()
    end
end)
