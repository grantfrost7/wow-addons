--[[---------------------------------------------------------------------------
    ForeverForge - Core/AltCheck.lua

    What the suite hasn't read yet on the character you're playing (Walord
    10-12: "if certain windows need to be opened for alts info to read it
    like professions we should figure out a way to notify and maybe even
    put a button..."). Your other characters only know what this one let
    the game show: a profession's recipes need its window, the bank needs a
    banker, the mailbox a mailbox.

        F.Alts:Missing(key, opts) -> { entry, ... }: each part not read yet
            or gone stale, professions first. entry = { src, what, where
            (a place to go, or nil), task (checklist key, or nil), at (last
            read, nil = never), why ("never" | "old" | "learned" |
            "rank"), skillLine, icon, important }. src: "profs" (this
            character only, from ForeverForge Training: T.ProfessionsToRead,
            nil-checked), "equip", "bags" (both read by themselves - listed
            only when never read), "bank", "guildBank" (this guild's vault, once it was opened on this
            account; its newest read or opening counts), "mail"
            (alts.mail), "taxi" (with ForeverForge UI and its
            alts.flightPaths). Only what can go out of date without this
            character there is listed again after its first read: the
            mailbox when the game says new mail is waiting (why "new", the
            character you're playing), and the guild vault (others fill it)
            once older than "Mark alt info older than" (alts.staleDays; Off:
            never old) - on the strip only, never at login. Gear, bags, the bank, flight
            paths and auctions only change while the game shows them to us,
            so once read they stay right: listed only when never read, and
            the auction house never (a listing is saved as it's posted, its
            end time is known, and a sale arrives by mail) - Walord, 10-12.
            The account bank is never listed for the same reason.
            Professions follow Training's own rule, the one its UPDATE
            reads by. important: what the login line speaks for - a
            profession never read or with something new to read (not one
            only "old"), the bank or a mailbox never read.
            opts.profs = false leaves professions out.

        F.AltCheck:State() -> { profs, places, auto, tasks, any }: the same
            for this character, with the checklist (tasks seen this session
            stay, ticked once read).
        F.AltCheck:UpdateNext() -> ok, entry | reason: read the next
            profession (Training's T.ReadNextProfession - one per click, the
            game opens a profession window only from a click or key press).
        F.AltCheck:Strip(parent, opts) -> frame: the THIS CHARACTER strip
            (Core » Your characters, the Characters window's ROSTER):
            "Info not read yet: Tailoring, Enchanting · bank (visit a
            banker)" with UPDATE PROFESSIONS (2 LEFT); once the professions
            are read, a checklist of places ("Open your bank") that tick
            themselves as those windows open. opts.onHeight(h): its height
            changed. :Refresh() -> height (0 = hidden).

    At login (not after a /reload, never in a fight): one chat line when
    something important is missing - "Tailoring and Enchanting aren't
    read on this character yet - [click to update]. Also: open your bank
    once." ("Tailoring needs updating..." when it was read but a recipe
    was learned since.) A read that is only old never brings it. The link opens the strip and reads the first profession. Once a
    session, and not at all once the strip was closed (x) or everything is
    read.

    Settings (core, account-wide; UI/AltsPage.lua registers them):
    alts.check (the strip), alts.checkLogin (the chat line). Both follow
    "Alt-aware features". Event: FG_ALT_CHECK_CHANGED when what's missing
    changed.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local Alts = F.Alts
local AC = {}
F.AltCheck = AC

local DOT = " \194\183 "
local DAY = 86400
local LOGIN_DELAY = 15          -- seconds after login before the chat line
local LINK = "|Haddon:ForeverForge:altcheck|h"
local LINK_KEY = "^addon:ForeverForge:altcheck"
local STATUS_FOR = 12           -- seconds a read's outcome stays on the strip

local DEFAULTS = {
    ["alts.enabled"] = true, ["alts.check"] = true, ["alts.checkLogin"] = true,
    ["alts.staleDays"] = 7, ["alts.mail"] = true,
}

-- Each part: its name, where to go for it, and its checklist line.
-- Gear and bags are read by themselves (no place): only ever "never".
AC.SOURCES = {
    equip = { what = "gear" },
    bags = { what = "bags" },
    bank = { what = "bank", where = "visit a banker", task = "bank", important = "never" },
    guildBank = { what = "guild bank", where = "visit a guild vault", task = "guildBank" },
    mail = { what = "mailbox", where = "visit a mailbox", task = "mail", important = "never" },
    taxi = { what = "flight paths", where = "talk to a flight master", task = "taxi" },
}
AC.TASKS = {
    bank = "Open your bank", mail = "Open a mailbox",
    guildBank = "Open your guild bank", taxi = "Talk to a flight master",
}
AC.TASK_ORDER = { "bank", "mail", "guildBank", "taxi" }
-- "Also: open your bank and a mailbox once." (the login line)
local OPEN_WORDS = { bank = "your bank", mail = "a mailbox", guildBank = "your guild bank" }

-- What each read reason means, when Training is too old to say.
local READ_WORDS = {
    combat = "not in combat", busy = "still reading one", window = "close the profession window first",
    done = "all up to date", open = "the game didn't open it", notready = "the game didn't fill it in time",
    nothing = "nothing to read", other = "another window took over", closed = "it was closed",
}

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function now() return (F.Now and F.Now()) or (time and time()) or 0 end

local function opt(path)
    local fallback = DEFAULTS[path]
    local C = F.Config
    if not (C and C.GetStore) then return fallback end
    local ok, s = pcall(C.GetStore, C, "core")
    if not ok or not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

local function loaded(addon)
    local fn = F.API and F.API.IsAddOnLoaded
    return call(fn, addon) and true or false
end

--- Is the check on (with "Alt-aware features")?
function AC:On()
    if opt("alts.enabled") == false or opt("alts.check") == false then return false end
    return Alts ~= nil and type(Alts.Enabled) == "function" and Alts:Enabled() and true or false
end

-------------------------------------------------------------- Professions

--- ForeverForge Training when it can say which professions need reading
--- (2.0 and later) and its UPDATE is on; else nil.
local function training()
    local T = _G.ForeverForgeTraining
    if type(T) ~= "table" or type(T.ProfessionsToRead) ~= "function" then return nil end
    if type(T.Get) == "function" then
        local ok, on = pcall(T.Get, "profAlts.update", true)
        if ok and on == false then return nil end
    end
    return T
end
AC.Training = training

--- Plain words for a read's reason ("close the profession window first").
function AC.ReadWords(reason)
    local T = _G.ForeverForgeTraining
    local P = type(T) == "table" and T.Profession
    local w = type(P) == "table" and type(P.READ_WORDS) == "table" and P.READ_WORDS[reason]
    return w or READ_WORDS[reason] or tostring(reason)
end

------------------------------------------------------------------ Missing

-- Seconds after which a read is old (nil while "Mark alt info older than"
-- is Off).
local function staleSecs()
    local days = tonumber(opt("alts.staleDays"))
    if not days or days <= 0 then return nil end
    return days * DAY
end

local function isOld(at, limit)
    return limit ~= nil and type(at) == "number" and now() - at > limit
end

-- ForeverForge UI's flight paths on alts (its own setting, on by default).
local function flightOn()
    if not loaded("ForeverForge_UI") then return false end
    local C = F.Config
    local ok, s = pcall(C.GetStore, C, "ui")
    if not ok or not s then return false end
    return s:Get("alts.flightPaths", true) ~= false
end


--- What isn't read yet (or has gone stale) for one character of this
--- account: see the header. key: nil = the one you're playing.
function Alts:Missing(key, opts)
    opts = opts or {}
    local out = {}
    local AS = F.AltStore
    if not AS then return out end
    local me = F.PlayerKey()
    key = key or me
    if AS.Resolve then key = AS.Resolve(key) end
    local isMe = key == me
    local inv = AS.Inventory and AS.Inventory()
    local rec = inv and type(inv[key]) == "table" and inv[key] or nil
    local r = AS.Char and AS.Char(key) or nil
    if not isMe and not (rec or r) then return out end
    local at = r and type(r.at) == "table" and r.at or {}
    local limit = staleSecs()

    local function add(src, stamp, why)
        local s = AC.SOURCES[src] or {}
        local imp = s.important == true or (s.important == "never" and why == "never")
        out[#out + 1] = { src = src, what = s.what or src, where = s.where, task = s.task, at = stamp, why = why,
            important = imp or nil }
    end
    local function check(src, stamp)
        if not stamp then add(src, nil, "never")
        elseif isOld(stamp, limit) then add(src, stamp, "old") end
    end

    -- Professions: only Training knows which windows were read.
    if isMe and opts.profs ~= false then
        local T = training()
        local okT, list = false, nil
        if T then okT, list = pcall(T.ProfessionsToRead) end
        for _, e in ipairs((okT and type(list) == "table") and list or {}) do
            if type(e) == "table" and e.skillLine then
                -- Only "old" (Training's few days): shown, never said at login.
                local why = e.why or "never"
                out[#out + 1] = { src = "profs", what = e.name or ("profession " .. tostring(e.skillLine)),
                    skillLine = e.skillLine, icon = e.icon, at = e.at, why = why, important = why ~= "old" or nil }
            end
        end
    end

    -- Read by themselves at login: only when that never happened.
    if not at.equip then add("equip", nil, "never") end
    if not (rec and rec.bagsStamp) then add("bags", nil, "never") end

    -- The bank: only while it's open (yours open now counts as read).
    local INV = F.Inventory
    local bankOpen = isMe and INV and INV.IsBankOpen and INV:IsBankOpen()
    -- Only ever "never": the bank changes only while it's open.
    if not bankOpen and not (rec and rec.bankStamp) then add("bank", nil, "never") end

    if isMe then
        -- The account bank: shared, so whoever read it last counts. Only
        -- once it was read (a client or character that can't see one
        -- never saves it), and not after the bank opened this session.
        -- (The account bank isn't listed: it only changes while one of
        -- your characters has the bank open, and is read then.)
        local d = AS.DB and AS.DB()
        -- This guild's vault, once it was opened on this account: its
        -- newest tab read, or its last opening (tabs this rank can't see
        -- never refresh, and a vault with none still counts as read).
        local gk = INV and INV.GuildKey and INV.GuildKey()
        local banks = d and type(d.guildBanks) == "table" and d.guildBanks
        local g = gk and banks and type(banks[gk]) == "table" and banks[gk] or nil
        if g then
            local newest = tonumber(g.opened)
            for _, tab in pairs(type(g.tabs) == "table" and g.tabs or {}) do
                local t = type(tab) == "table" and tonumber(tab.at)
                if t and (not newest or t > newest) then newest = t end
            end
            check("guildBank", newest)
        end
    end

    -- The mailbox: never read, or (the one you're playing) the game says
    -- new mail is waiting - the only thing here that fills while you're
    -- away. No timer: an old read with nothing new is still right.
    if opt("alts.mail") ~= false then
        if not at.mail then add("mail", nil, "never")
        elseif isMe and call(_G.HasNewMail) then add("mail", at.mail, "new") end
    end

    -- Flight paths: read at a flight master, for ForeverForge UI's map.
    if r and flightOn() and type(r.taxi) ~= "table" then add("taxi", nil, "never") end
    return out
end

------------------------------------------------------------------- State

local seenTasks = {}       -- task -> true: listed this session (ticks once read)
local hidden = false       -- the strip's x: gone until the next login
local status, statusAt     -- the last read's outcome, for the strip
local reading              -- the profession being read (from a click here)

--- This character's missing parts, sorted for the strip and the login line.
function AC:State()
    local st = { profs = {}, places = {}, auto = {}, tasks = {}, any = false, important = false }
    if not self:On() then return st end
    local ok, list = pcall(Alts.Missing, Alts)
    if not ok or type(list) ~= "table" then return st end
    local pending = {}
    for _, e in ipairs(list) do
        if e.src == "profs" then
            st.profs[#st.profs + 1] = e
        elseif e.task then
            st.places[#st.places + 1] = e
            pending[e.task] = pending[e.task] or e
            seenTasks[e.task] = true
        else
            st.auto[#st.auto + 1] = e
        end
        if e.important then st.important = true end
    end
    for _, id in ipairs(self.TASK_ORDER) do
        if seenTasks[id] then
            local e = pending[id]
            st.tasks[#st.tasks + 1] = { id = id, text = self.TASKS[id], done = e == nil, at = e and e.at, why = e and e.why,
                entry = e }
        end
    end
    st.left = 0
    for _, t in ipairs(st.tasks) do if not t.done then st.left = st.left + 1 end end
    st.any = #st.profs > 0 or #st.places > 0 or #st.auto > 0
    return st
end

--- Start the session over, as at a new login: the checklist forgets what
--- was ticked, the strip comes back and the login line may be said again.
function AC:ResetSession()
    wipe(seenTasks)
    hidden, status, statusAt, reading = false, nil, nil, nil
    self.noticeDone, self.noticeAfterFight = nil, nil
end

--- "never read" / "read 9 days ago" / "new recipe learned".
function AC.AgeWords(e)
    if e.why == "learned" then return "a recipe was learned since" end
    if e.why == "rank" then return "your skill moved since" end
    if e.why == "new" then return "new mail waiting" end
    if not e.at then return "never read" end
    local a = Alts and Alts.Ago and Alts:Ago(e.at) or "a while ago"
    return "read " .. a
end

--- "Tailoring, Enchanting · bank (visit a banker) · mailbox (visit a
--- mailbox) · gear". Parts sharing a place say it once.
function AC.Text(st)
    local parts = {}
    if #st.profs > 0 then
        local names = {}
        for _, e in ipairs(st.profs) do names[#names + 1] = e.what end
        parts[#parts + 1] = table.concat(names, ", ")
    end
    local byWhere, order = {}, {}
    for _, e in ipairs(st.places) do
        local w = e.where or ""
        if not byWhere[w] then
            byWhere[w] = {}
            order[#order + 1] = w
        end
        table.insert(byWhere[w], e.what)
    end
    for _, w in ipairs(order) do
        local what = table.concat(byWhere[w], " and ")
        parts[#parts + 1] = w ~= "" and (what .. " (" .. w .. ")") or what
    end
    for _, e in ipairs(st.auto) do parts[#parts + 1] = e.what end
    return table.concat(parts, DOT)
end

-- "A", "A and B", "A, B and C".
local function andList(list)
    if #list <= 1 then return list[1] or "" end
    return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

--- The login line, or nil when nothing important is missing (a read
--- that is only old is left to the strip).
function AC.LoginText(st)
    st = st or AC:State()
    if not st.important then return nil end
    local M = F.Media
    local accent = (M and M.ccRole and M.ccRole("accent")) or "|cff4FD6D2"
    local opens = {}
    for _, t in ipairs(st.tasks) do
        if not t.done and t.entry and t.entry.important and OPEN_WORDS[t.id] then opens[#opens + 1] = OPEN_WORDS[t.id] end
    end
    -- Never read ("aren't read yet") and read but with something new
    -- ("needs updating"): said apart, so neither is wrong.
    local never, update = {}, {}
    for _, e in ipairs(st.profs) do
        if e.important then
            local list = e.why == "never" and never or update
            list[#list + 1] = e.what
        end
    end
    local text
    if #never + #update > 0 then
        local parts = {}
        if #never > 0 then
            parts[#parts + 1] = andList(never) .. (#never == 1 and " isn't" or " aren't") .. " read on this character yet"
        end
        if #update > 0 then
            parts[#parts + 1] = andList(update) .. (#update == 1 and " needs" or " need") .. " updating"
                .. (#never == 0 and " on this character" or "")
        end
        text = table.concat(parts, " and ") .. " - " .. accent .. LINK .. "[click to update]|h|r."
        if #opens > 0 then text = text .. " Also: open " .. andList(opens) .. " once." end
    elseif #opens > 0 then
        text = "Open " .. andList(opens) .. " once on this character, so your alts can see what's there - "
            .. accent .. LINK .. "[show me]|h|r."
    end
    return text
end

-------------------------------------------------------------- Reading

--- Read the next profession (from a click or key press only). ok, entry
--- | false, reason ("none": no Training that can).
function AC:UpdateNext()
    local T = training()
    if not (T and type(T.ReadNextProfession) == "function") then return false, "none" end
    local ok, started, what = pcall(T.ReadNextProfession)
    if not ok then return false, "other" end
    if started then
        reading = type(what) == "table" and what or nil
        status, statusAt = "Reading " .. ((reading and reading.name) or "a profession") .. "...", GetTime()
    else
        reading = nil
        if what == "done" then status = nil
        else status, statusAt = AC.ReadWords(what):gsub("^%l", string.upper) .. ".", GetTime() end
    end
    AC.RefreshAll()
    return started and true or false, what
end

--- Is a read from here going on?
function AC:Reading()
    local T = _G.ForeverForgeTraining
    local P = type(T) == "table" and T.Profession
    if type(P) == "table" and type(P.Reading) == "function" then return call(P.Reading) ~= nil end
    return reading ~= nil
end

------------------------------------------------------------------- Strip

local strips = setmetatable({}, { __mode = "k" })
local ROW_H, LINE_H = 26, 16
local BTN_W = 214
local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local WAITING = "Interface\\RaidFrame\\ReadyCheck-Waiting"

--- The strip's height for the state now (0 when it shows nothing).
function AC:StripHeight(st)
    if hidden or not self:On() then return 0 end
    st = st or self:State()
    if not st.any and #st.tasks == 0 then return 0 end
    local lines = #st.profs == 0 and #st.tasks or 0
    return ROW_H + (lines > 0 and (lines * LINE_H + 6) or 0)
end

local function buttonText(st)
    if AC:Reading() then return "READING..." end
    return "UPDATE PROFESSIONS (" .. #st.profs .. " LEFT)"
end

local function profTip()
    local st = AC:State()
    if #st.profs == 0 then return "Your professions are read." end
    local lines = { "One profession per click: the game only opens a profession window from a click. Each one opens out of sight, is read and closes." }
    for _, e in ipairs(st.profs) do lines[#lines + 1] = e.what .. " - " .. AC.AgeWords(e) end
    return table.concat(lines, "\n")
end

local function stripTip()
    local st = AC:State()
    local lines = { "What your other characters can't see about this one yet. Each part is read when its window opens here." }
    for _, list in ipairs({ st.profs, st.places, st.auto }) do
        for _, e in ipairs(list) do
            local w = e.where and (" - " .. e.where) or ""
            lines[#lines + 1] = e.what .. ": " .. AC.AgeWords(e) .. w
        end
    end
    return table.concat(lines, "\n")
end

local function checkLine(holder, i)
    local M = F.Media
    local l = holder.lines[i]
    if l then return l end
    l = F.NewFrame("Frame", nil, holder)
    l:SetHeight(LINE_H)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(12, 12)
    l.icon:SetPoint("LEFT", l, "LEFT", 0, 0)
    l.text = M:Label(l, "", "body", 11, M.color.text)
    l.text:SetPoint("LEFT", l.icon, "RIGHT", 6, 0)
    l.text:SetPoint("RIGHT", l, "RIGHT", 0, 0)
    l.text:SetJustifyH("LEFT")
    if l.text.SetWordWrap then l.text:SetWordWrap(false) end
    holder.lines[i] = l
    return l
end

--- The THIS CHARACTER strip (see the header).
function AC:Strip(parent, opts)
    local M, W = F.Media, F.Widgets
    if not (parent and M and M.Label and W and W.Button and F.NewFrame) then return nil end
    opts = opts or {}
    local color = M.color or {}
    local h = F.NewFrame("Frame", nil, parent)
    h:SetHeight(ROW_H)
    if M.CreatePanel then M:CreatePanel(h, "inset") end
    h.edge = h:CreateTexture(nil, "ARTWORK")
    h.edge:SetTexture((M.texture and M.texture.blank) or "Interface\\Buttons\\WHITE8X8")
    h.edge:SetWidth(3)
    h.edge:SetPoint("TOPLEFT", h, "TOPLEFT", 1, -1)
    h.edge:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 1, 1)
    local a = color.accent
    if type(a) == "table" then h.edge:SetVertexColor(a[1], a[2], a[3]) end

    -- The x: hidden until the next login (the login line too).
    local x = F.NewFrame("Button", nil, h)
    x:SetSize(18, 18)
    x:SetPoint("TOPRIGHT", h, "TOPRIGHT", -3, -4)
    x.label = M:Label(x, "\195\151", "display", 13, color.textMuted)
    x.label:SetPoint("CENTER", 0, 0)
    x:SetScript("OnClick", function() AC:Hide() end)
    if W.AttachTooltip then W.AttachTooltip(x, "Hide", "Hide this until your next login. Core \194\187 Your characters turns it off.") end
    h.close = x

    local b = W:Button(h, "", "primary", BTN_W, 20)
    b:SetPoint("TOPRIGHT", x, "TOPLEFT", -4, 1)
    b:SetScript("OnClick", function() AC:UpdateNext() end)
    if W.AttachTooltip then W.AttachTooltip(b, "Update professions", profTip) end
    h.btn = b

    h.text = M:Label(h, "", "body", 11, color.text)
    h.text:SetPoint("TOPLEFT", h, "TOPLEFT", 10, -7)
    h.text:SetJustifyH("LEFT")
    if h.text.SetWordWrap then h.text:SetWordWrap(false) end
    h:EnableMouse(true)
    if W.AttachTooltip then W.AttachTooltip(h, "This character", stripTip) end
    h.lines = {}
    h.onHeight = opts.onHeight

    function h:Refresh()
        local st = AC:State()
        local height = AC:StripHeight(st)
        if height == 0 then
            self:Hide()
        else
            local accent = (M.ccRole and M.ccRole("accent")) or "|cff4FD6D2"
            local muted = (M.ccRole and M.ccRole("textMuted")) or "|cff999999"
            local text
            if st.any then text = "Info not read yet: " .. AC.Text(st)
            else text = "Everything on this character is read." end
            if status and statusAt and GetTime() - statusAt < STATUS_FOR then text = muted .. status .. "|r  " .. text end
            self.text:SetText(accent .. "THIS CHARACTER|r  " .. text)
            local showBtn = #st.profs > 0
            self.btn:SetShown(showBtn)
            if showBtn then
                self.btn:SetText(buttonText(st))
                if self.btn.SetEnabledState then self.btn:SetEnabledState(not AC:Reading()) end
            end
            self.text:SetPoint("RIGHT", self, "RIGHT", showBtn and -(BTN_W + 30) or -26, 0)
            -- The checklist, once the professions are done.
            local n = 0
            if #st.profs == 0 then
                for i, t in ipairs(st.tasks) do
                    n = i
                    local l = checkLine(self, i)
                    l:ClearAllPoints()
                    l:SetPoint("TOPLEFT", self, "TOPLEFT", 14, -(ROW_H + (i - 1) * LINE_H))
                    l:SetPoint("RIGHT", self, "RIGHT", -10, 0)
                    l.icon:SetTexture(t.done and READY or WAITING)
                    l.done = t.done
                    if t.done then
                        l.text:SetText(muted .. t.text .. " - done|r")
                    else
                        l.text:SetText(t.text .. "  " .. muted .. "(" .. AC.AgeWords(t) .. ")|r")
                    end
                    l:Show()
                end
            end
            for i = n + 1, #self.lines do self.lines[i]:Hide() end
            self:SetHeight(height)
            self:Show()
        end
        if self.shownHeight ~= height then
            local was = self.shownHeight
            self.shownHeight = height
            if was ~= nil and self.onHeight then pcall(self.onHeight, height) end
        end
        return height
    end
    strips[h] = true
    h:Refresh()
    return h
end

local lastSig

--- Draw every strip on screen again; FG_ALT_CHECK_CHANGED when what's
--- missing moved.
function AC.RefreshAll()
    -- Only strips on screen: one on a page drawn again since (no parent,
    -- or hidden) catches up when it's built again.
    for s in pairs(strips) do
        local p = s.GetParent and s:GetParent()
        if p and p.IsVisible and p:IsVisible() then pcall(s.Refresh, s) end
    end
    local st = AC:State()
    local sig = AC:StripHeight(st) .. "|" .. #st.profs .. "|" .. (st.left or 0) .. "|" .. AC.Text(st)
    if sig ~= lastSig then
        lastSig = sig
        local R = F.Registry
        if R and R.Broadcast then R:Broadcast("FG_ALT_CHECK_CHANGED") end
    end
end

local refreshQueued = false
local function refreshSoon(wait)
    if refreshQueued then return end
    refreshQueued = true
    local function go()
        refreshQueued = false
        AC.RefreshAll()
    end
    if C_Timer and C_Timer.After then C_Timer.After(wait or 0.5, go) else go() end
end
AC.RefreshSoon = refreshSoon

--- Hide the strip (and the login line) until the next login.
function AC:Hide()
    hidden = true
    self.noticeDone = true
    AC.RefreshAll()
end

--- Open where the strip is: the Characters window's ROSTER, else Core »
--- Your characters.
function AC:Open()
    hidden = false
    self.noticeDone = true
    local AF = F.AltsFind
    if AF and AF.On and AF.Open and AF:On("roster") then
        local ok = pcall(AF.Open, AF, "roster")
        if ok then return true end
    end
    local P = F.AltsPage
    if P and P.Open then pcall(P.Open, P) return true end
    return false
end

------------------------------------------------------------- Login line

--- The login line, said once a session (nothing after a /reload, in a
--- fight it waits). Returns the text said, or nil.
function AC:LoginNotice()
    if self.noticeDone or hidden then return nil end
    if InCombatLockdown and InCombatLockdown() then
        self.noticeAfterFight = true
        return nil
    end
    self.noticeDone = true
    if not self:On() or opt("alts.checkLogin") == false then return nil end
    local ok, text = pcall(AC.LoginText)
    if not ok or not text then return nil end
    if F.Print then F.Print(text) end
    return text
end

--- The link in that line was clicked: open the strip, and read the first
--- profession (a link click is a click, so the game lets it open).
function AC.OnLink()
    AC:Open()
    if #AC:State().profs > 0 then AC:UpdateNext() end
end

local linkHooked = false
local function hookLink()
    if linkHooked then return end
    local ER = _G.EventRegistry
    if not (ER and ER.RegisterCallback) then return end
    linkHooked = pcall(ER.RegisterCallback, ER, "SetItemRef", function(_, link)
        if type(link) == "string" and link:find(LINK_KEY) then AC.OnLink() end
    end, AC) or false
end

------------------------------------------------------------------ Events

local ev = CreateFrame("Frame")
AC.frame = ev
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "AUCTION_HOUSE_SHOW",
    "AUCTION_HOUSE_CLOSED", "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED")
ev:SetScript("OnEvent", function(_, event, _, reloading)
    if event == "PLAYER_LOGIN" then
        hookLink()
        local T = _G.ForeverForgeTraining
        if type(T) == "table" and type(T.On) == "function" then
            pcall(T.On, T, "RECIPES_SAVED", function() refreshSoon() end)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if AC.enteredWorld then return end
        AC.enteredWorld = true
        if reloading == true then
            AC.noticeDone = true
            return
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(LOGIN_DELAY, function() AC:LoginNotice() end)
        else
            AC:LoginNotice()
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if AC.noticeAfterFight then
            AC.noticeAfterFight = nil
            if C_Timer and C_Timer.After then C_Timer.After(2, function() AC:LoginNotice() end) else AC:LoginNotice() end
        end
    else
        -- A window that reads something opened or closed: its tick follows
        -- once the read is saved.
        refreshSoon(1)
    end
end)

if F.Registry and F.Registry.On then
    F.Registry:On("FG_PROFESSION_READ", function(line, ok, reason)
        local name = (reading and reading.skillLine == line and reading.name) or nil
        if not name then
            local okP, list = pcall(Alts.Profs, Alts)
            for _, p in ipairs(okP and list or {}) do if p.skillLine == line then name = p.n end end
        end
        name = name or "Profession"
        reading = nil
        if ok then
            status = name .. " read."
        else
            status = "Couldn't read " .. name .. ": " .. AC.ReadWords(reason) .. "."
        end
        statusAt = GetTime()
        AC.RefreshAll()
    end)
    -- A recipe learned with the window closed: only this one says so.
    F.Registry:On("FG_PROFESSIONS_TO_READ", function() refreshSoon() end)
    F.Registry:On("FG_ALTS_CHANGED", function(key)
        if key == nil or key == F.PlayerKey() then refreshSoon() end
    end)
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^alts%."))) then refreshSoon(0) end
    end)
end
