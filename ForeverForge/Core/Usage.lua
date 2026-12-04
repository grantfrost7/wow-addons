--[[---------------------------------------------------------------------------
    ForeverForge - Core/Usage.lua

    How much memory and CPU each suite addon is using, for the minimap
    button's tooltip and the logo in the settings window.

    Memory comes from UpdateAddOnMemoryUsage / GetAddOnMemoryUsage. The update
    walks every loaded addon's heap and can hitch with big addons installed,
    so - like Blizzard's own AddOn list - it runs at most every few seconds
    rather than on every hover.

    CPU comes from C_AddOnProfiler, which this client runs all the time: each
    addon's share of recent frame time (the last 60 ticks), worked out the way
    Blizzard's AddOn list does it. Clients without the profiler show memory
    only.

    Both displays are core settings (General), on by default.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local Usage = {}
F.Usage = Usage

local MEMORY_INTERVAL = 10     -- seconds between memory updates
local REFRESH = 1              -- seconds between tooltip redraws while shown
local SHIFT_LIST = 40          -- other addons listed one by one with Shift held

local lastMemoryUpdate

local function refreshMemory(force)
    local now = GetTime and GetTime() or 0
    if not force and lastMemoryUpdate and now - lastMemoryUpdate < MEMORY_INTERVAL then return end
    lastMemoryUpdate = now
    if UpdateAddOnMemoryUsage then pcall(UpdateAddOnMemoryUsage) end
end

local function memoryOf(name)
    if not GetAddOnMemoryUsage then return nil end
    local ok, kb = pcall(GetAddOnMemoryUsage, name)
    return (ok and type(kb) == "number") and kb or nil
end

------------------------------------------------------------------- CPU

local profiler = C_AddOnProfiler
local RECENT = Enum and Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric.RecentAverageTime

local function profilerOn()
    if not (profiler and RECENT and profiler.GetAddOnMetric) then return false end
    if profiler.IsEnabled then
        local ok, on = pcall(profiler.IsEnabled)
        return ok and on
    end
    return true
end

local function metric(fn, ...)
    local ok, v = pcall(fn, ...)
    return (ok and type(v) == "number") and v or nil
end

--- Share of recent frame time, 0-100, relative to what the game itself
--- spent - the same sum Blizzard's AddOn list shows.
local function cpuShare(addonTime)
    if not addonTime then return nil end
    local app = metric(profiler.GetApplicationMetric, RECENT)
    local overall = metric(profiler.GetOverallMetric, RECENT)
    if not app or not overall then return nil end
    local total = app - overall + addonTime
    if total <= 0 then return 0 end
    return addonTime / total * 100
end

------------------------------------------------------------ Formatting

function Usage.FormatMemory(kb)
    if not kb then return "-" end
    if kb >= 1024 then return string.format("%.1f MB", kb / 1024) end
    return string.format("%.0f KB", kb)
end

local function formatCPU(pct)
    if not pct then return nil end
    if pct > 0 and pct < 0.01 then return "<0.01% CPU" end
    return string.format("%.2f%% CPU", pct)
end

local function describe(kb, pct)
    local cpu = formatCPU(pct)
    return cpu and (Usage.FormatMemory(kb) .. "   " .. cpu) or Usage.FormatMemory(kb)
end

------------------------------------------------------------ Collection

--- { rows = { {name, title, kb, cpu} }, others = {count, kb, cpu}, total = {kb, cpu}, hasCPU }
function Usage:Collect()
    refreshMemory()
    local cpuOn = profilerOn()

    local suite = {}
    for _, info in F.Registry:Iterate() do
        if info.addonName then suite[info.addonName] = info.name end
    end

    local rows = {}
    local others = { count = 0, kb = 0, time = 0 }
    local totalKB = 0
    local suiteTime = 0

    local api = F.API
    for i = 1, (api.GetNumAddOns and api.GetNumAddOns() or 0) do
        local name = api.GetAddOnInfo and api.GetAddOnInfo(i)
        if name and api.IsAddOnLoaded and api.IsAddOnLoaded(name) then
            local kb = memoryOf(name) or 0
            local t = cpuOn and metric(profiler.GetAddOnMetric, name, RECENT) or nil
            totalKB = totalKB + kb
            if suite[name] then
                local title = (name == "ForeverForge") and "Core" or suite[name]
                rows[#rows + 1] = { name = name, title = title, kb = kb, cpu = cpuOn and cpuShare(t) or nil }
                suiteTime = suiteTime + (t or 0)
            else
                others.count = others.count + 1
                others.kb = others.kb + kb
                -- Each one kept too, for the Shift list.
                others[#others + 1] = { name = name, title = name, kb = kb, cpu = cpuOn and cpuShare(t) or nil }
            end
        end
    end
    table.sort(rows, function(a, b) return a.kb > b.kb end)
    table.sort(others, function(a, b) return a.kb > b.kb end)

    local out = { rows = rows, others = others, hasCPU = cpuOn, total = { kb = totalKB } }
    if cpuOn then
        local overall = metric(profiler.GetOverallMetric, RECENT)
        local app = metric(profiler.GetApplicationMetric, RECENT)
        if overall then
            others.cpu = cpuShare(math.max(0, overall - suiteTime))
            out.total.cpu = (app and app > 0) and (overall / app * 100) or nil
        end
    end
    return out
end

------------------------------------------------------------ Tooltip

--- Add the usage section to a tooltip that is already owned and has its
--- header lines. `where` names the setting that turns it off.
function Usage:AddToTooltip(tt, where)
    local u = self:Collect()

    local all = IsShiftKeyDown and IsShiftKeyDown()

    -- Line colours in the skin's tooltip colours (ForeverForge: teal and
    -- slate; Blizzard: gold, white, grey, a green hint).
    local M = F.Media
    local hr, hg, hb = M:ToneTip(0.31, 0.84, 0.82)       -- heading
    local rr, rg, rb = M:ToneTip(0.89, 0.93, 0.95)       -- our rows
    local mr, mg, mb = M:RGB(M.color.tipMuted)           -- others
    local or_, og, ob = M:ToneTip(0.72, 0.8, 0.84)       -- one other addon
    local nr, ng, nb = M:ToneTip(0.42, 0.52, 0.58)       -- notes
    local ar, ag, ab = M:RGB(M.color.tipAccent)          -- the Shift hint

    tt:AddLine(" ")
    tt:AddLine("Addon usage", hr, hg, hb)
    for _, r in ipairs(u.rows) do
        tt:AddDoubleLine("  " .. r.title, describe(r.kb, r.cpu), rr, rg, rb, rr, rg, rb)
    end
    if u.others.count > 0 then
        if all then
            -- Shift: every other addon on its own line, biggest first - for
            -- tracking down a leak. A very long list stops at SHIFT_LIST.
            tt:AddLine(string.format("  Other addons (%d)", u.others.count), mr, mg, mb)
            local restKB, rest = 0, 0
            for i, r in ipairs(u.others) do
                if i <= SHIFT_LIST then
                    tt:AddDoubleLine("    " .. r.title, describe(r.kb, r.cpu), or_, og, ob, or_, og, ob)
                else
                    rest, restKB = rest + 1, restKB + r.kb
                end
            end
            if rest > 0 then
                tt:AddDoubleLine(string.format("    %d more", rest), Usage.FormatMemory(restKB),
                    mr, mg, mb, mr, mg, mb)
            end
        else
            tt:AddDoubleLine(string.format("  Other addons (%d)", u.others.count), describe(u.others.kb, u.others.cpu),
                mr, mg, mb, mr, mg, mb)
        end
    end
    tt:AddDoubleLine("  All addons", describe(u.total.kb, u.total.cpu), 0.91, 0.71, 0.29, 0.91, 0.71, 0.29)
    if not u.hasCPU then
        tt:AddLine("  CPU isn't available on this client - memory only.", nr, ng, nb)
    end
    if not all and u.others.count > 0 then
        tt:AddLine("Hold Shift to list every addon.", ar, ag, ab)
    end
    tt:AddLine(string.format("Memory updates every %ds. Turn this off in Core \194\187 General (%s).",
        MEMORY_INTERVAL, where), nr, ng, nb, true)
end

-- The redraw runs on a frame of its own: the minimap button already uses
-- its OnUpdate for dragging, and the two must not replace each other.
local ticker = CreateFrame("Frame")
ticker:Hide()
ticker:SetScript("OnHide", function(self) self:UnregisterEvent("MODIFIER_STATE_CHANGED") end)

--- Keep a shown tooltip current while its owner is hovered: `fill` redraws
--- the whole thing (header lines included) once a second, and stops by
--- itself once the tooltip belongs to something else.
function Usage:Live(owner, fill)
    local elapsed = 0
    -- Shift pressed or let go: the full list comes and goes at once.
    ticker:RegisterEvent("MODIFIER_STATE_CHANGED")
    ticker:SetScript("OnEvent", function(self, _, key)
        if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
        if GameTooltip:IsShown() and GameTooltip:IsOwned(owner) then fill() else self:Hide() end
    end)
    ticker:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < REFRESH then return end
        elapsed = 0
        if GameTooltip:IsShown() and GameTooltip:IsOwned(owner) then
            fill()
        else
            self:Hide()
        end
    end)
    ticker:Show()
end

function Usage:Stop()
    ticker:Hide()
end

--- For /forge usage: the same figures in chat.
function Usage:Print(all)
    refreshMemory(true)
    local u = self:Collect()
    F.Print("addon usage:")
    for _, r in ipairs(u.rows) do F.Print("  " .. r.title .. ": " .. describe(r.kb, r.cpu)) end
    F.Print(string.format("  other addons (%d): %s", u.others.count, describe(u.others.kb, u.others.cpu)))
    -- "/forge usage all": every other addon too.
    if all then
        for _, r in ipairs(u.others) do F.Print("    " .. r.title .. ": " .. describe(r.kb, r.cpu)) end
    end
    F.Print("  all addons: " .. describe(u.total.kb, u.total.cpu))
end
