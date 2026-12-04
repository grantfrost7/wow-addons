--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/PostView.lua

    The post tab: SCAN BAGS, a list of what will be posted and at what price
    (and which condition set it), and a side panel of everything that won't
    be posted with the reason. POST NEXT - or the key binding - posts one
    item per press.

    Nothing happens until you press SCAN BAGS (ForeverForge Bags' sections
    set to the auction house are the one exception: they scan by
    themselves). The buttons follow Post:Phase() - see Post.lua - so nothing
    can be posted or skipped while prices are still coming in.

    The side panel has two tabs: WON'T POST (held back by your conditions,
    a SKIP or your ignore list - click one to bring it back) and CAN'T POST
    (the auction house won't take it: soulbound, quest items, your
    hearthstone, protected profession tools - shown with the reason only).

    Your other characters (ForeverForge 2.0, alt-aware): a line says how
    many more of the item your alts hold ("40 more on alts"); its hover
    names them, with how old each count is, and lists what they have up on
    the auction house. A price matched to your alt's listing ("Matches your
    other character") names that alt and its listing.

    Wave 4: the hover also says which alts could use it ("Upgrade for
    Brandy Mae (+9 Int)"); what an alt wants waits in WON'T POST, with
    POST THEM TOO under the panel; and a third tab, ON ALTS, lists what
    your alts could sell (read only), each item with MAIL ME.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local unpackColor = M.unpackColor

local SIDE_W = 270

local View = {}
-- Where the list (and the side panel) start: under the buttons, TO POST
-- and the column headings (My auctions' layout).
View.LIST_TOP = -82

-- "Brandy Mae" for an alt's key (class-colored, "(Bank)" added).
local function altName(key, plain)
    local L = A.AltAH
    if L and L.Name then return L.Name(key, plain) end
    return (tostring(key or "?"):gsub("%-[^%-]*$", ""))
end

--- The cheapest prices on the AH for a line, under the item's tooltip:
--- five different prices, how many at each, yours and bait marked.
local function addPoints(e)
    local pts = e.points
    if not pts or #pts == 0 then return end
    local tr, tg, tb = unpackColor(M.color.title or M.color.textBright)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Cheapest on the AH", tr, tg, tb)
    for i = 1, math.min(5, #pts) do
        local p = pts[i]
        local tag = ""
        if p.mine then tag = "  " .. A.ccRole("accent") .. "yours|r"
        elseif p.alt then tag = "  " .. A.ccRole("accent") .. altName(p.alt, true) .. "|r" end
        if i == 1 and e.bait then tag = tag .. "  " .. A.ccRole("amber") .. "bait?|r" end
        GameTooltip:AddDoubleLine(A.MoneyPlain(p.price) .. (e.commodity and " each" or ""),
            "(" .. p.qty .. ")" .. tag, 0.9, 0.9, 0.9, 0.75, 0.75, 0.75)
    end
end
View.AddPoints = addPoints

--- Your other characters and this line's item, under its tooltip: the
--- alt its price matches, how many each alt holds (and how old that count
--- is), and what they have listed. Nothing with the alt features off.
local function addAlts(e)
    local L = A.AltAH
    if not (L and L.On and L.On()) then return end
    local X = F.Alts
    local added = false
    local function gap()
        if not added then GameTooltip:AddLine(" ") added = true end
    end
    if e.altMatch and e.state ~= "posted" then
        gap()
        Kit.TipLine("Priced to match your other character " .. altName(e.altMatch.key) .. " ("
            .. A.MoneyPlain(math.floor(e.altMatch.price + 0.5)) .. (e.commodity and " each" or "")
            .. ") instead of going under it. Auction \194\187 Posting: Don't undercut your own alts.", "tipNote", true)
    end
    -- What your alts could sell (bags, bank, keyring - worn gear is bound),
    -- most first, each count with its own age.
    local P = A.Post
    local n, who = 0, nil
    if P and P.OnAlts then n, who = P.OnAlts(e.itemID) end
    if n > 0 and who and type(who.alts) == "table" then
        local rows = {}
        for _, a in ipairs(who.alts) do
            local c = P.AltSellable and P.AltSellable(a) or 0
            if c > 0 then rows[#rows + 1] = { a = a, n = c } end
        end
        table.sort(rows, function(x, y) return x.n > y.n end)
        local function part(a, label, count, src)
            if count <= 0 then return nil end
            local text = label .. " " .. count
            if X and X.AgeText then
                local ok, t = pcall(X.AgeText, X, a.key, src, { color = true })
                if ok and t and t ~= "" then text = text .. " (" .. t .. ")" end
            end
            return text
        end
        gap()
        Kit.TipLine("Also on your alts: " .. n, "tipTitle")
        for i, row in ipairs(rows) do
            if i > 4 then
                Kit.TipLine("  +" .. (#rows - 4) .. " more", "tipNote")
                break
            end
            local a = row.a
            local where = {}
            where[#where + 1] = part(a, "bags", (tonumber(a.bags) or 0) + (tonumber(a.keys) or 0), "bags")
            where[#where + 1] = part(a, "bank", tonumber(a.bank) or 0, "bank")
            GameTooltip:AddDoubleLine("  " .. altName(a.key), table.concat(where, ", "),
                0.9, 0.9, 0.9, 0.75, 0.75, 0.75)
        end
    end
    -- What your alts have listed (as each last saw the auction house) - of
    -- this line's own random suffix only (Equinox 11-19).
    local suffix = 0
    if not e.commodity then
        suffix = e.suffix
        if suffix == nil then suffix = e.key and e.key.itemSuffix or 0 end
    end
    local listed = L.ForItem and L.ForItem(e.itemID, { live = true, suffix = suffix }) or {}
    if #listed > 0 then
        gap()
        for i, r in ipairs(listed) do
            if i > 4 then
                Kit.TipLine("  +" .. (#listed - 4) .. " more listings", "tipNote")
                break
            end
            Kit.TipLine(altName(r.key) .. " has " .. r.q .. " listed at "
                .. (r.u and A.MoneyPlain(r.u) or "bid only") .. " (AH read " .. L.AgeText(r.at) .. ")", "tipNote", true)
        end
    end
    -- Who could use it (plan AH-18, core's F.Alts:Wants): "Upgrade for
    -- Brandy Mae (+9 Int)", a quest or recipe of an alt's, asked for...
    if A.AltOn("postHints") and X and X.Wants and P and P.WantText then
        local ok, wants = pcall(X.Wants, X, e.link or e.itemID)
        if ok and type(wants) == "table" and #wants > 0 then
            gap()
            for i, w in ipairs(wants) do
                if i > 3 then
                    Kit.TipLine("  +" .. (#wants - 3) .. " more of your alts could use it", "tipNote")
                    break
                end
                local text = P.WantText(w)
                if text then Kit.TipLine(text:sub(1, 1):upper() .. text:sub(2), "tipNote", true) end
            end
        end
    end
    if e.heldForAlt then
        gap()
        Kit.TipLine("Held back for your alt - click it in WON'T POST (or POST THEM TOO) to post it anyway. Auction \194\187 Your alts.", "tipHint", true)
    end
end
View.AddAlts = addAlts

--- The status line: the counts. (What the lines still to post cost in
--- deposits - holyjezus, 10-04 - is on the TO POST line now, with what
--- they'd bring.)
local function statusText()
    local P = A.Post
    local ready, pricing, posted = P:Counts()
    local parts = { ready .. " ready" }
    -- REFRESH PRICES under way: how many lines it still waits on.
    local refreshing = P.RefreshLeft and P:RefreshLeft() or 0
    if refreshing > 0 then
        parts[#parts + 1] = A.ccRole("accent") .. "Refreshing " .. refreshing
            .. (refreshing == 1 and " line" or " lines") .. "...|r"
        pricing = pricing - refreshing
    end
    if pricing > 0 then parts[#parts + 1] = pricing .. " checking prices" end
    local held = P.HeldCount and P:HeldCount() or 0
    if held > 0 then parts[#parts + 1] = held .. " held for alts" end
    if posted > 0 then parts[#parts + 1] = posted .. " posted" end
    -- The blue lines: look before you post (Equinox 11-22).
    local check = View.CheckCount and View.CheckCount() or 0
    if check > 0 then parts[#parts + 1] = View.BlueCode() .. check .. " to check before POST|r" end
    return table.concat(parts, "  \194\183  ")
end

--- TO POST's line (Post.ReadyTotalText): "" before a scan.
local function totalText()
    local P = A.Post
    if not (P.scanned and P.ReadyTotal and P.ReadyTotalText) then return "" end
    local ok, t = pcall(P.ReadyTotal, P)
    return ok and P.ReadyTotalText(t) or ""
end
View.TotalText = totalText   -- (tests)

--- Both lines over the list: the counts and TO POST. (v nil: the
--- Posting page built last, if any.)
local function paintStatus(v)
    v = v or View.current
    if not (v and v.status) then return end
    v.status:SetText(statusText())
    if v.total then
        local text = totalText()
        v.total.text:SetText(text)
        v.total:SetShown(text ~= "")
    end
end

------------------------------------------------ Adding from your bags

--- Is the Posting page on screen (its tab, or POSTING BESIDE)?
--- A bait line's BUY label (2.8.12, a CurseForge comment 11-21: "the
--- cheapest was 8, clicked buy, spent 70g"): what one click buys - a
--- stackable's whole bait tier "BUY 9 (72g)", an item's one listing
--- "BUY (72g)". Plain "BUY" with nothing read yet.
--- 2.8.15 (Equinox 11-24: the gold on the button crowded the row so the
--- buttons overlapped): the button keeps the COUNT ("BUY 9" - the surprise
--- in that comment was buying 9, not 1) and the gold moved to its hover,
--- which already said what each costs and the total.
function View.BaitBuyLabel(e)
    local p = e and e.points and e.points[1]
    if not p then return "BUY" end
    if e.commodity then
        if not (p.qty and p.price) or p.qty <= 1 then return "BUY" end
        return string.format("BUY %d", p.qty)
    end
    return "BUY"
end

function View.PostingOnScreen()
    local Win = A.Window
    local page = Win and Win.pages and Win.pages.post
    return page and page.frame and page.frame:IsVisible() and true or false
end

--- Add the item in a bag slot to the list (Post:AddFromBag), saying why not.
local function addSlot(bag, slot)
    local ok, why = A.Post:AddFromBag(bag, slot)
    if not ok and why then A.Say(why) end
    return ok and true or false
end

--- An item held on the cursor, dropped on the Posting page (Parzival
--- 11-15): it goes back to its bag slot and joins the list.
function View.TakeCursor()
    if not GetCursorInfo then return false end
    local kind, id, link = GetCursorInfo()
    if kind ~= "item" or not id then return false end
    -- Where it came from (an item picked up from your bags says so).
    local bag, slot
    local cur = C_Cursor and C_Cursor.GetCursorItem and C_Cursor.GetCursorItem()
    if cur and cur.GetBagAndSlot then
        local ok, b, s = pcall(cur.GetBagAndSlot, cur)
        if ok then bag, slot = b, s end
    end
    if ClearCursor then ClearCursor() end
    if bag == nil then bag, slot = A.Post.FindInBags(id, link) end
    if bag == nil then
        A.Say("only items from your bags can be added to the Posting list.")
        return false
    end
    return addSlot(bag, slot)
end

--- A click on the page with an item on the cursor drops it (picked up with
--- a click rather than dragged).
local function clickDrop()
    if GetCursorInfo and GetCursorInfo() == "item" then
        View.TakeCursor()
        return true
    end
    return false
end
View.ClickDrop = clickDrop

--- Right-click in your bags while Posting is on screen (Parzival 11-15).
--- Blizzard's bag buttons hand a right-clicked item to its auction window
--- (AuctionHouseFrame:SetPostItem), which stays open - invisible - behind
--- ours. Hooked with hooksecurefunc, after Blizzard's code has run:
--- nothing of Blizzard's is replaced, no bag button is touched, and at a
--- vendor (or anywhere the auction house isn't open) this never runs - a
--- right-click there sells or uses the item as always.
function View.OnBagPostItem(_, itemLocation)
    if not (A.IsOpen() and View.PostingOnScreen()) then return false end
    if not (itemLocation and itemLocation.GetBagAndSlot) then return false end
    local ok, bag, slot = pcall(itemLocation.GetBagAndSlot, itemLocation)
    if not ok or bag == nil or slot == nil then return false end
    local added = addSlot(bag, slot)
    -- Blizzard's (hidden) sell window just took the item and LOCKED it in
    -- your bag - greyed out, and bag sorting stepped round it until the
    -- auction house closed (Parzival 11-17). The line is ours: let it go.
    if A.Post.ReleaseLock then
        A.Post.ReleaseLock(bag, slot)
        -- (And once more next frame, should its window set the item late.)
        if C_Timer and C_Timer.After then C_Timer.After(0, function() A.Post.ReleaseLock(bag, slot) end) end
    end
    return added
end

local hookedAH
function View.HookBagClicks()
    local f = _G.AuctionHouseFrame
    if not (f and type(f.SetPostItem) == "function" and hooksecurefunc) or hookedAH == f then return false end
    hookedAH = f
    hooksecurefunc(f, "SetPostItem", function(...) pcall(View.OnBagPostItem, ...) end)
    return true
end
do
    -- Blizzard's auction window loads with the auction house.
    local ev = CreateFrame("Frame")
    F.RegisterEvents(ev, "ADDON_LOADED")
    ev:SetScript("OnEvent", function(_, _, name)
        if name == "Blizzard_AuctionHouseUI" then View.HookBagClicks() end
    end)
    A:On("OPENED", function()
        View.HookBagClicks()
        C_Timer.After(0, function() View.HookBagClicks() end)
    end)
    View.HookBagClicks()
end

------------------------------------------------ Mouse wheel on the boxes

-- Over QTY and the gold / silver / copper boxes the wheel changes them
-- (Parzival 11-15): QTY by 1, gold by 1g, silver by 1s, copper by 1c;
-- Shift: by 10. Not while the sniper runs (GO): its wheel buys, and a box
-- that took the spin would stop that.
View.WHEEL_BIG = 10
local MONEY_UNIT = { 10000, 100, 1 }

function View.WheelOK()
    local S = A.Sniper
    -- (Watch only never takes the wheel - Parzival 11-17.)
    if S and S.WheelTaken then return not S.WheelTaken() end
    return not (S and S.running)
end

local function wheelStep(delta)
    local n = (IsShiftKeyDown and IsShiftKeyDown()) and View.WHEEL_BIG or 1
    return (delta or 0) > 0 and n or -n
end

--- The wheel over a row's QTY: one more or less, between 1 and how many
--- the line has. Returns the new quantity (nil: nothing changed).
function View.WheelQty(row, delta)
    local e = row and row.item
    if not e or e.state == "posted" or not View.WheelOK() then return nil end
    local cur = tonumber(row.qty:GetText()) or e.qty or e.count or 1
    local n = math.max(1, math.min(tonumber(e.count) or 1, cur + wheelStep(delta)))
    A.Post:SetQty(e, n)
    row.qty:SetText(tostring(e.qty or n))
    paintStatus()   -- TO POST follows the quantity
    return e.qty or n
end

--- The wheel over a row's gold (1), silver (2) or copper (3) box: the
--- price up or down by one of those, as if typed. Never under 1c - a step
--- that would go below that does nothing. Returns the new price.
function View.WheelMoney(row, which, delta)
    local e = row and row.item
    if not e or e.state == "posted" or not View.WheelOK() then return nil end
    if e.state == "pricing" and not e.manualPrice then return nil end
    local cur = row.money:GetValue() or e.price or 0
    local nv = cur + wheelStep(delta) * (MONEY_UNIT[which] or 1)
    if nv < 1 then return nil end
    row.money:SetValue(nv)
    A.Post:SetManualPrice(e, nv)
    paintStatus()   -- TO POST follows the price
    return nv
end

--- Each box on a row takes the wheel only while the sniper isn't running
--- (its wheel binding needs every spin then).
local function rowWheel(row)
    local on = View.WheelOK()
    local boxes = { row.qty, row.money.boxes[1], row.money.boxes[2], row.money.boxes[3] }
    for _, b in ipairs(boxes) do
        b.wheelOn = on
        if b.box.EnableMouseWheel then b.box:EnableMouseWheel(on) end
    end
end
View.RowWheel = rowWheel

--- A line's name and its "N in bags" (Parzival 11-17): the count sits
--- against `right` (the line's POST button, or QTY), as wide as its text -
--- never cut - and the name takes what's left, cut with "..." when long.
function View.LayoutName(row, right, gap)
    local have = row.have
    local text = have and have:GetText() or ""
    if have and text ~= "" then
        have:ClearAllPoints()
        have:SetPoint("RIGHT", right, "LEFT", -gap, 0)
        have:SetWidth(math.ceil(have:GetStringWidth() or 0) + 4)
        have:Show()
        row.name:SetPoint("RIGHT", have, "LEFT", -6, 0)
    else
        if have then have:Hide() end
        row.name:SetPoint("RIGHT", right, "LEFT", -gap, 0)
    end
end

--- Does this line show MATCH / UNDERCUT? A ready line priced from someone
--- else's cheapest by "Lowest on the AH" (not a price you typed).
function View.HasCut(e)
    return type(e) == "table" and e.state == "ready" and e.cutMode and e.fromLowest and not e.manualPrice and true or false
end

--- The line's MATCH / UNDERCUT state at the start of PRICE SET BY (2.8.10,
--- Equinox 11-19: the button names the click's action, so the state is
--- said here): "matching  ", "1c under  ", or "" without the button - and
--- "" when a minimum, maximum or the vendor moved the price off it (Equinox
--- 11-19: a Monkey capped at its maximum, 77s 85c, said "matching" beside a
--- 90s 60c cheapest; PRICE SET BY says "Capped at maximum: ..." instead).
function View.CutState(e)
    if not View.HasCut(e) then return "" end
    -- MATCH over your maximum (Equinox 11-19): says so - the price is over
    -- the cap PRICE SET BY would otherwise have named.
    if e.overMax and e.cutMode == "match" then return A.ccRole("textDim") .. "matching (over your max)|r  " end
    if e.priceMoved then return "" end
    if e.cutMode == "match" then return A.ccRole("textDim") .. "matching|r  " end
    local gap = (tonumber(e.cutFrom) or 0) - (tonumber(e.price) or 0)
    if gap > 0 then return A.ccRole("textDim") .. A.MoneyPlain(gap) .. " under|r  " end
    return A.ccRole("textDim") .. "undercut|r  "
end

--- Is the line's price NOT the automatic match (2.8.11, Equinox 11-20:
--- "flag 'Your Price' and 'Capped Price' ... by using color")? "yours" (a
--- price you typed or set), "capped" (your maximum holds it under the
--- cheapest), or nil (automatic - no flag).
function View.PriceFlag(e)
    if type(e) ~= "table" or e.state ~= "ready" then return nil end
    if e.yourPrice and e.manualPrice then return "yours" end
    if e.priceMoved == "max" and not e.overMax then return "capped" end
    return nil
end

--- The flag's colour: blue for both (Equinox 11-20, the suite's colour
--- meanings, used sparingly: gold = success, green = a productive
--- opportunity, red = caution or failure, blue = a lost opportunity - money
--- left on the table). The skin's "blue" role; the Blizzard skin's "blue"
--- is a pale gold (it would read as success there), so that skin keeps a
--- real blue.
View.FLAG_ROLE = { yours = "blue", capped = "blue" }
local FLAG_BLUE_BLIZZ = { 0.44, 0.71, 0.91, 1 }

--- The flag colour as { r, g, b, a } (nil: not flagged).
function View.FlagColor(e)
    local role = View.FLAG_ROLE[View.PriceFlag(e) or ""]
    if not role then return nil end
    if A.BLIZZ and role == "blue" then return FLAG_BLUE_BLIZZ end
    return M.color[role] or M.color.text
end

--- The flag colour as an inline code ("|cffRRGGBB"), nil when not flagged.
local function flagCode(e)
    local c = View.FlagColor(e)
    if not c then return nil end
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

--- The colour a line's price box text is drawn in.
function View.PriceColor(e)
    return View.FlagColor(e) or M.color.text
end

--- "cheapest other 1g 88s" (or the cheapest that's yours), for tooltips.
local function cheapestNote(e)
    if e.cutFrom then return "cheapest other " .. A.MoneyPlain(e.cutFrom) end
    if e.rawLowest then
        return "cheapest " .. A.MoneyPlain(e.rawLowest) .. ((e.rawMine or e.altMatch) and ", yours" or "")
    end
    return nil
end

--- The flag's tooltip line: "Your price 68s (cheapest other 1g 88s)" or
--- "Capped at your maximum: Average seen x5 = 77s (cheapest other 90s)".
--- nil on an automatic line.
function View.FlagText(e)
    local flag = View.PriceFlag(e)
    if not flag then return nil end
    local cheap = cheapestNote(e)
    local tail = cheap and (" (" .. cheap .. ")") or ""
    if flag == "yours" then
        return "Your price " .. A.MoneyPlain(e.price or e.manualPrice or 0) .. tail
    end
    return "Capped at your maximum: " .. (e.capWhy and (e.capWhy .. " = ") or "")
        .. A.MoneyPlain(e.price or 0) .. tail
end

--- Before the click (Equinox 11-20): how a flagged line's price stands
--- against the cheapest other seller - "What you're about to post is
--- underpriced: your price 68s vs the cheapest other 1g 88s (1g 20s
--- less)." nil without someone else's cheapest to compare (or no flag).
function View.GapText(e)
    local flag = View.PriceFlag(e)
    if not (flag and e.cutFrom and e.price) then return nil end
    local what = flag == "yours" and ("your price " .. A.MoneyPlain(e.price))
        or ("capped by your maximum (" .. (e.capWhy and (e.capWhy .. " = ") or "") .. A.MoneyPlain(e.price) .. ")")
    local their = " vs the cheapest other " .. A.MoneyPlain(e.cutFrom)
    local gap = e.cutFrom - e.price
    if gap > 0 then
        return "What you're about to post is underpriced: " .. what .. their .. " (" .. A.MoneyPlain(gap) .. " less)."
    elseif gap < 0 then
        return "Over the cheapest: " .. what .. their .. " (" .. A.MoneyPlain(-gap) .. " more)."
    end
    return "The same as the cheapest: " .. what .. their .. "."
end

--- The rule tinted with the flag's colour (only its own text: a note
--- after it, in its own colour, keeps that).
local function tintRule(rule, code)
    if rule == "" or not code then return rule end
    local head, rest = rule:match("^(.-)(|c.*)$")
    if not head then head, rest = rule, "" end
    if head == "" then return rule end
    return code .. head .. "|r" .. rest
end

--- PRICE SET BY's text for a line ("" while it's checking or posted):
--- MATCH / UNDERCUT's state, the rule, past bait, "(each)". "Your price" and
--- "Capped at maximum" are tinted (View.PriceFlag) - short; the why is in
--- the tooltips.
function View.RuleText(e)
    if type(e) ~= "table" or e.state == "posted" or (e.state == "pricing" and not e.manualPrice) then return "" end
    local rule = tintRule(e.rule or "", flagCode(e))
    return View.CutState(e) .. rule .. (e.pastBait and (A.ccRole("amber") .. " past bait|r") or "")
        .. (e.commodity and (A.ccRole("textDim") .. "  (each)|r") or "")
end

--- Does the line show the button at all? MATCH / UNDERCUT (View.HasCut),
--- and on a "Your price" line MATCH / AUTO, then UNDO for a moment after.
function View.ShowsCut(e)
    if View.HasCut(e) then return true end
    if type(e) ~= "table" or e.state ~= "ready" then return false end
    local act = A.Post:CutAction(e)
    return act == "auto" or act == "undo"
end

--- The button's text: what a click does. On a "Your price" line, MATCH
--- when your rules price from the cheapest (Lowest on the AH, as almost
--- everyone's do - what clearing it gives), AUTO when they don't (Average
--- seen, vendor, a fixed price): MATCH would say the wrong thing there.
function View.CutLabel(e)
    local act = A.Post:CutAction(e)
    if act == "auto" then return e.autoFromLowest and "MATCH" or "AUTO" end
    if act == "undo" then return "UNDO" end
    if act == "undercut" then return "UNDERCUT" end
    if act == "cap" then return "CAP" end
    return "MATCH"
end

--- Where PRICE SET BY goes on a line (Equinox 11-19: with MATCH /
--- UNDERCUT, BUY and BAIT? all on it, the column had 18 pixels left and the
--- rule - "Capped at maximum: ..." - was hidden): in its column when at
--- least `minW` is left there beside the buttons, else on a second line
--- under the item's name. Returns "column" or "under", and the column's
--- width left for it.
function View.RulePlace(ruleW, buttons, minW)
    local left = (ruleW or 0) - (buttons or 0)
    -- Always under the name, if you like (Equinox 11-24: tidy and the
    -- same on every line, and the buttons keep their room).
    if A.Get("post.ruleUnderName", false) then return "under", left end
    if left >= (minW or 0) then return "column", left end
    return "under", left
end

------------------------------------------------ The POST button's hover
-- Equinox 11-22: the line's own POST is where you decide, so its hover is a
-- short summary of the post - not the line's long tooltip. Only what the
-- line already knows (no search); redrawn while it's open when the line
-- changes (MATCH / UNDERCUT / CAP, BAIT?, a typed price, a new reading).

local function plainText(s)
    return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

--- "Matching - Lowest on the AH", "1c under - Lowest on the AH", "Capped
--- at maximum: ...", "Your price" - the rule, with MATCH / UNDERCUT's
--- state in front ("" while checking or posted).
function View.PriceSetBy(e)
    if type(e) ~= "table" or e.state == "posted" or (e.state == "pricing" and not e.manualPrice) then return "" end
    local cut = plainText(View.CutState(e)):gsub("^%s+", ""):gsub("%s+$", "")
    local rule = e.rule or ""
    if rule == "" and View.PriceFlag(e) == "yours" then rule = "Your price" end
    rule = tintRule(rule, flagCode(e))
    if cut ~= "" then
        cut = cut:sub(1, 1):upper() .. cut:sub(2)
        rule = rule ~= "" and (cut .. " - " .. rule) or cut
    end
    return rule .. (e.pastBait and (A.ccRole("amber") .. " (past bait)|r") or "")
end

--- What posting `qty` of a line at its price brings if it all sells, after
--- the auction house's 5% cut - as TO POST adds it up (Post:ReadyTotal): a
--- stackable is one listing, an item that doesn't stack a listing per copy.
function View.SaleNet(e, qty)
    local price = tonumber(e and e.price) or 0
    qty = math.max(1, math.floor(tonumber(qty or (e and (e.qty or e.count))) or 1))
    local Mail = A.Mail
    local function cut(total)
        return (Mail and Mail.Net and Mail.Net(total)) or math.floor(total * 0.95 + 0.5)
    end
    if e and e.commodity then return cut(math.floor(price * qty + 0.5)) end
    return cut(math.floor(price + 0.5)) * qty
end

------------------------------------------------ Posting history
-- Equinox 11-23: "keep track of how many times I have tried and failed to
-- sell" (PostLog.lua). A line's item + suffix: its history, and the amber
-- warning when it keeps not selling.

local function lineSuffix(e)
    local s = e.suffix
    if s == nil then s = (type(e.key) == "table" and e.key.itemSuffix) or 0 end
    return s
end

--- The amber "Tried 4x since it last sold - vendor or disenchant?" for a
--- line still to post, or nil.
function View.HistoryWarn(e)
    local PL = A.PostLog
    if type(e) ~= "table" or not e.itemID or e.state == "posted" or not (PL and PL.Warn) then return nil end
    local ok, text = pcall(PL.Warn, e.itemID, lineSuffix(e))
    if ok and text then return text end
    return nil
end

--- The whole history in the open tooltip (the POST hover - POST AGAIN's
--- too): true when there was one.
function View.AddHistory(e)
    local PL = A.PostLog
    if type(e) ~= "table" or not e.itemID or not (PL and PL.Lines) then return false end
    local ok, lines = pcall(PL.Lines, e.itemID, lineSuffix(e))
    if not ok or not lines then return false end
    GameTooltip:AddLine(" ")
    for _, l in ipairs(lines) do
        if l.kind == "title" then
            local tr, tg, tb = unpackColor(M.color.title or M.color.textBright)
            GameTooltip:AddLine(l.text, tr, tg, tb)
        elseif l.kind == "warn" then
            Kit.TipLine(A.ccRole("amber") .. l.text .. "|r", "tipBody", true)
        else
            Kit.TipLine(l.text, "tipBody", true)
        end
    end
    return true
end

--- Fill GameTooltip with the POST hover for a line.
function View.FillPostTip(e)
    local qty = math.max(1, math.floor(tonumber(e.qty or e.count) or 1))
    local each = e.commodity and " each" or ""
    Kit.TipLine("Click to post " .. qty .. " " .. (e.name or "?"), "tipTitle")
    Kit.TipLine("at " .. A.MoneyPlain(e.price or 0) .. each .. " now.", "tipBody")
    local by = View.PriceSetBy(e)
    if by ~= "" then Kit.TipLine("Price set by: " .. by, "tipBody", true) end
    -- A WON'T POST rule it breaks (it still posts - Equinox 11-22).
    local breaks = View.BreakNote(e)
    if breaks then Kit.TipLine(breaks, "tipBody", true) end
    -- Already up (Equinox 11-22), in the flag blue.
    local listed = View.AlreadyListed(e)
    if listed then
        local blue = View.BlueCode()
        local function at(x) return x.low and (" at " .. A.MoneyPlain(x.low) .. each) or "" end
        if listed.me then
            Kit.TipLine(blue .. "Already listed by you: " .. listed.me.n .. at(listed.me) .. "|r", "tipBody", true)
        end
        if listed.alts then
            Kit.TipLine(blue .. "Already listed by your alts: " .. listed.alts.n .. at(listed.alts)
                .. (#listed.alts.names > 0 and (" (" .. table.concat(listed.alts.names, ", ") .. ")") or "") .. "|r", "tipBody", true)
        end
    end
    -- The cheapest listings (five prices), bait and your own marked.
    local pts = e.points
    if pts and #pts > 0 then
        local tr, tg, tb = unpackColor(M.color.title or M.color.textBright)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Cheapest on AH:", tr, tg, tb)
        for i = 1, math.min(5, #pts) do
            local p = pts[i]
            local tag = ""
            if i == 1 and e.bait then tag = "  " .. A.ccRole("amber") .. "snipe?|r" end
            if p.mine then tag = tag .. "  " .. A.ccRole("accent") .. "yours|r"
            elseif p.alt then tag = tag .. "  " .. A.ccRole("accent") .. altName(p.alt, true) .. "|r" end
            GameTooltip:AddDoubleLine(A.MoneyPlain(p.price) .. each, "(" .. tostring(p.qty or 0) .. ")" .. tag,
                0.9, 0.9, 0.9, 0.75, 0.75, 0.75)
        end
    end
    -- How it has done before: tries, sales, expired (Equinox 11-23).
    View.AddHistory(e)
    GameTooltip:AddLine(" ")
    local P = A.Post
    if P and P.Deposit then
        local ok, dep = pcall(P.Deposit, P, e)
        if ok and tonumber(dep) then Kit.TipLine("Deposit: " .. A.MoneyPlain(dep) .. " for " .. qty, "tipNote") end
    end
    -- What you paid (Paid.lua), when it's known.
    local paid
    if A.Paid and A.Paid.ForLocation then
        local ok, p = pcall(A.Paid.ForLocation, A.Paid, e.loc, e.itemID)
        if ok and type(p) == "table" and tonumber(p.each) then paid = p end
    end
    if paid then
        Kit.TipLine("You paid: " .. A.MoneyPlain(paid.each) .. " each"
            .. ((paid.avg and tonumber(paid.n) and paid.n > 1) and (" (average of " .. math.floor(paid.n) .. ")") or ""), "tipNote")
    end
    local net = View.SaleNet(e, qty)
    if paid then
        local made = net - math.floor(paid.each * qty + 0.5)
        if made >= 0 then
            Kit.TipLine("You make: " .. A.ccRole("green") .. A.MoneyPlain(made) .. "|r after the 5% cut and what you paid", "tipNote")
        else
            Kit.TipLine("You lose: " .. A.ccRole("danger") .. A.MoneyPlain(-made) .. "|r after the 5% cut and what you paid", "tipNote")
        end
    else
        Kit.TipLine("You make: " .. A.MoneyPlain(net) .. " after the 5% cut", "tipNote")
    end
    GameTooltip:Show()
end

--- The POST hover open on a line: drawn again from the line as it is now
--- (gone when the line can't post any more).
function View:RefreshPostTip()
    local row = self.postTipRow
    if not row then return end
    local e = row.item
    if not (e and e.state == "ready" and row.postBtn and row.postBtn:IsShown()) then
        self.postTipRow = nil
        GameTooltip:Hide()
        return
    end
    GameTooltip:SetOwner(row.postBtn, "ANCHOR_RIGHT")
    if GameTooltip.ClearLines then GameTooltip:ClearLines() end
    View.FillPostTip(e)
end

------------------------------------------------ Already listed
-- Equinox 11-22: an item you already have up (My auctions' list of this
-- character's auctions, and your alts' saved ones with the alt features
-- on) says so on its line, in the "check before you post" blue, and in the
-- POST hover. Only what's already known - nothing is searched.

--- The flag blue (View.FlagColor's), as a colour code.
function View.BlueCode()
    local c = (A.BLIZZ and FLAG_BLUE_BLIZZ) or M.color.blue or M.color.text
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

--- What's already up of a line's item: { me = { n, low }, alts = { n,
--- low, names } } (either nil), or nil when nothing is (or the line is
--- posted). n counts items; low is the lowest price each.
function View.AlreadyListed(e)
    if type(e) ~= "table" or not e.itemID or e.state == "posted" then return nil end
    local me, alts = { n = 0 }, { n = 0, names = {} }
    local O = A.Owned
    -- Only the same random suffix (Equinox 11-23: "of the Monkey" said you
    -- had one up - it was "of Strength"). "?" (not known yet) claims none.
    local want = e.suffix
    if want == nil then want = (type(e.key) == "table" and e.key.itemSuffix) or 0 end
    local function sameSfx(have)
        if want == "?" then return false end
        return (tonumber(want) or 0) == (tonumber(have) or 0)
    end
    for _, a in ipairs((O and type(O.list) == "table") and O.list or {}) do
        if not a.sold and type(a.key) == "table" and a.key.itemID == e.itemID and sameSfx(a.key.itemSuffix) then
            me.n = me.n + (tonumber(a.quantity) or 1)
            local u = tonumber(a.unit)
            if u and (not me.low or u < me.low) then me.low = u end
        end
    end
    local L = A.AltAH
    if L and L.On and L.ForItem and L.On() then
        local ok, rows = pcall(L.ForItem, e.itemID, { live = true, suffix = want })
        local seen = {}
        for _, r in ipairs(ok and type(rows) == "table" and rows or {}) do
            if not r.isMe and not r.ended then
                alts.n = alts.n + (tonumber(r.q) or 0)
                local u = tonumber(r.u)
                if u and (not alts.low or u < alts.low) then alts.low = u end
                if r.key and not seen[r.key] then
                    seen[r.key] = true
                    alts.names[#alts.names + 1] = altName(r.key, true)
                end
            end
        end
    end
    if me.n == 0 and alts.n == 0 then return nil end
    return { me = me.n > 0 and me or nil, alts = alts.n > 0 and alts or nil }
end

--- The line's note: "You already have 3 listed (lowest 35s 70c)" (and
--- your alts'), in blue - nil when nothing is up.
function View.ListedNote(e)
    local l = View.AlreadyListed(e)
    if not l then return nil end
    local function low(x) return x.low and (" (lowest " .. A.MoneyPlain(x.low) .. ")") or "" end
    local text
    if l.me then
        text = "You already have " .. l.me.n .. " listed" .. low(l.me)
        if l.alts then text = text .. ", your alts " .. l.alts.n .. low(l.alts) end
    else
        text = "Your alts already have " .. l.alts.n .. " listed" .. low(l.alts)
    end
    return View.BlueCode() .. text .. "|r"
end

--- A WON'T POST rule a line on the list breaks (Equinox 11-22: a price
--- change no longer moves it there): "Below your minimum: Vendor price x
--- 1.1 (22s)", in amber - nil when it breaks none. It still posts.
function View.BreakNote(e)
    if type(e) ~= "table" or e.state ~= "ready" or not e.breaks then return nil end
    return A.ccRole("amber") .. tostring(e.breaks) .. (e.keptByYou and " - kept by you" or "") .. "|r"
end

--- A line to look at before you post it (the blue ones): a price you set,
--- one your maximum caps, an item you already have up, or one breaking a
--- WON'T POST rule.
function View.CheckBeforePost(e)
    if type(e) ~= "table" or e.state ~= "ready" then return false end
    return (View.PriceFlag(e) ~= nil or View.AlreadyListed(e) ~= nil or e.breaks ~= nil) and true or false
end

--- How many lines still to post are blue (the status line's "to check").
function View.CheckCount()
    local n = 0
    for _, e in ipairs(A.Post and A.Post.entries or {}) do
        if View.CheckBeforePost(e) then n = n + 1 end
    end
    return n
end

local function build(parent)
    local v = setmetatable({ parent = parent }, { __index = View })
    -- The lists' sizes at the list text size (Kit.Sz; Normal = as always).
    local sz = Kit.Sz
    -- (Never narrower than it was: the WON'T / CAN'T POST tabs above it keep their size.)
    local sideW = math.max(SIDE_W, sz(SIDE_W))
    local RULE_W, BAIT_W, BUY_W, CUT_W = sz(190), 52, 40, 66
    -- The least PRICE SET BY keeps in its column; less, and it moves under
    -- the item's name (View.RulePlace).
    local RULE_MIN = sz(100)
    local ICON = sz(22)

    local scan = W:Button(parent, "SCAN BAGS", "primary", 120, 32)
    scan:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    scan:SetScript("OnClick", function()
        -- A full scan running (Equinox 11-19): SCAN BAGS waits for it and
        -- starts by itself when it's done (Post:FreshScan says so).
        if A.Post.FullScanBusy and A.Post.FullScanBusy() then A.Post:FreshScan() return end
        if A.Post:Phase() == "scanning" or A.Post.clearing then return end
        A.Post:FreshScan()
    end)
    W.AttachTooltip(scan, function()
        return (A.Post.FullScanBusy and A.Post.FullScanBusy()) and "Waiting for the full scan" or "Scan bags"
    end, function()
        if A.Post.FullScanBusy and A.Post.FullScanBusy() then
            return (A.Post:WaitingForFullScan()
                    and "SCAN BAGS starts by itself as soon as the full scan is done (chat says so)."
                    or "Click and SCAN BAGS starts by itself as soon as it's done.")
                .. " While a full auction house scan (SCAN AH) runs, the auction house can't price your bags - nearly everything would land in CAN'T POST."
        end
        return "Starts over: reads your bags, checks the current price of each item and works out what to post. Clears prices and quantities you typed. Items on your ignore list go to WON'T POST, items the auction house won't take to CAN'T POST. SKIPped lines come back. POST NEXT and SKIP wake up once every price is in."
    end)
    v.scan = scan

    -- REFRESH PRICES (a CurseForge comment 11-20): fresh auction house
    -- prices for every line still to post, keeping the list and what you
    -- set on it (Post:RefreshPrices). Waits for a full scan as SCAN BAGS does.
    local refresh = W:Button(parent, "REFRESH PRICES", "primary", 124, 32)
    refresh:SetPoint("LEFT", scan, "RIGHT", 6, 0)
    refresh:SetScript("OnClick", function()
        local P = A.Post
        if not P.scanned or P.clearing then return end
        if P.FullScanBusy and P.FullScanBusy() then P:RefreshPrices() return end
        if P:Phase() == "scanning" then return end
        P:RefreshPrices()
    end)
    W.AttachTooltip(refresh, "Refresh prices", function()
        local text = "Get fresh auction house prices for every line, keeping your quantities and choices. SCAN BAGS starts over."
        if A.Post.FullScanBusy and A.Post.FullScanBusy() then
            text = text .. " A full auction house scan (SCAN AH) is running: a click has it start by itself as soon as the scan is done."
        end
        return text
    end)
    v.refresh = refresh

    local duration = W:Segmented(parent, A.DURATIONS,
        function(key) A.Set("post.duration", key) end)
    duration:SetPoint("LEFT", refresh, "RIGHT", 12, 0)
    v.duration = duration

    local post = W:Button(parent, "POST NEXT", "primary", 130, 32)
    post:SetPoint("LEFT", duration, "RIGHT", 16, 0)

    local skip = W:Button(parent, "SKIP", "primary", 70, 32)
    skip:SetPoint("LEFT", post, "RIGHT", 6, 0)
    skip:SetScript("OnClick", function() A.Post:Skip() end)
    W.AttachTooltip(skip, "Skip", "Moves this line to WON'T POST and highlights the next one. Click it there to put it back; SCAN BAGS brings every skipped line back.")
    v.skip = skip

    -- HOLD (Equinox 11-24): SKIP that lasts - the highlighted line's item
    -- waits in WON'T POST for the hold length (Auction » Posting: HOLD
    -- for), and the sniper leaves it alone meanwhile.
    local hold = W:Button(parent, "HOLD", "primary", 70, 32)
    hold:SetPoint("LEFT", skip, "RIGHT", 6, 0)
    hold:SetScript("OnClick", function()
        local e = A.Post:Hold()
        if e then
            A.Say(string.format("%s held for %s: out of Posting and the sniper. Click it in WON'T POST to post it again or change the hold.",
                e.name or "That item", A.Hold.Text(A.Hold.Default())))
        end
    end)
    W.AttachTooltip(hold, "Hold", function()
        return "Not now: this line's item goes to WON'T POST for " .. A.Hold.Text(A.Hold.Default())
            .. " (Auction settings \194\187 Posting: HOLD for) - through SCAN BAGS and logins - and the sniper doesn't buy it meanwhile. Then it's back by itself.\n\nClick it in WON'T POST to post it again or pick another length. SKIP is until the next SCAN BAGS; right-click a line for never (your ignore list)."
    end)
    v.hold = hold
    post:SetScript("OnClick", function() A.Post:Next() end)
    v.post = post

    local skippedToggle = W:Button(parent, "SKIPPED", "ghost", 130, 32)
    skippedToggle:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    skippedToggle:SetScript("OnClick", function()
        local db = A.CharDB()
        db.hideSkipped = not db.hideSkipped
        v:Layout()
    end)
    W.AttachTooltip(skippedToggle, "Skipped items",
        "Show or hide the list of items that won't be posted, and why.")
    v.skippedToggle = skippedToggle

    -- CLEAR (Parzival 11-15): an empty list - nothing posted or searched.
    local clear = W:Button(parent, "CLEAR", "ghost", 66, 32)
    clear:SetPoint("RIGHT", skippedToggle, "LEFT", -6, 0)
    clear:SetScript("OnClick", function() A.Post:Clear() end)
    W.AttachTooltip(clear, "Clear",
        "Empties the Posting list. Nothing is posted. SCAN BAGS starts a new list - or drop items on the page (or right-click them in your bags) to post just those.")
    v.clear = clear

    -- The counts: on the TO POST line's right (2.8.11 - REFRESH PRICES took
    -- its room among the buttons; View:Layout places it).
    local status = M:Label(parent, "", "body", 12, M.color.textDim)
    status:SetJustifyH("RIGHT")
    status:SetWordWrap(false)
    v.status = status

    -- Side panel: skipped items with their reason.
    local side = Kit.List(parent, {
        rowHeight = sz(40),
        build = function(row)
            row.icon = Kit.Icon(row, sz(20))
            row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -3)
            row.icon:EnableMouse(false)
            row.name = Kit.Label(row, "", "body", 12, M.color.text)
            row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
            row.name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row.why = Kit.Label(row, "", "body", 10, M.color.textDim)
            row.why:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
            row.why:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.why:SetJustifyH("LEFT")
            row.why:SetWordWrap(false)
            -- ON YOUR ALTS: ask that character to mail it to you (MAIL-07).
            row.ask = W:Button(row, "MAIL ME", "ghost", 64, 18)
            row.ask:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.ask:Hide()
            row.ask:SetScript("OnClick", function()
                local e = row.item
                if not (e and e.kind == "altitem") then return end
                if A.Post.AskAlt(e.key, e.itemID, e.n) then
                    v.altCache = nil
                    v:Refresh()
                end
            end)
            row.ask:SetScript("OnEnter", function(b)
                local e = row.item
                if not e then return end
                GameTooltip:SetOwner(b, "ANCHOR_LEFT")
                Kit.TipLine("Mail me", "tipTitle")
                Kit.TipLine("Asks " .. altName(e.key, true) .. " to mail you " .. e.n .. " " .. (e.name or "of it")
                    .. ". Nothing is sent now: its mailbox lists what you asked for next time you log in there, and one click fills the letter.",
                    "tipBody", true)
                GameTooltip:Show()
            end)
            row.ask:SetScript("OnLeave", function() GameTooltip:Hide() end)
            row:SetScript("OnEnter", function(r)
                if not r.item then return end
                GameTooltip:SetOwner(r, "ANCHOR_LEFT")
                local e = r.item
                if e.kind then
                    -- ON YOUR ALTS: read only, from each character's last look.
                    if e.kind == "altitem" and e.link then GameTooltip:SetHyperlink(e.link)
                    elseif e.kind == "altitem" and e.itemID then GameTooltip:SetHyperlink("item:" .. e.itemID)
                    else Kit.TipLine(e.title or "", "tipTitle") end
                    GameTooltip:AddLine(" ")
                    Kit.TipLine(e.note or "", "tipNote", true)
                    Kit.TipLine("Read only: log in on " .. altName(e.key, true) .. " to post it there, or MAIL ME.", "tipHint", true)
                    GameTooltip:Show()
                    return
                end
                if r.item.link then GameTooltip:SetHyperlink(r.item.link) end
                GameTooltip:AddLine(" ")
                -- The reason in ForeverForge's soft red (toned in Blizzard's look).
                Kit.TipLine(r.item.reason or "", { 0.88, 0.42, 0.48 }, true)
                if r.item.heldForAlt then
                    Kit.TipLine("Click to post it anyway - it goes back in the list at this price.", "tipHint", true)
                elseif v:SideTab() == "cant" then
                    -- Nothing to click: just the reason.
                elseif A.Post:Phase() == "scanning" then
                    Kit.TipLine("Still checking prices - one moment.", "tipNote", true)
                elseif r.item.held then
                    Kit.TipLine("Held for " .. A.Hold.Text(A.Hold:Left(r.item.itemID)) .. " more - Posting and the sniper leave it alone.", "tipNote", true)
                    Kit.TipLine("Click to post it again now, or to hold it longer.", "tipHint", true)
                elseif r.item.userSkipped then
                    Kit.TipLine("Click to put it back in the list.", "tipHint", true)
                elseif r.item.ignored then
                    Kit.TipLine("Click to take it off your posting ignore list.", "tipHint", true)
                elseif r.item.loc then
                    Kit.TipLine("Click to post it anyway - it moves to the list with a price you can change.",
                        "tipHint", true)
                end
                GameTooltip:Show()
            end)
            -- Skipped by your price rules (not by the auction house): click
            -- to post it anyway at a price you set.
            row:SetScript("OnReceiveDrag", function() View.TakeCursor() end)
            row:SetScript("OnClick", function(r)
                if clickDrop() then return end
                local e = r.item
                -- Ctrl-click: try it on; Shift-click: link it in chat (core).
                local link = e and e.kind ~= "althead" and e.kind ~= "altmore" and e.link
                if link and A.ModifiedItemClick and A.ModifiedItemClick(link) then return end
                if not e or e.kind or v:SideTab() ~= "wont" then return end
                -- Not while prices are still coming in.
                if A.Post:Phase() == "scanning" then return end
                -- Held back for an alt: post it anyway, at its price.
                if e.heldForAlt then
                    A.Post:PostAnyway(e)
                    return
                end
                -- HELD: a menu - post it again now, or hold it 2, 8 or 24 hours.
                if e.held then
                    local items = { { text = "Post it again now", fn = function()
                        A.Post:SetHold(e, nil)
                        A.Say((e.name or "That item") .. " is back in the Posting list.")
                    end } }
                    for _, h in ipairs(A.Hold.CHOICES) do
                        items[#items + 1] = { text = "Hold " .. h .. " hours from now", fn = function()
                            A.Post:SetHold(e, h * 3600)
                            A.Say((e.name or "That item") .. " held for " .. h .. " hours.")
                        end }
                    end
                    W:Menu(r, items, { title = e.name, subtitle = "Held for " .. A.Hold.Text(A.Hold:Left(e.itemID)) .. " more", width = 200 })
                    return
                end
                if e.userSkipped then
                    A.Post:Unskip(e)
                    return
                end
                if e.ignored then
                    A.Ignore:Remove(e.itemID)
                    A.Say((e.name or "That item") .. " taken off your posting ignore list.")
                    -- Only this item's price is checked: the other lines
                    -- keep theirs (Equinox 11-18 - every line was searched
                    -- again), and their places - it goes at the end (11-22).
                    A.Post:BringBack(e)
                    return
                end
                if not e.loc then return end
                -- Kept by you: its rules don't send it back (Equinox 11-22).
                A.Post:KeepByYou(e)
                A.Post:SetManualPrice(e, e.suggested or e.vendor or 1)
                -- At the end of the list; POST NEXT keeps its place
                -- (Equinox 11-22: it used to jump to this one).
                A.Post:ToEnd(e)
                A:Fire("POST_CHANGED")
                A.Say((e.name or "Item") .. " moved to the post list at " .. A.MoneyPlain(e.price or 0) .. " - change the price there if you like.")
            end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end,
        update = function(row, e)
            row.ask:Hide()
            row.name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.why:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            if e.kind == "althead" or e.kind == "altmore" then
                -- A character's heading: "Brandy Mae · 12 items · 4g 20s".
                row.icon:Hide()
                row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -4)
                row.name:SetText(e.title or "")
                row.name:SetTextColor(unpackColor(M.color.text))
                row.why:SetText(e.sub or "")
                return
            end
            row.icon:Show()
            row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
            row.icon:SetItem(e.icon, e.quality)
            if e.kind == "altitem" then
                row.name:SetText((e.name or "?") .. (e.n > 1 and ("  " .. A.ccRole("textDim") .. "x" .. e.n .. "|r") or ""))
                row.why:SetText(e.sub or "")
                if e.canAsk then
                    row.ask:Show()
                    row.ask:SetText(e.asked and "ASKED" or "MAIL ME")
                    row.ask:SetEnabledState(not e.asked)
                    row.name:SetPoint("RIGHT", row.ask, "LEFT", -4, 0)
                    row.why:SetPoint("RIGHT", row.ask, "LEFT", -4, 0)
                end
            else
                row.name:SetText((e.name or "?") .. (e.count and e.count > 1 and ("  " .. A.ccRole("textDim") .. "x" .. e.count .. "|r") or ""))
                -- A held line says how long it has left (Equinox 11-24).
                if e.held and A.Hold then
                    row.why:SetText("Held - " .. A.Hold.Text(A.Hold:Left(e.itemID)) .. " left. Click to post it again or change it")
                else
                    row.why:SetText(e.reason or "")
                end
            end
            row.name:SetTextColor(unpackColor(M.quality[e.quality or 1] or M.color.text))
        end,
    })
    side:SetWidth(sideW)
    v.side = side

    -- WON'T POST / CAN'T POST tabs over the side panel - and, with core's
    -- alt layer on, ON ALTS (plan AH-17): two rows of tabs, the one that
    -- fits shown (View:Refresh).
    local sideTitle = F.NewFrame("Frame", nil, parent)
    sideTitle:SetSize(sideW, 22)
    v.sideTitle = sideTitle
    v.sideTabs = {}
    v.tabRows = {}
    local TABS = {
        { key = "wont", text = "WON'T POST", short = "WON'T", tip = "Held back by your posting conditions, a SKIP or HOLD, your ignore list, or because one of your alts wants it. Click one to bring it back into the list (a held one: post it again or change the hold). Auction settings \194\187 Posting can group them by kind." },
        { key = "cant", text = "CAN'T POST", short = "CAN'T", tip = "The auction house won't take these: soulbound items, quest items, your hearthstone - and profession tools while they're protected." },
        { key = "alts", text = "ON ALTS", short = "ON ALTS", tip = "What your other characters could sell, from each one's last look at its bags and bank: tradeable items only, with what they're worth. Read only - MAIL ME asks that character to mail it to you." },
    }
    local function pickSide(key)
        A.CharDB().sideTab = key
        v:Refresh()
    end
    local function tabRow(which, count)
        local holder = F.NewFrame("Frame", nil, sideTitle)
        holder:SetAllPoints(sideTitle)
        local w = sideW / count - (count == 2 and 2 or 3)
        local entry = { holder = holder, buttons = {}, count = count }
        if W.Tabs then
            -- The core's tab bar: the tabs filling the panel's width, 4 apart.
            local items = {}
            for i = 1, count do items[i] = { TABS[i].key, count == 2 and TABS[i].text or TABS[i].short, w } end
            local row = W:Tabs(holder, items, pickSide, { height = 22, gap = 4 })
            row:SetPoint("LEFT", holder, "LEFT", 0, 0)
            entry.row = row
            for i = 1, count do
                local t = TABS[i]
                local b = row.buttons[t.key]
                W.AttachTooltip(b, t.text, t.tip)
                -- The tooltip's scripts replace the tab's own leave: keep it lit.
                b.fgOnLeave = function(self) self:SetActive(self.active) end
                b.key, b.baseText = t.key, count == 2 and t.text or t.short
                entry.buttons[#entry.buttons + 1] = b
            end
        else
            for i = 1, count do
                local t = TABS[i]
                local b = W:Button(holder, count == 2 and t.text or t.short, "ghost", w, 22)
                b:SetPoint("LEFT", holder, "LEFT", (i - 1) * (w + 4), 0)
                b:SetScript("OnClick", function() pickSide(t.key) end)
                W.AttachTooltip(b, t.text, t.tip)
                b.key, b.baseText = t.key, count == 2 and t.text or t.short
                entry.buttons[#entry.buttons + 1] = b
            end
        end
        v.tabRows[which] = entry
        return entry
    end
    tabRow("two", 2)
    -- Only with a core that has alts at all (2.0); shown while it's on.
    if F.Alts then tabRow("three", 3) end
    v:UseTabRow("two")

    -- POST THEM TOO: every line held back for an alt goes back in the
    -- list (plan AH-19). Under the side panel, only while there are some.
    local postToo = W:Button(parent, "POST THEM TOO", "ghost", sideW, 18)
    postToo:Hide()
    postToo:SetScript("OnClick", function()
        if A.Post:Phase() == "scanning" then return end
        A.Post:PostHeld()
    end)
    W.AttachTooltip(postToo, "Post them too",
        "Puts every item held back for your alts back in the list at its price. Each still posts with its own click. Hold-back: Auction \194\187 Your alts.")
    v.postToo = postToo

    -- TO POST (a CurseForge comment 11-19, as TSM shows it): what the
    -- lines ready to post bring if they all sell, and their deposits - over
    -- the list, as My auctions' TOTAL SOLD.
    local total = F.NewFrame("Frame", nil, parent)
    total:SetHeight(16)
    total.caption = Kit.Caption(total, "TO POST", 9)
    total.caption:SetPoint("LEFT", total, "LEFT", 0, 0)
    total.text = M:Label(total, "", "body", 12, M.color.text)
    total.text:SetPoint("LEFT", total.caption, "RIGHT", 8, 0)
    -- The counts at the line's right end; TO POST stops short of them.
    status:SetPoint("RIGHT", total, "RIGHT", 0, 0)
    total.text:SetPoint("RIGHT", status, "LEFT", -14, 0)
    total.text:SetJustifyH("LEFT")
    total.text:SetWordWrap(false)
    W.AttachTooltip(total, "To post", function()
        return "The lines ready to post, added up: each line's price times its quantity, after the auction house's 5% cut - "
            .. "what they bring if they all sell at those prices. Deposits: what posting them all costs now (you get a deposit back when that auction sells). "
            .. "WON'T POST and CAN'T POST lines aren't counted, and a line still checking its price is counted once it has one. "
            .. "It follows the prices and quantities you type."
    end)
    total:Hide()
    v.total = total
    View.current = v

    -- Column headings over the list.
    local head = F.NewFrame("Frame", nil, parent)
    head:SetHeight(18)
    v.head = head
    local function heading(text, width, rightOf, pad, justify)
        local l = Kit.ListCaption(head, text, 9)
        l:SetWidth(width)
        l:SetJustifyH(justify or "LEFT")
        l:SetPoint("RIGHT", rightOf, rightOf == head and "RIGHT" or "LEFT", pad, 0)
        return l
    end
    local hRule = heading("PRICE SET BY", RULE_W, head, -17)
    local hPrice = heading("PRICE EACH", sz(170), hRule, -10)
    local hQty = heading("QTY", sz(48), hPrice, -10, "CENTER")
    local hName = Kit.ListCaption(head, "ITEM", 9)
    hName:SetPoint("LEFT", head, "LEFT", 4 + ICON + 10, 0)

    local list = Kit.List(parent, {
        rowHeight = sz(32),
        build = function(row)
            row.icon = Kit.Icon(row, ICON)
            row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.icon:EnableMouse(false)
            row.rule = Kit.Label(row, "", "body", 11, M.color.textDim)
            row.rule:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            row.rule:SetWidth(RULE_W)
            row.rule:SetJustifyH("LEFT")
            row.rule:SetWordWrap(false)

            -- Bait: a few items far under the next price. The row turns
            -- amber and BAIT? prices it past them (click again to undo).
            row.baitTint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
            row.baitTint:SetAllPoints(row)
            row.baitTint:SetColorTexture(0.91, 0.71, 0.29, 0.10)
            row.baitTint:Hide()
            row.bait = W:Button(row, "BAIT?", "ghost", 52, 20)
            row.bait:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            row.bait:Hide()
            row.bait:SetScript("OnClick", function()
                if row.item then A.Post:TogglePastBait(row.item) end
            end)
            row.bait:SetScript("OnEnter", function(b)
                local e = row.item
                if not e then return end
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                local pts = e.points or {}
                if e.pastBait then
                    Kit.TipLine("Priced past the bait", "tipTitle")
                    Kit.TipLine("This line is priced from the next real price, with MATCH / UNDERCUT as usual. Click to price it from the cheapest again.", "tipBody", true)
                else
                    Kit.TipLine("Looks like bait", "tipTitle")
                    Kit.TipLine(string.format("Only %d listed at %s, well under the next price (%s). Click to price past it, with MATCH / UNDERCUT as usual.",
                        pts[1] and pts[1].qty or 0, A.MoneyPlain(pts[1] and pts[1].price or 0),
                        A.MoneyPlain(pts[2] and pts[2].price or 0)), "tipBody", true)
                end
                addPoints(e)
                GameTooltip:AddLine(" ")
                Kit.TipLine("What counts as bait: Auction \194\187 Posting.", "tipHint", true)
                GameTooltip:Show()
            end)
            row.bait:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- BUY: buy the bait, then the price is checked again (Krowe).
            row.buyBait = W:Button(row, "BUY", "ghost", BUY_W, 20)
            row.buyBait:SetPoint("RIGHT", row.bait, "LEFT", -4, 0)
            row.buyBait:Hide()
            row.buyBait:SetScript("OnClick", function()
                if row.item then A.Post:BuyBait(row.item) end
            end)
            row.buyBait:SetScript("OnEnter", function(b)
                local e = row.item
                local p = e and e.points and e.points[1]
                if not p then return end
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                Kit.TipLine("Buy the bait", "tipTitle")
                if e.commodity then
                    Kit.TipLine(string.format("Buys the %d at %s each (%s). Then the price is checked again and this line is priced from what's left.",
                        p.qty, A.MoneyPlain(p.price), A.MoneyPlain(p.qty * p.price)), "tipBody", true)
                else
                    Kit.TipLine(string.format("Buys the cheapest listing (%s). Then the price is checked again and this line is priced from what's left - click again if more bait is still there.",
                        A.MoneyPlain(p.buyout or p.price)), "tipBody", true)
                end
                addPoints(e)
                GameTooltip:Show()
            end)
            row.buyBait:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- MATCH / UNDERCUT (Equinox 11-18): at the start of PRICE SET
            -- BY, beside the price. One click: the cheapest other seller's
            -- price exactly (every line starts there), or under it on a line
            -- of its own by what "UNDERCUT takes off" says. (2.8.10, Equinox
            -- 11-19: the button names the click's action - UNDERCUT on a
            -- matching line, MATCH on an undercut one.)
            row.cut = W:Button(row, "UNDERCUT", "ghost", CUT_W, 20)
            row.cut:SetPoint("LEFT", row, "RIGHT", -6 - RULE_W, 0)
            row.cut:Hide()
            row.cut:SetScript("OnClick", function()
                if row.item then A.Post:CutClick(row.item) end
            end)
            row.cut:HookScript("OnEnter", function(b)
                local e = row.item
                if not e then return end
                local act = A.Post:CutAction(e)
                -- "Your price" (2.8.11, Equinox 11-20): back to automatic.
                if act == "auto" or act == "undo" then
                    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                    local cheap = cheapestNote(e)
                    if act == "auto" then
                        local label = View.CutLabel(e)
                        Kit.TipLine(label == "MATCH" and "Back to matching the cheapest" or "Back to automatic pricing", "tipTitle")
                        Kit.TipLine(View.GapText(e) or ((View.FlagText(e) or "Your price") .. "."), "tipBody", true)
                        Kit.TipLine("Click " .. label .. " to clear it" .. (label == "MATCH" and " and match" or "")
                            .. ": the line goes back to automatic pricing"
                            .. (e.autoFromLowest and " - matching the cheapest other seller" or "")
                            .. ", with your minimum, maximum and the vendor price as usual.", "tipBody", true)
                        GameTooltip:AddLine(" ")
                        Kit.TipLine("UNDO, right after, puts it back - or type a price again.", "tipHint", true)
                    else
                        local u = A.Post.manual[e.group] and A.Post.manual[e.group].undo
                        Kit.TipLine("Undo", "tipTitle")
                        Kit.TipLine("Puts your price " .. A.MoneyPlain(u and u.price or 0) .. " back on this line"
                            .. (cheap and (" (now automatic: " .. A.MoneyPlain(e.price or 0) .. ", " .. cheap .. ")") or "") .. ".", "tipBody", true)
                    end
                    GameTooltip:Show()
                    return
                end
                if not e.cutFrom then return end
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                local off = A.Post.CutText(e.cutFrom)
                local their = A.MoneyPlain(e.cutFrom)
                if act == "overmax" then
                    -- (Equinox 11-19: capped by your maximum - match the
                    -- higher price for the bigger payoff.)
                    Kit.TipLine("MATCH " .. their, "tipTitle")
                    -- Why, before the click (Equinox 11-20).
                    local gapText = View.GapText(e)
                    if gapText then
                        Kit.TipLine(gapText, "tipBody", true)
                    else
                        Kit.TipLine(string.format("Your maximum caps this line at %s, under the cheapest other seller's %s.", A.MoneyPlain(e.price), their), "tipBody", true)
                    end
                    Kit.TipLine(string.format("Click MATCH to post at %s instead - over your maximum, for this line only. Your minimum and the vendor price still apply. Click CAP to go back.", their), "tipBody", true)
                elseif act == "cap" then
                    Kit.TipLine("Matching over your maximum", "tipTitle")
                    Kit.TipLine(string.format("Posts at %s, the cheapest other seller's price - over your maximum, which would cap it at %s. Only this line; your minimum and the vendor price still apply.", their, A.MoneyPlain(e.overMax)), "tipBody", true)
                    Kit.TipLine(string.format("Click CAP to go back to %s.", A.MoneyPlain(e.overMax)), "tipBody", true)
                elseif e.cutMode == "match" then
                    Kit.TipLine("Matching the cheapest", "tipTitle")
                    Kit.TipLine(string.format("Posts at %s, the same price as the cheapest other seller - yours joins theirs on one line. This auction house doesn't sell the cheapest first, so matching is usually enough.", their), "tipBody", true)
                    Kit.TipLine(string.format("Click UNDERCUT to take %s off, so yours is the cheapest on a line of its own.", off), "tipBody", true)
                else
                    Kit.TipLine("Undercutting the cheapest", "tipTitle")
                    Kit.TipLine(string.format("Takes %s off the cheapest other seller (%s), so yours is the cheapest on a line of its own. Click MATCH to post at their price instead.",
                        off, their), "tipBody", true)
                end
                GameTooltip:AddLine(" ")
                Kit.TipLine("Kept for this line until SCAN BAGS. Every line starts matching the cheapest (the button then reads UNDERCUT). Your minimum still applies, and a price you type wins. How much UNDERCUT takes off (an amount or a percent): Auction \194\187 Posting.", "tipHint", true)
                GameTooltip:Show()
            end)
            row.cut:HookScript("OnLeave", function() GameTooltip:Hide() end)

            -- Price you can type over. Changing it marks the line "Your price".
            row.money = Kit.Money(row, { compact = true, listText = true, onChange = function()
                if not row.item then return end
                A.Post:SetManualPrice(row.item, row.money:GetValue())
                v:RefreshSoft()
            end })
            -- (The PRICE SET BY column's left edge: the rule's text starts
            -- after MATCH / UNDERCUT when it shows.)
            row.money:SetPoint("RIGHT", row, "RIGHT", -6 - RULE_W - 10, 0)

            -- How many to post from this line.
            row.qty = Kit.Input(row, { width = sz(48), height = sz(24), fontSize = sz(13), numeric = true, maxLetters = 4, justify = "CENTER",
                onChange = function(t)
                    if not row.item then return end
                    A.Post:SetQty(row.item, t)
                    -- TO POST (and the deposits) follow the quantity.
                    paintStatus(v)
                end })
            row.qty:SetPoint("RIGHT", row.money, "LEFT", -10, 0)
            -- Tab goes quantity -> gold -> silver -> copper -> quantity, on this line only.
            row.qty.nextBox = row.money.boxes[1]
            row.money.boxes[3].nextBox = row.qty
            row.qty.box:HookScript("OnEditFocusLost", function()
                if row.item then row.qty:SetText(tostring(row.item.qty or row.item.count)) end
            end)

            -- The mouse wheel over QTY and the price boxes (Parzival 11-15).
            row.qty.box:SetScript("OnMouseWheel", function(_, delta)
                if View.WheelQty(row, delta) then v:RefreshSoft() end
            end)
            for i = 1, 3 do
                row.money.boxes[i].box:SetScript("OnMouseWheel", function(_, delta)
                    if View.WheelMoney(row, i, delta) then v:RefreshSoft() end
                end)
                -- A tinted price says why on hover (2.8.11, Equinox 11-20).
                row.money.boxes[i]:SetScript("OnEnter", function(b)
                    local text = row.item and View.FlagText(row.item)
                    if not text then return end
                    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                    Kit.TipLine(View.GapText(row.item) or (text .. "."), "tipBody", true)
                    if View.PriceFlag(row.item) == "yours" then
                        Kit.TipLine("Its " .. View.CutLabel(row.item) .. " button goes back to automatic pricing.", "tipHint", true)
                    end
                    GameTooltip:Show()
                end)
                row.money.boxes[i]:SetScript("OnLeave", function() GameTooltip:Hide() end)
            end
            rowWheel(row)

            -- POST on the line itself (Parzival 11-15): posts this line now,
            -- without picking it first - the same post as POST NEXT.
            row.postBtn = W:Button(row, "POST", "primary", sz(46), sz(22))
            row.postBtn:SetPoint("RIGHT", row.qty, "LEFT", -6, 0)
            row.postBtn:Hide()
            row.postBtn:SetScript("OnClick", function()
                if row.item then A.Post:PostLine(row.item) end
            end)
            -- Its hover: a short summary of the post (Equinox 11-22), kept
            -- up to date while it's open (View:RefreshPostTip).
            row.postBtn:SetScript("OnEnter", function(b)
                local e = row.item
                if not e then return end
                v.postTipRow = row
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                View.FillPostTip(e)
            end)
            row.postBtn:SetScript("OnLeave", function()
                if v.postTipRow == row then v.postTipRow = nil end
                GameTooltip:Hide()
            end)

            row.name = Kit.Label(row, "", "body", 13, M.color.text)
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
            row.name:SetPoint("RIGHT", row.qty, "LEFT", -8, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            -- PRICE SET BY under the name, when MATCH / UNDERCUT, BUY and
            -- BAIT? leave too little of its column (View.RulePlace).
            row.ruleUnder = Kit.Label(row, "", "body", 10, M.color.textDim)
            row.ruleUnder:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
            row.ruleUnder:SetPoint("TOPRIGHT", row.name, "BOTTOMRIGHT", 0, -1)
            row.ruleUnder:SetJustifyH("LEFT")
            row.ruleUnder:SetWordWrap(false)
            row.ruleUnder:Hide()
            -- How many are in your bags: its own label beside the POST button
            -- (Parzival 11-17: "12 in bags" was cut to "12 in b..." with
            -- the name) - always shown whole; the name gives way instead.
            row.have = Kit.Label(row, "", "body", 12, M.color.textDim)
            row.have:SetJustifyH("RIGHT")
            row.have:SetWordWrap(false)
            -- An item dropped on a line joins the list (Parzival 11-15).
            row:SetScript("OnReceiveDrag", function() View.TakeCursor() end)
            row:SetScript("OnClick", function(r, button)
                if clickDrop() then return end
                if not r.item then return end
                -- Ctrl-click: try it on; Shift-click: link it in chat (core).
                if button ~= "RightButton" and A.ModifiedItemClick and r.item.link and A.ModifiedItemClick(r.item.link) then return end
                if button == "RightButton" then
                    -- (Its bag slots let go of any lock - Parzival 11-17.)
                    if A.Post.ReleaseItem then A.Post.ReleaseItem(r.item.itemID) end
                    -- It keeps not selling (the amber "Tried 4x..."): the
                    -- sniper stops buying it too (Equinox 11-23).
                    local stale = View.HistoryWarn(r.item) and A.Skip and A.Skip.AddID
                    A.Ignore:Add(r.item.itemID)
                    -- Added from your bags, then ignored: ignored wins.
                    if A.Post.added then A.Post.added[r.item.itemID] = nil end
                    if stale then
                        A.Skip:AddID(r.item.itemID)
                        A.Say((r.item.name or "That item") .. " added to your posting ignore list and the sniper's skip list (it isn't selling). Remove it in settings.")
                    else
                        A.Say((r.item.name or "That item") .. " added to your posting ignore list. Remove it in settings.")
                    end
                    -- Only this row moves, to the end of WON'T POST; the
                    -- others stay as they are, no rescan (Equinox 11-18, 11-22).
                    A.Post:MoveToWont(r.item)
                else
                    A.Post:Select(r.item)
                end
            end)
            row:SetScript("OnEnter", function(r)
                if not r.item then return end
                GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                if r.item.link then GameTooltip:SetHyperlink(r.item.link) end
                -- PRICE SET BY in full (a long one is cut short on the line).
                local why = View.RuleText(r.item)
                if why ~= "" then
                    GameTooltip:AddLine(" ")
                    Kit.TipLine("Price set by: " .. why, "tipBody", true)
                end
                -- Not the automatic match: why (2.8.11, Equinox 11-20).
                local flagText = View.FlagText(r.item)
                if flagText then Kit.TipLine(flagText .. ".", "tipNote", true) end
                addPoints(r.item)
                addAlts(r.item)
                if A.Post.Deposit and r.item.state ~= "posted" then
                    local ok, dep = pcall(A.Post.Deposit, A.Post, r.item)
                    if ok and dep and dep > 0 then
                        GameTooltip:AddLine(" ")
                        Kit.TipLine("Deposit " .. A.MoneyPlain(dep) .. " for " .. (r.item.qty or r.item.count or 1)
                            .. " at this duration - you get it back if it sells.", "tipNote", true)
                    end
                end
                -- What you paid (Paid.lua), and what this price brings in
                -- after the 5% cut, against it (Krowe, 10-05).
                local paid = A.Paid and A.Paid:ForLocation(r.item.loc, r.item.itemID)
                if paid then
                    GameTooltip:AddLine(" ")
                    local avgOf = paid.avg and tonumber(paid.n) and paid.n > 1 and (" each (average of " .. math.floor(paid.n) .. ")") or nil
                    local line = "You paid " .. A.MoneyPlain(paid.each) .. (avgOf or (paid.avg and " each" or ""))
                    local on = A.Paid.BoughtOn and A.Paid.BoughtOn(paid)
                    if on then line = line .. " (" .. on .. ")" end
                    local price = r.item.price
                    if price and price > 0 and r.item.state ~= "posted" then
                        local net = math.floor(price * 0.95 + 0.5) - paid.each
                        line = line .. (net >= 0 and (" - this price makes " .. A.ccRole("green") .. A.MoneyPlain(net) .. "|r")
                            or (" - this price loses " .. A.ccRole("danger") .. A.MoneyPlain(-net) .. "|r"))
                            .. " each after the 5% cut"
                    end
                    Kit.TipLine(line .. ".", "tipNote", true)
                end
                if r.item.roundedFrom and r.item.price then
                    GameTooltip:AddLine(" ")
                    Kit.TipLine(string.format("Raised to %s (was %s): the auction house refuses gear, bags and other items that don't stack under 1s - the game's rule for now.",
                        A.MoneyPlain(r.item.price), A.MoneyPlain(r.item.roundedFrom)), "tipNote", true)
                end
                if r.item.addedWhy and r.item.rule and r.item.rule:find(A.Post.ADDED_RULE or "Added", 1, true) == 1 then
                    GameTooltip:AddLine(" ")
                    Kit.TipLine("Added from your bags, so it posts even though WON'T POST would hold it back: "
                        .. tostring(r.item.addedWhy) .. ". This is the price that rule gave - change it if you like.", "tipNote", true)
                end
                GameTooltip:AddLine(" ")
                -- Not selling (Equinox 11-23): right-click stops the sniper buying it too.
                local warn = View.HistoryWarn(r.item)
                Kit.TipLine("Click to pick it for POST NEXT, or press its POST. Right-click to add it to your posting ignore list"
                    .. (warn and " and the sniper's skip list, since it isn't selling" or "")
                    .. ". The mouse wheel over QTY or a price box changes it (Shift: by 10).",
                    "tipHint", true)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end,
        update = function(row, e)
            row.icon:SetItem(e.icon, e.quality)
            local more = (e.altHave and e.altHave > 0) and (A.ccRole("textDim") .. "  \194\183  " .. e.altHave .. " more on alts|r") or ""
            row.name:SetText((e.name or "?") .. more)
            row.have:SetText(e.count > 1 and (e.count .. " in bags") or "")
            local posted = e.state == "posted"
            row.name:SetTextColor(unpackColor(posted and M.color.textFaint or (M.quality[e.quality or 1] or M.color.text)))
            row.qty:SetTextIfIdle(tostring(e.qty or e.count))
            if not row.money:HasFocus() then
                if e.state == "pricing" and not e.manualPrice then row.money:SetValue(nil) else row.money:SetValue(e.price or 0) end
            end
            row.qty:SetEnabledState(not posted)
            -- Your price blue, capped at your maximum amber; automatic as
            -- always (2.8.11, Equinox 11-20).
            local pr, pg, pb = unpackColor(View.PriceColor(e))
            for _, b in ipairs(row.money.boxes) do
                b:SetEnabledState(not posted)
                b.box:SetTextColor(pr, pg, pb)
            end
            rowWheel(row)
            -- POST on ready lines (greyed while POST NEXT is).
            local canPost = e.state == "ready"
            row.postBtn:SetShown(canPost)
            if canPost then row.postBtn:SetEnabledState(v:CanPostNow()) end
            View.LayoutName(row, canPost and row.postBtn or row.qty, canPost and 6 or 8)
            local ruleText
            if e.state == "pricing" and not e.manualPrice then
                ruleText = A.ccRole("textDim") .. "checking the AH...|r"
            elseif posted then
                ruleText = A.ccRole("green") .. "posted|r"
            else
                ruleText = View.RuleText(e)
            end
            row.rule:SetText(ruleText)
            local bait = e.bait and not posted and not (e.state == "pricing" and not e.manualPrice)
            row.baitTint:SetShown(bait and not e.pastBait and true or false)
            row.bait:SetShown(bait and true or false)
            -- BUY only when the bait isn't yours (or your other
            -- character's) and its listing was read.
            local p1 = bait and e.points and e.points[1]
            local canBuy = p1 and not p1.mine and not p1.alt and (e.commodity or p1.auctionID) and true or false
            row.buyBait:SetShown(canBuy)
            -- Its label says what a click buys, sized to fit (2.8.12).
            local buyW = BUY_W
            if canBuy then
                row.buyBait:SetText(View.BaitBuyLabel(e))
                local fs = row.buyBait.label or (row.buyBait.GetFontString and row.buyBait:GetFontString())
                local tw = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
                buyW = math.max(BUY_W, math.floor(tw + 14))
                row.buyBait:SetWidth(buyW)
            end
            -- MATCH / UNDERCUT: a ready line priced from someone else's
            -- cheapest by "Lowest on the AH" (not a price you typed).
            -- The button says what a click DOES (Equinox 11-19): UNDERCUT on a
            -- line that matches, MATCH on one that undercuts; the state is
            -- in PRICE SET BY ("matching" / "1c under") and the tooltip.
            -- A "Your price" line offers MATCH (AUTO) back to automatic
            -- pricing, then UNDO for a moment (2.8.11, Equinox 11-20).
            local cut = View.ShowsCut(e)
            row.cut:SetShown(cut)
            -- A line your maximum capped under the cheapest offers MATCH (over
            -- your max), and one matching over it CAP (Equinox 11-19).
            if cut then row.cut:SetText(View.CutLabel(e)) end
            -- The rule's text fills what's left of the column between them.
            local left = cut and (CUT_W + 6) or 0
            local used = 6
            if bait then
                row.bait:SetText(e.pastBait and "UNDO" or "BAIT?")
                used = BAIT_W + 10 + (canBuy and (buyW + 4) or 0)
            end
            -- Too little left beside the buttons: PRICE SET BY goes under
            -- the item's name instead - never hidden (Equinox 11-19).
            local place, ruleW = View.RulePlace(RULE_W + 6, used + left, RULE_MIN)
            row.rule:SetPoint("RIGHT", row, "RIGHT", -used, 0)
            row.rule:SetWidth(math.max(1, ruleW))
            local under = place == "under" and ruleText ~= ""
            row.rule:SetShown(not under)
            -- Already listed (Equinox 11-22): a blue note under the name.
            local underText = under and ruleText or ""
            -- And a WON'T POST rule it breaks, first (Equinox 11-22).
            -- And when it keeps not selling, in amber (Equinox 11-23).
            local warn = View.HistoryWarn(e)
            warn = warn and (A.ccRole("amber") .. warn .. "|r") or false
            for _, note in ipairs({ warn, View.BreakNote(e) or false, View.ListedNote(e) or false }) do
                if note then underText = underText ~= "" and (underText .. "  \194\183  " .. note) or note end
            end
            row.ruleUnder:SetText(underText)
            row.ruleUnder:SetShown(underText ~= "")
            -- The name moves up to make room for it.
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, underText ~= "" and sz(6) or 0)
            row.sel:SetShown(A.Post:Peek() == e)
        end,
    })
    v.list = list

    local empty = M:Label(list, "SCAN BAGS to see what you can post.", "body", 13, M.color.textFaint)
    empty:SetPoint("CENTER")
    v.empty = empty

    -- Drop an item from your bags anywhere on the page (Parzival 11-15):
    -- it joins the list, past WON'T POST's rules (A.Post:AddFromBag).
    for _, f in ipairs({ parent, list, side }) do
        f:EnableMouse(true)
        f:SetScript("OnReceiveDrag", function() View.TakeCursor() end)
        f:SetScript("OnMouseUp", function() clickDrop() end)
    end
    -- The sniper's GO takes the wheel: the boxes give it up meanwhile.
    A:On("SNIPER_CHANGED", function()
        for _, row in ipairs(list.rows or {}) do
            if row.qty and row.money then rowWheel(row) end
        end
    end)

    local keyHint = M:Label(parent, "", "body", 11, M.color.textDim)
    keyHint:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 0)
    v.keyHint = keyHint

    A:On("POST_CHANGED", function() v:Refresh() end)
    -- My auctions read again: the "already listed" notes follow (11-22).
    A:On("OWNED_CHANGED", function() if parent:IsVisible() then v:Refresh() end end)
    -- ON ALTS reads every alt's bags and bank: built once and kept (Refresh
    -- runs on every price that comes in), made again when an alt's data,
    -- an Include box changes, one of its items loads, after MAIL ME, or a
    -- tab away.
    local function altsChanged()
        v.altCache = nil
        if v.altRefreshQueued or not (parent:IsVisible() and v:SideTab() == "alts") then return end
        v.altRefreshQueued = true
        C_Timer.After(0.5, function()
            v.altRefreshQueued = false
            v:Refresh()
        end)
    end
    if F.Registry and F.Registry.On then
        F.Registry:On("FG_ALTS_CHANGED", function(key, section)
            if section == "intents" or (key ~= nil and key == F.PlayerKey()) then return end
            altsChanged()
        end)
        F.Registry:On("FG_ALT_SETTINGS_CHANGED", altsChanged)
    end
    local info = CreateFrame("Frame")
    F.RegisterEvents(info, "GET_ITEM_INFO_RECEIVED")
    info:SetScript("OnEvent", function(_, _, itemID, success)
        -- Only an alt item the tab was waiting on (not every item load).
        local P = A.Post
        if P and P.AltItemLoaded and P.AltItemLoaded(itemID, success) then altsChanged() end
    end)
    A:On("SETTINGS", function(path)
        if path == "post.duration" or path == nil then
            v.duration:SetValue(A.Get("post.duration", 2), true)
            -- Deposits follow the duration.
            if A.Post.scanned then paintStatus(v) end
        end
    end)

    v:Layout()
    return v
end

function View:Layout()
    local hide = A.CharDB().hideSkipped
    local p = self.parent
    self.side:ClearAllPoints()
    self.list:ClearAllPoints()
    -- (2.8.10: 16 lower, for TO POST between the buttons and the headings.)
    self.list:SetPoint("TOPLEFT", p, "TOPLEFT", 0, View.LIST_TOP)
    self.head:ClearAllPoints()
    self.head:SetPoint("BOTTOMLEFT", self.list, "TOPLEFT", 0, 2)
    self.head:SetPoint("BOTTOMRIGHT", self.list, "TOPRIGHT", 0, 2)
    if self.total then
        self.total:ClearAllPoints()
        self.total:SetPoint("TOPLEFT", p, "TOPLEFT", 2, -40)
        self.total:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
    end
    if hide then
        self.side:Hide()
        self.sideTitle:Hide()
        self.list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 20)
    else
        self.side:Show()
        self.sideTitle:Show()
        self.side:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, View.LIST_TOP)
        self.side:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 20)
        self.postToo:ClearAllPoints()
        self.postToo:SetPoint("TOPRIGHT", self.side, "BOTTOMRIGHT", 0, -1)
        self.sideTitle:ClearAllPoints()
        self.sideTitle:SetPoint("BOTTOMLEFT", self.side, "TOPLEFT", 2, 4)
        self.list:SetPoint("BOTTOMRIGHT", self.side, "BOTTOMLEFT", -8, 0)
    end
    self:Refresh()
end

--- Is the ON ALTS tab there? (Core's alt layer and Auction » Your alts.)
function View:AltTabOn()
    return self.tabRows and self.tabRows.three ~= nil and A.AltOn("postTab") or false
end

--- Show the tab row with two or three tabs.
function View:UseTabRow(which)
    if not (self.tabRows and self.tabRows[which]) then which = "two" end
    for k, r in pairs(self.tabRows or {}) do r.holder:SetShown(k == which) end
    local r = self.tabRows[which]
    self.sideRow = r.row
    self.sideTabs = r.buttons
    self.tabRowKey = which
end

function View:SideTab()
    local t = A.CharDB().sideTab
    if t == "cant" then return "cant" end
    if t == "alts" and self:AltTabOn() then return "alts" end
    return "wont"
end

-- The ON ALTS list as side rows: each character's heading, then its items.
local function altRows()
    local out = {}
    local P = A.Post
    if not (P and P.AltStock) then return out end
    local X = F.Alts
    for _, c in ipairs(P.AltStock()) do
        local function age(src)
            if not (X and X.AgeText) then return nil end
            local ok, t = pcall(X.AgeText, X, c.key, src, { color = true })
            return ok and t ~= "" and t or nil
        end
        local n = 0
        for _, it in ipairs(c.items) do n = n + it.n end
        local sub = {}
        local b, k = age("bags"), age("bank")
        if b then sub[#sub + 1] = "bags " .. b end
        if k then sub[#sub + 1] = "bank " .. k end
        out[#out + 1] = { kind = "althead", key = c.key,
            title = altName(c.key) .. A.ccRole("textDim") .. "  \194\183  " .. n .. (n == 1 and " item" or " items")
                .. (c.total > 0 and ("  \194\183  |r" .. A.MoneyPlain(c.total)) or "|r"),
            sub = table.concat(sub, "  \194\183  "),
            note = "What " .. altName(c.key, true) .. " could sell, from its last look at its bags and bank. Worth: at the going rate on your auction house." }
        local canAsk = P.CanAsk and P.CanAsk(c.key)
        local asked = canAsk and P.Asked and P.Asked(c.key) or {}
        for _, it in ipairs(c.items) do
            local where = it.where == "both" and "bags + bank" or it.where
            out[#out + 1] = { kind = "altitem", key = c.key, itemID = it.itemID, link = it.link, name = it.name,
                quality = it.quality, icon = it.icon, n = it.n, canAsk = canAsk, asked = (asked[it.itemID] or 0) > 0,
                sub = where .. (it.each and ("  \194\183  " .. A.MoneyPlain(it.each * it.n)) or ""),
                note = it.n .. " in " .. altName(c.key, true) .. "'s " .. where
                    .. (it.each and (", worth " .. A.MoneyPlain(it.each) .. " each") or ", no price seen yet") .. "." }
        end
        if c.more then
            out[#out + 1] = { kind = "altmore", key = c.key, title = A.ccRole("textDim") .. "+" .. c.more .. " more|r",
                sub = "", note = "Only the " .. #c.items .. " worth most are listed." }
        end
    end
    return out
end
View.AltRows = altRows

--- Can a line's own POST post right now? As POST NEXT, and not while a
--- post waits to be confirmed (CONFIRM POST).
function View:CanPostNow()
    local P = A.Post
    local waiting = P.busy and (GetTime() - P.busy.at) < 5
    return P:Phase() == "ready" and not waiting and P.pendingPost == nil
end

--- REFRESH PRICES: on once there's a line still to post (not SKIPped by
--- you) and nothing is being priced; "REFRESHING..." and off while it
--- runs. A full scan running: looks off but keeps the mouse, as SCAN BAGS
--- does - a click has it start by itself once the scan is done.
function View:ApplyRefresh(scanning, fullScan)
    local b = self.refresh
    if not b then return end
    local P = A.Post
    local lines = false
    for _, e in ipairs(P.entries) do
        if e.state ~= "posted" and not e.userSkipped then lines = true break end
    end
    local refreshing = P.RefreshLeft and P:RefreshLeft() > 0
    local can = (P.scanned and not P.clearing and lines) and true or false
    if fullScan then
        b:SetEnabledState(can)
        if can then b:SetAlpha(0.55) end
        local w = P.scanWait
        b:SetText((w and (w.kind == "refresh" or w.refresh)) and "REFRESH WAITS..." or "REFRESH PRICES")
    else
        b:SetEnabledState(can and not scanning)
        b:SetText(refreshing and "REFRESHING..." or "REFRESH PRICES")
    end
end

--- The buttons, from where the posting tab is (Post:Phase()).
function View:ApplyPhase()
    local P = A.Post
    local phase = P:Phase()
    local scanning = phase == "scanning"
    -- A full scan running (Equinox 11-19): SCAN BAGS waits. Looks off but
    -- keeps the mouse, for its tooltip - a click only has it start by
    -- itself once the scan is done.
    local fullScan = P.FullScanBusy and P.FullScanBusy()
    if fullScan then
        self.scan:SetEnabledState(true)
        self.scan:SetAlpha(0.55)
        self.scan:SetWidth(200)
        self.scan:SetText("waiting for the full scan...")
    else
        self.scan:SetWidth(120)
        self.scan:SetEnabledState(not scanning)
        -- (A REFRESH PRICES isn't a bag scan: its button says so.)
        local refreshing = P.RefreshLeft and P:RefreshLeft() > 0
        self.scan:SetText((scanning and not refreshing) and "SCANNING..." or "SCAN BAGS")
    end
    self.scan.waitingFull = fullScan or nil
    self:ApplyRefresh(scanning, fullScan)
    -- A post on its way to the server holds the buttons, up to the same
    -- 5 seconds Post:Next waits - then they wake up even if no answer came.
    local waiting = P.busy and (GetTime() - P.busy.at) < 5
    local act = phase == "ready" and not waiting
    self.post:SetEnabledState(act)
    self.skip:SetEnabledState(act and P.pendingPost == nil)
    if self.hold then self.hold:SetEnabledState(act and P.pendingPost == nil) end
    self.clear:SetEnabledState((P.scanned or P.clearing or #P.entries > 0) and true or false)
    if waiting and not self.wakeQueued then
        self.wakeQueued = true
        C_Timer.After(5.1, function()
            self.wakeQueued = false
            self:ApplyPhase()
            -- The lines' own POST buttons wake up too.
            self.list:Refresh()
        end)
    end
end

function View:Refresh()
    local P = A.Post
    self.list:SetItems(P:PostableList(), true)
    local wont, cant = P:WontPostList(), P:CantPostList()
    self:UseTabRow(self:AltTabOn() and "three" or "two")
    local tab = self:SideTab()
    local alts
    if tab == "alts" then
        -- Kept a minute at most, so the "read 2h ago" ages stay right.
        local c = self.altCache
        if not c or GetTime() - c.at > 60 then
            c = { rows = altRows(), at = GetTime() }
            self.altCache = c
        end
        alts = c.rows
    else
        self.altCache = nil
    end
    self.side:SetItems(tab == "cant" and cant or alts or wont, true)
    for _, b in ipairs(self.sideTabs) do
        if b.key == "alts" then
            b:SetText(b.baseText)
        else
            local n = b.key == "cant" and #cant or #wont
            b:SetText(b.baseText .. " (" .. n .. ")")
        end
        -- The open tab lit the suite's way (W.SetButtonActive).
        if not self.sideRow then W.SetButtonActive(b, b.key == tab) end
    end
    if self.sideRow then self.sideRow:Select(tab) end
    -- Held back for your alts: POST THEM TOO under the side panel.
    local held = P.HeldCount and P:HeldCount() or 0
    self.postToo:SetShown(held > 0 and self.side:IsShown() and tab == "wont")
    if held > 0 then self.postToo:SetText("POST THEM TOO (" .. held .. ")") end
    self.empty:SetShown(#self.list.items == 0)
    self.empty:SetText((P.clearing and "Scanning your bags...")
        or (P.scanned and "Nothing in your bags can be posted.")
        or "SCAN BAGS to see what you can post - or drop an item here from your bags.")

    local _, _, _, nSkipped = P:Counts()
    self.skippedToggle:SetText((A.CharDB().hideSkipped and "SHOW" or "HIDE") .. " SKIPPED (" .. nSkipped .. ")")
    if P.scanned then
        paintStatus(self)
    else
        self.status:SetText("")
        if self.total then self.total:Hide() end
    end

    if P.pendingPost then
        self.post:SetText("CONFIRM POST")
    else
        self.post:SetText("POST NEXT")
    end
    self:ApplyPhase()

    local key = GetBindingKey and GetBindingKey("FOREVERFORGE_AUCTION_NEXT")
    self.keyHint:SetText(key and ("Press " .. A.ccRole("accent") .. key .. "|r to post the highlighted item. Right-click an item to ignore it. Drop or right-click an item in your bags to add it.")
        or "Tip: bind a key in Key Bindings \194\187 AddOns \194\187 ForeverForge Auction to post with a key press. Drop or right-click an item in your bags to add it.")
    -- A POST hover open: as the line is now (Equinox 11-22).
    self:RefreshPostTip()
end

--- After typing a price: counts and highlight, without redrawing the boxes.
function View:RefreshSoft()
    paintStatus(self)
    self:ApplyPhase()
    self.list:Refresh()
    self:RefreshPostTip()
end

--- Opening the tab doesn't scan: the list waits for SCAN BAGS (it's
--- cleared whenever the auction house closes). ForeverForge Bags' sections
--- set to the auction house are the exception - A.AutoPost scans them.
function View:OnShow()
    self.duration:SetValue(A.Get("post.duration", 2), true)
    if A.IsOpen() and A.Post.autoPending then A.Post:FreshScan() end
    self:Refresh()
end

A.Window:AddPage("post", "Posting", build, 3)
