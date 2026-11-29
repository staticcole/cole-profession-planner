SPP.VanillaScanner = SPP.VanillaScanner or {}

local VANILLA_PRICE_TTL_SECONDS = 24 * 60 * 60
local ITEM_TIMEOUT_SECONDS = 4.0
local QUERY_RETRY_DELAY = 0.2
local MAX_CLASSIC_PAGES = 10

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  if time then return time() end
  return os and os.time and os.time() or 0
end

function SPP.VanillaScanner:GetApiMode()
  if C_AuctionHouse and C_AuctionHouse.SendSearchQuery and C_AuctionHouse.MakeItemKey then
    return "modern"
  end
  if QueryAuctionItems and GetNumAuctionItems and GetAuctionItemInfo then
    return "classic"
  end
  return nil
end

function SPP.VanillaScanner:IsAuctionHouseOpen()
  return (AuctionHouseFrame and AuctionHouseFrame:IsShown())
    or (AuctionFrame and AuctionFrame:IsShown())
    or false
end

function SPP.VanillaScanner:IsScanning()
  return self.active == true
end

function SPP.VanillaScanner:GetStoredPrice(itemId)
  local records = ColeProfessionPlannerDB and ColeProfessionPlannerDB.vanillaPrices
  local record = records and records[itemId]
  if not record or not record.timestamp then return nil end
  if currentTime() - record.timestamp > VANILLA_PRICE_TTL_SECONDS then return nil end
  if not record.price or record.price <= 0 then return nil, record end
  return record.price, record
end

function SPP.VanillaScanner:GetStoredPriceAgeDays(itemId)
  local records = ColeProfessionPlannerDB and ColeProfessionPlannerDB.vanillaPrices
  local record = records and records[itemId]
  if not record or not record.timestamp then return nil end
  return math.floor(math.max(0, currentTime() - record.timestamp) / 86400)
end

function SPP.VanillaScanner:EnsureEventFrame()
  if self.eventFrame then return self.eventFrame end
  if not CreateFrame then return nil end
  local frame = CreateFrame("Frame")
  self.eventFrame = frame
  frame:SetScript("OnEvent", function(_, event, ...)
    self:HandleEvent(event, ...)
  end)
  return frame
end

function SPP.VanillaScanner:RegisterEvents(mode)
  local frame = self:EnsureEventFrame()
  if not frame or not frame.RegisterEvent then return end
  if frame.UnregisterAllEvents then frame:UnregisterAllEvents() end
  pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_CLOSED")
  if mode == "modern" then
    pcall(frame.RegisterEvent, frame, "COMMODITY_SEARCH_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  elseif mode == "classic" then
    pcall(frame.RegisterEvent, frame, "AUCTION_ITEM_LIST_UPDATE")
  end
end

function SPP.VanillaScanner:UnregisterEvents()
  if self.eventFrame and self.eventFrame.UnregisterAllEvents then
    self.eventFrame:UnregisterAllEvents()
  end
end

local function scheduleAfter(delay, callback)
  if C_Timer and C_Timer.After then
    C_Timer.After(delay, callback)
  else
    callback()
  end
end

function SPP.VanillaScanner:CommitCollected()
  if not self.requested then return 0 end
  local tiersByItem = self.tiersByItem or {}
  local availableByItem = self.availableByItem or {}
  local captured = SPP.Auctionator and SPP.Auctionator.RecordVolumeTiers
    and SPP.Auctionator:RecordVolumeTiers(tiersByItem, self.requested, availableByItem) or 0

  if ColeProfessionPlannerDB then
    ColeProfessionPlannerDB.vanillaPrices = ColeProfessionPlannerDB.vanillaPrices or {}
    local now = currentTime()
    for itemId in pairs(self.scannedItems or {}) do
      local tiers = tiersByItem[itemId]
      if tiers and #tiers > 0 then
        local minUnit, totalAvailable = nil, availableByItem[itemId] or 0
        for _, tier in ipairs(tiers) do
          if not availableByItem[itemId] then totalAvailable = totalAvailable + (tier.quantity or 0) end
          if tier.unit and tier.unit > 0 and (not minUnit or tier.unit < minUnit) then
            minUnit = tier.unit
          end
        end
        ColeProfessionPlannerDB.vanillaPrices[itemId] = {
          price = minUnit, available = totalAvailable, timestamp = now
        }
      else
        ColeProfessionPlannerDB.vanillaPrices[itemId] = {
          price = nil, available = 0, timestamp = now
        }
      end
    end
  end

  if SPP.Price and SPP.Price.ClearCache then SPP.Price:ClearCache() end
  return captured
end

function SPP.VanillaScanner:Finish(cancelledReason)
  if not self.active then return 0 end
  self.active = false
  self.generation = (self.generation or 0) + 1
  self:UnregisterEvents()

  local isCraftShopping = self.isCraftShopping == true
  local scannedCount = 0
  for _ in pairs(self.scannedItems or {}) do scannedCount = scannedCount + 1 end
  local captured = self:CommitCollected()

  self.queue = nil
  self.currentIndex = nil
  self.currentItem = nil
  self.requested = nil
  self.tiersByItem = nil
  self.availableByItem = nil
  self.scannedItems = nil
  self.waitingForResults = false

  if cancelledReason then
    print(string.format("|cff75c94fCole:|r Blizzard AH scan stopped (%s); saved %d of %d items.",
      cancelledReason, captured, scannedCount))
  elseif isCraftShopping then
    print(string.format("|cff75c94fCole:|r Blizzard AH scan captured %d craft list items.", captured))
  else
    print(string.format("|cff75c94fCole:|r Blizzard AH scan captured %d items; recalculating the route.", captured))
  end

  if SPP.UI and SPP.UI.OnAuctionPricesUpdated then
    SPP.UI:OnAuctionPricesUpdated(captured, isCraftShopping, "Blizzard AH")
  end
  return captured
end

function SPP.VanillaScanner:Cancel(reason)
  if not self.active then return false, "No Blizzard AH scan is currently running" end
  self:Finish(reason or "cancelled")
  return true, "Blizzard AH scan stopped"
end

function SPP.VanillaScanner:NotifyProgress()
  if not self.active or not self.currentItem then return end
  if SPP.UI and SPP.UI.OnVanillaScanProgress then
    SPP.UI:OnVanillaScanProgress(self.currentIndex or 1, #(self.queue or {}), self.currentItem.name)
  end
end

function SPP.VanillaScanner:AdvanceQueue()
  if not self.active then return end
  self.currentIndex = (self.currentIndex or 0) + 1
  self.currentItem = self.queue and self.queue[self.currentIndex] or nil
  self.currentPage = 0
  self.waitingForResults = false
  if not self.currentItem then
    self:Finish(nil)
    return
  end
  self:NotifyProgress()
  self:SendCurrentQuery()
end

function SPP.VanillaScanner:SendCurrentQuery()
  if not self.active or not self.currentItem then return end
  local generation = self.generation
  local item = self.currentItem

  if self.apiMode == "modern" then
    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
      self.waitingForThrottle = true
      return
    end
    self.waitingForThrottle = false
    self.waitingForResults = true
    local itemKey = C_AuctionHouse.MakeItemKey(item.itemId)
    local ok = pcall(C_AuctionHouse.SendSearchQuery, itemKey, {}, false)
    if not ok then
      self.scannedItems[item.itemId] = true
      self:AdvanceQueue()
      return
    end
    local expectedIndex = self.currentIndex
    scheduleAfter(ITEM_TIMEOUT_SECONDS, function()
      if self.active and self.generation == generation and self.waitingForResults and self.currentIndex == expectedIndex then
        self.scannedItems[item.itemId] = true
        self:AdvanceQueue()
      end
    end)
  elseif self.apiMode == "classic" then
    local canQuery = not CanSendAuctionQuery or CanSendAuctionQuery()
    if not canQuery then
      scheduleAfter(QUERY_RETRY_DELAY, function()
        if self.active and self.generation == generation then self:SendCurrentQuery() end
      end)
      return
    end
    self.waitingForResults = true
    local ok = pcall(QueryAuctionItems, item.name, nil, nil, self.currentPage or 0, false, nil, false, true, nil)
    if not ok then
      self.scannedItems[item.itemId] = true
      self:AdvanceQueue()
      return
    end
    local expectedIndex, expectedPage = self.currentIndex, self.currentPage or 0
    scheduleAfter(ITEM_TIMEOUT_SECONDS, function()
      if self.active and self.generation == generation and self.waitingForResults
        and self.currentIndex == expectedIndex and (self.currentPage or 0) == expectedPage then
        self.scannedItems[item.itemId] = true
        self:AdvanceQueue()
      end
    end)
  end
end

function SPP.VanillaScanner:RecordTier(itemId, quantity, buyout)
  quantity = tonumber(quantity) or 0
  buyout = tonumber(buyout) or 0
  if quantity <= 0 or buyout <= 0 then return end
  self.tiersByItem[itemId] = self.tiersByItem[itemId] or {}
  table.insert(self.tiersByItem[itemId], {
    quantity = quantity,
    buyout = buyout,
    unit = buyout / quantity
  })
end

function SPP.VanillaScanner:HandleModernCommodityResults(itemId)
  if not self.active or not self.currentItem or itemId ~= self.currentItem.itemId then return end
  local count = C_AuctionHouse.GetNumCommoditySearchResults and C_AuctionHouse.GetNumCommoditySearchResults(itemId) or 0
  local entries, totalAvailable = {}, 0
  for index = 1, count do
    local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemId, index)
    local qty = info and tonumber(info.quantity) or 0
    local unitPrice = info and tonumber(info.unitPrice) or 0
    if qty > 0 and unitPrice > 0 then
      totalAvailable = totalAvailable + qty
      table.insert(entries, { quantity = qty, unitPrice = unitPrice })
    end
  end
  table.sort(entries, function(a, b) return a.unitPrice < b.unitPrice end)
  self.availableByItem[itemId] = totalAvailable
  local remaining = math.ceil((self.requested and self.requested[itemId]) or 1)
  for _, entry in ipairs(entries) do
    if remaining <= 0 then break end
    local take = math.min(remaining, entry.quantity)
    self:RecordTier(itemId, take, take * entry.unitPrice)
    remaining = remaining - take
  end
  self.scannedItems[itemId] = true
  self.waitingForResults = false
  self:AdvanceQueue()
end

function SPP.VanillaScanner:HandleModernItemResults(itemKey)
  local itemId = type(itemKey) == "table" and itemKey.itemID or itemKey
  if not self.active or not self.currentItem or itemId ~= self.currentItem.itemId then return end
  local count = C_AuctionHouse.GetNumItemSearchResults and C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
  for index = 1, count do
    local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
    if info and (info.buyoutAmount or 0) > 0 then
      self:RecordTier(itemId, info.quantity or 1, info.buyoutAmount)
    end
  end
  self.scannedItems[itemId] = true
  self.waitingForResults = false
  self:AdvanceQueue()
end

function SPP.VanillaScanner:HandleClassicListUpdate()
  if not self.active or not self.currentItem or not self.waitingForResults then return end
  local item = self.currentItem
  local batchCount, totalCount = GetNumAuctionItems("list")
  batchCount = tonumber(batchCount) or 0
  totalCount = tonumber(totalCount) or batchCount
  for index = 1, batchCount do
    local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = GetAuctionItemInfo("list", index)
    if not itemId and GetAuctionItemLink then
      local link = GetAuctionItemLink("list", index)
      itemId = link and tonumber(link:match("item:(%d+)")) or nil
    end
    if itemId == item.itemId and (count or 0) > 0 and (buyoutPrice or 0) > 0 then
      self:RecordTier(itemId, count, buyoutPrice)
    end
  end

  local nextPage = (self.currentPage or 0) + 1
  if batchCount > 0 and (nextPage * 50) < totalCount and nextPage < MAX_CLASSIC_PAGES then
    self.currentPage = nextPage
    self.waitingForResults = false
    self:SendCurrentQuery()
  else
    self.scannedItems[item.itemId] = true
    self.waitingForResults = false
    self:AdvanceQueue()
  end
end

function SPP.VanillaScanner:HandleEvent(event, arg1)
  if event == "AUCTION_HOUSE_CLOSED" then
    if self.active then self:Finish("Auction House closed") end
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    self:HandleModernCommodityResults(arg1)
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    self:HandleModernItemResults(arg1)
  elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
    if self.active and self.waitingForThrottle then
      self.waitingForThrottle = false
      self:SendCurrentQuery()
    end
  elseif event == "AUCTION_ITEM_LIST_UPDATE" then
    self:HandleClassicListUpdate()
  end
end

function SPP.VanillaScanner:Start(plan)
  local apiMode = self:GetApiMode()
  if not apiMode then return false, "Blizzard Auction House API is unavailable" end
  if not self:IsAuctionHouseOpen() then return false, "Open the Auction House before starting the scan" end
  if self.active then return false, "A Blizzard AH scan is already in progress (/cole scan stop to cancel)" end

  local rows, unresolved = SPP.Auctionator:GetShoppingRows(plan, true)
  if #unresolved > 0 then
    return false, "Missing item names for IDs: " .. table.concat(unresolved, ", ")
  end
  if #rows == 0 then
    return false, "All required materials are sold by vendors; no auction scan is needed."
  end

  self.apiMode = apiMode
  self.active = true
  self.generation = (self.generation or 0) + 1
  self.queue = rows
  self.currentIndex = 0
  self.currentPage = 0
  self.waitingForResults = false
  self.waitingForThrottle = false
  self.isCraftShopping = plan and plan.craftShopping == true
  self.tiersByItem = {}
  self.availableByItem = {}
  self.scannedItems = {}
  self.requested = {}
  for _, row in ipairs(rows) do
    self.requested[row.itemId] = row.quantity
  end

  self:RegisterEvents(apiMode)
  self:AdvanceQueue()
  return true, string.format("Scanning %d item%s via Blizzard AH (%s)...",
    #rows, #rows == 1 and "" or "s", apiMode == "modern" and "C_AuctionHouse" or "Classic AH")
end
