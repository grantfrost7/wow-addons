--[[---------------------------------------------------------------------------
    ForeverForge - UI/PopupAtMouse.lua

    Blizzard's yes/no boxes at the mouse (Core » General, off by default).

    "Replace this enchant?", "Delete this item?", "Bind it to you?" - the
    game puts every one of these at the top of the screen, a long way from
    where you just clicked. With this on, a box that answers a click opens
    just above the mouse, its buttons right under your pointer:

      - Always wholly on screen: near the top it opens below the mouse
        instead, near a side it slides inward.
      - Two boxes at once stack away from the mouse, the first nearest.
      - Only boxes that come up right after a click move. One that turns
        up on its own (a group invite, the release-spirit box) stays where
        the game puts it, so it never lands under a mouse that is busy.
      - Boxes Blizzard pins to a window of their own are left alone.

    Only the box's place changes - never its buttons or what they do - so
    Yes still runs Blizzard's own code, in combat too.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local P = {}
F.PopupAtMouse = P

local GAP = 10          -- between the mouse and the box, in UI units
local CLICK_WINDOW = 1  -- seconds: a box this soon after a click answers it

local function store() return F.Config:GetStore("core") end
function P.Enabled() return store():Get("general.popupAtMouse", false) and true or false end

-- When the mouse was last pressed. Without the event (an older client)
-- every box counts as answering a click.
local lastClick = 0
local clickKnown = false
local clicks = CreateFrame("Frame")
if F.RegisterEvents then
    F.RegisterEvents(clicks, "GLOBAL_MOUSE_DOWN", "GLOBAL_MOUSE_UP")
else
    pcall(clicks.RegisterEvent, clicks, "GLOBAL_MOUSE_DOWN")
    pcall(clicks.RegisterEvent, clicks, "GLOBAL_MOUSE_UP")
end
clickKnown = clicks.IsEventRegistered and clicks:IsEventRegistered("GLOBAL_MOUSE_DOWN") and true or false
clicks:SetScript("OnEvent", function() lastClick = GetTime() end)

--- Did this box come from something you just did? A click a moment ago,
--- or a spell still waiting for its target (an enchant asking "replace
--- this one?" is shown while the spell is aimed at the item).
local function afterClick()
    if not clickKnown then return true end
    if SpellIsTargeting and SpellIsTargeting() then return true end
    return GetTime() - lastClick <= CLICK_WINDOW
end

-- What happened to the last box, for /forge popup.
local last = "no box seen since login"
local hooks = {}
function P.Status()
    return "Hooked: " .. (#hooks > 0 and table.concat(hooks, ", ") or "nothing") ..
        (clickKnown and "" or " (no click events - every box moves)") .. ". Last box: " .. last .. "."
end

-- Boxes we moved, so a second box (or a resize) re-stacks them together.
local ours = {}

local function movable(d)
    if not (d and d:IsShown()) or d.hasFixedPosition or d.special then return false end
    if d.IsProtected and d:IsProtected() and InCombatLockdown() then return false end
    return true
end

--- Stack the boxes we own at the mouse, kept on screen. Everything here is
--- in screen pixels, then turned into each box's own units.
local function place(anchorX, anchorY)
    local list, others = {}, {}
    if StaticPopup_ForEachShownDialog then
        StaticPopup_ForEachShownDialog(function(d)
            if ours[d] and movable(d) then
                list[#list + 1] = d
            elseif movable(d) then
                others[#others + 1] = d
            end
        end)
    end
    if #list == 0 then return end

    -- Boxes left at the top keep Blizzard's own stack there - one may have
    -- been hung under a box that is moving to the mouse.
    local prev
    for _, d in ipairs(others) do
        d:ClearAllPoints()
        if prev then
            d:SetPoint("TOP", prev, "BOTTOM", 0, 0)
        else
            d:SetPoint("TOP", d:GetParent() or UIParent, "TOP", 0, d.topOffset or -135)
        end
        prev = d
    end

    local ui = UIParent:GetEffectiveScale()
    local sw, sh = UIParent:GetWidth() * ui, UIParent:GetHeight() * ui
    local total, widest = 0, 0
    for _, d in ipairs(list) do
        local s = d:GetEffectiveScale()
        total = total + d:GetHeight() * s
        widest = math.max(widest, d:GetWidth() * s)
    end
    local gap = GAP * ui
    local x, y = anchorX, anchorY

    -- Above the mouse if it fits, else below; then held inside the screen.
    local up = y + gap + total <= sh
    local bottom = up and (y + gap) or (y - gap - total)
    bottom = math.max(0, math.min(sh - total, bottom))
    local cx = math.max(widest / 2, math.min(sw - widest / 2, x))

    -- The first box nearest the mouse.
    local cur = up and bottom or (bottom + total)
    for _, d in ipairs(list) do
        local s = d:GetEffectiveScale()
        local h = d:GetHeight() * s
        d:ClearAllPoints()
        if up then
            d:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", cx / s, cur / s)
            cur = cur + h
        else
            d:SetPoint("TOP", UIParent, "BOTTOMLEFT", cx / s, cur / s)
            cur = cur - h
        end
    end
end

local anchor   -- where the mouse was when the first of the stack opened

local function onShow(which)
    last = tostring(which) .. " - "
    if not P.Enabled() then last = last .. "setting off" return end
    -- The box just shown is the last one in Blizzard's list.
    local newest
    if StaticPopup_ForEachShownDialog then
        StaticPopup_ForEachShownDialog(function(d) if d:IsShown() then newest = d end end)
    end
    for d in pairs(ours) do if not d:IsShown() then ours[d] = nil end end
    if not movable(newest) then
        last = last .. (newest and (newest.hasFixedPosition and "pinned by Blizzard" or "can't move it now") or "no box shown")
        return
    end
    if not ours[newest] then
        if not afterClick() then last = last .. "not right after a click, left at the top" return end
        if next(ours) == nil then
            local cx, cy = GetCursorPosition()
            anchor = { cx, cy }
        end
        ours[newest] = true
    end
    if anchor then
        place(anchor[1], anchor[2])
        last = last .. "moved to the mouse"
    end
end

local function restack()
    if not (P.Enabled() and anchor) then return end
    for d in pairs(ours) do if not d:IsShown() then ours[d] = nil end end
    if next(ours) == nil then anchor = nil return end
    place(anchor[1], anchor[2])
end

-- After Blizzard has placed, sized and shown the box: same frame, so it
-- never shows at the top first.
local function hookShow()
    if P.hooked or not StaticPopup_Show then return end
    P.hooked = true
    hooksecurefunc("StaticPopup_Show", onShow)
    hooks[#hooks + 1] = "StaticPopup_Show"
end
hookShow()
-- Not there yet at load (it should be): try again once logged in.
if not P.hooked then
    local w = CreateFrame("Frame")
    w:RegisterEvent("PLAYER_LOGIN")
    w:SetScript("OnEvent", function() hookShow() end)
end
-- Blizzard re-places the rest when one box goes or text changes size.
if StaticPopup_SetUpPosition then
    hooksecurefunc("StaticPopup_SetUpPosition", function()
        -- Mid-show the new box isn't sized yet: StaticPopup_Show's hook
        -- does that one. Here only boxes already ours are put back.
        if anchor then C_Timer.After(0, restack) end
    end)
end
if StaticPopup_ResizeShownDialogs then hooksecurefunc("StaticPopup_ResizeShownDialogs", restack) end
-- One closed: close up the gap it left.
if PopupEventManager and PopupEventManager.RegisterCallback then
    pcall(PopupEventManager.RegisterCallback, PopupEventManager, "PopupClosed", function() C_Timer.After(0, restack) end, P)
end
