--[[---------------------------------------------------------------------------
    ForeverForge Frost - Wide.lua

    A wider ForeverForge Auction window: by default 95% of your screen's
    width (whatever your UI scale and the window's own scale setting), set
    right after ForeverForge builds it - before any page is laid out, so the
    pages (whose content stretches with the window) use the extra room.

      /fffrost width 90    - 90% of the screen (50-100)
      /fffrost width off   - ForeverForge's own width again
    A change while the window exists takes full effect after a /reload.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and ForeverForgeFrost and ForeverForgeAuction.Window) then return end

local A = ForeverForgeAuction
local Frost = ForeverForgeFrost
local Window = A.Window

Frost.DEFAULT_WIDTH_PCT = 95
local MIN_WIDTH = 1010   -- ForeverForge's own width: never narrower than that

--- The share of the screen width to use, or nil for ForeverForge's width.
function Frost.WidthPct()
    local pct = Frost.DB().widthPct
    if pct == false then return nil end
    pct = tonumber(pct) or Frost.DEFAULT_WIDTH_PCT
    return math.max(50, math.min(100, pct))
end

local original   -- ForeverForge's width for this window, kept for "off"

local function applyWidth()
    local f = Window.frame
    if not f then return end
    original = original or f:GetWidth()
    local pct = Frost.WidthPct()
    local width = original
    if pct then
        -- The screen's width in the window's own units (its scale may differ).
        local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
        width = math.max(MIN_WIDTH, math.floor(screen * pct / 100))
    end
    if math.abs((f:GetWidth() or 0) - width) < 1 then return end
    f:SetWidth(width)
    -- Back on screen if the wider window now pokes out at a side.
    local left, right = f:GetLeft(), f:GetRight()
    local sw = UIParent:GetWidth() * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
    if left and right and (left < 0 or right > sw) then
        local _, y = f:GetCenter()
        local _, uy = UIParent:GetCenter()
        local s = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", 0, (y or 0) - (uy or 0) * s)
    end
    -- The title bar's buttons sit from the right edge; let it lay out again.
    if f.LayoutTitleBar then pcall(f.LayoutTitleBar) end
end
Frost.ApplyWidth = applyWidth

-- Build returns the existing frame on later calls; ours runs after every one.
hooksecurefunc(Window, "Build", applyWidth)
-- The window's scale setting or UI scale may have changed since.
hooksecurefunc(Window, "Show", applyWidth)
local ev = CreateFrame("Frame")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:SetScript("OnEvent", function() C_Timer.After(0, applyWidth) end)

--- "/fffrost width ..." (Tooltip.lua's slash command calls this).
function Frost.WidthCommand(arg)
    arg = strtrim(arg or ""):lower()
    local db = Frost.DB()
    if arg == "off" then
        db.widthPct = false
    elseif tonumber(arg) then
        db.widthPct = math.max(50, math.min(100, tonumber(arg)))
    else
        Frost.Say("window width: " .. (Frost.WidthPct() and (Frost.WidthPct() .. "% of the screen") or "ForeverForge's own")
            .. ". Use /fffrost width 50-100, or /fffrost width off.")
        return
    end
    applyWidth()
    Frost.Say("auction window width set to " .. (Frost.WidthPct() and (Frost.WidthPct() .. "% of the screen") or "ForeverForge's own")
        .. " - /reload if a page doesn't fill the new width yet.")
end
