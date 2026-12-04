--[[---------------------------------------------------------------------------
    ForeverForge - Core/LootRoll.lua

    Group loot rolls: the Need / Greed / Pass box that comes up when a group
    member loots something worth rolling on.

    For now (the start of our own version):
      * Move it: "Group loot rolls" on Core » Windows (and "Unlock every
        Blizzard window"). Rolls then come up where you put them.
      * Preview it: Core » Windows » Preview the group loot roll, or
        /forge roll. A copy of Blizzard's box with a sample item, so you
        can see it (and drag it into place) without a group.

    Blizzard's box on this client is the modern one: up to four rolls stacked
    in GroupLootContainer, which the game places itself (bottom of the
    screen, with the other managed frames). The rolls grow upward, so the
    spot kept is the bottom of the stack:

        windows.pos.grouploot = { anchor = "BOTTOM", x = its middle, y = its
            bottom }   (UIParent units, from the bottom-left corner)

    Nothing of Blizzard's is replaced or called: the container is only
    moved (it is not a protected frame, so this works in combat too), from
    hooks after the game has placed it. The preview is our own frame made
    from Blizzard's template, with every script of its own taken off - its
    buttons roll on nothing.

    What it's for (2.0, WORLD-04): one line of our own under the item's
    name on each roll - "Upgrade for you", then the best word about your
    alts, in this order: "upgrade for Brandy Mae · 2d", "Pattern · Brandy
    Mae can learn · 2d" (a recipe; F.Alts:LearnersFor, when core has it;
    "has the skill" when it can't tell whether she knows it already),
    "Brandy Mae's Tailoring uses it", "Kara Stone can disenchant". Nothing
    about alts on bind-on-pickup loot (it can't reach them), and never
    advice on which button to press. LR:Caption(link, bop) builds it;
    setting lootRoll.altCaption (core, on).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local LR = {}
F.LootRoll = LR

local KEY = "grouploot"
local SAMPLE = 11288          -- Greater Magic Wand: a green anyone has seen
local SLOT = 100              -- Blizzard's height per roll in the stack

local function store() return F.Config:GetStore("core") end
--- A piece of Blizzard's template (nil when this client's box has no such part).
local function part(t, k)
    local v = type(t) == "table" and t[k] or nil
    return type(v) == "table" and v or nil
end
local function itemInfo(id)
    local get = (F.API and F.API.GetItemInfo) or (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if type(get) ~= "function" then return nil end
    return get(id)
end
local function movable() return F.Windows and F.Windows.On(KEY) end

------------------------------------------------------------ What it's for

local DOT = " \194\183 "
local ENCHANTING = 333

-- Not gear: nothing to compare (as Core/Alts.lua).
local NOT_GEAR = { [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }

local function altsOn()
    local A = F.Alts
    if not (A and A.Enabled and A.List and A.Name and A.AgeText) then return nil end
    return A:Enabled() and A or nil
end

local function aged(A, key, src)
    local age = A:AgeText(key, src, { color = true })
    return age ~= "" and (DOT .. age) or ""
end

--- Is some alt's answer about this gear still loading (its worn piece not
--- in the item cache yet)? BestUpgrades leaves such an alt out quietly.
local function upgradeLoading(A, link)
    if not (A.Upgrade and A.CanReach and A.Me) then return false end
    local me = A:Me()
    for _, row in ipairs(A:List()) do
        if A:CanReach(me, row.key, link) == true then
            local res = A:Upgrade(row.key, link)
            if type(res) == "table" and res.pending then return true end
        end
    end
    return false
end

local RECIPE = 9               -- the item class of patterns, plans, formulas...

--- "Pattern" for "Pattern: Red Linen Robe" (the word the game starts a
--- recipe's name with), else "Recipe".
local function recipeKind(name)
    local kind = type(name) == "string" and name:match("^([^:]+):%s")
    if kind and #kind <= 16 then return kind end
    return "Recipe"
end

--- One F.Alts:LearnersFor entry (Core/Alts.lua): "can" (enough skill and
--- the saved recipe list says it isn't known), "skill" (enough skill, but
--- whether it's known already can't be told: no recipe list, as without
--- ForeverForge Training), "later" (state "low": short of the skill) or
--- "known". Read loosely, so a richer answer from core still fits; an
--- entry that doesn't say counts as "skill", never "can".
local function learnState(e)
    if e.known == true or e.state == "known" or e.state == "knows" then return "known" end
    if e.state == "low" or e.state == "later" or e.state == "soon" or e.now == false or e.canLearn == false then
        return "later"
    end
    local need = tonumber(e.need or e.req or e.reqSkill)
    local have = tonumber(e.skill or e.s)
    if need and have and have < need then return "later" end
    if e.state == "can" or e.canLearn == true or e.now == true then return "can" end
    return "skill"
end

local LEARN_WORDS = { can = " can learn", skill = " has the skill" }

--- "Pattern · Brandy Mae can learn · 2d" for a recipe one of your alts
--- surely can learn, else "Pattern · Brandy Mae has the skill · 2d" when
--- an alt has the skill but whether she knows it already can't be told
--- (core's F.Alts:LearnersFor: included alts of your faction), or nil.
--- Only alts it can be mailed to; you are left out (the game's own
--- tooltip says whether you can).
local function recipePart(A, link, name)
    if not A.LearnersFor then return nil end
    local ok, list = pcall(A.LearnersFor, A, link)
    if not ok or type(list) ~= "table" then return nil end
    local me = A.Me and A:Me()
    local found = {}
    for _, e in ipairs(list) do
        local key = type(e) == "table" and e.key
        if key and key ~= me and not e.isMe then
            local st = learnState(e)
            if LEARN_WORDS[st] and not found[st]
                and (not A.CanReach or A:CanReach(me, key, link) == true) then
                found[st] = key
                if st == "can" then break end
            end
        end
    end
    local st = found.can and "can" or (found.skill and "skill")
    if not st then return nil end
    local key = found[st]
    return recipeKind(name) .. DOT .. A:Name(key) .. LEARN_WORDS[st] .. aged(A, key, "profs")
end
LR.RecipeKind, LR.LearnState = recipeKind, learnState

--- The word about your alts for one item, best first: an upgrade (gear),
--- a recipe an alt can learn, a crafter whose profession uses it (not
--- gear), or an alt who can disenchant it (gear of green quality or
--- better). Second value: true while the item, or an alt's gear, loads
--- (asked again then).
local function altPart(A, link)
    local ok, name, _, quality, _, _, _, _, _, equipLoc, _, _, classID = pcall(itemInfo, link)
    if not ok then return nil end
    if not name then return nil, true end
    local gear = not NOT_GEAR[equipLoc or ""]
    local loading = false
    if gear and A.BestUpgrades then
        local best = A:BestUpgrades(link, { max = 1 })[1]
        if best then return "upgrade for " .. A:Name(best.key) .. aged(A, best.key, "equip") end
        loading = upgradeLoading(A, link)
    end
    if classID == RECIPE then
        local text = recipePart(A, link, name)
        if text then return text, loading end
    end
    if not gear and A.CraftersFor then
        local c = A:CraftersFor(link, { current = true })[1]
        if c and c.name then return A:Name(c.key) .. "'s " .. c.name .. " uses it" .. aged(A, c.key, "profs") end
    end
    if gear and (classID == 2 or classID == 4) and (quality or 0) >= 2 and (quality or 0) <= 4 and A.Prof then
        -- Only alts it can be mailed to (as the upgrade and crafter parts).
        for _, row in ipairs(A:List({ mailableOnly = true })) do
            if A:Prof(row.key, ENCHANTING) then
                return A:Name(row.key) .. " can disenchant" .. aged(A, row.key, "profs"), loading
            end
        end
    end
    return nil, loading
end

--- The caption for a roll: "Upgrade for you · upgrade for Brandy Mae
--- · 2d", or nil. bop: binds when picked up (no alt part then).
--- Second value: true while the item (or an alt's gear) still loads.
function LR:Caption(link, bop)
    if not link or store():Get("lootRoll.altCaption", true) == false then return nil end
    local parts, pending = {}, false
    local UP = F.Upgrade
    if UP and UP.Verdict then
        local ok, verdict, wait = pcall(UP.Verdict, UP, link)
        if ok and verdict == "up" then parts[#parts + 1] = "Upgrade for you"
        elseif ok and wait then pending = true end
    end
    local A = altsOn()
    if A and not bop then
        local text, wait = altPart(A, link)
        if text then parts[#parts + 1] = (#parts == 0) and (text:gsub("^%l", string.upper)) or text end
        if wait then pending = true end
    end
    if #parts == 0 then return nil, pending end
    return table.concat(parts, DOT), pending
end

--- Our line on one of Blizzard's rolls (made once, under the name).
local function captionOf(f)
    if f.fgAltCaption then return f.fgAltCaption end
    local name = part(f, "Name")
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local M = F.Media
    if M and M.ApplyFont and not M:IsBlizzard() then M:ApplyFont(fs, "body", 10) end
    if name then
        fs:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, 4)
    else
        fs:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 60, 10)
    end
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetWidth(200)
    fs:SetTextColor(0.85, 0.85, 0.85)
    fs:Hide()
    f.fgAltCaption = fs
    return fs
end

local function setCaption(f, text)
    if not text and not f.fgAltCaption then return end
    local fs = captionOf(f)
    if text then
        fs:SetText(text)
        fs:Show()
    else
        fs:Hide()
    end
end

--- Fill the line on a real roll from its rollID.
local function showCaption(f)
    local id = f.rollID
    if not id then setCaption(f, nil) return end
    local link = _G.GetLootRollItemLink and _G.GetLootRollItemLink(id)
    local bop
    if _G.GetLootRollItemInfo then bop = select(5, _G.GetLootRollItemInfo(id)) end
    local text, pending = LR:Caption(link, bop)
    f.fgCaptionPending = pending and true or nil
    setCaption(f, text)
end
LR.ShowCaption = showCaption

local function eachRoll(fn)
    for i = 1, (tonumber(_G.NUM_GROUP_LOOT_FRAMES) or 4) do
        local f = _G["GroupLootFrame" .. i]
        if f then fn(f) end
    end
end

--- Every roll on screen again (a setting, gear or alt data changed).
function LR:RefreshCaptions(onlyPending)
    eachRoll(function(f)
        if f:IsShown() and (not onlyPending or f.fgCaptionPending) then pcall(showCaption, f) end
    end)
end

--- The saved spot (bottom middle of the stack), or nil.
local function saved()
    local p = store():Get("windows.pos." .. KEY)
    if type(p) == "table" and p.anchor == "BOTTOM" and tonumber(p.x) and tonumber(p.y) then return p end
    return nil
end

------------------------------------------------------------ The real one

local placing = false
--- Put Blizzard's roll stack on the saved spot (after the game placed it).
local function placeContainer()
    local c = _G.GroupLootContainer
    if placing or not c or not movable() then return end
    local p = saved()
    if not p then return end
    placing = true
    local scale = (c:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    c:ClearAllPoints()
    c:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", p.x / scale, p.y / scale)
    placing = false
end
LR.PlaceContainer = placeContainer

local function hook()
    local c = _G.GroupLootContainer
    if LR.hooked or not c then return end
    LR.hooked = true
    c:HookScript("OnShow", placeContainer)
    if type(_G.GroupLootContainer_Update) == "function" then
        hooksecurefunc("GroupLootContainer_Update", placeContainer)
    end
    -- The bottom frames' holder lays them all out again now and then.
    local holder = c.layoutParent
    if holder and type(holder.Layout) == "function" then hooksecurefunc(holder, "Layout", placeContainer) end
end

local captionsHooked = false
local function hookCaptions()
    if captionsHooked then return end
    captionsHooked = true
    eachRoll(function(f)
        if f.HookScript then
            f:HookScript("OnShow", function(self)
                local ok, err = pcall(showCaption, self)
                if not ok and not LR.captionErrored then
                    LR.captionErrored = true
                    F.Errors.Caught("loot roll notes", err)
                end
            end)
        end
    end)
end

------------------------------------------------------------ The preview

local preview

--- Where the first roll sits now: the stack's bottom middle, UIParent units.
local function currentSpot()
    local p = saved()
    if p and movable() then return p.x, p.y end
    local c = _G.GroupLootContainer
    local ui = UIParent:GetEffectiveScale() or 1
    if c and c:GetNumPoints() > 0 then
        local x, b = c:GetCenter(), c:GetBottom()
        if x and b then
            local s = (c:GetEffectiveScale() or 1) / ui
            return x * s, b * s
        end
    end
    -- Blizzard's default area: middle of the screen, low down.
    return UIParent:GetWidth() / 2, 160
end

local function placePreview()
    local x, y = currentSpot()
    local s = (preview:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    preview:ClearAllPoints()
    preview:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, (y + SLOT / 2) / s)
end

--- Save the preview's spot as the stack's (its first slot's middle, less
--- half a slot).
local function savePreview()
    local x, y = preview:GetCenter()
    if not (x and y) then return end
    local s = (preview:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    store():Set("windows.pos." .. KEY, {
        anchor = "BOTTOM", x = math.floor(x * s + 0.5), y = math.floor(y * s - SLOT / 2 + 0.5),
    })
    placeContainer()
end

--- The sample item on the preview (asked for again when it loads).
local function fill(f)
    local name, _, quality, _, _, _, _, _, _, icon = itemInfo(SAMPLE)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, SAMPLE)
    end
    quality = quality or 2
    icon = icon or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(SAMPLE))
        or "Interface\\Icons\\INV_Misc_QuestionMark"
    local iconFrame, nameFS, border = part(f, "IconFrame"), part(f, "Name"), part(f, "Border")
    local iconTex, iconBorder, count = part(iconFrame, "Icon"), part(iconFrame, "Border"), part(iconFrame, "Count")
    if iconTex then iconTex:SetTexture(icon) end
    local CM = _G.ColorManager
    if iconBorder and type(CM) == "table" and type(CM.GetAtlasDataForLootBorderItemQuality) == "function" then
        local atlas = CM.GetAtlasDataForLootBorderItemQuality(quality)
        if atlas then pcall(iconBorder.SetAtlas, iconBorder, atlas) end
    end
    if nameFS then nameFS:SetText(name or "Greater Magic Wand") end
    local c = type(CM) == "table" and type(CM.GetColorDataForItemQuality) == "function" and CM.GetColorDataForItemQuality(quality)
    if type(c) == "table" and c.r then
        if nameFS then nameFS:SetVertexColor(c.r, c.g, c.b) end
        if border then border:SetVertexColor(c.r, c.g, c.b) end
    end
    if count then count:Hide() end
    -- The note about you and your alts, for the sample.
    if store():Get("lootRoll.altCaption", true) ~= false then
        local _, link = itemInfo(SAMPLE)
        local text = link and LR:Caption(link, false)
        setCaption(f, text or "Notes for you and your alts show here")
    else
        setCaption(f, nil)
    end
end

local function build()
    if preview then return preview end
    local ok, f = pcall(CreateFrame, "Frame", "ForeverForgeLootRollPreview", UIParent, "MKBGroupLootFrameTemplate")
    if not ok or not f then return nil end
    -- The template's own load signed the frame up for the master looter's
    -- menu; a preview must never answer that.
    if EventRegistry and EventRegistry.UnregisterFrameEventAndCallback then
        pcall(EventRegistry.UnregisterFrameEventAndCallback, EventRegistry, "OPEN_MASTER_LOOT_LIST", f)
    end
    for _, s in ipairs({ "OnShow", "OnHide", "OnEvent", "OnUpdate" }) do f:SetScript(s, nil) end
    f:UnregisterAllEvents()
    f.rollID = nil

    -- The buttons look like Blizzard's but roll on nothing.
    local box = part(f, "LootButtonContainer")
    if box then
        local tm = part(box, "TransmogButton")
        if tm then tm:Hide() end
        for _, b in ipairs({ part(box, "NeedButton") or false, part(box, "GreedButton") or false, part(box, "PassButton") or false }) do
            if b then
                b:Show()
                b:Enable()
                b:SetAlpha(1)
                b:SetScript("OnClick", function(self)
                    F.Print("loot roll preview: " .. (self.tooltipText or "button") .. " - a real roll would send it. Preview closed.")
                    LR:HidePreview()
                end)
            end
        end
    end
    local iconFrame = part(f, "IconFrame")
    if iconFrame then
        iconFrame:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetItemByID then GameTooltip:SetItemByID(SAMPLE) end
            GameTooltip:Show()
        end)
        iconFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    -- A caption over it, so it isn't taken for a real roll.
    local cap = F.Media:Label(f, "PREVIEW - drag to move, any button closes it", "mono", 10, F.Media.color.accent)
    cap:SetPoint("BOTTOM", f, "TOP", 0, 6)
    f.fgCaption = cap

    -- The timer runs down and starts again.
    local timer = part(f, "Timer")
    if timer then timer:SetMinMaxValues(0, 60000) end
    local left = 60000
    f:SetScript("OnUpdate", function(self, elapsed)
        left = left - elapsed * 1000
        if left <= 0 then left = 60000 end
        if timer then timer:SetValue(left) end
    end)

    -- Drag it where the rolls should come up.
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    if f.SetDontSavePosition then pcall(f.SetDontSavePosition, f, true) end
    f:SetScript("OnDragStart", function(self)
        if not movable() then
            F.Print("to move the loot rolls, tick Group loot rolls (or Unlock every Blizzard window) in Core \194\187 Windows.")
            return
        end
        self:StartMoving()
        self.fgMoving = true
    end)
    f:SetScript("OnDragStop", function(self)
        if not self.fgMoving then return end
        self.fgMoving = false
        self:StopMovingOrSizing()
        if self.SetUserPlaced then pcall(self.SetUserPlaced, self, false) end
        savePreview()
    end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Group loot roll - preview", 1, 1, 1)
        GameTooltip:AddLine(movable() and "Drag it to where rolls should come up."
            or "Tick Group loot rolls in Core \194\187 Windows to move it.", F.Media:RGB(F.Media.color.tipBody))
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)

    preview = f
    return f
end

function LR:ShowPreview()
    local f = build()
    if not f then
        F.Print("loot roll preview: Blizzard's group loot box isn't on this client.")
        return
    end
    fill(f)
    placePreview()
    f:Show()
    -- The sample's name and icon, once the game has them.
    if not itemInfo(SAMPLE) then C_Timer.After(1, function() if f:IsShown() then fill(f) end end) end
end

function LR:HidePreview()
    if preview then preview:Hide() end
end

function LR:TogglePreview()
    if preview and preview:IsShown() then self:HidePreview() else self:ShowPreview() end
end

function LR:PreviewShown() return preview ~= nil and preview:IsShown() end

------------------------------------------------------------ Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "GET_ITEM_INFO_RECEIVED", "PLAYER_EQUIPMENT_CHANGED")
ev:SetScript("OnEvent", function(_, event)
    if event == "GET_ITEM_INFO_RECEIVED" then
        if captionsHooked then LR:RefreshCaptions(true) end
        return
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if captionsHooked then LR:RefreshCaptions() end
        return
    end
    hook()
    hookCaptions()
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= "core" and moduleKey ~= nil then return end
        if path == nil or path == "windows.all" or path == "windows." .. KEY or path == "windows.pos." .. KEY then
            placeContainer()
        end
        if path == nil or path == "lootRoll.altCaption" or (path and (path:find("^alts%.") or path:find("^upgrades%."))) then
            LR:RefreshCaptions()
            if preview and preview:IsShown() then fill(preview) end
        end
    end)
    F.Registry:On("FG_ALTS_CHANGED", function() LR:RefreshCaptions() end)
end)
