--[[---------------------------------------------------------------------------
    ForeverForge - Core/QuestMarks.lua

    Marks on Forever's new quests (core 2.9.0, Walord 11-16): a quest that is
    new in WoW Forever - not in the original game - gets a small purple
    diamond in front of its name and a faint purple band behind it, in

      - the quest log (the map's quest list: QuestLogQuests_Update),
      - an NPC's gossip list (the quest buttons' Setup, as the quest levels
        tweak in Core/Tweaks.lua does),
      - the quest greeting (an NPC with several quests and no gossip).

    Which quests: F.AutoQuest.IsForeverQuest - by quest ID. Every original
    quest is numbered below 10,000 and Forever's own client data has nothing
    between 9,999 and 55,296 (Core/AutoQuest.lua says more).

    Setting: Core » Tweaks » Quests » "Mark Forever's new quests"
    (tweaks.foreverQuests, on by default). Each hook checks it every time,
    so turning it on or off shows the next time a list is drawn.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local M = F.Media

local QM = {}
F.QuestMarks = QM

-- The purple diamond (the game's own raid marker) and the band's color.
QM.MARKER = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_3:12:12:0:0|t "
QM.TINT = { 0.66, 0.42, 0.98, 0.14 }

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

function QM.On()
    return F.Config:GetStore("core"):Get("tweaks.foreverQuests", true) and true or false
end

--- Is this quest new in Forever?
function QM.IsForever(questID)
    local AQ = F.AutoQuest
    return AQ and AQ.IsForeverQuest and AQ.IsForeverQuest(questID) or false
end

--- The band behind a button (made the first time it's needed).
local function tint(button, on)
    local t = button.fgForeverTint
    if not t then
        if not on then return end
        t = button:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(M.texture.blank)
        t:SetVertexColor(QM.TINT[1], QM.TINT[2], QM.TINT[3], QM.TINT[4])
        t:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
        t:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
        button.fgForeverTint = t
    end
    t:SetShown(on and true or false)
end

--- The diamond in front of a text (once). Returns true if it was added.
local function addMarker(region)
    local text = region and region.GetText and region:GetText()
    if type(text) ~= "string" or text == "" then return false end
    if string.find(text, QM.MARKER, 1, true) then return false end
    region:SetText(QM.MARKER .. text)
    return true
end

--- Mark (or unmark) one NPC list button for a quest. `textRegion`: what
--- holds the title (the button itself for gossip and the greeting).
function QM.MarkButton(button, questID, textRegion)
    if not button then return false end
    local on = QM.On() and QM.IsForever(questID)
    tint(button, on)
    if not on then return false end
    return addMarker(textRegion or button)
end

---------------------------------------------------------------- Gossip

local hooked = {}

local function hookGossip()
    for _, name in ipairs({ "GossipAvailableQuestButtonMixin", "GossipActiveQuestButtonMixin" }) do
        local mixin = _G[name]
        if not hooked[name] and type(mixin) == "table" and type(mixin.Setup) == "function" then
            hooked[name] = true
            hooksecurefunc(mixin, "Setup", function(button, info)
                if type(info) ~= "table" then return end
                local ok, changed = pcall(QM.MarkButton, button, info.questID)
                if ok and changed and button.Resize then pcall(button.Resize, button) end
            end)
        end
    end
end

---------------------------------------------------------------- Greeting

--- The quest greeting's buttons (its OnShow writes them; see Tweaks).
function QM.MarkGreeting(panel)
    panel = panel or QuestFrameGreetingPanel
    if not (panel and panel.titleButtonPool) then return end
    for k, v in panel.titleButtonPool:EnumerateActive() do
        local b = type(k) == "table" and k or v
        local i = b:GetID()
        local questID
        if b.isActive == 1 then
            questID = call(GetActiveQuestID, i)
        elseif type(GetAvailableQuestInfo) == "function" then
            -- isTrivial, frequency, isRepeatable, isLegendary, questID, ...
            local ok, _, _, _, _, id = pcall(GetAvailableQuestInfo, i)
            if ok then questID = id end
        end
        if QM.MarkButton(b, questID) and b.Icon then
            pcall(function() b:SetHeight(math.max(b:GetTextHeight() + 2, b.Icon:GetHeight())) end)
        end
    end
end

local function hookGreeting()
    if hooked.greeting then return end
    if type(QuestFrameGreetingPanel_OnShow) == "function" then
        hooked.greeting = true
        hooksecurefunc("QuestFrameGreetingPanel_OnShow", function(self)
            pcall(QM.MarkGreeting, self or QuestFrameGreetingPanel)
        end)
    end
end

---------------------------------------------------------------- Quest log

--- The quest log's title buttons, after Blizzard drew them. A title the
--- diamond would push onto another line keeps just the band: Blizzard
--- sized the row for its own text, and re-laying out the map's quest list
--- from addon code could taint it.
function QM.MarkLog()
    local scroll = QuestScrollFrame
    local pool = scroll and scroll.titleFramePool
    if not (pool and pool.EnumerateActive) then return end
    for k, v in pool:EnumerateActive() do
        local b = type(k) == "table" and k or v
        local text = b.Text
        local plain = text and text.GetText and text:GetText()
        local before = text and text.GetHeight and text:GetHeight() or 0
        if QM.MarkButton(b, b.questID, text) and text then
            if (text:GetHeight() or 0) - before > 0.5 then text:SetText(plain) end
        end
    end
end

local function hookLog()
    if hooked.log then return end
    if type(QuestLogQuests_Update) == "function" then
        hooked.log = true
        hooksecurefunc("QuestLogQuests_Update", function() pcall(QM.MarkLog) end)
    end
end

--- Put the hooks in (once each; again later picks up what wasn't there).
function QM.Hook()
    pcall(hookGossip)
    pcall(hookGreeting)
    pcall(hookLog)
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    QM.Hook()
end)
