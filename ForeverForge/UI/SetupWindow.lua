--[[---------------------------------------------------------------------------
    ForeverForge - UI/SetupWindow.lua

    The "carry my setup" window. Two jobs:

      Copy    pick one of this account's characters, or paste a string made
              on another account, tick the parts, Apply, then reload.
      Export  tick the parts and copy the string it makes.

    A brand-new character sees Copy on its first login. With no other
    characters on the account yet it opens on the paste box, since the
    usual case is a main on another account in the next window. That first
    time it also asks "What is this character for?" (Main / Bank alt / DE
    alt / Crafter / Skip, plan GAP-28): its role in Core » Your characters
    (F.Alts:SetRole), Skip by default. A source character's setup says how
    long ago it was saved.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets
local unpackColor = M.unpackColor

local SW = {}
F.SetupWindow = SW

local WIDTH, HEIGHT = 640, 570
local win
local pos   -- where it was dragged to this session
local dy = 0   -- the layout's offsets move down by this under a taller title bar

local CLASS_NAMES = LOCALIZED_CLASS_NAMES_MALE or {}

--- Ask first, in the suite's own dialog (W:Confirm), at this window's scale.
local function confirm(title, text, yesText, action)
    W:Confirm(text, action, nil, { title = title, yesText = yesText, owner = win })
end

local function setStatus(text, color)
    win.status:SetText(text or "")
    win.status:SetTextColor(unpackColor(color or M.color.textMuted))
end

--- 110251 -> "110,251"
local function commas(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

--- "saved 3 days ago" (the alt layer's ages), else the date.
local function savedWhen(stamp)
    stamp = tonumber(stamp)
    if not stamp or stamp <= 0 then return "" end
    local A = F.Alts
    if A and A.Ago then
        local ok, t = pcall(A.Ago, A, stamp)
        if ok and type(t) == "string" then return "saved " .. t end
    end
    return date and date("%d %b %H:%M", stamp) or ""
end

---------------------------------------------------------------- Role

-- "What is this character for?" on a new character's first login.
local ROLE_CHOICES = { { "skip", "Skip" }, { "main", "Main" }, { "bank", "Bank alt" }, { "de", "DE alt" }, { "crafter", "Crafter" } }

local function roleAlts()
    local A = F.Alts
    if not (A and A.SetRole and A.Enabled) then return nil end
    local ok, on = pcall(A.Enabled, A)
    return (ok and on) and A or nil
end

--- Set this character's role from the row: one of them, or none (Skip).
function SW.SetRole(choice)
    local A = roleAlts()
    if not A then return false end
    local me = F.PlayerKey()
    for _, entry in ipairs(ROLE_CHOICES) do
        local role = entry[1]
        if role ~= "skip" then pcall(A.SetRole, A, me, role, role == choice) end
    end
    return true
end

---------------------------------------------------------------- Part list

local function buildParts(f)
    local holder = F.NewFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(300 + dy))
    holder:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    holder:SetHeight(140)
    f.partRows = {}

    local colWidth = (WIDTH - 36) / 2
    for i, p in ipairs(F.Setup.PARTS) do
        local row = F.NewFrame("Frame", nil, holder)
        row:SetSize(colWidth - 8, 44)
        local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
        row:SetPoint("TOPLEFT", holder, "TOPLEFT", col * colWidth, -line * 46)

        row.toggle = W:Toggle(row, function(on)
            f.parts[p.key] = on
            if f.onPartsChanged then f.onPartsChanged() end
        end)
        row.toggle:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)

        row.name = M:Label(row, p.name, "display", 12, M.color.text)
        row.desc = M:Label(row, p.desc, "body", 11, M.color.textDim)
        row.desc:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
        -- A checkbox in every skin (20 square, or the game's 24-26 with a
        -- margin in the art): the name sits level with the box, the text
        -- keeps the rest of the column.
        local boxW = row.toggle:GetWidth()
        row.name:SetPoint("TOPLEFT", row.toggle, "TOPRIGHT", 6, -math.floor((boxW - 12) / 2))
        row.desc:SetWidth(colWidth - boxW - 22)
        row.desc:SetJustifyH("LEFT")
        -- Two lines at most: a third ran into the row below (10-03).
        if row.desc.SetMaxLines then pcall(row.desc.SetMaxLines, row.desc, 2) end

        -- The name and its line check the box too: a bigger target.
        row.hit = F.NewFrame("Button", nil, row)
        row.hit:SetPoint("TOPLEFT", row.name, "TOPLEFT", -4, 4)
        row.hit:SetPoint("BOTTOMRIGHT", row.desc, "BOTTOMRIGHT", 4, -2)
        row.hit:SetScript("OnClick", function() row.toggle:SetChecked(not row.toggle.checked) end)
        row.hit:SetScript("OnEnter", function() row.toggle.fgHover(true) end)
        row.hit:SetScript("OnLeave", function() row.toggle.fgHover(false) end)

        row.key = p.key
        f.partRows[#f.partRows + 1] = row
    end
end

--- Tick boxes follow what the source holds: missing parts are greyed out.
local function refreshParts(available)
    for _, row in ipairs(win.partRows) do
        local has = available == nil or available[row.key] ~= nil
        row.toggle:EnableMouse(has)
        row.hit:EnableMouse(has)
        row:SetAlpha(has and 1 or 0.4)
        row.toggle:SetChecked(has and win.parts[row.key] and true or false, true)
    end
end

local function chosenParts(available)
    local out, any = {}, false
    for k, on in pairs(win.parts) do
        if on and (available == nil or available[k] ~= nil) then out[k] = true; any = true end
    end
    return out, any
end

local function partNames(parts)
    local names = {}
    for _, p in ipairs(F.Setup.PARTS) do
        if parts[p.key] then names[#names + 1] = p.name end
    end
    return table.concat(names, ", ")
end

------------------------------------------------------------------ Window

local function buildWindow()
    -- The suite's window shell (W:Window): the title and the close X in its
    -- title bar, dragged anywhere, Escape closes it. It opens from the
    -- settings window (or at a new character's first login) and takes that
    -- window's scale - now and live (core general.scale).
    local f = W:Window({
        name = "ForeverForgeSetup",
        width = WIDTH, height = HEIGHT,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 40 },
        getPos = function() return pos end,
        setPos = function(p) pos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings" },
        onHide = function(self)
            if self.box then self.box:ClearFocus() end
            -- Only the whole UI went (Alt+Z, a cinematic): still open.
            if self:IsShown() then return end
            -- Opened from the beta-end box: back to its list for the next one.
            local back = self.backTo
            self.backTo = nil
            if back and C_Timer and C_Timer.After then C_Timer.After(0, back) end
        end,
    })
    -- Everything below starts under the title bar (the old layout's
    -- offsets, moved down when the bar is taller than 28).
    local top = f:ContentTop()
    dy = math.max(0, top - 28)
    f:SetHeight(HEIGHT + dy)

    f.body = M:Label(f, "", "body", 12, M:IsBlizzard() and M.color.textMuted or M.color.textDim)
    f.body:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(top + 10))
    f.body:SetWidth(WIDTH - 60)
    f.body:SetJustifyH("LEFT")

    -- Copy mode: where from - the suite's tab bar (W:Tabs).
    f.tabs = W:Tabs(f, { { "char", "FROM A CHARACTER" }, { "paste", "PASTE A STRING" } }, function(key)
        if f.tab ~= key then SW:SetTab(key) end
    end, { height = 28 })
    f.tabs:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(76 + dy))

    f.who = W:Dropdown(f, {
        width = 360, height = 30, listWidth = 400,
        header = "CHARACTERS ON THIS ACCOUNT",
        placeholder = "Pick a character",
        items = function()
            local items = {}
            for _, ch in ipairs(F.Setup:Characters()) do
                local class = ch.class and (CLASS_NAMES[ch.class] or ch.class) or ""
                items[#items + 1] = {
                    key = ch.key,
                    name = ch.name,
                    selected = (ch.key == f.sourceKey),
                    meta = ch.outdated and "OLD - LOG IN ON IT"
                        or string.format("%s %s  %s", ch.level and ("L" .. ch.level) or "", class, savedWhen(ch.stamp)),
                }
            end
            return items
        end,
        onSelect = function(item)
            f.sourceKey = item.key
            f.who:SetSelected(item.name)
            f.source = F.Setup:CharacterData(item.key)
            f.sourceLabel = item.name
            f.sourceOutdated = false
            for _, ch in ipairs(F.Setup:Characters()) do
                if ch.key == item.key then f.sourceOutdated = ch.outdated end
            end
            refreshParts(f.source)
            SW:RefreshButtons()
        end,
    })
    f.who:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -16)
    f.none = M:Label(f, "No other characters on this account have a saved setup yet. Log in on one once with this version, or paste a string instead.",
        "body", 12, M.color.textFaint)
    f.none:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -20)
    f.none:SetWidth(WIDTH - 60)
    f.none:SetJustifyH("LEFT")

    -- Paste box (copy mode) / the string (export mode).
    local holder = F.NewFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(120 + dy))
    holder:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    holder:SetHeight(160)
    M:CreatePanel(holder, "inset")
    f.holder = holder

    local scroll = F.NewFrame("ScrollFrame", nil, holder)
    scroll:SetPoint("TOPLEFT", holder, "TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -10, 8)
    local box = F.NewFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetWidth(WIDTH - 60)
    box:SetHeight(140)
    M:ApplyFont(box, "mono", 11)
    box:SetTextColor(unpackColor(M:IsBlizzard() and M.color.inputText or M.rgb("A8F3F0")))
    pcall(box.SetMaxBytes, box, 0)
    pcall(box.SetMaxLetters, box, 0)
    scroll:SetScrollChild(box)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, box:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
    end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function() box:SetFocus() end)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    box:SetScript("OnEditFocusGained", function() M:SetPanelBorderColor(holder, M.color.accent) end)
    box:SetScript("OnEditFocusLost", function() M:SetPanelBorderColor(holder, M.color.border) end)
    f.box = box

    f.partsTitle = M:Label(f, "WHAT TO COPY", "display", 11, M.color.textMuted)
    f.partsTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(284 + dy))
    if M:IsBlizzard() then f.partsTitle:SetTextColor(unpackColor(M.color.title)) end
    f.parts = F.Setup:DefaultParts()
    buildParts(f)

    -- "What is this character for?" (first login only, see ShowCopy).
    f.roleLabel = M:Label(f, "What is this character for?", "body", 12, M.color.text)
    f.roleLabel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 74)
    f.role = W:Segmented(f, ROLE_CHOICES, function(key) SW.SetRole(key) end, { height = 26, fontSize = 11, pad = 18 })
    f.role:SetPoint("LEFT", f.roleLabel, "RIGHT", 10, 0)
    f.roleLabel:Hide()
    f.role:Hide()

    f.status = M:Label(f, "", "body", 12, M.color.textMuted)
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 28)
    f.status:SetWidth(330)
    f.status:SetJustifyH("LEFT")

    f.go = W:Button(f, "APPLY", "primary", 110, 30)
    f.go:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)
    f.later = W:Button(f, "NOT NOW", "ghost", 100, 30)
    f.later:SetPoint("RIGHT", f.go, "LEFT", -8, 0)
    f.later:SetScript("OnClick", function() f:Hide() end)

    return f
end

local function fitBox(text)
    local lines = math.ceil(#(text or "") / 90) + 2
    win.box:SetHeight(math.max(win.holder:GetHeight() - 16, lines * 13))
end

--- The window's title, in its title bar.
local function setTitle(text)
    win:SetTitle(text)
end

--------------------------------------------------------------- Copy mode

function SW:RefreshButtons()
    if win.mode ~= "copy" or win.finished then return end
    local _, any = chosenParts(win.source)
    win.go:SetEnabledState(win.source ~= nil and any)
    if not win.source then
        setStatus(win.tab == "paste"
            and "Waiting for a paste. Want someone else's look? See #share-your-setup on our Discord (/forge discord)."
            or "Pick a character.")
    elseif not any then
        setStatus("Check at least one part to copy.")
    elseif win.tab == "char" and win.sourceOutdated then
        setStatus(win.sourceLabel .. "'s setup was saved by an older version and is missing parts. "
            .. "Log in on it once to refresh it, or paste a string from it instead.", M.color.danger)
    else
        local chars = (win.tab == "paste" and win.sourceChars)
            and (" (pasted " .. commas(win.sourceChars) .. " characters)") or ""
        setStatus("From " .. (win.sourceLabel or "?") .. chars .. ": " .. partNames(chosenParts(win.source)), M.color.accent)
    end
end

function SW:SetTab(tab)
    win.tab = tab
    win.tabs:Select(tab)
    win.source, win.sourceLabel, win.sourceKey, win.sourceOutdated, win.sourceChars = nil, nil, nil, false, nil
    local chars = F.Setup:Characters()

    if tab == "char" then
        win.holder:Hide()
        win.who:SetShown(#chars > 0)
        win.none:SetShown(#chars == 0)
        win.who:SetSelected("Pick a character")
    else
        win.who:Hide()
        win.none:Hide()
        win.holder:Show()
        win.box:SetScript("OnTextChanged", function(self)
            local text = self:GetText() or ""
            fitBox(text)
            local data, meta, info = F.Setup:Decode(text)
            -- How much arrived, said in the status (a paste can stop short).
            win.sourceChars = info and info.length or nil
            if data then
                win.source = data
                win.sourceLabel = (meta and meta.who) and ("a string from " .. meta.who) or "a pasted string"
            else
                win.source = nil
                if text:match("%S") then
                    refreshParts(nil)
                    win.go:SetEnabledState(false)
                    setStatus(meta, M.color.danger)
                    return
                end
            end
            refreshParts(win.source)
            SW:RefreshButtons()
        end)
        win.box:SetText("")
        fitBox("")
        win.box:SetFocus()
    end
    refreshParts(nil)
    SW:RefreshButtons()
end

local function showResult(rep)
    win.finished = true
    local lines = {}
    if #rep.done > 0 then lines[#lines + 1] = "Copied: " .. table.concat(rep.done, ", ") .. "." end
    if #rep.skipped > 0 then lines[#lines + 1] = "Skipped: " .. table.concat(rep.skipped, "; ") .. "." end
    setTitle(rep.undo and "Setup put back" or "Setup copied")
    win.body:SetText(table.concat(lines, "\n\n"))
    win.tabs:Hide(); win.who:Hide(); win.none:Hide(); win.holder:Hide()
    win.partsTitle:Hide()
    win.roleLabel:Hide(); win.role:Hide()
    for _, row in ipairs(win.partRows) do row:Hide() end

    if rep.reload then
        setStatus("Reload to finish - the layout, options and chat settle after one.", M.color.accent)
        win.go:SetText("RELOAD NOW")
        win.go:SetEnabledState(true)
        win.go:SetScript("OnClick", function() ReloadUI() end)
        win.later:SetText("LATER")
        win.later:Show()
    else
        setStatus("Done.", M.color.accent)
        win.go:SetText("CLOSE")
        win.go:SetEnabledState(true)
        win.go:SetScript("OnClick", function() win:Hide() end)
        win.later:Hide()
    end
    if F.Settings and F.Settings.BuildPane then pcall(F.Settings.BuildPane, F.Settings, true) end
end
SW.ShowResult = function(_, rep)
    win = win or buildWindow()
    win.mode = "copy"
    win.backTo = nil   -- (not an export from the beta-end box any more)
    win:Show(); win:Raise()
    showResult(rep)
end

local function resetView()
    win.finished = false
    win.tabs:Show(); win.partsTitle:Show()
    for _, row in ipairs(win.partRows) do row:Show() end
    win.later:Show()
    win.later:SetText("NOT NOW")
end

--- The copy window. `firstLogin` words it as a welcome.
function SW:ShowCopy(firstLogin)
    win = win or buildWindow()
    win.mode = "copy"
    win.backTo = nil   -- (not an export from the beta-end box any more)
    resetView()
    win.parts = F.Setup:DefaultParts()
    win.onPartsChanged = function() SW:RefreshButtons() end
    setTitle(firstLogin and "New character - copy your setup?" or "Copy a setup to this character")
    win.body:SetText("Copy your UI from another character: ForeverForge settings, Blizzard's layout, options, keys and chat. "
        .. "On another account? Export on that character (Core \194\187 Import & export) and paste the string here.")
    win.go:SetText("APPLY")
    win.go:SetScript("OnClick", function()
        if not win.source then return end
        local parts = chosenParts(win.source)
        local data, label = win.source, win.sourceLabel
        confirm("Copy this setup?",
            string.format("Copy %s from %s onto this character? You can undo it afterwards.", partNames(parts), label),
            "APPLY", function()
                F.Setup:Apply(data, parts, label, { done = showResult })
            end)
    end)
    SW:SetTab(#F.Setup:Characters() > 0 and "char" or "paste")
    -- A new character: its role, Skip unless one is picked.
    local roles = firstLogin and roleAlts() ~= nil
    win.roleLabel:SetShown(roles)
    win.role:SetShown(roles)
    if roles then win.role:SetValue("skip", true) end
    win:Show()
    win:Raise()
end

------------------------------------------------------------- Export mode

--- The export: this character's setup, or (`key`) another character's
--- saved one - so every character can be saved from one login (the
--- beta-end box, UI/BetaEnd.lua). `back` runs when the window closes.
function SW:ShowExport(key, back)
    win = win or buildWindow()
    win.mode = "export"
    win.backTo = nil
    resetView()
    win.tabs:Hide(); win.who:Hide(); win.none:Hide()
    win.roleLabel:Hide(); win.role:Hide()
    win.holder:Show()
    win.later:Hide()
    win.parts = F.Setup:DefaultParts()

    local full, who
    if key then
        full = F.Setup:CharacterData(key)
        for _, c in ipairs(F.Setup:Characters()) do if c.key == key then who = c.name end end
        who = who or key
    end
    if full then
        setTitle("Export " .. who .. "'s setup")
        win.body:SetText("Press Ctrl+C to copy " .. who .. "'s setup (as last saved on that character), then paste it into its own place - a Notepad tab named " .. who .. ", say. Uncheck anything you don't want to carry.")
    else
        full, who = F.Setup:Capture(), nil
        setTitle("Export your setup")
        win.body:SetText("Press Ctrl+C to copy, then on the other character open Core \194\187 Import & export (or its first-login window) and paste it. Uncheck anything you don't want to carry.")
    end
    local text = ""
    local function rebuild()
        local data = {}
        for k in pairs(chosenParts(full)) do data[k] = full[k] end
        text = next(data) and F.Setup:Encode(data, who) or ""
        win.box:SetText(text)
        fitBox(text)
        win.box:SetFocus()
        win.box:HighlightText()
        setStatus(next(data) and ("Contains: " .. partNames(chosenParts(full))) or "Check at least one part.",
            next(data) and M.color.accent or M.color.textMuted)
    end
    win.onPartsChanged = rebuild

    win.box:SetScript("OnTextChanged", function(self, userInput)
        if userInput and self:GetText() ~= text then
            self:SetText(text)
            self:HighlightText()
        end
    end)
    win.go:SetText("CLOSE")
    win.go:SetEnabledState(true)
    win.go:SetScript("OnClick", function() win:Hide() end)

    refreshParts(full)
    rebuild()
    win:Show()
    win:Raise()
    win.backTo = back
    -- Focus only takes on a shown box (rebuild's first SetFocus ran while
    -- hidden): without it Ctrl+C went to the game, not the string. Again a
    -- frame later, after the click that opened us has finished.
    local function grab()
        if win:IsShown() and win.mode == "export" then
            win.box:SetFocus()
            win.box:HighlightText()
        end
    end
    grab()
    if C_Timer and C_Timer.After then C_Timer.After(0, grab) end
end

