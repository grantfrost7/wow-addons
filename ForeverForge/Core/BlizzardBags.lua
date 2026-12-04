--[[---------------------------------------------------------------------------
    ForeverForge - Core/BlizzardBags.lua

    Lets you move Blizzard's own bag windows, with a lock/unlock toggle.

    The bag frames are already movable, but every time a bag opens, closes or
    changes size Blizzard calls UpdateContainerFrameAnchors(), which stacks
    them back into the bottom-right corner: the first bag is pinned to the
    screen and each other bag hangs off the one before it. (Forever uses the
    Mainline ContainerFrame.lua for this - checked against the Gethe
    wow-ui-source forever branch.)

    So instead of fighting every bag, this moves only the first one. After
    Blizzard stacks them, a post-hook re-pins the first bag to an invisible
    anchor frame we own; the rest of the stack follows it as usual, columns
    and all. Dragging any bag while unlocked drags that anchor.

    Settings live in the core schema under "blizzBags" (see Core/Init.lua).
    The saved position is { x, y }: the stack's bottom-right corner, measured
    from the bottom-right of the screen. No position means Blizzard's default.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local BB = {}
F.BlizzardBags = BB

local anchor              -- invisible frame the stack is pinned to
local hooked = {}         -- bag frames we have wired for dragging
local outlines = {}       -- frame -> highlight shown while unlocked
local dragging = false

local function store() return F.Config and F.Config:GetStore("core") end

local function isUnlocked()
    local s = store()
    return s and s:Get("blizzBags.unlocked", false) or false
end

local function savedPos()
    local s = store()
    local p = s and s:Get("blizzBags.pos")
    if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" then
        return p
    end
end

local function shownBags()
    if ContainerFrameSettingsManager and ContainerFrameSettingsManager.GetBagsShown then
        return ContainerFrameSettingsManager:GetBagsShown() or {}
    end
    return {}
end

local function allBagFrames()
    local list = {}
    if ContainerFrameCombinedBags then list[#list + 1] = ContainerFrameCombinedBags end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local f = _G["ContainerFrame" .. i]
        if f then list[#list + 1] = f end
    end
    return list
end

-- Container frames are not protected, but play it safe if that ever changes.
local function canTouch(frame)
    return not (InCombatLockdown and InCombatLockdown() and frame.IsProtected and frame:IsProtected())
end

---------------------------------------------------------------------- Anchor

local function ensureAnchor()
    if anchor then return anchor end
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(1, 1)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    return anchor
end

local function placeAnchor(x, y)
    ensureAnchor()
    anchor:ClearAllPoints()
    anchor:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", x, y)
end

--- Pin the first shown bag to our anchor. Called after Blizzard re-stacks.
local function repin()
    local pos = savedPos()
    if not pos and not dragging then return end

    local first = shownBags()[1]
    if not first or not canTouch(first) then return end

    if not dragging then placeAnchor(pos.x, pos.y) end
    first:ClearAllPoints()
    first:SetPoint("BOTTOMRIGHT", ensureAnchor(), "BOTTOMRIGHT", 0, 0)
end

--------------------------------------------------------------------- Dragging

local function onDragStart(frame)
    if not isUnlocked() then return end
    local first = shownBags()[1]
    if not first or not canTouch(first) then return end

    -- Start the anchor exactly where the stack's corner is now, so nothing
    -- jumps when the drag begins.
    local ui = UIParent:GetEffectiveScale()
    local s = first:GetEffectiveScale()
    local right, bottom = first:GetRight(), first:GetBottom()
    if not right or not bottom then return end
    placeAnchor(right * s / ui - UIParent:GetRight(), bottom * s / ui)

    dragging = true
    repin()
    anchor:StartMoving()
end

local function onDragStop()
    if not dragging then return end
    dragging = false
    anchor:StopMovingOrSizing()

    local x = anchor:GetRight() - UIParent:GetRight()
    local y = anchor:GetBottom()
    local s = store()
    if s then s:Set("blizzBags.pos", { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }) end
    repin()
end

------------------------------------------------------------------- Highlight

local function outline(frame)
    if outlines[frame] then return outlines[frame] end
    local o = CreateFrame("Frame", nil, frame)
    o:SetAllPoints(frame)
    o:SetFrameLevel(frame:GetFrameLevel() + 20)
    o:EnableMouse(false)
    local r, g, b = 0.31, 0.84, 0.82 -- ForeverForge teal #4FD6D2
    -- Blizzard skin: its gold.
    if F.Media:IsBlizzard() then r, g, b = F.Media:RGB(F.Media.color.accent) end
    local function edge(p1, p2, w, h)
        local t = o:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(r, g, b, 0.9)
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 2)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
    edge("TOPLEFT", "BOTTOMLEFT", 2, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 2, nil)
    local tint = o:CreateTexture(nil, "OVERLAY")
    tint:SetAllPoints(o)
    tint:SetColorTexture(r, g, b, 0.08)
    o:Hide()
    outlines[frame] = o
    return o
end

------------------------------------------------------------------ Lock state

--- Wire (or unwire) dragging on every bag frame to match the setting.
function BB:Apply()
    local unlocked = isUnlocked()
    for _, frame in ipairs(allBagFrames()) do
        if canTouch(frame) then
            if not hooked[frame] then
                frame:HookScript("OnDragStart", onDragStart)
                frame:HookScript("OnDragStop", onDragStop)
                frame:HookScript("OnHide", onDragStop)
                hooked[frame] = true
            end
            if unlocked then
                frame:RegisterForDrag("LeftButton")
            else
                frame:RegisterForDrag()
            end
            outline(frame):SetShown(unlocked)
        end
    end
    if not unlocked then onDragStop() end
    repin()
end

function BB:SetUnlocked(on)
    local s = store()
    if s then s:Set("blizzBags.unlocked", on and true or false) end
end

function BB:Reset()
    local s = store()
    -- The FG_SETTING_CHANGED listener below re-stacks the bags.
    if s then s:Set("blizzBags.pos", nil) end
end

-------------------------------------------------------------------- Startup

local loader = CreateFrame("Frame")
F.RegisterEvents(loader, "PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if type(UpdateContainerFrameAnchors) == "function" then
        hooksecurefunc("UpdateContainerFrameAnchors", repin)
    end
    BB:Apply()

    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= "core" then return end
        if path == nil or path == "blizzBags.unlocked" then BB:Apply() end
        if path == "blizzBags.pos" and not dragging and UpdateContainerFrameAnchors then
            UpdateContainerFrameAnchors()
        end
    end)
end)
