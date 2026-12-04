--[[---------------------------------------------------------------------------
    ForeverForge - UI/Transfer.lua

    Core » Import & export: copy settings from another character, share them
    as a string, and undo the last import.

    Every import picks either all settings or one addon. One addon replaces
    that addon's settings and nothing else, so pulling in a friend's bag
    layout never touches your quest or skill settings. Imports always land on
    this character only, whatever the footer's save scope says.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local Transfer = {}
F.Transfer = Transfer

local unpackColor = M.unpackColor

local state = { source = nil, sourceModule = nil, exportModule = nil }

------------------------------------------------------------------ Helpers

local function moduleName(key)
    local info = F.Registry:Get(key)
    if info then return info.name end
    local m = F.Manifest:Get(key)
    return m and m.name or key
end

local function namesOf(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = moduleName(k) end
    return table.concat(out, ", ")
end

--- Dropdown items: "All settings", then one per module key given.
local function whatItems(keys, current, allLabel)
    local items = {
        { key = false, name = allLabel or "All settings", selected = (current == nil) },
    }
    local sorted = {}
    for _, k in ipairs(keys) do sorted[#sorted + 1] = k end
    table.sort(sorted, function(a, b) return moduleName(a) < moduleName(b) end)
    for _, k in ipairs(sorted) do
        items[#items + 1] = {
            key = k, name = moduleName(k), selected = (current == k),
            meta = F.Registry:Get(k) and "" or "NOT INSTALLED",
        }
    end
    return items
end

local function registeredKeys()
    local out = {}
    for k in F.Registry:Iterate() do out[#out + 1] = k end
    return out
end

local function redrawPane()
    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
end

--- Ask first, in the suite's own dialog (W:Confirm). `owner` is the window
--- it is asked from (the dialog takes its scale); default the settings'.
local function confirm(title, text, yesText, action, owner)
    W:Confirm(text, action, nil, { title = title, yesText = yesText, owner = owner })
end

local function describeTarget(moduleKey)
    if moduleKey then
        return "your " .. moduleName(moduleKey) .. " settings. Everything else stays as it is"
    end
    return "ALL your ForeverForge settings on this character"
end

--- The import itself, shared by both routes. `label` names the source.
local function runImport(data, moduleKey, label)
    local keys = F.Config:Import(data, moduleKey, label)
    redrawPane()
    F.Print(string.format("imported %s from %s. Undo it under Core \194\187 Import & export.",
        moduleKey and moduleName(moduleKey) or "all settings", label))
    return keys
end

----------------------------------------------------------- Text window

-- One window for both directions. Export shows a string already selected;
-- import takes a paste and says what is in it before anything happens.

local win
local pos   -- where it was dragged to this session

local function buildWindow()
    -- The suite's window shell (W:Window): the title and the close X in its
    -- title bar, dragged anywhere, Escape closes it. Opened from the
    -- settings window, it takes that window's scale - now and live (core
    -- general.scale).
    local f = W:Window({
        name = "ForeverForgeTransfer",
        width = 600, height = 400,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 60 },
        getPos = function() return pos end,
        setPos = function(p) pos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings" },
        onHide = function(self) if self.box then self.box:ClearFocus() end end,
    })
    -- Everything below starts under the title bar (the old layout's
    -- offsets, moved down when the bar is taller than 28).
    local top = f:ContentTop()
    local dy = math.max(0, top - 28)

    f.body = M:Label(f, "", "body", 12, M:IsBlizzard() and M.color.textMuted or M.color.textDim)
    f.body:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(top + 10))
    f.body:SetWidth(540)
    f.body:SetJustifyH("LEFT")

    local holder = F.NewFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(76 + dy))
    holder:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 70)
    M:CreatePanel(holder, "inset")
    f.holder = holder

    local scroll = F.NewFrame("ScrollFrame", nil, holder)
    scroll:SetPoint("TOPLEFT", holder, "TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -10, 8)

    local box = F.NewFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetWidth(540)
    box:SetHeight(200)
    M:ApplyFont(box, "mono", 11)
    box:SetTextColor(unpackColor(M:IsBlizzard() and M.color.inputText or M.rgb("A8F3F0")))
    -- Explicit limits: on this client the default refuses long text.
    pcall(box.SetMaxBytes, box, 400000)
    pcall(box.SetMaxLetters, box, 400000)
    scroll:SetScrollChild(box)
    f.box = box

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

    f.status = M:Label(f, "", "body", 12, M.color.textMuted)
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 26)
    f.status:SetWidth(270)
    f.status:SetJustifyH("LEFT")

    f.go = W:Button(f, "IMPORT", "primary", 100, 30)
    f.go:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)

    f.what = W:Dropdown(f, {
        width = 170, height = 30, listWidth = 220,
        header = "IMPORT WHICH",
        items = function() return whatItems(f.keys or {}, f.module, "All in this string") end,
        onSelect = function(item)
            f.module = item.key or nil
            f.what:SetSelected(item.name)
        end,
    })
    f.what:SetPoint("RIGHT", f.go, "LEFT", -8, 0)

    return f
end

local function fitBox(text)
    local lines = math.ceil(#text / 80) + 2
    win.box:SetHeight(math.max(win.holder:GetHeight() - 16, lines * 13))
end

--- The window's title, in its title bar. (It follows the settings window's
--- scale on its own: W:Window's scale.)
local function prepare(title)
    win:SetTitle(title)
end

function Transfer:ShowExport(moduleKey)
    win = win or buildWindow()
    local data = F.Config:ExportData(moduleKey)
    local text = F.Serialize.Share(data, {
        who = F.CharacterName() or "?",
        ver = F.VERSION,
        what = moduleKey or "all",
    })
    local keys = {}
    for k in pairs(data) do keys[#keys + 1] = k end
    table.sort(keys)

    prepare("Export " .. (moduleKey and moduleName(moduleKey) or "all settings"))
    win.body:SetText("Press Ctrl+C to copy, then paste it wherever you're sharing it. Positions of windows and bars are not included.")
    win.status:SetText(#keys > 0 and ("Contains: " .. namesOf(keys)) or "Nothing changed from the defaults - there's nothing to share yet.")
    win.status:SetTextColor(unpackColor(M.color.textMuted))
    win.what:Hide()
    win.go:Hide()

    win.box:SetScript("OnTextChanged", function(self, userInput)
        -- Read-only in practice: typing puts the string back.
        if userInput and self:GetText() ~= text then
            self:SetText(text)
            self:HighlightText()
        end
    end)
    win.box:SetText(text)
    fitBox(text)
    win:Show()
    win:Raise()
    win.box:SetFocus()
    win.box:HighlightText()
    -- Again a frame later, after the click that opened us has finished, so
    -- Ctrl+C copies the string instead of reaching the game.
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if win:IsShown() then
                win.box:SetFocus()
                win.box:HighlightText()
            end
        end)
    end
end

function Transfer:ShowImport()
    win = win or buildWindow()
    prepare("Import settings")
    win.body:SetText("Paste a ForeverForge settings string below (Ctrl+V). You'll see what's in it before anything changes.")
    win.what:Show()
    win.go:Show()
    win.data, win.meta, win.keys, win.module = nil, nil, nil, nil

    local function refresh(text)
        local data, meta = F.Serialize.Decode(text)
        win.data, win.meta, win.module = nil, nil, nil
        -- A whole setup (2.9.6): its parts (suite, layout, keys, chat...)
        -- aren't addons - importing them as such reset every addon. Only
        -- its ForeverForge settings import here.
        local wholeSetup = data and meta and meta.kind == "setup"
        if wholeSetup then
            data = type(data.suite) == "table" and next(data.suite) and data.suite or nil
            if not data then
                meta = "That's a whole setup with no ForeverForge settings in it. Use COPY TO THIS CHARACTER... > PASTE A STRING (Core \194\187 Import & export) instead."
            end
        end
        if not data then
            win.keys = {}
            win.status:SetText(text:match("%S") and meta or "Waiting for a paste.")
            win.status:SetTextColor(unpackColor(text:match("%S") and M.color.danger or M.color.textMuted))
            win.go:SetEnabledState(false)
            win.what:SetEnabledState(false)
            win.what:SetSelected("All in this string")
            return
        end
        win.data, win.meta = data, meta
        win.keys = {}
        for k in pairs(data) do win.keys[#win.keys + 1] = k end
        table.sort(win.keys)
        -- A string made from one addon imports that addon by default.
        if #win.keys == 1 then win.module = win.keys[1] end
        win.what:SetSelected(win.module and moduleName(win.module) or "All in this string")
        win.status:SetText(string.format("From %s: %s", meta.who or "someone", namesOf(win.keys))
            .. (wholeSetup and ". A whole setup: only its ForeverForge settings import here - for the layout, keys and chat too, use COPY TO THIS CHARACTER..." or ""))
        win.status:SetTextColor(unpackColor(M.color.accent))
        win.go:SetEnabledState(true)
        win.what:SetEnabledState(true)
    end

    win.box:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        refresh(text)
        fitBox(text)
    end)

    win.go:SetScript("OnClick", function()
        if not win.data then return end
        local data, module = win.data, win.module
        local label = (win.meta and win.meta.who) and ("a string from " .. win.meta.who) or "a pasted string"
        confirm("Import these settings?",
            string.format("Replace %s with the settings from %s?", describeTarget(module), label), "IMPORT", function()
                runImport(data, module, label)
                win:Hide()
            end, win)
    end)

    win.box:SetText("")
    refresh("")
    fitBox("")
    win:Show()
    win:Raise()
    win.box:SetFocus()
end

------------------------------------------------------------------ Panel

local CARD_GAP = 12
local SETUP_H, CHAR_H, SHARE_H, UNDO_H = 112, 132, 112, 64

function Transfer:PanelHeight()
    return SETUP_H + CARD_GAP + CHAR_H + CARD_GAP + SHARE_H
        + (F.Setup:CanUndo() and (CARD_GAP + UNDO_H) or 0)
        + (F.Config:CanUndo() and (CARD_GAP + UNDO_H) or 0) + 16
end

local function card(parent, height, title, text)
    local c = F.NewFrame("Frame", nil, parent)
    c:SetHeight(height)
    M:CreatePanel(c, "flat")
    local t = M:Label(c, title, "display", 12, M.color.text)
    t:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -12)
    local d = M:Label(c, text, "body", 12, M.color.textDim)
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -5)
    d:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    d:SetJustifyH("LEFT")
    return c
end

local function buildCharacterCard(holder)
    local c = card(holder, CHAR_H, "COPY ADDON SETTINGS FROM A CHARACTER",
        "Pick a character, then all its settings or just one addon's. Only what you pick is replaced. A character appears here once it has logged in with this version.")

    local chars = F.Config:Characters()
    local byKey = {}
    for _, ch in ipairs(chars) do byKey[ch.key] = ch end
    if state.source and not byKey[state.source] then state.source, state.sourceModule = nil, nil end

    if #chars == 0 then
        local none = M:Label(c, "No other characters yet.", "body", 13, M.color.textFaint)
        none:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 14, 20)
        return c
    end

    local who, what, go
    who = W:Dropdown(c, {
        width = 250, height = 30, listWidth = 300,
        header = "CHARACTERS",
        placeholder = "Pick a character",
        items = function()
            local items = {}
            for _, ch in ipairs(chars) do
                items[#items + 1] = {
                    key = ch.key, name = ch.key, selected = (ch.key == state.source),
                    meta = (ch.seen > 0 and date) and date("%d %b", ch.seen) or "",
                }
            end
            return items
        end,
        onSelect = function(item)
            state.source, state.sourceModule = item.key, nil
            redrawPane()
        end,
    })
    who:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 14, 14)
    if state.source then who:SetSelected(state.source) end

    local src = state.source and byKey[state.source]
    what = W:Dropdown(c, {
        width = 170, height = 30, listWidth = 220,
        header = "COPY WHICH",
        items = function() return whatItems(src and src.modules or {}, state.sourceModule) end,
        onSelect = function(item)
            state.sourceModule = item.key or nil
            what:SetSelected(item.name)
        end,
    })
    what:SetPoint("LEFT", who, "RIGHT", 8, 0)
    what:SetSelected(state.sourceModule and moduleName(state.sourceModule) or "All settings")

    go = W:Button(c, "COPY", "primary", 90, 30)
    go:SetPoint("LEFT", what, "RIGHT", 8, 0)
    go:SetScript("OnClick", function()
        if not state.source then return end
        local source, module = state.source, state.sourceModule
        confirm("Copy these settings?",
            string.format("Replace %s with %s's?", describeTarget(module), source), "COPY", function()
                local data = F.Config:CharacterData(source)
                if data then runImport(data, module, source) end
            end)
    end)

    if not src then
        what:SetEnabledState(false)
        go:SetEnabledState(false)
    end
    return c
end

local function buildShareCard(holder)
    local c = card(holder, SHARE_H, "SHARE AS TEXT",
        "Export makes a string anyone can paste into Import. It holds settings only - no character names beyond yours, no positions.")

    local what
    what = W:Dropdown(c, {
        width = 200, height = 30, listWidth = 220,
        header = "EXPORT WHICH",
        items = function() return whatItems(registeredKeys(), state.exportModule) end,
        onSelect = function(item)
            state.exportModule = item.key or nil
            what:SetSelected(item.name)
        end,
    })
    what:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 14, 14)
    what:SetSelected(state.exportModule and moduleName(state.exportModule) or "All settings")

    local export = W:Button(c, "EXPORT", "ghost", 100, 30)
    export:SetPoint("LEFT", what, "RIGHT", 8, 0)
    export:SetScript("OnClick", function() Transfer:ShowExport(state.exportModule) end)

    local import = W:Button(c, "IMPORT...", "primary", 110, 30)
    import:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -14, 14)
    import:SetScript("OnClick", function() Transfer:ShowImport() end)
    return c
end

local function buildUndoCard(holder)
    local info = F.Config:UndoInfo()
    local modules = {}
    for m in pairs(info.modules or {}) do modules[#modules + 1] = m end
    table.sort(modules)

    local when = (date and info.stamp) and date("%d %b %H:%M", info.stamp) or ""
    local c = card(holder, UNDO_H, "LAST IMPORT",
        string.format("%s from %s: %s", when, tostring(info.label or "?"), namesOf(modules)))

    local undo = W:Button(c, "UNDO", "danger", 90, 28)
    undo:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    undo:SetScript("OnClick", function()
        confirm("Undo the import?", "Put back the settings you had before that import?", "UNDO", function()
            F.Config:Undo()
            F.Print("last import undone.")
            redrawPane()
        end)
    end)
    return c
end

local function buildSetupCard(holder)
    local c = card(holder, SETUP_H, "CARRY YOUR WHOLE SETUP",
        "Everything at once: ForeverForge settings plus Blizzard's layout, game options, keybindings, chat windows and, if you check them, macros. Works across accounts with a string.")

    local copy = W:Button(c, "COPY TO THIS CHARACTER...", "primary", 220, 30)
    copy:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 14, 14)
    copy:SetScript("OnClick", function() F.SetupWindow:ShowCopy(false) end)

    local export = W:Button(c, "EXPORT MY SETUP...", "ghost", 180, 30)
    export:SetPoint("LEFT", copy, "RIGHT", 8, 0)
    export:SetScript("OnClick", function() F.SetupWindow:ShowExport() end)
    return c
end

local function buildSetupUndoCard(holder)
    local info = F.Setup:UndoInfo()
    local parts = {}
    for _, p in ipairs(F.Setup.PARTS) do
        if info.data and info.data[p.key] ~= nil then parts[#parts + 1] = p.name end
    end
    local when = (date and info.stamp) and date("%d %b %H:%M", info.stamp) or ""
    local c = card(holder, UNDO_H, "LAST SETUP COPY",
        string.format("%s from %s: %s", when, tostring(info.label or "?"), table.concat(parts, ", ")))

    local undo = W:Button(c, "UNDO", "danger", 90, 28)
    undo:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    undo:SetScript("OnClick", function()
        confirm("Undo the setup copy?", "Put back the setup this character had before that copy? Added macros stay.", "UNDO", function()
            F.Setup:Undo(function(rep) F.SetupWindow:ShowResult(rep) end)
            redrawPane()
        end)
    end)
    return c
end

function Transfer:BuildPanel(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(self:PanelHeight() - 16)

    local y = 0
    local cards = { buildSetupCard(holder) }
    if F.Setup:CanUndo() then cards[#cards + 1] = buildSetupUndoCard(holder) end
    cards[#cards + 1] = buildCharacterCard(holder)
    cards[#cards + 1] = buildShareCard(holder)
    if F.Config:CanUndo() then cards[#cards + 1] = buildUndoCard(holder) end

    for _, c in ipairs(cards) do
        c:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
        c:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
        y = y - c:GetHeight() - CARD_GAP
    end
    return holder
end
