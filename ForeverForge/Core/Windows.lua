--[[---------------------------------------------------------------------------
    ForeverForge - Core/Windows.lua

    Move Blizzard's windows: character, vendor, trainer, professions, mail,
    bank, auction house and the rest. Drag one by its title bar and it
    opens there from then on.

      Core » Windows: "Unlock every Blizzard window", or each one on its
      own while that's off.

    How: a thin drag strip over the window's title bar (the portrait and
    close button are left clear). Blizzard's placement code puts windows
    back in their slots whenever windows open or close, so the saved spot
    is put back right after, out of combat only - the way the Training
    module's spellbook and BlizzMove do it. Spots live in the settings store
    (windows.pos.<key>), so Carry my setup copies them.

    A window one of our modules has tucked away (ours showing instead of
    Blizzard's: invisible, or parked off screen) is left alone.

    Nothing of Blizzard's is replaced or called: only hooks, SetPoint on the
    window itself, and a strip of our own on top.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local Win = { made = {} }
F.Windows = Win

-- key, label, frame names, the load-on-demand addon that makes them.
Win.LIST = {
    { "character",   "Character",                 { "CharacterFrame" } },
    { "spellbook",   "Spellbook and talents",     { "PlayerSpellsFrame" }, "Blizzard_PlayerSpells" },
    { "merchant",    "Vendor",                    { "MerchantFrame" } },
    { "trainer",     "Trainer",                   { "ClassTrainerFrame" }, "Blizzard_TrainerUI" },
    { "professions", "Professions",               { "ProfessionsFrame" }, "Blizzard_Professions" },
    { "gossip",      "NPC chat",                  { "GossipFrame" } },
    { "quest",       "Quest giver",               { "QuestFrame" } },
    { "mail",        "Mailbox",                   { "MailFrame", "OpenMailFrame" } },
    { "bank",        "Bank",                      { "BankFrame" } },
    { "guildbank",   "Guild bank",                { "GuildBankFrame" }, "Blizzard_GuildBankUI" },
    { "auction",     "Auction house",             { "AuctionHouseFrame" }, "Blizzard_AuctionHouseUI" },
    { "trade",       "Trade",                     { "TradeFrame" } },
    { "loot",        "Loot",                      { "LootFrame" } },
    -- Placed by Core/LootRoll.lua (a stack the game lays out itself; moved
    -- with its preview, not a title bar).
    { "grouploot",   "Group loot rolls (Need / Greed)", { "GroupLootContainer" }, custom = true },
    { "friends",     "Friends and who",           { "FriendsFrame" } },
    { "guild",       "Guild and communities",     { "CommunitiesFrame" }, "Blizzard_Communities" },
    { "groupfinder", "Group finder",              { "PVEFrame", "LFGParentFrame" } },
    { "collections", "Collections",               { "CollectionsJournal" }, "Blizzard_Collections" },
    { "achievements", "Achievements",             { "AchievementFrame" }, "Blizzard_AchievementUI" },
    -- WoW Forever: rewards, challenges and perk trees (opens once the
    -- account has Legacy renown).
    { "legacy",      "Legacy",                    { "LegacySystemFrame" }, "Blizzard_LegacySystem" },
    { "dressup",     "Dressing room",             { "DressUpFrame" } },
    { "inspect",     "Inspect",                   { "InspectFrame" }, "Blizzard_InspectUI" },
    { "taxi",        "Flight master",             { "TaxiFrame", "FlightMapFrame" }, "Blizzard_FlightMap" },
    { "stable",      "Stable",                    { "PetStableFrame", "StableFrame" }, "Blizzard_StableUI" },
    { "macros",      "Macros (Blizzard's)",       { "MacroFrame" }, "Blizzard_MacroUI" },
    { "itemtext",    "Books and letters",         { "ItemTextFrame" } },
    { "tabard",      "Tabard designer",           { "TabardFrame" }, "Blizzard_TabardUI" },
    { "socketing",   "Gem sockets",               { "ItemSocketingFrame" }, "Blizzard_ItemSocketingUI" },
    { "calendar",    "Calendar",                  { "CalendarFrame" }, "Blizzard_Calendar" },
    { "timemanager", "Clock and stopwatch",       { "TimeManagerFrame" }, "Blizzard_TimeManager" },
    { "channels",    "Chat channels",             { "ChannelFrame" }, "Blizzard_Channels" },
    { "addons",      "AddOn list",                { "AddonList" } },
    { "settings",    "Game options",              { "SettingsPanel" } },
}

local function store() return F.Config:GetStore("core") end

--- Is this window movable (all on, or its own switch)?
function Win.On(key)
    local s = store()
    return s:Get("windows.all", false) or s:Get("windows." .. key, false)
end

--- The Training module moves the spellbook itself, with its own setting.
local function ownedElsewhere(key)
    return key == "spellbook" and F.Registry and F.Registry:Get("training") ~= nil
end

------------------------------------------------------------ Placing

--- Tucked away by one of our modules (ours shown instead): leave it.
local function tucked(frame)
    if (frame:GetAlpha() or 1) < 0.05 or (frame:GetScale() or 1) < 0.05 then return true end
    local x = frame:GetNumPoints() > 0 and select(4, frame:GetPoint(1))
    return type(x) == "number" and x <= -20000
end

local function apply(frame, key)
    if not Win.On(key) or InCombatLockdown() or not frame:IsShown() or tucked(frame) then return end
    local p = store():Get("windows.pos." .. key)
    if type(p) ~= "table" or not p.x or not p.y then return end
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p.x / scale, p.y / scale)
end

local function applyAll()
    for frame, key in pairs(Win.made) do pcall(apply, frame, key) end
end

local hooked = false
local function hookPlacement()
    if hooked then return end
    hooked = true
    if UpdateUIPanelPositions then hooksecurefunc("UpdateUIPanelPositions", applyAll) end
    local d = _G.FramePositionDelegate
    if d and d.UpdateUIPanelPositions then hooksecurefunc(d, "UpdateUIPanelPositions", applyAll) end
end

------------------------------------------------------------ Drag strip

local function save(frame, key)
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local left, top, uiTop = frame:GetLeft(), frame:GetTop(), UIParent:GetTop()
    if left and top and uiTop then
        store():Set("windows.pos." .. key, {
            x = math.floor(left * scale + 0.5), y = math.floor(top * scale - uiTop + 0.5),
        })
    end
end

local function make(frame, key, label)
    if not frame or Win.made[frame] or not frame.CreateTexture then return end
    Win.made[frame] = key
    hookPlacement()

    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", frame, "TOPLEFT", 60, 0)
    handle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, 0)
    handle:SetHeight(24)
    handle:SetFrameLevel(frame:GetFrameLevel() + 20)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if not Win.On(key) or InCombatLockdown() then return end
        if not frame:IsMovable() then frame:SetMovable(true) end
        if frame.SetDontSavePosition then pcall(frame.SetDontSavePosition, frame, true) end
        frame:StartMoving()
        handle.moving = true
    end)
    handle:SetScript("OnDragStop", function()
        if not handle.moving then return end
        handle.moving = false
        frame:StopMovingOrSizing()
        if frame.SetUserPlaced then pcall(frame.SetUserPlaced, frame, false) end
        save(frame, key)
    end)
    handle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Drag to move", 1, 1, 1)
        GameTooltip:AddLine(label .. " - Core \194\187 Windows", F.Media:RGB(F.Media.color.tipBody))
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.fgWindowHandle = handle

    frame:HookScript("OnShow", function()
        C_Timer.After(0, function() pcall(apply, frame, key) end)
    end)
    Win.RefreshHandle(frame, key)
end

--- The strip only takes the mouse while its window is movable.
function Win.RefreshHandle(frame, key)
    local h = frame.fgWindowHandle
    if h then h:EnableMouse(Win.On(key)) end
end

function Win.Scan()
    for _, w in ipairs(Win.LIST) do
        if not ownedElsewhere(w[1]) and not w.custom then
            for _, name in ipairs(w[3]) do make(_G[name], w[1], w[2]) end
        end
    end
end

--- Every window back to where Blizzard puts it (the next time it opens).
function Win.ResetAll()
    for _, w in ipairs(Win.LIST) do store():Set("windows.pos." .. w[1], nil) end
    F.Print("windows go back to Blizzard's spots the next time they open.")
end

------------------------------------------------------------ Settings

--- Is the Training module switched on? (It loads after core, so the
--- settings list is made before it's there to ask.)
local function trainingOn()
    local get = C_AddOns and C_AddOns.GetAddOnEnableState
    if not get then return false end
    local ok, state = pcall(get, "ForeverForge_Training", UnitName and UnitName("player") or nil)
    return ok and type(state) == "number" and state > 0
end

--- The options for Core » Windows.
function Win.SchemaOptions()
    local opts = {
        {
            key = "windows.all", type = "toggle", default = false,
            name = "Unlock every Blizzard window",
            desc = "Drag any of Blizzard's windows by its title bar - character, vendor, trainer, professions, mail, bank, auction house and more. Each opens where you left it. Off: pick them one by one below.",
            keywords = "move unlock blizzard windows drag frames position character vendor trainer",
        },
    }
    for _, w in ipairs(Win.LIST) do
        if not (w[1] == "spellbook" and trainingOn()) then
            opts[#opts + 1] = {
                key = "windows." .. w[1], type = "toggle", default = false, indent = true,
                enabledIf = function(s) return not s:Get("windows.all", false) end,
                name = w[2],
                desc = nil,
                keywords = "move unlock window " .. w[2]:lower(),
            }
            if w[1] == "grouploot" then
                opts[#opts + 1] = {
                    key = "windows.lootPreview", type = "action", text = "SHOW / HIDE", variant = "ghost", width = 120,
                    indent = true,
                    name = "Preview the group loot roll",
                    desc = "Shows Blizzard's Need / Greed / Pass box with a sample item, without a group. With Group loot rolls (or every window) unlocked, drag it to where rolls should come up. Also /forge roll.",
                    keywords = "loot roll need greed pass group preview move dice",
                    onClick = function() if F.LootRoll then F.LootRoll:TogglePreview() end end,
                }
            end
        end
    end
    opts[#opts + 1] = {
        key = "windows.reset", type = "action", text = "RESET", variant = "ghost", width = 120,
        name = "Put every window back",
        desc = "Forget where you dragged them; each goes back to Blizzard's spot the next time it opens.",
        keywords = "reset window positions move",
        onClick = function() Win.ResetAll() end,
    }
    return opts
end

------------------------------------------------------------ Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "ADDON_LOADED", "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey ~= "core" and moduleKey ~= nil then return end
            if path and not path:find("^windows%.") then return end
            if path and path:find("^windows%.pos%.") then return end
            for frame, key in pairs(Win.made) do Win.RefreshHandle(frame, key) end
            -- "all" greys the single switches: redraw the page.
            local S = F.Settings
            if path == "windows.all" and S and S.frame and S.frame:IsShown() and S.currentCategory == "windows" then
                C_Timer.After(0, function() S:BuildPane(true) end)
            end
        end)
    end
    -- Windows made at login or by an addon loading on demand.
    if Win.loggedIn or event == "PLAYER_LOGIN" then
        Win.loggedIn = true
        Win.Scan()
    end
end)
