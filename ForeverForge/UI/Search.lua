--[[---------------------------------------------------------------------------
    ForeverForge - UI/Search.lua

    Search covers two sources at once: the live schemas of every loaded
    module, and the static manifest for everything else. That second source is
    what lets a search for "vendor" tell you the setting exists in the Auction
    module rather than silently finding nothing.

    Results carry their breadcrumb so people learn where a setting lives
    instead of only teleporting to it.

    With alt-aware features on, the list ends with one more row: 'Find
    "linen" on your characters »', which opens the Characters window's
    FIND on that text (plan SRCH-02).

    Words about buying ("vendor", "meat", "arrows"...) or a name a known
    shop sells add a 'Where to buy "meat" »' row (2.9.0): it opens the
    shop finder (UI/ShopFinder.lua) on that text.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local Search = {}
F.Search = Search

local unpackColor = M.unpackColor
local MAX_RESULTS = 8

local results = {}

--------------------------------------------------------------------- Indexing

local function indexLive()
    local out = {}
    for key, info in F.Registry:Iterate() do
        for _, category in ipairs(info.schema or {}) do
            -- Rows the SIMPLE view leaves out are still found, marked.
            local hidden = F.Settings and F.Settings.HiddenRows and F.Settings:HiddenRows(category)
            for _, option in ipairs(category.options or {}) do
                if option.name then
                    local advanced = hidden and hidden[option] and true or false
                    out[#out + 1] = {
                        name = option.name,
                        haystack = string.lower(
                            (option.name or "") .. " " ..
                            (option.desc or "") .. " " ..
                            (option.keywords or "") .. " " ..
                            (category.name or "")),
                        path = info.name .. " \194\187 " .. category.name .. (advanced and "  (advanced)" or ""),
                        moduleKey = key,
                        moduleName = info.name,
                        categoryKey = category.key,
                        advanced = advanced,
                        installed = true,
                    }
                end
            end
        end
    end
    return out
end

local function indexManifest()
    local out = {}
    for _, feature in ipairs(F.Manifest:Features()) do
        -- Only for modules that are NOT loaded; loaded ones are covered live
        -- and with real option keys.
        if not F.Registry:Get(feature.moduleKey) then
            out[#out + 1] = {
                name = feature.name,
                haystack = string.lower(feature.name .. " " .. feature.keywords .. " " .. feature.path),
                path = feature.path,
                moduleKey = feature.moduleKey,
                moduleName = feature.moduleName,
                addonName = feature.addonName,
                blurb = feature.blurb,
                installed = false,
            }
        end
    end
    return out
end

function Search:Query(text)
    text = string.lower(string.gsub(text or "", "^%s*(.-)%s*$", "%1"))
    if text == "" or #text < 2 then return {} end

    local hits = {}
    local function scan(list)
        for _, entry in ipairs(list) do
            if string.find(entry.haystack, text, 1, true) then
                -- Name matches sort above keyword-only matches.
                entry.rank = string.find(string.lower(entry.name), text, 1, true) and 1 or 2
                hits[#hits + 1] = entry
            end
        end
    end

    scan(indexLive())
    scan(indexManifest())

    table.sort(hits, function(a, b)
        if a.installed ~= b.installed then return a.installed end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.name < b.name
    end)

    local trimmed = {}
    local room = MAX_RESULTS
    local shop = Search.ShopRow(text)
    local find = Search.FindRow(text)
    if shop then room = room - 1 end
    if find then room = room - 1 end
    for i = 1, math.min(#hits, room) do trimmed[i] = hits[i] end
    if shop then trimmed[#trimmed + 1] = shop end
    if find then trimmed[#trimmed + 1] = find end
    return trimmed
end

-- Words that mean "where do I buy it" (Where to buy, UI/ShopFinder.lua,
-- 2.9.0); the first five only open the window, the rest also search it.
local SHOP_WORDS = { "where to buy", "vendor", "shop", "merchant", "buy",
    "pet food", "meat", "fish", "bread", "cheese", "fruit", "fungus", "mushroom",
    "arrow", "bullet", "ammo", "food", "drink", "water" }
local SHOP_PLAIN = 5

--- The 'Where to buy "meat" »' row (opens the shop finder on that text),
--- or nil: only for words about buying, or a name a known shop sells.
function Search.ShopRow(text)
    local SF, S = F.ShopFinder, F.Shops
    if type(text) ~= "string" or #text < 2 or not (SF and SF.Open) then return nil end
    local l = string.lower(text)
    local hit, plain = false, false
    for i, w in ipairs(SHOP_WORDS) do
        if string.find(l, w, 1, true) or (#l >= 3 and w:sub(1, #l) == l) then
            hit = true
            if i <= SHOP_PLAIN then plain = true end
            break
        end
    end
    if not hit and S and S.Search then
        local ok, list = pcall(S.Search, text, 1)
        hit = ok and type(list) == "table" and #list > 0
    end
    if not hit then return nil end
    return {
        name = plain and "Where to buy: vendor & shop finder \194\187" or ("Where to buy \"" .. text .. "\" \194\187"),
        path = "Where to buy (Core \194\187 Automations)",
        installed = true, shop = plain and "" or text,
    }
end

--- The 'Find "linen" on your characters »' row, or nil (alt-aware
--- features or FIND off, or too short).
function Search.FindRow(text)
    local AF = F.AltsFind
    if type(text) ~= "string" or #text < 2 or not (AF and AF.On and AF.Open) then return nil end
    local ok, on = pcall(AF.On, AF, "find")
    if not (ok and on) then return nil end
    return {
        name = "Find \"" .. text .. "\" on your characters \194\187",
        path = "Characters window \194\187 FIND",
        installed = true, find = text,
    }
end

----------------------------------------------------------------- Results panel

local panel

local function ensurePanel()
    if panel then return panel end

    panel = F.NewFrame("Frame", "ForeverForgeSearchResults", UIParent)
    panel:SetFrameStrata("FULLSCREEN_DIALOG")
    panel:SetToplevel(true)
    panel:Hide()
    -- A drop-down list under the search box: ForeverForge's window with an
    -- accent edge, or Blizzard's menu background.
    M:CreatePanel(panel, "menu")
    panel.rows = {}

    panel.hintLeft = M:Label(panel, "ENTER  JUMP", "mono", 9, M.color.textFaint)
    panel.hintRight = M:Label(panel, "ESC  CLOSE", "mono", 9, M.color.textFaint)

    return panel
end

local function ensureRow(i)
    local p = ensurePanel()
    if p.rows[i] then return p.rows[i] end

    local row = F.NewFrame("Button", nil, p)
    row:SetHeight(42)

    local hl = row:CreateTexture(nil, "BACKGROUND")
    hl:SetTexture(M.texture.blank)
    hl:SetAllPoints(row)
    hl:SetVertexColor(unpackColor(M.color.blueSoft))
    M:RowHighlight(hl)
    hl:Hide()
    row.highlight = hl

    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetTexture(M.texture.blank)
    row.mark:SetWidth(3)
    row.mark:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -6)
    row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 6)

    row.title = M:Label(row, "", "body", 14, M.color.text)
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 19, -7)
    row.title:SetJustifyH("LEFT")

    row.path = M:Label(row, "", "body", 11, M.rgb("5A7C8C"))
    row.path:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.path:SetJustifyH("LEFT")

    row.tag = M:Label(row, "", "mono", 9, M.color.textFaint)
    row.tag:SetPoint("RIGHT", row, "RIGHT", -10, 0)

    row:SetScript("OnEnter", function(self) hl:Show() end)
    row:SetScript("OnLeave", function(self) hl:Hide() end)

    p.rows[i] = row
    return row
end

function Search:Close()
    if panel then panel:Hide() end
end

function Search:OnQueryChanged(text)
    results = self:Query(text)

    local settings = F.Settings
    if settings.search then
        settings.search:SetHint(#results > 0 and (#results .. " RESULTS") or "")
    end

    if #results == 0 then
        self:Close()
        return
    end

    local p = ensurePanel()
    for _, row in ipairs(p.rows) do row:Hide() end

    local width = 404
    local y = -6

    for i, entry in ipairs(results) do
        local row = ensureRow(i)
        row:SetWidth(width - 12)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", p, "TOPLEFT", 6, y)

        row.title:SetText(entry.name)
        row.path:SetText(entry.path)

        if entry.installed then
            row.mark:SetVertexColor(unpackColor(M.color.blue))
            row.title:SetTextColor(unpackColor(M.rgb("EDF5FA")))
            row.tag:SetText("")
        else
            row.mark:SetVertexColor(unpackColor(M.rgb("5C4520")))
            row.title:SetTextColor(unpackColor(M.rgb("7F8E96")))
            row.tag:SetText("NOT INSTALLED")
            row.tag:SetTextColor(unpackColor(M.rgb("E0BE78")))
        end

        row:SetScript("OnClick", function() Search:Activate(entry) end)
        row:Show()
        y = y - 42
    end

    p.hintLeft:ClearAllPoints()
    p.hintLeft:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 8)
    p.hintRight:ClearAllPoints()
    p.hintRight:SetPoint("BOTTOMLEFT", p.hintLeft, "BOTTOMRIGHT", 14, 0)

    p:SetSize(width, 6 + (#results * 42) + 26)
    -- The list is UIParent's; it takes the settings window's scale.
    local scale = settings.search:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if math.abs((p:GetScale() or 1) - scale) > 0.001 then p:SetScale(scale) end
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", settings.search, "BOTTOMLEFT", 0, -6)
    p:Show()
end

function Search:ActivateFirst()
    if results[1] then self:Activate(results[1]) end
end

function Search:Activate(entry)
    self:Close()
    if entry.shop then
        if F.Settings and F.Settings.search then F.Settings.search:SetText("") end
        local SF = F.ShopFinder
        if SF and SF.Open then SF:Open(entry.shop) end
        return
    end
    if entry.find then
        if F.Settings and F.Settings.search then F.Settings.search:SetText("") end
        local AF = F.AltsFind
        if AF and AF.Open then AF:Open("find", entry.find) end
        return
    end
    if entry.installed then
        -- A tip found by search is on the ALL tab of Tips & shortcuts.
        if entry.moduleKey == "core" and entry.categoryKey == "tips" and F.Tips
            and entry.name ~= "Pinned tips" then
            local s = F.Config:GetStore("core")
            if s then s:Set("tips.view", "all") end
        end
        -- A row SIMPLE leaves out: show everything, so it is there.
        if entry.advanced then F.Config:SetSettingsView("all") end
        F.Settings:SelectModule(entry.moduleKey, entry.categoryKey)
        if F.Settings.search then F.Settings.search:SetText("") end
    else
        self:ShowNotInstalled(entry)
    end
end

---------------------------------------------------------- Not-installed popup

local popup

local function ensureNotInstalled()
    if popup then return popup end

    popup = F.NewFrame("Frame", "ForeverForgeMissingModule", UIParent)
    popup:SetSize(470, 330)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetToplevel(true)
    popup:EnableMouse(true)
    popup:Hide()
    if M:IsBlizzard() then
        M:CreatePanel(popup, "dialog")
    else
        M:CreatePanel(popup, "window")
        M:SetPanelBorderColor(popup, M.color.accent)
    end

    popup.heading = M:Label(popup, "MODULE NOT INSTALLED", "display", 13, M.color.text)
    popup.heading:SetPoint("TOPLEFT", popup, "TOPLEFT", 24, -22)

    popup.sub = M:Label(popup, "That setting lives in a module you don't have yet.", "body", 13, M.color.textMuted)
    popup.sub:SetPoint("TOPLEFT", popup.heading, "BOTTOMLEFT", 0, -6)

    -- feature box
    local box = F.NewFrame("Frame", nil, popup)
    box:SetPoint("TOPLEFT", popup, "TOPLEFT", 24, -74)
    box:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -24, -74)
    box:SetHeight(62)
    M:CreatePanel(box, "inset")
    popup.box = box

    local accentBar = box:CreateTexture(nil, "ARTWORK")
    accentBar:SetTexture(M.texture.blank)
    accentBar:SetWidth(2)
    accentBar:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    accentBar:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
    accentBar:SetVertexColor(unpackColor(M.color.blue))

    popup.featureName = M:Label(box, "", "body", 15, M.rgb("EDF5FA"))
    popup.featureName:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -12)

    popup.featurePath = M:Label(box, "", "body", 12, M.color.textDim)
    popup.featurePath:SetPoint("TOPLEFT", popup.featureName, "BOTTOMLEFT", 0, -5)

    -- provider
    popup.providedBy = M:Label(popup, "PROVIDED BY", "display", 9, M.color.textFaint)
    popup.providedBy:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -16)

    local provider = F.NewFrame("Frame", nil, popup)
    provider:SetPoint("TOPLEFT", popup.providedBy, "BOTTOMLEFT", 0, -8)
    provider:SetPoint("RIGHT", popup, "RIGHT", -24, 0)
    provider:SetHeight(46)
    M:CreatePanel(provider, "inset")
    if not M:IsBlizzard() then
        -- ForeverForge's blue-tinted box; Blizzard's stays a plain inset.
        M:SetPanelFillColor(provider, { 0.44, 0.71, 0.91, 0.07 })
        M:SetPanelBorderColor(provider, M.rgb("6FB4E8", 0.28))
    end

    popup.moduleName = M:Label(provider, "", "body", 15, M.rgb("DCEAF4"))
    popup.moduleName:SetPoint("TOPLEFT", provider, "TOPLEFT", 14, -8)

    popup.moduleBlurb = M:Label(provider, "", "body", 11, M.color.textDim)
    popup.moduleBlurb:SetPoint("TOPLEFT", popup.moduleName, "BOTTOMLEFT", 0, -3)

    -- copyable name: addons cannot open a browser
    popup.copyHint = M:Label(popup, "Search this name on CurseForge. Press Ctrl-C to copy.", "body", 11, M.rgb("5A7C8C"))
    popup.copyHint:SetPoint("TOPLEFT", provider, "BOTTOMLEFT", 0, -14)

    local copyFrame = F.NewFrame("Frame", nil, popup)
    copyFrame:SetPoint("TOPLEFT", popup.copyHint, "BOTTOMLEFT", 0, -7)
    copyFrame:SetPoint("RIGHT", popup, "RIGHT", -24, 0)
    copyFrame:SetHeight(32)
    -- Blizzard: the game's input box border.
    if not W.InputArt(copyFrame) then M:CreatePanel(copyFrame, "inset") end

    local edit = F.NewFrame("EditBox", nil, copyFrame)
    edit:SetPoint("LEFT", copyFrame, "LEFT", 12, 0)
    edit:SetPoint("RIGHT", copyFrame, "RIGHT", -12, 0)
    edit:SetHeight(20)
    edit:SetAutoFocus(false)
    M:ApplyFont(edit, "mono", 12)
    edit:SetTextColor(unpackColor(M.color.valueText))
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- Keep the text intact no matter what is typed.
    edit:SetScript("OnTextChanged", function(self)
        if self:GetText() ~= (popup.copyText or "") then
            self:SetText(popup.copyText or "")
            self:HighlightText()
        end
    end)
    popup.copyBox = edit

    local ok = W:Button(popup, "GOT IT", "primary", 96, 30)
    ok:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -24, 20)
    ok:SetScript("OnClick", function() popup:Hide() end)

    local close = W:CloseButton(popup)
    close:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() popup:Hide() end)
    -- Blizzard: the dialog frame's metal is drawn above the content, and
    -- its corner reaches the close button; keep the button on top.
    local border = popup.fgBlizzardBorder
    if border then
        local function relevel() close:SetFrameLevel(border:GetFrameLevel() + 2) end
        relevel()
        popup:HookScript("OnShow", relevel)
    end

    return popup
end

function Search:ShowNotInstalled(entry)
    local p = ensureNotInstalled()
    p.featureName:SetText(entry.name)
    p.featurePath:SetText(entry.path)
    p.moduleName:SetText((entry.moduleName or "") .. " module")
    p.moduleBlurb:SetText(entry.blurb or "")

    p.copyText = entry.addonName or ("ForeverForge_" .. (entry.moduleKey or ""))
    p.copyBox:SetText(p.copyText)
    p.copyBox:HighlightText()

    -- The settings window's scale (it opens from its search).
    F.Scale.FollowSettings(p, { inPlace = false })   -- now and live (general.scale)
    p:ClearAllPoints()
    p:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    p:Show()
    p.copyBox:SetFocus()
end
