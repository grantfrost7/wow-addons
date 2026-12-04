--[[---------------------------------------------------------------------------
    ForeverForge - Vendor/Dialog.lua

    Two small windows in the suite's look:

      Quantity   AMOUNT on an item (or shift-click it). Type any amount -
                 past the game's own one-stack limit - and it is bought in
                 as many goes as it takes. Things sold in lots (water in
                 5s, arrows in 200s) can only be bought in whole lots: type
                 23 of a 5-lot and it says so and buys 20. Also capped at
                 what you can afford and what is in stock, with a warning
                 that says which. Under that, what you have (bags and
                 bank) and the alt that has most (2.0, vendor.alts.amount),
                 and a FOR button (vendor.alts.buyFor): buy for your focus
                 alt instead of you, and ForeverForge Bags sets it aside
                 for them (core's F.Alts:AddIntent; shown only while Bags
                 takes shop purchases, V.IntentTaken).
      Confirm    yes / no, for selling junk (when "Sell junk" is off) and
                 for expensive buys - the suite's own dialog (W:Confirm),
                 at the shop window's scale. Ask: the same dialog with
                 buttons of its own (restocking, ammo).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local V = F.Vendor
local M, W = F.Media, F.Widgets
local unpackColor = M.unpackColor

local Dialog = {}
V.Dialog = Dialog

local function baseFrame(name, width, height)
    local f = F.NewFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:EnableKeyboard(true)
    -- ForeverForge: the window look. Blizzard: its dialog frame.
    M:CreatePanel(f, "dialog")
    f:Hide()
    -- Escape closes the dialog, not the whole shop.
    f:SetScript("OnKeyDown", function(self, key)
        -- Keyboard pass-through can't be changed in combat.
        if InCombatLockdown and InCombatLockdown() then return end
        if key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            self:Hide()
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
    return f
end

--- Blizzard: the dialog frame's metal is drawn above the content, and its
--- corners reach the buttons and the item slot near the edges; keep those
--- on top. Nothing happens in the ForeverForge skin (no metal border).
local function aboveBorder(f, ...)
    local border = f.fgBlizzardBorder
    if not border then return end
    local list = { ... }
    local function relevel()
        for _, region in ipairs(list) do region:SetFrameLevel(border:GetFrameLevel() + 2) end
    end
    relevel()
    f:HookScript("OnShow", relevel)
end

--- A warning line that pulses a few times when it changes, so it is seen.
local function warningLine(parent)
    local fs = M:Label(parent, "", "body", 12, M.color.amber)
    local ag = fs:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.25)
    a:SetDuration(0.22)
    ag:SetLooping("BOUNCE")
    local loops = 0
    ag:SetScript("OnLoop", function(self)
        loops = loops + 1
        if loops >= 6 then self:Stop() end
    end)
    ag:SetScript("OnStop", function() fs:SetAlpha(1) end)
    ag:SetScript("OnFinished", function() fs:SetAlpha(1) end)
    function fs:Warn(text, color)
        local changed = text ~= self.shown
        self.shown = text
        self:SetText(text or "")
        self:SetTextColor(unpackColor(color or M.color.amber))
        if text and text ~= "" and changed then
            loops = 0
            ag:Stop()
            ag:Play()
        end
    end
    return fs
end

---------------------------------------------------------------- Confirm

--- The shop window's scale, for the dialogs it opens (they are UIParent's).
local function shopScale()
    local vf = V.Window and V.Window.frame
    if not vf then return 1 end
    return vf:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

-- The suite's one dialog box (W:Confirm) asks the yes / no questions. It is
-- shared by every module, so the shop remembers which question was its own
-- (the dialog's button table, new for every question) and only ever closes
-- that one.
local confirmBox, confirmFns

function Dialog:Confirm(title, text, yesText, onYes)
    -- Follows the shop window's scale, like the quantity window.
    confirmBox = W:Confirm(text or "", onYes, nil, {
        title = title or "", yesText = yesText or "YES", owner = shopScale(),
    })
    confirmFns = confirmBox and confirmBox.fns
end

--- A question with buttons of its own (W:Dialog's opts: title, text,
--- buttons, cancelText): restocking and ammo. When another question is
--- showing it waits its turn; closing the shop drops it from the line (or
--- the restock question popped up after you'd walked away).
function Dialog:Ask(opts)
    opts.owner = opts.owner or shopScale()
    opts.fgShop = true
    local box = W:Dialog(opts)
    if box then confirmBox, confirmFns = box, box.fns end
end

function Dialog:HideAll()
    if W.DropQueuedDialogs then W:DropQueuedDialogs(function(o) return o.fgShop end) end
    if confirmBox and confirmBox:IsShown() and confirmFns and confirmBox.fns == confirmFns then
        W:HideDialog()
    end
    confirmBox, confirmFns = nil, nil
    if self.qty then self.qty:Hide() end
end

-- With Blizzard's shop window in use ours never hides, so the shop closing
-- closes our question here.
V:On("CLOSED", function() Dialog:HideAll() end)

--------------------------------------------------------------- Quantity

local function reasonText(why, max, info)
    if why == "gold" then
        return max > 0 and ("You can afford " .. max .. ".") or "You can't afford any."
    elseif why == "stock" then
        return "Only " .. max .. " in stock."
    elseif why == "cost" then
        return max > 0 and ("You have the tokens for " .. max .. ".") or "You don't have the tokens for any."
    end
    return "No more than " .. max .. " at once."
end

-- The window's height without the stock lines, and one line's; the FOR
-- button's row.
local QTY_W, QTY_H, STOCK_LINE = 330, 232, 17
local FOR_ROW = 32

local function buildQty()
    local f = baseFrame("ForeverForgeVendorQuantity", QTY_W, QTY_H)
    Dialog.qty = f

    f.slot = F.NewFrame("Frame", nil, f)
    f.slot:SetSize(40, 40)
    f.slot:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
    f.slot.icon = f.slot:CreateTexture(nil, "ARTWORK")
    f.slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    if M:IsBlizzard() then
        local bg = f.slot:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(f.slot)
        M:SlotBackground(bg)
    end

    f.name = M:Label(f, "", "body", 14, M.color.text)
    f.name:SetPoint("TOPLEFT", f.slot, "TOPRIGHT", 10, -2)
    f.name:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)

    f.sub = M:Label(f, "", "body", 12, M.color.textMuted)
    f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -5)

    local minus = W:Button(f, "-", "ghost", 32, 30)
    minus:SetPoint("TOPLEFT", f.slot, "BOTTOMLEFT", 0, -16)
    f.minus = minus

    f.box = W:EditBox(f, { width = 120, height = 30, fontSize = 15 })
    f.box:SetPoint("LEFT", minus, "RIGHT", 6, 0)
    f.box.editBox:SetNumeric(true)
    f.box.editBox:SetMaxLetters(5)
    f.box.editBox:SetJustifyH("CENTER")

    local plus = W:Button(f, "+", "ghost", 32, 30)
    plus:SetPoint("LEFT", f.box, "RIGHT", 6, 0)
    f.plus = plus

    local max = W:Button(f, "MAX", "ghost", 70, 30)
    max:SetPoint("LEFT", plus, "RIGHT", 8, 0)
    f.maxButton = max

    f.total = M:Label(f, "", "body", 13, M.color.text)
    f.total:SetPoint("TOPLEFT", minus, "BOTTOMLEFT", 0, -12)

    f.info = M:Label(f, "", "body", 12, M.color.textDim)
    f.info:SetPoint("TOPLEFT", f.total, "BOTTOMLEFT", 0, -5)

    f.warn = warningLine(f)
    f.warn:SetPoint("TOPLEFT", f.info, "BOTTOMLEFT", 0, -6)
    f.warn:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.warn:SetJustifyH("LEFT")

    f.cancel = W:Button(f, "CANCEL", "ghost", 96, 28)
    f.cancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    f.cancel:SetScript("OnClick", function() f:Hide() end)

    f.buy = W:Button(f, "BUY", "primary", 150, 28)
    f.buy:SetPoint("RIGHT", f.cancel, "LEFT", -8, 0)
    aboveBorder(f, f.slot, f.cancel, f.buy)

    -- What you have, then your alts (V.StockLines): up to three lines just
    -- above the buttons; the window grows down to fit them.
    f.stock = {}
    for i, color in ipairs({ M.color.text, M.color.textMuted, M.color.textDim }) do
        local fs = M:Label(f, "", "body", 12, color)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        fs:Hide()
        f.stock[i] = fs
    end

    -- Who it's for (GAP-23): you, or your focus alt when it can be mailed
    -- to them. A click switches; each new AMOUNT starts on you.
    f.forButton = W:Button(f, "FOR: YOU", "ghost", 190, 26)
    f.forButton:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 50)
    f.forButton:Hide()
    aboveBorder(f, f.forButton)
    function f.forButton:Paint()
        local key = f.forKey
        self:SetText(key and ("FOR: " .. string.upper(V.AltName(key, true))) or "FOR: YOU")
        W.SetButtonActive(self, key and true or false)
    end
    f.forButton:SetScript("OnClick", function(self)
        local info = f.info_
        if not info then return end
        if f.forKey then f.forKey = nil else f.forKey = V.BuyForAlt and V.BuyForAlt(info.itemID) or nil end
        self:Paint()
    end)
    W.AttachTooltip(f.forButton, "Buy for", function()
        local key = f.forAlt
        local who = key and V.AltName(key) or "your focus alt"
        return "Click to buy for " .. who .. " instead of you. It's set aside for them in your bags, ready to mail."
    end)
    f.forButton.fgOnLeave = function(self) self:Paint() end

    local function updateStock()
        local info = f.info_
        local lines = {}
        if info then
            local you, first, more = V.StockLines(info.itemID)
            for _, l in ipairs({ you or false, first or false, more or false }) do
                if l then lines[#lines + 1] = l end
            end
        end
        -- The FOR button, when there's an alt to buy for.
        f.forAlt = info and V.BuyForAlt and V.BuyForAlt(info.itemID) or nil
        if not f.forAlt then f.forKey = nil end
        f.forButton:SetShown(f.forAlt ~= nil)
        f.forButton:Paint()
        local row = f.forAlt and FOR_ROW or 0
        -- Bottom up: the last line sits just above the buttons (and FOR).
        local y = 52 + row
        for i = #f.stock, 1, -1 do
            local fs = f.stock[i]
            local text = lines[i]
            fs:SetText(text or "")
            fs:SetShown(text ~= nil)
            if text then
                fs:ClearAllPoints()
                fs:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, y)
                fs:SetPoint("RIGHT", f, "RIGHT", -16, 0)
                y = y + STOCK_LINE
            end
        end
        f:SetHeight(QTY_H + row + (#lines > 0 and (#lines * STOCK_LINE + 4) or 0))
    end
    f.UpdateStock = updateStock

    -- The amount the buttons act on: what was typed, rounded down to whole
    -- lots and capped at what can be bought.
    local function update()
        local info = f.info_
        if not info then return end
        local lot = info.stackCount
        local typed = tonumber(f.box:GetText()) or 0
        local max, why = V.MaxBuyable(info)
        local count = math.floor(typed / lot) * lot
        local warning
        if lot > 1 and typed % lot ~= 0 then
            warning = string.format("Only sold in stacks of %d - %d becomes %d.", lot, typed, count)
        end
        if count > max then
            count = max
            warning = reasonText(why, max, info)
        end
        f.count = count

        local cost = V.CostOf(info, count)
        local costText = (info.price or 0) > 0 and V.Money(cost) or ""
        if info.hasExtendedCost then
            local extra = {}
            for _, c in ipairs(V.ExtraCosts(info.index)) do
                extra[#extra + 1] = (c.value * count / lot) .. " |T" .. c.texture .. ":0:0:2:0|t"
            end
            if #extra > 0 then
                costText = (costText ~= "" and (costText .. "  +  ") or "") .. table.concat(extra, "  ")
            end
        end
        f.total:SetText("Total:  " .. (costText ~= "" and costText or V.Money(0)))

        local free, need = V.BagSpace(info, count)
        if need and need > free then
            f.info:SetText(string.format("Needs %d bag slot%s - you have %d free.", need, need == 1 and "" or "s", free))
            f.info:SetTextColor(unpackColor(M.color.danger))
        else
            f.info:SetText(reasonText(why, max, info))
            f.info:SetTextColor(unpackColor(M.color.textDim))
        end
        f.warn:Warn(warning)

        f.buy:SetText(count > 0 and ("BUY " .. count) or "BUY")
        f.buy:SetEnabledState(count > 0 and not V.BuyQueue.running)
    end
    f.Update = update

    f.box.fgOnTextChanged = function() update() end
    f.box.editBox:SetScript("OnEnterPressed", function() f.buy:Click() end)
    f.box.editBox:SetScript("OnEscapePressed", function() f:Hide() end)

    local function nudge(dir)
        local info = f.info_
        if not info then return end
        local lot = info.stackCount
        local typed = tonumber(f.box:GetText()) or 0
        local base = math.floor(typed / lot) * lot
        local n = base + dir * lot
        if dir < 0 and typed % lot ~= 0 then n = base end
        f.box:SetText(tostring(math.max(lot, n)))
        update()
    end
    minus:SetScript("OnClick", function() nudge(-1) end)
    plus:SetScript("OnClick", function() nudge(1) end)
    max:SetScript("OnClick", function()
        local info = f.info_
        if not info then return end
        local m = V.MaxBuyable(info)
        f.box:SetText(tostring(math.max(m, info.stackCount)))
        update()
    end)

    f.buy:SetScript("OnClick", function()
        local info = f.info_
        if not info or not f.count or f.count <= 0 then return end
        -- Look again: the list may have changed while the box was open.
        local now = V.ItemInfo(info.index)
        if not now or now.itemID ~= info.itemID then
            V.Say("the shop's list changed - try again.")
            f:Hide()
            return
        end
        local count, forKey = f.count, f.forKey
        f:Hide()
        if V.Buy(info.index, count) and forKey and V.NoteBoughtFor and V.NoteBoughtFor(info.itemID, forKey) then
            V.Say(string.format("bought for %s - set aside for them in your bags.", V.AltName(forKey, true)))
        end
    end)

    -- Hooked, not set: the Blizzard dialog frame keeps its own OnShow.
    f:HookScript("OnShow", function()
        f.box.editBox:SetFocus()
        f.box.editBox:HighlightText()
    end)
    f:SetScript("OnHide", function()
        f.box.editBox:ClearFocus()
        f.info_ = nil
        f.forKey = nil
    end)

    V:On("MONEY", function() if f:IsShown() then update() end end)
    V:On("REFRESH", function()
        if not f:IsShown() then return end
        update()
        updateStock()
    end)
    V:On("CLOSED", function() f:Hide() end)
    return f
end

--- Open the quantity window for merchant item `index`, beside `anchor`.
function Dialog:Quantity(index, anchor)
    local info = V.ItemInfo(index)
    if not info then return end
    -- (Not purchasable: a red tint only, as on Blizzard's vendor - Window.lua.)
    local f = self.qty or buildQty()
    f.info_ = info
    f.forKey = nil

    f.slot.icon:SetTexture(info.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    M:ApplyQualityBorder(f.slot, info.quality, { thickness = 2 })
    f.name:SetText(info.name or "")
    local c = info.quality and M.quality[info.quality] or M.color.text
    f.name:SetTextColor(unpackColor(c))

    local lot = info.stackCount
    local each = lot > 1 and string.format("Sold in stacks of %d  \194\183  %s a stack", lot, V.Money(info.price))
        or ((info.price or 0) > 0 and (V.Money(info.price) .. " each") or "")
    f.sub:SetText(each)

    f.box:SetText(tostring(lot))

    f:ClearAllPoints()
    if anchor then
        f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 12, 8)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
    end
    f:SetScale(shopScale())
    f.UpdateStock()
    f:Show()
    f:Raise()
    f.Update()
end
