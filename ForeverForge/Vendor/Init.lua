--[[---------------------------------------------------------------------------
    ForeverForge - Vendor/Init.lua

    Settings changes and the /ffv slash command for the shop window, the
    supplies settings (restock list, ammo) for the Automations page, and
    the shop's "your other characters" switches (2.0).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local V = F.Vendor
local M, W = F.Media, F.Widgets

-- The shop's alt switches, account-wide like every alt setting (core's
-- Your characters page writes a change to one of them for every
-- character, whatever the settings footer says). On an older core without
-- that page they are ordinary settings.
V.ALT_SWITCHES = { "vendor.alts.recipes", "vendor.alts.restockBank", "vendor.alts.lowNote",
    "vendor.alts.amount", "vendor.alts.buyback", "vendor.alts.buyFor", "vendor.alts.usableBy",
    "vendor.alts.altAmmo" }
do
    local P = F.AltsPage
    if type(P) == "table" and type(P.ACCOUNT_WIDE) == "table" then
        for _, k in ipairs(V.ALT_SWITCHES) do
            P.ACCOUNT_WIDE[k] = true
            if type(P.DEFAULTS) == "table" then
                P.DEFAULTS[k] = V.ALT_DEFAULTS[(string.gsub(k, "^vendor%.alts%.", ""))] ~= false
            end
        end
    end
end

local loader = CreateFrame("Frame")
F.RegisterEvents(loader, "PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    -- 2.9.7: "Ask before buying ammo" back on, once per character.
    if V.ResetAmmoAsk then pcall(V.ResetAmmoAsk) end
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= "core" and moduleKey ~= nil then return end
        if path == nil or path == "vendor.window.rows" then
            V.Window:Layout()
            V.Window:Refresh()
        elseif path == "vendor.window.scale" then
            V.Window:ApplyScale()
        end
        -- The alt marks follow core's alt settings and their own switches.
        if path == nil or string.find(path, "^vendor%.alts%.") or string.find(path, "^alts%.") then
            V.AltsChanged()
        end
    end)
    -- Your alts' data, settings or alt groupings changed: the marks are
    -- worked out again (your own bags only matter for your level and
    -- professions - each bag change would otherwise redo them). Your key
    -- is read each time: at login the surname may not be in yet.
    F.Registry:On("FG_ALTS_CHANGED", function(key, section)
        local me = F.PlayerKey and F.PlayerKey()
        if key ~= nil and key == me and section ~= "level" and section ~= "profs" and section ~= "recipes"
            and section ~= "forgotten" then
            return
        end
        V.AltsChanged()
    end)
    for _, event in ipairs({ "FG_ALT_SETTINGS_CHANGED", "FG_ALT_FORGOTTEN", "FG_ALT_RENAMED", "FG_BAGS_ALTS_CHANGED" }) do
        F.Registry:On(event, function() V.AltsChanged() end)
    end
    -- ForeverForge Training saved a profession window's recipes.
    local T = _G.ForeverForgeTraining
    if type(T) == "table" and type(T.On) == "function" then
        pcall(T.On, T, "RECIPES_SAVED", function() V.AltsChanged() end)
    end
end)

----------------------------------------------------------- Restock list

-- The restock list editor: type part of a name and pick the item (from
-- your bags and the shop that's open), or drag one in from your bags; a
-- count box on each line, and the red x to take it off.
local SEARCH_H = 30

local function redrawPane()
    if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
end

local function editorHeight()
    local L = W.ListMetrics()
    local n = #V.RestockList()
    return L.topH + SEARCH_H + 8 + n * L.lineH + (L.lineH + 12) + 8
end

--- Put an item on the list (one stack of it to start with).
local function addItem(id)
    if not id then return end
    local list = V.RestockList()
    for _, e in ipairs(list) do
        if e.id == id then return end
    end
    local d = V.ItemData(id)
    list[#list + 1] = { id = id, count = d and d.stack or 20 }
    V.SetRestockList(list)
    redrawPane()
end

local function takeCursor()
    local kind, id = GetCursorInfo()
    if kind ~= "item" or not id then return false end
    ClearCursor()
    addItem(id)
    return true
end

--- Items whose names hold `text`: in your bags, and in the shop if one is
--- open. { { id, name, icon }, ... }, by name.
local function matches(text)
    local out, seen = {}, {}
    text = string.lower(text or "")
    local function consider(id)
        if not id or seen[id] then return end
        seen[id] = true
        local d = V.ItemData(id)
        if d and string.find(string.lower(d.name), text, 1, true) then
            out[#out + 1] = { id = id, name = d.name, icon = d.icon }
        end
    end
    for _, s in ipairs(V.ScanBags().stacks) do consider(s.id) end
    if V.IsOpen() then
        for i = 1, V.NumItems() do consider(V.call(GetMerchantItemID, i)) end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

local function buildEditor(parent)
    local L = W.ListMetrics()
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(editorHeight() - 8)
    local list = V.RestockList()

    local intro = M:Label(holder, #list == 0
        and "Nothing on your list yet. Add what you buy at shops: water, food, reagents, arrows..."
        or "When a shop sells these and you have fewer, it tops you up. This character only.",
        "body", L.font, M.color.textDim)
    intro:SetPoint("LEFT", holder, "TOPLEFT", 0, -L.topH / 2)

    -- Type part of a name: the items it matches drop down, click one.
    local search
    local function items()
        local text = search and search:GetText() or ""
        local found = matches(text)
        local out = {}
        if #found == 0 then
            out[1] = { header = true, text = "NOTHING IN YOUR BAGS OR THIS SHOP BY THAT NAME" }
        else
            out[1] = { header = true, text = "CLICK AN ITEM TO ADD IT" }
            for i = 1, math.min(#found, 14) do
                local e = found[i]
                out[#out + 1] = { text = e.name, icon = e.icon, fn = function() addItem(e.id) end }
            end
        end
        return out
    end
    search = W:SearchBox(holder, {
        placeholder = "Type part of an item name...",
        onChange = function(t)
            if #(t or "") < 2 then
                if W:MenuOpen(search) then W.ClosePopup() end
                return
            end
            if W:MenuOpen(search) then
                W:MenuRefresh()
            else
                W:Menu(search, items, { width = 300, maxRows = 15, autoHide = false })
            end
        end,
    })
    search:SetSize(300, SEARCH_H - 4)
    search:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -L.topH)
    local how = M:Label(holder, "Picks from your bags and the shop that's open. Or drag an item in below.",
        "body", L.font, M.color.textFaint)
    how:SetPoint("LEFT", search, "RIGHT", 10, 0)
    how:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    how:SetJustifyH("LEFT")

    -- One line per item: icon, name, "Keep [count]", remove.
    local top = L.topH + SEARCH_H + 8
    local ctrl = math.min(L.ctrlH or 20, L.lineH - 2)
    for i, e in ipairs(list) do
        local row = W:ListRow(holder, {
            index = i,
            onRemove = function()
                local now = V.RestockList()
                for j, x in ipairs(now) do
                    if x.id == e.id then table.remove(now, j) break end
                end
                V.SetRestockList(now)
                redrawPane()
            end,
            removeTip = "Take it off the list",
        })
        row:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(top + (i - 1) * L.lineH))
        row:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -(top + (i - 1) * L.lineH))

        local d = V.ItemData(e.id)
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(ctrl, ctrl)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        icon:SetTexture((d and d.icon) or "Interface\\Icons\\INV_Misc_QuestionMark")
        row:AddLeft(icon)
        local qc = d and d.quality and M.quality[d.quality] or M.color.text
        local name = M:Label(row, (d and d.name) or ("Item " .. e.id), "body", L.font, qc)
        row:AddLeft(name)

        local box = W:EditBox(row, {
            width = 64, height = ctrl, fontSize = L.font, text = tostring(e.count),
            onChange = function(t)
                local n = math.floor(tonumber(t) or 0)
                if n < 1 then return end
                local now = V.RestockList()
                for _, x in ipairs(now) do
                    if x.id == e.id then x.count = n end
                end
                V.SetRestockList(now)
            end,
        })
        box.editBox:SetNumeric(true)
        box.editBox:SetMaxLetters(5)
        row:AddRight(box)
        row:AddRight(M:Label(row, "Keep", "body", L.font, M.color.textDim), 6)

        -- The item's own tooltip; an item dropped on a line is added too.
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, e.id)
            GameTooltip:AddLine("Bought up to this many when a shop that sells it opens.", 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnReceiveDrag", takeCursor)
    end

    -- Drop an item here (or click with one on the cursor).
    local zone = F.NewFrame("Button", nil, holder)
    zone:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(top + #list * L.lineH + 4))
    zone:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -(top + #list * L.lineH + 4))
    zone:SetHeight(L.lineH + 8)
    M:CreatePanel(zone, "inset")
    zone:RegisterForClicks("LeftButtonUp")
    zone:SetScript("OnClick", takeCursor)
    zone:SetScript("OnReceiveDrag", takeCursor)
    zone:SetScript("OnEnter", function(self)
        if GetCursorInfo() == "item" then M:SetPanelBorderColor(self, M.color.accent) end
    end)
    zone:SetScript("OnLeave", function(self) M:SetPanelBorderColor(self, M.color.border) end)
    local hint = M:Label(zone, "Drop an item from your bags here to add it", "body", L.font, M.color.textFaint)
    hint:SetPoint("CENTER")
    return holder
end

--- The sell price and supplies settings, for the Automations page
--- (Core/Init.lua puts them under the shop window's).
function V.SchemaOptions()
    local O = F.Options
    return {
        -- Learned vendor prices (Core/VendorPrices.lua) are always on; the
        -- only choice is how careful to be with items not sold yet.
        O.Header("SELL PRICES", { key = "vendor.headPrices", keywords = "vendor sell price learned real seen" }),
        {
            key = "vendor.prices.margin", type = "toggle", default = false,
            name = "Count unsold items' vendor prices lower",
            desc = "Shops on Forever pay less than the game's item data says for some items. Each time you sell something, ForeverForge remembers what you were really paid, for all your characters, and uses that everywhere (tooltips, the sniper's Under vendor, bag sorting). On: items you haven't sold yet count as lower by the amount below, to be on the safe side.",
            keywords = "vendor sell price lower margin safety learned unsold sniper under vendor estimate",
        },
        {
            key = "vendor.prices.marginPct", type = "slider", default = 25, min = 5, max = 50, step = 5,
            requires = "vendor.prices.margin",
            name = "How much lower (%)",
            desc = "Recipes the game lists at 2s sell for 1s 50c: 25% lower.",
            keywords = "vendor sell price margin percent lower",
        },
        O.Header("SUPPLIES", { key = "vendor.headSupplies", keywords = "restock ammo arrows bullets supplies" }),
        {
            key = "vendor.restock.enabled", type = "toggle", default = true,
            name = "Restock",
            desc = "When a shop sells something on your list below and you have fewer than your count, buy up to it: in whole stacks, never more than you can afford or your bags can hold. Arrows and bullets on the list are only bought while \"Buy ammo at shops\" is on.",
            keywords = "restock top up refill buy reagents water food drink arrows bullets supplies vendor automatic",
        },
        {
            key = "vendor.restock.ask", type = "toggle", default = true,
            requires = "vendor.restock.enabled",
            name = "Ask before restocking",
            desc = "Once a visit, with the total cost. Off (or ALWAYS BUY on the question): buys right away and says so in chat.",
            keywords = "restock ask confirm popup question",
        },
        {
            key = "vendor.restock.editor", type = "custom", bare = true, fullWidth = true,
            requires = "vendor.restock.enabled",
            name = "Restock list",
            keywords = "restock list items count keep reagents water food add remove",
            height = function() return editorHeight() end,
            build = buildEditor,
        },
        {
            key = "vendor.ammo.enabled", type = "toggle", default = true,
            name = "Buy ammo at shops",
            desc = "The one switch for buying arrows and bullets. On: when a shop sells ammo for your bow, crossbow or gun and you carry less than a full stack for each slot of your quiver (or the stacks below, without one), it asks to top you up - counting every arrow or bullet you carry. If it has better ammo than yours it says so; old ammo can't be sold, so remove it yourself (DESTROY in your bags) or keep it. Off: ForeverForge never buys ammo by itself - not for your quiver, not from your restock list, not for your alts. Also /ffv ammo off and /ffv ammo on.",
            keywords = "ammo arrows bullets quiver ammo pouch fill switch better upgrade hunter destroy auto buy purchase automatic stop never off",
        },
        {
            key = "vendor.ammo.ask", type = "toggle", default = true,
            requires = "vendor.ammo.enabled",
            name = "Ask before buying ammo",
            desc = "On: it asks every time (BUY, NEVER BUY AMMO, NOT NOW). Off: it BUYS by itself at every shop that sells your ammo, with a line in chat. To stop buying ammo, turn off \"Buy ammo at shops\" above instead. Better ammo always asks, so you can clear out the old first.",
            keywords = "ammo quiver fill ask confirm popup auto buy",
        },
        {
            key = "vendor.ammo.stacks", type = "slider", default = 4, min = 1, max = 10, step = 1,
            requires = "vendor.ammo.enabled",
            name = "Stacks without a quiver",
            desc = "With no quiver or ammo pouch, how many full stacks of ammo to carry in your bags.",
            keywords = "ammo stacks bags no quiver pouch",
        },
        -- What your bank and your other characters have (2.0). Each part
        -- can be switched off on its own; all follow core's "Alt-aware
        -- features" switch (Core > Your characters).
        O.Header("YOUR OTHER CHARACTERS", { key = "vendor.headAlts",
            keywords = "alts alt characters bank recipes buyback amount restock" }),
        {
            key = "vendor.alts.recipes", type = "toggle", default = true,
            name = "Recipe marks for your alts",
            desc = "Recipes in our shop window get a small mark: a green book when one of your alts can learn it now, amber when an alt has the profession but not the skill yet, a grey check when every alt with that profession knows it. The header counts the recipes your alts can learn here. Reads the recipes ForeverForge Training saw on each character; an alt whose recipes it hasn't seen gets no mark.",
            keywords = "recipe recipes pattern formula plans alts alt learn knows known too low skill profession mark badge shop vendor",
        },
        {
            key = "vendor.alts.restockBank", type = "toggle", default = false,
            name = "Restock: count what's in my bank",
            desc = "The restock question says how many of each item you have in your bank, and how long ago it was read. It still buys up to your count in your bags.",
            keywords = "restock bank count stock alts already have",
        },
        {
            key = "vendor.alts.lowNote", type = "toggle", default = true,
            name = "Low ammo: say where you have more",
            desc = "The ammo question at a shop, and the low ammo and reagent lines in chat, say when your bank or one of your alts has more: \"Your bank has 1,000 Jagged Arrow (read 3 days ago).\" The ammo question names an alt only when the ammo costs 1 gold or more.",
            keywords = "ammo arrows bullets reagents low bank alts stock more",
        },
        {
            key = "vendor.alts.amount", type = "toggle", default = true,
            name = "AMOUNT: what you and your alts have",
            desc = "The AMOUNT window shows how many you have in your bags and bank, then which alt has the most: \"Brandy Mae has 60 (bank, 3d)\".",
            keywords = "amount quantity stock bank alts have count",
        },
        {
            key = "vendor.alts.buyback", type = "toggle", default = true,
            name = "Buyback: mark what an alt wanted",
            desc = "Things you sold that one of your alts could use get a dot on the Buyback tab, and a line in chat right after you sell one: set aside for them in your bags, bought for them, an upgrade, a quest item or recipe of theirs, something for the alt you gave the Disenchanter role, or a rep turn-in they still need. Ammo, class reagents, and food, drink, potions or bandages for their level count only when set aside for them or bought for them.",
            keywords = "buyback sold sell alts wanted dot mark upgrade",
        },
        {
            key = "vendor.alts.buyFor", type = "toggle", default = true,
            name = "AMOUNT: buy for an alt",
            desc = "The AMOUNT window gets a FOR button: click it to buy for your focus alt instead of you. What you buy that way is set aside for that alt in your bags, ready to mail. Shows only while ForeverForge Bags sets shop purchases aside.",
            keywords = "amount buy for alt focus purchase mail set aside",
        },
        {
            key = "vendor.alts.usableBy", type = "toggle", default = true,
            name = "Usable only: your alts too",
            desc = "The USABLE ONLY button also steps through your focus alt and all your characters: it shows what that alt (or any of them) can use or learn. Unknown counts as no.",
            keywords = "usable only filter alt focus any character gear recipe learn",
        },
        {
            key = "vendor.alts.altAmmo", type = "toggle", default = true,
            name = "Ammo for your focus alt",
            desc = "When a shop sells ammo your focus alt's bow or gun takes and that alt had under 1,000 at its last read, it asks once a visit: \"Brandy Mae (Hunter 22) has 180 arrows - buy 800 for them?\" Never the ammo you use yourself. Mail it to them afterwards.",
            keywords = "ammo arrows bullets alt focus hunter low buy mail",
        },
    }
end

------------------------------------------------------------------- Slash

SLASH_FOREVERFORGEVENDOR1 = "/ffvendor"
SLASH_FOREVERFORGEVENDOR2 = "/ffv"

SlashCmdList["FOREVERFORGEVENDOR"] = function(msg)
    msg = string.lower(string.gsub(msg or "", "^%s*(.-)%s*$", "%1"))
    if msg == "blizzard" or msg == "wow" then
        if V.IsOpen() then V.Window:UseBlizzard() else V.Window.Remember("blizzard") end
    elseif msg == "show" or msg == "ours" then
        if V.IsOpen() then V.Window:UseOurs() else V.Say("talk to a merchant first.") end
    elseif msg == "reset" then
        V.Window:ResetPosition()
        V.Say("shop window moved back to the top left.")
    elseif msg == "ammo off" or msg == "noammo" or msg == "ammo never" then
        -- The one switch for every automatic ammo buy (2.9.7).
        V.SetAmmoOn(false)
    elseif msg == "ammo on" then
        V.SetAmmoOn(true)
    elseif msg == "restock" or msg == "ammo" then
        -- Ask about restocking and ammo again, at the open shop.
        V.CheckSuppliesNow()
    elseif msg == "prices" then
        -- The sell prices learned from the buyback list, and the latest
        -- ones the game's item data gets wrong.
        local VP = F.VendorPrices
        local n, differ = VP.Count()
        V.Say(string.format("%d vendor price%s learned from your sales, %d different from the game's item data.",
            n, n == 1 and "" or "s", differ))
        for i, d in ipairs(VP.Differences()) do
            if i > 10 then break end
            local name = select(2, V.call(C_Item and C_Item.GetItemInfo, d.id)) or ("item " .. d.id)
            V.Say(string.format("  %s: %s (the game says %s)", name, V.MoneyPlain(d.p), V.MoneyPlain(d.c)))
        end
    else
        F.Settings:Show("core", "autoQuest")
    end
end
