SPP.Auctionator = SPP.Auctionator or {}
local CALLER = "ColeProfessionPlanner"
local VOLUME_TTL_SECONDS = 30 * 60

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  if time then return time() end
  return os and os.time and os.time() or 0
end

function SPP.Auctionator:GetVolumeUnitPrice(itemId)
  local records = ColeProfessionPlannerDB and ColeProfessionPlannerDB.volumePrices
  local record = records and records[itemId]
  if not record or not record.timestamp or currentTime() - record.timestamp > VOLUME_TTL_SECONDS then return nil end
  if not record.requested or record.requested <= 0 or not record.total or record.total <= 0 then return nil, record end
  return record.total / record.requested, record
end

function SPP.Auctionator:IsItemCurrentlyAvailable(itemId)
  local unitPrice, record = self:GetVolumeUnitPrice(itemId)
  if not record or not unitPrice or (record.available or 0) < 1 then return false end
  return true, unitPrice, record.available
end

local function cheapestStackCost(tiers, needed)
  if needed <= 0 then return 0 end
  local totalAvailable = 0
  local byQuantity = {}
  for _, tier in ipairs(tiers) do
    local qty = tier.quantity
    totalAvailable = totalAvailable + qty
    local bucket = byQuantity[qty]
    if not bucket then
      bucket = {}
      byQuantity[qty] = bucket
    end
    table.insert(bucket, tier.buyout)
  end
  if totalAvailable < needed then return nil end

  local pruned = {}
  for qty, buyouts in pairs(byQuantity) do
    table.sort(buyouts)
    local limit = math.min(#buyouts, math.ceil(needed / qty))
    for index = 1, limit do
      table.insert(pruned, { quantity = qty, buyout = buyouts[index], unit = buyouts[index] / qty })
    end
  end
  table.sort(pruned, function(a, b)
    if a.unit ~= b.unit then return a.unit < b.unit end
    return a.buyout < b.buyout
  end)

  local costs = { [0] = 0 }
  local maxCovered = 0
  for _, tier in ipairs(pruned) do
    local bestTotal = costs[needed]
    if not bestTotal or tier.buyout < bestTotal then
      local qty, buyout = tier.quantity, tier.buyout
      for covered = maxCovered, 0, -1 do
        local baseCost = costs[covered]
        if baseCost then
          local nextCost = baseCost + buyout
          if not bestTotal or nextCost < bestTotal then
            local nextCovered = covered + qty
            if nextCovered > needed then nextCovered = needed end
            local current = costs[nextCovered]
            if not current or nextCost < current then
              costs[nextCovered] = nextCost
              if nextCovered == needed then bestTotal = nextCost end
            end
          end
        end
      end
      maxCovered = math.min(needed, maxCovered + qty)
    end
  end
  return costs[needed]
end

function SPP.Auctionator:RecordVolumeTiers(tiersByItem, requested, availableByItem)
  ColeProfessionPlannerDB.volumePrices = ColeProfessionPlannerDB.volumePrices or {}
  local captured = 0
  for itemId, needed in pairs(requested or {}) do
    local tiers = tiersByItem and tiersByItem[itemId]
    if tiers and #tiers > 0 then
      local requestedQuantity = math.ceil(needed)
      local available = availableByItem and availableByItem[itemId] or 0
      if available == 0 then
        for _, tier in ipairs(tiers) do available = available + tier.quantity end
      end
      local total = cheapestStackCost(tiers, requestedQuantity)
      ColeProfessionPlannerDB.volumePrices[itemId] = {
        requested = requestedQuantity, available = available, total = total, timestamp = currentTime()
      }
      if total then captured = captured + 1 end
    else
      ColeProfessionPlannerDB.volumePrices[itemId] = {
        requested = math.ceil(needed), available = 0, timestamp = currentTime()
      }
    end
  end
  SPP.Price:ClearCache()
  return captured
end

function SPP.Auctionator:CaptureVolumePrices(results, plan)
  local requested = plan and plan.shopping or {}
  local tiersByItem = {}
  local constants = Auctionator and Auctionator.Constants and Auctionator.Constants.AuctionItemInfo
  if not constants then return 0 end
  for _, result in ipairs(results or {}) do
    local resultItemId = C_Item and C_Item.GetItemInfoInstant and select(1, C_Item.GetItemInfoInstant(result.itemString)) or nil
    for _, auction in ipairs(result.entries or {}) do
      local info = auction.info or {}
      local itemId = info[constants.ItemID] or resultItemId
      local quantity = tonumber(info[constants.Quantity]) or 0
      local buyout = tonumber(info[constants.Buyout]) or 0
      if requested[itemId] and quantity > 0 and buyout > 0 then
        tiersByItem[itemId] = tiersByItem[itemId] or {}
        table.insert(tiersByItem[itemId], { quantity = quantity, buyout = buyout, unit = buyout / quantity })
      end
    end
  end
  return self:RecordVolumeTiers(tiersByItem, requested)
end

function SPP.Auctionator:ReceiveEvent(eventName, results)
  local fullScanEnd = Auctionator and Auctionator.FullScan and Auctionator.FullScan.Events
    and Auctionator.FullScan.Events.ScanComplete
  local incScanEnd = Auctionator and Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events
    and Auctionator.IncrementalScan.Events.PricesProcessed
  if (fullScanEnd and eventName == fullScanEnd) or (incScanEnd and eventName == incScanEnd) then
    if SPP.Price and SPP.Price.IsAuctionatorPricesEnabled and SPP.Price:IsAuctionatorPricesEnabled() then
      if ColeProfessionPlannerDB and ColeProfessionPlannerDB.volumePrices then
        wipe(ColeProfessionPlannerDB.volumePrices)
      end
      SPP.Price:ClearCache()
      if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
      if SPP.CraftList and SPP.CraftList.UpdateManager then SPP.CraftList:UpdateManager() end
      if SPP.UI and SPP.UI.frame and SPP.UI.frame:IsShown() then
        if SPP.UI.mode == "planner" and SPP.UI.plan and not SPP.UI.plan.priceDiscovery then
          SPP.UI:BuildPlan()
        else
          SPP.UI:Refresh()
        end
      end
    end
    return
  end
  local searchEnd = Auctionator and Auctionator.Shopping and Auctionator.Shopping.Tab
    and Auctionator.Shopping.Tab.Events and Auctionator.Shopping.Tab.Events.SearchEnd
  if not self.collecting or eventName ~= searchEnd then return end
  self.collecting = false
  local activePlan = self.activePlan
  self.activePlan = nil
  local count = self:CaptureVolumePrices(results, activePlan)
  local isCraftShopping = activePlan and activePlan.craftShopping == true
  if isCraftShopping then
    print("|cff75c94fCole:|r " .. T("captured quantity pricing for %d craft list items.", count))
  else
    print("|cff75c94fCole:|r " .. T("captured quantity pricing for %d auction items; recalculating the route.", count))
  end
  if SPP.UI and SPP.UI.OnAuctionPricesUpdated then SPP.UI:OnAuctionPricesUpdated(count, isCraftShopping) end
end

function SPP.Auctionator:RegisterPriceUpdateEvents()
  if self.priceEventsRegistered then return true end
  if not Auctionator or not Auctionator.EventBus or not Auctionator.EventBus.Register then return false end
  local events = {}
  local fullScanEnd = Auctionator.FullScan and Auctionator.FullScan.Events and Auctionator.FullScan.Events.ScanComplete
  local incScanEnd = Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events and Auctionator.IncrementalScan.Events.PricesProcessed
  if fullScanEnd then table.insert(events, fullScanEnd) end
  if incScanEnd then table.insert(events, incScanEnd) end
  if #events == 0 then return false end
  local ok = pcall(Auctionator.EventBus.Register, Auctionator.EventBus, self, events)
  if ok then self.priceEventsRegistered = true end
  return ok
end

function SPP.Auctionator:RegisterSearchEvents()
  if self.eventsRegistered then return true end
  local event = Auctionator and Auctionator.Shopping and Auctionator.Shopping.Tab
    and Auctionator.Shopping.Tab.Events and Auctionator.Shopping.Tab.Events.SearchEnd
  if not event or not Auctionator.EventBus or not Auctionator.EventBus.Register then return false end
  Auctionator.EventBus:Register(self, { event })
  self.eventsRegistered = true
  return true
end

function SPP.Auctionator:IsAuctionHouseOpen()
  return (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown()) or false
end

local function findPlannedAcquisition(plan, itemId)
  if not plan or not itemId then return nil end
  if plan.acquisitionByItem and plan.acquisitionByItem[itemId] then
    return plan.acquisitionByItem[itemId]
  end
  for _, step in ipairs(plan.steps or {}) do
    if step.acquisitionItem == itemId then
      return { kind = step.acquisitionKind, cost = step.acquisitionCost }
    end
  end
  return nil
end

function SPP.Auctionator:GetShoppingRows(plan, auctionOnly)
  local rows, unresolved = {}, {}
  for itemId, quantity in pairs(plan and plan.shopping or {}) do
    if quantity > 0.001 then
      local name = SPP.Data:GetItemName(itemId)
      local recipe = SPP.Data:GetRecipeByItem(itemId, plan and plan.profession)
      local acq = recipe and findPlannedAcquisition(plan, itemId) or nil
      local boughtFromAuction = acq and acq.kind == "auction"
      local vendorPrice = nil
      if not boughtFromAuction then
        vendorPrice = SPP.Data:GetDiscountedVendorPrice(itemId)
      end
      if recipe and vendorPrice == 0 and not (acq and acq.kind == "vendor") then
        vendorPrice = nil
      end
      if auctionOnly and vendorPrice and not plan.recipeOpportunityScan then
        -- Profession supplies and vendor-bought recipes never belong in an AH scan.
      elseif name == "Item " .. tostring(itemId) then
        table.insert(unresolved, itemId)
      else
        table.insert(rows, {
          itemId = itemId, name = name, quantity = math.ceil(quantity),
          vendor = vendorPrice ~= nil, vendorPrice = vendorPrice, recipe = recipe,
          acquisitionKind = acq and acq.kind or nil,
          plannedPrice = acq and acq.cost and acq.cost > 0 and acq.cost or nil
        })
      end
    end
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows, unresolved
end

function SPP.Auctionator:GetRecipeOpportunityPlan(plan)
  local shopping = {}
  for _, opportunity in ipairs(plan and plan.recipeOpportunities or {}) do
    shopping[opportunity.itemId] = 1
  end
  return {
    profession = plan and plan.profession or "profession",
    fromSkill = plan and plan.fromSkill or 1,
    toSkill = plan and plan.toSkill or 1,
    maxExpansion = plan and plan.maxExpansion,
    maxPhase = plan and plan.maxPhase,
    shopping = shopping,
    recipeOpportunityScan = true
  }
end

function SPP.Auctionator:GetRefreshPlan(plan)
  local shopping = {}
  for itemId, quantity in pairs(plan and (plan.refreshShopping or plan.shopping) or {}) do
    shopping[itemId] = quantity
  end
  for itemId, quantity in pairs(plan and plan.shopping or {}) do
    shopping[itemId] = math.max(shopping[itemId] or 0, quantity)
  end
  for _, opportunity in ipairs(plan and plan.recipeOpportunities or {}) do
    shopping[opportunity.itemId] = math.max(shopping[opportunity.itemId] or 0, 1)
  end
  return {
    profession = plan and plan.profession or "profession",
    fromSkill = plan and plan.fromSkill or 1,
    toSkill = plan and plan.toSkill or 1,
    maxExpansion = plan and plan.maxExpansion,
    maxPhase = plan and plan.maxPhase,
    shopping = shopping,
    fullMarketRefresh = true,
    refreshQuantityCap = plan and plan.refreshQuantityCap
  }
end

function SPP.Auctionator:RefreshPrices(plan)
  local refreshPlan = self:GetRefreshPlan(plan)
  if not next(refreshPlan.shopping) then return false, T("No candidate materials to refresh") end
  local count = #self:GetShoppingRows(refreshPlan, true)
  if count == 0 then
    return true, T("All candidate materials in this range are sold by vendors; no auction scan is needed.")
  end
  local ok, message = self:Search(refreshPlan)
  local capText = refreshPlan.refreshQuantityCap and T("; alternative quantities capped at %d", refreshPlan.refreshQuantityCap) or ""
  return ok, ok and T(
    "Refreshing %d materials for skill %d-%d%s",
    count, refreshPlan.fromSkill, refreshPlan.toSkill, capText
  ) or message
end

function SPP.Auctionator:SearchRecipeOpportunities(plan)
  local opportunityPlan = self:GetRecipeOpportunityPlan(plan)
  if not next(opportunityPlan.shopping) then return false, T("No cheaper unknown recipes were found") end
  local ok, message = self:Search(opportunityPlan)
  return ok, ok and T("Searching Auctionator for potentially cheaper recipes") or message
end

function SPP.Auctionator:GetSearchStrings(plan, advanced)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  local terms = {}
  for _, row in ipairs(self:GetShoppingRows(plan, true)) do
    if advanced and api and api.ConvertToSearchString then
      table.insert(terms, api.ConvertToSearchString(CALLER, {
        searchString = row.name, isExact = true, quantity = row.quantity
      }))
    else
      table.insert(terms, row.name)
    end
  end
  return terms
end

function SPP.Auctionator:CreateList(plan, listName)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api or not api.CreateShoppingList then
    return false, T("Auctionator is not installed; use Search at Auction House to scan via the Blizzard AH.")
  end
  local terms = self:GetSearchStrings(plan, true)
  if #terms == 0 then return false, T("The route has nothing left to buy") end
  local suffix = plan.priceDiscovery and "price scan" or "materials"
  local name = listName or string.format("Cole: %s %s %d-%d", plan.profession, suffix, plan.fromSkill, plan.toSkill)
  local ok, message = pcall(api.CreateShoppingList, CALLER, name, terms)
  return ok, ok and T("Created Auctionator list: %s", name) or tostring(message)
end

function SPP.Auctionator:HasAuctionatorSearch()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  return api ~= nil and (api.MultiSearchAdvanced ~= nil or api.MultiSearchExact ~= nil)
end

function SPP.Auctionator:Search(plan)
  local rows, unresolved = self:GetShoppingRows(plan, true)
  if #unresolved > 0 then
    return false, T("Missing item names for IDs: %s", table.concat(unresolved, ", "))
  end
  if #rows == 0 then return false, T("All required materials are sold by vendors; no auction search is needed.") end
  if not self:IsAuctionHouseOpen() then return false, T("Open the Auction House before starting the search") end

  local useVanilla = (plan and plan.preferVanillaScanner) or not self:HasAuctionatorSearch()
  if useVanilla then
    local isShoppingBuy = plan and not plan.priceDiscovery and not plan.fullMarketRefresh and not plan.preferVanillaScanner
    if isShoppingBuy and SPP.VanillaScanner and SPP.VanillaScanner.HasBatchItemKeySearch
      and SPP.VanillaScanner:HasBatchItemKeySearch() then
      local itemIds = {}
      for _, row in ipairs(rows) do table.insert(itemIds, row.itemId) end
      return SPP.VanillaScanner:SearchItemKeys(itemIds, plan.profession)
    end
    if SPP.VanillaScanner and SPP.VanillaScanner.GetApiMode and SPP.VanillaScanner:GetApiMode() then
      return SPP.VanillaScanner:Start(plan)
    end
    return false, T("Auctionator is not installed and Blizzard AH API is unavailable")
  end

  local api = Auctionator.API.v1
  self:RegisterSearchEvents()
  self.collecting = self.eventsRegistered or false
  local auctionShopping = {}
  for _, row in ipairs(rows) do auctionShopping[row.itemId] = row.quantity end
  self.activePlan = { shopping = auctionShopping, craftShopping = plan.craftShopping == true }
  local ok, message
  if api.MultiSearchAdvanced then
    local terms = {}
    for _, row in ipairs(rows) do
      table.insert(terms, { searchString = row.name, isExact = true, quantity = row.quantity })
    end
    ok, message = pcall(api.MultiSearchAdvanced, CALLER, terms)
  elseif api.MultiSearchExact then
    ok, message = pcall(api.MultiSearchExact, CALLER, self:GetSearchStrings(plan, false))
  else
    return false, T("Auctionator search API is unavailable")
  end
  if not ok then self.collecting, self.activePlan = false, nil return false, tostring(message) end
  if plan.priceDiscovery then return true, T("Price scan started. When it finishes, click Calculate again.") end
  return true, T("Material search started in Auctionator")
end
