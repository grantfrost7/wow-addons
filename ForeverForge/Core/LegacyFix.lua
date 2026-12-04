--[[---------------------------------------------------------------------------
    ForeverForge - Core/LegacyFix.lua

    WoW Forever's Legacy window (Blizzard_LegacySystem, camelot only): its
    Challenges page lists a category only when the game's achievement
    search has results for it (LegacySystem.GetFilteredChallenges reads
    GetNumFilteredAchievements). When the window opens again and those
    results are empty, every category is left out and nothing asks for the
    search again, so the list stays blank (Xaladin, 10-12: Exploration,
    Class, PvP gone after closing it once).

    Fix: a moment after the page shows, if the game has no search results,
    ask for the same search again (SetAchievementSearchString with the
    page's own search text). The game answers with ACHIEVEMENT_SEARCH_UPDATED
    and Blizzard's page rebuilds its own list. Nothing of Blizzard's is
    replaced or called: a hook on the page's OnShow and one game API call.
    See D:/AddonVersions/Launch/BLIZZARD_WORKAROUNDS.md (P2 Legacy list) -
    take this out once Blizzard fixes it.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge

local LF = {}
F.LegacyFix = LF

-- How long after the page shows to look (the game fills the results on
-- its own the first time; this only steps in when it didn't).
LF.DELAY = 0.3

--- No search results while the Challenges page shows: ask again. Returns
--- true when it asked.
function LF.Check(page)
    if not (page and page:IsShown()) then return false end
    if type(GetNumFilteredAchievements) ~= "function" or type(SetAchievementSearchString) ~= "function" then return false end
    local ok, n = pcall(GetNumFilteredAchievements)
    if not ok or (tonumber(n) or 0) > 0 then return false end
    local list = page.CategoryList
    local box = list and list.SearchBox
    local text = box and box.GetText and box:GetText() or ""
    LF.asked = (LF.asked or 0) + 1
    pcall(SetAchievementSearchString, text)
    return true
end

function LF.Hook()
    local frame = _G.LegacySystemFrame
    local page = frame and frame.ChallengesPage
    if not page or page.fgLegacyFix then return false end
    page.fgLegacyFix = true
    page:HookScript("OnShow", function(p)
        C_Timer.After(LF.DELAY, function() LF.Check(p) end)
    end)
    return true
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "ADDON_LOADED", "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGIN" or name == "Blizzard_LegacySystem" then
        if LF.Hook() then ev:UnregisterAllEvents() end
    end
end)
