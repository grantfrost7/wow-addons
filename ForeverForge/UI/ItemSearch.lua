--[[---------------------------------------------------------------------------
    ForeverForge - UI/ItemSearch.lua

    W:ItemSearch(parent, opts): find ANY item in the game by name and hold
    it ready to drag. Type a few letters and a list of matching items drops
    down (icon, name in its quality color); pick one by clicking it, with
    the arrow keys and Enter, or with Tab (the top match). Typing a whole
    item name shows it in the slot straight away (and Enter keeps it);
    typing on past it ("Heavy Leather" -> "Heavy Leather Ball") lets it go
    again. Shift-clicking an item in your bags while the box has the cursor,
    or dropping one on the box or the slot, picks it too.

    The picked item sits in a slot under the box: drag it onto anything
    that takes items from the cursor (a Bags category, a drop zone), hover
    it for the game's tooltip, Shift-click it to link it in chat. With
    opts.categories a SEND TO button files it straight into one.

    The names come from F.ItemIndex (Core/ItemIndex.lua - every item in WoW
    Forever), which is only split the first time someone types.

        local s = W:ItemSearch(parent, {
            width = 300,
            placeholder = "Find any item",
            rows = 8,                        -- matches in the list
            onSelect = function(id) end,     -- an item was picked (not on each
                                             -- keystroke: once it's settled)
            categories = { { key = "ore", name = "Ore" } }  -- or function(id)
            onAssign = function(id, key) end -- SEND TO picked one
        })

    A category: key, name, and optionally icon, color, textColor, meta
    (small grey text on the right), disabled (greyed out), alt = true (an
    Alts category: greyed out with "Can't be mailed" for an item that binds
    when picked up or is a quest item).
        s:GetItem()  s:SetItem(id, silent)  s:Clear()  s:Focus()
        s:SetText(t) (as if typed)  s:Results()  s:Pick(i)  s:ListShown()
        s:SetCategories(list)

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local M = F.Media
local W = F.Widgets

local unpackColor = M.unpackColor
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-------------------------------------------------------------------- Helpers

local function iconOf(id)
    local get = C_Item and C_Item.GetItemIconByID
    if get then
        local ok, icon = pcall(get, id)
        if ok and icon then return icon end
    end
    return QUESTION
end

local function qualityColor(q)
    return M.quality[q or 1] or M.quality[1]
end

--- Put the item on the cursor, as if it were picked up from the bags, so
--- any drop target that takes items from the cursor gets it.
local function pickup(id)
    local fn = (C_Item and C_Item.PickupItem) or PickupItem
    if fn and id then pcall(fn, id) end
end

--- The item on the cursor (dragged from the bags or another list), or nil.
local function cursorItem()
    if not GetCursorInfo then return nil end
    local kind, id = GetCursorInfo()
    if kind == "item" and id then return tonumber(id) end
    return nil
end

--- The game's link for an item (only once it's cached), else nil.
local function linkOf(id)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, _, link = pcall(C_Item.GetItemInfo, id)
    return ok and link or nil
end

-- Ask the server for the item's details now, so its tooltip, link and
-- name are ready by the time someone hovers or drops it.
local function warm(id)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

--- What we know about an item that may not be in the index (a newer
--- patch): its name and quality from the game, if it has them.
local function describe(id)
    local IX = F.ItemIndex
    local name = IX and IX.Name and IX:Name(id)
    local q = IX and IX.Quality and IX:Quality(id)
    if not name and C_Item and C_Item.GetItemInfo then
        local ok, n, _, gq = pcall(C_Item.GetItemInfo, id)
        if ok and n then name, q = n, gq end
    end
    return name, q
end

-- How the typed text is compared with names ("  LINEN   cloth " = "linen cloth").
local function norm(t)
    t = (t or ""):lower():gsub("^%s*%[", ""):gsub("%]%s*$", ""):gsub("%s+", " ")
    return (t:gsub("^ ", ""):gsub(" $", ""))
end

-- A short note on the right of a match: what kind of item and its level.
local function metaFor(id)
    local IX = F.ItemIndex
    local info = IX and IX.Info and IX:Info(id)
    if not info then return nil end
    local kind
    -- Class 0 is Consumable (potions, food, bandages), so it counts too.
    if C_Item and C_Item.GetItemSubClassInfo and info.classID then
        local ok, n = pcall(C_Item.GetItemSubClassInfo, info.classID, info.subclassID or 0)
        if ok and type(n) == "string" and n ~= "" then kind = n end
    end
    local lv = (info.reqLevel or 0) > 1 and ("lv " .. info.reqLevel) or nil
    if kind and lv then return kind .. "  " .. lv end
    return kind or lv
end

--- Can't go in the mail: binds when picked up (1) or a quest item (4).
local function unmailable(id)
    local IX = F.ItemIndex
    local info = IX and IX.Info and IX:Info(id)
    local b = info and info.bonding
    return b == 1 or b == 4
end

---------------------------------------------------- Shift-clicked links

-- A Shift-click on an item in the bags (or a chat link) goes to the
-- game's InsertLink, which only fills chat, the macro box and a few of
-- Blizzard's own boxes. Watching it lets the search box that has the
-- cursor take the item too. Every live widget is kept here (weakly).
local live = setmetatable({}, { __mode = "k" })
local lastLink, lastLinkAt

local function onInsertLink(text)
    if type(text) ~= "string" then return end
    local id = tonumber(text:match("|Hitem:(%d+)") or text:match("^item:(%d+)"))
    if not id then return end
    -- The same click can reach both names for the function: once is enough.
    local now = GetTime and GetTime() or 0
    if text == lastLink and lastLinkAt == now then return end
    lastLink, lastLinkAt = text, now
    for holder in pairs(live) do
        local edit = holder.editBox
        if edit and edit:HasFocus() and holder:IsVisible() then
            holder:SetItem(id)
            return
        end
    end
end

local linkHooked = false
local function hookLinks()
    if linkHooked or not hooksecurefunc then return end
    local util = _G.ChatFrameUtil
    if util and type(util.InsertLink) == "function" then
        hooksecurefunc(util, "InsertLink", onInsertLink)
        linkHooked = true
    end
    -- The old name: on this client the same function kept under a second
    -- name, so callers of either are covered (the time check above stops
    -- one click counting twice).
    local old = _G.ChatEdit_InsertLink
    if type(old) == "function" and not (linkHooked and old == util.InsertLink) then
        hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
        linkHooked = true
    end
end

------------------------------------------------------------------ The list

local ROW_H_FORGE, ROW_H_BLIZZ = 26, 22

local function buildList(owner)
    local blizz = M:IsBlizzard()
    local list = F.NewFrame("Frame", nil, UIParent)
    list:SetFrameStrata("FULLSCREEN_DIALOG")
    if list.SetToplevel then list:SetToplevel(true) end
    if list.SetClampedToScreen then list:SetClampedToScreen(true) end
    list:EnableMouse(true)
    -- The suite's menu look (Blizzard: the game's dropdown menu).
    M:CreatePanel(list, "menu")
    list.rowH = blizz and ROW_H_BLIZZ or ROW_H_FORGE
    list.rows = {}
    list:Hide()

    list.empty = M:Label(list, "No item has that in its name.", "body", 12, M.color.textFaint)
    list.empty:SetPoint("LEFT", list, "LEFT", 12, 0)
    list.empty:Hide()

    function list:Row(i)
        local row = self.rows[i]
        if row then return row end
        row = F.NewFrame("Button", nil, self)
        row:SetHeight(self.rowH)
        row:SetPoint("TOPLEFT", self, "TOPLEFT", 4, -4 - (i - 1) * self.rowH)
        row:SetPoint("TOPRIGHT", self, "TOPRIGHT", -4, -4 - (i - 1) * self.rowH)
        row:RegisterForClicks("LeftButtonUp")

        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints(row)
        row.hl:SetTexture(M.texture.blank)
        row.hl:SetVertexColor(unpackColor(M.color.blueSoft))
        M:RowHighlight(row.hl)
        row.hl:Hide()

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(self.rowH - 6, self.rowH - 6)
        row.icon:SetPoint("LEFT", row, "LEFT", 5, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

        row.meta = M:Label(row, "", "mono", 10, M.color.textFaint)
        row.meta:SetPoint("RIGHT", row, "RIGHT", -6, 0)

        row.text = M:Label(row, "", "body", 12, M.color.text)
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", row.meta, "LEFT", -6, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)

        row:SetScript("OnEnter", function(r)
            owner:fgHighlight(r.index, true)
            if r.id and GameTooltip.SetItemByID then
                GameTooltip:SetOwner(self, "ANCHOR_NONE")
                GameTooltip:ClearAllPoints()
                GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 4, 0)
                pcall(GameTooltip.SetItemByID, GameTooltip, r.id)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(r) owner:Pick(r.index) end)
        self.rows[i] = row
        return row
    end

    return list
end

------------------------------------------------------------------ The widget

--- A search box for any item in the game, its match list and a drag slot
--- for the item picked. See the file header for opts and methods.
function W:ItemSearch(parent, opts)
    opts = opts or {}
    local blizz = M:IsBlizzard()
    local maxRows = opts.rows or 8
    local width = opts.width or 300

    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetWidth(width)

    local current           -- the picked item id
    local typedPick = false -- current came from typing its whole name: not
                            -- settled yet (typing on lets it go; Enter, Tab
                            -- or leaving the box settles it)
    local results = {}      -- the matches in the list
    local sel = 0           -- the highlighted match
    local moved = false     -- the player moved the highlight (arrows, mouse)
    local quiet = false     -- true while we set the box's text ourselves
    local categories = opts.categories

    -- The box: the suite's search box, with our own keys.
    local box
    box = W:SearchBox(holder, {
        placeholder = opts.placeholder or "Find any item",
        onChange = function(text)
            if quiet then return end
            holder:fgTyped(text)
        end,
        onEnter = function()
            holder:fgChoose()
            box.editBox:ClearFocus()
        end,
    })
    box:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    box:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, 0)
    local edit = box.editBox
    holder.box, holder.editBox = box, edit

    -- The slot the picked item sits in, and its name beside it.
    local SLOT = blizz and 37 or 36
    local slot = F.NewFrame("Button", nil, holder)
    slot:SetSize(SLOT, SLOT)
    slot:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -6)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:RegisterForDrag("LeftButton")
    slot.bg = slot:CreateTexture(nil, "BACKGROUND")
    slot.bg:SetAllPoints(slot)
    M:SlotBackground(slot.bg)
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetAllPoints(slot)
    slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    slot.icon:Hide()
    slot.hover = slot:CreateTexture(nil, "OVERLAY", nil, 3)
    slot.hover:SetAllPoints(slot)
    if blizz then
        slot.hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        slot.hover:SetBlendMode("ADD")
    else
        slot.hover:SetTexture(M.texture.blank)
        slot.hover:SetVertexColor(1, 1, 1, 0.15)
    end
    slot.hover:Hide()
    holder.slot = slot

    -- SEND TO: only with categories to send to.
    local send
    if opts.categories or opts.onAssign then
        local bh = blizz and 24 or 26
        send = W:Button(holder, "SEND TO", "ghost", 92, bh)
        send:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -((box:GetHeight() or 32) + 6 + (SLOT - bh) / 2))
        holder.send = send
    end

    local name = M:Label(holder, "", "body", 13, M.color.text)
    name:SetPoint("TOPLEFT", slot, "TOPRIGHT", 8, -3)
    name:SetPoint("RIGHT", send or holder, send and "LEFT" or "RIGHT", -8, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    local hint = M:Label(holder, "", "body", 11, M.color.textFaint)
    hint:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    hint:SetPoint("RIGHT", name, "RIGHT", 0, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    holder.nameText, holder.hintText = name, hint

    holder:SetHeight((box:GetHeight() or 32) + 6 + SLOT)

    local list = buildList(holder)
    holder.list = list

    ------------------------------------------------------------ the list

    local function hideList()
        if list:IsShown() then list:Hide() end
        if GameTooltip:IsOwned(list) then GameTooltip:Hide() end
    end

    --- Highlight match `i`. byPlayer: the arrows or the mouse moved it (so
    --- Enter takes it over a whole name typed).
    function holder:fgHighlight(i, byPlayer)
        sel = i or 0
        if byPlayer then moved = true end
        for j, row in ipairs(list.rows) do
            row.hl:SetShown(j == sel and row:IsShown())
        end
    end

    local function showList()
        local rowH = list.rowH
        local n = #results
        -- Same size as the box, at the box's scale (a settings page may be
        -- scaled down), and over everything.
        local ps = UIParent:GetEffectiveScale() or 1
        local hs = holder:GetEffectiveScale() or 1
        list:SetScale((ps > 0 and hs > 0) and hs / ps or 1)
        list:SetWidth(box:GetWidth() > 0 and box:GetWidth() or width)
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2)
        list:SetHeight(math.max(1, n) * rowH + 8)
        for i = 1, math.max(n, #list.rows) do
            local r = results[i]
            if r then
                local row = list:Row(i)
                row.index, row.id = i, r.id
                row.icon:SetTexture(iconOf(r.id))
                row.text:SetText(r.name)
                row.text:SetTextColor(unpackColor(qualityColor(r.quality)))
                row.meta:SetText(metaFor(r.id) or "")
                row:Show()
            elseif list.rows[i] then
                list.rows[i]:Hide()
                list.rows[i].id = nil
            end
        end
        list.empty:SetShown(n == 0)
        list:Show()
        holder:fgHighlight(n > 0 and math.min(math.max(sel, 1), n) or 0)
    end

    --- The text changed under the player's fingers: new matches, and a
    --- whole name shows its item in the slot straight away (a link, from a
    --- paste or a Shift-click, picks it outright).
    function holder:fgTyped(text)
        if text:find("|Hitem:") then
            local id = tonumber(text:match("|Hitem:(%d+)"))
            if id then holder:SetItem(id) end
            hideList()
            return
        end
        local q = norm(text)
        moved = false
        if q == "" then
            results = {}
            sel = 0
            hideList()
            if typedPick then self:fgSet(nil, true, true) end
            return
        end
        local IX = F.ItemIndex
        results = (IX and IX.Search) and IX:Search(text, maxRows) or {}
        sel = #results > 0 and 1 or 0
        showList()
        -- A name typed on past ("Heavy Leather" -> "Heavy Leather Ball"):
        -- the item it matched a letter ago isn't the one meant any more.
        if typedPick and current then
            local n = describe(current)
            if not n or norm(n) ~= q then self:fgSet(nil, true, true) end
        end
        self:fgExact(false)
    end

    --- Pick the item whose name is exactly what was typed, if one is.
    --- final: Enter or Tab (the top match is the fallback then, and the
    --- pick is settled: opts.onSelect hears of it). Not final: while
    --- typing, it only shows in the slot until it's settled.
    function holder:fgExact(final)
        local q = norm(edit:GetText())
        if q == "" then return false end
        local id
        for _, r in ipairs(results) do
            if r.name:lower() == q then
                id = r.id
                break
            end
        end
        if not id then
            local IX = F.ItemIndex
            id = IX and IX.NameToID and IX:NameToID(q)
        end
        if id then
            if final then
                hideList()
                -- Already settled on it: only the box's text is tidied.
                self:fgSet(id, current == id and not typedPick, false)
            elseif current ~= id then
                self:fgSet(id, true, true)
            end
            return true
        end
        if final and results[1] then
            self:Pick(1)
            return true
        end
        return false
    end

    --- Enter / Tab: the match the player moved the highlight to, else a
    --- whole name typed, else the top match.
    function holder:fgChoose()
        if moved and sel > 0 and results[sel] then
            self:Pick(sel)
        else
            self:fgExact(true)
        end
    end

    --- Pick match `i` of the list.
    function holder:Pick(i)
        local r = results[i]
        if not r then return end
        hideList()
        self:SetItem(r.id)
    end

    function holder:Results() return results end
    function holder:ListShown() return list:IsShown() end
    function holder:Selected() return sel end

    ------------------------------------------------------------ keys

    edit:SetScript("OnTabPressed", function()
        if #results > 0 or typedPick then holder:fgChoose() end
    end)
    edit:SetScript("OnArrowPressed", function(_, key)
        if not list:IsShown() or #results == 0 then return end
        if key == "DOWN" then
            holder:fgHighlight(sel >= #results and 1 or sel + 1, true)
        elseif key == "UP" then
            holder:fgHighlight(sel <= 1 and #results or sel - 1, true)
        end
    end)
    -- Escape: the list goes first, then the text.
    edit:SetScript("OnEscapePressed", function(self)
        if list:IsShown() then
            hideList()
            return
        end
        self:SetText("")
        self:ClearFocus()
    end)
    -- The box let go of the cursor: once a click on a match has landed,
    -- close the list and settle a whole name typed. While the pointer is
    -- still on the list (pressed on a row and dragged off, or on its
    -- edge), look again shortly, until it leaves or the box is back.
    local function focusGone()
        if edit:HasFocus() then return end
        if list:IsShown() and list:IsMouseOver() then
            C_Timer.After(0.2, focusGone)
            return
        end
        hideList()
        if typedPick and current then holder:fgSet(current, false, false) end
    end
    holder.fgFocusGone = focusGone
    edit:HookScript("OnEditFocusLost", function()
        C_Timer.After(0.2, focusGone)
    end)
    edit:HookScript("OnEditFocusGained", function()
        if norm(edit:GetText()) ~= "" and #results > 0 and (current == nil or typedPick) then showList() end
    end)
    -- An item dropped on the box picks it, as on the slot.
    edit:SetScript("OnReceiveDrag", function()
        local id = cursorItem()
        if id then
            ClearCursor()
            holder:SetItem(id)
        end
    end)

    ------------------------------------------------------------ the slot

    local function paintSlot()
        if current then
            local n, q = describe(current)
            slot.icon:SetTexture(iconOf(current))
            slot.icon:Show()
            M:ApplyQualityBorder(slot, q or 1)
            name:SetText(n or ("Item " .. current))
            name:SetTextColor(unpackColor(qualityColor(q)))
            hint:SetText(opts.dragHint or "Drag it onto a category.")
        else
            slot.icon:Hide()
            M:ApplyQualityBorder(slot, nil)
            name:SetText("No item picked")
            name:SetTextColor(unpackColor(M.color.textDim))
            hint:SetText(opts.emptyHint or "Find one above, or drop one here from your bags.")
        end
        if send then send:SetEnabledState(current ~= nil) end
    end
    slot.icon:SetTexture(QUESTION)

    local function takeCursor()
        local id = cursorItem()
        if not id then return false end
        ClearCursor()
        holder:SetItem(id)
        return true
    end

    slot:SetScript("OnDragStart", function()
        if current then pickup(current) end
    end)
    slot:SetScript("OnReceiveDrag", takeCursor)
    slot:SetScript("OnClick", function(_, button)
        if takeCursor() then return end
        if not current then
            edit:SetFocus()
            return
        end
        if button == "RightButton" then
            holder:Clear()
            return
        end
        -- Shift-click: link it in chat (once the game has the item).
        if IsModifiedClick and IsModifiedClick() then
            local link = linkOf(current)
            if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
            return
        end
        -- A plain click picks it up, to click it down on a category.
        pickup(current)
    end)
    slot:SetScript("OnEnter", function(self)
        self.hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if current and GameTooltip.SetItemByID then
            pcall(GameTooltip.SetItemByID, GameTooltip, current)
            GameTooltip:AddLine(" ")
            M:TipLine(GameTooltip, "Drag it (or click it, then click) onto a category.", "tipHint", true)
            M:TipLine(GameTooltip, "Right-click: empty the slot.", "tipMuted", true)
        else
            GameTooltip:AddLine("Item", 1, 1, 1)
            M:TipLine(GameTooltip, "Type a name above, or drop an item here from your bags.", "tipBody", true)
        end
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function(self)
        self.hover:Hide()
        GameTooltip:Hide()
    end)

    ------------------------------------------------------------ SEND TO

    function holder:SetCategories(c)
        categories = c
    end

    if send then
        send:SetScript("OnClick", function(self)
            if not current then return end
            local id = current
            local list_ = categories
            -- A function gets the item, so it can grey out what can't take it.
            if type(list_) == "function" then list_ = list_(id) end
            local items = {}
            local noMail = unmailable(id)
            for _, c in ipairs(list_ or {}) do
                -- Alts categories take only what can be mailed.
                local blocked = c.alt and noMail
                items[#items + 1] = {
                    text = c.name or tostring(c.key), icon = c.icon, dotColor = c.color,
                    textColor = c.textColor,
                    meta = blocked and "Can't be mailed" or c.meta,
                    disabled = (blocked or c.disabled) and true or nil,
                    fn = function() if opts.onAssign then opts.onAssign(id, c.key) end end,
                }
            end
            if #items == 0 then
                items[1] = { text = "No categories of your own yet.", disabled = true }
            end
            local n = describe(id)
            W:Menu(self, items, { title = "Send to which category?", subtitle = n, width = 200 })
        end)
        W.AttachTooltip(send, "Send to a category",
            "Pick a category for this item. From now on, your bags sort it there.")
    end

    ------------------------------------------------------------ API

    function holder:GetItem() return current end

    --- Show `id` as the picked item (nil: none). silent: don't call
    --- opts.onSelect. keepText: leave the box as typed - a whole name typed
    --- shows its item while the cursor is still in the box, not settled
    --- until Enter, Tab or the box letting go.
    function holder:fgSet(id, silent, keepText)
        id = tonumber(id)
        current = id
        typedPick = (id ~= nil and keepText) and true or false
        if id then
            warm(id)
            local n = describe(id)
            if n and not keepText then
                quiet = true
                edit:SetText(n)
                if edit.SetCursorPosition then edit:SetCursorPosition(0) end
                quiet = false
            end
        end
        paintSlot()
        if id and not silent and opts.onSelect then opts.onSelect(id) end
    end

    function holder:SetItem(id, silent) self:fgSet(id, silent, false) end

    function holder:Clear()
        current, typedPick = nil, false
        results, sel, moved = {}, 0, false
        quiet = true
        box:SetText("")
        quiet = false
        hideList()
        paintSlot()
    end

    --- Put text in the box as if it was typed (and show its matches).
    function holder:SetText(t)
        quiet = true
        box:SetText(t or "")
        quiet = false
        self:fgTyped(t or "")
    end
    function holder:GetText() return edit:GetText() or "" end
    function holder:Focus() edit:SetFocus() end

    holder:SetScript("OnHide", hideList)
    paintSlot()
    -- A Shift-clicked item lands in whichever box has the cursor.
    live[holder] = true
    hookLinks()
    return holder
end
