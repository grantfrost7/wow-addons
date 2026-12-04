--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/SoldView.lua

    ROOKIE (Discord, 10-16): "I sell 4-5 or more items at the same time...
    I don't know which ones have sold." Two things:

    SOLD list
      Every sale this character makes, newest on top: the item, how many,
      the price it sold for and how long ago - from the sale notice Mail.lua
      already reads (AUCTION_SOLD), wherever you are when it sells. Kept per
      character (A.CharDB().sold, the last 50). Each line's POST AGAIN posts
      the same item again, as many as sold (or what's left in your bags), at
      the price it sold for (Post:PostAgain - one click, one post, like
      POST NEXT). CLEAR empties the list.
      It hangs in a drawer on the auction window's right edge while the
      Posting tab is up, and sits beside Posting in the pop-out window.

    Posting beside the Sniper
      POSTING BESIDE in the window's header pops the Posting page out into
      a window of its own, docked to the left of the auction window, so the
      Sniper (or Browse) and Posting are up at once. The same page moves -
      nothing is built twice. Its X (or POSTING BESIDE again) puts it back
      as a tab. Remembered per character (A.CharDB().postOut).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so
local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit

local SV = { panels = {} }
A.SoldView = SV

local MAX = 50
local PANEL_W, ROW_H = 300, 44

------------------------------------------------------------------- Data

function SV.List()
    local c = A.CharDB()
    c.sold = c.sold or {}
    return c.sold
end

A:On("AUCTION_SOLD", function(info)
    if type(info) ~= "table" then return end
    local list = SV.List()
    table.insert(list, 1, info)
    for i = #list, MAX + 1, -1 do list[i] = nil end
    SV:Refresh()
end)
A:On("SOLD_CHANGED", function() SV:Refresh() end)
A:On("OPENED", function() SV:Refresh() end)
A:On("CLOSED", function() SV:Refresh() end)
-- A line moved in or out of WON'T POST (or the ignore list changed): the
-- held marks and READY FIRST follow (Equinox 11-24). Shown panels only.
A:On("POST_CHANGED", function()
    for _, p in ipairs(SV.panels) do
        if p:IsVisible() then pcall(SV.RefreshPanel, SV, p) end
    end
end)

local function ago(t)
    local s = math.max(0, time() - (t or time()))
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end

local function inBags(itemID)
    if not itemID then return 0 end
    local n = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID then n = n + (info.stackCount or 1) end
        end
    end
    return n
end

-- A sale saved without its item (the notice had no link, before 2.1.12 -
-- ibelox 11-10): found by its name once the game knows it.
local function resolve(s)
    if s.itemID or type(s.name) ~= "string" then return end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local ok, id = pcall(get, s.name)
    if ok and tonumber(id) then s.itemID = tonumber(id) end
end
SV.Resolve = resolve

--- Why POST AGAIN can't go for this sale, or nil when it can.
local function cantPost(s)
    resolve(s)
    if not s.itemID then return "Which item this was isn't known (the sale notice didn't say)." end
    if not A.IsOpen() then return "Open the auction house to post." end
    if not s.unit then return "The sale's price wasn't known (it sold before ForeverForge saw your listing)." end
    -- The same suffix only (2.8.15): your "of the Monkey" isn't what sold.
    if A.Post and A.Post.SaleCopies then
        local n, _, others = A.Post.SaleCopies(s)
        if n < 1 then
            return others > 0 and "None of this suffix left in your bags (only others)." or "None left in your bags."
        end
    elseif inBags(s.itemID) < 1 then return "None left in your bags." end
    return nil
end
SV.CantPost = cantPost   -- (tests)

--- Held back on the Posting side (Equinox 11-24: POST AGAIN offered items
--- from WON'T POST): { where, why } or nil (Post.HeldFor). Such a sale's
--- button reads POST ANYWAY, its row is dimmed and says "held: WON'T
--- POST", and READY FIRST doesn't put it on top.
local function heldOf(s)
    resolve(s)
    if not (s.itemID and A.Post and A.Post.HeldFor) then return nil end
    local ok, h = pcall(A.Post.HeldFor, s)
    return ok and h or nil
end
SV.Held = heldOf

--- The words for a held sale: "Held: in WON'T POST - On your posting
--- ignore list."
function SV.HeldText(h)
    if not h then return nil end
    return "Held: in " .. (h.where or "WON'T POST") .. " - " .. tostring(h.why or "held back") .. "."
end

--- POST AGAIN's hover (Equinox 11-23): the Posting tab's POST hover for
--- what POST AGAIN would post - how many, the price it sold for, the
--- cheapest listings when the Posting tab has read the item, the deposit
--- and what you'd make. A Posting-line-shaped table built from the sale.
function SV.SaleEntry(s)
    if type(s) ~= "table" or not s.itemID then return nil end
    -- (On Forever a link has no suffix field - "of the Bear" is a bonus ID -
    -- so the item's name tells: A.SuffixOf.)
    local suffix = (A.SuffixOf and A.SuffixOf(s.itemID, s.link, { name = s.name })) or 0
    local line
    for _, e in ipairs((A.Post and A.Post.entries) or {}) do
        local es = e.suffix
        if es == nil then es = (e.key and e.key.itemSuffix) or 0 end
        if e.itemID == s.itemID and es == suffix and e.state ~= "posted" then line = e break end
    end
    local have, loc = 0, nil
    if A.Post and A.Post.SaleCopies then
        have, loc = A.Post.SaleCopies(s)   -- this suffix only (2.8.15)
    else
        have = inBags(s.itemID)
    end
    local commodity = line and line.commodity
    if commodity == nil then
        local get = (F.API and F.API.GetItemInfo) or (C_Item and C_Item.GetItemInfo)
        local ok, stack = pcall(function() return select(8, get(s.itemID)) end)
        commodity = ok and tonumber(stack) and stack > 1 or false
    end
    local vendor = line and line.vendor
    if not vendor and F.VendorPrice then
        local ok, v = pcall(F.VendorPrice, s.itemID, true)
        vendor = ok and tonumber(v) or nil
    end
    local qty = math.max(1, math.min(s.qty or 1, commodity and math.max(1, have) or 1))
    return { name = s.name or (line and line.name) or "?", itemID = s.itemID, link = s.link, suffix = suffix,
        key = line and line.key, commodity = commodity, qty = qty, count = have, price = s.unit, vendor = vendor,
        points = line and line.points, loc = loc, state = "ready", rule = "The price it sold for (POST AGAIN)" }
end

--- Ready first (Equinox 11-23): the sales POST AGAIN can post now at the
--- top, newest first in each part; off: newest first, as always. A sale
--- whose item is held in WON'T POST isn't ready (Equinox 11-24).
function SV.Ordered(all)
    if not A.Get("sold.readyFirst", true) then return all end
    local ready, rest = {}, {}
    for _, s in ipairs(all) do
        if cantPost(s) == nil and not heldOf(s) then ready[#ready + 1] = s else rest[#rest + 1] = s end
    end
    for _, s in ipairs(rest) do ready[#ready + 1] = s end
    return ready
end

------------------------------------------------------------------ Panel

function SV:BuildPanel(host, opts)
    opts = opts or {}
    local BLIZZ = M:IsBlizzard()
    local panel = F.NewFrame("Frame", nil, host)
    panel:SetSize(PANEL_W, 400)
    if opts.drawer then
        panel:Hide()   -- shown in the drawer
        M:CreatePanel(panel, "window", nil, nil, { inside = true })
    else
        M:CreatePanel(panel, "inset")
    end
    panel:EnableMouse(true)

    local L, R, T, B = 12, 12, 12, 12
    if BLIZZ and opts.drawer then
        local mt, k = M.metrics, M.BLIZZARD_BORDER_SCALE or 0.6
        L, R = mt.l + math.ceil(8 * k) + 4, mt.r + math.ceil(2 * k) + 6
        T, B = mt.t + mt.outset + 6, mt.b + math.ceil(8 * k) + 4
        local t = M:WindowTitle(panel, "Sold")
        t:ClearAllPoints()
        t:SetPoint("TOP", panel, "TOP", 0, -(mt.outset + 1))
        t:SetPoint("LEFT", panel, "LEFT", 30, 0)
        t:SetPoint("RIGHT", panel, "RIGHT", -30, 0)
    else
        local title = M:Label(panel, BLIZZ and "Sold" or "SOLD", "display", 11, M.color.accent)
        title:SetPoint("TOPLEFT", panel, "TOPLEFT", L + 2, -T)
    end
    panel.count = M:Label(panel, "", "mono", 10, M.color.textDim)
    panel.count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -R, -T)
    -- READY FIRST (Equinox 11-23): what POST AGAIN can post now on top.
    local ready = W:Toggle(panel, function(on)
        A.Set("sold.readyFirst", on and true or false)
        SV:Refresh()
    end)
    local readyLabel = M:Label(panel, BLIZZ and "Ready first" or "READY FIRST", "body", 10, M.color.textDim)
    readyLabel:SetPoint("RIGHT", panel.count, "LEFT", -10, 0)
    ready:SetPoint("RIGHT", readyLabel, "LEFT", -4, 0)
    ready:SetChecked(A.Get("sold.readyFirst", true) and true or false, true)
    W.AttachTooltip(ready, "Ready first", "On: the sales POST AGAIN can post now (still in your bags, price known, not held in WON'T POST) at the top, newest first. Off: every sale newest first.")
    panel.ready = ready

    local clear = W:Button(panel, "CLEAR", "ghost", 76, 22)
    clear:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", L, B)
    clear:SetScript("OnClick", function()
        wipe(SV.List())
        SV:Refresh()
    end)
    W.AttachTooltip(clear, "Clear", "Empties this list. Your gold on its way (the mail panel) isn't touched.")
    -- COPY (pantora1988 11-13): the list as text, to check against the mail.
    local copy = W:Button(panel, "COPY", "ghost", 76, 22)
    copy:SetPoint("LEFT", clear, "RIGHT", 8, 0)
    copy:SetScript("OnClick", function() if A.CopyList then A.CopyList.Show("sold") end end)
    W.AttachTooltip(copy, "Copy", "Opens this list as text, ready for Ctrl+C: when, what, how many, the sale price and what the mail brings after the 5% cut - then the totals. Paste it anywhere to check against your mailbox.")
    panel.copy = copy

    local hint = M:Label(panel, "Newest first (READY FIRST: what you can post again on top). POST AGAIN posts the same item at the price it sold for - not one held in WON'T POST: that one says POST ANYWAY.",
        "body", 11, M.color.textMuted)
    hint:SetPoint("BOTTOMLEFT", clear, "TOPLEFT", 0, 8)
    hint:SetPoint("RIGHT", panel, "RIGHT", -R, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(true)

    local list = W:VirtualList(panel, {
        rowHeight = Kit.Sz(ROW_H), panel = true, stripe = true,
        build = function(row)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(24, 24)
            row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
            row.again = W:Button(row, "POST AGAIN", "ghost", 92, 22)
            row.again:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.again:SetScript("OnClick", function(b)
                local s = row.sale
                if not s then return end
                -- Held in WON'T POST: the button says POST ANYWAY, and only
                -- that click posts it (Equinox 11-24).
                local ok, why = A.Post:PostAgain(s, row.held and true or nil)
                if not ok and why then A.Say(why) end
            end)
            -- The POST hover (Equinox 11-23).
            row.again:HookScript("OnEnter", function(b)
                local s = row.sale
                local PV = A.Window and A.Window.pages and A.Window.pages.post and A.Window.pages.post.view
                local e = s and cantPost(s) == nil and SV.SaleEntry(s)
                if not (e and PV and PV.FillPostTip) then return end
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                if GameTooltip.ClearLines then GameTooltip:ClearLines() end
                local ok = pcall(PV.FillPostTip, e)
                if not ok then GameTooltip:Hide() return end
                local held = heldOf(s)
                if held then
                    Kit.TipLine(A.ccRole("amber") .. SV.HeldText(held) .. "|r", "tipBody", true)
                    Kit.TipLine("This click posts it anyway - it stays in " .. (held.where or "WON'T POST") .. ".", "tipHint", true)
                    GameTooltip:Show()
                end
            end)
            row.again:HookScript("OnLeave", function() GameTooltip:Hide() end)
            row.name = Kit.Label(row, "", "body", 12, M.color.text)
            row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 3)
            row.name:SetPoint("RIGHT", row.again, "LEFT", -6, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row.sub = Kit.Label(row, "", "body", 11, M.color.textDim)
            row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
            row.sub:SetPoint("RIGHT", row.again, "LEFT", -6, 0)
            row.sub:SetJustifyH("LEFT")
            row.sub:SetWordWrap(false)
        end,
        update = function(row, s)
            row.sale = s
            resolve(s)
            local icon = s.itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(s.itemID)
            row.icon:SetTexture(icon or 134400)
            local name = s.link or s.name or "?"
            row.name:SetText(name .. ((s.qty or 1) > 1 and ("  x" .. s.qty) or ""))
            local price = s.unit and (A.Money(s.unit) .. ((s.qty or 1) > 1 and " each" or "")) or "price unknown"
            local again = (s.reposted and s.reposted > 0) and ("  \194\183  " .. A.ccRole("green") .. "posted again|r") or ""
            -- Held in WON'T POST (Equinox 11-24): dimmed, marked, and its
            -- button says POST ANYWAY.
            local held = heldOf(s)
            row.held = held
            local mark = held and ("  \194\183  " .. A.ccRole("amber") .. "held: " .. (held.where or "WON'T POST") .. "|r") or ""
            row.sub:SetText(price .. "  \194\183  " .. ago(s.at) .. again .. mark)
            row.icon:SetDesaturated(held and true or false)
            row.icon:SetAlpha(held and 0.55 or 1)
            row.name:SetAlpha(held and 0.6 or 1)
            row.again:SetText(held and "POST ANYWAY" or "POST AGAIN")
            row.again:SetWidth(held and 104 or 92)
            local why = cantPost(s)
            if row.again.SetEnabledState then row.again:SetEnabledState(why == nil) else row.again:SetEnabled(why == nil) end
        end,
        click = function(row, s, button)
            if button == "RightButton" then return end
            A.ModifiedItemClick(s.link or (s.itemID and ("item:" .. s.itemID)))
        end,
        enter = function(row, s)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            if s.link then GameTooltip:SetHyperlink(s.link) else GameTooltip:SetText(s.name or "?", 1, 1, 1) end
            local why = cantPost(s)
            local held = heldOf(s)
            if held then
                Kit.TipLine(A.ccRole("amber") .. SV.HeldText(held) .. "|r", "tipBody", true)
            end
            Kit.TipLine(why or ((held and "POST ANYWAY: " or "POST AGAIN: ") .. (s.qty or 1) .. " at " .. A.MoneyPlain(s.unit or 0)
                .. ((s.qty or 1) > 1 and " each" or "") .. (held and (" - it stays in " .. (held.where or "WON'T POST")) or "") .. "."), "tipHint", true)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", panel, "TOPLEFT", L - 4, -(T + 20))
    list:SetPoint("RIGHT", panel, "RIGHT", -(R - 4), 0)
    list:SetPoint("BOTTOM", hint, "TOP", 0, 8)
    panel.list = list

    local empty = M:Label(list, "Nothing sold yet. Your sales show up here the moment they happen.",
        "body", 12, M.color.textFaint)
    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 10, -10)
    empty:SetPoint("RIGHT", list, "RIGHT", -10, 0)
    empty:SetJustifyH("LEFT")
    empty:SetWordWrap(true)
    panel.empty = empty

    -- "5m ago" keeps up while it's on screen.
    local tick = 0
    panel:SetScript("OnUpdate", function(p, e)
        tick = tick + e
        if tick > 20 then tick = 0 p.list:Refresh() end
    end)

    self.panels[#self.panels + 1] = panel
    -- Shown while GO is on (zen__zo 11-15: the list scrolled under the
    -- wheel and Post Again's line moved): the wheel keeps buying instead,
    -- the scroll bar still drags. It gets the wheel back at STOP.
    panel:HookScript("OnShow", function(f)
        if A.Sniper and A.Sniper.MuteWheelOn then A.Sniper.MuteWheelOn(f) end
    end)
    self:RefreshPanel(panel)
    return panel
end

function SV:RefreshPanel(p)
    local all = self.List()
    p.list:SetItems(SV.Ordered(all), true)
    p.empty:SetShown(#all == 0)
    -- How many POST AGAIN leaves alone, held in WON'T POST (Equinox 11-24).
    local held = 0
    for _, s in ipairs(all) do
        if cantPost(s) == nil and heldOf(s) then held = held + 1 end
    end
    p.count:SetText(#all > 0 and (#all .. " sold" .. (held > 0 and ("  \194\183  " .. held .. " held") or "")) or "")
end

function SV:Refresh()
    for _, p in ipairs(self.panels) do pcall(self.RefreshPanel, self, p) end
end

-- Bags change: POST AGAIN greys out when the last one is gone.
local bagEv = CreateFrame("Frame")
F.RegisterEvents(bagEv, "BAG_UPDATE_DELAYED")
bagEv:SetScript("OnEvent", function()
    for _, p in ipairs(SV.panels) do if p:IsVisible() then p.list:Refresh() end end
end)

----------------------------------------------- Drawer on the Posting tab

--- The SOLD drawer on the auction window, while the Posting tab is up
--- there (not while Posting is popped out - the pop-out has its own).
function SV:AttachDrawer(page)
    if self.drawer or not (W.Drawer and W.VirtualList and A.Window.frame) then return end
    local host = A.Window.frame
    local panel = self:BuildPanel(host, { drawer = true })
    self.drawer = W:Drawer(host, {
        content = panel, width = PANEL_W,
        x = M:IsBlizzard() and 1 or -1, top = 64, bottom = 16,
        tabHeight = 70,
        get = function() return A.CharDB().soldOpen end,
        set = function(open) A.CharDB().soldOpen = open and true or false end,
        default = true,
        tip = function(d) return d:IsOpen() and "Hide what sold" or "What sold" end,
        tipBody = "Your sales, newest first, with POST AGAIN to restock.",
    })
    page:HookScript("OnShow", function()
        if not SV.out then SV.drawer:Attach() SV:Refresh() end
    end)
    page:HookScript("OnHide", function() SV.drawer:Detach() end)
    if page:IsVisible() and not SV.out then self.drawer:Attach() end
end

hooksecurefunc(A.Window, "ApplyScale", function()
    if SV.drawer then SV.drawer:Rescale() end
    if SV.pop and A.Window.frame then SV.pop:SetScale(A.Window.frame:GetScale()) end
end)

----------------------------------------------------- Posting pop-out

local GAP = 6

function SV:BuildPop()
    if self.pop then return self.pop end
    local main = A.Window.frame
    local content = A.Window.content
    local pad = 12
    local cw, ch = content:GetWidth(), content:GetHeight()
    local f = W:Window({
        name = "ForeverForgeAuctionPostFrame",
        width = cw + PANEL_W + pad * 3, height = main:GetHeight(),
        strata = main:GetFrameStrata() or "HIGH", movable = false,
        title = A.BLIZZ and "Posting" or "POSTING",
        getPos = function() return nil end, setPos = function() end,
        escClose = false,
        onClose = function() SV:Dock() end,
    })
    f:SetScale(main:GetScale())
    local top = f:ContentTop() + 6
    local area = F.NewFrame("Frame", nil, f)
    area:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -top)
    area:SetSize(cw, ch)
    self.popArea = area
    local sold = self:BuildPanel(f)
    sold:SetPoint("TOPLEFT", area, "TOPRIGHT", pad, 0)
    sold:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", pad, 0)
    sold:SetWidth(PANEL_W)
    sold:Show()
    self.pop = f
    return f
end

-- Left of the auction window, or right of it when the left has no room
-- (ROOKIE 10-17: with the auction window near the screen's left edge the
-- pop-out was pushed back on screen - on top of the Sniper).
local function place()
    local f, main = SV.pop, A.Window.frame
    if not (f and main) then return end
    f:ClearAllPoints()
    local left = (main:GetLeft() or 0) * main:GetEffectiveScale()
    local need = (f:GetWidth() + GAP) * f:GetEffectiveScale()
    local right = (UIParent:GetRight() or 0) * UIParent:GetEffectiveScale() - (main:GetRight() or 0) * main:GetEffectiveScale()
    if left >= need or left >= right then
        f:SetPoint("TOPRIGHT", main, "TOPLEFT", -GAP, 0)
    else
        f:SetPoint("TOPLEFT", main, "TOPRIGHT", GAP, 0)
    end
end

--- Posting in its own window, docked to the left of the auction window.
function SV:PopOut()
    local Win = A.Window
    if not (Win.frame and Win.EnsurePage) then return end
    local page = Win:EnsurePage("post")
    if not page then return end
    local f = self:BuildPop()
    page.frame:SetParent(self.popArea)
    page.frame:ClearAllPoints()
    page.frame:SetAllPoints(self.popArea)
    self.out = true
    A.CharDB().postOut = true
    if self.drawer then self.drawer:Detach() end
    place()
    f:Show()
    page.frame:Show()
    if page.view.OnShow then page.view:OnShow() end
    if Win.current == "post" then Win:Select("snipe") end
    self:UpdateButton()
    self:Refresh()
end

--- Posting back as a tab of the auction window.
function SV:Dock(stay)
    local Win = A.Window
    local page = Win.pages and Win.pages.post
    self.out = false
    if not stay then A.CharDB().postOut = false end
    if page and page.frame then
        page.frame:SetParent(Win.content)
        page.frame:ClearAllPoints()
        page.frame:SetAllPoints(Win.content)
        page.frame:SetShown(Win.current == "post")
    end
    if self.pop and self.pop:IsShown() then self.pop:Hide() end
    self:UpdateButton()
end

function SV:Toggle()
    if self.out then self:Dock() else self:PopOut() end
end

function SV:UpdateButton()
    local b = self.button
    if b and b.SetText then b:SetText(self.out and "DOCK POSTING" or "POSTING BESIDE") end
end

--- The header button, and the pop-out following the auction window.
function SV:HookWindow()
    local Win = A.Window
    local f = Win.frame
    if not f or self.hooked then return end
    self.hooked = true
    self.button = f:AddHeaderButton("POSTING BESIDE", 128, function() SV:Toggle() end, "Posting beside",
        "Pops the Posting page out into its own window beside the auction house, so you can snipe or browse and post at the same time. Click again (or its X) to put it back as a tab.")
    f:HookScript("OnShow", function()
        if A.CharDB().postOut then C_Timer.After(0, function() if f:IsShown() then SV:PopOut() end end) end
    end)
    f:HookScript("OnHide", function()
        if SV.out then SV:Dock(true) end   -- comes back out next visit
    end)
    self:UpdateButton()
end

-- The pages are built on first use; hang everything on once the window is.
hooksecurefunc(A.Window, "Build", function() SV:HookWindow() end)
hooksecurefunc(A.Window, "Select", function(_, key)
    local page = A.Window.pages.post
    if page and page.frame and not SV.attachedTo then
        SV.attachedTo = page.frame
        SV:AttachDrawer(page.frame)
    end
end)
