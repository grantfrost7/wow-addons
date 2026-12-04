--[[---------------------------------------------------------------------------
    ForeverForge - Core/Errors.lua

    The suite's one error log (core 2.8.0, Walord 11-15): errors never go to
    chat any more. Everything lands here, Settings » Errors & reports shows
    it (UI/ErrorsPage.lua), and SHARE MY REPORT turns it into one block of
    text for a new post in Discord's #bug-reports.

    API (fixed - every module is built against it):
      F.Errors.Report(addon, kind, message, opts)
          kind "error" | "blocked" | "info"; opts (all optional):
          key, stack, friendly, severity ("harmless" | "maybe" | "fix"),
          context (a table of short strings / numbers, no character names)
      F.Errors.Note(addon, message, opts)       = Report(addon, "info", ...)
      F.Errors.RegisterCheck(addon, label, fn)  fn() -> { "line", ... }
      F.Errors.Wrap(addon, fn, ...)             pcall that reports; ok, ...
    Modules guard for an older core: if F.Errors then ... end.

    Caught here as well:
      - Lua errors, through a chained error handler (installed at login):
        anything whose message or stack names one of our folders is logged,
        and EVERY error is passed on to the handler that was there before
        (BugGrabber / BugSack / Blizzard's window keep working). Checked
        again on each loading screen and every 30 s, never wrapping the same
        handler twice; a handler that refuses to be replaced is left alone
        (BugGrabber's own callback is used then).
      - ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN for our addons.

    Kept in ForeverForgeDB.errorLog (account-wide): 100 errors / blocked
    actions and 200 info notes at most, the oldest dropped.

    Nothing here touches a secure frame or calls a protected function.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local E = {}
F.Errors = E

E.LOG_MAX = 100          -- errors + blocked actions
E.INFO_MAX = 200         -- info notes
E.CONTEXT_MAX = 5        -- occurrences' context kept per entry
E.NOTES_PER_ADDON = 10   -- recent Note lines kept per addon (this session)
E.SUMMARY_MAX = 1900     -- the report's first part (Discord's 2000 limit)
E.CHECK_LINES = 20       -- lines kept from one check
E.DISCORD_URL = "https://discord.gg/W25QqpFcXM"
E.REPORT_VERSION = 1

E.SEVERITIES = { "fix", "maybe", "harmless" }
E.SEVERITY_NAMES = { fix = "Needs a fix", maybe = "Might affect something", harmless = "Harmless" }
local VALID_SEVERITY = { fix = true, maybe = true, harmless = true }
local DEFAULT_SEVERITY = { error = "fix", blocked = "maybe" }
local KINDS = { error = true, blocked = true, info = true }

---------------------------------------------------------------- Helpers

--- Any value as a string, never throwing (a "secret" value, a table with a
--- broken __tostring), cut to `cap` characters.
local function str(v, cap)
    local s
    if type(v) == "string" then
        s = v
    else
        local ok, r = pcall(tostring, v)
        s = (ok and type(r) == "string") and r or "?"
    end
    if cap and #s > cap then s = s:sub(1, cap - 3) .. "..." end
    return s
end
E.Str = str

local function now() return (time and time()) or 0 end

local function inCombat()
    local ok, c = pcall(function() return InCombatLockdown and InCombatLockdown() end)
    return ok and c and true or false
end

--- The game's paths made short: "Interface/AddOns/ForeverForge_Bags/UI/x.lua"
--- -> "ForeverForge_Bags/UI/x.lua"; [string "@..."] unwrapped.
local function cleanPath(s)
    s = s:gsub('%[string "@?([^"]*)"%]', "%1")
    s = s:gsub("[Ii][Nn][Tt][Ee][Rr][Ff][Aa][Cc][Ee][/\\][Aa][Dd][Dd][Oo][Nn][Ss][/\\]", "")
    return s
end
E.CleanPath = cleanPath

--- "ForeverForge_Bags" -> "Bags", "ForeverForge" -> "core".
local function shortName(addon)
    addon = str(addon)
    if addon == "ForeverForge" then return "core" end
    local s = addon:gsub("^ForeverForge_", "")
    return s
end
E.ShortName = shortName

--- The dedupe signature of a message: numbers and addresses taken out, so
--- "table: 0000020A1B2C" and line numbers don't split one error into many.
local function normalize(msg)
    local s = str(msg, 400)
    s = s:gsub("0x%x+", "")
    s = s:gsub("%x+", function(h) if #h >= 6 and h:find("%d") then return "" end end)
    s = s:gsub("%d+", "")
    return s
end
E.Normalize = normalize

local versionCache = {}
local function addonVersion(addon)
    local v = versionCache[addon]
    if v then return v end
    local CA = _G.C_AddOns
    local get = (CA and CA.GetAddOnMetadata) or _G.GetAddOnMetadata
    local ok, r = false, nil
    if get then ok, r = pcall(get, addon, "Version") end
    v = (ok and type(r) == "string" and r ~= "") and r or "?"
    if addon == ADDON and F.VERSION then v = F.VERSION end
    versionCache[addon] = v
    return v
end
E.AddonVersion = addonVersion

--- Every loaded ForeverForge addon's folder name, core first.
function E.LoadedAddons()
    local seen, out = {}, {}
    local function add(name)
        if type(name) == "string" and name:find("^ForeverForge") and not seen[name] then
            seen[name] = true
            out[#out + 1] = name
        end
    end
    add(ADDON)
    local CA = _G.C_AddOns
    local num = (CA and CA.GetNumAddOns) or _G.GetNumAddOns
    local info = (CA and CA.GetAddOnInfo) or _G.GetAddOnInfo
    local loaded = (CA and CA.IsAddOnLoaded) or _G.IsAddOnLoaded
    local okN, n = pcall(function() return num and num() or 0 end)
    for i = 1, (okN and tonumber(n)) or 0 do
        local okI, name = pcall(info, i)
        if okI and type(name) == "string" and name:find("^ForeverForge") then
            local okL, on = pcall(loaded, name)
            if okL and on then add(name) end
        end
    end
    -- Registered modules too (a client whose addon list reads empty).
    if F.Registry and F.Registry.Iterate then
        pcall(function()
            for _, mod in F.Registry:Iterate() do
                if mod and mod.addonName then add(mod.addonName) end
            end
        end)
    end
    table.sort(out, function(a, b)
        if a == ADDON then return true end
        if b == ADDON then return false end
        return a < b
    end)
    return out
end

local function knownAddons()
    local ok, list = pcall(E.LoadedAddons)
    return ok and list or { ADDON }
end

--- Which of our addons a message or stack line names, or nil. Handles the
--- game's full paths, [string "@..."] chunks, bare "ForeverForge_X/..."
--- and paths the game cut short ("...rForge_Bags/UI/Container.lua:12:").
--- Lines from this file never count (it's on the stack of every error it
--- handles).
local function addonOf(text)
    if type(text) ~= "string" or text == "" then return nil end
    for line in text:gmatch("[^\n]+") do
        if not line:find("ForeverForge[/\\]Core[/\\]Errors%.lua") then
            local a = line:match("%f[%w_](ForeverForge[%w_]*)[/\\]")
            if a then return a end
            local frag = line:match("%.%.%.([%w_]+)[/\\]")
            if frag and #frag >= 4 and (frag:find("Forge") or frag:find("^_")) then
                for _, name in ipairs(knownAddons()) do
                    if name:sub(-#frag) == frag then return name end
                end
            end
        end
    end
    return nil
end
E.AddonOf = addonOf

--- A stack cut down to our own lines (at most 8, short paths); the first
--- few lines when none are ours.
local function trimStack(stack)
    if type(stack) ~= "string" or stack == "" then return nil end
    local mine, all = {}, {}
    for line in stack:gmatch("[^\n]+") do
        if not line:find("ForeverForge[/\\]Core[/\\]Errors%.lua") then
            local l = str(cleanPath(line), 160)
            all[#all + 1] = l
            if line:find("ForeverForge") or line:find("%.%.%.[%w_]*Forge") then mine[#mine + 1] = l end
        end
    end
    local pick = #mine > 0 and mine or all
    local out = {}
    for i = 1, math.min(#pick, #mine > 0 and 8 or 4) do out[#out + 1] = pick[i] end
    if #out == 0 then return nil end
    return str(table.concat(out, "\n"), 1200)
end
E.TrimStack = trimStack

------------------------------------------------------------------ Storage

local function newLog() return { v = 1, list = {}, info = {}, nextId = 1 } end

-- Before the saved file is there (a report while core's files load): kept
-- here and carried into ForeverForgeDB.errorLog once it is.
local temp = newLog()
local index, indexFor = {}, nil
local sessionSeen = {}      -- key -> true: happened (or was viewed) this session
local recent = {}           -- addon -> { "12:01 note", ... } (this session)

local function addEntry(L, e)
    local list = (e.kind == "info") and L.info or L.list
    list[#list + 1] = e
    index[e.key] = e
    local cap = (e.kind == "info") and E.INFO_MAX or E.LOG_MAX
    while #list > cap do
        -- The oldest goes: least recently seen, then the lowest id.
        local at, oldest = 1, nil
        for i, x in ipairs(list) do
            if x ~= e then
                local xl, ol = tonumber(x.last) or 0, oldest and (tonumber(oldest.last) or 0)
                if not oldest or xl < ol or (xl == ol and (tonumber(x.id) or 0) < (tonumber(oldest.id) or 0)) then
                    at, oldest = i, x
                end
            end
        end
        table.remove(list, at)
        if oldest and index[oldest.key] == oldest then index[oldest.key] = nil end
    end
end

local function merge(from, L)
    for _, name in ipairs({ "list", "info" }) do
        for _, e in ipairs(type(from[name]) == "table" and from[name] or {}) do
            if type(e) == "table" and e.key then
                local have = index[e.key]
                if have then
                    have.count = (tonumber(have.count) or 0) + (tonumber(e.count) or 0)
                    have.last = math.max(tonumber(have.last) or 0, tonumber(e.last) or 0)
                    if not e.viewed then have.viewed = false end
                else
                    e.id = L.nextId
                    L.nextId = L.nextId + 1
                    addEntry(L, e)
                end
            end
        end
    end
end

--- The log table (ForeverForgeDB.errorLog), made when missing. A saved
--- file that turns up late (Config:LateCheck) gets this session's entries.
function E.Log()
    local d = ForeverForgeDB
    local L
    if type(d) ~= "table" then
        L = temp
    else
        L = d.errorLog
        if type(L) ~= "table" then
            L = newLog()
            d.errorLog = L
        end
    end
    if type(L.list) ~= "table" then L.list = {} end
    if type(L.info) ~= "table" then L.info = {} end
    L.nextId = tonumber(L.nextId) or 1
    if indexFor ~= L then
        local old = indexFor
        indexFor = L
        index = {}
        for _, name in ipairs({ "list", "info" }) do
            local keep = {}
            for _, e in ipairs(L[name]) do
                if type(e) == "table" and type(e.key) == "string" and not index[e.key] then
                    index[e.key] = e
                    keep[#keep + 1] = e
                    if (tonumber(e.id) or 0) >= L.nextId then L.nextId = (tonumber(e.id) or 0) + 1 end
                end
            end
            L[name] = keep
        end
        if old and old ~= L then
            merge(old, L)
            if old == temp then temp = newLog() end
        end
    end
    return L
end

------------------------------------------------------------- Change watch

local listeners = {}
E.serial = 0

--- fn() runs (pcall'd) after the log changed: a report, viewed, cleared.
function E.OnChange(fn)
    if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

local function changed()
    E.serial = E.serial + 1
    for _, fn in ipairs(listeners) do pcall(fn) end
end
E.Changed = changed

------------------------------------------------------------------- Checks

local checks = {}
local inChecks = false

--- A module's read-only self-check: fn() returns an array of short lines.
--- The same addon + label again replaces the old one.
function E.RegisterCheck(addon, label, fn)
    if type(fn) ~= "function" then return end
    addon, label = str(addon or "ForeverForge", 60), str(label or "Check", 60)
    for _, c in ipairs(checks) do
        if c.addon == addon and c.label == label then c.fn = fn return end
    end
    checks[#checks + 1] = { addon = addon, label = label, fn = fn }
end

--- Run the checks (one addon's, or every one), each pcall'd and capped.
--- Returns { { addon, label, lines = { ... } }, ... }.
function E.RunChecks(addon)
    local out = {}
    if inChecks then return out end
    inChecks = true
    for _, c in ipairs(checks) do
        if addon == nil or c.addon == addon then
            local res = { addon = c.addon, label = c.label, lines = {} }
            local ok, lines = pcall(c.fn)
            if not ok then
                res.lines[1] = "(the check itself failed: " .. str(lines, 200) .. ")"
            elseif type(lines) == "table" then
                for i = 1, math.min(#lines, E.CHECK_LINES) do res.lines[#res.lines + 1] = str(lines[i], 200) end
                if #lines > E.CHECK_LINES then res.lines[#res.lines + 1] = "(+" .. (#lines - E.CHECK_LINES) .. " more lines)" end
            elseif lines ~= nil then
                res.lines[1] = str(lines, 200)
            end
            out[#out + 1] = res
        end
    end
    inChecks = false
    return out
end

--- The checks as flat lines: "Label: line".
local function checkLines(addon, cap)
    local out = {}
    for _, r in ipairs(E.RunChecks(addon)) do
        for _, l in ipairs(r.lines) do
            out[#out + 1] = r.label .. ": " .. l
            if cap and #out >= cap then return out end
        end
    end
    return out
end

------------------------------------------------------------------- Report

local lastText, lastEntry   -- the error handler's shortcut for a repeat

local function report(addon, kind, message, opts)
    addon = (type(addon) == "string" and addon ~= "") and addon or ADDON
    if not KINDS[kind] then kind = "error" end
    opts = type(opts) == "table" and opts or {}
    local msg = str(message, 600)
    local key
    if opts.key ~= nil then
        key = addon .. "|" .. kind .. "|k:" .. str(opts.key, 200)
    else
        key = addon .. "|" .. kind .. "|" .. normalize(cleanPath(msg))
    end

    local L = E.Log()
    local t = now()
    local e = index[key]
    local isNew = e == nil
    if isNew then
        e = { key = key, id = L.nextId, addon = addon, kind = kind, count = 0, first = t,
            vFirst = addonVersion(addon) }
        L.nextId = L.nextId + 1
        addEntry(L, e)
    end
    e.count = (tonumber(e.count) or 0) + 1
    e.last = t
    e.vLast = addonVersion(addon)
    e.message = msg
    if opts.friendly ~= nil then e.friendly = str(opts.friendly, 300) end
    if VALID_SEVERITY[opts.severity] then
        e.severity = opts.severity
    elseif not e.severity then
        e.severity = DEFAULT_SEVERITY[kind]
    end
    local st = trimStack(opts.stack)
    if st then e.stack = st end
    local combat = inCombat()
    if combat then e.combat = (tonumber(e.combat) or 0) + 1 end

    -- This occurrence's context (the last 5 kept).
    local c = { t = t, combat = combat or nil }
    if type(opts.context) == "table" then
        local n = 0
        for k, v in pairs(opts.context) do
            local tv = type(v)
            if (tv == "string" or tv == "number" or tv == "boolean") and n < 10 then
                n = n + 1
                c[str(k, 30)] = (tv == "string") and str(v, 80) or v
            end
        end
    end
    if type(e.ctx) ~= "table" then e.ctx = {} end
    e.ctx[#e.ctx + 1] = c
    while #e.ctx > E.CONTEXT_MAX do table.remove(e.ctx, 1) end

    -- Unviewed again the first time it happens in a session (still
    -- happening after you looked); not on every repeat after you looked.
    if isNew or not sessionSeen[key] then e.viewed = false end
    sessionSeen[key] = true

    if kind == "info" then
        local r = recent[addon] or {}
        recent[addon] = r
        r[#r + 1] = (date and date("%H:%M", t) or "") .. " " .. str(msg, 160)
        while #r > E.NOTES_PER_ADDON do table.remove(r, 1) end
    else
        -- What the module's own checks say now (once, then every 5 min).
        if isNew or not e.checkedAt or t - (tonumber(e.checkedAt) or 0) > 300 then
            e.checks = checkLines(addon, 30)
            e.checkedAt = t
        end
        local r = recent[addon]
        if r and #r > 0 then
            local copy = {}
            for i, l in ipairs(r) do copy[i] = l end
            e.notes = copy
        end
    end
    changed()
    return e
end

--- Log one error, blocked action or info note. Never throws; returns the
--- entry (or nil).
function E.Report(addon, kind, message, opts)
    local ok, e = pcall(report, addon, kind, message, opts)
    if ok then return e end
    return nil
end

--- An info note ("why it didn't happen"): never raises the red count.
function E.Note(addon, message, opts)
    return E.Report(addon, "info", message, opts)
end

--- pcall(fn, ...) that logs a failure (with the stack where it happened).
--- Returns ok, ... like pcall.
function E.Wrap(addon, fn, ...)
    local n = select("#", ...)
    local args = { ... }
    local stack
    local function handler(err)
        if type(debugstack) == "function" then
            local ok, s = pcall(debugstack, 2)
            if ok then stack = s end
        end
        return err
    end
    local function after(ok, ...)
        if not ok then
            E.Report(addon, "error", (...), { stack = stack })
        end
        return ok, ...
    end
    return after(xpcall(function() return fn(unpack(args, 1, n)) end, handler))
end

--- Core's own caught errors (they used to go to chat): `what` names the
--- feature. The addon is read from the error's path (a module's listener
--- failing in a core broadcast is that module's).
function E.Caught(what, err, addon)
    local msg = str(err, 600)
    return E.Report(addon or addonOf(msg) or ADDON, "error", (what and (str(what, 60) .. ": ") or "") .. msg)
end

---------------------------------------------------------------- Reading

--- Entries for a filter ("errors" = errors + blocked, "info", "all"),
--- newest first.
function E.Entries(filter)
    local L = E.Log()
    local out = {}
    if filter ~= "info" then for _, e in ipairs(L.list) do out[#out + 1] = e end end
    if filter == "info" or filter == "all" then for _, e in ipairs(L.info) do out[#out + 1] = e end end
    table.sort(out, function(a, b)
        local la, lb = tonumber(a.last) or 0, tonumber(b.last) or 0
        if la ~= lb then return la > lb end
        return (tonumber(a.id) or 0) > (tonumber(b.id) or 0)
    end)
    return out
end

function E.Get(key) E.Log() return index[key] end

--- Does an entry raise the red count? Errors and blocked actions you
--- haven't opened - not info notes, not harmless ones.
local function counts(e)
    return e.kind ~= "info" and e.severity ~= "harmless" and not e.viewed
end
E.CountsAsNew = counts

function E.UnviewedCount()
    local ok, n = pcall(function()
        local c = 0
        for _, e in ipairs(E.Log().list) do if counts(e) then c = c + 1 end end
        return c
    end)
    return ok and n or 0
end

function E.MarkViewed(e)
    if type(e) == "string" then e = E.Get(e) end
    if type(e) ~= "table" or e.viewed then return end
    e.viewed = true
    sessionSeen[e.key] = true
    changed()
end

function E.MarkAllViewed()
    local L = E.Log()
    for _, name in ipairs({ "list", "info" }) do
        for _, e in ipairs(L[name]) do e.viewed = true sessionSeen[e.key] = true end
    end
    changed()
end

function E.Clear()
    local L = E.Log()
    L.list, L.info = {}, {}
    index = {}
    lastText, lastEntry = nil, nil
    changed()
end

--- The minimap tooltip's line ("2 new errors - see settings » Errors &
--- reports"), or nil (none, or general.errorTooltip off).
function E.TooltipLine()
    local n = E.UnviewedCount()
    if n <= 0 then return nil end
    local on = true
    pcall(function() on = F.Config:GetStore("core"):Get("general.errorTooltip", true) ~= false end)
    if not on then return nil end
    return n .. (n == 1 and " new error" or " new errors") .. " - see settings \194\187 Errors & reports"
end

-------------------------------------------------------------- Report text

local ID_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

function E.NewReportId()
    local out = {}
    for i = 1, 4 do
        local k = math.random(1, #ID_CHARS)
        out[i] = ID_CHARS:sub(k, k)
    end
    return table.concat(out)
end

local function when(t)
    t = tonumber(t)
    if not t or not date then return "?" end
    return date("%m-%d %H:%M", t)
end

local function span(e)
    local a, b = when(e.first), when(e.last)
    if a == b then return a end
    if a:sub(1, 5) == b:sub(1, 5) then return a .. "-" .. b:sub(7) end
    return a .. "-" .. b
end

--- "core=2.8.0 Bags=2.2.1 ..." for every loaded ForeverForge addon.
function E.VersionLine()
    local parts = {}
    for _, name in ipairs(knownAddons()) do
        parts[#parts + 1] = shortName(name) .. "=" .. addonVersion(name)
    end
    return table.concat(parts, " ")
end

function E.GameLine()
    local parts = {}
    local ok, v, build, _, toc = pcall(function() if GetBuildInfo then return GetBuildInfo() end end)
    if ok and v then
        parts[#parts + 1] = "game " .. str(v) .. (build and ("." .. str(build)) or "") .. (toc and (" (" .. str(toc) .. ")") or "")
    end
    local okC, cls = pcall(function() return UnitClass and UnitClass("player") end)
    local okL, lvl = pcall(function() return UnitLevel and UnitLevel("player") end)
    parts[#parts + 1] = ((okC and cls) and str(cls, 20) or "?") .. " " .. ((okL and lvl) and str(lvl, 4) or "?")
    local M = F.Media
    parts[#parts + 1] = "skin " .. str(M and M.look or "?", 20)
    return table.concat(parts, " | ")
end

--- The words that must never leave in a report: this character's name and
--- surname, the realm, the guild, and your alts' names.
local function privateWords()
    local words, seen = {}, {}
    local function add(s)
        if type(s) ~= "string" then return end
        for w in s:gmatch("[^%s%-]+") do
            if #w >= 3 and not seen[w] then seen[w] = true words[#words + 1] = w end
        end
    end
    pcall(function()
        local a, b = UnitName("player")
        add(a) add(b)
    end)
    pcall(function() add(F.CharacterName and F.CharacterName()) end)
    pcall(function() if GetRealmName then add(GetRealmName()) end end)
    -- (Not a stand-in: "PvE" or "Unknown" when the game names no realm, 2.9.8.)
    pcall(function()
        local src = F.RealmSource and F.RealmSource()
        if F.RealmKey and src ~= "guess" and src ~= "unknown" then add(F.RealmKey()) end
    end)
    pcall(function() if GetGuildInfo then add((GetGuildInfo("player"))) end end)
    pcall(function()
        local A = F.Alts
        if A and A.List then
            for _, row in ipairs(A:List({}) or {}) do
                add(row.name)
                if type(row.key) == "string" then add((row.key:match("^(.-)%-") or row.key)) end
            end
        end
    end)
    -- Longest first, so "Icyhotson" goes before "Icyhot".
    table.sort(words, function(x, y) return #x > #y end)
    return words
end

local function scrub(text)
    for _, w in ipairs(privateWords()) do
        local pat = w:gsub("%p", "%%%0")
        if w:find("[\128-\255]") then
            text = text:gsub(pat, "<name>")    -- letters %w doesn't know: plain
        else
            text = text:gsub("%f[%w]" .. pat .. "%f[%W]", "<name>")
        end
    end
    -- Gold amounts never ride along either ("1234g 56s").
    text = text:gsub("%d+g %d+s %d+c", "<gold>"):gsub("%d+g %d+s", "<gold>")
    return text
end
E.Scrub = scrub

--- One summary line: [id] addon vX kind xN first-last | message | top stack line
local function summaryLine(e)
    local msg = cleanPath(e.friendly and (e.friendly .. " / " .. str(e.message)) or str(e.message))
    msg = msg:gsub("ForeverForge[%w_]*[/\\]", ""):gsub("\n", " ")
    local top = ""
    if type(e.stack) == "string" then top = (e.stack:match("^[^\n]+") or ""):gsub("ForeverForge[%w_]*[/\\]", "") end
    return string.format("[%s] %s v%s %s x%d %s | %s | %s", str(e.id), shortName(e.addon), str(e.vLast or "?"),
        str(e.kind), tonumber(e.count) or 1, span(e), str(msg, 170), str(top, 90))
end

--- Build SHARE MY REPORT's text. Returns text, id, summaryLength.
--- opts.id: use this report ID (default: a new one).
function E.BuildReport(opts)
    opts = opts or {}
    local id = opts.id or E.NewReportId()
    E.lastReportId = id
    local L = E.Log()
    local t = now()

    local errs = {}
    for _, e in ipairs(L.list) do errs[#errs + 1] = e end
    local rank = { fix = 1, maybe = 2, harmless = 3 }
    table.sort(errs, function(a, b)
        local ra, rb = rank[a.severity] or 2, rank[b.severity] or 2
        if ra ~= rb then return ra < rb end
        local la, lb = tonumber(a.last) or 0, tonumber(b.last) or 0
        if la ~= lb then return la > lb end
        return (tonumber(a.id) or 0) > (tonumber(b.id) or 0)
    end)
    local new = 0
    for _, e in ipairs(errs) do if counts(e) then new = new + 1 end end

    -- The summary (Discord shows it as a message).
    local head = {
        "FFREPORT " .. E.REPORT_VERSION .. " " .. id,
        "suite: " .. E.VersionLine(),
        E.GameLine(),
        string.format("log: %d errors/blocked (%d new), %d info notes", #errs, new, #L.info),
    }
    local summary = scrub(table.concat(head, "\n"))
    local listed, skipped = 0, 0
    for _, e in ipairs(errs) do
        if not e.viewed or (t - (tonumber(e.last) or 0)) < 3 * 86400 then
            local line = scrub(summaryLine(e))
            if #summary + 1 + #line <= E.SUMMARY_MAX - 40 then
                summary = summary .. "\n" .. line
                listed = listed + 1
            else
                skipped = skipped + 1
            end
        end
    end
    if skipped > 0 then summary = summary .. "\n(+" .. skipped .. " more below)" end
    if #summary > E.SUMMARY_MAX then summary = summary:sub(1, E.SUMMARY_MAX) end

    -- The details (Discord makes these a message.txt, which is fine).
    local d = { "", "---- DETAILS ----" }
    for _, e in ipairs(errs) do
        d[#d + 1] = string.format("[%s] %s %s x%d | %s | v%s (first seen in v%s)", str(e.id), shortName(e.addon), str(e.kind),
            tonumber(e.count) or 1, E.SEVERITY_NAMES[e.severity] or str(e.severity), str(e.vLast), str(e.vFirst))
        d[#d + 1] = "  seen " .. when(e.first) .. " to " .. when(e.last)
            .. ((tonumber(e.combat) or 0) > 0 and (", in combat " .. e.combat .. " of " .. (tonumber(e.count) or 1)) or "")
            .. (e.viewed and ", viewed" or "")
        if e.friendly then d[#d + 1] = "  what it means: " .. str(e.friendly) end
        d[#d + 1] = "  message: " .. cleanPath(str(e.message))
        if e.stack then
            d[#d + 1] = "  stack:"
            for l in str(e.stack):gmatch("[^\n]+") do d[#d + 1] = "    " .. l end
        end
        if type(e.ctx) == "table" and #e.ctx > 0 then
            d[#d + 1] = "  context:"
            for _, c in ipairs(e.ctx) do
                local parts = { when(c.t) .. (c.combat and " (combat)" or "") }
                local keys = {}
                for k in pairs(c) do if k ~= "t" and k ~= "combat" then keys[#keys + 1] = k end end
                table.sort(keys)
                for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. str(c[k], 80) end
                d[#d + 1] = "    " .. table.concat(parts, " ")
            end
        end
        if type(e.checks) == "table" and #e.checks > 0 then
            d[#d + 1] = "  checks then:"
            for _, l in ipairs(e.checks) do d[#d + 1] = "    " .. str(l) end
        end
        if type(e.notes) == "table" and #e.notes > 0 then
            d[#d + 1] = "  notes just before:"
            for _, l in ipairs(e.notes) do d[#d + 1] = "    " .. str(l) end
        end
    end
    local info = E.Entries("info")
    if #info > 0 then
        d[#d + 1] = ""
        d[#d + 1] = "---- INFO NOTES (latest " .. math.min(#info, 40) .. " of " .. #info .. ") ----"
        for i = 1, math.min(#info, 40) do
            local e = info[i]
            d[#d + 1] = string.format("[%s] %s x%d %s | %s", str(e.id), shortName(e.addon), tonumber(e.count) or 1,
                span(e), str(cleanPath(str(e.message)), 200))
        end
    end
    d[#d + 1] = ""
    d[#d + 1] = "---- CHECKS NOW ----"
    for _, r in ipairs(E.RunChecks()) do
        d[#d + 1] = shortName(r.addon) .. " / " .. r.label .. ":"
        for _, l in ipairs(r.lines) do d[#d + 1] = "  " .. l end
    end
    local details = scrub(table.concat(d, "\n"))
    return summary .. "\n" .. details, id, #summary
end

--- CHECK MY SETUP's text: every check, run now.
function E.ChecksText()
    local out = { "suite: " .. E.VersionLine(), E.GameLine(), "" }
    for _, r in ipairs(E.RunChecks()) do
        out[#out + 1] = shortName(r.addon) .. " / " .. r.label .. ":"
        if #r.lines == 0 then out[#out + 1] = "  (nothing to say)" end
        for _, l in ipairs(r.lines) do out[#out + 1] = "  " .. l end
    end
    return scrub(table.concat(out, "\n"))
end

------------------------------------------------------- Error handler chain

local ours = setmetatable({}, { __mode = "k" })        -- our wrappers
local wrapperFor = setmetatable({}, { __mode = "k" })  -- handler -> our wrapper for it
local refused = setmetatable({}, { __mode = "k" })     -- handlers that wouldn't be replaced
local NO_HANDLER = {}                                  -- stands in for "none" as a key
local busyAt                                           -- GetTime() while one of ours is handling
E.handlerState = "not yet"

local function frameTime()
    local ok, t = pcall(function() return GetTime and GetTime() end)
    return ok and t or 0
end

--- Log a Lua error when it is one of ours.
local function capture(msg, stack)
    local text = str(msg, 1000)
    if lastText == text and lastEntry and index[lastEntry.key] == lastEntry then
        -- The same error again (an OnUpdate error fires every frame).
        lastEntry.count = (tonumber(lastEntry.count) or 0) + 1
        lastEntry.last = now()
        return
    end
    local addon = addonOf(text) or addonOf(stack)
    if not addon then return end
    local e = report(addon, "error", text, { stack = stack or text })
    lastText, lastEntry = text, e
end
E.Capture = capture

local function makeWrapper(prev)
    local w
    w = function(...)
        local t = frameTime()
        if busyAt ~= t then
            busyAt = t
            local stack
            if type(debugstack) == "function" then
                local ok, s = pcall(debugstack, 2)
                if ok then stack = s end
            end
            pcall(capture, (...), stack)
            if type(prev) == "function" then
                local function done(...) busyAt = nil return ... end
                return done(prev(...))
            end
            busyAt = nil
            return
        end
        -- Already handled by a newer wrapper of ours higher up the chain:
        -- just pass it on.
        if type(prev) == "function" then return prev(...) end
    end
    ours[w] = true
    return w
end

--- Are we the error handler (or one of ours is)?
function E.IsOurHandler(h) return h ~= nil and ours[h] == true end

-- BugGrabber (BugSack) keeps the handler to itself: when it does, its own
-- callback tells us about each error instead.
local bgHooked = false
local function hookBugGrabber()
    if bgHooked then return end
    local BG = _G.BugGrabber
    if type(BG) ~= "table" or type(BG.RegisterCallback) ~= "function" then return end
    local ok = pcall(BG.RegisterCallback, E, "BugGrabber_BugGrabbed", function(_, err)
        if busyAt and busyAt == frameTime() then return end   -- ours saw it already
        if type(err) ~= "table" then return end
        pcall(capture, err.message, err.stack)
    end)
    bgHooked = ok and true or false
end

--- Put our handler in front of the current one, unless it already is ours,
--- we wrapped it before (that wrapper goes back in) or it refused us.
function E.CheckHandler()
    pcall(hookBugGrabber)
    if type(geterrorhandler) ~= "function" or type(seterrorhandler) ~= "function" then
        E.handlerState = bgHooked and "BugGrabber callback" or "unavailable"
        return false
    end
    local okG, cur = pcall(geterrorhandler)
    if not okG then return false end
    if cur ~= nil and ours[cur] then E.handlerState = "chained" return true end
    local slot = cur or NO_HANDLER
    if refused[slot] then
        E.handlerState = bgHooked and "BugGrabber callback" or "kept out by another addon"
        return false
    end
    local w = wrapperFor[slot]
    if not w then
        w = makeWrapper(cur)
        wrapperFor[slot] = w
    end
    pcall(seterrorhandler, w)
    local okA, after = pcall(geterrorhandler)
    if okA and after == w then
        E.handlerState = "chained"
        return true
    end
    refused[slot] = true
    E.handlerState = bgHooked and "BugGrabber callback" or "kept out by another addon"
    return false
end

------------------------------------------------------- Blocked actions

-- Known blocked actions: plain words and how much they matter. `find` is a
-- plain substring of the function name the game reports.
E.BLOCKED = {
    { find = "SetPassThroughButtons", severity = "harmless",
      friendly = "A map pin asked to let clicks pass through it, which the game doesn't allow addons. Nothing breaks." },
    { find = "ForeverForgeBagsFrame:StartMoving", severity = "harmless",
      friendly = "The bag window couldn't be moved during a fight (the game locks it then). It moves again after the fight." },
    { find = "ForeverForgeBagsFrame:StopMovingOrSizing", severity = "harmless",
      friendly = "The bag window couldn't be moved during a fight (the game locks it then). It moves again after the fight." },
    { find = "ForeverForgeBagsFrame:ClearAllPoints", severity = "harmless",
      friendly = "The bag window couldn't be placed during a fight (the game locks it then). It's placed after the fight." },
    { find = "ForeverForgeBagsFrame:SetPoint", severity = "harmless",
      friendly = "The bag window couldn't be placed during a fight (the game locks it then). It's placed after the fight." },
    -- (2.8.0 second pass) The suite's other likely ones.
    { find = "UseContainerItem", severity = "fix",
      friendly = "Using an item from your bags was blocked while ForeverForge was involved. Please share a report so we can fix it." },
    { find = "EditMacro", severity = "harmless",
      friendly = "A macro couldn't be changed during a fight (the game locks macros then). It's written after the fight." },
    { find = "CreateMacro", severity = "harmless",
      friendly = "A macro couldn't be made during a fight (the game locks macros then). It's made after the fight." },
    { find = "PickupMacro", severity = "harmless",
      friendly = "A macro couldn't be picked up during a fight (the game locks macros then). Try again after the fight." },
    { find = "ForeverForgeBagsFrame:Show", severity = "maybe",
      friendly = "The bag window couldn't open or close during a fight (it holds the game's locked item buttons). Try again after the fight." },
    { find = "ForeverForgeBagsFrame:Hide", severity = "maybe",
      friendly = "The bag window couldn't open or close during a fight (it holds the game's locked item buttons). Try again after the fight." },
    { find = "ForeverForgeUIUnit", severity = "maybe",
      friendly = "A ForeverForge UI unit frame couldn't be changed during a fight (the game locks them then). It's put right after the fight." },
    { find = "ForeverForgeUIButton", severity = "maybe",
      friendly = "A ForeverForge UI action button couldn't be changed during a fight (the game locks them then). It's put right after the fight." },
    { find = "ForeverForgeUIRing", severity = "maybe",
      friendly = "The ring couldn't be changed during a fight (the game locks its buttons then). It works again after the fight." },
    { find = "UNKNOWN()", severity = "fix",
      friendly = "Something of ours was in the way of a Blizzard action (often using an item from your bags)." },
}

--- The friendly text and severity for a blocked function name.
function E.BlockedInfo(func)
    func = str(func, 200)
    for _, b in ipairs(E.BLOCKED) do
        if func:find(b.find, 1, true) then return b.friendly, b.severity end
    end
    return nil, "maybe"
end

function E.OnBlocked(event, addon, func)
    if type(addon) ~= "string" or not addon:find("^ForeverForge") then return end
    func = str(func or "UNKNOWN()", 200)
    local friendly, severity = E.BlockedInfo(func)
    if not friendly then
        friendly = "The game stopped " .. shortName(addon) .. " from calling " .. func
            .. " - it locks some actions during a fight."
    end
    local verb = (event == "ADDON_ACTION_FORBIDDEN") and "was forbidden" or "was blocked"
    return E.Report(addon, "blocked", func .. " " .. verb, {
        key = func, friendly = friendly, severity = severity,
        context = { event = event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked" },
    })
end

------------------------------------------------------------- Core checks

-- Other addons that change the same windows ours do.
E.OTHER_ADDONS = {
    "Auctionator", "TradeSkillMaster", "Auctioneer", "aux-addon",
    "Baganator", "Bagnon", "AdiBags", "ArkInventory", "BetterBags", "OneBag3",
    "!BugGrabber", "BugSack", "ElvUI", "Bartender4", "Dominos", "Leatrix_Plus", "CustomUI", "Questie",
}

E.RegisterCheck(ADDON, "Setup", function()
    local out = { "versions: " .. E.VersionLine() }
    local M = F.Media
    local store = F.Config and F.Config:GetStore("core")
    local setting = store and store:Get("general.skin", "blizzard") or "?"
    out[#out + 1] = "skin: " .. str(M and M.look or "?") .. (setting ~= (M and M.look) and (" (setting: " .. str(setting) .. ")") or "")
        .. (store and store:Get("general.highContrast", false) and ", high contrast" or "")
        .. (store and store:Get("general.coreExtras", true) == false and ", core extras OFF" or "")
    local CA = _G.C_AddOns
    local loaded = (CA and CA.IsAddOnLoaded) or _G.IsAddOnLoaded
    local others = {}
    for _, name in ipairs(E.OTHER_ADDONS) do
        local ok, on = pcall(function() return loaded and loaded(name) end)
        if ok and on then others[#others + 1] = name end
    end
    out[#out + 1] = "other addons: " .. (#others > 0 and table.concat(others, ", ") or "none of the usual auction, bag or error addons")
    out[#out + 1] = "new errors in the minimap tooltip: "
        .. ((store and store:Get("general.errorTooltip", true) == false) and "off" or "on")
    out[#out + 1] = "error catcher: " .. str(E.handlerState)
    -- Gamepad players: the loot / shop / popup automations stand down (2.9.13).
    out[#out + 1] = "gamepad interface: " .. ((F.GamepadUI and F.GamepadUI()) and "on" or "off")
    local L = E.Log()
    out[#out + 1] = string.format("log: %d errors/blocked (%d new), %d info notes", #L.list, E.UnviewedCount(), #L.info)
    return out
end)

------------------------------------------------------------------ Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        E.OnBlocked(event, a1, a2)
    elseif event == "ADDON_LOADED" then
        if a1 == ADDON then pcall(E.Log) end
    elseif event == "PLAYER_LOGIN" then
        pcall(E.Log)
        -- Late, so addons that set their own handler at load are in first.
        E.CheckHandler()
        if C_Timer and C_Timer.After then C_Timer.After(5, function() E.CheckHandler() end) end
        if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, function() E.CheckHandler() end) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        E.CheckHandler()
    end
end)
