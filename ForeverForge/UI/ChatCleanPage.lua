--[[---------------------------------------------------------------------------
    ForeverForge - UI/ChatCleanPage.lua

    Core » Chat cleanup's own rows (Core/ChatClean.lua does the hiding):

      Rules        a switch, the name and the words of each rule, then
                   your own game words (lines with them are never
                   "off-topic").
      Hidden       how many lines were hidden this session, and the last
                   ones: when, where, who, why. CLEAR LOG empties it.
      Soft ignore  add a name; each name on the list with REMOVE.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local M, W = F.Media, F.Widgets
local CC = F.ChatClean
if not CC then return end

local ROW, TOP, FONT = 30, 26, 11
local LOG_SHOWN = 12

local function redraw()
    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
end

local function store() return F.Config:GetStore("core") end

local function label(parent, text, size, color)
    return M:Label(parent, text, "body", size or FONT, color or M.color.text)
end

local function caption(parent, text)
    return M:Label(parent, text, "display", 9, M:IsBlizzard() and M.color.title or M.color.textMuted)
end

------------------------------------------------------------------ Rules

function CC.RulesHeight() return TOP + (#CC.RULES + 1) * ROW + 6 end

function CC.BuildRules(row)
    local holder = F.NewFrame("Frame", nil, row)
    holder:SetHeight(CC.RulesHeight())
    local cap = caption(holder, "WORDS  \194\183  comma separated; a * on the end also catches longer words; clear a box to restore it")
    cap:SetPoint("TOPLEFT", holder, "TOPLEFT", 190, -6)

    local y = TOP
    local function line(name, desc, settingKey, wordsKey, defOff, hint)
        local l = F.NewFrame("Frame", nil, holder)
        l:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
        l:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
        l:SetHeight(ROW)
        local text = label(l, name, 12)
        if settingKey then
            local t = W:Toggle(l, function(on)
                store():Set("chatClean." .. settingKey, on and true or false)
                text:SetTextColor(M.unpackColor(on and M.color.text or M.color.textFaint))
            end)
            t:SetPoint("LEFT", l, "LEFT", 0, 0)
            local on = CC.Setting(settingKey, not defOff) and true or false
            t:SetChecked(on, true)
            text:SetPoint("LEFT", t, "RIGHT", 4, 0)
            text:SetTextColor(M.unpackColor(on and M.color.text or M.color.textFaint))
        else
            text:SetPoint("LEFT", l, "LEFT", 26, 0)
        end
        W.AttachTooltip(l, name, desc)
        local box = W:EditBox(l, { height = 22, fontSize = FONT, text = CC.Words(wordsKey),
            placeholder = hint or (wordsKey == "game" and "words that mean a line is about the game (they keep it)" or nil),
            onChange = function(t)
                CC.SetWords(wordsKey, t)
                redraw()
            end })
        box:SetPoint("LEFT", l, "LEFT", 190, 0)
        box:SetPoint("RIGHT", l, "RIGHT", -4, 0)
        y = y + ROW
    end
    for _, r in ipairs(CC.RULES) do
        line(r.name, r.desc .. (r.safe and " Lines about the game (links, LF / WTS, guild words) are left alone." or ""),
            "rule." .. r.key, r.key, r.off, r.empty and "type words to hide, comma separated" or nil)
    end
    line("Game words", "These words KEEP a line: a line with any of them is about the game, so it is never hidden as off-topic. To hide something, put it in \"My own words\" instead. A long list is built in (classes, dungeons, zones, gold, quests, professions...); add what it misses.",
        nil, "game")
    return holder
end

-------------------------------------------------------------------- Log

function CC.LogHeight() return TOP + LOG_SHOWN * 20 + 30 end

local function ago(t)
    local s = math.max(0, time() - (t or 0))
    if s < 60 then return "now" end
    if s < 3600 then return math.floor(s / 60) .. "m" end
    if s < 86400 then return math.floor(s / 3600) .. "h" end
    return math.floor(s / 86400) .. "d"
end

function CC.BuildLog(row)
    local holder = F.NewFrame("Frame", nil, row)
    holder:SetHeight(CC.LogHeight())
    local s = CC.session
    local log = CC.Data().log
    local head = label(holder, string.format("Hidden this session: %d   \194\183   soft-ignored lines: %d   \194\183   in the log: %d (last %d kept)",
        s.hidden, s.soft, #log, CC.LOG_MAX), FONT, M.color.textMuted)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -6)
    local refresh = W:Button(holder, "REFRESH", "ghost", 84, 20)
    refresh:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -96, -2)
    refresh:SetScript("OnClick", redraw)
    local clear = W:Button(holder, "CLEAR LOG", "ghost", 90, 20)
    clear:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -2, -2)
    clear:SetScript("OnClick", function()
        wipe(CC.Data().log)
        redraw()
    end)

    local y = TOP
    if #log == 0 then
        local none = label(holder, "Nothing hidden yet.", FONT, M.color.textFaint)
        none:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y - 2)
        return holder
    end
    for i = #log, math.max(1, #log - LOG_SHOWN + 1), -1 do
        local e = log[i]
        local l = F.NewFrame("Frame", nil, holder)
        l:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
        l:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
        l:SetHeight(20)
        local why = (CC.NAMES[e.rule] or e.rule or "?") .. (e.word and (": " .. e.word) or "")
        local left = label(l, ago(e.t) .. "  [" .. (e.ch or "?") .. "] " .. (e.who or "?"), FONT, M.color.textDim)
        left:SetPoint("LEFT", l, "LEFT", 0, 0)
        left:SetWidth(230)
        left:SetWordWrap(false)
        local reason = label(l, why, FONT, { 0.88, 0.62, 0.30 })
        reason:SetPoint("RIGHT", l, "RIGHT", -2, 0)
        reason:SetWidth(170)
        reason:SetJustifyH("RIGHT")
        reason:SetWordWrap(false)
        local text = label(l, e.msg or "", FONT, M.color.text)
        text:SetPoint("LEFT", left, "RIGHT", 8, 0)
        text:SetPoint("RIGHT", reason, "LEFT", -8, 0)
        text:SetWordWrap(false)
        l:EnableMouse(true)
        l:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText((e.who or "?") .. "  [" .. (e.ch or "?") .. "]")
            GameTooltip:AddLine(e.msg or "", 1, 1, 1, true)
            GameTooltip:AddLine("Hidden by " .. why .. (e.t and (" at " .. date("%H:%M", e.t)) or ""), 0.88, 0.62, 0.3, true)
            GameTooltip:AddLine("Shouldn't have been? Take the word out of that rule above, or add a game word.", 0.6, 0.7, 0.76, true)
            GameTooltip:Show()
        end)
        l:SetScript("OnLeave", function() GameTooltip:Hide() end)
        y = y + 20
    end
    return holder
end

------------------------------------------------------------ Soft ignore

function CC.SoftHeight() return 36 + math.max(1, #CC.SoftList()) * 24 + 6 end

function CC.BuildSoft(row)
    local holder = F.NewFrame("Frame", nil, row)
    holder:SetHeight(CC.SoftHeight())
    local box
    local function add()
        local name = box and box:GetText() or ""
        name = name:match("^%s*(.-)%s*$")
        if name == "" then return end
        CC.SoftIgnore(name)
        redraw()
    end
    box = W:EditBox(holder, { width = 220, height = 22, fontSize = FONT, placeholder = "First Surname", onEnter = add })
    box:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -4)
    local addBtn = W:Button(holder, "SOFT IGNORE", "primary", 110, 22)
    addBtn:SetPoint("LEFT", box, "RIGHT", 8, 0)
    addBtn:SetScript("OnClick", add)
    local hint = label(holder, "Or right-click their name in chat.", FONT, M.color.textFaint)
    hint:SetPoint("LEFT", addBtn, "RIGHT", 10, 0)

    local y = 36
    local list = CC.SoftList()
    if #list == 0 then
        local none = label(holder, "Nobody yet.", FONT, M.color.textFaint)
        none:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y - 4)
        return holder
    end
    for _, e in ipairs(list) do
        local l = F.NewFrame("Frame", nil, holder)
        l:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
        l:SetSize(420, 22)
        local n = label(l, e.name, 12)
        n:SetPoint("LEFT", l, "LEFT", 0, 0)
        local when = label(l, e.at > 0 and ("since " .. date("%b %d", e.at)) or "", FONT, M.color.textFaint)
        when:SetPoint("LEFT", l, "LEFT", 200, 0)
        local rm = W:Button(l, "REMOVE", "ghost", 80, 20)
        rm:SetPoint("RIGHT", l, "RIGHT", 0, 0)
        rm:SetScript("OnClick", function()
            CC.Unignore(e.name)
            redraw()
        end)
        y = y + 24
    end
    return holder
end
