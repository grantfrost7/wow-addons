--[[---------------------------------------------------------------------------
    ForeverForge - Core/WorldRefresh.lua

    World refresh notice (Walord, 11-05). Group with someone on another
    layer and the game moves you to theirs: it counts down (up to 30
    minutes), then refreshes the world around you - or does it at once if
    you ask. Blizzard says so in a small "social toast" stacked above the
    left chat window (Blizzard_SocialToast: ShardTransferImminentFrame), easy
    to miss, and its only way to refresh now is clicking the toast's text
    for a popup with a Refresh Now button.

    This puts it at the top center of the screen instead: the countdown in
    big letters and a REFRESH NOW button right there (out of combat - the
    game refuses in a fight, so the button says so). Blizzard's toast steps
    aside while ours shows. The x tucks ours away until the next refresh.
    Core » Tweaks: "World refresh notice".

    How: the game's own events - SHARD_TRANSFER_IMMINENT (a refresh is
    coming; GetEvictionTimeRemaining() says when), SHARD_TRANSFER_CANCELLED,
    SHARD_TRANSFER (it happened). Refresh now is the game's
    C_PlayerInteractionManager.ShardTransferConfirm(), the call Blizzard's
    popup makes, from a click.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local M = F.Media

local WR = {}
F.WorldRefresh = WR

local function store() return F.Config:GetStore("core") end
function WR.Enabled() return store():Get("tweaks.worldRefresh", true) ~= false end

local deadline        -- GetTime() when the refresh is due, from Blizzard's toast

local function remaining()
    local t
    if GetEvictionTimeRemaining then
        local ok, v = pcall(GetEvictionTimeRemaining)
        t = ok and tonumber(v) or nil
    end
    -- Else the count Blizzard's toast started with (read once, never
    -- written to - see watchToast).
    if (not t or t <= 0) and deadline then t = deadline - GetTime() end
    return t
end

local function inCombat() return (UnitAffectingCombat and UnitAffectingCombat("player")) or InCombatLockdown() end

--- "World refresh in 28 minutes" / "in 45 seconds" / "any time now".
function WR.Text(t)
    if not t or t <= 0 then return "Your world can refresh any time now" end
    if t < 60 then
        local s = math.ceil(t)
        return string.format("World refresh in %d second%s", s, s == 1 and "" or "s")
    end
    local m = math.ceil(t / 60)
    return string.format("World refresh in %d minute%s", m, m == 1 and "" or "s")
end

--- Refresh now: the game's own call, as Blizzard's popup makes it.
function WR.RefreshNow()
    if inCombat() then
        F.Print("you can't refresh the world in combat - it's ready once the fight ends.")
        return false
    end
    local P = C_PlayerInteractionManager
    if not (P and P.ShardTransferConfirm) then return false end
    local ok = pcall(P.ShardTransferConfirm)
    return ok
end

--------------------------------------------------------------- Window

local frame
local tucked = false

local function build()
    if frame then return frame end
    local W = F.Widgets
    local w = CreateFrame("Frame", "ForeverForgeWorldRefresh", UIParent)
    w:SetSize(440, 74)
    w:SetPoint("TOP", UIParent, "TOP", 0, -118)
    w:SetFrameStrata("HIGH")
    w:SetClampedToScreen(true)
    M:CreatePanel(w, "panel")
    w.title = M:Label(w, "", "display", 17, M.color.textBright)
    w.title:SetPoint("TOPLEFT", w, "TOPLEFT", 16, -12)
    w.title:SetPoint("RIGHT", w, "RIGHT", -150, 0)
    w.title:SetJustifyH("LEFT")
    w.note = M:Label(w, "You grouped with someone on another layer. In a safe spot, out of combat, you can refresh now.",
        "body", 11, M.color.textDim)
    w.note:SetPoint("TOPLEFT", w.title, "BOTTOMLEFT", 0, -5)
    w.note:SetPoint("RIGHT", w, "RIGHT", -150, 0)
    w.note:SetJustifyH("LEFT")
    w.note:SetWordWrap(true)
    w.now = W:Button(w, "REFRESH NOW", "primary", 120, 30)
    w.now:SetPoint("RIGHT", w, "RIGHT", -28, 0)
    w.now:SetScript("OnClick", function() if WR.RefreshNow() then WR.Hide() end end)
    W.AttachTooltip(w.now, "Refresh now", "Moves you to your group's layer at once: the world around you reloads. Not in combat.")
    w.close = W:Button(w, "\195\151", "ghost", 20, 20)
    w.close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -4, -4)
    w.close:SetScript("OnClick", function() tucked = true; w:Hide() end)
    W.AttachTooltip(w.close, "Hide", "Hides this until the next world refresh. The game still refreshes when the countdown ends.")
    local acc = 0
    w:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + elapsed
        if acc < 0.25 then return end
        acc = 0
        WR.Update()
    end)
    w:Hide()
    frame = w
    return w
end

--- Blizzard's toast steps aside while ours shows.
local function quietBlizzard()
    for _, name in ipairs({ "ShardTransferImminentFrame", "ShardTransferImminentMinimizeButton" }) do
        local f = _G[name]
        if f then
            if not f.fgWRHooked then
                f.fgWRHooked = true
                f:HookScript("OnShow", function(s) if WR.Enabled() and frame and frame:IsShown() then s:Hide() end end)
            end
            if f:IsShown() then f:Hide() end
        end
    end
end

function WR.Update()
    if not frame then return end
    local t = remaining()
    frame.title:SetText(WR.Text(t))
    local fight = inCombat()
    frame.now:SetEnabledState(not fight)
    frame.note:SetText(fight and "In combat: you can refresh once the fight ends."
        or "You grouped with someone on another layer. In a safe spot, out of combat, you can refresh now.")
end

function WR.Show()
    if not WR.Enabled() or tucked then return end
    build()
    WR.Update()
    frame:Show()
    quietBlizzard()
end

function WR.Hide()
    if frame then frame:Hide() end
end

-- Blizzard's toast showing is a sure sign a refresh is coming, whatever
-- brought it up (Krowe, 11-05: updated, and the toast still sat behind the
-- chat window with no banner of ours) - so it brings ours up too.
local function watchToast()
    local toast = _G.ShardTransferImminentFrame
    if not toast or toast.fgWRWatch then return toast end
    toast.fgWRWatch = true
    toast:HookScript("OnShow", function(self)
        -- Its Start sets the timer just after showing it: read it a frame on.
        C_Timer.After(0, function()
            if type(self.timer) == "number" and self.timer > 0 then deadline = GetTime() + self.timer end
            if WR.Enabled() and not tucked then WR.Show() end
        end)
    end)
    return toast
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "SHARD_TRANSFER_IMMINENT", "SHARD_TRANSFER_CANCELLED", "SHARD_TRANSFER", "PLAYER_ENTERING_WORLD", "ADDON_LOADED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "Blizzard_SocialToast" then watchToast() end
        return
    end
    if event == "SHARD_TRANSFER_IMMINENT" then
        tucked = false
        WR.Show()
        if WR.Enabled() then
            F.Print("you'll move to your group's layer - " .. string.lower(WR.Text(remaining())) .. ". REFRESH NOW at the top of the screen does it at once.")
            if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
        end
    elseif event == "SHARD_TRANSFER_CANCELLED" or event == "SHARD_TRANSFER" then
        tucked, deadline = false, nil
        WR.Hide()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- A /reload mid-countdown: still counting down, or Blizzard's toast up?
        local toast = watchToast()
        local t = remaining()
        if (t and t > 0) or (toast and toast:IsShown()) then WR.Show() else WR.Hide() end
    end
end)

watchToast()   -- Blizzard_SocialToast loaded before us
