--[[---------------------------------------------------------------------------
    ForeverForge - Vendor/Window.lua

    Our shop window: Blizzard's two-column item grid in the suite's look.

      Merchant tab   right-click buys one (one stack for things sold in
                     stacks), the AMOUNT button on the item you point at
                     opens the quantity window (shift-click still does
                     too), left-click or drag picks it up, ctrl-click
                     tries it on. The mouse wheel turns the pages.
      Buyback tab    the last 12 things you sold - click to buy back.
      Your alts      (2.0) recipes get a mark when an alt can learn them,
                     is too low yet or already knows them, and the
                     buyback marks what an alt wanted (Vendor/Core.lua,
                     "Your other characters"). Marks only: no clicks.
                     USABLE ONLY steps on to your focus alt and to any
                     of your characters (vendor.alts.usableBy).
      Footer         sell junk, repair (all / guild / one item), your gold.
      Selling        right-click in your bags as usual, or drop an item on
                     the window.

    Swapping with Blizzard's window: Blizzard's MerchantFrame closes the shop
    in its OnHide, so it can't be hidden while ours is up. It is shrunk to
    nothing and made invisible instead (as the Bags and Auction modules do),
    and put back when you switch or the shop closes - rescaled in place, so
    it comes back where Blizzard put it. Its "ForeverForge"
    button comes back to ours; ours has "WOW UI" to go there.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local V = F.Vendor
local M, W = F.Media, F.Widgets
local unpackColor = M.unpackColor
local call = V.call

local Window = { tab = "merchant", page = { merchant = 1, buyback = 1 } }
V.Window = Window

local PAD = 12
local TABS_H, PAGER_H, FOOTER_H = 36, 32, 78
local CELL_W, CELL_H, GAP_X, GAP_Y = 234, 52, 8, 6
local ICON = 40
local MAX_ROWS = 10
local WIDTH = PAD * 2 + CELL_W * 2 + GAP_X

local function rows()
    return math.max(4, math.min(MAX_ROWS, tonumber(V.Get("window.rows", 6)) or 6))
end

local function gridHeight(r) return r * CELL_H + (r - 1) * GAP_Y end

-- The USABLE ONLY button's words for each step of the filter.
local USABLE_LABEL = { me = "USABLE ONLY", focus = "USABLE: ALT", any = "USABLE: ANY" }

------------------------------------------------------------- Blizzard

-- While ours is up, Blizzard's window stays open (closing it ends the
-- visit) - invisible and parked off screen, at full size. It used to be
-- shrunk to 0.001 instead, but anything measured while shrunk came back
-- broken: tabs screen-wide, and pixel-perfect skins (EllesmereUI, which
-- sizes its borders from the window's scale) drew stripes 1000 times too
-- big with an empty item grid (holyjezus, 10-05). Blizzard's placement
-- code puts the window back on screen whenever panels move, so we note
-- where it wanted it and park it again; switching back restores that spot.
-- (The same as ForeverForge_Training's Swap.)
local blizzHidden = false
local blizzPoints, blizzClamped
local PARK_X, PARK_Y = -30000, 30000

local function pointsOf(frame)
    local out = {}
    for i = 1, frame:GetNumPoints() do
        local p, rel, rp, x, y = frame:GetPoint(i)
        out[i] = { p, rel, rp, x, y }
    end
    return out
end

local function park()
    local b = _G.MerchantFrame
    if not b or not blizzHidden then return end
    -- Where Blizzard (or the player) put it last, unless that's our spot.
    local x = b:GetNumPoints() > 0 and select(4, b:GetPoint(1))
    if x ~= PARK_X then blizzPoints = pointsOf(b) end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", PARK_X, PARK_Y)
end

local parkHooked = false
local function hookPlacement()
    if parkHooked then return end
    parkHooked = true
    local function repark() pcall(park) end
    if UpdateUIPanelPositions then hooksecurefunc("UpdateUIPanelPositions", repark) end
    local d = _G.FramePositionDelegate
    if d and d.UpdateUIPanelPositions then hooksecurefunc(d, "UpdateUIPanelPositions", repark) end
end

function Window:HideBlizzard()
    local b = _G.MerchantFrame
    if not b or blizzHidden then return end
    hookPlacement()
    blizzHidden = true
    blizzPoints = pointsOf(b)
    blizzClamped = b:IsClampedToScreen()
    b:SetClampedToScreen(false)
    b:SetAlpha(0)
    park()
    -- Blizzard places the window as it shows; park it again after.
    C_Timer.After(0, function() pcall(park) end)
end

function Window:ShowBlizzard()
    self:AttachToBlizzard()
    local b = _G.MerchantFrame
    if not b or not blizzHidden then return end
    blizzHidden = false
    b:ClearAllPoints()
    if blizzPoints and #blizzPoints > 0 then
        for _, pt in ipairs(blizzPoints) do b:SetPoint(pt[1], pt[2], pt[3], pt[4], pt[5]) end
    else
        b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
    end
    b:SetClampedToScreen(blizzClamped and true or false)
    b:SetAlpha(1)
    -- Blizzard sizes its Merchant / Buyback tabs from their text when they
    -- show. Shown while shrunk, text measures huge and a tab stretched
    -- across the whole screen; let them measure again at full size (now,
    -- and next frame once the text has re-laid out).
    local function fixTabs()
        if not b:IsShown() then return end
        for i = 1, (b.numTabs or 2) do
            local tab = _G["MerchantFrameTab" .. i]
            if tab and tab.OnShow then pcall(tab.OnShow, tab) end
        end
    end
    fixTabs()
    C_Timer.After(0, fixTabs)
end

--- A "ForeverForge" button under Blizzard's window, beside its tabs.
function Window:AttachToBlizzard()
    local b = _G.MerchantFrame
    if not b or self.backButton then return end
    local btn = W:Button(b, "ForeverForge", "primary", 130, 28)
    btn:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -6, -2)
    btn:SetFrameStrata(b:GetFrameStrata())
    btn:SetFrameLevel(b:GetFrameLevel() + 50)
    btn:SetScript("OnClick", function() Window:UseOurs() end)
    W.AttachTooltip(btn, "ForeverForge vendor window",
        "Switch to the ForeverForge shop window. It stays your shop window until you switch back (Core \194\187 Automations \194\187 Shop window).")
    self.backButton = btn
end

-- Switching sticks: the window you switch to is the one that opens next
-- time, so the buttons change Core > Automations > Shop window for you
-- (Walord, 10-04: it went back to ours every visit). "The one I used
-- last" is left as it is - it already remembers.
local function remember(which)
    V.Set("window.last", which)
    if V.Get("window.open", "ours") ~= "last" then V.Set("window.open", which) end
end
Window.Remember = remember

function Window:UseOurs()
    if not V.IsOpen() then return end
    remember("ours")
    self:HideBlizzard()
    self:Show()
end

function Window:UseBlizzard()
    remember("blizzard")
    self:Hide()
    self:ShowBlizzard()
end

------------------------------------------------------------- Position

-- Kept in the settings store (vendor.window.x / .y, the top-left corner in
-- screen units), so Carry my setup and the save scope cover it. The window
-- shell (W:Window, posFormat "topleft") reads and writes it; the scale is
-- vendor.window.scale, growing and shrinking from the top-left corner.

function Window:ResetPosition()
    if self.frame then
        self.frame:ResetPosition()
    else
        V.Set("window.x", nil)
        V.Set("window.y", nil)
    end
end

function Window:ApplyScale()
    if not self.frame then return end
    self.frame:ApplyScale()
    self.frame:ApplyPosition()
end

---------------------------------------------------------------- Selling

--- Sell whatever is on the cursor (dropped on the window).
local function sellCursor()
    if CursorHasItem and CursorHasItem() and V.IsOpen() then
        call(PickupMerchantItem, 0)
        return true
    end
end

---------------------------------------------------------------- Buying

local function confirmAbove()
    local v = V.Get("buy.confirmAbove", "150")
    if v == "never" then return nil end
    return (tonumber(v) or 150) * 10000
end

local function costLine(info, count)
    local parts = {}
    if (info.price or 0) > 0 then parts[#parts + 1] = V.Money(V.CostOf(info, count)) end
    for _, c in ipairs(V.ExtraCosts(info.index)) do
        parts[#parts + 1] = (c.value * count / info.stackCount) .. " |T" .. c.texture .. ":0:0:2:0|t"
    end
    return table.concat(parts, "  +  ")
end

--- Right-click: one (one stack of things sold in stacks).
function Window:BuyOne(index)
    local info = V.ItemInfo(index)
    if not info then return end
    -- "Not purchasable" is only a red tint, as on Blizzard's vendor: on this
    -- client it's false for items that buy fine (SkullCandyEdit 11-14: Fine
    -- Shortbow - "that can't be bought", Blizzard's window bought it). The
    -- server says no itself when it really can't be bought.
    local limit = confirmAbove()
    local expensive = limit and (info.price or 0) >= limit
    if expensive or info.hasExtendedCost then
        local what = (info.stackCount > 1 and (info.stackCount .. " x ") or "") .. (info.link or info.name or "?")
        V.Dialog:Confirm("Buy this?", what .. "\nfor " .. costLine(info, info.stackCount), "BUY", function()
            local now = V.ItemInfo(index)
            if now and now.itemID == info.itemID then BuyMerchantItem(index, info.stackCount) end
        end)
        return
    end
    BuyMerchantItem(index, info.stackCount)
end

------------------------------------------------------ AMOUNT on hover

-- The item under the mouse shows an AMOUNT button at its bottom right:
-- the quantity window in one click, where shift-click used to be the only
-- way in (shift-click still works, for old habits). One button shared by
-- every cell, like the LFG board's post buttons: it moves to the cell you
-- point at, and the price stops short of it. Moving onto it keeps it up,
-- as the cell is still under the mouse.
local amount   -- the shared button, made with the window

--- Where a cell's price stops: short of AMOUNT while it's on the cell,
--- else the edge. (The alt note only takes the room the price leaves, so
--- the price is never cut short for it.)
local function anchorPrice(cell)
    if amount and amount.cell == cell then
        cell.price:SetPoint("RIGHT", amount, "LEFT", -4, 0)
    else
        cell.price:SetPoint("RIGHT", cell, "RIGHT", -6, 0)
    end
end

--- Take AMOUNT off its cell: the alt note comes back (when it fits), and
--- the price runs to the cell's edge again.
local function hideAmount()
    local cell = amount and amount.cell
    if not cell then return end
    amount.cell = nil
    amount:Hide()
    if cell.note then cell.note:SetShown(cell.noteFits and true or false) end
    anchorPrice(cell)
end

--- Put AMOUNT on a merchant cell (not on buyback, nor on sold-out items).
local function showAmount(cell)
    if not amount then return end
    if Window.tab ~= "merchant" or not cell.index or cell.available == false then
        hideAmount()
        return
    end
    if amount.cell == cell then return end
    hideAmount()
    amount.cell = cell
    amount:ClearAllPoints()
    amount:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -5, 4)
    -- The alt note sits where AMOUNT goes; the tooltip says it all anyway.
    if cell.note then cell.note:Hide() end
    anchorPrice(cell)
    amount:Show()
end

---------------------------------------------------------------- Cells

-- Training's recipe block colors, in the skin's tooltip roles.
local ROLE_TIP = { muted = "tipMuted", warn = "tipWarn", white = "tipTitle", hint = "tipHint" }

--- The recipe block for your alts (VEND-01) under a shop item's tooltip -
--- unless ForeverForge Training draws its own (it does on every item
--- tooltip once its hook is in). Sets cell.fgRecipeKeyed when holding the
--- alt key shows more.
local function recipeTooltip(cell)
    cell.fgRecipeKeyed = nil
    if not (cell.itemID and cell.recipe) or GameTooltip.fgTrainingAltDrawn then return end
    local PA = V.ProfAlts and V.ProfAlts()
    if PA and PA.tipHooked then return end
    local A = F.Alts
    local expanded = A and A.KeyHeld and A:KeyHeld() or false
    local lines, keyed = V.RecipeLines(cell.itemID, expanded)
    if not lines then return end
    GameTooltip:AddLine(" ")
    for _, l in ipairs(lines) do
        local r, g, b
        if l[3] == "good" then
            r, g, b = M.color.green[1], M.color.green[2], M.color.green[3]
        else
            r, g, b = M:TipRGB(ROLE_TIP[l[3]] or "tipMuted")
        end
        if l[2] and l[2] ~= "" then
            local mr, mg, mb = M:TipRGB("tipMuted")
            GameTooltip:AddDoubleLine(l[1], l[2], r, g, b, mr, mg, mb)
        else
            GameTooltip:AddLine(l[1], r, g, b, true)
        end
    end
    cell.fgRecipeKeyed = keyed and true or nil
end

--- Sold, but one of your alts could use it (GAP-22): its line under the
--- buyback tooltip.
local function wantTooltip(cell)
    if not cell.wantKey then return end
    GameTooltip:AddLine(" ")
    M:TipLine(GameTooltip, V.WantText(cell.wantKey, cell.wantReason), "tipWarn", true)
end

local function onCellEnter(cell)
    if not cell.index then return end
    showAmount(cell)
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    if Window.tab == "merchant" then
        GameTooltip:SetMerchantItem(cell.index)
        recipeTooltip(cell)
        if GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
        GameTooltip:Show()
        if SetCursor then SetCursor(cell.canAfford and "BUY_CURSOR" or "BUY_ERROR_CURSOR") end
    else
        GameTooltip:SetBuybackItem(cell.index)
        wantTooltip(cell)
        GameTooltip:Show()
        if ShowBuybackSellCursor then call(ShowBuybackSellCursor, cell.index) end
    end
    M:SetPanelBorderColor(cell, M.color.accentDim)
end

local function onCellLeave(cell)
    GameTooltip:Hide()
    if ResetCursor then ResetCursor() end
    -- Onto its own AMOUNT button: the cell stays lit, the button stays up.
    if amount and amount.cell == cell and cell:IsMouseOver() then return end
    M:SetPanelBorderColor(cell, cell.edge or M.color.borderSubtle)
    if amount and amount.cell == cell then hideAmount() end
end

local function chatLink(link)
    local box = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if box and link then
        if ChatEdit_InsertLink then ChatEdit_InsertLink(link) else box:Insert(link) end
        return true
    end
end

-- Alt + right-click opens this window's settings (Core/QuickSettings.lua,
-- on its own mouse-down event): the same click must not also buy one or
-- buy something back.
local function quickSettingsClick(button)
    if button ~= "RightButton" or not IsAltKeyDown() or IsControlKeyDown() or IsShiftKeyDown() then return false end
    local Q = F.QuickSettings
    return Q and Q.Enabled and Q.Enabled() and true or false
end

local function onCellClick(cell, button)
    local index = cell.index
    if not index then return end
    if quickSettingsClick(button) then return end
    if Window.tab == "buyback" then
        if IsShiftKeyDown() and chatLink(call(GetBuybackItemLink, index)) then return end
        if IsModifiedClick and IsModifiedClick("DRESSUP") then
            local link = call(GetBuybackItemLink, index)
            if link and DressUpItemLink then DressUpItemLink(link) end
            return
        end
        BuybackItem(index)
        return
    end

    -- Merchant tab. Something on the cursor: sell it.
    if sellCursor() then return end
    local link = call(GetMerchantItemLink, index)
    if IsShiftKeyDown() then
        -- Linking into an open chat line wins; otherwise, how many?
        if chatLink(link) then return end
        V.Dialog:Quantity(index, cell)
        return
    end
    if IsModifiedClick and IsModifiedClick("DRESSUP") then
        if link and DressUpItemLink then DressUpItemLink(link) end
        return
    end
    if button == "RightButton" then
        Window:BuyOne(index)
    else
        call(PickupMerchantItem, index)
    end
end

local function makeCell(parent)
    local c = F.NewFrame("Button", nil, parent)
    c:SetSize(CELL_W, CELL_H)
    M:CreatePanel(c, "panel")
    c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    c:RegisterForDrag("LeftButton")

    local slot = F.NewFrame("Frame", nil, c)
    slot:SetSize(ICON, ICON)
    slot:SetPoint("LEFT", c, "LEFT", 6, 0)
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    c.slot = slot
    -- Blizzard: the game's empty item slot behind the icon.
    if M:IsBlizzard() then
        local bg = slot:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(slot)
        M:SlotBackground(bg)
    end

    c.count = M:Label(slot, "", "mono", 11, M.color.text, "OUTLINE")
    c.count:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -2, 3)
    c.count:SetDrawLayer("OVERLAY", 7)

    c.stock = M:Label(slot, "", "mono", 10, M.color.amber, "OUTLINE")
    c.stock:SetPoint("TOPLEFT", slot, "TOPLEFT", 2, -3)
    c.stock:SetDrawLayer("OVERLAY", 7)

    c.quest = slot:CreateTexture(nil, "OVERLAY", nil, 6)
    c.quest:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    c.quest:SetSize(14, 14)
    c.quest:SetPoint("TOPRIGHT", slot, "TOPRIGHT", 2, 2)
    c.quest:Hide()

    c.name = M:Label(c, "", "body", 12, M.color.text)
    c.name:SetPoint("TOPLEFT", slot, "TOPRIGHT", 8, 1)
    c.name:SetPoint("RIGHT", c, "RIGHT", -6, 0)
    c.name:SetJustifyH("LEFT")
    c.name:SetJustifyV("TOP")
    c.name:SetHeight(26)
    c.name:SetWordWrap(true)

    c.price = M:Label(c, "", "mono", 12, M.color.text)
    c.price:SetPoint("BOTTOMLEFT", slot, "BOTTOMRIGHT", 8, 1)
    c.price:SetPoint("RIGHT", c, "RIGHT", -6, 0)
    c.price:SetJustifyH("LEFT")
    c.price:SetWordWrap(false)

    -- Your alts (marks only, no mouse of their own): a recipe's badge at
    -- the icon's bottom left with a short note on the price line, and a
    -- dot in the corner for a sold item an alt wanted.
    c.markBg = slot:CreateTexture(nil, "OVERLAY", nil, 5)
    c.markBg:SetTexture(M.texture.blank)
    c.markBg:SetSize(16, 16)
    c.markBg:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 1, 1)
    c.markBg:Hide()
    c.mark = slot:CreateTexture(nil, "OVERLAY", nil, 6)
    c.mark:SetSize(14, 14)
    c.mark:SetPoint("CENTER", c.markBg, "CENTER", 0, 0)
    c.mark:Hide()

    c.note = M:Label(c, "", "body", 10, M.color.textMuted)
    c.note:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -6, 3)
    c.note:SetJustifyH("RIGHT")
    c.note:SetWordWrap(false)
    c.note:Hide()

    c.want = c:CreateTexture(nil, "OVERLAY", nil, 6)
    c.want:SetTexture(M.texture.circle)
    c.want:SetSize(10, 10)
    c.want:SetPoint("TOPRIGHT", c, "TOPRIGHT", -5, -5)
    c.want:Hide()

    c:SetScript("OnEnter", onCellEnter)
    c:SetScript("OnLeave", onCellLeave)
    c:SetScript("OnClick", onCellClick)
    c:SetScript("OnDragStart", function(self)
        if Window.tab == "merchant" and self.index then call(PickupMerchantItem, self.index) end
    end)
    c:SetScript("OnReceiveDrag", function() sellCursor() end)
    return c
end

--- The AMOUNT button (see "AMOUNT on hover" above). A left click opens the
--- quantity window for its cell; a right-click buys one and a modified
--- click links or tries it on, the same as anywhere else on the cell.
local function makeAmount(parent)
    local b = W:Button(parent, "AMOUNT", "ghost", 60, 18)
    M:ApplyFont(b.label, "display", 10)
    b:SetWidth(math.max(54, math.ceil((tonumber(b.label:GetStringWidth()) or 0) + 16)))
    -- Above every cell (they take the grid's level + 1).
    b:SetFrameLevel(parent:GetFrameLevel() + 10)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:Hide()
    b:HookScript("OnEnter", function(self)
        local cell = self.cell
        if not cell then return end
        M:SetPanelBorderColor(cell, M.color.accentDim)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Buy any amount", 1, 1, 1)
        GameTooltip:AddLine("Type how many - more than one stack is fine, it's bought in as many goes as it takes.",
            0.6, 0.7, 0.76, true)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function(self)
        GameTooltip:Hide()
        -- Off the button and off its cell too: the cell goes dark.
        local cell = self.cell
        if cell and not cell:IsMouseOver() then
            M:SetPanelBorderColor(cell, cell.edge or M.color.borderSubtle)
            hideAmount()
        end
    end)
    b:SetScript("OnClick", function(self, button)
        local cell = self.cell
        if not (cell and cell.index) then return end
        GameTooltip:Hide()
        if button == "RightButton" or IsShiftKeyDown() or IsControlKeyDown() then
            onCellClick(cell, button)
            return
        end
        if sellCursor() then return end
        V.Dialog:Quantity(cell.index, cell)
    end)
    b:SetScript("OnReceiveDrag", function() sellCursor() end)
    return b
end

-- Red = you can't use it, grey = none left. Made on first use: this file
-- runs before the skin is known, and M.rgb follows the skin.
local cellColors
local function cellColor(key)
    if not cellColors then
        cellColors = { red = M.rgb("2A1116"), redEdge = M.rgb("5A2530"), grey = M.rgb("0C1116") }
    end
    return cellColors[key]
end

-- A recipe mark's look: green book = an alt can learn it now, amber book
-- = an alt's skill is still too low, grey check = your alts know it.
local BOOK = "Interface\\Icons\\INV_Misc_Book_09"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local NOTE_MAX = 104
local NOTE_MIN = 30             -- less room than this after the price: no note
local PRICE_X = 6 + ICON + 8    -- where the price starts in its cell

local function markColor(state)
    if state == "can" then return M.color.green end
    if state == "low" then return M.color.amber end
    return M.color.textFaint
end

--- The alt marks of a cell: d.recipe (V.RecipeMark) on the merchant tab,
--- d.wantKey on the buyback tab. nil d clears them.
local function paintAlts(c, d)
    local mark = d and d.recipe
    c.recipe = mark
    c.itemID = d and d.itemID
    if mark then
        local color = markColor(mark.state)
        c.markBg:SetVertexColor(color[1], color[2], color[3], 0.95)
        c.mark:SetTexture(mark.state == "knows" and CHECK or BOOK)
        if mark.state == "knows" then
            c.mark:SetTexCoord(0, 1, 0, 1)
            c.mark:SetDesaturated(true)
        else
            c.mark:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            c.mark:SetDesaturated(false)
        end
        c.markBg:Show()
        c.mark:Show()
        -- The name in its class color, the words in the mark's.
        local hex = "|cff" .. M:Hex(color)
        if mark.state == "knows" then
            c.noteText = hex .. mark.text .. "|r"
        else
            local words = mark.state == "can" and " can learn" or ": too low"
            c.noteText = (string.gsub(mark.text, words, hex .. words .. "|r", 1))
        end
    else
        c.markBg:Hide()
        c.mark:Hide()
        c.noteText = nil
    end
    c.note:SetText(c.noteText or "")
    -- The note takes what the price leaves (the price is the cell's key
    -- fact); too little room and it stays off - the badge and the tooltip
    -- still say it.
    c.noteFits = nil
    if c.noteText then
        c.note:SetWidth(0)
        local w = tonumber(c.note:GetStringWidth()) or 0
        local priceW = tonumber(c.price:GetStringWidth()) or 0
        local room = math.floor(CELL_W - PRICE_X - priceW - 6 - 8)
        if room >= NOTE_MIN then
            c.note:SetWidth(math.max(1, math.min(NOTE_MAX, math.ceil(w) + 2, room)))
            c.noteFits = true
        end
    end
    c.note:SetShown(c.noteFits and not (amount and amount.cell == c) or false)

    c.wantKey, c.wantReason = d and d.wantKey, d and d.wantReason
    if c.wantKey then
        local color = V.AltColor(c.wantKey) or M.color.accent
        c.want:SetVertexColor(color[1], color[2], color[3], 1)
        c.want:Show()
        c.name:SetPoint("RIGHT", c, "RIGHT", -18, 0)
    else
        c.want:Hide()
        c.name:SetPoint("RIGHT", c, "RIGHT", -6, 0)
    end
    anchorPrice(c)
end

--- Paint a cell. `d` = { index, name, texture, quality, count, stock,
--- priceText, usable, available, canAfford, quest }; nil empties it.
--- (Colours go in raw: they are already the skin's.)
local function paint(c, d)
    if not d then
        c.index = nil
        paintAlts(c, nil)
        c.slot:Hide()
        c.name:SetText("")
        c.price:SetText("")
        c:EnableMouse(false)
        c:SetAlpha(0.35)
        c.edge = M.color.borderSubtle
        M:SetPanelFillColor(c, M.color.panelBottom, true)
        M:SetPanelBorderColor(c, c.edge, true)
        return
    end
    c.index = d.index
    c.canAfford = d.canAfford
    c.available = d.available
    c:EnableMouse(true)
    c:SetAlpha(1)
    c.slot:Show()
    c.slot.icon:SetTexture(d.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    M:ApplyQualityBorder(c.slot, d.quality, { thickness = 2 })
    c.count:SetText((d.count and d.count > 1) and d.count or "")
    c.stock:SetText((d.stock and d.stock >= 0) and ("(" .. d.stock .. ")") or "")
    c.quest:SetShown(d.quest and true or false)
    c.name:SetText(d.name or "")
    local qc = d.quality and M.quality[d.quality] or M.color.text
    c.name:SetTextColor(unpackColor(qc))
    c.price:SetText(d.priceText or "")
    c.price:SetTextColor(unpackColor(d.canAfford == false and M.color.danger or M.color.text))
    paintAlts(c, d)

    -- Blizzard's colours, in ours: red = you can't use it, grey = none left.
    if d.available == false then
        c.slot.icon:SetDesaturated(true)
        c.slot.icon:SetVertexColor(0.6, 0.6, 0.6)
        M:SetPanelFillColor(c, cellColor("grey"), true)
        c.edge = M.color.borderSubtle
    elseif d.usable == false then
        c.slot.icon:SetDesaturated(false)
        c.slot.icon:SetVertexColor(1, 0.3, 0.3)
        M:SetPanelFillColor(c, cellColor("red"), true)
        c.edge = cellColor("redEdge")
    else
        c.slot.icon:SetDesaturated(false)
        c.slot.icon:SetVertexColor(1, 1, 1)
        M:SetPanelFillColor(c, M.color.panelBottom, true)
        c.edge = M.color.borderSubtle
    end
    M:SetPanelBorderColor(c, c.edge, true)
end

----------------------------------------------------------------- Data

local function usableMode()
    if V.UsableMode then return V.UsableMode() end
    return V.Get("filter.usable", false) and "me" or nil
end

local function merchantList()
    local out = {}
    local mode = usableMode()
    -- Who the filter asks about: once for the whole list, not per item.
    local ctx = mode and mode ~= "me" and V.UsableContext and V.UsableContext(mode) or nil
    for i = 1, V.NumItems() do
        local info = V.ItemInfo(i)
        if info then
            local keep
            if not mode then keep = true
            elseif V.PassesUsable then keep = V.PassesUsable(info, mode, ctx)
            else keep = info.isUsable end
            if keep then out[#out + 1] = info end
        end
    end
    return out
end

local function merchantCell(info)
    local price = (info.price or 0) > 0 and V.Money(info.price) or ""
    if info.hasExtendedCost then
        local extra = {}
        for _, c in ipairs(V.ExtraCosts(info.index)) do
            extra[#extra + 1] = c.value .. " |T" .. c.texture .. ":0:0:2:0|t"
        end
        if #extra > 0 then
            price = (price ~= "" and (price .. " + ") or "") .. table.concat(extra, " ")
        end
    end
    if price == "" then price = V.Money(0) end
    return {
        index = info.index, name = info.name, texture = info.texture, quality = info.quality,
        count = info.stackCount, stock = info.numAvailable, priceText = price,
        usable = info.isPurchasable and info.isUsable ~= false,
        available = info.numAvailable ~= 0, canAfford = info.canAfford,
        quest = info.isQuestStartItem,
        itemID = info.itemID, recipe = V.RecipeMark and V.RecipeMark(info.itemID) or nil,
    }
end

local function buybackList()
    local out = {}
    local n = call(GetNumBuybackItems) or 0
    for i = 1, n do
        local name, texture, price, quantity, numAvailable, isUsable = call(GetBuybackItemInfo, i)
        if name or texture then
            local link = call(GetBuybackItemLink, i)
            local quality = link and select(3, call(C_Item.GetItemInfo, link)) or nil
            local wantKey, wantReason
            if link and V.AltWanted then wantKey, wantReason = V.AltWanted(link, i) end
            out[#out + 1] = {
                index = i, name = name, texture = texture, quality = quality,
                count = quantity, priceText = V.Money(price or 0),
                usable = isUsable ~= false, canAfford = (GetMoney() or 0) >= (price or 0),
                wantKey = wantKey, wantReason = wantReason,
            }
        end
    end
    return out
end

----------------------------------------------------------------- Build

function Window:Build()
    if self.frame then return self.frame end

    -- The suite's window shell (W:Window): the merchant's portrait, name
    -- and what's for sale in its title bar, with SETTINGS and WOW UI beside
    -- the close X (WoW Forever: the name in the metal title strip, the rest
    -- in the row under it). Placed and scaled from the core settings
    -- (vendor.window.x / .y / .scale). Escape is left to the game: it
    -- closes the shop, which closes ours.
    local blizz = M:IsBlizzard()
    local mt = M.metrics
    local f = W:Window({
        name = "ForeverForgeVendorFrame",
        width = WIDTH, height = 520,
        title = "Merchant",
        portrait = true,
        escClose = false,
        store = "core", key = "vendor.window",
        posFormat = "topleft",
        defaultPos = { 20, -104 },
        scaleKey = "vendor.window.scale",
        onClose = function()
            call(CloseMerchant)
            -- The game normally answers "shop closed"; if it doesn't (the
            -- shop already ended without saying so), ours closes anyway.
            C_Timer.After(0.3, function() if V.open then V.Closed() end end)
        end,
        -- Closing ours (other than a swap) closes the shop.
        onHide = function()
            hideAmount()
            V.Dialog:HideAll()
            if call(InRepairMode) then call(HideRepairCursor) end
            if not Window.swapping and V.IsOpen() then call(CloseMerchant) end
        end,
    })
    self.frame = f
    -- The round portrait the NPC's bust flies into (Core/Bust.lua).
    self.portrait = f.icon

    -- Right to left, left of the X.
    f:AddHeaderButton("WOW UI", 70, function() Window:UseBlizzard() end, "Blizzard's shop window",
        "Switch to Blizzard's window. It stays your shop window until you switch back with its ForeverForge button (Core \194\187 Automations \194\187 Shop window).")
    f:AddHeaderButton("SETTINGS", 80, function() F.Settings:Show("core", "autoQuest") end)

    -- Tabs: under the title bar (and the row under it, when it shows),
    -- PAD in from the window's edges.
    local insL, insR = blizz and mt.l or 0, blizz and mt.r or 0
    local tabs = F.NewFrame("Frame", nil, f)
    tabs:SetPoint("TOPLEFT", f.content, "TOPLEFT", PAD - insL, -6)
    tabs:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", -(PAD - insR), -6)
    tabs:SetHeight(TABS_H - 6)
    -- The suite's tab bar (W:Tabs): the picked tab lit in the skin's tab
    -- look. Fixed widths, so "BUYBACK (12)" fits without moving anything.
    self.tabs = W:Tabs(tabs, {
        { "merchant", "MERCHANT", 110 },
        { "buyback", "BUYBACK", 120 },
    }, function(key) Window:Select(key) end, { height = 28 })
    self.tabs:SetPoint("LEFT", tabs, "LEFT", 0, 0)

    -- A mode switch, lit like a picked tab while it's on. With your alts
    -- (vendor.alts.usableBy, VEND-02) each click steps on: you, your focus
    -- alt, any of your characters, off.
    local usable = W:Button(tabs, "USABLE ONLY", "ghost", 120, 28)
    usable:SetPoint("RIGHT", tabs, "RIGHT", 0, 0)
    function usable:Paint()
        local mode = usableMode()
        W.SetButtonActive(self, mode and true or false)
        self:SetText(USABLE_LABEL[mode or "me"])
    end
    usable:SetScript("OnClick", function(self)
        if V.NextUsableMode then
            V.NextUsableMode()
        else
            V.Set("filter.usable", not V.Get("filter.usable", false))
        end
        Window.page.merchant = 1
        self:Paint()
        Window:Refresh()
    end)
    W.AttachTooltip(usable, "Usable only", function()
        local mode = usableMode()
        local focus = V.UsableFocus and V.UsableFocus()
        local text
        if mode == "focus" and focus then
            text = "Showing what " .. V.AltName(focus) .. " can use or learn now."
        elseif mode == "any" then
            text = "Showing what you or any of your characters can use or learn now."
        elseif mode == "me" then
            text = "Hiding what your character can't use (the red ones)."
        else
            text = "Hide what your character can't use (the red ones)."
        end
        if V.AltOn and V.AltOn("usableBy") then
            text = text .. "\n\nClick to step: you, " .. (focus and V.AltName(focus) or "your focus alt")
                .. ", any of your characters, all items. Unknown counts as no."
        end
        return text
    end)
    usable.fgOnLeave = function(self) self:Paint() end
    self.usable = usable

    -- The grid.
    local grid = F.NewFrame("Frame", nil, f)
    grid:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -4)
    grid:SetWidth(WIDTH - PAD * 2)
    self.grid = grid
    self.cells = {}
    for i = 1, MAX_ROWS * 2 do
        local c = makeCell(grid)
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        c:SetPoint("TOPLEFT", grid, "TOPLEFT", col * (CELL_W + GAP_X), -row * (CELL_H + GAP_Y))
        self.cells[i] = c
    end
    amount = makeAmount(grid)
    self.amount = amount

    local empty = M:Label(grid, "", "body", 13, M.color.textDim)
    empty:SetPoint("CENTER", grid, "CENTER", 0, 0)
    self.empty = empty

    -- Pages.
    local pager = F.NewFrame("Frame", nil, f)
    pager:SetPoint("TOPLEFT", grid, "BOTTOMLEFT", 0, -4)
    pager:SetPoint("TOPRIGHT", grid, "BOTTOMRIGHT", 0, -4)
    pager:SetHeight(PAGER_H - 4)
    self.pager = pager
    local prev = W:Button(pager, "<  PREV", "ghost", 80, 24)
    prev:SetPoint("LEFT", pager, "LEFT", 0, 0)
    prev:SetScript("OnClick", function() Window:Turn(-1) end)
    local nxt = W:Button(pager, "NEXT  >", "ghost", 80, 24)
    nxt:SetPoint("RIGHT", pager, "RIGHT", 0, 0)
    nxt:SetScript("OnClick", function() Window:Turn(1) end)
    local pageText = M:Label(pager, "", "body", 12, M.color.textMuted)
    pageText:SetPoint("CENTER", pager, "CENTER", 0, 0)
    self.prev, self.next, self.pageText = prev, nxt, pageText

    -- Footer: junk, repairs, status, gold.
    -- Blizzard: above the frame's bottom border (the window keeps its size).
    local footerY = blizz and mt.b or 0
    local footer = F.NewFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, footerY)
    footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, footerY)
    footer:SetHeight(FOOTER_H - footerY)
    M:CreatePanel(footer, "footer")

    local junk = W:Button(footer, "SELL JUNK", "ghost", 142, 28)
    junk:SetPoint("TOPLEFT", footer, "TOPLEFT", PAD, -10)
    junk:SetScript("OnClick", function() Window:SellJunk() end)
    -- The body is read on each hover: what's in your bags right now.
    W.AttachTooltip(junk, "Sell junk", function()
        local n, value = Window:JunkSummary()
        if n > 0 then return string.format("%d gray item%s, %s.", n, n == 1 and "" or "s", V.Money(value)) end
        return "No junk in your bags."
    end)
    self.junk = junk

    local repair = W:Button(footer, "REPAIR", "ghost", 150, 28)
    repair:SetPoint("LEFT", junk, "RIGHT", 6, 0)
    repair:SetScript("OnClick", function() Window:Repair(false) end)
    W.AttachTooltip(repair, "Repair everything", "Everything you're wearing and carrying, with your own gold.")
    self.repair = repair

    local guild = W:Button(footer, "GUILD", "ghost", 70, 28)
    guild:SetPoint("LEFT", repair, "RIGHT", 6, 0)
    guild:SetScript("OnClick", function() Window:Repair(true) end)
    W.AttachTooltip(guild, "Repair with guild money", "Everything, paid from the guild bank's repair money.")
    self.guild = guild

    local one = W:Button(footer, "ONE", "ghost", 70, 28)
    one:SetPoint("LEFT", guild, "RIGHT", 6, 0)
    one:SetScript("OnClick", function()
        if call(InRepairMode) then call(HideRepairCursor) else call(ShowRepairCursor) end
    end)
    one:SetScript("OnUpdate", function(self)
        local on = call(InRepairMode) and true or false
        if on ~= self.on then
            self.on = on
            -- Lit like a picked tab while the repair cursor is up.
            W.SetButtonActive(self, on)
        end
    end)
    W.AttachTooltip(one, "Repair one item", "Then click the item - in your bags or on your character sheet.")
    self.one = one

    local money = M:Label(footer, "", "mono", 13, M.color.text)
    money:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", -PAD - 2, 12)
    self.money = money

    local status = M:Label(footer, "", "body", 11, M.color.textDim)
    status:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", PAD + 2, 13)
    status:SetPoint("RIGHT", money, "LEFT", -12, 0)
    status:SetJustifyH("LEFT")
    status:SetWordWrap(false)
    self.status = status

    -- Wheel turns pages; dropping an item anywhere sells it.
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) Window:Turn(delta > 0 and -1 or 1) end)
    f:SetScript("OnMouseUp", function() sellCursor() end)
    f:SetScript("OnReceiveDrag", function() sellCursor() end)

    self:Layout()
    return f
end

--- Tall enough for the title bar (and the row under it, when it shows),
--- the tabs, the grid, the pager and the footer. It grows down from its
--- top-left corner.
function Window:FitHeight()
    local f = self.frame
    if not f then return end
    local h = f:ContentTop() + TABS_H + gridHeight(rows()) + PAGER_H + FOOTER_H + 8
    if math.abs((f:GetHeight() or 0) - h) > 0.5 then f:SetHeight(h) end
end

--- Size the window for the rows-per-page setting.
function Window:Layout()
    local f = self.frame
    if not f then return end
    local r = rows()
    self.perPage = r * 2
    self.grid:SetHeight(gridHeight(r))
    for i, c in ipairs(self.cells) do c:SetShown(i <= self.perPage) end
    self:FitHeight()
    f:ApplyScale()
    f:ApplyPosition()
end

---------------------------------------------------------------- Actions

function Window:JunkSummary()
    local AU = F.Automations
    if AU and AU.JunkSummary then return AU.JunkSummary() end
    local n = C_MerchantFrame and C_MerchantFrame.GetNumJunkItems and call(C_MerchantFrame.GetNumJunkItems) or 0
    return n, 0
end

--- Asks first unless the automatic "Sell junk" setting is on - with it on,
--- you've already said yes to selling junk.
function Window:SellJunk()
    local n, value = self:JunkSummary()
    if n <= 0 then return end
    local AU = F.Automations
    local function go()
        if AU and AU.SellJunkNow then
            AU.SellJunkNow()
        elseif C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then
            call(C_MerchantFrame.SellAllJunkItems)
        end
    end
    if F.Config:GetStore("core"):Get("auto.sellJunk", true) then
        go()
        return
    end
    V.Dialog:Confirm("Sell junk?",
        string.format("Sell %d gray item%s for %s?\nYou can buy them back from the Buyback tab.",
            n, n == 1 and "" or "s", V.Money(value)),
        "SELL", go)
end

function Window:Repair(guild)
    local cost, can = call(GetRepairAllCost)
    if not can or not cost or cost <= 0 then return end
    -- Chat lines follow the core "Say what it did" setting.
    local say = F.Config:GetStore("core"):Get("auto.report", true)
    if guild then
        call(RepairAllItems, true)
        if say then V.Say("repaired everything with guild money (" .. V.MoneyPlain(cost) .. ").") end
    else
        if (GetMoney() or 0) < cost then V.Say("not enough gold to repair everything.") return end
        call(RepairAllItems)
        if say then V.Say("repaired everything for " .. V.MoneyPlain(cost) .. ".") end
    end
end

---------------------------------------------------------------- Refresh

function Window:Turn(dir)
    local tab = self.tab
    local p = (self.page[tab] or 1) + dir
    if p < 1 or p > (self.pages or 1) then return end
    self.page[tab] = p
    if V.Dialog.qty then V.Dialog.qty:Hide() end
    self:Refresh()
end

function Window:Select(tab)
    self.tab = tab
    if V.Dialog.qty then V.Dialog.qty:Hide() end
    self:Refresh()
end

local HINT_MERCHANT = "Right-click buys  \194\183  AMOUNT: any number  \194\183  Drop items here to sell"
local HINT_BUYBACK = "Click to buy back  \194\183  The game keeps your last 12 sales"

function Window:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end

    f:SetTitle(UnitName("npc") or "Merchant")
    f:SetIcon({ unit = "npc" })

    local isMerchant = self.tab == "merchant"
    self.tabs:Select(isMerchant and "merchant" or "buyback")
    self.usable:SetShown(isMerchant)
    self.usable:Paint()

    local buyback = buybackList()
    self.tabs:SetTabText("buyback", #buyback > 0 and ("BUYBACK (" .. #buyback .. ")") or "BUYBACK")
    -- Sold things an alt wanted (GAP-22), said on both tabs.
    local wanted = 0
    for _, b in ipairs(buyback) do if b.wantKey then wanted = wanted + 1 end end
    local wantText = wanted > 0 and (wanted .. " for an alt") or nil

    local list
    if isMerchant then
        list = merchantList()
        local sub = V.NumItems() .. " items for sale"
        -- Recipes one of your alts can learn now (VEND-01).
        local learn = V.RecipesForAlts and V.RecipesForAlts() or 0
        if learn > 0 then
            sub = sub .. "  \194\183  " .. learn .. (learn == 1 and " recipe" or " recipes") .. " here for your alts"
        end
        if wantText then sub = sub .. "  \194\183  buyback: " .. wantText end
        f:SetSubtitle(sub)
    else
        list = buyback
        f:SetSubtitle(wantText and ("Buyback  \194\183  " .. wantText) or "Buyback")
    end
    -- A longer name can move a header button to the row under the bar.
    self:FitHeight()

    local per = self.perPage or 12
    self.pages = math.max(1, math.ceil(#list / per))
    local page = math.max(1, math.min(self.page[self.tab] or 1, self.pages))
    self.page[self.tab] = page

    for i = 1, per do
        local item = list[(page - 1) * per + i]
        local cell = self.cells[i]
        if item then
            paint(cell, isMerchant and merchantCell(item) or item)
        else
            paint(cell, nil)
        end
        if cell:IsMouseOver() and cell.index and GameTooltip:IsOwned(cell) then onCellEnter(cell) end
    end
    -- AMOUNT under the mouse while the page changed (wheel, tab, stock):
    -- it stays for the item now there, if that one can be bought.
    local held = amount and amount.cell
    if held then
        if isMerchant and held.index and held.available ~= false and held:IsMouseOver() then
            M:SetPanelBorderColor(held, M.color.accentDim)
        else
            hideAmount()
        end
    end

    if #list == 0 then
        local mode = isMerchant and usableMode()
        local none = (mode == "focus" and "Nothing here your focus alt can use.")
            or (mode == "any" and "Nothing here any of your characters can use.")
            or (mode and "Nothing here you can use.") or "Nothing for sale."
        self.empty:SetText(isMerchant and none or "Nothing to buy back yet.")
    else
        self.empty:SetText("")
    end

    self.pageText:SetText(string.format("Page %d of %d", page, self.pages))
    self.prev:SetEnabledState(page > 1)
    self.next:SetEnabledState(page < self.pages)

    -- Footer.
    local n = self:JunkSummary()
    self.junk:SetText(n > 0 and ("SELL JUNK (" .. n .. ")") or "SELL JUNK")
    self.junk:SetEnabledState(n > 0)

    local canRepair = call(CanMerchantRepair) and true or false
    local cost, can = call(GetRepairAllCost)
    cost = cost or 0
    self.repair:SetShown(canRepair)
    self.one:SetShown(canRepair)
    self.repair:SetText(cost > 0 and ("REPAIR " .. V.MoneyPlain(cost)) or "REPAIR")
    self.repair:SetEnabledState(canRepair and can and cost > 0)
    local guildOK = canRepair and call(CanGuildBankRepair) and IsInGuild and IsInGuild()
    self.guild:SetShown(guildOK and true or false)
    self.guild:SetEnabledState(can and cost > 0)
    if guildOK then
        self.one:SetPoint("LEFT", self.guild, "RIGHT", 6, 0)
    else
        self.one:SetPoint("LEFT", self.repair, "RIGHT", 6, 0)
    end

    self.money:SetText(V.Money(GetMoney()))
    if not V.BuyQueue.running then
        self.status:SetText(isMerchant and HINT_MERCHANT or HINT_BUYBACK)
    end
end

function Window:Show()
    local f = self:Build()
    f:Show()
    self:Refresh()
end

function Window:Hide()
    if self.frame and self.frame:IsShown() then
        self.swapping = true
        self.frame:Hide()
        self.swapping = false
    end
end

----------------------------------------------------------------- Events

local function useOurs()
    local mode = V.Get("window.open", "ours")
    return mode == "ours" or (mode == "last" and V.Get("window.last", "ours") ~= "blizzard")
end

V:On("OPENED", function()
    Window.tab = "merchant"
    Window.page.merchant, Window.page.buyback = 1, 1
    if useOurs() then
        -- Shrink Blizzard's before the game shows it, so it never flashes.
        Window:HideBlizzard()
        Window:Show()
        -- The shopkeeper's bust flies from them to the portrait corner and
        -- the window unfurls from there (Core/Bust.lua; off = just opens).
        if F.Bust then F.Bust.Open(Window.frame, Window.portrait) end
    else
        Window:ShowBlizzard()
    end
    -- Blizzard's window is shown a moment after the event; add our button
    -- to it once it exists.
    C_Timer.After(0, function() Window:AttachToBlizzard() end)
end)

V:On("CLOSED", function()
    Window:Hide()
    Window:ShowBlizzard()
end)

V:On("REFRESH", function() Window:Refresh() end)

-- Core's alt key redraws the tooltip from its data (GameTooltip:
-- RefreshData), and so does the game when an item's data comes in: lines
-- added after the item's own (an alt wanted it, our recipe block) are
-- added again on the redrawn one.
local function onTipRefreshed(tip)
    if tip ~= GameTooltip or not Window.cells or not (Window.frame and Window.frame:IsShown()) then return end
    for _, cell in ipairs(Window.cells) do
        if cell.index and cell:IsShown() and tip:IsOwned(cell) then
            if Window.tab == "merchant" and cell.recipe then
                recipeTooltip(cell)
            elseif Window.tab ~= "merchant" and cell.wantKey then
                wantTooltip(cell)
            else
                return
            end
            tip:Show()
            return
        end
    end
end

if GameTooltip and type(GameTooltip.RefreshData) == "function" and hooksecurefunc then
    hooksecurefunc(GameTooltip, "RefreshData", function(tip) pcall(onTipRefreshed, tip) end)
end
Window.OnTipRefreshed = onTipRefreshed

-- The alt key going down or up over a recipe whose alt block we drew:
-- drawn again with every alt (or back to the short list).
do
    local mods = CreateFrame("Frame")
    F.RegisterEvents(mods, "MODIFIER_STATE_CHANGED")
    mods:SetScript("OnEvent", function()
        if Window.tab ~= "merchant" or not Window.cells then return end
        for _, cell in ipairs(Window.cells) do
            if cell.fgRecipeKeyed and cell:IsShown() and GameTooltip:IsOwned(cell) then
                onCellEnter(cell)
                return
            end
        end
    end)
end
V:On("MONEY", function() if Window.money then Window.money:SetText(V.Money(GetMoney())) end end)

V:On("BUY_PROGRESS", function(job)
    if not Window.status then return end
    if job then
        -- A job may bring a line of its own (job.text).
        Window.status:SetText(job.text
            or string.format("Buying %s  %d / %d", job.name or "", job.done or 0, job.total or 0))
    else
        Window:Refresh()
    end
end)
