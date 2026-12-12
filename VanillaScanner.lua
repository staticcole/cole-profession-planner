SPP.VanillaScanner = SPP.VanillaScanner or {}

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local REPLICATE_COOLDOWN_SECONDS = (15 * 60) + 5
local REPLICATE_FALLBACK_SECONDS = 3.5
local ITEM_TIMEOUT_SECONDS = 4.0
local BROWSE_TIMEOUT_SECONDS = 8.0
local QUERY_RETRY_DELAY = 0.2
local MAX_CLASSIC_PAGES = 10
local CHUNK_LISTINGS_PER_FRAME = 2500

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  if time then return time() end
  return os and os.time and os.time() or 0
end

local function formatAge(seconds)
  seconds = math.max(0, math.floor(seconds or 0))
  if seconds < 60 then return T("just now") end
  local minutes = math.floor(seconds / 60)
  if minutes < 60 then return T("%dm ago", minutes) end
  local hours = math.floor(minutes / 60)
  if hours < 24 then return T("%dh ago", hours) end
  return T("%dd ago", math.floor(hours / 24))
end

function SPP.VanillaScanner:FormatAge(seconds)
  return formatAge(seconds)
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
  return self.active == true or self.fullScanActive == true
end

function SPP.VanillaScanner:GetFullScanMeta()
  return ColeProfessionPlannerDB and ColeProfessionPlannerDB.fullScanMeta or nil
end

function SPP.VanillaScanner:GetFullScanAgeText()
  local meta = self:GetFullScanMeta()
  if not meta or not meta.timestamp then return T("never") end
  return formatAge(currentTime() - meta.timestamp)
end

function SPP.VanillaScanner:GetStoredPrice(itemId)
  local bestRecord, bestSource
  local fullRecords = ColeProfessionPlannerDB and ColeProfessionPlannerDB.fullScanPrices
  local fullRec = fullRecords and fullRecords[itemId]
  if fullRec and fullRec.price and fullRec.price > 0 then
    bestRecord, bestSource = fullRec, "Cole AH Scan"
  end

  local itemRecords = ColeProfessionPlannerDB and ColeProfessionPlannerDB.vanillaPrices
  local itemRec = itemRecords and itemRecords[itemId]
  if itemRec then
    local itemTs = itemRec.timestamp or 0
    local bestTs = bestRecord and bestRecord.timestamp or 0
    if itemRec.price and itemRec.price > 0 then
      if not bestRecord or (itemTs >= bestTs) then
        bestRecord, bestSource = itemRec, "Cole AH Scan"
      end
    elseif (itemRec.available or 0) == 0 and bestRecord and itemTs >= bestTs then
      -- A newer targeted scan explicitly confirmed this item has 0 listings on the AH.
      return nil, itemRec, "Cole AH Scan"
    end
  end

  if bestRecord then
    return bestRecord.price, bestRecord, bestSource
  end
  return nil
end

function SPP.VanillaScanner:GetStoredPriceAgeSeconds(itemId)
  local _, record = self:GetStoredPrice(itemId)
  if not record or not record.timestamp then return nil end
  return math.max(0, currentTime() - record.timestamp)
end

function SPP.VanillaScanner:GetStoredPriceAgeDays(itemId)
  local ageSeconds = self:GetStoredPriceAgeSeconds(itemId)
  if not ageSeconds then return nil end
  return math.floor(ageSeconds / 86400)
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

function SPP.VanillaScanner:RegisterEvents(mode, fullScanKind)
  local frame = self:EnsureEventFrame()
  if not frame or not frame.RegisterEvent then return end
  if frame.UnregisterAllEvents then frame:UnregisterAllEvents() end
  pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_CLOSED")
  if fullScanKind == "browse" then
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  elseif fullScanKind == "replicate" then
    pcall(frame.RegisterEvent, frame, "REPLICATE_ITEM_LIST_UPDATE")
  elseif fullScanKind == "classic-getall" then
    pcall(frame.RegisterEvent, frame, "AUCTION_ITEM_LIST_UPDATE")
  elseif mode == "modern" then
    pcall(frame.RegisterEvent, frame, "COMMODITY_SEARCH_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  elseif mode == "classic" then
    pcall(frame.RegisterEvent, frame, "AUCTION_ITEM_LIST_UPDATE")
  end
end

function SPP.VanillaScanner:UnregisterEvents()
  if self.eventFrame then
    if self.eventFrame.UnregisterAllEvents then self.eventFrame:UnregisterAllEvents() end
    if self.eventFrame.SetScript then self.eventFrame:SetScript("OnUpdate", nil) end
  end
end

local function scheduleAfter(delay, callback)
  if C_Timer and C_Timer.After then
    C_Timer.After(delay, callback)
  else
    callback()
  end
end

function SPP.VanillaScanner:NotifyFullScanProgress(itemCount, detailText)
  if SPP.CraftList and SPP.CraftList.UpdateFullScanButton then
    SPP.CraftList:UpdateFullScanButton(true, itemCount, detailText)
  end
  if SPP.UI and SPP.UI.OnFullScanProgress then
    SPP.UI:OnFullScanProgress(itemCount, detailText)
  end
end

function SPP.VanillaScanner:FinishFullScan(cancelledReason)
  if not self.fullScanActive then return 0 end
  self.fullScanActive = false
  self.fullScanGeneration = (self.fullScanGeneration or 0) + 1
  self:UnregisterEvents()

  local collected = self.fullScanCollected or {}
  local modeLabel = self.fullScanKind or "browse"
  local listingCount = self.fullScanListings or 0
  local now = currentTime()
  local itemCount = 0

  if ColeProfessionPlannerDB then
    ColeProfessionPlannerDB.fullScanPrices = ColeProfessionPlannerDB.fullScanPrices or {}
    -- Replace prices cleanly when full scan succeeded with data, or merge partial results on cancel
    if not cancelledReason and next(collected) ~= nil then
      if wipe then
        wipe(ColeProfessionPlannerDB.fullScanPrices)
        if ColeProfessionPlannerDB.vanillaPrices then wipe(ColeProfessionPlannerDB.vanillaPrices) end
      else
        ColeProfessionPlannerDB.fullScanPrices = {}
        ColeProfessionPlannerDB.vanillaPrices = {}
      end
    end
    for itemId, entry in pairs(collected) do
      if entry.price and entry.price > 0 then
        local avail = tonumber(entry.available) or 0
        if avail <= 0 then avail = 1 end
        ColeProfessionPlannerDB.fullScanPrices[itemId] = {
          price = entry.price,
          available = avail,
          timestamp = now
        }
        itemCount = itemCount + 1
      end
    end
    if itemCount > 0 then
      ColeProfessionPlannerDB.fullScanMeta = {
        timestamp = now,
        itemCount = itemCount,
        listingCount = listingCount > 0 and listingCount or itemCount,
        mode = modeLabel
      }
    end
  end

  self.fullScanCollected = nil
  self.fullScanKind = nil
  self.fullScanListings = 0
  self.fullScanWaitingMore = false
  self.fullScanBrowseCursor = 0

  if SPP.Price and SPP.Price.ClearCache then SPP.Price:ClearCache() end
  if SPP.CraftList and SPP.CraftList.UpdateFullScanButton then
    SPP.CraftList:UpdateFullScanButton(false, itemCount)
  end
  if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
  if SPP.CraftList and SPP.CraftList.UpdateManager then SPP.CraftList:UpdateManager() end

  if cancelledReason then
    print("|cff75c94fCole:|r " .. T("Full AH scan stopped (%s); saved %d items.", cancelledReason, itemCount))
  else
    print("|cff75c94fCole:|r " .. T("Full AH scan complete — %d items priced (%s).", itemCount, modeLabel))
  end

  if SPP.UI and SPP.UI.OnFullScanComplete then
    SPP.UI:OnFullScanComplete(itemCount, cancelledReason)
  end
  return itemCount
end

function SPP.VanillaScanner:RecordFullScanItem(itemId, unitPrice, quantity)
  itemId = tonumber(itemId)
  unitPrice = tonumber(unitPrice)
  quantity = tonumber(quantity) or 0
  if not itemId or not unitPrice or unitPrice <= 0 then return end
  if quantity <= 0 then quantity = 1 end
  local collected = self.fullScanCollected
  local existing = collected[itemId]
  if not existing then
    collected[itemId] = { price = unitPrice, available = quantity }
    self.fullScanUniqueCount = (self.fullScanUniqueCount or 0) + 1
  else
    if unitPrice < existing.price then existing.price = unitPrice end
    existing.available = (existing.available or 0) + quantity
  end
end

function SPP.VanillaScanner:ProcessBrowseResults(addedResults)
  if not self.fullScanActive or self.fullScanKind ~= "browse" then return end
  local rows = addedResults
  if not rows and C_AuctionHouse and C_AuctionHouse.GetBrowseResults then
    rows = C_AuctionHouse.GetBrowseResults()
    -- Reset cursor when reading full snapshot from GetBrowseResults
    local startIdx = (self.fullScanBrowseCursor or 0) + 1
    for index = startIdx, #(rows or {}) do
      local row = rows[index]
      local itemId = row and row.itemKey and row.itemKey.itemID
      local minPrice = row and row.minPrice
      local qty = row and row.totalQuantity or 1
      if itemId and minPrice and minPrice > 0 then
        self:RecordFullScanItem(itemId, minPrice, qty)
        self.fullScanListings = (self.fullScanListings or 0) + 1
      end
    end
    self.fullScanBrowseCursor = #(rows or {})
  else
    for _, row in ipairs(rows or {}) do
      local itemId = row and row.itemKey and row.itemKey.itemID
      local minPrice = row and row.minPrice
      local qty = row and row.totalQuantity or 1
      if itemId and minPrice and minPrice > 0 then
        self:RecordFullScanItem(itemId, minPrice, qty)
        self.fullScanListings = (self.fullScanListings or 0) + 1
      end
    end
    self.fullScanBrowseCursor = (self.fullScanBrowseCursor or 0) + #(rows or {})
  end

  self:NotifyFullScanProgress(self.fullScanUniqueCount or 0,
    T("%d rows", self.fullScanBrowseCursor or 0))
  local hasFull = C_AuctionHouse and C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults()
  if hasFull or not (C_AuctionHouse and C_AuctionHouse.RequestMoreBrowseResults) then
    self:FinishFullScan(nil)
    return
  end

  self.fullScanWaitingMore = true
  self:RequestNextBrowsePage()
end

function SPP.VanillaScanner:RequestNextBrowsePage()
  if not self.fullScanActive or self.fullScanKind ~= "browse" or not self.fullScanWaitingMore then return end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    return
  end
  self.fullScanWaitingMore = false
  local generation = self.fullScanGeneration
  local cursorBefore = self.fullScanBrowseCursor or 0
  local ok = pcall(C_AuctionHouse.RequestMoreBrowseResults)
  if not ok then
    self:FinishFullScan(nil)
    return
  end
  scheduleAfter(BROWSE_TIMEOUT_SECONDS, function()
    if self.fullScanActive and self.fullScanGeneration == generation and (self.fullScanBrowseCursor or 0) == cursorBefore then
      self:FinishFullScan(nil)
    end
  end)
end

function SPP.VanillaScanner:ProcessReplicateChunk()
  if not self.fullScanActive or self.fullScanKind ~= "replicate" then return end
  local total = C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems() or 0
  if total <= 0 then
    if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and C_AuctionHouse.GetBrowseResults then
      self:StartBrowseFullScan()
      return
    end
    self:FinishFullScan(T("no replicate items returned"))
    return
  end
  local index = self.fullScanChunkIndex or 0
  local stopAt = math.min(total - 1, index + CHUNK_LISTINGS_PER_FRAME - 1)
  local getInfo = C_AuctionHouse.GetReplicateItemInfo
  for i = index, stopAt do
    local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = getInfo(i)
    if itemId and buyoutPrice and buyoutPrice > 0 then
      local qty = (count and count > 0) and count or 1
      -- On modern C_AuctionHouse (8.3+/12.x), commodities report per-unit buyoutPrice and items have count=1.
      self:RecordFullScanItem(itemId, buyoutPrice, qty)
      self.fullScanListings = (self.fullScanListings or 0) + 1
    end
  end
  self.fullScanChunkIndex = stopAt + 1
  self:NotifyFullScanProgress(self.fullScanUniqueCount or 0, string.format("%d/%d", self.fullScanChunkIndex, total))
  if self.fullScanChunkIndex >= total then
    self:FinishFullScan(nil)
  end
end

function SPP.VanillaScanner:ProcessClassicGetAllChunk()
  if not self.fullScanActive or self.fullScanKind ~= "classic-getall" then return end
  local batchCount = GetNumAuctionItems and select(1, GetNumAuctionItems("list")) or 0
  if batchCount <= 0 then
    self:FinishFullScan(nil)
    return
  end
  local index = self.fullScanChunkIndex or 1
  local stopAt = math.min(batchCount, index + CHUNK_LISTINGS_PER_FRAME - 1)
  for i = index, stopAt do
    local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = GetAuctionItemInfo("list", i)
    if not itemId and GetAuctionItemLink then
      local link = GetAuctionItemLink("list", i)
      itemId = link and tonumber(link:match("item:(%d+)")) or nil
    end
    if itemId and buyoutPrice and buyoutPrice > 0 and count and count > 0 then
      self:RecordFullScanItem(itemId, math.floor((buyoutPrice / count) + 0.5), count)
      self.fullScanListings = (self.fullScanListings or 0) + 1
    end
  end
  self.fullScanChunkIndex = stopAt + 1
  self:NotifyFullScanProgress(self.fullScanUniqueCount or 0, string.format("%d/%d", stopAt, batchCount))
  if self.fullScanChunkIndex > batchCount then
    self:FinishFullScan(nil)
  end
end

function SPP.VanillaScanner:StartBrowseFullScan()
  if not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and C_AuctionHouse.GetBrowseResults) then
    return false, T("Blizzard Auction House browse API is unavailable")
  end
  self.fullScanActive = true
  self.fullScanKind = "browse"
  self.fullScanBrowseCursor = 0
  self.fullScanWaitingMore = false
  self:RegisterEvents("modern", "browse")
  self:NotifyFullScanProgress(self.fullScanUniqueCount or 0, T("starting..."))
  local generation = self.fullScanGeneration
  local ok, err = pcall(C_AuctionHouse.SendBrowseQuery, {
    searchString = "",
    sorts = {},
    filters = {},
    itemClassFilters = {}
  })
  if not ok then
    self.fullScanActive = false
    self:UnregisterEvents()
    return false, T("Full AH browse failed: %s", tostring(err))
  end
  scheduleAfter(BROWSE_TIMEOUT_SECONDS, function()
    if self.fullScanActive and self.fullScanKind == "browse"
      and self.fullScanGeneration == generation and (self.fullScanBrowseCursor or 0) == 0 then
      self:FinishFullScan(T("timed out waiting for AH results"))
    end
  end)
  return true, T("Full AH scan started via Blizzard AH...")
end

function SPP.VanillaScanner:StartFullScan()
  if not self:IsAuctionHouseOpen() then
    return false, T("Open the Auction House before starting a full scan")
  end
  if self:IsScanning() then
    return false, T("An AH scan is already running (/cole scan stop to cancel)")
  end

  self.fullScanCollected = {}
  self.fullScanUniqueCount = 0
  self.fullScanListings = 0
  self.fullScanBrowseCursor = 0
  self.fullScanWaitingMore = false
  self.fullScanReplicateReceived = false
  self.fullScanGeneration = (self.fullScanGeneration or 0) + 1

  -- 1. Modern Blizzard AH (WoW Forever 1.60.1 & Retail): fast single-shot ReplicateItems (15m cooldown)
  -- with automatic fallback to paginated SendBrowseQuery when ReplicateItems is on cooldown.
  if C_AuctionHouse and C_AuctionHouse.ReplicateItems and C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetReplicateItemInfo then
    local lastRep = ColeProfessionPlannerDB and ColeProfessionPlannerDB.lastReplicateAt or 0
    local repReady = (currentTime() - lastRep) >= REPLICATE_COOLDOWN_SECONDS
    if repReady then
      self.fullScanActive = true
      self.fullScanKind = "replicate"
      self.fullScanChunkIndex = 0
      self:RegisterEvents("modern", "replicate")
      self:NotifyFullScanProgress(0, T("fast AH dump..."))
      local generation = self.fullScanGeneration
      local ok = pcall(C_AuctionHouse.ReplicateItems)
      if ok then
        scheduleAfter(REPLICATE_FALLBACK_SECONDS, function()
          if self.fullScanActive and self.fullScanKind == "replicate"
            and self.fullScanGeneration == generation and not self.fullScanReplicateReceived then
            if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and C_AuctionHouse.GetBrowseResults then
              self:StartBrowseFullScan()
            else
              self:FinishFullScan(T("fast AH scan on cooldown"))
            end
          end
        end)
        return true, T("Fast full AH scan started...")
      end
      self.fullScanActive = false
      self:UnregisterEvents()
    end
  end

  -- 2. Modern Blizzard AH fallback: paginated BrowseQuery (no cooldown)
  if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and C_AuctionHouse.GetBrowseResults then
    return self:StartBrowseFullScan()
  end

  -- 3. Classic AH (TBC 2.5.6): QueryAuctionItems getAll
  if QueryAuctionItems and GetNumAuctionItems and GetAuctionItemInfo then
    local _, canGetAll = true, true
    if CanSendAuctionQuery then _, canGetAll = CanSendAuctionQuery() end
    if not canGetAll then
      return false, T("Full AH scan is on Blizzard's 15-minute cooldown. Use Refresh range prices instead.")
    end
    self.fullScanActive = true
    self.fullScanKind = "classic-getall"
    self.fullScanChunkIndex = 1
    self:RegisterEvents("classic", "classic-getall")
    self:NotifyFullScanProgress(0, T("downloading AH..."))
    local ok, err = pcall(QueryAuctionItems, "", nil, nil, 0, nil, nil, true, false, nil)
    if not ok then
      self.fullScanActive = false
      self:UnregisterEvents()
      return false, T("Classic full AH scan failed: %s", tostring(err))
    end
    return true, T("Full Classic AH scan started...")
  end

  return false, T("Blizzard Auction House API is unavailable")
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
  if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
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
    print("|cff75c94fCole:|r " .. T("Blizzard AH scan stopped (%s); saved %d of %d items.",
      cancelledReason, captured, scannedCount))
  elseif isCraftShopping then
    print("|cff75c94fCole:|r " .. T("Blizzard AH scan captured %d craft list items.", captured))
  else
    print("|cff75c94fCole:|r " .. T("Blizzard AH scan captured %d items; recalculating the route.", captured))
  end

  if SPP.UI and SPP.UI.OnAuctionPricesUpdated then
    SPP.UI:OnAuctionPricesUpdated(captured, isCraftShopping, "Blizzard AH")
  end
  return captured
end

function SPP.VanillaScanner:Cancel(reason)
  if self.fullScanActive then
    self:FinishFullScan(reason or T("cancelled"))
    return true, T("Full AH scan stopped")
  end
  if not self.active then return false, T("No Blizzard AH scan is currently running") end
  self:Finish(reason or T("cancelled"))
  return true, T("Blizzard AH scan stopped")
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
    if self.fullScanActive then self:FinishFullScan(T("Auction House closed")) end
    if self.active then self:Finish(T("Auction House closed")) end
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    self:ProcessBrowseResults(nil)
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    self:ProcessBrowseResults(arg1)
  elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
    if self.fullScanActive and self.fullScanKind == "replicate" then
      self.fullScanReplicateReceived = true
      if ColeProfessionPlannerDB then
        ColeProfessionPlannerDB.lastReplicateAt = currentTime()
      end
      self:ProcessReplicateChunk()
      if self.fullScanActive then
        if self.eventFrame and self.eventFrame.SetScript then
          self.eventFrame:SetScript("OnUpdate", function()
            self:ProcessReplicateChunk()
          end)
        else
          while self.fullScanActive do self:ProcessReplicateChunk() end
        end
      end
    end
  elseif event == "AUCTION_ITEM_LIST_UPDATE" then
    if self.fullScanActive and self.fullScanKind == "classic-getall" then
      if self.eventFrame and self.eventFrame.SetScript then
        self.eventFrame:SetScript("OnUpdate", function()
          self:ProcessClassicGetAllChunk()
        end)
      else
        while self.fullScanActive do self:ProcessClassicGetAllChunk() end
      end
    else
      self:HandleClassicListUpdate()
    end
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    self:HandleModernCommodityResults(arg1)
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    self:HandleModernItemResults(arg1)
  elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
    if self.fullScanActive and self.fullScanKind == "browse" and self.fullScanWaitingMore then
      self:RequestNextBrowsePage()
    elseif self.active and self.waitingForThrottle then
      self.waitingForThrottle = false
      self:SendCurrentQuery()
    end
  end
end

function SPP.VanillaScanner:Start(plan)
  local apiMode = self:GetApiMode()
  if not apiMode then return false, T("Blizzard Auction House API is unavailable") end
  if not self:IsAuctionHouseOpen() then return false, T("Open the Auction House before starting the scan") end
  if self:IsScanning() then return false, T("A Blizzard AH scan is already in progress (/cole scan stop to cancel)") end

  local rows, unresolved = SPP.Auctionator:GetShoppingRows(plan, true)
  if apiMode == "modern" and #unresolved > 0 then
    -- Modern C_AuctionHouse queries by numeric itemId and does not require cached item names.
    for _, itemId in ipairs(unresolved) do
      local qty = plan and plan.shopping and plan.shopping[itemId] or 1
      table.insert(rows, { itemId = itemId, name = T("Item %s", tostring(itemId)), quantity = math.ceil(qty) })
    end
  elseif #unresolved > 0 and #rows == 0 then
    return false, T("Missing item names for IDs: %s", table.concat(unresolved, ", "))
  end
  if #rows == 0 then
    return false, T("All required materials are sold by vendors; no auction scan is needed.")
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
  local fmt = #rows == 1 and "Scanning %d item via Blizzard AH (%s)..." or "Scanning %d items via Blizzard AH (%s)..."
  return true, T(fmt, #rows, apiMode == "modern" and "C_AuctionHouse" or "Classic AH")
end

-- Batch one-click multi-item search using Blizzard's C_AuctionHouse.SearchForItemKeys
function SPP.VanillaScanner:HasBatchItemKeySearch()
  return C_AuctionHouse ~= nil
    and C_AuctionHouse.SearchForItemKeys ~= nil
    and C_AuctionHouse.MakeItemKey ~= nil
end

function SPP.VanillaScanner:SearchItemKeys(itemIds, label)
  if not self:IsAuctionHouseOpen() then
    return false, T("Open the Auction House first")
  end
  if not self:HasBatchItemKeySearch() then
    return false, T("Batch item search requires the modern Blizzard Auction House")
  end
  local seen, keys = {}, {}
  for _, rawId in ipairs(itemIds or {}) do
    local itemId = tonumber(rawId)
    if itemId and not seen[itemId] and not (SPP.Data and SPP.Data.IsStandardVendorReagent and SPP.Data:IsStandardVendorReagent(itemId)) then
      seen[itemId] = true
      table.insert(keys, C_AuctionHouse.MakeItemKey(itemId))
      if #keys >= 100 then break end
    end
  end
  if #keys == 0 then
    return false, T("All required materials are sold by vendors; no auction search is needed.")
  end
  if AuctionHouseFrame and AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
    pcall(AuctionHouseFrame.SetDisplayMode, AuctionHouseFrame, AuctionHouseFrameDisplayMode.Buy)
  end
  local sorts = {}
  if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
    sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  end
  local ok, err = pcall(C_AuctionHouse.SearchForItemKeys, keys, sorts)
  if not ok then
    return false, T("Auction House batch search failed: %s", tostring(err))
  end
  local fmt = #keys == 1 and "Showing %d material at the Auction House%s." or "Showing %d materials at the Auction House%s."
  return true, T(fmt, #keys, label and T(" for %s", label) or "")
end

function SPP.VanillaScanner:GetRecipeAuctionReagentIds(recipe, selected)
  local ids, seen = {}, {}
  local function addId(id)
    id = tonumber(id)
    if id and not seen[id] and not (SPP.Data and SPP.Data.IsStandardVendorReagent and SPP.Data:IsStandardVendorReagent(id)) then
      seen[id] = true
      table.insert(ids, id)
    end
  end
  if recipe and recipe[SPP.R.REAGENTS] then
    local reagents = recipe[SPP.R.REAGENTS]
    for i = 1, #reagents, 2 do addId(reagents[i]) end
  elseif selected and selected.reagents then
    for _, reagent in ipairs(selected.reagents) do addId(reagent.itemId) end
  end
  return ids
end

function SPP.VanillaScanner:SearchRecipeReagents(recipe, selected)
  local name = (recipe and SPP.Data:GetRecipeName(recipe)) or (selected and selected.name) or T("recipe")
  local itemIds = self:GetRecipeAuctionReagentIds(recipe, selected)
  if #itemIds == 0 then
    return false, T("All reagents for %s are sold by vendors.", name)
  end
  if not self:IsAuctionHouseOpen() then
    return false, T("Open the Auction House to search reagents for %s.", name)
  end
  if self:HasBatchItemKeySearch() then
    return self:SearchItemKeys(itemIds, name)
  end
  local shopping = {}
  if recipe and recipe[SPP.R.REAGENTS] then
    local reagents = recipe[SPP.R.REAGENTS]
    for i = 1, #reagents, 2 do
      local id, qty = reagents[i], reagents[i + 1]
      if not (SPP.Data and SPP.Data.IsStandardVendorReagent and SPP.Data:IsStandardVendorReagent(id)) then
        shopping[id] = (shopping[id] or 0) + (qty or 1)
      end
    end
  elseif selected and selected.reagents then
    for _, reagent in ipairs(selected.reagents) do
      local id = reagent.itemId
      if id and not (SPP.Data and SPP.Data.IsStandardVendorReagent and SPP.Data:IsStandardVendorReagent(id)) then
        shopping[id] = (shopping[id] or 0) + (reagent.quantity or 1)
      end
    end
  end
  return SPP.Auctionator:Search({
    profession = (recipe and recipe[SPP.R.PROFESSION]) or "craft",
    fromSkill = 1, toSkill = 1,
    shopping = shopping,
    craftShopping = true
  })
end

-- Passive AH listener: automatically refreshes cached prices whenever the player manually browses/searches items
function SPP.VanillaScanner:RecordPassivePrices(pricesByItem)
  if not ColeProfessionPlannerDB or not pricesByItem then return 0 end
  local now = currentTime()
  ColeProfessionPlannerDB.vanillaPrices = ColeProfessionPlannerDB.vanillaPrices or {}
  local fullPrices = ColeProfessionPlannerDB.fullScanPrices
  local updated = 0
  for itemId, entry in pairs(pricesByItem) do
    local price = entry and tonumber(entry.price)
    if itemId and price and price > 0 then
      local avail = tonumber(entry.available) or 0
      if avail <= 0 then avail = 1 end
      local rec = {
        price = price,
        available = avail,
        timestamp = now
      }
      ColeProfessionPlannerDB.vanillaPrices[itemId] = rec
      if fullPrices then
        fullPrices[itemId] = {
          price = price,
          available = avail,
          timestamp = now
        }
      end
      updated = updated + 1
    end
  end
  if updated > 0 then
    if SPP.Price and SPP.Price.ClearCache then SPP.Price:ClearCache() end
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if SPP.CraftList and SPP.CraftList.UpdateManager then SPP.CraftList:UpdateManager() end
    if SPP.UI and SPP.UI.frame and SPP.UI.frame.IsShown and SPP.UI.frame:IsShown() then
      SPP.UI:Refresh()
    end
  end
  return updated
end

function SPP.VanillaScanner:HandlePassiveEvent(event, arg1)
  if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if self.fullScanActive then return end
    if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
    local prices = {}
    for _, row in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
      local itemId = row and row.itemKey and row.itemKey.itemID
      local minPrice = row and row.minPrice
      if itemId and minPrice and minPrice > 0 then
        local qty = tonumber(row.totalQuantity) or 0
        if qty <= 0 then qty = 1 end
        local cur = prices[itemId]
        if not cur then
          prices[itemId] = { price = minPrice, available = qty }
        else
          if minPrice < cur.price then cur.price = minPrice end
          cur.available = cur.available + qty
        end
      end
    end
    self:RecordPassivePrices(prices)
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    if self.fullScanActive then return end
    local prices = {}
    for _, row in ipairs(arg1 or {}) do
      local itemId = row and row.itemKey and row.itemKey.itemID
      local minPrice = row and row.minPrice
      if itemId and minPrice and minPrice > 0 then
        local qty = tonumber(row.totalQuantity) or 0
        if qty <= 0 then qty = 1 end
        local cur = prices[itemId]
        if not cur then
          prices[itemId] = { price = minPrice, available = qty }
        else
          if minPrice < cur.price then cur.price = minPrice end
          cur.available = cur.available + qty
        end
      end
    end
    self:RecordPassivePrices(prices)
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    if self.active then return end
    local itemId = tonumber(arg1)
    if not itemId or not (C_AuctionHouse and C_AuctionHouse.GetNumCommoditySearchResults) then return end
    local count = C_AuctionHouse.GetNumCommoditySearchResults(itemId) or 0
    local minUnit, totalAvail = nil, 0
    for i = 1, count do
      local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemId, i)
      local qty = info and tonumber(info.quantity) or 0
      local unit = info and tonumber(info.unitPrice) or 0
      if qty > 0 and unit > 0 then
        totalAvail = totalAvail + qty
        if not minUnit or unit < minUnit then minUnit = unit end
      end
    end
    if minUnit then
      self:RecordPassivePrices({ [itemId] = { price = minUnit, available = totalAvail } })
    end
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    if self.active then return end
    local itemId = type(arg1) == "table" and arg1.itemID or tonumber(arg1)
    if not itemId or not (C_AuctionHouse and C_AuctionHouse.GetNumItemSearchResults) then return end
    local count = C_AuctionHouse.GetNumItemSearchResults(arg1) or 0
    local minUnit, totalAvail = nil, 0
    for i = 1, count do
      local info = C_AuctionHouse.GetItemSearchResultInfo(arg1, i)
      local buyout = info and tonumber(info.buyoutAmount) or 0
      local qty = info and tonumber(info.quantity) or 1
      if buyout > 0 and qty > 0 then
        local unit = math.floor((buyout / qty) + 0.5)
        totalAvail = totalAvail + qty
        if not minUnit or unit < minUnit then minUnit = unit end
      end
    end
    if minUnit then
      self:RecordPassivePrices({ [itemId] = { price = minUnit, available = totalAvail } })
    end
  elseif event == "AUCTION_ITEM_LIST_UPDATE" then
    if self.active or self.fullScanActive then return end
    if not (GetNumAuctionItems and GetAuctionItemInfo) then return end
    local batchCount = select(1, GetNumAuctionItems("list")) or 0
    if batchCount <= 0 or batchCount > 100 then return end
    local prices = {}
    for i = 1, batchCount do
      local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = GetAuctionItemInfo("list", i)
      if not itemId and GetAuctionItemLink then
        local link = GetAuctionItemLink("list", i)
        itemId = link and tonumber(link:match("item:(%d+)")) or nil
      end
      if itemId and buyoutPrice and buyoutPrice > 0 and count and count > 0 then
        local unit = math.floor((buyoutPrice / count) + 0.5)
        local cur = prices[itemId]
        if not cur then
          prices[itemId] = { price = unit, available = count }
        else
          if unit < cur.price then cur.price = unit end
          cur.available = cur.available + count
        end
      end
    end
    self:RecordPassivePrices(prices)
  end
end

function SPP.VanillaScanner:InstallPassiveListener()
  if self.passiveInstalled or not CreateFrame then return end
  self.passiveInstalled = true
  local frame = CreateFrame("Frame")
  self.passiveFrame = frame
  if frame.RegisterEvent then
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    pcall(frame.RegisterEvent, frame, "COMMODITY_SEARCH_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
    pcall(frame.RegisterEvent, frame, "AUCTION_ITEM_LIST_UPDATE")
  end
  if frame.SetScript then
    frame:SetScript("OnEvent", function(_, event, arg1)
      self:HandlePassiveEvent(event, arg1)
    end)
  end
end

-- Item & recipe tooltip price integration (standard Blizzard tooltip typography & coin icons)
function SPP.VanillaScanner:IsTooltipEnabled()
  if not ColeProfessionPlannerDB then return true end
  return ColeProfessionPlannerDB.showTooltipPrices ~= false
end

local function formatTooltipCoins(copper)
  if SPP.FormatCoinText then return SPP:FormatCoinText(copper) end
  return SPP:FormatMoney(copper)
end

local function formatDiscountPct(pct)
  return pct == 0 and "0%" or string.format("-%d%%", pct)
end

local function addDiscountVariantsLine(tooltip, prefix, activePct, priceForPct)
  local labels, values, seen = {}, {}, {}
  local activePrice = priceForPct(activePct)
  for _, pct in ipairs({ 0, 10, 20 }) do
    if pct ~= activePct then
      local val = priceForPct(pct)
      if val and val ~= activePrice and not seen[val] then
        seen[val] = true
        table.insert(labels, formatDiscountPct(pct))
        table.insert(values, formatTooltipCoins(val))
      end
    end
  end
  if #labels > 0 then
    tooltip:AddDoubleLine(
      string.format("%s (%s)", prefix, table.concat(labels, " / ")),
      table.concat(values, " / "),
      0.8, 0.8, 0.8, 0.9, 0.9, 0.9
    )
  end
end

function SPP.VanillaScanner:AppendRecipePricing(tooltip, recipe)
  if not tooltip or not recipe or not SPP.Price then return false end
  local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or nil
  local available = SPP.Client and SPP.Client.GetAvailableProfessions and SPP.Client:GetAvailableProfessions() or nil
  local ranks = SPP.Client and SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or nil
  local recipeProf = recipe[SPP.R.PROFESSION]
  if available and not next(available) then available = nil end
  if available and recipeProf then available[recipeProf] = true end
  local priceOpts = {
    maxExpansion = (SPP.UI and SPP.UI.expansion) or (client and client.expansion) or 2,
    maxPhase = (SPP.UI and SPP.UI.phase) or (client and client.phase) or 6,
    availableProfessions = available,
    professionRanks = ranks,
    activeProfession = recipeProf,
    activeSkill = math.max((ranks and recipeProf and ranks[recipeProf]) or 0, recipe[SPP.R.LEARN] or 1)
  }
  local craftCost = SPP.Price.GetRecipeCost and SPP.Price:GetRecipeCost(recipe, priceOpts) or nil
  local profit, profitDetails = SPP.Price.GetRecipeProfit and SPP.Price:GetRecipeProfit(recipe, priceOpts) or nil
  if not craftCost and not profit then return false end

  if craftCost then
    local activePct = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    local cost0, hasVendorReagent = nil, false
    if SPP.Price and SPP.Price.GetRecipeCostWithDiscount then
      cost0, hasVendorReagent = SPP.Price:GetRecipeCostWithDiscount(recipe, priceOpts, 0)
    end
    local costLabel = (hasVendorReagent and activePct > 0)
      and T("Craft Cost (-%d%%)", activePct) or T("Craft Cost")
    tooltip:AddDoubleLine(costLabel, formatTooltipCoins(craftCost), 1, 0.82, 0, 1, 1, 1)
    if hasVendorReagent and cost0 then
      addDiscountVariantsLine(tooltip, T("Craft Cost"), activePct, function(pct)
        local c = SPP.Price:GetRecipeCostWithDiscount(recipe, priceOpts, pct)
        return c
      end)
    end
  end
  if profitDetails and profitDetails.grossRevenue then
    tooltip:AddDoubleLine(T("Auction Value"), formatTooltipCoins(profitDetails.grossRevenue), 1, 0.82, 0, 1, 1, 1)
  end
  if profit then
    local sign = profit >= 0 and "+" or "-"
    local marginText = profitDetails and profitDetails.margin
      and string.format(" (%s%.0f%%)", profit >= 0 and "+" or "", profitDetails.margin * 100) or ""
    local r, g, b = profit >= 0 and 0.1 or 1, profit >= 0 and 1 or 0.25, profit >= 0 and 0.1 or 0.25
    tooltip:AddDoubleLine(
      T("Craft Profit"),
      sign .. formatTooltipCoins(math.abs(profit)) .. marginText,
      1, 0.82, 0, r, g, b
    )
  end
  if SPP.Disenchant and SPP.Disenchant.EvaluateRecipe then
    local de = SPP.Disenchant:EvaluateRecipe(recipe, priceOpts)
    if de and de.deGross then
      tooltip:AddDoubleLine(T("Disenchant Value"), formatTooltipCoins(de.deGross), 0.72, 0.52, 1, 1, 1, 1)
      if de.deProfit then
        local sign = de.deProfit >= 0 and "+" or "-"
        local marginText = de.deMargin
          and string.format(" (%s%.0f%%)", de.deProfit >= 0 and "+" or "", de.deMargin * 100) or ""
        local r, g, b = de.deProfit >= 0 and 0.1 or 1, de.deProfit >= 0 and 1 or 0.25, de.deProfit >= 0 and 0.1 or 0.25
        tooltip:AddDoubleLine(
          T("DE Profit"),
          sign .. formatTooltipCoins(math.abs(de.deProfit)) .. marginText,
          0.72, 0.52, 1, r, g, b
        )
      end
    end
  end
  return true
end

local function isPlannerPreview(tooltip)
  local ui = SPP.UI
  if not ui or not tooltip then return false end
  if tooltip == ui.formulaTip then return true end
  return tooltip == GameTooltip and ui.previewOwner and tooltip.GetOwner and tooltip:GetOwner() == ui.previewOwner
end

function SPP.VanillaScanner:AppendRecipeTooltip(tooltip, spellId)
  if isPlannerPreview(tooltip) then return false end
  if not tooltip or not spellId or not self:IsTooltipEnabled() then return false end
  local recipe = SPP.Data and SPP.Data.GetRecipeBySpellId and SPP.Data:GetRecipeBySpellId(spellId) or nil
  if not recipe then return false end
  return self:AppendRecipePricing(tooltip, recipe)
end

function SPP.VanillaScanner:GetCraftedItemPricing(itemId)
  if not itemId or not SPP.Data or not SPP.Data.outputs or not SPP.Price or not SPP.Price.GetRecipeCost then
    return nil
  end
  local recipes = SPP.Data.outputs[itemId]
  if not recipes or #recipes == 0 then return nil end

  local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or nil
  local maxExpansion = (SPP.UI and SPP.UI.expansion) or (client and client.expansion) or 2
  local maxPhase = (SPP.UI and SPP.UI.phase) or (client and client.phase) or 6
  local available = SPP.Client and SPP.Client.GetAvailableProfessions and SPP.Client:GetAvailableProfessions() or nil
  local ranks = SPP.Client and SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or nil
  if available and not next(available) then available = nil end

  local bestNonCd, bestAny = nil, nil
  for _, recipe in ipairs(recipes) do
    local exp = recipe[SPP.R.EXPANSION] or 1
    local phase = recipe[SPP.R.PHASE] or 1
    if not SPP.Data.IsAvailable or SPP.Data:IsAvailable(exp, phase, maxExpansion, maxPhase) then
      local recipeProf = recipe[SPP.R.PROFESSION]
      local profAvail = available
      if available and recipeProf and not available[recipeProf] then
        profAvail = {}
        for k, v in pairs(available) do profAvail[k] = v end
        profAvail[recipeProf] = true
      end
      local priceOpts = {
        maxExpansion = maxExpansion,
        maxPhase = maxPhase,
        availableProfessions = profAvail,
        professionRanks = ranks,
        activeProfession = recipeProf,
        activeSkill = math.max((ranks and recipeProf and ranks[recipeProf]) or 0, recipe[SPP.R.LEARN] or 1)
      }
      local craftCost = SPP.Price:GetRecipeCost(recipe, priceOpts)
      if craftCost and craftCost > 0 then
        local outputQty = math.max(1, tonumber(recipe[SPP.R.OUTPUT_QTY]) or 1)
        local unitCost = craftCost / outputQty
        local isCd = SPP.Data.IsCooldownRecipe and SPP.Data:IsCooldownRecipe(recipe) or false
        local candidate = {
          recipe = recipe,
          priceOpts = priceOpts,
          craftCost = craftCost,
          outputQty = outputQty,
          unitCost = unitCost
        }
        if not isCd then
          if not bestNonCd or unitCost < bestNonCd.unitCost then bestNonCd = candidate end
        end
        if not bestAny or unitCost < bestAny.unitCost then bestAny = candidate end
      end
    end
  end

  return bestNonCd or bestAny
end

local function isBoundLineText(text)
  if type(text) ~= "string" or text == "" then return false end
  local clean = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if (ITEM_SOULBOUND and clean == ITEM_SOULBOUND)
    or (ITEM_BIND_ON_PICKUP and clean == ITEM_BIND_ON_PICKUP)
    or (ITEM_BIND_QUEST and clean == ITEM_BIND_QUEST)
    or (ITEM_ACCOUNTBOUND and clean == ITEM_ACCOUNTBOUND)
    or (ITEM_BNETACCOUNTBOUND and clean == ITEM_BNETACCOUNTBOUND) then
    return true
  end
  if clean == "Soulbound" or clean == "Binds when picked up"
    or clean == "Персональный предмет" or clean == "Становится персональным при получении" then
    return true
  end
  return false
end

local function isTooltipItemBound(tooltip, data, itemId, itemLink)
  if type(data) == "table" and type(data.lines) == "table" then
    for i = 1, math.min(#data.lines, 8) do
      local line = data.lines[i]
      if line and isBoundLineText(line.leftText) then return true end
    end
  end
  if tooltip and tooltip.NumLines and tooltip.GetName then
    local name = tooltip:GetName()
    if name then
      local numLines = math.min(tooltip:NumLines() or 0, 8)
      for i = 2, numLines do
        local fs = _G and _G[name .. "TextLeft" .. i]
        if fs and fs.GetText and isBoundLineText(fs:GetText()) then return true end
      end
    end
  end
  local ref = itemLink or itemId
  if ref then
    local bindType = nil
    if C_Item and C_Item.GetItemInfo then
      local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bt = pcall(C_Item.GetItemInfo, ref)
      if ok then bindType = bt end
    elseif GetItemInfo then
      local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bt = pcall(GetItemInfo, ref)
      if ok then bindType = bt end
    end
    if bindType == 1 or bindType == 4 then return true end
  end
  return false
end

function SPP.VanillaScanner:AppendItemTooltip(tooltip, itemId, itemLink, tooltipData)
  if isPlannerPreview(tooltip) then return end
  if not tooltip or not itemId or not self:IsTooltipEnabled() then return end
  -- The route already accounts for selected inventory. Do not subtract bags
  -- again or query a bulk price from a single-item tooltip.
  local plan = SPP.UI and SPP.UI.plan
  local planned = plan and not plan.priceDiscovery and plan.shopping and plan.shopping[itemId]
  if planned and planned > 0.001 then
    tooltip:AddDoubleLine(T("Planned purchase"), "x" .. math.ceil(planned), 0.45, 0.9, 1, 1, 0.9, 0.55)
  end
  local isBound = isTooltipItemBound(tooltip, tooltipData, itemId, itemLink)
  local vendorBase = SPP.Data and SPP.Data.GetVendorPrice and SPP.Data:GetVendorPrice(itemId)
  local sellPrice = SPP.Data and SPP.Data.GetVendorSellPrice and SPP.Data:GetVendorSellPrice(itemId)
  local price, record, priceProvider, matchKind
  local aucActive = SPP.Price and SPP.Price.IsAuctionatorPricesEnabled and SPP.Price:IsAuctionatorPricesEnabled()
    and SPP.Price.HasAuctionator and SPP.Price:HasAuctionator()
  local isSuffixed = SPP.Price and SPP.Price.HasRandomSuffix and SPP.Price:HasRandomSuffix(itemLink) or false
  if not isBound then
    if aucActive and SPP.Price.GetAuctionatorDirectPrice then
      price, priceProvider, matchKind = SPP.Price:GetAuctionatorDirectPrice(itemId, itemLink)
    end
    if not price then
      price, record, priceProvider = self:GetStoredPrice(itemId)
      if price and isSuffixed then matchKind = "base" end
    end
    if not price and SPP.Price and SPP.Price.GetAuctionPrice then
      price, priceProvider = SPP.Price:GetAuctionPrice(itemId)
      if price and isSuffixed then matchKind = "base" end
    end
  end
  local recipe = SPP.Data and SPP.Data.GetRecipeByItem and SPP.Data:GetRecipeByItem(itemId) or nil
  local crafted = (not recipe) and self:GetCraftedItemPricing(itemId) or nil
  local deMeta = SPP.Disenchant and SPP.Disenchant.GetItemMeta and SPP.Disenchant:GetItemMeta(itemLink or itemId) or nil
  if not price and not (vendorBase and vendorBase > 0) and not sellPrice and not recipe and not crafted and not deMeta then
    return
  end

  if vendorBase and vendorBase > 0 then
    local activePrice, activePct = SPP.Data:GetDiscountedVendorPrice(itemId)
    local leftLabel = activePct > 0 and T("Vendor (-%d%%)", activePct) or T("Vendor")
    tooltip:AddDoubleLine(leftLabel, formatTooltipCoins(activePrice), 1, 0.82, 0, 1, 1, 1)
    addDiscountVariantsLine(tooltip, T("Vendor"), activePct, function(pct)
      return SPP.Data:ApplyVendorDiscount(vendorBase, pct)
    end)
  end

  if price then
    local age = record and record.timestamp and formatAge(currentTime() - record.timestamp) or ""
    local isColeFallback = aucActive and (priceProvider == "Cole AH Scan" or priceProvider == "Blizzard AH")
    local leftLabel
    if isColeFallback then
      if matchKind == "base" then
        leftLabel = T("Auction (Cole, base)")
      elseif age ~= "" then
        leftLabel = T("Auction (Cole, %s)", age)
      else
        leftLabel = T("Auction (Cole)")
      end
    elseif matchKind == "base" then
      leftLabel = age ~= "" and T("Auction (base, %s)", age) or T("Auction (base)")
    else
      leftLabel = age ~= "" and T("Auction (%s)", age) or T("Auction")
    end
    tooltip:AddDoubleLine(leftLabel, formatTooltipCoins(price), 1, 0.82, 0, 1, 1, 1)
  elseif recipe and not isBound then
    tooltip:AddDoubleLine(T("Auction"), T("No AH price"), 1, 0.82, 0, 0.6, 0.6, 0.6)
  end

  if sellPrice and sellPrice > 0 then
    tooltip:AddDoubleLine(T("Vendor Sell"), formatTooltipCoins(sellPrice), 1, 0.82, 0, 1, 1, 1)
  end

  if crafted then
    local isBulk = crafted.outputQty > 10
    local displayCost = isBulk and crafted.craftCost or math.max(1, math.floor(crafted.unitCost + 0.5))
    local activePct = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    local _, hasVendorReagent = nil, false
    if SPP.Price and SPP.Price.GetRecipeCostWithDiscount then
      _, hasVendorReagent = SPP.Price:GetRecipeCostWithDiscount(crafted.recipe, crafted.priceOpts, 0)
    end
    local costLabel
    if isBulk then
      costLabel = (hasVendorReagent and activePct > 0)
        and T("Craft Cost (x%d, -%d%%)", crafted.outputQty, activePct)
        or T("Craft Cost (x%d)", crafted.outputQty)
    else
      costLabel = (hasVendorReagent and activePct > 0)
        and T("Craft Cost (-%d%%)", activePct)
        or T("Craft Cost")
    end
    tooltip:AddDoubleLine(costLabel, formatTooltipCoins(displayCost), 1, 0.82, 0, 1, 1, 1)
    if price and price > 0 then
      local grossRevenue = isBulk and (price * crafted.outputQty) or price
      local netRevenue = math.floor(grossRevenue * 0.95 + 0.5)
      local profit = netRevenue - displayCost
      local sign = profit >= 0 and "+" or "-"
      local marginText = displayCost > 0
        and string.format(" (%s%.0f%%)", profit >= 0 and "+" or "", (profit / displayCost) * 100) or ""
      local r, g, b = profit >= 0 and 0.1 or 1, profit >= 0 and 1 or 0.25, profit >= 0 and 0.1 or 0.25
      local profitLabel = isBulk and T("Craft Profit (x%d)", crafted.outputQty) or T("Craft Profit")
      tooltip:AddDoubleLine(
        profitLabel,
        sign .. formatTooltipCoins(math.abs(profit)) .. marginText,
        1, 0.82, 0, r, g, b
      )
    end
  end

  if recipe and SPP.Data and SPP.Data.GetPrimarySourceLabel then
    local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or nil
    local maxExpansion = (SPP.UI and SPP.UI.expansion) or (client and client.expansion) or 2
    local maxPhase = (SPP.UI and SPP.UI.phase) or (client and client.phase) or 6
    local sourceLabel = SPP.Data:GetPrimarySourceLabel(recipe, maxExpansion, maxPhase)
    if sourceLabel then
      tooltip:AddDoubleLine(T("Recipe Source"), sourceLabel, 1, 0.82, 0, 0.72, 0.86, 1)
    end
  end

  if deMeta and SPP.Disenchant and SPP.Disenchant.AppendTooltip then
    SPP.Disenchant:AppendTooltip(tooltip, itemLink or itemId)
  end

  if recipe then
    self:AppendRecipePricing(tooltip, recipe)
  end
end

function SPP.VanillaScanner:InstallTooltipHooks()
  if self.tooltipsInstalled then return end
  self.tooltipsInstalled = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip, data)
      local itemId = data and data.id
      local itemLink = data and data.hyperlink
      if not itemLink and tooltip and tooltip.GetItem then
        local _, link = tooltip:GetItem()
        itemLink = link
      end
      if not itemLink and data and data.guid and C_Item and C_Item.GetItemLinkByGUID then
        local ok, link = pcall(C_Item.GetItemLinkByGUID, data.guid)
        if ok and type(link) == "string" and link ~= "" then itemLink = link end
      end
      if not itemId and itemLink then
        itemId = tonumber(itemLink:match("item:(%d+)"))
      end
      if itemId then SPP.VanillaScanner:AppendItemTooltip(tooltip, itemId, itemLink, data) end
    end)
    if Enum.TooltipDataType.Spell then
      pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Spell, function(tooltip, data)
        local spellId = data and data.id
        if spellId then SPP.VanillaScanner:AppendRecipeTooltip(tooltip, spellId) end
      end)
    end
  elseif GameTooltip and GameTooltip.HookScript then
    local function hookClassicTooltip(tip)
      if not tip or not tip.HookScript then return end
      pcall(tip.HookScript, tip, "OnTooltipSetItem", function(tooltip)
        local _, link = tooltip.GetItem and tooltip:GetItem() or nil
        local itemId = link and tonumber(link:match("item:(%d+)")) or nil
        if itemId then SPP.VanillaScanner:AppendItemTooltip(tooltip, itemId, link) end
      end)
      pcall(tip.HookScript, tip, "OnTooltipSetSpell", function(tooltip)
        local _, spellId = tooltip.GetSpell and tooltip:GetSpell() or nil
        if spellId then SPP.VanillaScanner:AppendRecipeTooltip(tooltip, spellId) end
      end)
    end
    hookClassicTooltip(GameTooltip)
    hookClassicTooltip(ItemRefTooltip)
    hookClassicTooltip(ShoppingTooltip1)
    hookClassicTooltip(ShoppingTooltip2)
  end
end
