--[[---------------------------------------------------------------------------
    ForeverForge Auction - Buy.lua

    Buying without Blizzard's "are you sure" box. The Sniper (Sniper.lua)
    buys through the same rules, and so does the Market tab's Buy button
    (Parzival 11-13 / Walord), with its own checks at the quote
    (marketQuote, below).

    The rules, from the client's API documentation:
      - PlaceBid (buying an item) needs a real click or key press, and
        nothing else. Called straight from our button's click, it buys.
      - StartCommoditiesPurchase (cloth, ore, anything stackable) needs a
        click too. The server then quotes a price, and
        ConfirmCommoditiesPurchase does NOT need one - so a commodity is
        also one click: start on the click, confirm when the quote arrives.
        If the quote is higher than the price we showed, we ask first.
    So buying is one click (or one key press) per listing. No addon
    can buy on its own; the server refuses.

    Shopping for an alt (the window's "Shopping for" picker): a purchase
    started with opts.forKey is noted for that character once the server
    says it went through - one note per purchase, never for yourself
    (core 2.0, nil-checked; A.NoteBoughtFor). Bags with its alt groupings
    on sets the item aside for it (core's F.Alts:AddIntent, only then).
    Without them Auction keeps its own note (Paid.lua), tied to the copy
    that arrives, whose tooltip names the alt (Tooltip.lua), and the
    wording around the purchase says to mail it instead of promising it's
    set aside (A.SetsAside). PURCHASE_FOR(itemID, key, quantity) is fired
    then too.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local AH = C_AuctionHouse

local Buy = {}
A.Buy = Buy

local function errorText(err)
    if AuctionHouseUtil and AuctionHouseUtil.GetErrorText then
        local ok, text = pcall(AuctionHouseUtil.GetErrorText, err)
        if ok and text then return text end
    end
    return "the auction house refused (error " .. tostring(err) .. ")"
end
Buy.ErrorText = errorText

-------------------------------------------------------------- Confirm box

-- The suite's own dialog (W:Confirm), in the skin, at the auction window's
-- scale. Its ACCEPT is a real button click, so `yes` may call PlaceBid,
-- StartCommoditiesPurchase or post: those need a click or key press, not
-- one of Blizzard's own popups. Cancel, Escape or the box closing any
-- other way runs `no`.
-- An older core without W:Confirm gets the game's popup (a new key in
-- Blizzard's table, never a new table), as before.
local function popupConfirm(text, yes, no)
    if not StaticPopupDialogs.FOREVERFORGE_AUCTION_CONFIRM then
        StaticPopupDialogs.FOREVERFORGE_AUCTION_CONFIRM = {
            text = "%s",
            button1 = ACCEPT or "Accept",
            button2 = CANCEL or "Cancel",
            OnAccept = function(_, data) if data and data.yes then data.yes() end end,
            OnCancel = function(_, data) if data and data.no then data.no() end end,
            timeout = 0,
            whileDead = 1,
            hideOnEscape = 1,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("FOREVERFORGE_AUCTION_CONFIRM", text, nil, { yes = yes, no = no })
end

-- The suite's dialog is one shared box: a newer question (ours or another
-- module's) takes it over without answering the one on it. The game's
-- popup ran Cancel then, so a confirm that is taken over still runs `no`.
-- Checked a frame after the box hides: a button's answer runs straight
-- after the hide, so by then only a box nobody answered is left.
local asking        -- { yes, no, done } for the confirm on the box
local hookedBox

local function answer(t, fn)
    if t.done then return end
    t.done = true
    if asking == t then asking = nil end
    if fn then fn() end
end

local function watchBox(box)
    if hookedBox == box or not (box and box.HookScript) then return end
    hookedBox = box
    box:HookScript("OnHide", function()
        local t = asking
        if not t or t.done or not (C_Timer and C_Timer.After) then return end
        C_Timer.After(0, function() answer(t, t.no) end)
    end)
end

--- `yes` runs from the Accept click, so it may call PlaceBid.
--- opts.title (the dialog's heading), opts.yesText ("ACCEPT").
function Buy.Confirm(text, yes, no, opts)
    local W = F.Widgets
    if not W.Confirm then popupConfirm(text, yes, no) return end
    opts = opts or {}
    local window = A.Window and A.Window.frame
    local t = { no = no }
    local box = W:Confirm(text, function() answer(t, yes) end, function() answer(t, no) end, {
        title = opts.title or "Auction house",
        yesText = opts.yesText or "ACCEPT",
        owner = (window and window:IsShown()) and window or nil,
        -- A newer purchase question takes over from the one on screen (its
        -- "no" runs), as the game's popup did.
        replace = true,
    })
    -- Set after the box is up: showing it hid (took over) the one before.
    asking = t
    watchBox(box)
end

-------------------------------------------------------- Bought for an alt

-- Item purchases waiting for the server's "bought": auctionID -> { itemID,
-- key, at }. Kept apart from `busy` (which gives up after 6 seconds)
-- so a slow answer still lands on the right alt.
local forAuction = {}
local FOR_WAIT = 120

--- Who a purchase is for: an alt's key, or nil (you, or no core 2.0).
local function forWhom(opts)
    local key = type(opts) == "table" and opts.forKey or nil
    if not key or not (F.Alts and F.Alts.AddIntent) then return nil end
    if F.PlayerKey and key == F.PlayerKey() then return nil end
    return key
end

--- A purchase for alt `key` went through: note it, once. While Bags sets
--- it aside (A.SetsAside, F.IntentTakers) that's core's purchase note
--- (F.Alts:AddIntent), which Bags takes as it lands. Without a taker core
--- is never told - a note nobody takes would wait a week and claim the
--- next copy of that item you're mailed (the rule Vendor and quests keep
--- too) - and Auction keeps its own instead (Paid.NoteBoughtFor: tied to
--- the copy that arrives, for its tooltip). source: "auction"/"sniper";
--- item: an ID or link; each: the price of one (optional).
function A.NoteBoughtFor(item, key, source, qty, each)
    if not item or type(key) ~= "string" or not (F.Alts and F.Alts.AddIntent) then return false end
    source = source or "auction"
    if A.SetsAside(source) then
        local ok, saved = pcall(F.Alts.AddIntent, F.Alts, item, key, source)
        return ok and saved and true or false
    end
    local id = tonumber(item) or (type(item) == "string" and tonumber(item:match("item:(%-?%d+)")))
    if F.PlayerKey and key == F.PlayerKey() then return false end
    return (id and A.Paid and A.Paid.NoteBoughtFor and A.Paid.NoteBoughtFor(id, key, source, qty, each)) and true or false
end

--- The purchase went through: note it for the alt (once).
local function noteFor(itemID, key, qty, each)
    if not itemID or not key then return false end
    if A.NoteBoughtFor(itemID, key, "auction", qty, each) then
        A:Fire("PURCHASE_FOR", itemID, key, qty or 1)
        return true
    end
    return false
end
Buy.NoteFor = noteFor   -- (tests)

local function pruneFor()
    local now = GetTime()
    for id, e in pairs(forAuction) do
        if now - (e.at or 0) > FOR_WAIT then forAuction[id] = nil end
    end
end

--- The question, with opts.note (lines about alts) under it.
local function withNote(text, opts)
    local note = type(opts) == "table" and opts.note
    if type(note) == "string" and note ~= "" then return text .. "\n\n" .. note end
    return text
end

--------------------------------------------------------- Won auctions

-- Auctions you bought (auctionID -> GetTime()), in any window. One auction
-- has one buyer, but the game's own copy of an item's search results (read
-- at once for buying, and a refresh's at-once answer) still lists one
-- you've just bought. A PlaceBid on it can't buy it twice - the server
-- only answers with the red "Internal auction error." (Equinox 11-19: one
-- after every sniper buy). So one you won is never bid on again. Auction
-- IDs never repeat; WON_FOR only keeps the list short.
Buy.WON_FOR = 3600
Buy.won = {}

--- Did you buy this auction (this session, in the last WON_FOR seconds)?
function Buy.Won(auctionID)
    local t = auctionID and Buy.won[auctionID]
    if not t then return false end
    if GetTime() - t > Buy.WON_FOR then Buy.won[auctionID] = nil return false end
    return true
end

---------------------------------------------------------------- Items

--- Buy one listing. Must be called from a click or key press.
--- @param confirm  show our confirm box first
--- @param opts     optional { itemID, forKey (an alt: noted for it once
---                 bought), note (more lines for the confirm box) }
function Buy:Item(auctionID, buyout, name, confirm, opts)
    if not auctionID or not buyout or buyout <= 0 then return false end
    -- Already yours (a list still showing it): the server would only say
    -- "Internal auction error."
    if Buy.Won(auctionID) then
        A.Say("you've already bought that one - it's on its way to your mailbox.")
        return false
    end
    if GetMoney() < buyout then
        A.Say("you don't have enough money for that.")
        return false
    end
    local forKey = forWhom(opts)
    local itemID = type(opts) == "table" and opts.itemID or nil
    -- Who buys (UNDER THE HOOD): the caller's A.From, else Browse.
    local from = (type(opts) == "table" and opts.from) or A.hoodFrom or "Browse"
    local function go()
        self.busy = { kind = "item", auctionID = auctionID, at = GetTime(), itemID = itemID, forKey = forKey }
        local was = A.From(from)
        pruneFor()
        -- Always set: an older entry for this listing (an alt purchase
        -- that failed) must not note a purchase for You.
        forAuction[auctionID] = (forKey and itemID) and { itemID = itemID, key = forKey, at = GetTime(), each = buyout } or nil
        AH.PlaceBid(auctionID, buyout)
        A.From(was)
    end
    if confirm then
        Buy.Confirm(withNote(string.format("Buy %s for %s?", name or "this", A.Money(buyout)), opts), go, nil,
            { title = "Buy", yesText = "BUY" })
    else
        go()
    end
    return true
end

------------------------------------------------------------ Commodities

--- Buy the cheapest `quantity` of a commodity. Must be called from a click.
--- @param expectedTotal  the total we showed; a higher quote asks first
--- @param maxUnit        optional hard ceiling per item: a quote above it is
---                       refused, never asked about (the sniper)
--- A confirmed stackable purchase we stop waiting on may still go through:
--- remember it, so a late "bought" is counted against the spending limit.
-- AH-03 (Wohee's audit; Parzival 11-25): the server's answers to a
-- stackable purchase - its price, "bought", "failed" - don't say which
-- item they're about, so each is matched to the one purchase waiting. One
-- we stopped waiting for (no answer in time, STOP, an error) may still be
-- answered late, and that answer would be taken for the NEXT purchase's: a
-- price never checked against it confirmed, or another purchase's "bought"
-- counted for it. So while such an answer is still owed, no new stackable
-- purchase starts (IsBusy says busy, Commodity refuses) - until it comes,
-- or for STRAY_WAIT seconds. (Fails closed: at worst a short pause.)
Buy.STRAY_WAIT = 10
--- Does the server still owe this purchase an answer? Started and not
--- yet priced, or confirmed and not yet bought / failed.
local function owesAnswer(p)
    return p ~= nil and (p.confirmed == true or not p.quoted)
end
Buy.OwesAnswer = owesAnswer   -- (tests)
--- Is an answer about a purchase we let go of still on its way?
function Buy.AnswerOwed()
    local t = Buy.stray
    if not t then return false end
    if GetTime() - t >= Buy.STRAY_WAIT then Buy.stray = nil return false end
    return true
end
-- An answer came that belongs to no purchase waiting: the one owed.
local function strayCame() Buy.stray = nil end

local function letGo(p)
    if owesAnswer(p) then Buy.stray = GetTime() end
    if p and p.confirmed then
        Buy.gaveUp = { itemID = p.itemID, quantity = p.quantity, cost = p.total or p.expected or 0,
            name = p.name, at = GetTime(), forKey = p.forKey }
    end
end

--- @param opts         optional { forKey (an alt: noted for it once bought),
---                      note (more lines for the confirm box),
---                      market (the Market tab's checks, Parzival 11-13 /
---                      Walord: { payAtMost = % over expectedTotal allowed
---                      (0 = exactly it), cheaper = "cancel" / "buy" when
---                      the quote is LOWER - cheaper ones turned up under
---                      the line, so the plan no longer holds - and
---                      maxSpend = the most one purchase may cost, 0 off).
---                      Needs maxUnit. Without it nothing changes - the
---                      sniper's checks are as they were.) }
function Buy:Commodity(itemID, quantity, expectedTotal, name, confirm, maxUnit, opts)
    if not itemID or not quantity or quantity < 1 then return false end
    -- AH-03: an answer about an earlier purchase may still come - it would
    -- be taken for this one's. Nothing starts until it has (or STRAY_WAIT).
    if Buy.AnswerOwed() or owesAnswer(self.pending) then
        local why = "not bought yet - the auction house hasn't answered your last purchase. Nothing was spent; try again in a few seconds."
        Buy.lastRefusal = { text = why, at = GetTime(), itemID = itemID }
        A.Say(why)
        return false
    end
    if expectedTotal and GetMoney() < expectedTotal then
        A.Say("you don't have enough money for that.")
        return false
    end
    local market = type(opts) == "table" and type(opts.market) == "table" and maxUnit and opts.market or nil
    local forKey = forWhom(opts)
    -- Who buys (UNDER THE HOOD; the confirm, sent later from an event, says
    -- the same): the caller's A.From, else the Market tab or Browse.
    local from = (type(opts) == "table" and opts.from) or A.hoodFrom or (market and "Market") or "Browse"
    local function go()
        -- Anything half-started before is cancelled first, so the quote
        -- that comes back can only be for THIS purchase.
        if self.pending then
            letGo(self.pending)
            pcall(AH.CancelCommoditiesPurchase)
        end
        self.pending = { itemID = itemID, quantity = quantity, expected = expectedTotal, name = name,
            maxUnit = maxUnit, at = GetTime(), forKey = forKey, market = market, from = from,
            -- A hard limit on the whole quote (the sniper: what the target
            -- may still spend, less the gold you keep - Wohee audit AH-01).
            maxTotal = type(opts) == "table" and tonumber(opts.maxTotal) or nil,
            -- Asked again when the quote comes, before confirming (the
            -- sniper: GO still on, not Watch only, target still ticked -
            -- Wohee audit P1-1/P1-2, 11-26). False or an error: not bought.
            stillWanted = type(opts) == "table" and type(opts.stillWanted) == "function" and opts.stillWanted or nil,
            -- The confirm box comes with the server's quote (below).
            ask = confirm and { note = type(opts) == "table" and opts.note or nil } or nil }
        self.busy = { kind = "commodity", at = GetTime() }
        local was = A.From(from)
        AH.StartCommoditiesPurchase(itemID, quantity)
        A.From(was)
    end
    -- Started right here, on the BUY click, even with the confirm popup on:
    -- the game only lets StartCommoditiesPurchase run from a click, and
    -- from our box's YES it was refused (Wohee 11-08: "game blocked
    -- StartCommoditiesPurchase"). The box asks once the server has quoted
    -- the price - as Blizzard's own window does - and its YES only confirms,
    -- which needs no click.
    go()
    return true
end

function Buy:Cancel()
    if self.pending then
        letGo(self.pending)
        pcall(AH.CancelCommoditiesPurchase)
        self.pending = nil
    end
    self.busy = nil
end

function Buy:IsBusy()
    if Buy.AnswerOwed() then return true end   -- (AH-03, above)
    if self.busy and GetTime() - self.busy.at > 6 then self.busy = nil end
    return self.busy ~= nil
end

-- How long a started purchase waits for its quote (it normally comes in
-- well under a second). A quote that comes later
-- than this (or a second one) is not trusted with a confirm: after an
-- "Internal auction error" a purchase used to stay pending, and a later
-- quote confirmed it - 1113 Bolts of Linen Cloth nobody asked for
-- (SkullCandyEdit, 0.6.1).
local QUOTE_WAIT = 2

-- BUY SAFETY (2.8.12, a CurseForge comment 11-21: "the cheapest was 8,
-- clicked buy, spent 70g"): a purchase with no price ceiling of its own
-- (Browse's BUY on cloth, ore...) never goes through at a quote FAR over
-- the total it showed - more than FAR_PCT over it and at least FAR_MIN
-- copper more - whatever "Ask if the price went up" says, and with the
-- confirm popup on too. Someone bought the cheap ones first and the same
-- amount now comes from much dearer listings: it stops and says why, and
-- a new BUY click buys at the new price. (A smaller rise asks, or with
-- that setting off is bought, as before.)
Buy.FAR_PCT, Buy.FAR_MIN = 10, 10000

--- Is a quote far over what was shown (Buy.FAR_PCT / Buy.FAR_MIN)?
function Buy.FarOver(expected, total)
    expected, total = tonumber(expected), tonumber(total)
    if not (expected and expected > 0 and total) then return false end
    return total * 100 > expected * (100 + Buy.FAR_PCT) and total - expected >= Buy.FAR_MIN
end

--- The Market tab's quote checks (Parzival 11-13 / Walord). The server
--- buys "the cheapest N", not "everything under a price", so the quote is
--- held against what the Buy button showed:
---   any of them at or over the price you clicked (maxUnit = it less 1c):
---     cancel - that line is never crossed
---   dearer than shown by more than "Pay at most" allows (someone bought
---     part of it first): cancel
---   cheaper than shown (more turned up under your price, so the same
---     listings wouldn't be cleared): cancel, unless "If more appears under
---     the price" says buy it anyway
---   over "Most per purchase": cancel
--- Otherwise it's confirmed (that needs no click). A cancel says why in one
--- line and ends with PURCHASE_DONE(false, itemID): the Market looks again
--- at once and its Buy button shows the new amount - a new purchase needs
--- a new click.
local function marketQuote(p, unitPrice, totalPrice)
    local m = p.market
    local pct = math.max(0, tonumber(m.payAtMost) or 0)
    local allowed = p.expected and math.floor(p.expected * (100 + pct) / 100) or nil
    local maxSpend = tonumber(m.maxSpend) or 0
    local name = p.name or ""
    local why
    if totalPrice > p.quantity * p.maxUnit or (unitPrice and unitPrice > p.maxUnit) then
        why = string.format("not bought - %d %s would now cost %s: some would be at or over the price you clicked (%s each). Someone bought the cheap ones first; it looks again - click Buy for the new amount.",
            p.quantity, name, A.MoneyPlain(totalPrice), A.MoneyPlain(p.maxUnit + 1))
    elseif allowed and totalPrice > allowed then
        why = string.format("not bought - someone bought part of it first: %d %s now cost %s, not the %s the button showed%s. It looks again - click Buy for the new amount.",
            p.quantity, name, A.MoneyPlain(totalPrice), A.MoneyPlain(p.expected),
            pct > 0 and (" (" .. pct .. "% more allowed)") or "")
    elseif p.expected and totalPrice < p.expected and m.cheaper ~= "buy" then
        why = string.format("not bought - cheaper %s turned up under your price: %d now cost %s, not %s, so it wouldn't buy everything under your price. It looks again - click Buy for the new amount.",
            name, p.quantity, A.MoneyPlain(totalPrice), A.MoneyPlain(p.expected))
    elseif maxSpend > 0 and totalPrice > maxSpend then
        why = string.format("not bought - %d %s would cost %s, over your most per purchase (%s, Auction settings \194\187 Market).",
            p.quantity, name, A.MoneyPlain(totalPrice), A.MoneyPlain(maxSpend))
    end
    if why then
        Buy.lastRefusal = { text = why, at = GetTime(), itemID = p.itemID }
        A.Say(why)
        Buy:Cancel()
        A:Fire("PURCHASE_DONE", false, p.itemID)
        return
    end
    p.confirmed = true
    AH.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
end
Buy.MarketQuote = marketQuote   -- (tests)

A:On("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
    local p = Buy.pending
    if not p then strayCame() return end
    -- AH-03: started while an earlier one's answer was still owed (not
    -- from our buttons - they wait): this price may be that one's. Never
    -- confirmed on it.
    if Buy.stray and (p.at or 0) >= Buy.stray then
        strayCame()
        p.quoted = true
        local why = "not bought - an answer about an earlier purchase came in late, so this price can't be trusted. Nothing was spent; it looks again."
        Buy.lastRefusal = { text = why, at = GetTime(), itemID = p.itemID }
        A.Say(why)
        Buy:Cancel()
        A:Fire("PURCHASE_DONE", false, p.itemID)
        return
    end
    if p.quoted or GetTime() - (p.at or 0) > QUOTE_WAIT then
        -- (This late price IS its answer - nothing more is owed for it,
        -- unless it was already confirmed.)
        p.quoted = true
        Buy:Cancel()
        A:Fire("PURCHASE_DONE", false, p.itemID)
        return
    end
    p.quoted = true
    p.total = totalPrice
    -- Wohee audit (sniper P1-1/P1-2, 11-26): the purchase was started, then
    -- STOP, Watch only or an untick came before its price did. Whoever
    -- started it no longer wants it: never confirmed (nothing was spent).
    if p.stillWanted then
        local okW, want = pcall(p.stillWanted)
        if not (okW and want) then
            local why = string.format("not bought - %d %s: the sniper was stopped, set to Watch only or its target unticked before the price came back. Nothing was spent.",
                p.quantity or 0, p.name or "")
            Buy.lastRefusal = { text = why, at = GetTime(), itemID = p.itemID }
            A.Say(why)
            Buy:Cancel()
            A:Fire("PURCHASE_DONE", false, p.itemID)
            return
        end
    end
    -- Fail closed (Parzival 11-25): a quote we can't read, or a purchase
    -- with neither a price ceiling nor a total shown to hold it to, was
    -- confirmed with nothing checked (the far-over check needs the total).
    -- Never happens from our own buttons today; nothing is spent if it does.
    local expected = tonumber(p.expected)
    if type(totalPrice) ~= "number" or (not p.maxUnit and not (expected and expected > 0)) then
        local why = string.format("not bought - %s: the auction house's price for %d %s couldn't be checked. Nothing was spent - click BUY again.",
            type(totalPrice) ~= "number" and "no price came back" or "no total to hold it to", p.quantity or 0, p.name or "")
        Buy.lastRefusal = { text = why, at = GetTime(), itemID = p.itemID }
        A.Say(why)
        Buy:Cancel()
        A:Fire("PURCHASE_DONE", false, p.itemID)
        return
    end
    -- A Market tab purchase: its own checks (above); never a confirm box.
    if p.market and p.maxUnit then
        marketQuote(p, unitPrice, totalPrice)
        return
    end
    -- No ceiling of its own (Browse): never far over the total shown.
    if not p.maxUnit and Buy.FarOver(p.expected, totalPrice) then
        local why = string.format("not bought - %d %s would now cost %s, not the %s shown: someone bought the cheaper ones first, so these would come from much dearer listings. Nothing was spent - check the new total and click BUY again if you still want them.",
            p.quantity, p.name or "", A.MoneyPlain(totalPrice), A.MoneyPlain(p.expected))
        Buy.lastRefusal = { text = why, at = GetTime(), itemID = p.itemID }
        A.Say(why)
        Buy:Cancel()
        A:Fire("PURCHASE_DONE", false, p.itemID)
        return
    end
    -- A hard ceiling (the sniper) is never crossed: someone listing cloth at
    -- 999g hoping a big buy reaches it gets nothing from us.
    if p.maxUnit then
        -- Never over the ceiling per item, and never more than the total
        -- we worked out from the listings (a cent a piece for rounding).
        local overTotal = p.expected and totalPrice > p.expected + p.quantity
        if p.maxTotal and totalPrice > p.maxTotal then
            local why = string.format("not bought - %d %s would cost %s, more than this target may still spend (%s, after the gold you keep). It looks again.",
                p.quantity, p.name or "", A.MoneyPlain(totalPrice), A.MoneyPlain(p.maxTotal))
            Buy.lastRefusal = { text = why, at = GetTime(), itemID = p.itemID }
            A.Say(why)
            Buy:Cancel()
            A:Fire("PURCHASE_DONE", false, p.itemID)
            return
        end
        if totalPrice > p.quantity * p.maxUnit or (unitPrice and unitPrice > p.maxUnit) or overTotal then
            A.Buy.lastRefusal = { text = "the price went up - someone bought the cheapest first", at = GetTime() }
            if overTotal and totalPrice <= p.quantity * p.maxUnit then
                -- Under the ceiling on average, but dearer than the listings
                -- we saw: the cheap ones went, so some of these would now be
                -- over the limit - the quote only gives the total (Sucette
                -- 11-13: "the average would still be lower than my max").
                A.Say(string.format("not bought - someone bought the cheapest %s first: %d now cost %s, not the %s we saw, so some of them would be over your %s each. It looks again.",
                    p.name or "", p.quantity, A.MoneyPlain(totalPrice), A.MoneyPlain(p.expected), A.MoneyPlain(p.maxUnit)))
            else
                A.Say(string.format("not bought - %d %s would now cost %s, over your %s each. Someone bought the cheap ones; it looks again.",
                    p.quantity, p.name or "", A.MoneyPlain(totalPrice), A.MoneyPlain(p.maxUnit)))
            end
            Buy:Cancel()
            -- (The sniper looks at this item again at once - only for this
            -- kind of refusal: Sniper.Recheck.)
            Buy.priceRose = p.itemID
            A:Fire("PURCHASE_DONE", false, p.itemID)
            Buy.priceRose = nil
            return
        end
        -- Under the ceiling: bought - unless the confirm popup is on (a
        -- bait buy from Posting), which asks below.
        if not p.ask then
            p.confirmed = true
            AH.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
            return
        end
    end
    -- The confirm popup is on: ask now, with the price the server quoted.
    if p.ask then
        local rose = p.expected and totalPrice > p.expected + p.quantity
        local text = string.format("Buy %d %s for %s?", p.quantity, p.name or "", A.Money(totalPrice))
        if rose then text = text .. string.format("\n\nThe price went up (you saw %s).", A.Money(p.expected)) end
        p.asking = GetTime()
        Buy.Confirm(withNote(text, p.ask),
            function()
                if Buy.pending ~= p then return end
                p.asking, p.at = nil, GetTime()
                p.confirmed = true
                AH.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
            end,
            function()
                if Buy.pending ~= p then return end
                Buy:Cancel()
                A:Fire("PURCHASE_DONE", false, p.itemID)
            end,
            { title = "Buy", yesText = "BUY" })
        return
    end
    -- A little slack for rounding; anything more is a real price rise.
    if p.expected and totalPrice > p.expected + p.quantity and A.Get("buy.askIfHigher", true) then
        p.asking = GetTime()
        Buy.Confirm(string.format("The price went up.\n\n%d %s now cost %s (you saw %s). Buy anyway?",
            p.quantity, p.name or "", A.Money(totalPrice), A.Money(p.expected)),
            function()
                -- Still this purchase? (The box may have sat open past the
                -- watchdog, or a newer purchase started.)
                if Buy.pending ~= p then return end
                p.asking, p.at = nil, GetTime()
                p.confirmed = true
                AH.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
            end,
            function()
                -- Only if it's still this purchase: the watchdog may have
                -- given it up already, and a newer one must not be cancelled.
                if Buy.pending ~= p then return end
                Buy:Cancel()
                A:Fire("PURCHASE_DONE", false, p.itemID)
            end,
            { title = "The price went up", yesText = "BUY ANYWAY" })
        return
    end
    p.confirmed = true
    AH.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
end)

-- No answer at all: a started purchase that never gets its quote (or a
-- confirmed one that never says done) is given up, so nothing waits on it
-- for ever. It used to: the sniper then sat on "1 ready to buy", stopped
-- looking, and ignored the wheel until the auction house was closed
-- (SkullCandyEdit, DirtyPeaches, 0.6.2).
local ANSWER_WAIT = 5
local ASK_WAIT = 60
local watchdog = CreateFrame("Frame")
local tick = 0
watchdog:SetScript("OnUpdate", function(_, elapsed)
    tick = tick + elapsed
    if tick < 0.1 then return end
    tick = 0
    local p = Buy.pending
    if not p then return end
    -- Waiting on you (the confirm box): up to a minute.
    if p.asking then
        if GetTime() - p.asking > ASK_WAIT then
            Buy:Cancel()
            A:Fire("PURCHASE_DONE", false, p.itemID)
        end
        return
    end
    local age = GetTime() - (p.at or 0)
    if (not p.quoted and age > QUOTE_WAIT) or age > ANSWER_WAIT then
        Buy:Cancel()
        A:Fire("PURCHASE_DONE", false, p.itemID)
    end
end)

A:On("COMMODITY_PRICE_UNAVAILABLE", function()
    if not Buy.pending then strayCame() return end
    Buy.pending.quoted = true   -- (its answer: nothing more owed)
    A.Say("that price is gone - someone bought them first. Search again for the new price.")
    local itemID = Buy.pending.itemID
    Buy:Cancel()
    A:Fire("PURCHASE_DONE", false, itemID)
end)

-- "Bought" and "failed" only count for a purchase we confirmed. One that
-- turns up late - about a purchase an error already ended - used to wipe
-- out the NEXT purchase, half-started, and leave the server waiting on it.
A:On("COMMODITY_PURCHASE_SUCCEEDED", function()
    local p = Buy.pending
    if not (p and p.confirmed) then strayCame() end
    if p and p.confirmed then
        Buy.pending, Buy.busy = nil, nil
        if p.forKey then noteFor(p.itemID, p.forKey, p.quantity, p.total and p.quantity and p.total / p.quantity) end
        -- (6th: the quoted total, what it really cost - Wohee audit AH-01.)
        A:Fire("PURCHASE_DONE", true, p.itemID, p.quantity, nil, nil, p.total)
        return
    end
    -- One we stopped waiting for went through after all: count it.
    local g = Buy.gaveUp
    if g and GetTime() - g.at < 120 then
        Buy.gaveUp = nil
        if g.forKey then noteFor(g.itemID, g.forKey, g.quantity, (g.cost or 0) > 0 and g.quantity and g.cost / g.quantity or nil) end
        A:Fire("PURCHASE_LATE", g.itemID, g.quantity, g.cost, g.name)
    end
end)

A:On("COMMODITY_PURCHASE_FAILED", function()
    local p = Buy.pending
    if not (p and p.confirmed) then
        strayCame()
        -- About one we'd let go of: it didn't go through after all.
        local g = Buy.gaveUp
        if g then
            Buy.gaveUp = nil
            A:Fire("PURCHASE_LATE_FAILED", g.itemID)
        end
        return
    end
    Buy.pending, Buy.busy = nil, nil
    -- Which one (user_m7uims 11-12: "nice to know what the purchase was for").
    local what = p.name
    if (not what or what == "") and p.itemID then
        what = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(p.itemID))
            or (GetItemInfo and GetItemInfo(p.itemID)) or nil
    end
    if what and what ~= "" then
        A.Say(string.format("the purchase of %s%s didn't go through - someone else probably got them first.",
            (p.quantity and p.quantity > 1) and (p.quantity .. " ") or "", what))
    else
        A.Say("the purchase didn't go through - someone else probably got them first.")
    end
    A:Fire("PURCHASE_DONE", false, p.itemID)
end)

A:On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    -- Yours now: never bid on again (see Buy.Won).
    if auctionID then Buy.won[auctionID] = GetTime() end
    if Buy.busy and Buy.busy.kind == "item" then Buy.busy = nil end
    -- Bought for an alt (only ours: a purchase in Blizzard's window or the
    -- sniper's isn't in the list).
    local e = auctionID and forAuction[auctionID]
    if e then
        forAuction[auctionID] = nil
        noteFor(e.itemID, e.key, 1, e.each)
    end
    A:Fire("PURCHASE_DONE", true, nil, 1, auctionID)
end)

A:On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    -- An error drops any purchase in progress, commodity ones too, so no
    -- later quote can confirm it.
    local itemID = Buy.pending and Buy.pending.itemID
    if Buy.pending then
        letGo(Buy.pending)
        pcall(AH.CancelCommoditiesPurchase)
        Buy.pending = nil
    end
    if Buy.busy then
        -- The listing wasn't bought: nothing to note for an alt.
        local auctionID = Buy.busy.kind == "item" and Buy.busy.auctionID or nil
        if auctionID then forAuction[auctionID] = nil end
        Buy.busy = nil
        A.Say(errorText(err))
        A.ErrNote("A purchase was refused by the auction house: " .. errorText(err),
            { item = itemID and tostring(itemID) or nil })
        -- Which listing and why (2.8.10: the Posting tab's bait BUY on a
        -- listing someone else bought first - Equinox 11-19).
        A:Fire("PURCHASE_DONE", false, itemID, nil, auctionID, err)
    end
end)

A:On("CLOSED", function()
    Buy.pending, Buy.busy, Buy.stray = nil, nil, nil
    if A.Sniper then A.Sniper:Stop(true) end
end)
