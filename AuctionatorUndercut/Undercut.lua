-- Auctionator Undercut
-- Adds to Auctionator's Selling tab:
--  * an "Undercut" button next to Post: sets the buyout to the current lowest
--    AH price minus a few copper and posts a fixed quantity and duration
--    (default 8 hours), using Auctionator's normal Post logic (low-price
--    confirmations still apply);
--  * an "Auto-refresh" checkbox next to the refresh button that re-runs the
--    price search every few seconds while the Selling tab is open, and plays
--    an airhorn when someone lists the item cheaper than your cheapest auction;
--  * Ctrl+Left-click on a listing in the Current Prices list buys that whole
--    listing at once, with no confirmation (replaces Auctionator's Ctrl+click
--    dress-up preview in that list while it's on).
-- Settings: Options > AddOns > Auctionator Undercut, or /undercut.

local DEFAULTS = {
  undercut = 1,        -- copper under the lowest listing
  quantity = 5,        -- items per Undercut click (fewer if you have less)
  interval = 2,        -- seconds between auto refreshes
  autoRefresh = false, -- checkbox state, remembered between sessions
  duration = 8,        -- hours for Undercut posts: 2, 8 or 24
  airhorn = true,      -- airhorn when auto-refresh finds you undercut
  ctrlBuy = true,      -- Ctrl+Left-click a Current Prices listing to buy it
}
local AIRHORN_FILE = "Interface\\AddOns\\ForeverAuras\\Media\\Sounds\\AirHorn.ogg"
-- Auctionator's duration radio values (Short / Medium / Long) per hours shown.
local DURATION_VALUES = { [2] = 12, [8] = 24, [24] = 48 }
local function SnapDuration(hours)
  if hours <= 4 then return 2 elseif hours <= 15 then return 8 else return 24 end
end
local MIN_INTERVAL, MAX_INTERVAL = 1, 60

local PREFIX = "|cff33ff99Undercut:|r "
local db
local saleItem, button, autoCheck, autoLabel, settingsCategory
local buying -- the Ctrl+click purchase waiting for the server's answer

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-- ---------------------------------------------------------------------------
-- Undercut button
-- ---------------------------------------------------------------------------

-- Lowest buyout currently on the AH for the item selected in the Selling tab,
-- taken from the search Auctionator already ran. Returns price or nil, reason.
local function GetLowestPrice()
  local info = saleItem.itemInfo
  if not info then
    return nil, "select an item first."
  end
  local key = saleItem.expectedItemKey
  if saleItem.saleItemEventsRegistered or not key or key.itemID ~= info.itemID then
    return nil, "prices are still loading, try again in a moment."
  end

  if info.isCommodity then
    local lowest
    for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(info.itemID) do
      local result = C_AuctionHouse.GetCommoditySearchResultInfo(info.itemID, i)
      if result and result.unitPrice and (not lowest or result.unitPrice < lowest) then
        lowest = result.unitPrice
      end
    end
    return lowest, "no current listings to undercut."
  end

  -- Non-commodity items: reuse Auctionator's own matching (same item level etc.),
  -- which returns the cheapest matching listing.
  local result = saleItem:GetItemResult(key)
  local lowest = result and result.buyoutAmount
  if lowest and lowest > 0 then
    return lowest
  end
  return nil, "no current buyout listings to undercut."
end

-- After a post Auctionator clears the selected item. Click it in the bag list
-- again once that list has rebuilt with the new count (or after 3s at most).
local reselect = { key = nil }

local function DoReselect()
  local key = reselect.key
  if not key then
    return
  end
  reselect.key = nil
  Auctionator.Groups.CallbackRegistry:UnregisterCallback("ViewComplete", reselect)
  -- Skip if the tab was closed or you already picked another item.
  if saleItem:IsVisible() and saleItem.itemInfo == nil then
    Auctionator.EventBus:Fire(reselect, Auctionator.Selling.Events.BagItemRequest, key)
  end
end

local function ScheduleReselect(key)
  if not Auctionator.EventBus:IsSourceRegistered(reselect) then
    Auctionator.EventBus:RegisterSource(reselect, "AuctionatorUndercut")
  end
  reselect.key = key
  reselect.token = (reselect.token or 0) + 1
  local token = reselect.token
  Auctionator.Groups.CallbackRegistry:RegisterCallback("ViewComplete", DoReselect, reselect)
  C_Timer.After(3, function()
    if reselect.token == token then -- ignore timers from earlier clicks
      DoReselect()
    end
  end)
end

local function OnUndercutClick()
  local lowest, reason = GetLowestPrice()
  if not lowest then
    Print(reason)
    return
  end

  local price = math.max(1, lowest - db.undercut)
  saleItem:UpdateSalesPrice(price)
  saleItem.Quantity:SetNumber(math.min(db.quantity, saleItem:GetPostLimit()))
  saleItem.Duration:SetSelectedValue(DURATION_VALUES[db.duration] or DURATION_VALUES[8])

  if not saleItem:GetPostButtonState() then
    Print("price set to " .. GetMoneyString(price, true) .. ", but Auctionator can't post right now (throttled, quantity or deposit). Press Post when it lights up.")
    return
  end

  -- If Auctionator's "remember last duration" option is on, don't let an
  -- Undercut post change the duration the regular Post button uses.
  local durationOption = Auctionator.Config.Options.AUCTION_DURATION
  local savedDuration = Auctionator.Config.Get(durationOption)
  local info = saleItem.itemInfo
  local remaining = info.count - saleItem.Quantity:GetNumber()
  saleItem:PostItem()
  Auctionator.Config.Set(durationOption, savedDuration)

  -- itemInfo is cleared only when the post went through (not when a
  -- low-price confirmation popped up instead). Leave Auctionator's own
  -- "auto select next item" option alone if it's on.
  if saleItem.itemInfo == nil and remaining > 0 and info.key and
     not Auctionator.Config.Get(Auctionator.Config.Options.SELLING_AUTO_SELECT_NEXT) then
    ScheduleReselect(info.key)
  end
end

local function UpdateEnabled()
  button:SetEnabled(saleItem.itemInfo ~= nil)
end

-- Post (+ optional Skip) originally take 194px; share that space so nothing
-- spills over the Total Price text. Auctionator resizes Post whenever the tab
-- opens, so this re-runs after it.
local function LayoutButtons()
  local post, skip = saleItem.PostButton, saleItem.SkipButton
  if skip and skip:IsShown() then
    post:SetWidth(56)
    button:SetWidth(66)
    skip:SetWidth(68)
  else
    post:SetWidth(114)
    button:SetWidth(76)
  end
end

-- ---------------------------------------------------------------------------
-- Auto refresh
-- ---------------------------------------------------------------------------

local function UpdateAutoLabel()
  if autoLabel then
    autoLabel:SetText(("Auto-refresh (%gs)"):format(db.interval))
  end
end

local elapsed = 0
local function OnRefreshTick(_, dt)
  if not db.autoRefresh then
    return
  end
  elapsed = elapsed + dt
  if elapsed < db.interval or buying then
    return -- a purchase refreshes the list itself once it's answered
  end
  -- Wait for the previous search to finish (give up waiting after 10s in case
  -- its results never arrived) and for the AH throttle, so refreshes never
  -- pile up.
  if not Auctionator.AH.IsNotThrottled() or
     (saleItem.saleItemEventsRegistered and elapsed < db.interval + 10) then
    return
  end
  elapsed = 0
  saleItem:RefreshButtonClicked()
end

-- ---------------------------------------------------------------------------
-- Ctrl+click buyout (Current Prices list)
-- ---------------------------------------------------------------------------
-- The game only lets an addon buy from a real click, one purchase per click:
--  * an item listing is bought with PlaceBid at its buyout, the same call
--    Auctionator's own buy confirmation makes;
--  * a commodity listing (cloth, ore...) is bought with
--    StartCommoditiesPurchase for the listing's quantity. The server then
--    quotes a total, and the purchase is confirmed only if that total is no
--    more than the listing showed (the game always sells the cheapest first).

local BUY_TIMEOUT = 8 -- seconds to wait for the server's answer
local BUY_EVENTS = {
  "AUCTION_HOUSE_PURCHASE_COMPLETED",
  "AUCTION_HOUSE_SHOW_ERROR",
  "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE",
  "COMMODITY_PURCHASE_SUCCEEDED",
  "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_CLOSED",
}
local buyEvents = CreateFrame("Frame")

-- Listen only while one of our purchases is waiting, so purchases made in
-- other windows (Blizzard's, ForeverForge's) are never taken for ours.
local function SetBuyEvents(on)
  for _, event in ipairs(BUY_EVENTS) do
    if on then
      pcall(buyEvents.RegisterEvent, buyEvents, event) -- skip any this client lacks
    else
      buyEvents:UnregisterEvent(event)
    end
  end
end

local function ErrorText(err)
  if AuctionHouseUtil and AuctionHouseUtil.GetErrorText then
    local ok, text = pcall(AuctionHouseUtil.GetErrorText, err)
    if ok and text then
      return text
    end
  end
  return "the auction house refused (error " .. tostring(err) .. ")."
end

local function Money(copper)
  return GetMoneyString(copper, true)
end

local function ItemLinkFor(data)
  if data.itemLink then
    return data.itemLink
  end
  local info = saleItem and (saleItem.itemInfo or saleItem.lastItemInfo)
  if info and info.itemID == data.itemID and info.itemLink then
    return info.itemLink
  end
  return (data.itemID and select(2, GetItemInfo(data.itemID))) or "that item"
end

-- Re-run the price search so the list shows what's left.
local function RefreshSoon()
  C_Timer.After(0.5, function()
    if saleItem and saleItem:IsVisible() and not saleItem.saleItemEventsRegistered then
      elapsed = 0
      saleItem:RefreshButtonClicked()
    end
  end)
end

local function FinishBuy(msg)
  if msg then
    Print(msg)
  end
  buying = nil
  SetBuyEvents(false)
  RefreshSoon()
end

local function BuyRow(data)
  if buying then
    if GetTime() - buying.at < BUY_TIMEOUT then
      Print("still waiting for the last purchase, try again in a moment.")
      return
    end
    buying = nil
  end
  if not data then
    return
  end

  local price, qty = data.price, math.max(1, data.quantity or 1)
  if not data.canBuy then
    if data.containsOwnerItem or data.owned == AUCTIONATOR_L_UNDERCUT_YES then
      Print("that's your own listing.")
    elseif not price or price <= 0 then
      Print("that listing has no buyout price.")
    else
      Print("that listing can't be bought (it belongs to one of your characters).")
    end
    return
  end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    Print("the auction house is busy for a moment (a price refresh is running). Ctrl+click again.")
    return
  end

  local p = { at = GetTime(), price = price, qty = qty, itemID = data.itemID, link = ItemLinkFor(data) }
  if data.itemType == Auctionator.Constants.ITEM_TYPES.COMMODITY then
    p.kind = "commodity"
    p.maxTotal = price * qty
    if GetMoney() < p.maxTotal then
      Print(("you need %s to buy all %d."):format(Money(p.maxTotal), qty))
      return
    end
    buying = p
    SetBuyEvents(true)
    C_AuctionHouse.StartCommoditiesPurchase(data.itemID, qty)
  else
    p.kind = "item"
    p.auctionID = data.auctionID
    if not p.auctionID then
      return
    end
    if GetMoney() < price then
      Print("you don't have enough money for that.")
      return
    end
    buying = p
    SetBuyEvents(true)
    C_AuctionHouse.PlaceBid(p.auctionID, price)
  end
  PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)

  C_Timer.After(BUY_TIMEOUT, function()
    if buying == p then
      if p.kind == "commodity" and not p.confirmed then
        pcall(C_AuctionHouse.CancelCommoditiesPurchase)
      end
      FinishBuy("no answer from the auction house. Check the list (and your mailbox) before buying again.")
    end
  end)
end

buyEvents:SetScript("OnEvent", function(_, event, ...)
  local p = buying
  if not p then
    SetBuyEvents(false)
    return
  end

  if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
    if p.kind == "item" and (...) == p.auctionID then
      FinishBuy(("bought %s, listed as %d at %s each."):format(p.link, p.qty, Money(p.price)))
    end

  elseif event == "COMMODITY_PRICE_UPDATED" then
    if p.kind ~= "commodity" or p.confirmed then
      return
    end
    local unitPrice, totalPrice = ...
    if totalPrice > p.maxTotal then
      pcall(C_AuctionHouse.CancelCommoditiesPurchase)
      FinishBuy(("the price went up to %s (%s each) - nothing was bought."):format(Money(totalPrice), Money(unitPrice)))
    else
      p.confirmed, p.total = true, totalPrice
      C_AuctionHouse.ConfirmCommoditiesPurchase(p.itemID, p.qty)
    end

  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    if p.kind == "commodity" then
      FinishBuy("those are no longer available - nothing was bought.")
    end

  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    if p.kind == "commodity" and p.confirmed then
      FinishBuy(("bought %d x %s for %s."):format(p.qty, p.link, Money(p.total)))
    end

  elseif event == "COMMODITY_PURCHASE_FAILED" then
    if p.kind == "commodity" then
      FinishBuy("the purchase didn't go through - someone probably bought them first.")
    end

  elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
    if p.kind == "commodity" and not p.confirmed then
      pcall(C_AuctionHouse.CancelCommoditiesPurchase)
    end
    FinishBuy(ErrorText((...)))

  elseif event == "AUCTION_HOUSE_CLOSED" then
    if p.kind == "commodity" and not p.confirmed then
      pcall(C_AuctionHouse.CancelCommoditiesPurchase)
    end
    buying = nil
    SetBuyEvents(false)
  end
end)

-- Auctionator's Current Prices rows run self:OnClick on mouse up. Wrap the
-- row mixin's OnClick (rows copy it when they're made) so Ctrl+Left-click
-- buys; every other click goes to Auctionator as before.
local originalRowClick

local function OnRowClick(row, mouseButton, ...)
  if mouseButton == "LeftButton" and db and db.ctrlBuy and
     IsControlKeyDown() and not IsShiftKeyDown() and not IsAltKeyDown() then
    BuyRow(row.rowData)
    return
  end
  return originalRowClick(row, mouseButton, ...)
end

local function HookRowClicks()
  local mixin = _G.AuctionatorSellSearchRowMixin
  if originalRowClick or not mixin or type(mixin.OnClick) ~= "function" then
    return
  end
  originalRowClick = mixin.OnClick
  mixin.OnClick = OnRowClick
end

-- Rows made before the mixin was wrapped keep the old function; swap it.
local function HookExistingRows()
  local selling = saleItem and saleItem:GetParent()
  local listing = selling and selling.CurrentPricesListing
  local box = listing and listing.ScrollArea and listing.ScrollArea.ScrollBox
  if originalRowClick and box and box.ForEachFrame then
    box:ForEachFrame(function(row)
      if row.OnClick == originalRowClick then
        row.OnClick = OnRowClick
      end
    end)
  end
end

-- ---------------------------------------------------------------------------
-- Undercut alert (airhorn)
-- ---------------------------------------------------------------------------

local lastAlertPrice = {} -- itemID -> the competing price we last honked about

local function PlayAirhorn()
  if not PlaySoundFile(AIRHORN_FILE, "Master") then
    PlaySound(SOUNDKIT.RAID_WARNING, "Master")
  end
end

local function CheckUndercut(itemID, myLowest, othersLowest)
  if not (db.autoRefresh and db.airhorn) then
    return
  end
  if not (myLowest and othersLowest and othersLowest < myLowest) then
    lastAlertPrice[itemID] = nil -- not undercut (any more)
    return
  end
  if lastAlertPrice[itemID] == othersLowest then
    return -- already honked about this exact listing
  end
  lastAlertPrice[itemID] = othersLowest

  PlayAirhorn()
  local info = saleItem.itemInfo or saleItem.lastItemInfo
  local link = (info and info.itemID == itemID and info.itemLink) or ("item " .. itemID)
  Print(("|cffff4040undercut!|r %s is listed at %s, your cheapest is %s."):format(
    link, GetMoneyString(othersLowest, true), GetMoneyString(myLowest, true)))
end

-- Runs after Auctionator processes each price search (manual or auto).
local function OnCommodityResults(_, itemID)
  local myLowest, othersLowest
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice then
      local mine = r.numOwnerItems or 0
      if mine > 0 and (not myLowest or r.unitPrice < myLowest) then
        myLowest = r.unitPrice
      end
      if r.quantity > mine and (not othersLowest or r.unitPrice < othersLowest) then
        othersLowest = r.unitPrice
      end
    end
  end
  CheckUndercut(itemID, myLowest, othersLowest)
end

local function OnItemResults(_, itemKey)
  local myLowest, othersLowest
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    local price = r and r.buyoutAmount
    if price and price > 0 then
      if r.containsOwnerItem then
        if not myLowest or price < myLowest then myLowest = price end
      elseif not othersLowest or price < othersLowest then
        othersLowest = price
      end
    end
  end
  CheckUndercut(itemKey.itemID, myLowest, othersLowest)
end

local function FindRefreshButton()
  for _, child in ipairs({ saleItem:GetChildren() }) do
    local point, relativeTo, _, x = child:GetPoint(1)
    if child:IsObjectType("Button") and point == "TOPRIGHT" and relativeTo == saleItem and x == 110 then
      return child
    end
  end
end

local function CreateAutoRefresh()
  autoCheck = CreateFrame("CheckButton", "AuctionatorUndercutAutoRefresh", saleItem, "UICheckButtonTemplate")
  autoCheck:SetSize(24, 24)
  local refresh = FindRefreshButton()
  if refresh then
    autoCheck:SetPoint("RIGHT", refresh, "LEFT", -2, 0)
  else
    autoCheck:SetPoint("TOPRIGHT", saleItem, "TOPRIGHT", 72, 0)
  end

  autoLabel = autoCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  autoLabel:SetPoint("RIGHT", autoCheck, "LEFT", -2, 0)
  UpdateAutoLabel()

  autoCheck:SetChecked(db.autoRefresh)
  autoCheck:SetScript("OnClick", function(self)
    db.autoRefresh = self:GetChecked() and true or false
    elapsed = 0
  end)
  autoCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Auto-refresh")
    GameTooltip:AddLine(("Re-checks current prices every %g seconds while this tab is open. Note: each refresh also resets the Buyout Price to Auctionator's suggested price."):format(db.interval), 1, 1, 1, true)
    if db.airhorn then
      GameTooltip:AddLine("Plays an airhorn when someone lists this item cheaper than your cheapest auction.", 1, 1, 1, true)
    end
    GameTooltip:AddLine("Change the pace: /undercut", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end)
  autoCheck:SetScript("OnLeave", GameTooltip_Hide)

  -- A child frame's OnUpdate only runs while the Selling tab is visible.
  local ticker = CreateFrame("Frame", nil, saleItem)
  ticker:SetScript("OnUpdate", OnRefreshTick)
end

-- ---------------------------------------------------------------------------
-- Attach to Auctionator's Selling tab
-- ---------------------------------------------------------------------------

local function Attach()
  local post = _G.AuctionatorPostButton
  if button or not post then
    return
  end
  saleItem = post:GetParent()

  button = CreateFrame("Button", "AuctionatorUndercutButton", saleItem, "UIPanelButtonTemplate")
  button:SetHeight(post:GetHeight())
  button:SetPoint("TOPLEFT", post, "TOPRIGHT", 4, 0)
  button:SetText("Undercut")
  button:SetScript("OnClick", OnUndercutClick)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Undercut")
    GameTooltip:AddLine(("Posts %d for %d hours at the current lowest AH price minus %d copper."):format(db.quantity, db.duration, db.undercut), 1, 1, 1, true)
    GameTooltip:AddLine("Change these: /undercut", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", GameTooltip_Hide)

  -- Keep Auctionator's optional Skip button to the right of everything.
  local skip = _G.AuctionatorSkipPostingButton
  if skip then
    skip:ClearAllPoints()
    skip:SetPoint("TOPLEFT", button, "TOPRIGHT")
  end

  hooksecurefunc(saleItem, "UpdatePostButtonState", UpdateEnabled)
  hooksecurefunc(saleItem, "UpdateSkipButton", LayoutButtons)
  hooksecurefunc(saleItem, "ProcessCommodityResults", OnCommodityResults)
  hooksecurefunc(saleItem, "ProcessItemResults", OnItemResults)
  LayoutButtons()
  UpdateEnabled()

  CreateAutoRefresh()

  HookRowClicks()
  HookExistingRows()
end

-- ---------------------------------------------------------------------------
-- Settings page (Options > AddOns > Auctionator Undercut)
-- ---------------------------------------------------------------------------

local function AddNumberSetting(panel, anchor, label, key, min, max, allowDecimal, onChange, snap, rangeText)
  local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  text:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -18)
  text:SetText(label)

  local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  box:SetSize(60, 20)
  box:SetAutoFocus(false)
  box:SetPoint("LEFT", text, "LEFT", 260, 0)

  local range = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  range:SetPoint("LEFT", box, "RIGHT", 10, 0)
  range:SetText(rangeText or ("(%g to %g, default %g)"):format(min, max, DEFAULTS[key]))

  local function Show()
    box:SetText(tostring(db[key]))
    box:SetCursorPosition(0)
  end
  local function Save()
    local value = tonumber(box:GetText())
    if value then
      if not allowDecimal then
        value = math.floor(value + 0.5)
      end
      value = math.min(max, math.max(min, value))
      db[key] = snap and snap(value) or value
      if onChange then onChange() end
    end
    Show()
  end
  box:SetScript("OnEnterPressed", function(self) Save() self:ClearFocus() end)
  box:SetScript("OnEscapePressed", function(self) Show() self:ClearFocus() end)
  box:SetScript("OnEditFocusLost", Save)
  panel:HookScript("OnShow", Show)
  return text
end

local function CreateSettingsPanel()
  local panel = CreateFrame("Frame")
  panel.name = "Auctionator Undercut"

  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("Auctionator Undercut")

  local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  sub:SetText("Settings for the Undercut button, Auto-refresh and Ctrl+click buying on Auctionator's Selling tab. Press Enter to save a value.")

  local row = AddNumberSetting(panel, sub, "Auto-refresh every (seconds)", "interval", MIN_INTERVAL, MAX_INTERVAL, true, UpdateAutoLabel)
  row = AddNumberSetting(panel, row, "Undercut by (copper)", "undercut", 0, 10000, false)
  row = AddNumberSetting(panel, row, "Items posted per Undercut click", "quantity", 1, 10000, false)
  row = AddNumberSetting(panel, row, "Undercut post duration (hours)", "duration", 2, 24, false, nil, SnapDuration, "(2, 8 or 24, default 8)")

  local horn = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  horn:SetSize(24, 24)
  horn:SetPoint("TOPLEFT", row, "BOTTOMLEFT", -4, -14)
  local hornText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  hornText:SetPoint("LEFT", horn, "RIGHT", 4, 0)
  hornText:SetText("Airhorn when auto-refresh finds someone listed cheaper than you")
  horn:SetScript("OnClick", function(self) db.airhorn = self:GetChecked() and true or false end)
  panel:HookScript("OnShow", function() horn:SetChecked(db.airhorn) end)

  local test = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  test:SetSize(60, 22)
  test:SetPoint("LEFT", hornText, "RIGHT", 10, 0)
  test:SetText("Test")
  test:SetScript("OnClick", PlayAirhorn)

  local buy = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  buy:SetSize(24, 24)
  buy:SetPoint("TOPLEFT", horn, "BOTTOMLEFT", 0, -8)
  local buyText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  buyText:SetPoint("LEFT", buy, "RIGHT", 4, 0)
  buyText:SetText("Ctrl+Left-click a listing in Current Prices to buy all of it instantly (no confirmation)")
  buy:SetScript("OnClick", function(self) db.ctrlBuy = self:GetChecked() and true or false end)
  panel:HookScript("OnShow", function() buy:SetChecked(db.ctrlBuy) end)

  if Settings and Settings.RegisterCanvasLayoutCategory then
    settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(settingsCategory)
  end
end

SLASH_AUCTIONATORUNDERCUT1 = "/undercut"
SlashCmdList.AUCTIONATORUNDERCUT = function()
  if settingsCategory then
    Settings.OpenToCategory(settingsCategory:GetID())
  else
    Print(("refresh every %gs, undercut %dc, %d per post, %dh. Settings page unavailable on this client."):format(db.interval, db.undercut, db.quantity, db.duration))
  end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
events:SetScript("OnEvent", function(_, event, arg)
  if event == "ADDON_LOADED" then
    if arg ~= "AuctionatorUndercut" then
      return
    end
    AuctionatorUndercutDB = AuctionatorUndercutDB or {}
    db = AuctionatorUndercutDB
    for key, value in pairs(DEFAULTS) do
      if db[key] == nil then
        db[key] = value
      end
    end
    CreateSettingsPanel()
    -- Auctionator (a dependency) is loaded; its rows are made when the AH opens.
    HookRowClicks()
  elseif arg == Enum.PlayerInteractionType.Auctioneer and not button then
    -- Auctionator builds its Selling tab the first time the AH opens.
    for _, delay in ipairs({ 0, 0.5, 1.5, 3 }) do
      C_Timer.After(delay, Attach)
    end
  end
end)
