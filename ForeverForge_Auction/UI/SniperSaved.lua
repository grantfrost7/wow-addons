--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/SniperSaved.lua

    Saved searches for the Sniper: a drawer that slides out from the
    auction window's right edge while the Sniper tab is up (core's
    W:Drawer, the arrow tab on its edge). SAVE on a target keeps a copy
    here; click one to put it back in the target list. With six targets
    already in the list a click does nothing - CLEAR ALL or x some first.
    A search already in the list is marked IN LIST and isn't added twice.

    Saved for the whole account (alts snipe the same things):
        ForeverForgeAuctionDB.sniperSaved = { target, ... }   newest first

    Wrest's idea (10-08): groups of targets to swap in instead of editing
    the six over and over.

    Nothing here takes the mouse wheel while the sniper runs - the wheel
    buys then.

    EXPORT / IMPORT (Tantrim, 10-13: two accounts on two PCs): one string
    with your saved searches, the targets in your list and the skip list
    (core's F.Serialize). IMPORT only ever adds: targets and saved searches
    land here in the drawer (a running sniper is never touched), ones you
    have already are skipped, skip-list items and words are merged.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local Sniper = A.Sniper

local SS = {}
A.SniperSaved = SS

local WIDTH, ROW_H = 300, 40

local function saved()
    local db = A.DB()
    db.sniperSaved = db.sniperSaved or {}
    return db.sniperSaved
end

local function keyOf(t) return A.SniperUI.Key(t) end

--- Is this target (or one just like it) saved?
function SS:Has(t)
    local k = keyOf(t)
    for _, s in ipairs(saved()) do
        if keyOf(s) == k then return true end
    end
    return false
end

--- Is one just like it in the target list now?
local function inList(t)
    local k = keyOf(t)
    for _, x in ipairs(Sniper.State().targets) do
        if keyOf(x) == k then return true end
    end
    return false
end

local function full()
    return #Sniper.State().targets >= A.SniperUI.MAX_TARGETS
end

--- Keep a copy of target `t` (newest first) and show the drawer.
function SS:Save(t)
    if self:Has(t) then A.Say("that search is already saved.") return end
    local copy = F.CopyTable(t)
    copy.on, copy.editing = nil, nil
    table.insert(saved(), 1, copy)
    if self.drawer and not self.drawer:IsOpen() then self.drawer:SetOpen(true) end
    if self.view then self.view:Refresh() end
end

--- Put saved search `i` in the target list - unless the list is full or
--- it's there already.
local function use(i)
    local s = saved()[i]
    if not s or full() or inList(s) then return end
    local t = F.CopyTable(s)
    t.on = true
    local list = Sniper.State().targets
    list[#list + 1] = t
    if Sniper.running then A.Say("added - it takes effect next time you press GO.") end
    if SS.view then SS.view:Refresh() end
end

--- Give saved search `i` a name of its own (blank = back to its
--- description). The name goes along when it's added to the targets.
local function rename(i)
    local s = saved()[i]
    if not (s and W.Prompt) then return end
    W:Prompt("Rename search", "A name for this saved search (blank: its description).\n\n"
        .. Sniper.Describe(s, true), s.label or "", "RENAME", function(v)
            v = type(v) == "string" and (v:gsub("^%s+", ""):gsub("%s+$", "")) or ""
            s.label = v ~= "" and v or nil
            if SS.view then SS.view:Refresh() end
            SS:Refresh()
        end, { maxLetters = 40 })
end

local function forget(i)
    local s = saved()[i]
    if not s then return end
    local function drop()
        for j, x in ipairs(saved()) do
            if x == s then table.remove(saved(), j) break end
        end
        if SS.view then SS.view:Refresh() end
    end
    if not W.Confirm then drop() return end
    W:Confirm("Forget the saved search " .. Sniper.Describe(s) .. "? A copy in your target list stays.", drop, nil,
        { title = "Forget this search?", yesText = "FORGET", noText = "CANCEL" })
end

------------------------------------------------------------------- Panel

-- Blizzard's metal is kept inside the panel (the drawer clips).
local function insideInsets()
    local mt, k = M.metrics, M.BLIZZARD_BORDER_SCALE or 0.6
    return { l = mt.l + math.ceil(8 * k), r = mt.r + math.ceil(2 * k),
             t = mt.t + mt.outset, b = mt.b + math.ceil(8 * k), outset = mt.outset }
end

-- Every frame under `f` that takes the mouse wheel (the list and its
-- scroll bar), found once.
local function wheelFrames(f, out)
    out = out or {}
    if f.GetScript and f:GetScript("OnMouseWheel") then out[#out + 1] = f end
    for _, c in ipairs({ f:GetChildren() }) do wheelFrames(c, out) end
    return out
end

function SS:Build(host)
    local BLIZZ = M:IsBlizzard()
    local panel = F.NewFrame("Frame", nil, host)
    panel:SetSize(WIDTH, 400)
    panel:Hide()   -- shown in the drawer
    M:CreatePanel(panel, "window", nil, nil, { inside = true })
    panel:EnableMouse(true)
    self.panel = panel

    local ins = BLIZZ and insideInsets()
    local L, R, T, B = 12, 12, 12, 12
    if BLIZZ then
        L, R, T, B = ins.l + 4, ins.r + 6, ins.t + 6, ins.b + 4
        local t = M:WindowTitle(panel, "Saved Searches")
        t:ClearAllPoints()
        t:SetPoint("TOP", panel, "TOP", 0, -(ins.outset + 1))
        t:SetPoint("LEFT", panel, "LEFT", 30, 0)
        t:SetPoint("RIGHT", panel, "RIGHT", -30, 0)
    else
        local title = M:Label(panel, "SAVED SEARCHES", "display", 11, M.color.accent)
        title:SetPoint("TOPLEFT", panel, "TOPLEFT", L + 2, -T)
    end
    local count = M:Label(panel, "", "mono", 10, M.color.textDim)
    count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -R, -T)
    self.count = count

    -- EXPORT / IMPORT along the bottom.
    local exp = W:Button(panel, "EXPORT", "ghost", 84, 22)
    exp:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", L, B)
    exp:SetScript("OnClick", function() SS:ShowExport() end)
    W.AttachTooltip(exp, "Export", "Your saved searches, targets and skip list as one string, to paste into IMPORT on another account or PC.")
    local imp = W:Button(panel, "IMPORT", "ghost", 84, 22)
    imp:SetPoint("LEFT", exp, "RIGHT", 6, 0)
    imp:SetScript("OnClick", function() SS:ShowImport() end)
    W.AttachTooltip(imp, "Import", "Paste a string from EXPORT. Its searches are added here and its skip list merged - nothing is removed.")
    self.exportBtn, self.importBtn = exp, imp

    local hint = M:Label(panel, "", "body", 11, M.color.textMuted)
    hint:SetPoint("BOTTOMLEFT", exp, "TOPLEFT", 0, 8)
    hint:SetPoint("RIGHT", panel, "RIGHT", -R, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(true)
    self.hint = hint

    local list = W:VirtualList(panel, {
        rowHeight = Kit.Sz(ROW_H), panel = true, stripe = true,
        build = function(row)
            row.x = W:Button(row, "\195\151", "danger", 22, 20)
            row.x:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.x:SetScript("OnClick", function() forget(row.index) end)
            W.AttachTooltip(row.x, "Forget", "Removes this saved search. A copy in your target list stays.")
            row.ren = W:Button(row, "RENAME", "ghost", 58, 20)
            row.ren:SetPoint("RIGHT", row.x, "LEFT", -4, 0)
            if row.ren.label then M:ApplyFont(row.ren.label, "display", 9) end
            row.ren:SetScript("OnClick", function() rename(row.index) end)
            W.AttachTooltip(row.ren, "Rename", "Give this search a name of its own, to find it faster. Blank puts its description back.")
            row.tag = Kit.Label(row, "", "mono", 9, M.color.textDim)
            row.tag:SetPoint("TOPRIGHT", row.ren, "TOPLEFT", -6, 2)
            row.desc = Kit.Label(row, "", "body", 12, M.color.text)
            row.desc:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -5)
            row.desc:SetPoint("RIGHT", row.tag, "LEFT", -4, 0)
            row.desc:SetJustifyH("LEFT")
            row.desc:SetWordWrap(false)
            row.sum = Kit.Label(row, "", "body", 11, M.color.textDim)
            row.sum:SetPoint("TOPLEFT", row.desc, "BOTTOMLEFT", 0, -3)
            row.sum:SetPoint("RIGHT", row.ren, "LEFT", -4, 0)
            row.sum:SetJustifyH("LEFT")
            row.sum:SetWordWrap(false)
        end,
        update = function(row, s, i)
            row.index = i
            local here = inList(s)
            row.desc:SetText(Sniper.Describe(s))
            row.sum:SetText(A.SniperUI.Summary(s))
            row.tag:SetText(here and "IN LIST" or "")
            row:SetAlpha((here or full()) and 0.55 or 1)
        end,
        click = function(row, s, button)
            if button == "LeftButton" then use(row.index) end
        end,
        enter = function(row, s)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(Sniper.Describe(s), 1, 1, 1, 1, true)
            if s.label then GameTooltip:AddLine(Sniper.Describe(s, true), 0.8, 0.8, 0.8, true) end
            GameTooltip:AddLine(A.SniperUI.Summary(s), 1, 1, 1, true)
            local why = inList(s) and "It's in your target list already."
                or full() and "Your target list is full - CLEAR ALL or remove one first."
                or "Click: add it to your targets."
            Kit.TipLine(why, "tipHint", true)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", panel, "TOPLEFT", L - 4, -(T + 20))
    list:SetPoint("RIGHT", panel, "RIGHT", -(R - 4), 0)
    list:SetPoint("BOTTOM", hint, "TOP", 0, 8)
    self.list = list

    local empty = M:Label(list, "Nothing saved yet. SAVE on a target keeps a copy here.", "body", 12, M.color.textFaint)
    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 10, -10)
    empty:SetPoint("RIGHT", list, "RIGHT", -10, 0)
    empty:SetJustifyH("LEFT")
    empty:SetWordWrap(true)
    self.empty = empty

    self.wheel = wheelFrames(list)
    return panel
end

--- Redraw the list, the count and the hint. While the sniper runs nothing
--- here takes the wheel.
function SS:Refresh()
    if not self.list then return end
    local all = saved()
    self.list:SetItems(all, true)
    self.empty:SetShown(#all == 0)
    self.count:SetText(#all > 0 and (#all .. " saved") or "")
    local n = #Sniper.State().targets
    self.hint:SetText(full()
        and (A.ccRole("amber") .. "Target list full (" .. n .. ").|r CLEAR ALL or remove one to add more.")
        or ("Click one to add it to your targets (" .. n .. " of " .. A.SniperUI.MAX_TARGETS .. ")."))
    for _, f in ipairs(self.wheel or {}) do f:EnableMouseWheel(not Sniper.WheelTaken()) end
end
-- GO, STOP or Watch only switched while the list is up: its wheel follows
-- (Parzival 11-17: Watch only never takes it).
A:On("SNIPER_CHANGED", function()
    if SS.list and SS.list:IsVisible() then
        for _, f in ipairs(SS.wheel or {}) do f:EnableMouseWheel(not Sniper.WheelTaken()) end
    end
end)

---------------------------------------------------------- Export / import

local function plain(t)
    local c = F.CopyTable(t)
    c.on, c.editing = nil, nil
    return c
end

--- One string: saved searches, the current targets, the skip list.
function SS:ExportString()
    local data = { saved = {}, targets = {}, skip = { ids = {}, words = {} } }
    for _, t in ipairs(saved()) do data.saved[#data.saved + 1] = plain(t) end
    for _, t in ipairs(Sniper.State().targets) do data.targets[#data.targets + 1] = plain(t) end
    local sk = A.DB().sniperSkip or {}
    for id in pairs(sk.ids or {}) do data.skip.ids[#data.skip.ids + 1] = tonumber(id) end
    table.sort(data.skip.ids)
    for _, w in ipairs(sk.words or {}) do data.skip.words[#data.skip.words + 1] = w end
    return F.Serialize.Encode(data, { kind = "sniper", who = (UnitName and UnitName("player")) or "?" })
end

local function ordered(t)
    -- A list read back from a string: numbered keys, in order.
    local out = {}
    if type(t) ~= "table" then return out end
    local keys = {}
    for k in pairs(t) do if type(k) == "number" then keys[#keys + 1] = k end end
    table.sort(keys)
    for _, k in ipairs(keys) do out[#out + 1] = t[k] end
    return out
end

--- Add what a string holds. -> searches added, skip entries added | nil, why
function SS:Import(text)
    local data, meta = F.Serialize.Decode(text)
    if not data then return nil, meta end
    if type(meta) ~= "table" or meta.kind ~= "sniper" then
        return nil, "That isn't a sniper list - EXPORT one in the Saved Searches drawer."
    end
    local added = 0
    local list = saved()
    for _, group in ipairs({ ordered(data.targets), ordered(data.saved) }) do
        for _, t in ipairs(group) do
            if type(t) == "table" and not self:Has(t) then
                t.on, t.editing = nil, nil
                list[#list + 1] = t
                added = added + 1
            end
        end
    end
    local skipped = 0
    local sk = type(data.skip) == "table" and data.skip or {}
    for _, id in ipairs(ordered(sk.ids)) do
        id = tonumber(id)
        local db = A.DB()
        db.sniperSkip = db.sniperSkip or {}
        db.sniperSkip.ids = db.sniperSkip.ids or {}
        if id and not db.sniperSkip.ids[id] then
            A.Skip:AddID(id)
            skipped = skipped + 1
        end
    end
    for _, w in ipairs(ordered(sk.words)) do
        if type(w) == "string" and A.Skip:AddWords(w) then skipped = skipped + 1 end
    end
    if self.view and self.view.Refresh then self.view:Refresh() end
    self:Refresh()
    return added, skipped
end

function SS:ShowExport()
    local text = self:ExportString()
    local d = W:Dialog({
        title = "Export sniper lists",
        text = "Copy this (Ctrl+C) and paste it into IMPORT on your other account. It holds your saved searches, your targets and your skip list.",
        input = { default = text, maxLetters = 0 },
        buttons = { { "DONE", "primary", function() end } },
        noCancel = true,
        owner = A.Window.frame,
    })
    local box = d and d.box and (d.box.editBox or d.box)
    if box and box.HighlightText then
        box:SetFocus()
        box:HighlightText()
    end
end

function SS:ShowImport()
    W:Dialog({
        title = "Import sniper lists",
        text = "Paste a string from EXPORT on your other account. Its searches are added here (ones you have are skipped) and its skip list is merged. Nothing is removed.",
        input = { default = "", maxLetters = 0 },
        buttons = { { "IMPORT", "primary", function(value)
            local added, skipped = self:Import(value)
            if not added then
                A.Say(skipped or "couldn't read that.")
                return
            end
            A.Say(string.format("added %d saved search%s and %d skip-list entr%s.", added, added == 1 and "" or "es",
                skipped, skipped == 1 and "y" or "ies"))
            if added > 0 and self.drawer and not self.drawer:IsOpen() then self.drawer:SetOpen(true) end
        end } },
        owner = A.Window.frame,
    })
end

--- Hang the drawer on the auction window: its tab shows only while the
--- Sniper tab (`page`) is up.
function SS:Attach(view, page)
    self.view = view
    view.saved = self
    if not (W.Drawer and W.VirtualList and A.Window.frame) then return end
    local host = A.Window.frame
    local panel = self:Build(host)
    self.drawer = W:Drawer(host, {
        content = panel, width = WIDTH,
        x = M:IsBlizzard() and 1 or -1, top = 64, bottom = 16,
        tabHeight = 70,
        get = function() return A.CharDB().sniperSavedOpen end,
        set = function(open) A.CharDB().sniperSavedOpen = open and true or false end,
        default = true,
        tip = function(d) return d:IsOpen() and "Hide saved searches" or "Saved searches" end,
        tipBody = "Searches you kept with SAVE on a target. Click one to put it in your targets.",
    })
    page:HookScript("OnShow", function() self.drawer:Attach(); self:Refresh() end)
    page:HookScript("OnHide", function() self.drawer:Detach() end)
    if page:IsVisible() then self.drawer:Attach() end
    self:Refresh()
end

-- The window's size setting: the drawer beside it follows.
hooksecurefunc(A.Window, "ApplyScale", function()
    if SS.drawer then SS.drawer:Rescale() end
end)
