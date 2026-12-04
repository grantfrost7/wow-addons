--[[---------------------------------------------------------------------------
    ForeverForge Frost - Guard.lua

    No sniping on old prices: while any DE-priced sniper target is on and the
    DE Values tab's data is older than 30 minutes (Frost.MAX_PRICE_AGE), the
    Sniper tab's GO button is greyed out with a tooltip saying why, and
    Sniper:Start refuses (so a keybind can't start it either). A running
    sniper is left alone - STOP always works.

    FrostScraper's scan when the AH opens, RESCAN MATS, and ForeverForge's
    15-minute full scan all refresh the data and turn GO back on.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and ForeverForgeFrost and ForeverForgeAuction.Sniper) then return end

local A = ForeverForgeAuction
local Frost = ForeverForgeFrost
local Sniper = A.Sniper

-- Every way of starting goes through Sniper:Start; GO's click says the
-- returned reason in chat (A.Say).
local originalStart = Sniper.Start
Sniper.Start = function(self, ...)
    local blocked, why = Frost.GoBlocked()
    if blocked and not Sniper.running then return false, why end
    return originalStart(self, ...)
end

local function sniperView()
    local W = A.Window
    local page = W and W.pages and W.pages.snipe
    return page and page.view
end

local hooked = setmetatable({}, { __mode = "k" })

--- Grey GO out (or back) to match Frost.GoBlocked.
local function applyGo(view)
    local go = view and view.go
    if not go then return end
    if not hooked[go] then
        hooked[go] = true
        -- Shown after GO's own tooltip (which uses GameTooltip too).
        go:HookScript("OnEnter", function(self)
            local blocked, why = Frost.GoBlocked()
            if not blocked or Sniper.running then return end
            if not GameTooltip:IsOwned(self) then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(why, 1, 0.4, 0.4, true)
            GameTooltip:Show()
        end)
    end
    local blocked = Frost.GoBlocked()
    if blocked and not Sniper.running then
        go:Disable()
        go:SetAlpha(0.45)
    else
        go:Enable()
        go:SetAlpha(1)
    end
end

local View = A.SniperView
if View and View.RefreshStatus then
    hooksecurefunc(View, "RefreshStatus", function(self) applyGo(self) end)
end
-- New prices (a scan, a full scan) or targets changing on the DE Values tab.
Frost.OnChange(function() applyGo(sniperView()) end)
-- Data gets older with nothing happening: check again now and then.
C_Timer.NewTicker(15, function()
    local v = sniperView()
    if v and v.go and v.go:IsVisible() then applyGo(v) end
end)
