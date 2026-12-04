--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/Window.lua

    Our auction window, its tabs, and swapping with Blizzard's.

    Swapping: Blizzard's AuctionHouseFrame ends the auction house session in
    its OnHide (it calls C_AuctionHouse.CloseAuctionHouse), so it can't be
    hidden while ours is up. Instead it is shrunk to nothing and made
    invisible - the same trick the Bags module uses - and restored when you
    switch back. Closing either window closes the auction house.

    The shell is the suite's window (W:Window): its title bar carries the
    title, the close X and the SETTINGS / BLIZZARD UI buttons beside it,
    and the page tabs sit in the toolbar row under it. In Blizzard's skins
    that is the game's frame ("Auction House" in its title strip or band);
    ForeverForge's has the logo in its header band.

    "Shopping for" (ForeverForge 2.0): a header button picks who you shop
    for - You, or one of your included alts of this faction (core's
    F.Alts, nil-checked). Browse then compares gear and filters for that
    alt, and what you buy is noted for it (A.NoteBoughtFor). Bags with
    its alt groupings on sets it aside (core's F.Alts:AddIntent, only
    then); without them the copy that arrives says on its tooltip who it
    was bought for (Paid.lua, Tooltip.lua), and the wording here says
    "mail it to them" instead of promising it's set aside (A.SetsAside).
    The pick is this window's own, kept per character
    (A.CharDB().shopFor); it never changes core's focus alt. With no alts
    (or an older core) the button isn't there and You is all there is.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W = F.Media, F.Widgets
local Kit = A.Kit

local Window = { pages = {}, order = {} }
A.Window = Window

local WIDTH, HEIGHT = 1010, 640
local HEADER_H, FOOTER_H, PAD = 54, 38, 12
-- The pages started CONTENT_TOP down under the old 54px header. The
-- window grows or shrinks by the title bar's difference, so the pages
-- keep their size in every skin.
local CONTENT_TOP = HEADER_H + 8
local TOOLBAR_H, CONTENT_GAP = 36, 6

------------------------------------------------------------------- Pages

--- Modules add their tab here. `build(content)` runs the first time the
--- tab is shown; the returned table may have :OnShow() and :Refresh().
function Window:AddPage(key, name, build, order)
    self.pages[key] = { key = key, name = name, build = build, order = order or 10 }
    table.insert(self.order, self.pages[key])
    table.sort(self.order, function(a, b) return a.order < b.order end)
end

------------------------------------------------------------- Blizzard

-- While ours is up, Blizzard's window stays open (closing it ends the
-- visit) - invisible and parked off screen, at full size. It used to be
-- shrunk to 0.001, but anything measured while shrunk came back broken:
-- tabs screen-wide, and pixel-perfect skins (EllesmereUI sizes its borders
-- from the window's scale) drew stripes 1000 times too big (holyjezus,
-- 10-05, on the shop window - same trick here). Blizzard's placement code
-- puts the window back on screen whenever panels move, so we note where it
-- wanted it and park it again; switching back restores that spot.
local blizzHidden = false
local blizzPoints, blizzClamped
local PARK_X, PARK_Y = -30000, 30000

local function blizzardFrame() return _G.AuctionHouseFrame end

local function pointsOf(frame)
    local out = {}
    for i = 1, frame:GetNumPoints() do
        local p, rel, rp, x, y = frame:GetPoint(i)
        out[i] = { p, rel, rp, x, y }
    end
    return out
end

local function park()
    local b = blizzardFrame()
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

--- Blizzard sizes its tabs (Buy / Sell / Auctions, and the Auctions / Bids
--- tabs inside) from their text when they show. Shown while shrunk, text
--- measures huge and a tab stretches across the screen. Let every visible
--- tab measure itself again at full size.
local function refitTabs(frame, depth)
    depth = depth or 0
    if depth > 6 or not frame.GetChildren then return end
    for _, c in ipairs({ frame:GetChildren() }) do
        if c.Text and c.Left and c.Right and type(c.OnShow) == "function" and c:IsVisible() then
            pcall(c.OnShow, c)
        end
        refitTabs(c, depth + 1)
    end
end

function Window:HideBlizzard()
    local b = blizzardFrame()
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

--- Blizzard's window is open but parked out of sight behind ours.
function Window:IsBlizzardHidden() return blizzHidden and true or false end

function Window:ShowBlizzard()
    self:AttachToBlizzard()
    local b = blizzardFrame()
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
    -- Now, and next frame once the text has re-laid out.
    pcall(refitTabs, b)
    C_Timer.After(0, function() if b:IsShown() then pcall(refitTabs, b) end end)
end

--- Put a "ForeverForge" button on Blizzard's window to come back to ours.
function Window:AttachToBlizzard()
    local b = blizzardFrame()
    if not b or self.backButton then return end
    -- Hung just below the window's bottom-right corner, level with
    -- Blizzard's Buy / Sell / Auctions tabs on the left. Inside the title
    -- bar it ended up underneath Blizzard's own art and couldn't be seen.
    local btn = W:Button(b, "ForeverForge AH", "primary", 150, 28)
    btn:SetFrameStrata(b:GetFrameStrata())
    btn:SetFrameLevel(b:GetFrameLevel() + 50)
    btn:SetScript("OnClick", function() Window:UseOurs() end)
    W.AttachTooltip(btn, "ForeverForge auction house", "Switch to the ForeverForge window. It remembers which one you used last.\n\nDrag it to move it anywhere around the auction house window (another addon's tabs in the way?) - it stays there.")
    -- Drag it anywhere around Blizzard's window (CurseForge 11-25: "a way to
    -- move the ForeverForge AH tab"); kept as an offset from the window's
    -- bottom-right corner, account-wide (A.DB().ahButton).
    Window.PlaceBackButton(btn, b)
    btn:SetMovable(true)
    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnDragStart", function(self) self:StartMoving() end)
    btn:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local bx, by = b:GetRight(), b:GetBottom()
        local x, y = self:GetRight(), self:GetTop()
        if bx and by and x and y then
            local s = (self:GetEffectiveScale() or 1) / (b:GetEffectiveScale() or 1)
            A.DB().ahButton = { x = x * s - bx, y = y * s - by }
        end
        Window.PlaceBackButton(self, b)
    end)
    self.backButton = btn
end

--- The ForeverForge AH button on Blizzard's window: where you dragged it,
--- else just below its bottom-right corner, level with Blizzard's tabs.
function Window.PlaceBackButton(btn, b)
    btn:ClearAllPoints()
    local p = A.DB().ahButton
    if type(p) == "table" and tonumber(p.x) and tonumber(p.y) then
        btn:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", p.x, p.y)
    else
        btn:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -8, -2)
    end
end

function Window:UseOurs()
    if not A.IsOpen() then return end
    A.CharDB().lastUI = "ours"
    self:HideBlizzard()
    self:Show()
end

function Window:UseBlizzard()
    A.CharDB().lastUI = "blizzard"
    self.swapping = true
    if self.frame then self.frame:Hide() end
    self.swapping = false
    self:ShowBlizzard()
end

------------------------------------------------------------- Position

-- Kept in A.CharDB().pos as { x, y }: the centre from the screen's centre,
-- in screen units, so a new scale grows and shrinks the window in place
-- (W:Window's "center" format). The scale is the auction window's own
-- (window.scale, 50-150%).

function Window:ResetPosition()
    A.CharDB().pos = nil
    if self.frame then self.frame:ApplyPosition() end
end

function Window:ApplyScale()
    if self.frame then self.frame:ApplyScale() end
end

--- Auction settings > Window > List text size changed. The lists are
--- built at the size in use, so once the window exists a new size waits
--- for a reload: offer one, once per size picked. Before the window has
--- been opened there is nothing to redo - it opens at the new size.
function Window:TextSizeChanged()
    if not A.Kit.TextScaleWaiting() then return end
    local want = A.Get("window.listText", "normal")
    if self.askedTextSize == want then return end
    self.askedTextSize = want
    local text = "The auction window's lists change to the new text size after a reload."
    if W.Confirm then
        W:Confirm(text, function()
            -- Through the settings' reload: back where you were afterwards.
            if F.Settings and F.Settings.ReloadKeepingPlace then F.Settings:ReloadKeepingPlace() else ReloadUI() end
        end, nil, { title = "Reload now?", yesText = "RELOAD NOW", noText = "LATER" })
    else
        A.Say(text .. " Type /reload when you're ready.")
    end
end

----------------------------------------------------------- Shopping for

local Shop = {}
A.ShopFor = Shop

-- The alts you can pick, read from core when something changed (or a
-- minute went by: Include follows how recently each was played). Browse
-- asks for the target on every redraw, so this is never rebuilt per row.
local ROWS_LIFE = 60
local shopRows, shopValid, shopRowsAt

--- Core can say who your alts are, and alt features are on.
function Shop:Available()
    local Alts = F.Alts
    if not (Alts and Alts.List and Alts.Profile) then return false end
    if Alts.Enabled and not Alts:Enabled() then return false end
    return A.Upgrade and A.Upgrade.CanCompareAlts and A.Upgrade.CanCompareAlts() or false
end

function Shop:Invalidate()
    shopRows, shopValid = nil, nil
end

--- The alts to shop for: core's rows (included, this faction), A-Z.
function Shop:Rows()
    local now = GetTime()
    if shopRows and shopRowsAt and now - shopRowsAt < ROWS_LIFE then return shopRows end
    shopRows, shopValid, shopRowsAt = {}, {}, now
    if not self:Available() then return shopRows end
    local ok, rows = pcall(F.Alts.List, F.Alts, { sort = "name" })
    if not ok or type(rows) ~= "table" then return shopRows end
    for _, row in ipairs(rows) do
        if not row.isMe and row.key then
            shopRows[#shopRows + 1] = row
            shopValid[row.key] = row
        end
    end
    return shopRows
end

--- Who you shop for: an alt's key, or nil for You. A saved alt that is
--- left out now (Include unticked, alt features off) counts as You - and
--- comes back if it's included again.
function Shop:Target()
    local db = A.CharDB()
    local key = db.shopFor
    if not key then return nil end
    self:Rows()
    if shopValid and shopValid[key] then return key end
    -- Renamed while another character was played (FG_ALT_RENAMED only
    -- reached that one's pick): follow core's rename record.
    local AS = F.AltStore
    if AS and AS.Resolve then
        local ok, to = pcall(AS.Resolve, key)
        if ok and type(to) == "string" and to ~= key then
            db.shopFor = to
            key = to
        end
    end
    return shopValid and shopValid[key] and key or nil
end

--- The target's row from core's list (nil for You).
function Shop:Row(key)
    key = key or self:Target()
    if not key then return nil end
    self:Rows()
    return shopValid and shopValid[key] or nil
end

--- Shop for `key` (nil or false: You). Fires SHOP_FOR(key) when it changed.
function Shop:Set(key)
    if key and not self:Row(key) then key = nil end
    local db = A.CharDB()
    if db.shopFor == key then return end
    db.shopFor = key or nil
    self:Refresh()
    A:Fire("SHOP_FOR", key)
end

--- "Brandy Mae (Bank)" (plain) or "You".
function Shop:Name(key, opts)
    if not key then return "You" end
    local Alts = F.Alts
    if Alts and Alts.Name then
        local ok, text = pcall(Alts.Name, Alts, self:Row(key) or key, opts or { plain = true })
        if ok and text then return text end
    end
    return (string.gsub(tostring(key), "%-[^%-]*$", ""))
end

--- A short name for tight places (the column heading): the first name,
--- unless another of your characters shares it - then the full name.
function Shop:ShortName(key)
    if not key then return "You" end
    local row = self:Row(key)
    local full = (row and row.name) or self:Name(key, { plain = true, noBank = true })
    local first = full:match("^(%S+)") or full
    if first == full then return full end
    local mine = F.CharacterName and F.CharacterName() or ""
    if (mine:match("^(%S+)") or mine) == first then return full end
    for _, r in ipairs(self:Rows()) do
        if r.key ~= key and r.name and (r.name:match("^(%S+)") or r.name) == first then return full end
    end
    return first
end

-- "Warlock" for "WARLOCK".
local function className(class)
    if not class then return nil end
    local t = _G.LOCALIZED_CLASS_NAMES_MALE
    if type(t) == "table" and t[class] then return t[class] end
    return class:sub(1, 1) .. class:sub(2):lower()
end

--- "Warlock 24 · 6d": class, level and when it was last played (red
--- when old, as everywhere).
function Shop:Meta(row)
    local parts = {}
    local c = className(row.class)
    if c or row.level then parts[#parts + 1] = (c or "") .. (row.level and ((c and " " or "") .. row.level) or "") end
    local Alts = F.Alts
    if Alts and Alts.AgeText then
        local ok, age = pcall(Alts.AgeText, Alts, row.key, "seen", { color = true })
        if ok and age and age ~= "" then parts[#parts + 1] = age end
    end
    if row.mailable == false then
        local why = Alts and Alts.REASON_TEXT and row.reason and Alts.REASON_TEXT[row.reason]
        parts[#parts + 1] = A.ccRole("danger") .. (why or "can't mail") .. "|r"
    end
    return table.concat(parts, " \194\183 ")
end

--- What happens to what you buy for `name`, in one sentence: set aside
--- in your bags (Bags with alt groupings, A.SetsAside), or noted on its
--- tooltip (Tooltip.lua's "Bought for", when that line shows) for you to
--- mail.
function Shop.BoughtText(name)
    if A.SetsAside("auction") then
        return "What you buy here is set aside for " .. name .. " in your bags, ready to mail."
    end
    local TT = A.Tooltip
    if TT and TT.ShowsBoughtFor and TT.ShowsBoughtFor() then
        return "What you buy here is noted for " .. name .. " - its tooltip says so. Mail it to them."
    end
    return "What you buy here is for " .. name .. " - mail it to them."
end

--- How old that alt's gear read is, for the status line and tooltips:
--- "gear 2d" or "gear not seen yet".
function Shop:GearAge(key)
    local Alts = F.Alts
    if not (key and Alts and Alts.Age and Alts.AgeText) then return nil end
    local ok, _, state = pcall(Alts.Age, Alts, key, "equip")
    if not ok then return nil end
    if state == "never" then return "gear not seen yet" end
    local ok2, text = pcall(Alts.AgeText, Alts, key, "equip", { color = true })
    if not ok2 or not text or text == "" then return nil end
    return "gear " .. text
end

-- The menu: You, then every alt with its class, level and age.
local function menuItems()
    local cur = Shop:Target()
    -- (The menu's own title says "Shopping for".)
    local items = {}
    local _, myClass = UnitClass("player")
    local mine = F.CharacterName and F.CharacterName() or nil
    items[#items + 1] = { text = "You" .. (mine and ("  " .. A.ccRole("textDim") .. mine .. "|r") or ""),
        meta = (className(myClass) or "") .. " " .. tostring(UnitLevel("player") or ""),
        selected = cur == nil, fn = function() Shop:Set(nil) end }
    for _, row in ipairs(Shop:Rows()) do
        local key = row.key
        local ok, name = pcall(F.Alts.Name, F.Alts, row, { tag = true })
        items[#items + 1] = { text = ok and name or row.display or key, meta = Shop:Meta(row),
            selected = cur == key, fn = function() Shop:Set(key) end }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = "Your characters...", fn = function()
        if F.Settings and F.Settings.Show then F.Settings:Show("core", "alts") end
    end }
    return items
end

function Shop:OpenMenu(anchor)
    if not W.Menu then return end
    W:Menu(anchor, menuItems, {
        title = "Shopping for",
        subtitle = A.SetsAside("auction")
            and "Browse compares gear for them; what you buy is set aside for them in your bags"
            or "Browse compares gear for them; mail them what you buy",
        width = 280, autoHide = 1.5,
    })
end

local ARROW_DOWN = "Interface\\Buttons\\Arrow-Down-Up"

--- The header button: "SHOPPING FOR: YOU" with a little arrow, lit while
--- it's an alt. Hidden with no alts to pick.
function Shop:BuildButton(f)
    local b = f:AddHeaderButton(A.BLIZZ and "Shopping for: You" or "SHOPPING FOR: YOU", 170,
        function(btn) Shop:OpenMenu(btn) end)
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(ARROW_DOWN)
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    b.fgArrow = arrow
    if b.label then
        b.label:ClearAllPoints()
        b.label:SetPoint("CENTER", b, "CENTER", -6, 0)
    end
    b:HookScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
        local key = Shop:Target()
        Kit.TipLine("Shopping for: " .. Shop:Name(key), "tipTitle")
        if key then
            Kit.TipLine("Browse's UPGRADE column and the Usable / Upgrades filters follow "
                .. Shop:Name(key) .. "'s gear, stats and level"
                .. (Shop:GearAge(key) and (" (" .. Shop:GearAge(key) .. ")") or "") .. ".", "tipBody", true)
            Kit.TipLine(Shop.BoughtText(Shop:Name(key)), "tipBody", true)
        else
            Kit.TipLine(A.SetsAside("auction")
                and "Pick one of your other characters to compare gear for them and set what you buy aside for them."
                or "Pick one of your other characters to compare gear for them and note what you buy for them.",
                "tipBody", true)
        end
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    self.button = b
    self.frame = f
    self:Refresh()
    return b
end

--- Show the button only with alts to pick, and say who it is.
function Shop:Refresh()
    local b = self.button
    if not b then return end
    local any = #self:Rows() > 0
    local key = self:Target()
    local name = self:Name(key)
    local text = A.BLIZZ and ("Shopping for: " .. name) or string.upper("Shopping for: " .. name)
    b:SetText(text)
    local w = 170
    if b.label and b.label.GetStringWidth then
        local sw = tonumber(b.label:GetStringWidth()) or 0
        w = math.max(150, math.min(280, math.floor(sw + 40)))
    end
    local resized = b:GetWidth() ~= w
    if resized then b:SetWidth(w) end
    if W.SetButtonActive then pcall(W.SetButtonActive, b, key ~= nil) end
    -- Showing or hiding lays the bar out by itself; a new width doesn't.
    if (b:IsShown() and true or false) ~= any then
        b:SetShown(any)
    elseif resized and self.frame and self.frame.LayoutTitleBar then
        self.frame.LayoutTitleBar()
    end
end

-- Core's alt data changed: pick again from what's there now. Browse is
-- told (SHOP_FOR_DATA) when it may be the target's own data, so its
-- comparisons are worked out again.
local function altsChanged(changedKey, section)
    local before = Shop:Target()
    Shop:Invalidate()
    Shop:Refresh()
    local after = Shop:Target()
    if before ~= after then
        A:Fire("SHOP_FOR", after)
    elseif after and (changedKey == nil or changedKey == after)
        and not (section and A.ALT_NOT_GEAR and A.ALT_NOT_GEAR[section]) then
        -- (A letter on its way to it, its bags read: its gear is the same,
        -- so Browse's comparisons stay.)
        A:Fire("SHOP_FOR_DATA", after)
    end
end

if F.Registry and F.Registry.On then
    F.Registry:On("FG_ALTS_CHANGED", function(key, section)
        -- Your own reads don't change who you can shop for.
        if key ~= nil and key == (F.PlayerKey and F.PlayerKey()) and section ~= "forgotten" then return end
        -- A purchase noted for an alt changes nothing here.
        if section == "intents" then return end
        altsChanged(key, section)
    end)
    F.Registry:On("FG_ALT_SETTINGS_CHANGED", function(key) altsChanged(key) end)
    F.Registry:On("FG_ALT_FORGOTTEN", function(key)
        local db = A.CharDB()
        if key and db.shopFor == key then
            -- Read who it was first: cleared, altsChanged would see You
            -- before and after and tell Browse nothing.
            local before = Shop:Target()
            db.shopFor = nil
            Shop:Invalidate()
            Shop:Refresh()
            if before ~= nil then A:Fire("SHOP_FOR", nil) end
            return
        end
        altsChanged(key)
    end)
    F.Registry:On("FG_ALT_RENAMED", function(old, new)
        local db = A.CharDB()
        if old and db.shopFor == old then db.shopFor = new end
        altsChanged(new)
    end)
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if (moduleKey == "core" or moduleKey == nil)
            and (path == nil or (type(path) == "string" and string.find(path, "^alts%."))) then
            altsChanged()
        end
    end)
end

----------------------------------------------------------------- Build

-- The page tabs: 110 px each, 6 apart, 30 tall.
local TAB_W, TAB_H, TAB_GAP = 110, 30, 6

--- The window's width. A list text size above Normal widens it by as much
--- as the lists grow, so every column still fits - the name column too,
--- where a stack's "to here: <total>" goes. Smaller text keeps the width
--- (the narrower columns leave the names more room).
local function windowWidth()
    local f = A.Kit.LockTextScale()
    if f <= 1 then return WIDTH end
    return WIDTH + math.floor((WIDTH - 2 * PAD) * (f - 1) + 0.5)
end

function Window:Build()
    if self.frame then return self.frame end

    local f = W:Window({
        name = "ForeverForgeAuctionFrame",
        width = windowWidth(), height = HEIGHT,
        strata = "HIGH",
        -- Blizzard: the title in the metal strip / the classic band.
        title = A.BLIZZ and "Auction House" or "AUCTION HOUSE",
        icon = (not A.BLIZZ) and M.texture.logo or nil,
        toolbar = TOOLBAR_H,
        posFormat = "center",
        getPos = function() return A.CharDB().pos end,
        setPos = function(pos)
            A.CharDB().pos = pos and { x = pos.x, y = pos.y } or nil
        end,
        scale = function() return A.Kit.ReadScale("window.scale") end,
        -- Escape closes Blizzard's window (still open behind ours), which
        -- ends the session and hides this one, as before.
        escClose = false,
        onClose = function() C_AuctionHouse.CloseAuctionHouse() end,
        -- Closing ours for any reason other than a swap closes the auction house.
        onHide = function()
            W.ClosePopup()
            if not Window.swapping and A.IsOpen() then C_AuctionHouse.CloseAuctionHouse() end
        end,
    })
    self.frame = f

    -- Header buttons, right to left from the X. "BLIZZARD UI" would read
    -- as the skin in Blizzard's: it is the game's own auction window.
    f:AddHeaderButton(A.BLIZZ and "BLIZZARD'S AH" or "BLIZZARD UI", 110,
        function() Window:UseBlizzard() end, "Blizzard's auction house",
        "Switch to Blizzard's window. Its ForeverForge AH button brings you back. The window you used last opens next time.")
    f:AddHeaderButton("SETTINGS", 90, function() F.Settings:Show("auction") end)
    -- Who you're shopping for (only there with alts to pick).
    Shop:BuildButton(f)

    -- The page tabs (the core's tab bar) on a row of their own, under the
    -- title bar and its buttons, lined up with the pages under them. They
    -- shared the toolbar row with the header buttons until 2.8.0: five tabs
    -- (Market) and the Blizzard skins' buttons didn't fit on one row
    -- (Walord 11-13), so the tabs got the whole width of a second row.
    local items = {}
    for _, page in ipairs(self.order) do items[#items + 1] = { page.key, string.upper(page.name), TAB_W } end
    local holder = F.NewFrame("Frame", nil, f)
    local row = W:Tabs(holder, items, function(key) Window:Select(key) end, { height = TAB_H, gap = TAB_GAP })
    local lead = A.BLIZZ and 0 or math.max(0, PAD - 6)
    row:SetPoint("LEFT", holder, "LEFT", lead, 0)
    holder:SetSize(lead + math.max(1, row:GetWidth() or 1), row:GetHeight() or (TAB_H + 2))
    self.tabRow = row
    self.tabs = row.buttons
    self.tabHolder = holder

    -- The pages: as big as they were under the old header, whatever the
    -- skin's title bar takes - plus the tab row (the window's height follows).
    local content = F.NewFrame("Frame", nil, f)
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, FOOTER_H)
    self.content = content
    local TAB_ROW = (row:GetHeight() or (TAB_H + 2)) + 4
    local placedAt
    -- Again whenever the title bar's height may have changed (a header
    -- button added later moves the skin's buttons onto a toolbar row).
    local function placeRows()
        local barTop = f:ContentTop()
        if placedAt == barTop then return end
        placedAt = barTop
        holder:ClearAllPoints()
        holder:SetPoint("TOPLEFT", f, "TOPLEFT", PAD - lead, -(barTop + 2))
        local top = barTop + TAB_ROW + CONTENT_GAP
        content:ClearAllPoints()
        content:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
        content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, FOOTER_H)
        f:SetHeight(HEIGHT + top - CONTENT_TOP)
    end
    -- The toolbar row only while header buttons sit on it (the Blizzard
    -- skins); the ForeverForge skin keeps them in the title bar, and an
    -- empty row would just push the tabs down.
    if f.SetToolbarShown then f:SetToolbarShown(false) end
    placeRows()
    Window.PlaceRows = placeRows
    f:HookScript("OnShow", function()
        placeRows()
        C_Timer.After(0, placeRows)
    end)
    local skinned = A.BLIZZ

    local money = M:Label(f, "", "mono", 13, M.color.text)
    money:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 13)
    self.money = money

    -- A full scan by hand, beside your gold - with "scan when you open it"
    -- off it's the only way (holyjezus, 10-04). Shows the server's
    -- 15-minute wait while it runs down.
    local scanBtn = W:Button(f, "SCAN AH", "ghost", 104, 22)
    scanBtn:SetPoint("RIGHT", money, "LEFT", -14, 0)
    scanBtn:SetScript("OnClick", function()
        local ok, why = A.Market:ScanNow()
        if not ok then A.Say("no full scan: " .. (why or "not now.")) end
    end)
    -- When to use it (Equinox 11-24: "Do you really need to run a full AH
    -- scan more than once or twice a day?" - no: A.Market.SCAN_TIP).
    W.AttachTooltip(scanBtn, "Full auction house scan", A.Market.SCAN_TIP)
    local nextTick = 0
    scanBtn:SetScript("OnUpdate", function(b)
        if GetTime() < nextTick then return end
        nextTick = GetTime() + 1
        local text
        if A.Market:Scanning() then
            text = "SCANNING"
        else
            local wait = A.Market:NextScanIn()
            text = wait > 0 and ("SCAN IN " .. math.ceil(wait / 60) .. "m") or "SCAN AH"
        end
        if b.lastText ~= text then
            b.lastText = text
            b:SetText(text)
        end
    end)
    self.scanBtn = scanBtn

    -- The full-scan progress bar, in the middle of the bottom bar. Only
    -- there while a scan runs (and a few seconds after, to say it's done).
    local bar = F.NewFrame("Frame", nil, f)
    bar:SetSize(420, 20)
    bar:SetPoint("BOTTOM", f, "BOTTOM", 0, 10)
    M:CreatePanel(bar, "inset")
    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 2, -2)
    bar.fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2, 2)
    bar.fill:SetWidth(1)
    -- ForeverForge: a flat teal wash. Blizzard: its status bar texture, in
    -- its gold. Drawn by the core's M:ApplyBar, the way every bar in the
    -- suite is painted (or here, with an older core).
    local BLIZZ_BAR = "Interface\\TargetingFrame\\UI-StatusBar"
    local barTint = skinned and { M.color.accent[1], M.color.accent[2], M.color.accent[3], 0.7 }
        or { 0.31, 0.84, 0.82, 0.45 }
    if M.ApplyBar then
        M:ApplyBar(bar.fill, skinned and { kind = "file", value = BLIZZ_BAR } or nil, barTint)
    else
        bar.fill:SetTexture(skinned and BLIZZ_BAR or M.texture.blank)
        bar.fill:SetVertexColor(barTint[1], barTint[2], barTint[3], barTint[4])
    end
    bar.text = M:Label(bar, "", "body", 12, M.color.text)
    bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    bar:Hide()
    self.scanBar = bar

    local status = M:Label(f, "", "body", 12, M.color.textDim)
    status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 13)
    status:SetPoint("RIGHT", bar, "LEFT", -12, 0)
    status:SetJustifyH("LEFT")
    self.status = status

    local width = bar:GetWidth() - 4
    local holdUntil = 0
    local function setFill(frac)
        bar.fill:SetWidth(math.max(1, width * math.min(1, math.max(0, frac))))
    end
    function bar:Say(text, frac, hold)
        self.text:SetText(text)
        setFill(frac or 0)
        holdUntil = hold and (GetTime() + hold) or 0
        self:Show()
    end
    bar:SetScript("OnUpdate", function(self)
        local phase, done, total = A.Market:Progress()
        if phase == "waiting" then
            self.text:SetText("Full AH scan - asking the server...")
            setFill(0.02)
        elseif phase == "reading" and total > 0 then
            self.text:SetText(string.format("Full AH scan in progress - %d%%  (%d of %d auctions)",
                math.floor(done / total * 100), done, total))
            setFill(done / total)
        elseif phase == "finishing" then
            self.text:SetText("Full AH scan - working out prices...")
            setFill(1)
        elseif GetTime() > holdUntil then
            self:Hide()
        end
    end)

    return f
end

function Window:SetStatus(text) if self.status then self.status:SetText(text or "") end end

function Window:UpdateMoney()
    if self.money then self.money:SetText(A.Money(GetMoney())) end
end

--- A page's frame and view, built the first time.
function Window:EnsurePage(key)
    local page = self.pages[key]
    if not page then return nil end
    if not page.frame then
        page.frame = F.NewFrame("Frame", nil, self.content)
        page.frame:SetAllPoints(self.content)
        page.view = page.build(page.frame) or {}
    end
    return page
end

function Window:Select(key)
    local page = self.pages[key] or self.order[1]
    if not page then return end
    -- Posting popped out beside the window (UI/SoldView.lua): its tab
    -- brings that window forward instead.
    local SV = A.SoldView
    local popped = SV and SV.out
    if popped and page.key == "post" then
        if SV.pop then SV.pop:Raise() end
        self.tabRow:Select(self.current or "browse")
        return
    end
    for k, p in pairs(self.pages) do
        if p.frame and not (popped and k == "post") then p.frame:SetShown(k == page.key) end
    end
    self.tabRow:Select(page.key)
    self:EnsurePage(page.key)
    page.frame:Show()
    self.current = page.key
    A.CharDB().lastTab = page.key
    self:SetStatus("")
    if page.view.OnShow then page.view:OnShow() end
end

function Window:Current() return self.current end

function Window:Show()
    local f = self:Build()
    self:UpdateMoney()
    f:Show()
    self:Select(self.current or A.CharDB().lastTab or "browse")
end

function Window:Hide()
    if self.frame and self.frame:IsShown() then
        self.swapping = true
        self.frame:Hide()
        self.swapping = false
    end
end

----------------------------------------------------------------- Events

--- Is ours the window that opens? (Settings: Window > Open with.)
local function opensOurs()
    if not (F.Widgets and F.Widgets.Window) then return false end
    local mode = A.Get("window.open", "last")
    return mode == "ours" or (mode == "last" and A.CharDB().lastUI ~= "blizzard")
end

-- No flash of Blizzard's window: it shows itself the moment the auction
-- house opens, and ours only shrinks it away a frame later, so it is made
-- invisible right as it shows. (Its frame only exists once Blizzard's
-- auction house addon has loaded - the first time you open the AH.)
local function quietBlizzard()
    local b = blizzardFrame()
    if not b or Window.quietHooked then return end
    Window.quietHooked = true
    b:HookScript("OnShow", function(self)
        if opensOurs() and not Window.swapping then self:SetAlpha(0) end
    end)
end
quietBlizzard()
do
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("ADDON_LOADED")
    watch:SetScript("OnEvent", function(self, _, name)
        if name == "Blizzard_AuctionHouseUI" then
            quietBlizzard()
            self:UnregisterEvent("ADDON_LOADED")
        end
    end)
end

A:On("OPENED", function()
    -- This window is built on the suite's window shell (ForeverForge 1.27.0).
    -- With an older core, Blizzard's auction house is left as it is and chat
    -- says why, once.
    if not (F.Widgets and F.Widgets.Window) then
        if not A.toldCoreOld then
            A.toldCoreOld = true
            A.Say("this version needs ForeverForge 1.27.0 or newer - update it to use the ForeverForge auction window.")
        end
        return
    end
    quietBlizzard()
    -- Blizzard's window is created and shown in response to the same event,
    -- so wait a frame for it to exist.
    C_Timer.After(0, function()
        if not A.IsOpen() then return end
        Window:AttachToBlizzard()
        local useOurs = opensOurs()
        if useOurs then
            Window:HideBlizzard()
            Window:Show()
        else
            Window:ShowBlizzard()
        end
        -- A neutral auction house (Booty Bay, Gadgetzan, Everlook) keeps
        -- its own prices: say which one this is.
        local f = Window.frame
        if f and f.SetTitle then
            local neutral = A.Market and A.Market.IsNeutral and A.Market.IsNeutral()
            local t = A.BLIZZ and "Auction House" or "AUCTION HOUSE"
            if neutral then t = A.BLIZZ and "Neutral Auction House" or "NEUTRAL AUCTION HOUSE" end
            pcall(f.SetTitle, f, t)
        end
    end)
end)

A:On("CLOSED", function()
    Window:Hide()
    Window:ShowBlizzard()
end)

A:On("PLAYER_MONEY", function() Window:UpdateMoney() end)

A:On("MARKET_SCAN_STARTED", function()
    if Window.scanBar then Window.scanBar:Say("Full AH scan - asking the server...", 0.02) end
end)
A:On("MARKET_UPDATED", function()
    if Window.scanBar then
        Window.scanBar:Say(string.format("Full AH scan done - %d items priced", A.Market.lastScanItems or 0), 1, 5)
    end
end)
A:On("MARKET_SCAN_FAILED", function(why)
    if not Window.scanBar then return end
    if why then
        -- 2.8.15: another addon asked for its own full scan - ours stood aside.
        Window.scanBar:Say("Full AH scan: another addon started its own full scan, so ours stood aside (one per 15 min per account)", 0, 5)
        return
    end
    if Window.scanBar then
        Window.scanBar:Say("Full AH scan: no answer from the server in 2 minutes. Another auction addon may have used this account's scan (one per 15 min) - it tries again next time", 0, 5)
    end
end)

--- Key binding: post the next item, buy the next sniper find, or cancel
--- the next undercut auction - whichever tab is open.
function A.BindingNext()
    if not (Window.frame and Window.frame:IsShown()) then return end
    if Window.current == "post" then
        A.Post:Next()
    elseif Window.current == "snipe" then
        A.Sniper:Next()
    elseif Window.current == "mine" then
        A.Owned:Cancel(A.Owned:NextUndercut())
    end
end

--- Key binding (Parzival 11-19, no key by default): PASS on the sniper's
--- current find - the same as the PASS button. Nothing protected is
--- touched, so it's safe in or out of combat; with no find waiting (or the
--- sniper stopped / watching only) it does nothing.
function A.BindingPass()
    local S = A.Sniper
    if S and S.PassFind then return S.PassFind() end
end
