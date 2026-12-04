--[[---------------------------------------------------------------------------
    ForeverForge - UI/ErrorsPage.lua

    Core » Errors & reports (core 2.8.0): the error log Core/Errors.lua
    keeps, and the two clicks that share it.

      1. How to share, and the report ID.
      2. SHARE MY REPORT (the report, selected - press Ctrl+C), COPY
         DISCORD LINK, CHECK MY SETUP; MARK ALL VIEWED, CLEAR.
      3. Errors / Info / All, grouped: Needs a fix, Might affect something,
         Harmless (Info notes on their own). A click opens an entry's
         details and marks it viewed.

    The page's entry in the settings list carries a red count of new errors
    (the category's `badge`, drawn by UI/Settings.lua).

    Text is wrapped by hand (one label per line) so the page's height is
    known before it's drawn: the settings pane sizes rows first.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local M, W = F.Media, F.Widgets
local E = F.Errors
if not E then return end

local P = {}
F.ErrorsPage = P

P.filter = "errors"       -- "errors" | "info" | "all" (this session)
P.expanded = {}           -- entry key -> true (this session)
P.SHOW_MAX = 60           -- rows drawn per filter (all of them go in the report)

P.HOWTO = "Want to help us improve ForeverForge? Click SHARE MY REPORT, press Ctrl+C, open our Discord, "
    .. "start a new post in #bug-reports (any short title), paste and send. That's it."

local LINE_H, ROW_H, HEAD_H, DETAIL_H = 15, 22, 24, 14
local GROUPS = { "fix", "maybe", "harmless", "info" }
local GROUP_NAMES = {
    fix = "NEEDS A FIX", maybe = "MIGHT AFFECT SOMETHING", harmless = "HARMLESS", info = "INFO NOTES",
}

local unpackColor = M.unpackColor
local RED = { 0.88, 0.25, 0.28, 1 }

local function redraw()
    local S = F.Settings
    if S and S.BuildRail and S.frame and S.frame:IsShown() then
        pcall(S.BuildRail, S)
        pcall(S.BuildPane, S, true)
    end
end

------------------------------------------------------------------ Text

--- How many characters fit on one line of the pane (labels are 11px).
local function wrapChars()
    local w = 0
    pcall(function() w = F.Settings.scroll.content:GetWidth() or 0 end)
    if not w or w <= 0 then w = 640 end
    return math.max(60, math.min(160, math.floor((w - 60) / 6)))
end

--- Break text into lines of at most n characters, at spaces where it can.
local function wrap(text, n)
    local out = {}
    for para in (E.Str(text) .. "\n"):gmatch("(.-)\n") do
        -- A line's leading spaces (an indented stack line) stay on each
        -- piece of it.
        local indent = para:match("^ *") or ""
        local width = math.max(20, n - #indent)
        local line = ""
        local function emit(s) out[#out + 1] = indent .. s end
        for word in para:gmatch("%S+") do
            while #word > width do
                if line ~= "" then emit(line) line = "" end
                emit(word:sub(1, width))
                word = word:sub(width + 1)
            end
            if line == "" then
                line = word
            elseif #line + 1 + #word <= width then
                line = line .. " " .. word
            else
                emit(line)
                line = word
            end
        end
        emit(line)
    end
    while #out > 1 and out[#out] == "" do out[#out] = nil end
    return out
end
P.Wrap = wrap

local function ago(t)
    local s = math.max(0, (time and time() or 0) - (tonumber(t) or 0))
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end
P.Ago = ago

local function when(t)
    t = tonumber(t)
    return (t and date) and date("%b %d %H:%M", t) or "?"
end

--- What a row says: the plain-words version, or the message made short.
local function rowText(e)
    if e.friendly and e.friendly ~= "" then return e.friendly end
    local m = E.CleanPath(E.Str(e.message)):gsub("ForeverForge[%w_]*[/\\]", ""):gsub("\n", " ")
    return m
end

--- An opened entry's lines.
local function detailLines(e, n)
    local out = {}
    local function add(text) for _, l in ipairs(wrap(text, n)) do out[#out + 1] = l end end
    if e.friendly and e.friendly ~= "" then add("Message: " .. E.CleanPath(E.Str(e.message))) end
    local seen = "Seen " .. (tonumber(e.count) or 1) .. (tonumber(e.count) == 1 and " time" or " times")
        .. ", first " .. when(e.first) .. ", last " .. when(e.last)
    if (tonumber(e.combat) or 0) > 0 then seen = seen .. " - " .. e.combat .. " in combat" end
    add(seen)
    local v = E.ShortName(e.addon) .. " " .. E.Str(e.vLast or "?")
    if e.vFirst and e.vFirst ~= e.vLast then v = v .. " (first seen in " .. E.Str(e.vFirst) .. ")" end
    add("Version: " .. v .. "   \194\183   entry [" .. E.Str(e.id) .. "]")
    if type(e.stack) == "string" and e.stack ~= "" then
        out[#out + 1] = "Where:"
        for l in e.stack:gmatch("[^\n]+") do add("   " .. l) end
    end
    if type(e.ctx) == "table" and #e.ctx > 0 then
        out[#out + 1] = "When it happened:"
        for _, c in ipairs(e.ctx) do
            local parts = { when(c.t) .. (c.combat and " (in combat)" or "") }
            local keys = {}
            for k in pairs(c) do if k ~= "t" and k ~= "combat" then keys[#keys + 1] = k end end
            table.sort(keys)
            for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. E.Str(c[k], 60) end
            add("   " .. table.concat(parts, "  "))
        end
    end
    if type(e.checks) == "table" and #e.checks > 0 then
        out[#out + 1] = "Checks at the time:"
        for i = 1, math.min(#e.checks, 10) do add("   " .. E.Str(e.checks[i])) end
    end
    if type(e.notes) == "table" and #e.notes > 0 then
        out[#out + 1] = "Notes just before:"
        for _, l in ipairs(e.notes) do add("   " .. E.Str(l)) end
    end
    return out
end
P.DetailLines = detailLines

--- The entries the filter shows, grouped (Needs a fix first).
--- Returns groups { { sev, entries }, ... }, how many weren't drawn, total.
local function grouped()
    local list = E.Entries(P.filter)
    local by, more = {}, 0
    for i, e in ipairs(list) do
        if i <= P.SHOW_MAX then
            local s = (e.kind == "info") and "info" or (e.severity or "maybe")
            if not GROUP_NAMES[s] then s = "maybe" end
            by[s] = by[s] or {}
            by[s][#by[s] + 1] = e
        else
            more = more + 1
        end
    end
    local out = {}
    for _, s in ipairs(GROUPS) do
        if by[s] then out[#out + 1] = { sev = s, entries = by[s] } end
    end
    return out, more, #list
end

------------------------------------------------------------- Copy window

local copyWin, copyPos

local function buildCopy()
    local f = W:Window({
        name = "ForeverForgeErrorCopy",
        title = "Share my report",
        width = 620, height = 400,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 60 },
        getPos = function() return copyPos end,
        setPos = function(p) copyPos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings" },
        onHide = function(self) if self.edit then self.edit:ClearFocus() end end,
    })
    local top = f:ContentTop()

    local hint = M:Label(f, "", "body", 12, M.color.textMuted)
    hint:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(top + 10))
    hint:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    hint:SetJustifyH("LEFT")
    f.hint = hint

    local box = F.NewFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(top + 48))
    box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)
    M:CreatePanel(box, "inset")
    M:SetPanelBorderColor(box, M.color.accent)

    local scroll = CreateFrame("ScrollFrame", nil, box)
    scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -6)
    scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 6)
    local edit = F.NewFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetWidth(560)
    M:ApplyFont(edit, "mono", 11)
    edit:SetTextColor(unpackColor(M:IsBlizzard() and (M.color.inputText or M.color.text) or M.rgb("A8F3F0")))
    if edit.SetMaxLetters then pcall(edit.SetMaxLetters, edit, 0) end
    if edit.SetMaxBytes then pcall(edit.SetMaxBytes, edit, 0) end
    scroll:SetScrollChild(edit)
    f.edit, f.scroll = edit, scroll

    local function selectAll()
        edit:SetFocus()
        edit:HighlightText()
    end
    f.SelectAll = selectAll
    -- Read-only in practice: anything typed puts the text back, selected.
    edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and self:GetText() ~= f.fgText then
            self:SetText(f.fgText or "")
            selectAll()
        end
    end)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    edit:SetScript("OnMouseUp", selectAll)
    -- The copy itself is the game's; this only says it worked.
    edit:SetScript("OnKeyDown", function(_, key)
        if key == "C" and IsControlKeyDown() and f.fgAfter then
            hint:SetText(f.fgAfter)
            hint:SetTextColor(unpackColor(M.color.accent))
        end
    end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = (self.GetVerticalScrollRange and self:GetVerticalScrollRange()) or 0
        local cur = (self.GetVerticalScroll and self:GetVerticalScroll()) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, cur - delta * 42)))
    end)
    box:EnableMouse(true)
    box:SetScript("OnMouseUp", selectAll)
    return f
end

--- Open the copy window with `text` selected, ready for Ctrl+C.
--- hint: the line over it; after: the line once copied.
function P.ShowCopy(title, text, hint, after)
    copyWin = copyWin or buildCopy()
    copyWin:SetTitle(title or "")
    copyWin.fgText = text or ""
    copyWin.fgAfter = after
    copyWin.hint:SetText(hint or "Press Ctrl+C to copy.")
    copyWin.hint:SetTextColor(unpackColor(M.color.textMuted))
    copyWin.edit:SetText(copyWin.fgText)
    if copyWin.scroll.SetVerticalScroll then copyWin.scroll:SetVerticalScroll(0) end
    copyWin:Show()
    copyWin:Raise()
    copyWin.SelectAll()
    return copyWin
end
function P.CopyWindow() return copyWin end

--- SHARE MY REPORT.
function P.Share()
    local text, id = E.BuildReport()
    P.ShowCopy("Share my report - " .. id, text,
        "It's all selected: press Ctrl+C, then start a new post in #bug-reports on our Discord, paste it and send. Report ID " .. id
            .. ". No character names, realm or gold are in it.",
        "Copied! Now start a new post in #bug-reports on our Discord and paste it (COPY DISCORD LINK if you're not there yet).")
    redraw()
    return text, id
end

function P.CopyDiscord()
    local url = (F.Community and F.Community.DISCORD_URL) or E.DISCORD_URL
    return P.ShowCopy("Our Discord", url,
        "Press Ctrl+C, then paste it into your browser or Discord's \"Join a Server\" box. Reports go in #bug-reports (start a new post).",
        "Copied! Paste it into your browser or Discord.")
end

function P.CheckSetup()
    return P.ShowCopy("My setup", E.ChecksText(),
        "What each ForeverForge addon checks about your setup, right now. Ctrl+C copies it.",
        "Copied.")
end

------------------------------------------------------------------- Page

function P.Toggle(e)
    if type(e) == "string" then e = E.Get(e) end
    if type(e) ~= "table" then return end
    P.expanded[e.key] = not P.expanded[e.key] or nil
    if P.expanded[e.key] then E.MarkViewed(e) end
    redraw()
end

function P.SetFilter(v)
    if v ~= "errors" and v ~= "info" and v ~= "all" then v = "errors" end
    P.filter = v
    redraw()
end

local function label(parent, text, size, color, role)
    local l = M:Label(parent, text or "", role or "body", size or 11, color or M.color.text)
    l:SetJustifyH("LEFT")
    l:SetWordWrap(false)
    return l
end

--- One error's row: dot, addon, what happened, xN and when.
local function buildRow(holder, e, y)
    local r = F.NewFrame("Button", nil, holder)
    r:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
    r:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    r:SetHeight(ROW_H)
    local hl = r:CreateTexture(nil, "BACKGROUND")
    hl:SetTexture(M.texture.blank)
    hl:SetAllPoints(r)
    hl:SetVertexColor(unpackColor(M.color.blueSoft))
    hl:SetShown(P.expanded[e.key] and true or false)

    if not e.viewed then
        local dot = r:CreateTexture(nil, "ARTWORK")
        dot:SetTexture(M.texture.circle)
        dot:SetSize(7, 7)
        dot:SetPoint("LEFT", r, "LEFT", 3, 0)
        if E.CountsAsNew(e) then dot:SetVertexColor(unpackColor(RED)) else dot:SetVertexColor(unpackColor(M.color.textFaint)) end
        r.fgDot = dot
    end
    local arrow = label(r, P.expanded[e.key] and "-" or "+", 12, M.color.textMuted)
    arrow:SetPoint("LEFT", r, "LEFT", 14, 0)
    local who = label(r, E.ShortName(e.addon), 11, M.color.textMuted)
    who:SetPoint("LEFT", r, "LEFT", 28, 0)
    who:SetWidth(84)
    local right = label(r, "x" .. (tonumber(e.count) or 1) .. "   " .. ago(e.last), 11, M.color.textDim)
    right:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    right:SetWidth(120)
    right:SetJustifyH("RIGHT")
    local text = label(r, rowText(e), 11, e.viewed and M.color.textMuted or M.color.text)
    text:SetPoint("LEFT", r, "LEFT", 116, 0)
    text:SetPoint("RIGHT", right, "LEFT", -8, 0)
    r.fgText = text

    r:SetScript("OnClick", function() P.Toggle(e) end)
    r:SetScript("OnEnter", function(self)
        hl:Show()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(E.ShortName(e.addon) .. " - " .. (E.SEVERITY_NAMES[e.severity] or "Info note"), 1, 1, 1)
        GameTooltip:AddLine(rowText(e), 0.8, 0.85, 0.88, true)
        GameTooltip:AddLine(P.expanded[e.key] and "Click to close." or "Click for the details.", 0.53, 0.65, 0.71)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function()
        if not P.expanded[e.key] then hl:Hide() end
        GameTooltip:Hide()
    end)
    return r
end

--- Lay the page out; with `holder` it's drawn, without it only measured.
--- Returns the height.
function P.Layout(holder)
    local n = wrapChars()
    local y = 4

    -- 1. How to share.
    for _, l in ipairs(wrap(P.HOWTO, n)) do
        if holder then
            local t = label(holder, l, 12, M.color.text)
            t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
        end
        y = y + LINE_H + 1
    end
    local L = E.Log()
    local new = E.UnviewedCount()
    if holder then
        local id = E.lastReportId
        local line = (id and ("Your report ID: " .. M.ccRole("accent") .. id .. "|r") or "Your report ID shows here after SHARE MY REPORT.")
            .. "   \194\183   " .. new .. (new == 1 and " new error" or " new errors")
            .. "   \194\183   " .. #L.list .. " in the log   \194\183   " .. #L.info .. " info notes"
        local t = label(holder, line, 11, M.color.textDim)
        t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(y + 2))
        holder.fgIdLine = t
    end
    y = y + LINE_H + 10

    -- 2. The buttons.
    if holder then
        local share = W:Button(holder, "SHARE MY REPORT", "primary", 156, 24)
        share:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
        share:SetScript("OnClick", function() P.Share() end)
        W.AttachTooltip(share, "Share my report",
            "Everything in this log, plus your ForeverForge versions and setup checks, as one block of text - already selected. Press Ctrl+C, then start a new post in #bug-reports on our Discord and paste it. No character names, realm or gold.")
        local discord = W:Button(holder, "COPY DISCORD LINK", "ghost", 156, 24)
        discord:SetPoint("LEFT", share, "RIGHT", 8, 0)
        discord:SetScript("OnClick", function() P.CopyDiscord() end)
        W.AttachTooltip(discord, "Copy Discord link", "Our Discord's invite link, selected: Ctrl+C and paste it into your browser.")
        local check = W:Button(holder, "CHECK MY SETUP", "ghost", 136, 24)
        check:SetPoint("LEFT", discord, "RIGHT", 8, 0)
        check:SetScript("OnClick", function() P.CheckSetup() end)
        W.AttachTooltip(check, "Check my setup", "Runs every ForeverForge addon's own checks now and shows what they found (versions, skin, other addons that touch the same windows...).")
        holder.fgShare, holder.fgDiscord, holder.fgCheck = share, discord, check
    end
    y = y + 24 + 8

    -- 3. Filter, and MARK ALL VIEWED / CLEAR.
    if holder then
        local seg = W:Segmented(holder, { { "errors", "Errors" }, { "info", "Info" }, { "all", "All" } },
            function(v) P.SetFilter(v) end, { height = 24, fontSize = 11, pad = 14 })
        seg:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
        seg:SetValue(P.filter, true)
        local clear = W:Button(holder, "CLEAR", "danger", 80, 24)
        clear:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -y)
        clear:SetScript("OnClick", function()
            W:Confirm("Clear the error log? Everything in it goes, errors and info notes.", function()
                E.Clear()
                P.expanded = {}
                redraw()
            end, nil, { title = "Errors & reports", yesText = "CLEAR" })
        end)
        local viewed = W:Button(holder, "MARK ALL VIEWED", "ghost", 136, 24)
        viewed:SetPoint("RIGHT", clear, "LEFT", -8, 0)
        viewed:SetScript("OnClick", function()
            E.MarkAllViewed()
            redraw()
        end)
        W.AttachTooltip(viewed, "Mark all viewed", "Clears the red count. Everything stays in the log (and in your report).")
        holder.fgFilter, holder.fgClear, holder.fgViewed = seg, clear, viewed
    end
    y = y + 24 + 10

    -- 4. The list.
    local groups, more, total = grouped()
    if #groups == 0 then
        if holder then
            local none = label(holder, (P.filter == "info") and "No info notes."
                or (P.filter == "all" and "Nothing in the log." or "No errors. Nice!"), 12, M.color.textFaint)
            none:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(y + 2))
        end
        y = y + 22
    end
    for _, g in ipairs(groups) do
        if holder then
            local head = M:Label(holder, GROUP_NAMES[g.sev] .. "  (" .. #g.entries .. ")", "display", 10,
                g.sev == "fix" and RED or (M:IsBlizzard() and M.color.title or M.color.accent))
            head:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, -(y + HEAD_H - 4))
        end
        y = y + HEAD_H
        for _, e in ipairs(g.entries) do
            if holder then buildRow(holder, e, y) end
            y = y + ROW_H
            if P.expanded[e.key] then
                for _, l in ipairs(detailLines(e, n - 6)) do
                    if holder then
                        local t = label(holder, l, 10, M.color.textDim)
                        t:SetPoint("TOPLEFT", holder, "TOPLEFT", 28, -(y + 1))
                    end
                    y = y + DETAIL_H
                end
                y = y + 6
            end
        end
    end
    if more > 0 then
        if holder then
            local t = label(holder, more .. " more not shown here (" .. total .. " in all) - SHARE MY REPORT has every one.", 11, M.color.textFaint)
            t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(y + 4))
        end
        y = y + 20
    end
    return y + 8
end

function P.Height()
    local ok, h = pcall(P.Layout, nil)
    return ok and h or 120
end

function P.Build(row)
    local holder = F.NewFrame("Frame", nil, row)
    local ok, h = pcall(P.Layout, holder)
    holder:SetHeight(ok and h or 120)
    if not ok then
        local t = label(holder, "This page couldn't be drawn: " .. E.Str(h, 200), 11, RED)
        t:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -4)
        E.Caught("Errors & reports page", h)
    end
    P.lastSig = P.Signature()
    return holder
end

--- Changes when the page would look different (new entries, new count).
function P.Signature()
    local L = E.Log()
    return #L.list .. ":" .. #L.info .. ":" .. E.UnviewedCount()
end

--- The page's rows in Core's settings.
function P:Options()
    return {
        {
            key = "errors.panel", type = "custom", bare = true, fullWidth = true,
            name = "Errors & reports",
            keywords = "error errors bug bugs report reports crash lua problem problems broken blocked share discord help copy issue log",
            height = function() return P.Height() end,
            build = function(row) return P.Build(row) end,
        },
        {
            key = "general.errorTooltip", type = "toggle", default = true,
            name = "New errors in the minimap tooltip",
            desc = "Hovering the minimap button says how many new errors there are and where to see them. ForeverForge never puts errors in chat.",
            keywords = "error errors bug minimap tooltip count new red",
        },
    }
end

--- Open this page (/forge errors).
function P.Open()
    local S = F.Settings
    if not S then return end
    S:Create()
    S:Show("core", "errors")
end

-- New errors while the settings are open: the red count follows, and this
-- page too when it's showing (only when something it shows changed).
local pending = false
E.OnChange(function()
    if pending or not (C_Timer and C_Timer.After) then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        local S = F.Settings
        if not (S and S.frame and S.frame:IsShown() and S.currentModule == "core") then return end
        local sig = P.Signature()
        if sig == P.railSig and sig == P.lastSig then return end
        P.railSig = sig
        pcall(S.BuildRail, S)
        if S.currentCategory == "errors" and sig ~= P.lastSig then pcall(S.BuildPane, S, true) end
    end)
end)
