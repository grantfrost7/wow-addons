--[[---------------------------------------------------------------------------
    ForeverForge - UI/AltsPage.lua

    Core » Your characters: every setting the suite has for your other
    characters, in one place (Walord's decisions, 10-11). Modules never keep
    their own alt switches - they ask core (Core/Alts.lua).

      Alt-aware features   the master switch
      THIS CHARACTER       what isn't read yet on the character you're
                           playing, UPDATE PROFESSIONS and a checklist of
                           places (Core/AltCheck.lua; alts.check,
                           alts.checkLogin)
      CHARACTERS           the faction you're playing: this account first,
                           then each linked account ("Account 2 · synced
                           3 hours ago"). Per character:
                             name (class color), class and level
                             LAST SEEN   red once older than "Mark alt info
                                         older than"
                             INCLUDE     counted everywhere, or left out
                             BANK        one per faction: ticking one
                                         unticks the other; unticking
                                         leaves none. Only a name tag:
                                         "Brandy Mae (Bank)"
                             LEVELS      this alt's own level window (empty
                                         = the setting below)
                             COLOR       its border color in the bags
                             FORGET      on hover; never the one you play
                                         or a linked account's
                           Above it: the focus alt (W:AltPicker), and a
                           line when this PC missed play on some of them
                           (played on another PC); under it how much alt
                           data is saved
      OTHER FACTION        a fold, for information only
      CHARACTERS WINDOW    OPEN (UI/AltsFind.lua: find an item or recipe
                           on your characters, look through an alt, which
                           alt an item is good for, professions) and a
                           switch for each part; a click on a character's
                           name above opens it on that character
      GEAR / TOOLTIPS / AGES / BAGS / MAIL AND AUCTIONS
                           the account-wide settings
      ALT SUPPORT IN YOUR MODULES     what each suite addon adds for alts,
                           and which ones aren't installed

    Core's alt rows on its other pages (quest rewards on Upgrades, Auto
    quest's stop for an alt's reward, sharing details with linked accounts)
    are made account-wide here too: Core/Init.lua wraps them in Page.Shared.

    Every setting here is account-wide: it is written for every character
    (scope "all"), whatever the footer's save scope says. The per-character
    choices (include, bank, levels, color) are kept by Core/Alts.lua in
    ForeverForgeAltsDB.meta.

    The rows are built from F.Alts:List each time the page draws. A change
    to who's listed (a new bank, a sync, a new character, your level)
    redraws the page a frame later - held back while you type in a LEVELS
    box, then run when it lets go. A change one row shows on its own
    (include, levels, color, a global setting) is put right in place, so
    dragging the color wheel or a slider never rebuilds the page.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local M, W = F.Media, F.Widgets
local unpackColor = M.unpackColor

local Page = {}
F.AltsPage = Page

local CATEGORY = "alts"

-- Heights. Every custom row is a fixed height worked out before it's
-- built (the settings window asks first), so the builders and the height
-- functions read the same layout.
local PAD = 6            -- above and below a custom row's own frame
local CAPTION_H = 18     -- the column captions
local HEAD_H = 26        -- a group heading
local ROW_H = 28         -- one character
local INFO_H = 24        -- one read-only character (other faction)
local EMPTY_H = 34       -- "No other characters yet"
local GAP = 8            -- between groups
local MODULE_H = 46      -- one module in the alt-support list
local NOTE_H = 22        -- the detail key's "Using Alt because..." line

-- Columns, measured from the right edge (each value is the column's LEFT
-- edge); the name takes whatever is left on the left.
local COL = {
    forget = -72, forgetW = 72,
    color = -112,
    levels = -168, levelsW = 42,
    bank = -210,
    include = -262,
    age = -290, ageW = 104,
}
local NAME_X = 8
local NAME_RIGHT = COL.age - COL.ageW - 8

-- Settings window state for this page only (not saved): the other
-- faction's fold.
local otherOpen = false
local editing = false

------------------------------------------------------------------ Helpers

local function A() return F.Alts end

local function alive()
    local a = A()
    return a and a.List and a.Enabled and true or false
end

local function myFaction()
    if not UnitFactionGroup then return nil end
    local ok, f = pcall(UnitFactionGroup, "player")
    return ok and f or nil
end

local function label(parent, text, size, color, role)
    return M:Label(parent, text or "", role or "body", size or 12, color or M.color.text)
end

local function caption(parent, text)
    return M:Label(parent, text, "display", 9, M:IsBlizzard() and M.color.title or M.color.textMuted)
end

local function hex(c)
    return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5))
end

local function className(class)
    if type(class) ~= "string" or class == "" then return nil end
    local t = _G.LOCALIZED_CLASS_NAMES_MALE
    if type(t) == "table" and type(t[class]) == "string" then return t[class] end
    return class:sub(1, 1) .. class:sub(2):lower()
end

--- "Paladin 24", "Paladin", "level 24" or "".
local function classLevel(row)
    local c, l = className(row.class), tonumber(row.level)
    if c and l then return c .. " " .. l end
    if c then return c end
    if l then return "level " .. l end
    return ""
end

local function store() return F.Config and F.Config:GetStore("core") end

local function opt(path, fallback)
    local s = store()
    if not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

--- Is the settings window open on this page?
local function showing()
    local S = F.Settings
    return S and S.frame and S.frame:IsShown() and S.currentModule == "core" and S.currentCategory == CATEGORY
        and true or false
end

local redrawQueued = false
local pendingRedraw = false   -- one came while a LEVELS box had focus

--- Draw the page again where it is (keeping the scroll), a frame from now
--- so a click handler never rebuilds the row it sits in. now = at once.
--- While a LEVELS box has focus it waits, and runs when the box lets go.
function Page:Redraw(now)
    if not showing() then return end
    if now then
        pendingRedraw = false
        F.Settings:BuildPane(true)
        return
    end
    if redrawQueued then return end
    redrawQueued = true
    local function go()
        redrawQueued = false
        if not showing() then return end
        if editing then
            pendingRedraw = true
            return
        end
        pendingRedraw = false
        F.Settings:BuildPane(true)
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, go) else go() end
end

--- A LEVELS box let go of the keyboard: run the redraw it held back.
local function focusLost()
    editing = false
    if pendingRedraw then
        pendingRedraw = false
        Page:Redraw()
    end
end

--- Take the keyboard from any LEVELS box that has it (it saves its text).
local function releaseLevels()
    local R = Page.roster
    for _, c in pairs(R and R.rows or {}) do
        local box = c.levels and c.levels.editBox
        if box and box.HasFocus and box:HasFocus() then box:ClearFocus() end
    end
end

--- The account's level window (Gear for alts), for the empty LEVELS boxes.
local function globalLevelWindow()
    return tonumber(opt("alts.levelWindow", 5)) or 5
end

--- One character's own level window as saved, or nil (follows the global).
local function ownLevelWindow(key)
    local AS = F.AltStore
    local m = AS and AS.Meta and AS.Meta(key)
    return m and tonumber(m.levelWindow) or nil
end

--- Open the settings window on this page.
function Page:Open()
    local S = F.Settings
    if not S then return end
    if F.Search and F.Search.Close then pcall(F.Search.Close, F.Search) end
    S:Show("core", CATEGORY)
end

--- A Blizzard-skin heading bar behind a group heading (like the Tips page),
--- or a thin rule under it in ours. Returns the frame to put the text on
--- and the text's x.
local function headingHost(holder, y, height)
    local host = F.NewFrame("Frame", nil, holder)
    host:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y - 1)
    host:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y - 1)
    host:SetHeight(height - 4)
    if M:HeaderBar(host, nil, nil, { plain = true }) then return host, 10 end
    local rule = host:CreateTexture(nil, "ARTWORK")
    rule:SetTexture(M.texture.blank)
    rule:SetVertexColor(unpackColor(M.color.divider))
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, 0)
    rule:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
    return host, 2
end

------------------------------------------------------------------ The roster

--- The linked accounts by name: { [name] = { updated, online } }.
local function accountInfo()
    local out = {}
    local ACC = F.Accounts
    if not (ACC and ACC.List) then return out end
    local ok, list = pcall(ACC.List, ACC)
    if not ok or type(list) ~= "table" then return out end
    for _, l in ipairs(list) do
        if type(l) == "table" and l.name then out[l.name] = l end
    end
    return out
end

--- The faction's characters as groups: { { title, sub, rows, account } }.
--- This account first (you at the top), then each linked account.
local function rosterGroups()
    local groups = {}
    if not alive() then return groups end
    local ok, rows = pcall(A().List, A(), { faction = "mine", includeMe = true, includeExcluded = true })
    if not ok or type(rows) ~= "table" then return groups end
    local own = { title = "THIS ACCOUNT" .. (myFaction() and (" \194\183 " .. string.upper(myFaction())) or ""), rows = {} }
    groups[1] = own
    local byAccount = {}
    for _, row in ipairs(rows) do
        if row.account then
            local g = byAccount[row.account]
            if not g then
                g = { account = row.account, rows = {} }
                byAccount[row.account] = g
                groups[#groups + 1] = g
            end
            g.rows[#g.rows + 1] = row
        else
            own.rows[#own.rows + 1] = row
        end
    end
    local info = accountInfo()
    for _, g in ipairs(groups) do
        if g.account then
            local l = info[g.account]
            local when = (l and l.updated) and ("synced " .. A():Ago(l.updated)) or "not synced yet"
            g.title = g.account
            g.sub = when
            g.online = l and l.online
        end
    end
    return groups
end

--- Characters on this account other than you, on this faction.
local function hasAlts(groups)
    for _, g in ipairs(groups) do
        for _, row in ipairs(g.rows) do
            if not row.isMe then return true end
        end
    end
    return false
end

local function rosterContentHeight(groups)
    groups = groups or rosterGroups()
    local h = CAPTION_H
    for i, g in ipairs(groups) do
        if i > 1 then h = h + GAP end
        h = h + HEAD_H + #g.rows * ROW_H
    end
    if not hasAlts(groups) then h = h + EMPTY_H end
    return h
end

function Page:RosterHeight()
    if not alive() then return 40 end
    return rosterContentHeight() + 2 * PAD
end

--- The tooltip over a character's name: what's known and how old it is.
local function nameTooltip(row)
    local a = A()
    local lines = {}
    local cl = classLevel(row)
    if cl ~= "" then lines[#lines + 1] = cl end
    if row.account then lines[#lines + 1] = "On your linked account " .. row.account .. "." end
    if row.isMe then
        lines[#lines + 1] = "The character you're playing: always counted, never forgotten."
    else
        -- A linked character whose account shares details (sync v2,
        -- row.synced) has real ages like this account's own.
        if row.countsOnly and not row.synced then
            lines[#lines + 1] = "Counts only: its account sends item counts and gold, not gear or professions."
        else
            local parts = {}
            for _, src in ipairs({ "bags", "bank", "equip" }) do
                local okT, t = pcall(a.AgeText, a, row.key, src, { long = true })
                if okT and type(t) == "string" and t ~= "" then
                    local word = (src == "equip") and "Gear" or (src == "bank" and "Bank" or "Bags")
                    if t:find("not seen yet") or t:find("^Counts only") then parts[#parts + 1] = t
                    else parts[#parts + 1] = word .. ": read " .. t end
                end
            end
            for _, p in ipairs(parts) do lines[#lines + 1] = p end
        end
        -- Its mailbox (Core/Mail.lua), when anything is known to be there.
        local AM = F.AltMail
        if AM and AM.Summary then
            local okM, text, age = pcall(AM.Summary, AM, row.key)
            if okM and type(text) == "string" and text ~= "" then
                lines[#lines + 1] = "Mail: " .. text .. ((type(age) == "string" and age ~= "") and (" \194\183 " .. age) or "")
            end
        end
        if row.reason and a.REASON_TEXT and a.REASON_TEXT[row.reason] then
            lines[#lines + 1] = "Can't mail: " .. a.REASON_TEXT[row.reason] .. "."
        end
    end
    for _, l in ipairs(Page.FactLines(row.key)) do lines[#lines + 1] = l end
    return table.concat(lines, "\n")
end

Page.NameTooltip = nameTooltip   -- for the tests

local function money(c)
    local AT = F.AltTooltip
    if AT and AT.Money then return AT.Money(c) end
    return tostring(math.floor((tonumber(c) or 0) / 10000)) .. "g"
end

local function shortAgo(a, t)
    if type(t) ~= "number" or not a.Ago then return nil end
    local text = a:Ago(t, true)
    if a.AgeColor then
        local okC, _, _, _, h = pcall(a.AgeColor, a, t)
        if okC and type(h) == "string" then text = h .. text .. "|r" end
    end
    return text
end

local function playedText(secs)
    secs = tonumber(secs)
    if not secs then return nil end
    local d, h = math.floor(secs / 86400), math.floor((secs % 86400) / 3600)
    if d > 0 then return d .. "d " .. h .. "h" end
    return h .. "h " .. math.floor((secs % 3600) / 60) .. "m"
end
Page.PlayedText = playedText

--- How `key`'s gold moved over the last 7 days, in copper (+ or -): from
--- its gold samples (F.Alts:GoldHistory, one per login and logout), you up
--- to now. nil when there's nothing to compare, it didn't move, or "Gold
--- this week" (alts.goldWeek) is off.
function Page.GoldWeek(key)
    local a = A()
    if not (a and a.GoldHistory and key) then return nil end
    local s = F.Config and F.Config:GetStore("core")
    if s and s:Get("alts.goldWeek", true) == false then return nil end
    local okH, hist = pcall(a.GoldHistory, a, key)
    if not okH or type(hist) ~= "table" or #hist == 0 then return nil end
    local since = ((F.Now and F.Now()) or 0) - 7 * 86400
    local base
    for _, e in ipairs(hist) do
        if tonumber(e.t) and e.t <= since then base = e.c end
    end
    if base == nil then base = hist[1].c end
    local latest = hist[#hist].c
    local isMe = a.Me and key == a:Me()
    if isMe and GetMoney then
        local okM, m = pcall(GetMoney)
        if okM and tonumber(m) then latest = m end
    elseif #hist < 2 then
        return nil
    end
    local delta = (tonumber(latest) or 0) - (tonumber(base) or 0)
    if delta == 0 then return nil end
    return delta
end

--- What else is known about a character, one line each with its age
--- (gold, free bag space, professions, guild, hearth, gear's wear,
--- played, profession cooldowns, class quests, what waits for it):
--- { "Gold: 41g (2h)", ... }. Each only once it was read.
function Page.FactLines(key)
    local a = A()
    local out = {}
    if not (a and a.Get and key) then return out end
    local v = a:Get(key)
    if type(v) ~= "table" then return out end
    local function age(t)
        local s2 = shortAgo(a, t)
        return s2 and (" (" .. s2 .. ")") or ""
    end
    local at = type(v.at) == "table" and v.at or {}
    -- What it's for (plan GAP-28; the Bank box shows in its name already).
    if a.Roles and type(a.ROLE_TEXT) == "table" then
        local okR, roles = pcall(a.Roles, a, key)
        local names = {}
        for _, r in ipairs(a.ROLES or {}) do
            if okR and type(roles) == "table" and roles[r] and r ~= "bank" and a.ROLE_TEXT[r] then names[#names + 1] = a.ROLE_TEXT[r] end
        end
        if #names > 0 then out[#out + 1] = "Role: " .. table.concat(names, ", ") end
    end
    if type(v.money) == "number" then out[#out + 1] = "Gold: " .. money(v.money) .. (v.isMe and "" or age(v.seen)) end
    -- How its gold moved over the last 7 days (plan GAP-15; its own
    -- logins only), with "Gold this week" (alts.goldWeek).
    local delta = Page.GoldWeek(key)
    if delta then
        out[#out + 1] = "Gold this week: " .. (delta < 0 and "-" or "+") .. money(math.abs(delta))
    end
    local f = type(v.free) == "table" and v.free or nil
    if f and tonumber(f.bags) and tonumber(f.bagsTotal) and f.bagsTotal > 0 then
        out[#out + 1] = "Bags: " .. f.bags .. " of " .. f.bagsTotal .. " free" .. (v.isMe and "" or age(at.free))
    end
    if a.Profs then
        local okP, profs = pcall(a.Profs, a, key)
        local names = {}
        for _, pr in ipairs(okP and type(profs) == "table" and profs or {}) do
            if pr.n then names[#names + 1] = tostring(pr.n) .. (pr.s and (" " .. pr.s) or "") end
        end
        if #names > 0 then out[#out + 1] = "Professions: " .. table.concat(names, ", ") .. (v.isMe and "" or age(at.profs or at.prof)) end
    end
    if a.Guild then
        local okG, g, rank, gat = pcall(a.Guild, a, key)
        if okG and g then out[#out + 1] = "Guild: " .. tostring(g) .. (rank and (" (" .. tostring(rank) .. ")") or "") .. (v.isMe and "" or age(gat))
        elseif okG and g == false then out[#out + 1] = "No guild" .. (v.isMe and "" or age(gat)) end
    end
    if a.Hearth then
        local okH, place, hat = pcall(a.Hearth, a, key)
        if okH and place then out[#out + 1] = "Hearth: " .. tostring(place) .. (v.isMe and "" or age(hat)) end
    end
    if a.Durability then
        local okD, pct, slot, broken, dat = pcall(a.Durability, a, key)
        if okD and tonumber(pct) and pct < 100 then
            -- The repair bill as the last repair shop read it, grown with
            -- the wear since (Core/Supplies.lua, plan GAP-10).
            local SU = F.Supplies
            local bill
            if SU and SU.RepairEstimate then
                local okB, c = pcall(SU.RepairEstimate, key)
                if okB and tonumber(c) and c > 0 then bill = c end
            end
            out[#out + 1] = "Gear wear: " .. math.floor(pct) .. "% left" .. ((tonumber(broken) or 0) > 0 and (", " .. broken .. " broken") or "")
                .. (bill and (", repair about " .. money(bill)) or "")
                .. (v.isMe and "" or age(dat))
        end
    end
    if a.Played then
        local okT, total, _, pat = pcall(a.Played, a, key)
        if okT and total then out[#out + 1] = "Played: " .. playedText(total) .. (v.isMe and "" or age(pat)) end
    end
    -- Profession cooldowns (ForeverForge Training: the "cooldowns" part,
    -- { [name] = ready at } or { [name] = { t = ready at, line } }).
    if type(v.cooldowns) == "table" then
        local now = (F.Now and F.Now()) or 0
        local list = {}
        for name, e in pairs(v.cooldowns) do
            local t = tonumber(type(e) == "table" and e.t or e)
            if type(name) == "string" and t then
                list[#list + 1] = name .. ": " .. ((t <= now) and "ready" or ("ready in " .. a:Ago(now - (t - now), true)))
            end
        end
        table.sort(list)
        if #list > 0 then out[#out + 1] = "Cooldowns: " .. table.concat(list, ", ") end
    end
    -- Class quests (ForeverForge Training: T.ClassQuestText(key)).
    local T = _G.ForeverForgeTraining
    if type(T) == "table" and type(T.ClassQuestText) == "function" then
        local okQ, text = pcall(T.ClassQuestText, key)
        if okQ and type(text) == "string" and text ~= "" then out[#out + 1] = "Class quests: " .. text end
    end
    if not v.isMe and a.Waiting then
        local okW, list = pcall(a.Waiting, a, key)
        local parts = {}
        for _, w in ipairs(okW and type(list) == "table" and list or {}) do
            if type(w.text) == "string" then parts[#parts + 1] = w.text end
        end
        if #parts > 0 then out[#out + 1] = "Waiting: " .. table.concat(parts, " \194\183 ") end
    end
    return out
end

--- The age column: "playing", "6 days ago" (red once stale), "not seen yet".
local function ageText(row)
    if row.isMe then return "|cff" .. hex(M.color.accent) .. "playing|r" end
    if not row.seen then return "|cff" .. hex(M.color.textFaint) .. "not seen yet|r" end
    local a = A()
    local ok, t = pcall(a.AgeText, a, row.key, "seen", { long = true, color = true })
    if ok and type(t) == "string" and t ~= "" then return t end
    return a:Ago(row.seen)
end

local function placeRight(frame, line, x, width)
    frame:ClearAllPoints()
    if width then
        frame:SetPoint("LEFT", line, "RIGHT", x + math.floor((width - (frame:GetWidth() or width)) / 2), 0)
    else
        frame:SetPoint("LEFT", line, "RIGHT", x, 0)
    end
end

--- One character's row; returns its frame and its controls.
local function buildRosterRow(holder, row, index, y)
    local a = A()
    local key = row.key
    local line
    if W.ListRow then
        line = W:ListRow(holder, { index = index, height = ROW_H - 2 })
    else
        line = F.NewFrame("Frame", nil, holder)
        line:SetHeight(ROW_H - 2)
    end
    line:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
    line:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
    local controls = { line = line, key = key }

    -- Name, class and level.
    local nameHost = F.NewFrame("Frame", nil, line)
    nameHost:SetPoint("LEFT", line, "LEFT", NAME_X, 0)
    nameHost:SetPoint("RIGHT", line, "RIGHT", NAME_RIGHT, 0)
    nameHost:SetHeight(ROW_H - 4)
    local name = label(nameHost, a:Name(row), 12, M.color.text)
    name:SetPoint("LEFT", nameHost, "LEFT", 0, 0)
    name:SetWordWrap(false)
    if (name:GetStringWidth() or 0) > 180 then name:SetWidth(180) end
    local cl = classLevel(row)
    local sub = label(nameHost, cl, 11, M.color.textDim)
    sub:SetPoint("LEFT", name, "RIGHT", 8, 0)
    sub:SetPoint("RIGHT", nameHost, "RIGHT", 0, 0)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    controls.name, controls.sub = name, sub
    if nameHost.SetMouseMotionEnabled then nameHost:SetMouseMotionEnabled(true) else nameHost:EnableMouse(true) end
    -- A click on an alt's name looks through it in the Characters window
    -- (UI/AltsFind.lua), when that part is on and the alt is included (read
    -- live: INCLUDE changes without a redraw). Said in the tooltip.
    local function viewerOn()
        local AF = F.AltsFind
        return AF and AF.On and AF:On("view") and true or false
    end
    local function canLook()
        if row.isMe or not viewerOn() then return false end
        local alts = A()
        if alts and alts.IsIncluded then
            local ok, inc = pcall(alts.IsIncluded, alts, key)
            if not (ok and inc) then return false end
        end
        return true
    end
    if not row.isMe then
        if nameHost.SetMouseClickEnabled then nameHost:SetMouseClickEnabled(true) else nameHost:EnableMouse(true) end
        nameHost:SetScript("OnMouseUp", function(_, button)
            if button ~= nil and button ~= "LeftButton" then return end
            if canLook() then F.AltsFind:Open("view", key) end
        end)
    end
    W.AttachTooltip(nameHost, a:Name(row, { tag = true }), function()
        local text = nameTooltip(row)
        if canLook() then
            text = text .. "\nClick to look through their bags, bank and mail."
        elseif not row.isMe and viewerOn() then
            text = text .. "\nInclude it to look through its bags, bank and mail."
        end
        return text
    end)
    controls.canLook, controls.nameHost = canLook, nameHost

    -- LAST SEEN.
    local age = label(line, ageText(row), 11, M.color.textMuted)
    age:SetWidth(COL.ageW)
    age:SetJustifyH("RIGHT")
    age:SetWordWrap(false)
    placeRight(age, line, COL.age - COL.ageW)
    controls.age = age

    -- INCLUDE.
    local include = W:Toggle(line, function(on)
        if a.SetIncluded then a:SetIncluded(key, on) end
    end)
    include:SetChecked(row.isMe or row.included, true)
    placeRight(include, line, COL.include, 26)
    if row.isMe then
        include:Disable()
        W.AttachTooltip(include, "Include", "The character you're playing always counts.")
    else
        W.AttachTooltip(include, "Include " .. a:Name(row, { plain = true, noBank = true }),
            "Counted in item tooltips, gear for alts, the bags, mail and the auction house. Off: left out everywhere, but still listed here. Characters you haven't ticked follow \"Include characters seen in the last\" below.")
    end
    controls.include = include

    -- BANK: one per faction. A LEVELS box still holding the keyboard lets
    -- go first (saving what's in it), so the redraw isn't held back and
    -- the old bank's tick goes at once.
    local bank = W:Toggle(line, function(on)
        if not a.SetBank then return end
        releaseLevels()
        if on then a:SetBank(key) else a:SetBank(key, false) end
        Page:Redraw()
    end)
    bank:SetChecked(row.bank, true)
    placeRight(bank, line, COL.bank, 26)
    W.AttachTooltip(bank, "Bank character",
        "Marks your bank character on this faction: \"(Bank)\" goes after its name wherever it shows. Only one per faction - ticking this one unticks the other. Untick it to have none.")
    controls.bank = bank

    -- LEVELS: this character's own level window (blank = the global one).
    -- Read from the saved record, not the roster's cached view: a record
    -- made by this very box isn't in the view until the next rebuild.
    local own = ownLevelWindow(key)
    local levels = W:EditBox(line, {
        width = COL.levelsW, height = 20, fontSize = 11,
        text = own and tostring(own) or "", placeholder = tostring(globalLevelWindow()),
        onChange = function(t)
            local n = tonumber(t)
            if a.SetLevelWindow then a:SetLevelWindow(key, n) end
        end,
    })
    if levels.editBox.SetNumeric then levels.editBox:SetNumeric(true) end
    if levels.editBox.SetMaxLetters then levels.editBox:SetMaxLetters(2) end
    levels.editBox:HookScript("OnEditFocusGained", function() editing = true end)
    levels.editBox:HookScript("OnEditFocusLost", function()
        focusLost()
        Page:RefreshRow(controls)   -- shows the saved value ("25" kept as 20)
    end)
    placeRight(levels, line, COL.levels)
    local plain = a:Name(row, { plain = true, noBank = true })
    -- The holder takes the hover too (its edges, and the whole box when
    -- the box itself is locked), so the explanation always shows.
    if levels.SetMouseMotionEnabled then levels:SetMouseMotionEnabled(true) else levels:EnableMouse(true) end
    -- A linked character counts only unless its account shares details
    -- (sync v2: row.synced), which carry its gear and level.
    local locked = (row.isMe or (row.countsOnly and not row.synced)) and true or false
    if locked then
        levels:SetAlpha((F.Defaults and F.Defaults.disabledAlpha) or 0.4)
        levels.editBox:EnableMouse(false)
        W.AttachTooltip(levels, "Level window", row.isMe
            and "Gear for you is judged at your level: this is for your alts."
            or "Gear can't be judged for a linked account's characters yet: their account sends counts only.")
    else
        local function body()
            return string.format(
                "Gear up to this many levels above %s's own still counts as an upgrade for them. Empty = the setting below (%d). 0 = only gear they can wear now.",
                plain, globalLevelWindow())
        end
        W.AttachTooltip(levels, "Level window for " .. plain, body)
        W.AttachTooltip(levels.editBox, "Level window for " .. plain, body)
    end
    controls.levels = levels
    controls.row, controls.locked = row, locked

    -- COLOR: the border on items set aside for them in the bags.
    if not row.isMe then
        local swatch = W:ColorSwatch(line, {
            format = "rgb", size = 16, unset = true,
            get = function()
                local c = a.Color and a:Color(key)
                if type(c) == "table" and c.r then return { c.r, c.g, c.b, 1, r = c.r, g = c.g, b = c.b } end
                return nil
            end,
            set = function(c)
                if not a.SetColor then return end
                if c == nil then a:SetColor(key, nil)
                else a:SetColor(key, c.r or c[1], c.g or c[2], c.b or c[3]) end
            end,
            tooltipTitle = plain .. "'s color",
            tooltipBody = "The border on items set aside for " .. plain
                .. " in your bags (when \"Alt colors in the bags\" is on). Unpicked: the bags' usual borders.",
        })
        placeRight(swatch, line, COL.color)
        controls.color = swatch
    end

    -- FORGET: shown while the pointer is on the row.
    local forget = W:Button(line, "FORGET", "danger", COL.forgetW, 20)
    placeRight(forget, line, COL.forget)
    local canForget = not row.isMe and not row.account
    if not canForget and forget.SetEnabledState then forget:SetEnabledState(false) end
    forget:SetScript("OnClick", function()
        if not canForget then return end
        -- What goes (plan GAP-39): core's record and settings copy, and
        -- each installed module's own list for it (each clears its own
        -- on FG_ALT_FORGOTTEN).
        local text = string.format("Forget %s? Removed from this account: %s. They come back the next time %s logs in.",
            plain, Page.ForgetList(), plain)
        local function doIt()
            if a.Forget then a:Forget(key) end
            Page:Redraw()
        end
        if W.Confirm then
            W:Confirm(text, doIt, nil, { title = "Forget this character?", yesText = "FORGET" })
        else
            doIt()
        end
    end)
    if canForget then
        W.AttachTooltip(forget, "Forget " .. plain, "Remove everything saved about this character from this account. It comes back when it logs in.")
    end
    forget:Hide()
    controls.forget, controls.canForget = forget, canForget
    return controls
end

-- What each installed module drops for a forgotten character.
-- Only what each module really clears on FG_ALT_FORGOTTEN (Bags keeps
-- the alt's list and its items, so it isn't named).
Page.FORGET_PARTS = {
    { "training", "its recipes and trainer lists in Training" },
    { "macros", "its pending macro shares in Macros" }, { "mmt", "its place in Mass Mail & Trade's recipients" },
    { "auction", "its auctions and shopping in Auction" },
}

--- "their saved bags, bank, mail, gear, gold and settings copy, its
--- recipes and trainer lists in Training, ..." - only the modules installed.
function Page.ForgetList()
    local parts = { "their saved bags, bank, mail, gear, gold and settings copy" }
    for _, e in ipairs(Page.FORGET_PARTS) do
        if Page:ModuleStatus(e[1]) == "active" then parts[#parts + 1] = e[2] end
    end
    return table.concat(parts, ", ")
end

--- The FORGET buttons show on the row under the pointer.
local function watchHover(holder)
    local acc = 0
    holder:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.08 then return end
        acc = 0
        for _, c in pairs(self.rows or {}) do
            if c.forget and c.line and c.line.IsMouseOver then
                local over = c.line:IsMouseOver() and true or false
                if c.forget:IsShown() ~= over then c.forget:SetShown(over) end
            end
        end
    end)
end

local function buildCaptions(holder)
    local head = F.NewFrame("Frame", nil, holder)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, 0)
    head:SetHeight(CAPTION_H)
    local function at(text, x, width, justify)
        local l = caption(head, text)
        l:ClearAllPoints()
        if width then
            l:SetWidth(width)
            l:SetJustifyH(justify or "CENTER")
        end
        l:SetPoint("LEFT", head, x and "RIGHT" or "LEFT", x or (NAME_X + 2), 0)
        return l
    end
    at("CHARACTER")
    at("LAST SEEN", COL.age - COL.ageW, COL.ageW, "RIGHT")
    at("INCLUDE", COL.include - 12, 50)
    at("BANK", COL.bank - 12, 50)
    at("LEVELS", COL.levels - 4, COL.levelsW + 8)
    at("COLOR", COL.color - 10, 40)
    return head
end

function Page:BuildRoster(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    if not alive() then
        holder:SetHeight(28)
        local l = label(holder, "Your other characters need a newer ForeverForge core file - exit and restart the game.", 12, M.color.textDim)
        l:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -4)
        return holder
    end
    local groups = rosterGroups()
    holder:SetHeight(rosterContentHeight(groups))
    holder.rows = {}
    buildCaptions(holder)

    local y = -CAPTION_H
    local index = 0
    for i, g in ipairs(groups) do
        if i > 1 then y = y - GAP end
        local host, x = headingHost(holder, y, HEAD_H)
        local title = label(host, g.title, 11, M.color.textBright, "display")
        title:SetPoint("LEFT", host, "LEFT", x, 0)
        local subText = g.sub
        if g.online then
            subText = (subText and (subText .. " \194\183 ") or "") .. "|cff" .. hex(M.color.green) .. g.online .. " online|r"
        end
        local n = 0
        for _, row in ipairs(g.rows) do if not row.isMe then n = n + 1 end end
        subText = (subText and (subText .. "  ") or "") .. "(" .. n .. ")"
        local sub = label(host, subText, 11, M.color.textDim, "mono")
        sub:SetPoint("LEFT", title, "RIGHT", 10, 0)
        y = y - HEAD_H
        for _, row in ipairs(g.rows) do
            index = index + 1
            holder.rows[row.key] = buildRosterRow(holder, row, index, y)
            y = y - ROW_H
        end
    end
    if not hasAlts(groups) then
        local none = label(holder, "No other characters yet - log in on each once, or link an account (Core \194\187 Upgrades \194\187 Other accounts).",
            12, M.color.textFaint)
        none:SetPoint("TOPLEFT", holder, "TOPLEFT", NAME_X, y - 10)
        none:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
        none:SetJustifyH("LEFT")
        holder.empty = none
    end
    watchHover(holder)
    holder.fgUpdate = function(self) Page:RefreshRoster(self) end
    Page.roster = holder
    return holder
end

--- Bring one row's own controls up to date without rebuilding the page
--- (INCLUDE, LEVELS, COLOR and the age show only their own character).
function Page:RefreshRow(c)
    local a = A()
    if not (c and a) then return end
    local key = c.key
    if c.include and not (c.row and c.row.isMe) and a.IsIncluded then
        local ok, on = pcall(a.IsIncluded, a, key)
        if ok and c.include.checked ~= (on and true or false) then c.include:SetChecked(on, true) end
    end
    if c.levels then
        c.levels:SetPlaceholder(tostring(globalLevelWindow()))
        local box = c.levels.editBox
        if not (box and box.HasFocus and box:HasFocus()) and not c.locked then
            local own = ownLevelWindow(key)
            local want = own and tostring(own) or ""
            if c.levels:GetText() ~= want then c.levels:SetText(want) end
        end
    end
    if c.color and c.color.Refresh then c.color:Refresh() end
    if c.age and c.row then c.age:SetText(ageText(c.row)) end
end

--- Every row in place: a global setting moved (the level window's
--- placeholder, the stale age's red, who "Include ... seen in the last"
--- takes in). Called by the settings window on FG_SETTING_CHANGED.
function Page:RefreshRoster(holder)
    holder = holder or self.roster
    for _, c in pairs(holder and holder.rows or {}) do self:RefreshRow(c) end
end

------------------------------------------------------------ Other faction

--- The other faction's characters (yours and linked accounts'), for
--- information only.
local function otherRows()
    if not alive() then return {} end
    local mine = myFaction()
    local ok, rows = pcall(A().List, A(), { faction = "all", includeExcluded = true, sort = "name" })
    if not ok or type(rows) ~= "table" then return {} end
    local out = {}
    for _, row in ipairs(rows) do
        if row.faction and mine and row.faction ~= mine then out[#out + 1] = row end
    end
    return out
end

function Page:SetOtherOpen(on)
    otherOpen = on and true or false
    self:Redraw(true)
end

function Page:OtherOpen() return otherOpen end

function Page:OtherHeight()
    local rows = otherRows()
    if #rows == 0 then return 0 end
    return HEAD_H + (otherOpen and #rows * INFO_H or 0) + 2 * PAD
end

function Page:BuildOther(parent)
    local rows = otherRows()
    if #rows == 0 then return nil end
    local a = A()
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(HEAD_H + (otherOpen and #rows * INFO_H or 0))
    holder.rows = {}

    local factions = {}
    for _, row in ipairs(rows) do factions[row.faction] = true end
    local names = {}
    for f in pairs(factions) do names[#names + 1] = string.upper(f) end
    table.sort(names)

    local host, x = headingHost(holder, 0, HEAD_H)
    local title = label(host, "OTHER FACTION \194\183 " .. table.concat(names, ", "), 11, M.color.textBright, "display")
    title:SetPoint("LEFT", host, "LEFT", x, 0)
    local sub = label(host, "(" .. #rows .. ")  for information only - can't mail or share", 11, M.color.textDim, "mono")
    sub:SetPoint("LEFT", title, "RIGHT", 10, 0)
    local fold = W:Button(host, otherOpen and "HIDE" or "SHOW", "ghost", 64, 20)
    fold:SetPoint("RIGHT", host, "RIGHT", -4, 0)
    fold:SetScript("OnClick", function() Page:SetOtherOpen(not otherOpen) end)
    W.AttachTooltip(fold, otherOpen and "Hide them" or "Show them",
        "Your characters on the other faction. Their items still show in tooltips when asked, but nothing is mailed, routed or counted for them while you play this faction.")
    holder.fold = fold

    if otherOpen then
        local y = -HEAD_H
        for i, row in ipairs(rows) do
            local line
            if W.ListRow then
                line = W:ListRow(holder, { index = i, height = INFO_H - 2 })
            else
                line = F.NewFrame("Frame", nil, holder)
                line:SetHeight(INFO_H - 2)
            end
            line:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
            line:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
            local name = label(line, a:Name(row, { tag = true }), 12, M.color.text)
            name:SetPoint("LEFT", line, "LEFT", NAME_X, 0)
            name:SetWordWrap(false)
            local cl = classLevel(row)
            local s = label(line, cl ~= "" and (cl .. " \194\183 " .. tostring(row.faction)) or tostring(row.faction), 11, M.color.textDim)
            s:SetPoint("LEFT", name, "RIGHT", 8, 0)
            s:SetPoint("RIGHT", line, "RIGHT", NAME_RIGHT, 0)
            s:SetJustifyH("LEFT")
            s:SetWordWrap(false)
            local age = label(line, ageText(row), 11, M.color.textMuted)
            age:SetWidth(COL.ageW)
            age:SetJustifyH("RIGHT")
            age:SetWordWrap(false)
            age:ClearAllPoints()
            age:SetPoint("LEFT", line, "RIGHT", COL.age - COL.ageW, 0)
            holder.rows[row.key] = { line = line, name = name, age = age, key = row.key }
            y = y - INFO_H
        end
    end
    Page.other = holder
    return holder
end

------------------------------------------------- Focus, missed play, size

local FOCUS_H = 34
local MISSED_LINE_H = 16

--- The focus alt row: the suite-wide focus (plan DATA-15) with the shared
--- picker (W:AltPicker), or nothing on an older core.
function Page:FocusHeight()
    local a = A()
    if not (alive() and W.AltPicker and a.FocusChoices) then return 0 end
    return FOCUS_H + 2 * PAD
end

function Page:BuildFocus(parent)
    if self:FocusHeight() == 0 then return nil end
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(FOCUS_H)
    local name = label(holder, "Focus alt", 12, M.color.text)
    name:SetPoint("TOPLEFT", holder, "TOPLEFT", NAME_X, -2)
    local desc = label(holder, "The alt the suite thinks of first: its upgrade arrows in the bags, the tooltips' first row, quest rewards. Auto takes the alt you played last.",
        11, M.color.textDim)
    desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    desc:SetPoint("RIGHT", holder, "RIGHT", -230, 0)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(false)
    local picker = W:AltPicker(holder, { width = 210, prefix = "", tooltipTitle = "Focus alt" })
    picker:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
    holder.picker = picker
    Page.focusPicker = picker
    return holder
end

--- Characters this PC missed play on (plan GAP-36): played on another PC.
local function missedList()
    local a = A()
    if not (alive() and a.Missed) then return {} end
    local ok, list = pcall(a.Missed, a)
    return (ok and type(list) == "table") and list or {}
end

--- "Brandy Mae: level 20 -> 22, gold +3g, played 2h more".
function Page.MissedText(e)
    local a = A()
    local parts = {}
    if type(e.level) == "table" and e.level.from and e.level.to then
        parts[#parts + 1] = "level " .. e.level.from .. " -> " .. e.level.to
    end
    if tonumber(e.money) and e.money ~= 0 then
        parts[#parts + 1] = "gold " .. (e.money > 0 and "+" or "-") .. money(math.abs(e.money))
    end
    if tonumber(e.played) and e.played > 0 then parts[#parts + 1] = "played " .. (playedText(e.played) or "?") .. " more" end
    return a:Name(e.key, { plain = true }) .. ": " .. (#parts > 0 and table.concat(parts, ", ") or "changed")
end

function Page:MissedHeight()
    local n = #missedList()
    if n == 0 then return 0 end
    return 22 + math.min(n, 4) * MISSED_LINE_H + 2 * PAD
end

function Page:BuildMissed(parent)
    local list = missedList()
    if #list == 0 then return nil end
    local a = A()
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(22 + math.min(#list, 4) * MISSED_LINE_H)
    M:CreatePanel(holder, "inset")
    local head = label(holder, "Played on another PC: " .. #list .. (#list == 1 and " character" or " characters")
        .. " changed since this PC last saw " .. (#list == 1 and "it" or "them") .. ". Their saved info may be behind.", 11, M.color.amber)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", 8, -5)
    head:SetPoint("RIGHT", holder, "RIGHT", -70, 0)
    head:SetJustifyH("LEFT")
    head:SetWordWrap(false)
    for i, e in ipairs(list) do
        if i > 4 then break end
        local text = Page.MissedText(e)
        if i == 4 and #list > 4 then text = "+" .. (#list - 3) .. " more" end
        local l = label(holder, text, 11, M.color.textMuted)
        l:SetPoint("TOPLEFT", holder, "TOPLEFT", 16, -(5 + 16 + (i - 1) * MISSED_LINE_H))
        l:SetPoint("RIGHT", holder, "RIGHT", -8, 0)
        l:SetJustifyH("LEFT")
        l:SetWordWrap(false)
    end
    local ok = W:Button(holder, "GOT IT", "ghost", 60, 20)
    ok:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -4, -3)
    ok:SetScript("OnClick", function()
        if a.ClearMissed then pcall(a.ClearMissed, a) end
        Page:Redraw()
    end)
    W.AttachTooltip(ok, "Got it", "Hide this until another PC plays them again.")
    holder.ok = ok
    return holder
end

--- The THIS CHARACTER strip (Core/AltCheck.lua): what isn't read yet on
--- the character you're playing. 0 (no row) when nothing is missing.
function Page:CheckHeight()
    local C = F.AltCheck
    if not (alive() and C and C.StripHeight and C.Strip) then
        Page.checkH = 0
        return 0
    end
    local ok, h = pcall(C.StripHeight, C)
    h = ok and tonumber(h) or 0
    Page.checkH = h
    return h > 0 and (h + 2 * PAD) or 0
end

function Page:BuildCheck(parent)
    if self:CheckHeight() == 0 then return nil end
    -- Its height moving (the professions done, the checklist shows) draws
    -- the page again.
    local strip = F.AltCheck:Strip(parent, { onHeight = function() Page:Redraw() end })
    Page.checkStrip = strip
    return strip
end

--- "Saved alt data: 412 KB for 14 characters" (plan GAP-38), and who is
--- over the budget.
function Page.SizeText()
    local a = A()
    if not (alive() and a.Size) then return nil end
    local ok, total, _, chars = pcall(a.Size, a)
    if not ok or not tonumber(total) then return nil end
    local kb = math.floor(total / 1024 + 0.5)
    local text = "Saved alt data: " .. kb .. " KB" .. (tonumber(chars) and (" for " .. chars .. (chars == 1 and " character" or " characters")) or "")
    if a.OverBudget then
        local okB, over = pcall(a.OverBudget, a)
        if okB and type(over) == "table" and #over > 0 then
            local names = {}
            for i, e in ipairs(over) do
                if i > 3 then names[#names + 1] = "+" .. (#over - 3) break end
                names[#names + 1] = a:Name(e.key, { plain = true }) .. " " .. math.floor((tonumber(e.bytes) or 0) / 1024 + 0.5) .. " KB"
            end
            text = text .. " \194\183 large: " .. table.concat(names, ", ")
        end
    end
    return text
end

function Page:BuildSize(parent)
    local text = Page.SizeText()
    if not text then return nil end
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(16)
    local l = label(holder, text, 11, M.color.textFaint, "mono")
    l:SetPoint("LEFT", holder, "LEFT", NAME_X, 0)
    l:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
    l:SetJustifyH("LEFT")
    l:SetWordWrap(false)
    holder.text = l
    return holder
end

---------------------------------------------- Alt support in your modules

-- What each suite addon adds for your alts (Walord 10-11: spell it out so
-- players try the others). Core alone already gives the tooltips; a module
-- that's installed can say more with `altSupport` in its Registry info,
-- which wins over the text here (shown when the module isn't installed, or
-- is too old to say). Each text describes what the code really does (10-12,
-- read from every module); `lines` = how many lines its text may take.
Page.MODULES = {
    { key = "core", name = "ForeverForge (core)", lines = 4,
      text = "Item tooltips list what you and your alts have, each with how old it is (hold Shift for more alts), mail and auctions included, and which alt an item is an upgrade for. Rewards and loot rolls name the alt they suit; quest starters show who still needs them; shops mark recipes your alts can learn and count what your alts have. Reminders about alts' mail and ended auctions, the Characters window, and (Bank) after your bank character's name." },
    { key = "bags", name = "Bags", lines = 3,
      text = "An Alts section for what's set aside for each alt: drag items in (here or in the Categories window), gear you loot that's an upgrade for an alt is filed for it, and APPLY MATS gives crafting mats to the alts whose professions use them. At the mailbox, MAIL fills a letter for an alt in one click. Vendor sales keep back what an alt could use." },
    { key = "auction", name = "Auction", lines = 3,
      text = "\"Shopping for\" an alt: its upgrades and what it can use are marked, and what you buy is set aside for it in your bags. Posting shows what your alts hold and never undercuts them. My auctions lists every character's listings, and the Sniper can buy upgrades for your alts." },
    { key = "training", name = "Training", lines = 3,
      text = "Professions: craft with your alts' mats, see who knows a recipe and which alt can make it, recipe tooltips and a shopping list. Trainers: an ALTS tab, upcoming spells and a training budget for each alt, rank reminders and trainer tooltips." },
    { key = "mmt", name = "Mass Mail & Trade",
      text = "Mails everything your bags set aside for your alts, one letter per click (you click Send); a My alts button by the To: box, and a card for the character you're mailing or trading." },
    { key = "ui", name = "UI", lines = 3,
      text = "Quest log: your alts on the same quest and the items they hold toward its objectives. The XP and reputation bars show your alts' rested XP and standing on hover, and a chat line can say when loot is an upgrade for an alt (off until you turn it on)." },
    { key = "infopanels", name = "Info Panels",
      text = "Point at Gold for your alts' gold with how old each count is, plus Account Gold, Alt Mail and Focus Alt items for your panels." },
    { key = "skills", name = "Skill Tracker",
      text = "Point at a profession's bar to see your alts' rank in it, with how old each one is." },
    { key = "lfg", name = "LFG Bulletin Board",
      text = "Group posts say which of your alts fit the dungeon's level range and the role asked for; dungeon headings count them." },
    { key = "macros", name = "Macros",
      text = "See your other characters' macros and copy one over in one click, or SHARE yours: each character is asked at its next login." },
}

local LINE_H = 14   -- one more line of a module's text
-- Characters one line of a module's text holds at the page's narrowest
-- (about 115 at the 900 px window; less here so word wrap never cuts the
-- last words), and the most lines a row grows to.
Page.CHARS_PER_LINE = 100
Page.MAX_MODULE_LINES = 8

--- How many lines a module's row gives its text. The page's own fallback
--- text keeps its `lines` (sized by hand); an installed module's own
--- altSupport text is usually longer, so its row grows to fit it: the
--- module's `altSupportLines` when it says, else worked out from the
--- text's length (audit 10-12: Auction, Training, UI, MMT and LFG lost
--- their endings). Never fewer than the fallback's lines.
function Page:ModuleLines(entry, text)
    local base = math.max(2, tonumber(entry and entry.lines) or 2)
    if not entry or entry.key == "core" then return base end
    text = text or self:ModuleText(entry)
    if type(text) ~= "string" or text == entry.text then return base end
    local want
    local R = F.Registry
    local info = R and R.Get and R:Get(entry.key)
    if type(info) == "table" and tonumber(info.altSupportLines) then
        want = math.floor(tonumber(info.altSupportLines))
    else
        -- Color codes and links take no room on the line.
        local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
        want = math.ceil(#plain / Page.CHARS_PER_LINE)
    end
    return math.min(Page.MAX_MODULE_LINES, math.max(base, want))
end

--- One module's row height: two lines of text, more when it says (or
--- when the installed module's own text needs them).
local function moduleHeight(entry)
    local lines = Page:ModuleLines(entry)
    return MODULE_H + (lines - 2) * LINE_H
end
Page.ModuleHeight = moduleHeight

--- "active" (installed and on), "disabled" (installed, turned off) or
--- "missing" (not installed). Core is always active.
function Page:ModuleStatus(key)
    if key == "core" then return "active" end
    local R = F.Registry
    if not R then return "missing" end
    if R.Get and R:Get(key) then return "active" end
    if R.StatusOf then
        local ok, s = pcall(R.StatusOf, R, key)
        if ok and s then return s end
    end
    return "missing"
end

--- The line for a module: its own (Registry info altSupport) when it says.
function Page:ModuleText(entry)
    if entry.key == "core" then
        -- The key the tooltips really use (it may have been swapped to Alt
        -- for the Auction tooltip), matching the note under TOOLTIPS.
        local a = A()
        if a and a.KeyName then
            local ok, name = pcall(a.KeyName, a)
            if ok and type(name) == "string" then
                local hint = name == "Always" and "more alts are listed" or ("hold " .. name .. " for more alts")
                return (entry.text:gsub("%(hold Shift for more alts%)", "(" .. hint .. ")"))
            end
        end
        return entry.text
    end
    local info = F.Registry and F.Registry.Get and F.Registry:Get(entry.key)
    if type(info) == "table" and type(info.altSupport) == "string" and info.altSupport ~= "" then
        return info.altSupport
    end
    return entry.text
end

local STATUS_TEXT = {
    disabled = "installed, turned off in your addon list",
    missing = "not installed (on CurseForge)",
}

function Page:BuildModule(parent, entry)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(moduleHeight(entry) - 2 * PAD + 4)
    local status = self:ModuleStatus(entry.key)
    local alpha = status == "active" and 1 or 0.5

    local name = label(holder, entry.name, 12, M.color.text, "display")
    name:SetPoint("TOPLEFT", holder, "TOPLEFT", 4, -2)
    local tag
    if STATUS_TEXT[status] then
        tag = label(holder, STATUS_TEXT[status], 11, status == "disabled" and M.color.amber or M.color.textFaint, "mono")
        tag:SetPoint("LEFT", name, "RIGHT", 10, 0)
    end
    local shown = self:ModuleText(entry)
    local text = label(holder, shown, 11, M.color.textMuted)
    text:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    text:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    -- The same line count the row's height was sized from.
    if text.SetMaxLines then text:SetMaxLines(self:ModuleLines(entry, shown)) end
    name:SetAlpha(alpha)
    text:SetAlpha(alpha)
    holder.status, holder.name, holder.tag, holder.text = status, name, tag, text
    -- The core line names the detail key, which follows its setting.
    holder.fgUpdate = function() text:SetText(Page:ModuleText(entry)) end
    Page.modules = Page.modules or {}
    Page.modules[entry.key] = holder
    return holder
end

------------------------------------------------------------------ Options

-- Account-wide: whatever the footer's save scope, a change to one of these
-- is written again for every character (see the wiring at the bottom). Not
-- an option `set`: the schema keeps its default only without one.
Page.ACCOUNT_WIDE = {}
Page.DEFAULTS = {}      -- their schema defaults, for an account with none saved
local function shared(o)
    Page.ACCOUNT_WIDE[o.key] = true
    Page.DEFAULTS[o.key] = o.default
    return o
end

local function masterOn(s) return s:Get("alts.enabled", true) ~= false end
local function checkOn(s) return masterOn(s) and s:Get("alts.check", true) ~= false end

-- For alt rows on core's other pages (Core/Init.lua: quest rewards, Auto
-- quest, linked accounts): account-wide like these, and greyed out while
-- "Alt-aware features" is off.
Page.Shared = shared
Page.MasterOn = masterOn

-- The BAGS rows are read only by ForeverForge Bags (audit 10-12): without
-- it they grey out under a note saying so, instead of looking live and
-- doing nothing (and "All categories" can't be stored for a later merge).
local function bagsOn(s) return masterOn(s) and Page:ModuleStatus("bags") == "active" end
Page.BagsOn = bagsOn

--- The note under BAGS: "" while Bags is installed and on.
function Page.BagsNote()
    local status = Page:ModuleStatus("bags")
    if status == "active" then return "" end
    if status == "disabled" then
        return "These need ForeverForge Bags, which is turned off in your addon list."
    end
    return "These need ForeverForge Bags, which isn't installed (on CurseForge)."
end

function Page:BuildBagsNote(parent)
    local text = Page.BagsNote()
    if text == "" then return nil end
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(16)
    local l = label(holder, text, 11, M.color.textFaint)
    l:SetPoint("LEFT", holder, "LEFT", NAME_X, 0)
    l:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
    l:SetJustifyH("LEFT")
    l:SetWordWrap(false)
    holder.text = l
    return holder
end

-- GAP-21's switch (F.AltsFind:MissLine): account-wide and on. Only
-- ForeverForge Bags' search asks it, when nothing in your bags matches
-- (Container QueueMissLine), so it sits under BAGS with the other rows
-- that need Bags.
Page.FIND_IN_BAGS = shared({
    key = "alts.findInBags", type = "toggle", default = true,
    parent = "alts.enabled", enabledIf = bagsOn,
    name = "Bag search looks on your alts",
    desc = "When a search in your bags finds nothing, it says which of your alts has it: \"Not here - Brandy Mae 3 (bank, 2d)\".",
    keywords = "alt alts bags search find not here other characters",
})

--- The detail key's note: "Using Alt because the Auction tooltip uses
--- Shift." Only when it swapped.
local function detailNote()
    local a = A()
    if not (a and a.DetailKey and a.KeyName) then return nil end
    local ok, _, swapped = pcall(a.DetailKey, a)
    if not ok or not swapped then return nil end
    local name = a:KeyName()
    local theirs = name == "Alt" and "Shift" or "Alt"
    return "Using " .. name .. " because the Auction tooltip uses " .. theirs .. " for its own details."
end

local function moduleKeywords(entry)
    return string.lower("alt alts other characters module modules support installed " .. entry.name .. " " .. entry.text)
end

--- The page's schema options (Core/Init.lua: Core » Your characters).
function Page:Options()
    local opts = {
        shared({
            key = "alts.enabled", type = "toggle", default = false, easy = true,
            name = "Alt-aware features",
            desc = "The suite knows your other characters: who has an item, gear that's an upgrade for an alt, the bags' Alts section, mail and shopping for them. Off: everything works for this character only.",
            keywords = "alt alts characters other characters alt aware master switch on off mule bank alt focus stale",
        }),
        F.Options.Header("CHARACTERS", { key = "alts.headRoster", keywords = "alt alts characters roster" }),
        -- What isn't read yet on the character you're playing (Core/AltCheck.lua).
        {
            key = "alts.thisChar", type = "custom", bare = true, fullWidth = true, easy = true,
            parent = "alts.enabled", enabledIf = checkOn,
            name = "This character: info not read yet",
            keywords = "alt alts this character not read missing update professions bank mailbox auction house checklist",
            height = function() return Page:CheckHeight() end,
            build = function(row) return Page:BuildCheck(row) end,
        },
        {
            key = "alts.missed", type = "custom", bare = true, fullWidth = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Played on another PC",
            keywords = "alt alts another pc computer missed played changed behind two pcs",
            height = function() return Page:MissedHeight() end,
            build = function(row) return Page:BuildMissed(row) end,
        },
        {
            key = "alts.focus", type = "custom", bare = true, fullWidth = true, easy = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Focus alt",
            keywords = "alt alts focus picker which alt first auto only you any alt for",
            height = function() return Page:FocusHeight() end,
            build = function(row) return Page:BuildFocus(row) end,
        },
        {
            key = "alts.roster", type = "custom", bare = true, fullWidth = true, easy = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Your characters on this faction",
            keywords = "alt alts characters other characters include exclude bank alt bank toon mule level window color colour border forget remove delete stale last seen linked account",
            height = function() return Page:RosterHeight() end,
            build = function(row) return Page:BuildRoster(row) end,
        },
        {
            key = "alts.otherFaction", type = "custom", bare = true, fullWidth = true,
            name = "Your characters on the other faction",
            keywords = "alt alts characters other faction horde alliance cross faction",
            height = function() return Page:OtherHeight() end,
            build = function(row) return Page:BuildOther(row) end,
        },
        {
            key = "alts.dataSize", type = "custom", bare = true, fullWidth = true,
            name = "Saved alt data",
            keywords = "alt alts size data saved kb memory budget savedvariables",
            height = function() return Page.SizeText() and (16 + 2 * PAD) or 0 end,
            build = function(row) return Page:BuildSize(row) end,
        },
        shared({
            key = "alts.check", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Say what isn't read on this character",
            desc = "Your alts only know what this character showed the game. A THIS CHARACTER strip (here and on ROSTER) lists what isn't read yet - professions, bank, mailbox - with UPDATE PROFESSIONS, then the places to visit as a checklist.",
            keywords = "alt alts this character not read missing update professions bank mailbox auction house checklist strip",
        }),
        shared({
            key = "alts.checkLogin", type = "toggle", default = true,
            parent = "alts.check", enabledIf = checkOn,
            name = "Remind me at login",
            desc = "One chat line at login when professions or the bank aren't read on this character yet, with a link that updates them. Once per login, never after a /reload.",
            keywords = "alt alts this character not read login chat reminder notice professions bank",
        }),

        -- The Characters window (UI/AltsFind.lua): one switch per part, so
        -- any of them can be turned off on its own.
        F.Options.Header("CHARACTERS WINDOW", { key = "alts.headWindow",
            keywords = "alt alts characters window find search viewer" }),
        {
            key = "alts.findOpen", type = "action", text = "OPEN", variant = "ghost", width = 120,
            parent = "alts.enabled", enabledIf = masterOn, easy = true,
            name = "Characters window",
            desc = "Find an item or recipe on any of your characters, look through an alt's bags, bank and mail, see which alt an item is good for, and your professions. Also /forge find <name>.",
            keywords = "alt alts characters window find search where is item who has which alt viewer look bags bank mail professions played",
            onClick = function() if F.AltsFind and F.AltsFind.Open then F.AltsFind:Open() end end,
        },
        -- One key for it (Olli, 11-08; UI/AltsFind.lua "A key for the window").
        {
            key = "alts.windowKey", type = "custom",
            parent = "alts.enabled", enabledIf = masterOn, easy = true,
            name = "Key for the Characters window",
            desc = "Opens the Characters window on ROSTER (press again to close). Ctrl-C unless the game already uses Ctrl-C. Click to pick any key; a key already in use asks first, and gets its old job back when you clear or change this one.",
            keywords = "alt alts characters window key keybind binding shortcut hotkey ctrl c control roster open",
            build = function(row)
                local AF = F.AltsFind
                if not (AF and AF.CaptureKey) then return nil end
                local box = F.NewFrame("Frame", nil, row)
                box:SetSize(250, 28)
                local refresh = function()
                    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
                end
                local pick = W:Button(box, AF.KeyText(AF.WindowKey()), "ghost", 150, 28)
                pick:SetPoint("LEFT", box, "LEFT", 0, 0)
                pick:SetScript("OnClick", function() AF.CaptureKey(refresh) end)
                W.AttachTooltip(pick, "Pick a key", "Click, then press the key you want (Shift, Ctrl or Alt with it is fine).")
                local clear = W:Button(box, "CLEAR", "ghost", 90, 28)
                clear:SetPoint("LEFT", pick, "RIGHT", 8, 0)
                clear:SetScript("OnClick", function() AF.SetWindowKey("", refresh) end)
                W.AttachTooltip(clear, "No key", "The Characters window opens from here, /forge find or the minimap button only.")
                return box
            end,
        },
        shared({
            key = "alts.find", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Find on your characters",
            desc = "FIND: type part of an item's name and see which of your characters has it, where (bags, bank, worn, mail, auction house) and how old each count is. Recipes too: who knows one.",
            keywords = "alt alts find search item where who has recipe knows characters",
        }),
        shared({
            key = "alts.viewer", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Look through an alt",
            desc = "CHARACTER: what an alt wears and has in its bags, bank, mail and auctions, from when it was last read. Read only.",
            keywords = "alt alts viewer look bags bank mail worn gear inventory read only characters",
        }),
        shared({
            key = "alts.itemDrawer", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Which alt is this good for?",
            desc = "WHICH ALT?: pick or drop an item to see which of your characters can use it, who it's an upgrade for, and how many each has.",
            keywords = "alt alts which alt good for use upgrade item drawer can use characters",
        }),
        shared({
            key = "alts.profCoverage", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Professions across your characters",
            desc = "PROFESSIONS: which professions your characters have, their skill, and the ones nobody has yet.",
            keywords = "alt alts professions coverage skills crafting gathering missing characters",
        }),
        shared({
            key = "alts.rosterTab", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Your characters at a glance",
            desc = "ROSTER: every character with gold, free bag space, guild, played time and what waits for it, the focus alt, and how much alt data is saved. Characters not seen lately fold away.",
            keywords = "alt alts roster characters overview gold bags free guild played waiting focus",
        }),
        shared({
            key = "alts.forYou", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Upgrades your alts hold for you",
            desc = "FOR YOU: gear on your alts (bags, bank, mail) that would be an upgrade for the character you're playing, with ASK TO MAIL.",
            keywords = "alt alts upgrade for you gear held bank ask mail request",
        }),
        -- MAIL-07, the asker's side (UI/AltsFind.lua AF:Waiting).
        shared({
            key = "alts.waitingOn", type = "toggle", default = true,
            parent = "alts.forYou", enabledIf = function(s) return masterOn(s) and s:Get("alts.forYou", true) ~= false end,
            name = "What you asked your alts for",
            desc = "FOR YOU starts with what you asked your alts to mail you (REMIND ME, ASK TO MAIL) and isn't sent yet, with CANCEL.",
            keywords = "alt alts waiting asked request remind mail me cancel",
        }),
        shared({
            key = "alts.waitingLogin", type = "toggle", default = false,
            parent = "alts.waitingOn", enabledIf = function(s) return masterOn(s) and s:Get("alts.forYou", true) ~= false
                and s:Get("alts.waitingOn", true) ~= false end,
            name = "Remind me at login",
            desc = "A chat line at login: \"Waiting on Walord Bank: 2 Coarse Stone (asked 1 day ago)\".",
            keywords = "alt alts waiting asked request login chat reminder",
        }),
        shared({
            -- Off until it's checked in game that hiding the answer never
            -- swallows a /played the player typed at the same moment.
            key = "alts.played", type = "toggle", default = false,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Remember /played",
            desc = "About 10 seconds after you log in, the game is asked once for your played time (the answer stays out of chat), so ROSTER and PROFESSIONS can show it for each character. A /played you type in those few seconds may not show.",
            keywords = "alt alts played time played /played hours days characters",
        }),

        F.Options.Header("GEAR FOR ALTS", { key = "alts.headGear", keywords = "alt alts gear upgrade level" }),
        shared({
            key = "alts.levelWindow", type = "slider", default = 5, min = 0, max = 20, step = 1,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Count gear up to this many levels early",
            desc = "Gear an alt can wear within this many levels of its own still counts as an upgrade for it. 0 = only gear it can wear now. LEVELS above sets one alt's own.",
            keywords = "alt alts level window gear upgrade early levels above hold keep",
        }),
        shared({
            key = "upgrades.altLine", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Show upgrades for your other characters",
            desc = "An item's tooltip says which of your alts it's an upgrade for: \"Upgrade for Brandy Mae\". Hold the alt key for the alts it would beat but can't wear yet, and who could enchant it first.",
            keywords = "alt alts upgrade gear tooltip line better arrow other characters enchant weapon skill",
        }),
        shared({
            key = "alts.tipBags", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Bigger bags for your alts",
            desc = "A bag's tooltip says which alt it would help most: \"Bigger bag for: Brandy Mae (empty slot)\". Quivers, soul and herb bags only for alts that use them.",
            keywords = "alt alts bag bags bigger slots container quiver soul herb tooltip",
        }),

        F.Options.Header("TOOLTIPS", { key = "alts.headTips", keywords = "alt alts tooltip" }),
        shared({
            key = "alts.tooltip", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Show your characters in item tooltips",
            desc = "\"You\" first, then your alts who have the item, each with how old that count is.",
            keywords = "alt alts tooltip item count have bags bank who other characters",
        }),
        -- trini0815 (CurseForge, 11-07): with the core alone, your own count
        -- only showed next to an alt's. ForeverForge UI's tooltip and the
        -- Auction tooltip have their own switch and still decide there.
        shared({
            key = "alts.tipYou", type = "toggle", default = true,
            name = "How many you have, on every item",
            desc = "\"You: 9 (bags 5 \194\183 bank 4)\" on every item you have, even when none of your alts has it. Off: only next to your alts' counts. ForeverForge UI's tooltip has its own switch for this (UI \194\187 Tooltip \194\187 How many you have).",
            keywords = "item count how many have bags bank you tooltip own total stack",
        }),
        shared({
            key = "alts.detailKey", type = "segmented", default = "shift",
            values = { { "shift", "Shift" }, { "alt", "Alt" }, { "always", "Always" } },
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Show more alts while holding",
            desc = "Item tooltips list a few alts; hold this key for more of them (up to the number set below), where each one keeps it. Shift also pauses Automations at an NPC (Core \194\187 Automations) - pick Alt if that gets in the way.",
            keywords = "alt alts shift alt key modifier hold expand tooltip details always",
        }),
        {
            key = "alts.detailNote", type = "custom", bare = true, fullWidth = true,
            parent = "alts.detailKey",
            name = "Alt detail key note",
            keywords = "alt alts shift alt key auction tooltip",
            height = function() return detailNote() and NOTE_H or 0 end,
            build = function(row)
                local note = detailNote()
                if not note then return nil end
                local holder = F.NewFrame("Frame", nil, row)
                holder:SetHeight(NOTE_H - 6)
                local l = label(holder, note, 11, M.color.textDim)
                l:SetPoint("LEFT", holder, "LEFT", 2, 0)
                return holder
            end,
        },
        shared({
            key = "alts.rows", type = "slider", default = 3, min = 1, max = 10, step = 1,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Alts listed before \"+ more\"",
            desc = "How many alts an item's tooltip lists before it sums up the rest.",
            keywords = "alt alts rows lines tooltip more limit count",
        }),
        -- Core/AltTooltip.lua: the cap with the detail key held (or Always).
        shared({
            key = "alts.maxExpanded", type = "slider", default = 25, min = 10, max = 50, step = 5,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Alts listed while holding the key",
            desc = "With the key above held (or set to Always), an item's tooltip lists up to this many alts before \"+ more\". Never fewer than the number above.",
            keywords = "alt alts rows lines tooltip more limit count shift hold expanded all",
        }),
        shared({
            key = "alts.tipBanks", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Account and guild banks in tooltips",
            desc = "Items in the account bank or a guild bank get one line each, with when it was last seen. Only once the game has shown you one.",
            keywords = "alt alts account bank guild bank warband tooltip count shared",
        }),
        shared({
            key = "alts.tipUse", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Which alts can use what you can't",
            desc = "When an item's Requires line is red for you: \"Brandy Mae can use this\", or \"Kael meets the level (armor skill unknown)\" when part of it isn't known.",
            keywords = "alt alts can use requires level class skill red tooltip",
        }),
        -- Core/AltTooltip.lua (F.Alts:QuestNeeds) and Core/AutoQuest.lua.
        shared({
            key = "alts.questNeeds", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Quest items your alts need",
            desc = "\"Quest: 4/10 for Walord Smith (Paw Tribute)\" on items an alt's open quest still needs.",
            keywords = "alt alts quest objective item needs collect tooltip",
        }),
        shared({
            key = "alts.tipLockbox", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Who can open a lockbox",
            desc = "On a lockbox: which of your rogues can open it, with their Lockpicking.",
            keywords = "alt alts lockbox lockpicking rogue open locked chest tooltip",
        }),
        shared({
            key = "alts.tipRecipe", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Who can learn a recipe",
            desc = "On a recipe: which alts can learn it. ForeverForge Training shows its own, fuller lines instead when it's installed.",
            keywords = "alt alts recipe pattern plans learn profession tooltip",
        }),
        shared({
            key = "alts.tipMade", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Who can make it, and whose recipes use it",
            desc = "With the alt key held: \"Made by: Brandy Mae (knows it)\" and \"Used by Brandy Mae (Tailoring 120)\".",
            keywords = "alt alts made by crafted craft make recipe used by reagent material tooltip",
        }),
        shared({
            key = "alts.tipSets", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Set pieces on your alts",
            desc = "With the alt key held, on a set piece: how many of the set you have, and which pieces your alts hold.",
            keywords = "alt alts set item set pieces bonus tooltip",
        }),
        shared({
            key = "alts.tipCollect", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Mounts your alts learned",
            desc = "On a mount item: which alts already learned it - only when this game keeps mounts per character.",
            keywords = "alt alts mount collection learned collected tooltip",
        }),
        -- Core/Reputation.lua (R.TurnInLines).
        shared({
            key = "alts.repTurnIns", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Turn-in items: your alts' standing",
            desc = "On an item a faction takes as a turn-in (scourgestones, feathers, runecloth...): your standing and each alt's, and which ones still need it.",
            keywords = "alt alts reputation turn in turnin faction standing tooltip",
        }),
        shared({
            key = "alts.tipCurrency", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Your alts' currencies",
            desc = "A currency's tooltip lists the alts that hold it, with when each was read. Only currencies each character keeps for itself.",
            keywords = "alt alts currency currencies token honor marks tooltip",
        }),
        -- Core/AutoQuest.lua (F.WorldAlts:StarterLines).
        shared({
            key = "alts.questStarters", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Quest-starting items: who has done the quest",
            desc = "On an item that starts a quest and can be mailed, the tooltip says which of your characters haven't done that quest yet.",
            keywords = "alt alts quest starter starts a quest item done not done tooltip characters",
        }),

        -- Core/AutoQuest.lua (F.WorldAlts): the quest window and holidays.
        F.Options.Header("QUESTS", { key = "alts.headQuests", keywords = "alt alts quest quests" }),
        shared({
            key = "alts.questBanner", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Quest window: who else has this quest",
            desc = "A slim line under the quest window: which of your alts have the quest (and how far along) or have done it.",
            keywords = "alt alts quest window banner who has done progress",
        }),
        shared({
            key = "alts.questItems", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Quest window: which alts hold what you're missing",
            desc = "Turning in and short of an item: which alts hold it, where, and how old that count is.",
            keywords = "alt alts quest window items missing hold turn in",
        }),
        shared({
            key = "alts.holidays", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Holiday quests per character",
            desc = "During a holiday: how many of its quests each character has done.",
            keywords = "alt alts holiday holidays event quests hallow's end winter veil done",
        }),

        F.Options.Header("AGES", { key = "alts.headAges", keywords = "alt alts age stale old" }),
        shared({
            key = "alts.staleDays", type = "select", default = 7,
            values = { { 0, "Off" }, { 1, "1 day" }, { 3, "3 days" }, { 7, "7 days" }, { 14, "14 days" }, { 30, "30 days" } },
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Mark alt info older than",
            desc = "Every alt line says when it was last read. Older than this, the age turns red - in every addon of the suite.",
            keywords = "alt alts old stale age red last seen read days",
        }),
        shared({
            key = "alts.includeDays", type = "select", default = 30,
            values = { { 7, "7 days" }, { 14, "14 days" }, { 30, "30 days" }, { 60, "60 days" }, { 90, "90 days" }, { 0, "Any time" } },
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Include characters seen in the last",
            desc = "Characters you haven't ticked or unticked under INCLUDE count when they were played this recently.",
            keywords = "alt alts include days seen recent old characters",
        }),

        F.Options.Header("BAGS", { key = "alts.headBags", keywords = "alt alts bags" }),
        {
            key = "alts.bagsNote", type = "custom", bare = true, fullWidth = true,
            name = "Needs ForeverForge Bags",
            keywords = "alt alts bags needs requires installed module",
            height = function() return Page.BagsNote() ~= "" and (16 + 2 * PAD) or 0 end,
            build = function(row) return Page:BuildBagsNote(row) end,
        },
        Page.FIND_IN_BAGS,
        shared({
            key = "alts.bagColors", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = bagsOn,
            name = "Alt colors in the bags",
            desc = "Items set aside for an alt get that alt's COLOR as their border. Off: the bags' usual borders (quality and so on).",
            keywords = "alt alts bags color colour border item",
        }),
        shared({
            key = "alts.bagGroup", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = bagsOn,
            name = "Group the Alts section by alt",
            desc = "In the bags' Alts section, each alt's items sit together, in alt order. Off: sorted like any other section.",
            keywords = "alt alts bags group sort section order",
        }),
        -- ForeverForge Bags (Widgets/ItemButton.lua): the alt dot; "auto" =
        -- focus only once 8 or more alts are included (F.Alts:PipsMode).
        shared({
            key = "alts.pips", type = "select", default = "auto",
            values = { { "auto", "Auto" }, { "included", "Every alt" }, { "focus", "Focus alt only" }, { "off", "Off" } },
            parent = "alts.enabled", enabledIf = bagsOn,
            name = "Dot on items an alt wants",
            desc = "A small dot in the alt's color on items in your bags that are an upgrade, a recipe it can learn or a quest item for one of your alts; \"+\" when more than one. Auto: only the focus alt once you have 8 or more alts.",
            keywords = "alt alts dot pip bags item wants upgrade recipe quest marker",
        }),
        shared({
            key = "alts.globalCategories", type = "segmented", default = "alts",
            values = { { "alts", "Only alt categories" }, { "all", "All categories" } },
            parent = "alts.enabled", enabledIf = bagsOn,
            name = "Bag categories shared by your characters",
            desc = "Alt categories are always the same on every character. All categories: your custom bag categories too - Bags merges each character's, asks once about each clash, and RESTORE undoes the switch.",
            keywords = "alt alts bags categories global shared account merge custom",
        }),

        -- Core/Mail.lua (F.AltMail): its DEFAULTS table holds the same
        -- defaults, for an older settings page.
        F.Options.Header("MAIL AND AUCTIONS", { key = "alts.headMail",
            keywords = "alt alts mail mailbox auction expire logout" }),
        shared({
            key = "alts.mail", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Count your alts' mail",
            desc = "Opening the mailbox saves what's in it (the first 50 letters), so item tooltips show \"mail 20\" on that character, with how old the read is.",
            keywords = "alt alts mail mailbox letters count tooltip read inbox",
        }),
        shared({
            key = "alts.mailSent", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Count mail you send to your alts at once",
            desc = "Mail you send to one of your own characters (its full name) shows in tooltips right away as \"sent 5m ago, not seen\" until that character opens its mailbox.",
            keywords = "alt alts mail sent send letter pending on its way tooltip",
        }),
        shared({
            key = "alts.tipAH", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Show your alts' auctions in tooltips",
            desc = "Items an alt has up at the auction house show as \"AH 3\" in its row, as last read at the auction house. Ended auctions are never counted.",
            keywords = "alt alts auction auctions ah listed listings tooltip count",
        }),
        shared({
            key = "alts.mailExpiryWarn", type = "select", default = 3,
            values = { { 0, "Off" }, { 1, "1 day" }, { 2, "2 days" }, { 3, "3 days" }, { 5, "5 days" }, { 7, "7 days" } },
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Warn about alts' mail expiring",
            desc = "At login: one line when mail on an alt has less than this left, once per letter and once more when under a day is left.",
            keywords = "alt alts mail expire expiring warn warning cod login days",
        }),
        shared({
            key = "alts.ahEndedWarn", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Say when an alt's auctions have ended",
            desc = "At login: one line when auctions you left up on an alt are past their end time (sold, or back in its mail).",
            keywords = "alt alts auction auctions ended expired sold returned login",
        }),
        shared({
            key = "alts.logoutReminder", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Remind me at logout",
            desc = "While /camp or /quit counts down: one line if something is waiting - items set aside for alts still in your bags, alt mail about to expire, or a Mass Mail & Trade queue. Never stops the logout.",
            keywords = "alt alts logout log out camp quit reminder mail waiting",
        }),
        shared({
            key = "alts.mailMinimap", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Alts' mail on the minimap mail icon",
            desc = "Pointing at the minimap's mail icon also lists your alts' mail.",
            keywords = "alt alts mail minimap icon envelope hover tooltip",
        }),
        -- Core/Mail.lua (AM.RequestLine): one chat line at the mailbox.
        shared({
            key = "alts.mailRequests", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Say what your alts asked for at the mailbox",
            desc = "At the mailbox: one chat line listing what your alts asked this character to mail them, and how much of it you carry.",
            keywords = "alt alts mail mailbox request requests asked wants send chat",
        }),
        shared({
            key = "alts.mailBadge", type = "toggle", default = false,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Minimap letter when only alts have mail",
            desc = "A small dim letter by the minimap when one of your alts has mail and this character has none. Point at it for the list.",
            keywords = "alt alts mail minimap badge icon letter envelope",
        }),
        shared({
            key = "alts.asideWarn", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Warn when set-aside items go to someone else",
            desc = "Without Mass Mail & Trade: an amber edge and a chat line when a letter or trade to another player holds an item set aside for one of your alts. Never stops the send.",
            keywords = "alt alts set aside warn mail trade stranger edge",
        }),
        shared({
            key = "alts.requestLogin", type = "toggle", default = false,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Say what your alts asked for at login",
            desc = "At login: one line for what this character is waiting on from your alts, and one for what they asked it to mail.",
            keywords = "alt alts request requests asked waiting mail login",
        }),

        -- Core/Inventory.lua: the gold tooltip.
        F.Options.Header("GOLD", { key = "alts.headGold", keywords = "alt alts gold money" }),
        shared({
            key = "alts.goldWeek", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Gold this week",
            desc = "The gold tooltip adds how your gold and your alts' gold moved over the last 7 days.",
            keywords = "alt alts gold money week change earned spent tooltip",
        }),

        -- Core/Alts.lua's suggestions (F.Alts:Destination): which alt an item
        -- goes to in the bags and the mail. Each can be turned off.
        F.Options.Header("SUGGESTIONS FOR YOUR ALTS", { key = "alts.headRules",
            keywords = "alt alts suggest suggestion send route bags mail" }),
        shared({
            key = "alts.rule.altquest", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Quest items an alt still needs",
            desc = "An item an alt's open quest still needs is set aside for that alt.",
            keywords = "alt alts suggest quest objective item send",
        }),
        shared({
            key = "alts.rule.altde", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Gear for your disenchanter",
            desc = "Green and better gear nobody wants goes to your Disenchanter (its role) - any Enchanting disenchants any green or better on Forever.",
            keywords = "alt alts suggest disenchant disenchanter enchanting de send",
        }),
        shared({
            key = "alts.rule.altammo", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Ammo and class reagents",
            desc = "Arrows, bullets and class reagents you can't use go to the alt that can.",
            keywords = "alt alts suggest ammo arrows bullets reagents send",
        }),
        shared({
            key = "alts.rule.altrecipe", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Recipes an alt can learn",
            desc = "A recipe an alt can learn now is set aside for it.",
            keywords = "alt alts suggest recipe pattern learn send",
        }),
        shared({
            key = "alts.rule.altconsumable", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Food, potions and bandages for lower alts",
            desc = "Consumables 10 or more levels below you go to the alt closest to their level.",
            keywords = "alt alts suggest food drink potion bandage scroll consumable level send",
        }),
        -- WORLD-12: ForeverForge Bags registers the "altrep" rule (core's
        -- reputation turn-in table); it reads this like every rule.
        shared({
            key = "alts.rule.altrep", type = "toggle", default = true,
            parent = "alts.enabled", enabledIf = masterOn,
            name = "Reputation turn-ins for alts",
            desc = "A turn-in item (Runecloth, Scourgestones...) goes to the alt that still needs that reputation, when you don't.",
            keywords = "alt alts suggest reputation rep turn-in turnin faction runecloth send",
        }),

        F.Options.Header("ALT SUPPORT IN YOUR MODULES", { key = "alts.headModules", keywords = "alt alts modules addons support" }),
    }
    for _, entry in ipairs(self.MODULES) do
        local e = entry
        opts[#opts + 1] = {
            key = "alts.module." .. e.key, type = "custom", bare = true, fullWidth = true,
            name = e.name .. " alt support",
            keywords = moduleKeywords(e),
            height = function() return moduleHeight(e) end,
            build = function(row) return Page:BuildModule(row, e) end,
        }
    end
    return opts
end

------------------------------------------------------------------ Wiring

--- The settings this character holds for itself in core (its own copy,
--- over the account's), or nil.
local function ownCoreValue(path)
    local c = ForeverForgeCharDB
    local mine = type(c) == "table" and type(c.settings) == "table" and c.settings.core
    if type(mine) ~= "table" then return nil end
    return F.GetPath(mine, path)
end

local promoting = false

--- Write one alt setting for the account and every character. Its own
--- FG_SETTING_CHANGED is let through to everyone but this file.
local function writeAll(C, path, value)
    promoting = true
    local ok, err = pcall(C.Write, C, "core", path, value, "all")
    promoting = false
    if not ok then F.Errors.Caught("alt setting", err) end
end

--- Account-wide, whatever wrote it. One setting saved for this character
--- alone ("This character") or as the default (other characters keep
--- copies of their own): written again for every character. An import, an
--- undo or a reset of core (no path) sets this character's settings
--- wholesale: any alt setting it left as this character's own goes, and
--- the account's applies again - the account's alt settings aren't
--- something one character's import or undo can change.
local function keepAccountWide(moduleKey, path, value)
    if promoting then return end
    local C = F.Config
    if not (C and C.Write and C.GetAccountDefault) then return end
    if path == nil then
        if moduleKey ~= nil and moduleKey ~= "core" then return end
        for p in pairs(Page.ACCOUNT_WIDE) do
            if ownCoreValue(p) ~= nil then
                local v = C:GetAccountDefault("core", p)
                if v == nil then v = Page.DEFAULTS[p] end
                writeAll(C, p, v)
            end
        end
        return
    end
    if moduleKey ~= "core" or value == nil or not Page.ACCOUNT_WIDE[path] then return end
    -- Saved with the footer on "Every character" already: nothing to add.
    if C.GetScope and C:GetScope() == "all" and ownCoreValue(path) == nil then return end
    writeAll(C, path, value)
end
Page.KeepAccountWide = keepAccountWide

--- An alt's own setting changed. A new bank changes two rows (the old
--- one's tick and name), so the page is drawn again; the rest show only on
--- their own row, which catches up in place - a color picker drag or a
--- LEVELS commit never rebuilds the page.
local function onAltSetting(key, what)
    if not showing() then return end
    local R = Page.roster
    local c = key and R and R.rows and R.rows[key]
    if what == "bank" or not c then
        Page:Redraw()
    else
        Page:RefreshRow(c)
    end
end

--- Characters' data changed. Your own changes all the time while you play
--- (each loot, a gear swap, a bag scan) and your row shows none of it but
--- your level; anyone else's (a sync, a new character, a mail) redraws.
local function onAltsChanged(key, section)
    if key ~= nil and key == F.PlayerKey() and section ~= "level" and section ~= "forgotten" then return end
    Page:Redraw()
end

if F.Registry and F.Registry.On then
    F.Registry:On("FG_ALT_SETTINGS_CHANGED", onAltSetting)
    F.Registry:On("FG_ALTS_CHANGED", onAltsChanged)
    F.Registry:On("FG_ALT_FORGOTTEN", function() Page:Redraw() end)
    F.Registry:On("FG_MODULE_REGISTERED", function() Page:Redraw() end)
    F.Registry:On("FG_SETTING_CHANGED", keepAccountWide)
    -- The THIS CHARACTER strip appearing or going (the strip itself
    -- catches up in place while its height stays).
    F.Registry:On("FG_ALT_CHECK_CHANGED", function()
        if not showing() then return end
        local C = F.AltCheck
        local ok, h = pcall(C.StripHeight, C)
        if ok and (tonumber(h) or 0) ~= (Page.checkH or 0) then Page:Redraw() end
    end)
end
