--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/MarketView.lua

    The Market tab (Parzival 11-13 / Walord): a card for each stackable you
    watch - cloth, ore, herbs... The logic is Market/MarketTab.lua.

    A card:
      header  icon and name; BUY (when a price is clicked and something is
              listed under it: "Buy 252 for 23s 40c", redone on every
              refresh, flashing when it changes); POST (when you carry it:
              "Post 340 @ 11s 99c"); "N on the way by mail"; on the right
              which way the price is from usual, then "going rate 12c"
              (2.8.11: from all your prices, "(shared)" / "(3 days old)"
              when it is) and "usual 11c"; up / down (on hover) and X
              (stop watching).
      tiers   the cheapest prices, each a pill "600 @ 12c" ("yours" when
              you list there). Click one: it's the first price you don't
              want to pay (outlined); the cheaper ones light up as what Buy
              buys. Click it again to clear it.

    Under the intro, a status line (Parzival 11-14): live while this tab is
    open, the sniper paused meanwhile. Each card says how old its prices
    are ("3s ago", round 7). A card being looked at again keeps its prices,
    Buy and Post until the new answer is in (MT.Read).

    Round 7 (Parzival 11-15): Buy and Post sit in fixed places on every
    card, shown or not; ADD TO LIVE BOARD puts every card's item on the
    sniper's live board as a watched item.

    Adding (Walord 11-13): the search box at the top. Typing (2+ letters)
    opens a pick list of STACKABLE items only - what you carry, your sniper
    targets, then every item core's item index knows; Enter (or SEARCH)
    asks the auction house too, keeping only stackables. Shift+click an
    item, or drop one on the box. FROM SNIPER and FROM BAGS add many at
    once. Items already watched say "watching" and can't be added twice.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local unpackColor = M.unpackColor
local MT = A.MarketTab
if not MT then return end   -- (Market/MarketTab.lua didn't load)

local View = {}
A.MarketView = View

local MAX_PILLS = 10
local SLOT = 170    -- Buy's and Post's places on a card (fixed - Parzival 11-15)
local AGE_W = 70    -- the card's "3s ago", right of its prices
local PICK_ROWS = 8
local PICK_ROW_H = 22
local FLASH_FOR = 1.2
local INTRO = "Click the first price you don't want to pay. The Buy button buys everything cheaper than it, in one click."
local EMPTY = "Nothing watched yet. Type an item's name in the box above (or Shift+click or drop an item on it), "
    .. "or use FROM SNIPER (your sniper targets' cloth, ore...) or FROM BAGS (the stackables you carry and bank). "
    .. "Only stackables - cloth, ore, herbs and the like - can be watched."

--- Button words in the skin's case: Title case in Blizzard's, UPPER in ForeverForge's.
local function cap(text) return A.BLIZZ and text or string.upper(text) end

--- Say something on the window's status line (and in chat when `chat`).
local function say(text, chat)
    if not text or text == "" then return end
    if A.Window and A.Window.SetStatus then A.Window:SetStatus(text) end
    if chat then A.Say(text) end
end
View.Say = say

--- A tooltip built by `fill` (lines on GameTooltip), in place of the
--- button's own hover - as W.AttachTooltip does (Blizzard's buttons keep
--- their white hover label).
local function tip(frame, fill)
    frame:SetScript("OnEnter", function(self)
        if type(self.fgHover) == "function" then self.fgHover(true) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        fill(self)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function(self)
        if type(self.fgHover) == "function" then self.fgHover(false) end
        GameTooltip:Hide()
    end)
end

local function textWidth(b, text)
    local fs = b.label
    if fs and fs.GetStringWidth then
        local w = fs:GetStringWidth()
        if type(w) == "number" and w > 0 then return w end
    end
    return #(text or "") * 6
end

--- Size a pill to its text.
local function fit(b, text, pad, min)
    b:SetText(text)
    local plain = (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local w = math.max(min or 40, math.floor(textWidth(b, plain) + (pad or 18) + 0.5))
    b:SetWidth(w)
    return w
end

------------------------------------------------------------------ Tooltips

local function buyTip(b)
    local id = b.itemID
    local plan = id and MT.BuyPlan(id)
    GameTooltip:AddLine(cap("Buy") .. " " .. (MT.Name(id) or ""), 1, 1, 1)
    if not plan then
        Kit.TipLine("Nothing listed under the price you clicked.", "tipBody", true)
        return
    end
    Kit.TipLine(string.format("Buys all %d listed under %s each, in one click - cheapest first:",
        plan.qty, A.MoneyPlain(plan.wall)), "tipBody", true)
    for i, t in ipairs(plan.tiers) do
        if i > 8 then
            Kit.TipLine(string.format("...and %d more prices", #plan.tiers - 8), "tipMuted")
            break
        end
        Kit.TipLine(string.format("  %d @ %s", t.qty, A.MoneyPlain(t.price)), "tipBody")
    end
    Kit.TipLine(string.format("%s in all - %s each on average.", A.MoneyPlain(plan.total),
        A.MoneyPlain(math.floor(plan.avg + 0.5))), "tipBody", true)
    local perDay = MT.PerDay(id)
    if perDay then
        local n = math.floor(perDay + 0.5)
        local days = plan.qty / perDay
        Kit.TipLine(string.format("About %d sell a day - this is about %s worth.", n,
            days < 1 and "less than a day's" or (math.floor(days + 0.5) .. " days'")), "tipBody", true)
    end
    GameTooltip:AddLine(" ")
    Kit.TipLine("Protections (Auction settings \194\187 Market):", "tipTitle")
    Kit.TipLine("Never pays " .. A.MoneyPlain(plan.wall) .. " or more for any of them.", "tipNote", true)
    local pct = MT.PayAtMost()
    Kit.TipLine(pct > 0 and string.format("If someone buys part of it first: pays at most %d%% more than shown, else cancels.", pct)
        or "If someone buys part of it first: cancels unless it's exactly what's shown.", "tipNote", true)
    Kit.TipLine(MT.CheaperAppeared() == "buy" and "If cheaper ones turn up under your price: buys anyway."
        or "If cheaper ones turn up under your price: cancels and looks again.", "tipNote", true)
    local max = MT.MaxSpend()
    Kit.TipLine(max > 0 and ("Most per purchase: " .. A.MoneyPlain(max) .. ".") or "Most per purchase: no limit.", "tipNote", true)
    Kit.TipLine("A cancelled buy says why; click again for the new amount.", "tipHint", true)
end

local POST_WHY = {
    wall = "1c under the price you clicked",
    undercut = "under the cheapest other seller (your undercut, Posting settings)",
    yours = "your own price - the cheapest listing is already yours",
    usual = "the usual price (nothing listed right now)",
}

local function postTip(b)
    local id = b.itemID
    local plan = id and MT.PostPlan(id)
    GameTooltip:AddLine(cap("Post") .. " " .. (MT.Name(id) or ""), 1, 1, 1)
    if not plan then return end
    Kit.TipLine(string.format("Posts all %d in your bags as one listing at %s each - %s.",
        plan.count, A.MoneyPlain(plan.price), POST_WHY[plan.why] or ""), "tipBody", true)
    local dep = MT.Deposit(id, plan.count)
    if dep and dep > 0 then
        Kit.TipLine("Deposit " .. A.MoneyPlain(dep) .. " - you get it back if it sells.", "tipNote", true)
    end
    Kit.TipLine("After the auction house's 5% cut: " .. A.MoneyPlain(math.floor(plan.count * plan.price * 0.95 + 0.5)) .. ".",
        "tipNote", true)
end

local function tierTip(b)
    local t = b.tier
    if not t then return end
    GameTooltip:AddLine(string.format("%d @ %s", t.qty, A.MoneyPlain(t.price)), 1, 1, 1)
    if (t.own or 0) > 0 then Kit.TipLine(string.format("%d of these are yours.", t.own), "tipBody", true) end
    if MT.walls[b.itemID] == t.price then
        Kit.TipLine("The first price you don't want to pay. Buy buys everything cheaper. Click again to clear it.", "tipHint", true)
    else
        Kit.TipLine("Click: the first price you don't want to pay - Buy then buys everything cheaper than it.", "tipHint", true)
    end
end

------------------------------------------------------------------ Cards

local function makeCard(v, row)
    local card = F.NewFrame("Frame", nil, row)
    card:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -2)
    card:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 2)
    M:CreatePanel(card, "panel")
    row.card = card

    row.icon = Kit.Icon(card, Kit.Sz(22))
    row.icon:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -5)
    row.icon:SetScript("OnEnter", function(self)
        if row.itemID then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, row.itemID)
            GameTooltip:Show()
        end
    end)
    row.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon:SetScript("OnClick", function()
        if row.itemID then A.ModifiedItemClick("item:" .. row.itemID) end
    end)

    row.name = Kit.Label(card, "", "body", 13, M.color.text)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(Kit.Sz(170))
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    -- Buy and Post in fixed places whether or not either shows (Parzival
    -- 11-15: Post jumped left when Buy hid).
    row.buy = W:Button(card, "", "primary", Kit.Sz(SLOT), 22)
    row.buy:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.buy:SetScript("OnClick", function(self)
        -- Straight from the click: the game only lets a purchase start here.
        local ok, why = MT.Buy(self.itemID)
        if not ok and why then say(why, true) end
        v:Refresh()
    end)
    tip(row.buy, buyTip)

    row.post = W:Button(card, "", "ghost", Kit.Sz(SLOT), 22)
    row.post:SetPoint("LEFT", row.name, "RIGHT", 8 + Kit.Sz(SLOT) + 6, 0)
    row.post:SetScript("OnClick", function(self)
        -- Posting needs the click too.
        local ok, why = MT.Post(self.itemID)
        if not ok and why then say(why, true) end
    end)
    tip(row.post, postTip)

    row.mail = Kit.Label(card, "", "body", 11, M.color.textDim)
    row.mail:SetPoint("LEFT", row.name, "RIGHT", 8 + 2 * (Kit.Sz(SLOT) + 6) + 2, 0)
    row.mail:SetJustifyH("LEFT")
    row.mail:SetWordWrap(false)

    row.close = W:Button(card, "\195\151", "danger", 22, 20)
    row.close:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -5)
    row.close:SetScript("OnClick", function()
        if row.itemID then MT.Remove(row.itemID) end
    end)
    W.AttachTooltip(row.close, "Stop watching", "Takes this item off your Market tab.")

    if W.ArrowButtons then
        row.arrows = W:ArrowButtons(card, function() MT.Move(row.itemID, -1) end,
            function() MT.Move(row.itemID, 1) end, 16)
        row.arrows:SetPoint("RIGHT", row.close, "LEFT", -6, 0)
        if row.arrows.up and row.arrows.up.SetTooltip then
            row.arrows.up:SetTooltip("Move up", "Moves this card up the list.")
            row.arrows.down:SetTooltip("Move down", "Moves this card down the list.")
        end
        row.arrows:Hide()
    end

    row.usual = Kit.Label(card, "", "mono", 11, M.color.textMuted)
    row.usual:SetPoint("RIGHT", row.close, "LEFT", -(W.ArrowButtons and 46 or 8), 0)
    row.usual:SetJustifyH("RIGHT")
    row.trend = card:CreateTexture(nil, "ARTWORK")
    row.trend:SetSize(12, 12)
    row.trend:SetPoint("RIGHT", row.usual, "LEFT", -3, 0)
    row.trend:Hide()
    -- (2.8.11) The mail note stops short of the going rate and usual price
    -- instead of running under them.
    row.mail:SetPoint("RIGHT", row.trend, "LEFT", -6, 0)

    row.pills = {}
    for i = 1, MAX_PILLS do
        local b = W:Button(card, "", "ghost", 80, Kit.Sz(20))
        b:SetScript("OnClick", function(self)
            if self.itemID and self.tier then MT.SetWall(self.itemID, self.tier.price) end
        end)
        tip(b, tierTip)
        b:Hide()
        row.pills[i] = b
    end
    row.note = Kit.Label(card, "", "body", 11, M.color.textDim)
    row.note:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(Kit.Sz(22) + 13))
    row.note:SetJustifyH("LEFT")
    -- How old this card's prices are (Parzival 11-15), like a live board
    -- tile's age.
    row.age = Kit.Label(card, "", "mono", 10, M.color.textFaint or M.color.textMuted)
    row.age:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -(Kit.Sz(22) + 14))
    row.age:SetJustifyH("RIGHT")
end

--- A card's age line, kept counting.
local function setAge(row)
    if row.age then row.age:SetText(row.itemID and MT.AgeText(row.itemID) or "") end
end

function View:UpdateCard(row, id)
    row.itemID = id
    row.buy.itemID, row.post.itemID = id, id
    local icon, quality = MT.Look(id)
    row.icon:SetItem(icon, quality)
    row.name:SetText(MT.Name(id) or ("item " .. id))

    -- Buy
    local plan = MT.BuyPlan(id)
    if plan then
        row.buy:SetText(string.format("%s %d %s %s", cap("Buy"), plan.qty, cap("for"), A.MoneyPlain(plan.total)))
        row.buy:SetWidth(Kit.Sz(SLOT))
        row.buy:Show()
    else
        row.buy:Hide()
    end
    -- Post
    local pp = MT.PostPlan(id)
    if pp then
        row.post:SetText(string.format("%s %d @ %s", cap("Post"), pp.count, A.MoneyPlain(pp.price)))
        row.post:SetWidth(Kit.Sz(SLOT))
        row.post:Show()
    else
        row.post:Hide()
    end
    local coming = MT.Incoming(id)
    row.mail:SetText(coming > 0 and (coming .. " on the way by mail") or "")
    setAge(row)

    -- Usual and trend
    -- (2.8.11: the going rate too, from all your prices, said when it's
    -- shared or old - MT.RateText.)
    local _, dir = MT.Trend(id)
    row.usual:SetText(MT.RateText and MT.RateText(id) or "")
    if dir then
        row.trend:SetTexture(dir == "up" and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
        row.trend:SetVertexColor(unpackColor(dir == "up" and M.color.amber or M.color.green))
        row.trend:Show()
    else
        row.trend:Hide()
    end

    -- Tiers
    local st = MT.state[id]
    local wall = MT.walls[id]
    local shown = MT.Tiers()
    local room = (row.card:GetWidth() or 0) - 16 - AGE_W
    local x = 10
    local any = false
    for i, b in ipairs(row.pills) do
        local t = st and st.tiers[i]
        if t and i <= shown then
            local text = t.qty .. " @ " .. A.MoneyPlain(t.price)
            if (t.own or 0) > 0 then text = text .. ((t.own < t.qty) and (" (" .. t.own .. " yours)") or " (yours)") end
            local role = (wall and t.price == wall and "danger") or (wall and t.price < wall and "green") or nil
            local w = fit(b, role and (A.ccRole(role) .. text .. "|r") or text, 18, 50)
            if room > 0 and x + w > room then
                b:Hide()
            else
                b.itemID, b.tier = id, t
                W.SetButtonActive(b, wall ~= nil and t.price == wall)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", row.card, "TOPLEFT", x, -(Kit.Sz(22) + 10))
                b:Show()
                x = x + w + 4
                any = true
            end
        else
            b.tier = nil
            b:Hide()
        end
    end
    if any then
        row.note:SetText("")
    elseif st then
        row.note:SetText("None listed right now.")
    else
        row.note:SetText(MT.OnScreen() and "Looking..." or "Prices show while this tab is open.")
    end
end

------------------------------------------------------------------ Pick list

function View:BuildPicks()
    local p = self.parent
    local pick = F.NewFrame("Frame", nil, p)
    pick:SetFrameStrata("DIALOG")
    pick:SetToplevel(true)
    pick:EnableMouse(true)
    M:CreatePanel(pick, "menu")
    pick:SetPoint("TOPLEFT", self.search, "BOTTOMLEFT", 0, -2)
    pick:SetWidth(400)
    pick.rows = {}
    for i = 1, PICK_ROWS + 1 do
        local r = F.NewFrame("Button", nil, pick)
        r:SetHeight(PICK_ROW_H)
        r:SetPoint("TOPLEFT", pick, "TOPLEFT", 6, -6 - (i - 1) * PICK_ROW_H)
        r:SetPoint("RIGHT", pick, "RIGHT", -6, 0)
        local hl = r:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints(r)
        hl:SetTexture(M.texture.blank)
        hl:SetVertexColor(unpackColor(M.color.blueSoft))
        if A.BLIZZ and M.RowHighlight then M:RowHighlight(hl) end
        hl:Hide()
        r.hl = hl
        r.left = M:Label(r, "", "body", 12, M.color.text)
        r.left:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.left:SetPoint("RIGHT", r, "RIGHT", -120, 0)
        r.left:SetJustifyH("LEFT")
        r.left:SetWordWrap(false)
        r.right = M:Label(r, "", "mono", 11, M.color.textMuted)
        r.right:SetPoint("RIGHT", r, "RIGHT", -6, 0)
        r.right:SetJustifyH("RIGHT")
        r:SetScript("OnEnter", function(self) if self.pickItem then self.hl:Show() end end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        r:SetScript("OnClick", function(self)
            local e = self.pickItem
            if not e then return end
            if e.watching then say((e.name or "That item") .. " is already on your Market tab.") return end
            self:GetParent():Hide()
            View.AddItem(self:GetParent().view, e.itemID)
        end)
        pick.rows[i] = r
    end
    pick.view = self
    pick:Hide()
    self.pick = pick
end

--- Show the pick list: `list` of { itemID, name, watching, bags, price },
--- with `note` (a line that can't be clicked) under them.
function View:ShowPicks(list, note)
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

function View:HidePicks()
    if self.pick then self.pick:Hide() end
end

--- Typing: the stackables you could mean (2+ letters).
function View:Suggest(text)
    local q = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #q < 2 then self:HidePicks() return end
    local list = MT.Suggest(q, PICK_ROWS)
    self:ShowPicks(list, #list == 0 and "No stackable item by that name - press Enter to search the auction house." or nil)
end

--- Enter or SEARCH: ask the auction house.
function View:SearchAH(text)
    local ok, why = MT.SearchAH(text)
    if ok then
        say("Searching the auction house for \"" .. text .. "\" - stackables only...")
    else
        say(why)
    end
end

--- Add one item (from the pick list, a drop or Shift+click).
function View:AddItem(itemID, loc)
    local ok, why = MT.Add(itemID, loc)
    if ok then
        if self.search then self.search:SetText("") end
        self:HidePicks()
        say((MT.Name(itemID) or "That item") .. " is on your Market tab.")
    else
        say(why)
    end
    self:Refresh()
    return ok
end

--- Shift+click (UI/Browse.lua sends it here while this tab is open).
function View:TakeLink(link)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if not id then return false end
    return self:AddItem(id)
end

--- An item held on the cursor dropped on the box.
function View:TakeCursor()
    if not GetCursorInfo then return false end
    local kind, id = GetCursorInfo()
    if kind ~= "item" or not id then return false end
    if ClearCursor then ClearCursor() end
    return self:AddItem(id)
end

------------------------------------------------------------------ Build

local function build(parent)
    local v = setmetatable({ parent = parent }, { __index = View })
    View.current = v

    local intro = M:Label(parent, INTRO, "body", 12, M.color.textMuted)
    intro:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, -2)
    intro:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
    intro:SetJustifyH("LEFT")
    v.intro = intro

    -- When it refreshes (Parzival 11-14): live while this tab is on screen,
    -- the sniper paused meanwhile; on the right how often and when the
    -- last prices came (MT.LiveText, redrawn twice a second).
    local live = M:Label(parent, "", "body", 11, M.color.textDim)
    live:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, -19)
    live:SetJustifyH("LEFT")
    live:SetWordWrap(false)
    local liveRight = M:Label(parent, "", "mono", 11, M.color.textMuted)
    liveRight:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -4, -19)
    liveRight:SetJustifyH("RIGHT")
    live:SetPoint("RIGHT", liveRight, "LEFT", -12, 0)
    v.live, v.liveRight = live, liveRight

    local search = W:SearchBox(parent, {
        placeholder = "Add an item - type its name, or drop / Shift+click one here",
        onChange = function(t) v:Suggest(t) end,
        onEnter = function(t) v:SearchAH(t) end,
        onEscape = function() v:HidePicks() end,
    })
    search:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -38)
    search:SetSize(360, A.BLIZZ and 24 or 30)
    v.search = search
    v.searchBox = search   -- (UI/Browse.lua's Shift+click: our box isn't "taken")
    local box = search.editBox
    if box then
        box:SetScript("OnReceiveDrag", function() v:TakeCursor() end)
        box:HookScript("OnMouseDown", function() v:TakeCursor() end)
        box:HookScript("OnEditFocusLost", function()
            -- A click on a pick row lands before the focus goes.
            if C_Timer and C_Timer.After then
                C_Timer.After(0.2, function() if not box:HasFocus() then v:HidePicks() end end)
            end
        end)
    end
    search:EnableMouse(true)
    search:SetScript("OnReceiveDrag", function() v:TakeCursor() end)
    W.AttachTooltip(search, "Add an item",
        "Type 2 or more letters: stackables that match - what you carry first - and click one to watch it. "
        .. "Enter (or SEARCH) also asks the auction house. You can drop an item here or Shift+click one too. "
        .. "Only stackables (cloth, ore, herbs...) can be watched.")

    local go = W:Button(parent, cap("Search"), "ghost", 90, 26)
    go:SetPoint("LEFT", search, "RIGHT", 8, 0)
    go:SetScript("OnClick", function() v:SearchAH(search:GetText()) end)
    W.AttachTooltip(go, "Search the auction house",
        "Asks the auction house for what it lists by that name and shows only the stackables.")

    local fromSniper = W:Button(parent, cap("From sniper"), "ghost", 120, 26)
    fromSniper:SetPoint("LEFT", go, "RIGHT", 16, 0)
    fromSniper:SetScript("OnClick", function()
        local added, skipped = MT.AddFromSniper()
        local text = string.format("Added %d from your sniper targets.", added)
        if skipped > 0 then
            text = text .. string.format(" %d skipped - %s, and a target must name one item.", skipped, MT.ONLY_STACKABLES)
        end
        say(text)
        v:Refresh()
    end)
    W.AttachTooltip(fromSniper, "From sniper",
        "Adds your sniper targets that name one stackable item (cloth, ore, herbs...). Gear and word searches are left out.")

    local fromBags = W:Button(parent, cap("From bags"), "ghost", 110, 26)
    v.fromBags = fromBags
    fromBags:SetPoint("LEFT", fromSniper, "RIGHT", 6, 0)
    fromBags:SetScript("OnClick", function()
        local added, skipped = MT.AddFromBags()
        local text = string.format("Added %d stackables from your bags and bank.", added)
        if skipped > 0 then text = text .. string.format(" %d other items left out - %s.", skipped, MT.ONLY_STACKABLES) end
        say(text)
        v:Refresh()
    end)
    W.AttachTooltip(fromBags, "From bags",
        "Adds every stackable you carry or keep in the bank (as last read) that can be sold. Gear and soulbound items are left out.")

    -- ADD TO LIVE BOARD (Parzival 11-15): every card's item on the sniper's
    -- live board, as a watched item.
    local toBoard = W:Button(parent, cap("Add to live board"), "ghost", 150, 26)
    toBoard:SetPoint("LEFT", fromBags, "RIGHT", 6, 0)
    toBoard:SetScript("OnClick", function() v:AddToBoard() end)
    W.AttachTooltip(toBoard, "Add to live board",
        "Puts every item on this tab on the sniper's live board as a watched item (never bought). Ones already there are skipped.")
    v.toBoard = toBoard

    -- The cards.
    local CARD_H = Kit.Sz(64)
    local list = Kit.List(parent, {
        rowHeight = CARD_H,
        build = function(row) makeCard(v, row) end,
        update = function(row, item) v:UpdateCard(row, item) end,
    })
    list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -76)
    list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    v.list = list

    local empty = M:Label(parent, EMPTY, "body", 13, M.color.textDim)
    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 40, -60)
    empty:SetPoint("RIGHT", list, "RIGHT", -40, 0)
    empty:SetJustifyH("CENTER")
    empty:SetWordWrap(true)
    v.empty = empty

    v:BuildPicks()

    -- Hover shows a card's up / down; the Buy button flashes when its
    -- amount changes.
    local tick, liveTick = 0, 0
    parent:HookScript("OnUpdate", function(_, elapsed)
        tick = tick + (elapsed or 0)
        liveTick = liveTick + (elapsed or 0)
        if liveTick >= 0.5 then
            liveTick = 0
            v:UpdateLive()
            for _, row in ipairs(list.rows or {}) do
                if row:IsShown() then setAge(row) end
            end
        end
        if tick < 0.05 then return end
        tick = 0
        local t = GetTime()
        for _, row in ipairs(list.rows or {}) do
            if row:IsShown() and row.itemID then
                if row.arrows then row.arrows:SetShown(row:IsMouseOver()) end
                local at = MT.flashAt[row.itemID]
                if at and t - at < FLASH_FOR then
                    row.buy:SetAlpha(0.45 + 0.55 * math.abs(math.cos((t - at) * 8)))
                elseif row.buy:GetAlpha() ~= 1 then
                    row.buy:SetAlpha(1)
                end
            end
        end
    end)
    parent:HookScript("OnHide", function()
        v:HidePicks()
        MT.Left()
    end)

    A:On("MARKET_TAB_CHANGED", function(_, msg)
        if msg and MT.OnScreen() then say(msg) end
        if parent:IsVisible() then v:Refresh() end
    end)
    A:On("MARKET_TAB_BAGS", function() if parent:IsVisible() then v:Refresh() end end)
    A:On("MARKET_TAB_SEARCH", function(found, notStack)
        if not parent:IsVisible() then return end
        if #found > 0 then
            v:ShowPicks(found, #found > PICK_ROWS and ("...and " .. (#found - PICK_ROWS) .. " more - type more of the name.") or nil)
            say(string.format("%d stackable%s on the auction house - click one to watch it.", #found, #found == 1 and "" or "s"))
        elseif notStack > 0 then
            v:ShowPicks({}, MT.ONLY_STACKABLES .. " - nothing that matched is one.")
            say(MT.ONLY_STACKABLES .. " - nothing that matched is one.")
        else
            v:ShowPicks({}, "Nothing on the auction house by that name.")
            say("Nothing on the auction house by that name.")
        end
    end)
    -- Item names arriving: one refresh for a burst of them (devzor 11-25:
    -- after another addon's full scan thousands arrive, and a refresh each
    -- froze the game while the Market tab was open).
    local refreshQueued = false
    A:On("ITEM_INFO", function()
        if refreshQueued or not parent:IsVisible() then return end
        refreshQueued = true
        C_Timer.After(0.3, function()
            refreshQueued = false
            if parent:IsVisible() then v:Refresh() end
        end)
    end)

    v:Refresh()
    return v
end

--- ADD TO LIVE BOARD: every card's item, watched on the live board.
function View:AddToBoard()
    local S = A.Sniper
    if not (S and S.WatchMany) then return 0, 0 end
    local items = {}
    for _, id in ipairs(MT.List()) do items[#items + 1] = { itemID = id, name = MT.Name(id) } end
    if #items == 0 then
        say("Nothing on this tab yet to add.")
        return 0, 0
    end
    local added, skipped = S.WatchMany(items)
    local text = string.format("Added %d to the live board.", added)
    if skipped > 0 then text = text .. string.format(" %d already there (or the board is full) - skipped.", skipped) end
    say(text)
    return added, skipped
end

--- The status line under the intro (MT.LiveText).
function View:UpdateLive()
    if not self.live then return end
    local left, right = MT.LiveText()
    self.live:SetText(left or "")
    self.liveRight:SetText(right or "")
end

function View:Refresh()
    if not self.list then return end
    self:UpdateLive()
    local items = {}
    for i, id in ipairs(MT.List()) do items[i] = id end
    self.list:SetItems(items, true)
    self.empty:SetShown(#items == 0)
end

function View:OnShow()
    MT.ForgetBags()
    self:Refresh()
    -- The first search goes out at once.
    MT.Step()
end

A.Window:AddPage("market", "Market", build, 2.5)
