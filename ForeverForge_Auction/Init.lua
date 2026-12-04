--[[---------------------------------------------------------------------------
    ForeverForge Auction - Init.lua

    Registration with the core, settings changes and slash commands.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

A.VERSION = (F.API.GetAddOnMetadata and F.API.GetAddOnMetadata(ADDON, "Version")) or "2.8.19"

BINDING_HEADER_FOREVERFORGE_AUCTION = "ForeverForge Auction"
BINDING_NAME_FOREVERFORGE_AUCTION_NEXT = "Post next / sniper buy next / cancel next undercut"
BINDING_NAME_FOREVERFORGE_AUCTION_PASS = "Sniper: pass this find"

local loader = CreateFrame("Frame")
F.RegisterEvents(loader, "ADDON_LOADED", "PLAYER_LOGIN")

loader:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        if not ForeverForge or not ForeverForge.Registry then
            DEFAULT_CHAT_FRAME:AddMessage(
                "|cffE06A7AForeverForge Auction|r requires the ForeverForge core addon, which is not loaded.")
            return
        end

        F.Registry:Register("auction", {
            name = "Auction",
            version = A.VERSION,
            order = 20,
            schema = A.SCHEMA,
            addonName = ADDON,
            -- What Core \194\187 Your characters says Auction does for alts.
            altSupport = "\"Shopping for\" an alt: its upgrades and what it can use are marked, and what you buy is set aside for it in your bags. Posting shows what your alts hold and never undercuts them. Posting holds back what your alts want and has an ON ALTS tab (MAIL ME asks an alt to mail it). Browse marks gear that upgrades an alt, recipes they can learn and who can disenchant, with an ALTS button on the opened item. My auctions lists every character's listings, the Sniper can buy upgrades for your alts and has presets made from them, tooltips can recommend disenchanting on your enchanter alt, and Mail gold says how old each mailbox read is and what else waits there.",
        })

        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey ~= "auction" and moduleKey ~= nil then return end
            A.Conditions:Invalidate()
            if path == "window.scale" or path == nil then A.Window:ApplyScale() end
            if path == "window.listText" or path == nil then A.Window:TextSizeChanged() end
            if path == "post.allByDefault" or path == "post.defaultQty" or path == nil then
                local S = F.Settings
                if path == "post.allByDefault" and S and S.frame and S.frame:IsShown() and S.currentModule == "auction" then
                    S:BuildPane(true)
                end
                for _, e in ipairs(A.Post.entries) do
                    local m = A.Post.manual[e.group]
                    if not (m and m.qty) then e.qty = A.Post.DefaultQty(e.count) end
                end
            end
            A:Fire("SETTINGS", path)
            -- The conditions editor saves as you type; redrawing would take
            -- the focus away, so only prices on the post tab are redone.
            if path == "conditions.data" or path == nil or (path and path:match("^post%.")) then
                for _, e in ipairs(A.Post.entries) do
                    if e.state ~= "posted" and e.state ~= "pricing" then A.Post:Price(e) end
                end
                A:Fire("POST_CHANGED")
            end
        end)

    elseif event == "PLAYER_LOGIN" then
        A.Prices:Prune()
        -- The UI addon's skin for this session (the item tooltip's look).
        A.Tooltip.ResolveLook()
    end
end)

--------------------------------------------------------------- Slash command

SLASH_FOREVERFORGEAUCTION1 = "/ffah"
SLASH_FOREVERFORGEAUCTION2 = "/forgeauction"

SlashCmdList["FOREVERFORGEAUCTION"] = function(msg)
    local raw = string.gsub(msg or "", "^%s*(.-)%s*$", "%1")
    msg = string.lower(raw)
    if msg == "paid" or msg:find("^paid%s") then
        -- "You paid" (2.8.11, Wohee): a reminder only; forget it all or
        -- one item ("/ffah paid clear", "/ffah paid clear <item link/name/ID>").
        local P = A.Paid
        local rest = raw:match("^%S+%s+(.*)$") or ""
        local arg = rest:match("^[Cc][Ll][Ee][Aa][Rr]%s*(.*)$")
        if not (P and P.Clear) then
            A.Say("\"You paid\" isn't loaded.")
        elseif not arg then
            local items, stackN = P.Count()
            A.Say(string.format("You paid: %d item price%s and %d stack average%s remembered (a reminder only - nothing prices by it; stack averages forget purchases over 30 days old). /ffah paid clear forgets them all, /ffah paid clear <item> one item.",
                items, items == 1 and "" or "s", stackN, stackN == 1 and "" or "s"))
        elseif arg == "" then
            local n = P.Clear()
            A.Say(string.format("forgot what you paid for %d item%s.", n, n == 1 and "" or "s"))
        else
            local id = P.ItemFrom(arg)
            if not id then
                A.Say("no item called \"" .. arg .. "\" - shift-click it into the line, or use its name or ID.")
            else
                local n = P.Clear(id)
                local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ("item " .. id)
                A.Say(n > 0 and ("forgot what you paid for " .. name .. ".") or ("nothing remembered for " .. name .. "."))
            end
        end
    elseif msg == "blizzard" then
        A.Window:UseBlizzard()
    elseif msg == "show" or msg == "ours" then
        if A.IsOpen() then A.Window:UseOurs() else A.Say("talk to an auctioneer first.") end
    elseif msg == "scan" then
        local ok, why = A.Market:ScanNow()
        A.Say(ok and "full AH scan started." or ("no full scan: " .. (why or "not now.")))
    elseif msg == "status" or msg == "book" then
        -- Which price book is in use (2.8.11, Buzzje: per realm group).
        for _, line in ipairs(A.Market.BookStatus and A.Market.BookStatus() or {}) do A.Say(line) end
        A.Say("sniper: " .. A.Sniper:Status() .. ".")
    elseif msg == "sniper" then
        A.Say("sniper: " .. A.Sniper:Status() .. ".")
    elseif msg == "share" then
        for _, line in ipairs(A.Share:Status()) do A.Say("share: " .. line) end
    elseif msg == "sellhold" or msg == "hold" then
        if A.SellHold then A.SellHold:Show() end
    elseif msg == "api" then
        for _, line in ipairs(A.API and A.API.Status and A.API.Status() or {}) do A.Say("api: " .. line) end
    elseif msg == "stats" then
        for _, line in ipairs(A.Usage.Mine()) do A.Say("stats: " .. line) end
        A.Say("stats: sent when asked: " .. A.Usage.Encode(A.Usage.Snapshot()))
        local first = string.lower(((F.CharacterName and F.CharacterName()) or UnitName("player") or ""):match("^(%S+)") or "")
        if first == "walord" then A.Say("stats: " .. A.Usage.Ask()) end
    elseif msg == "stats show" then
        for _, line in ipairs(A.Usage.Report()) do A.Say("survey: " .. line) end
    elseif msg == "bands" then
        local lines, n = A.Market.SharedBandLines(30)
        if n == 0 then A.Say("bands: no disenchant corrections from other users.") end
        for _, line in ipairs(lines) do A.Say("bands: " .. line) end
        if n > #lines then A.Say(string.format("bands: ... and %d more.", n - #lines)) end
    elseif msg == "share log" then
        A.Share.log = not A.Share.log
        A.Say("share: printing each step " .. (A.Share.log and "ON - /ffah share log again to stop." or "off."))
    elseif msg == "shift" then
        A.Say("Shift+click search: " .. (A.ShiftHooks or "not hooked") .. ". Last click: " .. (A.ShiftLast or "none yet") .. ".")
    elseif msg == "reset" then
        A.Window:ResetPosition()
        A.Say("window moved back to the middle of the screen.")
    else
        F.Settings:Show("auction")
    end
end
