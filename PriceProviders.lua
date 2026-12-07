SPP.Price = SPP.Price or { cache = {}, craftCache = {}, choiceCache = {}, craftBuckets = {}, choiceBuckets = {} }
local CALLER = "ColeProfessionPlanner"
local AH_CUT = 0.05
local BULK_CRAFT_SAVINGS_THRESHOLD = 0.15
local BULK_LEATHER_UPGRADES = {
  [20648] = true, -- Light Leather -> Medium Leather
  [20649] = true, -- Medium Leather -> Heavy Leather
  [20650] = true, -- Heavy Leather -> Thick Leather
  [22331] = true, -- Thick Leather -> Rugged Leather
  [32455] = true, -- Knothide Leather -> Heavy Knothide Leather
  [50936] = true  -- Borean Leather -> Heavy Borean Leather
}

local function validPrice(value)
  return type(value) == "number" and value > 0 and value < 100000000000
end

local function reliableBulkProvider(provider)
  return provider == "Auctionator (quantity)" or provider == "Manual"
end

function SPP.Price:ClearCraftCache()
  wipe(self.craftCache)
  wipe(self.choiceCache)
  if self.craftBuckets then wipe(self.craftBuckets) else self.craftBuckets = {} end
  if self.choiceBuckets then wipe(self.choiceBuckets) else self.choiceBuckets = {} end
end

function SPP.Price:ClearCache()
  wipe(self.cache)
  self.outputThresholds = nil
  self:ClearCraftCache()
end

function SPP.Price:HasAuctionator()
  return (Auctionator ~= nil and Auctionator.API ~= nil and Auctionator.API.v1 ~= nil
      and (Auctionator.API.v1.GetAuctionPriceByItemLink ~= nil
        or Auctionator.API.v1.GetAuctionPriceByItemID ~= nil))
    or Atr_GetAuctionBuyout ~= nil
    or (Auctionator ~= nil and Auctionator.Database ~= nil and Auctionator.Database.GetPrice ~= nil)
end

function SPP.Price:IsAuctionatorPricesEnabled()
  if not ColeProfessionPlannerDB then return true end
  return ColeProfessionPlannerDB.useAuctionatorPrices ~= false
end

function SPP.Price:SetAuctionatorPricesEnabled(enabled)
  if ColeProfessionPlannerDB then
    ColeProfessionPlannerDB.useAuctionatorPrices = enabled == true
  end
  self:ClearCache()
  return self:IsAuctionatorPricesEnabled()
end

local function hasRandomSuffix(itemLink)
  if type(itemLink) ~= "string" then return false end
  local suffix = tonumber(itemLink:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]+)"))
  return suffix ~= nil and suffix ~= 0
end

function SPP.Price:HasRandomSuffix(itemLink)
  return hasRandomSuffix(itemLink)
end

function SPP.Price:GetAuctionatorDirectPrice(itemId, itemLink)
  if not self:IsAuctionatorPricesEnabled() then return nil end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  local suffixed = hasRandomSuffix(itemLink)
  if api then
    if type(itemLink) == "string" and itemLink ~= "" and api.GetAuctionPriceByItemLink then
      local ok, value = pcall(api.GetAuctionPriceByItemLink, CALLER, itemLink)
      if ok and validPrice(value) then return value, "Auctionator", "exact" end
    end
    if itemId and api.GetAuctionPriceByItemID then
      local ok, value = pcall(api.GetAuctionPriceByItemID, CALLER, itemId)
      if ok and validPrice(value) then return value, "Auctionator", suffixed and "base" or "exact" end
    end
  end
  if Atr_GetAuctionBuyout then
    local target = (type(itemLink) == "string" and itemLink ~= "") and itemLink or itemId
    if target then
      local ok, value = pcall(Atr_GetAuctionBuyout, target)
      if ok and validPrice(value) then return value, "Auctionator (legacy)", "exact" end
    end
  end
  if Auctionator and Auctionator.Database and Auctionator.Database.GetPrice and itemId then
    local ok, value = pcall(Auctionator.Database.GetPrice, Auctionator.Database, tostring(itemId))
    if ok and validPrice(value) then return value, "Auctionator", suffixed and "base" or "exact" end
    ok, value = pcall(Auctionator.Database.GetPrice, itemId)
    if ok and validPrice(value) then return value, "Auctionator", suffixed and "base" or "exact" end
  end
  return nil
end

function SPP.Price:GetAuctionPrice(itemId)
  local cached = self.cache[itemId]
  if cached ~= nil then return cached or nil, self.cache[itemId .. "provider"] end

  local price, provider
  local volumePrice = SPP.Auctionator and SPP.Auctionator.GetVolumeUnitPrice and SPP.Auctionator:GetVolumeUnitPrice(itemId)
  if validPrice(volumePrice) then price, provider = volumePrice, "Auctionator (quantity)" end
  if not price and self:IsAuctionatorPricesEnabled() then
    local aucPrice, aucProvider = self:GetAuctionatorDirectPrice(itemId)
    if validPrice(aucPrice) then price, provider = aucPrice, aucProvider end
  end
  if not price and SPP.VanillaScanner and SPP.VanillaScanner.GetStoredPrice then
    local vanillaPrice, _, vanillaSource = SPP.VanillaScanner:GetStoredPrice(itemId)
    if validPrice(vanillaPrice) then price, provider = vanillaPrice, vanillaSource or "Cole AH Scan" end
  end
  if not price and GetAuctionBuyout and (self:IsAuctionatorPricesEnabled() or not Atr_GetAuctionBuyout) then
    local ok, value = pcall(GetAuctionBuyout, itemId)
    if ok and validPrice(value) then price, provider = value, "Auction database" end
  end
  if not price and TSM_API and TSM_API.GetCustomPriceValue then
    local ok, value = pcall(TSM_API.GetCustomPriceValue, "dbmarket", "i:" .. itemId)
    if ok and validPrice(value) then price, provider = value, "TSM" end
  end
  if not price and TSMAPI and TSMAPI.GetCustomPriceValue then
    local ok, value = pcall(TSMAPI.GetCustomPriceValue, TSMAPI, "DBMarket", "i:" .. itemId)
    if ok and validPrice(value) then price, provider = value, "TSM (legacy)" end
  end
  if not price and AucAdvanced and AucAdvanced.API and AucAdvanced.API.GetMarketValue then
    local ok, value = pcall(AucAdvanced.API.GetMarketValue, "item:" .. itemId)
    if ok and validPrice(value) then price, provider = value, "Auctioneer" end
  end

  self.cache[itemId] = price or false
  self.cache[itemId .. "provider"] = provider
  return price, provider
end

function SPP.Price:GetAuctionAge(itemId)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api or not api.GetAuctionAgeByItemID then return nil end
  local ok, age = pcall(api.GetAuctionAgeByItemID, CALLER, itemId)
  return ok and type(age) == "number" and age or nil
end

function SPP.Price:GetPlanAuctionAge(plan)
  local usesAuction, oldest = false, nil
  for itemId in pairs(plan and plan.shopping or {}) do
    local _, provider = self:GetUnitPrice(itemId)
    if provider and (provider:find("Auctionator", 1, true) or provider == "Blizzard AH" or provider == "Cole AH Scan") then
      usesAuction = true
      local age
      if provider == "Auctionator (quantity)" then
        age = 0
      elseif provider == "Blizzard AH" or provider == "Cole AH Scan" then
        age = SPP.VanillaScanner and SPP.VanillaScanner:GetStoredPriceAgeDays(itemId) or 0
      else
        age = self:GetAuctionAge(itemId)
      end
      if age and (not oldest or age > oldest) then oldest = age end
    end
  end
  return usesAuction, oldest
end

function SPP.Price:GetPlanAuctionAgeSeconds(plan)
  local usesAuction, oldestSeconds = false, nil
  for itemId in pairs(plan and plan.shopping or {}) do
    local _, provider = self:GetUnitPrice(itemId)
    if provider and (provider:find("Auctionator", 1, true) or provider == "Blizzard AH" or provider == "Cole AH Scan") then
      usesAuction = true
      local ageSec
      if provider == "Auctionator (quantity)" then
        ageSec = 0
      elseif provider == "Blizzard AH" or provider == "Cole AH Scan" then
        ageSec = SPP.VanillaScanner and SPP.VanillaScanner.GetStoredPriceAgeSeconds
          and SPP.VanillaScanner:GetStoredPriceAgeSeconds(itemId) or 0
      else
        local ageDays = self:GetAuctionAge(itemId)
        ageSec = ageDays and (ageDays * 86400) or 0
      end
      if ageSec and (not oldestSeconds or ageSec > oldestSeconds) then oldestSeconds = ageSec end
    end
  end
  return usesAuction, oldestSeconds
end

function SPP.Price:GetUnitPrice(itemId)
  local vendor, discountPct = SPP.Data:GetDiscountedVendorPrice(itemId)
  if validPrice(vendor) then
    return vendor, (discountPct and discountPct > 0) and string.format("Vendor (-%d%%)", discountPct) or "Vendor"
  end

  local best, provider
  local manual = ColeProfessionPlannerDB and ColeProfessionPlannerDB.manualPrices and ColeProfessionPlannerDB.manualPrices[itemId]
  if validPrice(manual) then best, provider = manual, "Manual" end

  local auction, auctionProvider = self:GetAuctionPrice(itemId)
  if validPrice(auction) and (not best or auction < best) then best, provider = auction, auctionProvider end

  return best, provider
end

function SPP.Price:GetRecipeCostWithDiscount(recipe, options, discountPct)
  if not recipe then return nil, false end
  local R = SPP.R
  local reagents = recipe[R.REAGENTS]
  local total, hasVendorReagent = 0, false
  for index = 1, #reagents, 2 do
    local itemId, quantity = reagents[index], reagents[index + 1]
    local price
    if SPP.Data:IsStandardVendorReagent(itemId) then
      hasVendorReagent = true
      price = SPP.Data:GetDiscountedVendorPrice(itemId, discountPct)
    else
      price = self:GetEffectivePrice(itemId, options, {})
    end
    if not price then return nil, hasVendorReagent end
    total = total + price * quantity
  end
  return total, hasVendorReagent
end

function SPP.Price:GetRecipeCost(recipe, options, visiting)
  local R = SPP.R
  local reagents = recipe[R.REAGENTS]
  local total, cycled = 0, false
  visiting = visiting or {}
  for index = 1, #reagents, 2 do
    local itemId, quantity = reagents[index], reagents[index + 1]
    local price, subCycled = self:GetEffectivePrice(itemId, options, visiting)
    if subCycled then cycled = true end
    if not price then return nil, itemId, cycled end
    total = total + price * quantity
  end
  return total, nil, cycled
end

function SPP.Price:GetRecipeProfit(recipe, options)
  if not recipe then return nil end
  local outputItem = recipe[SPP.R.OUTPUT]
  if not outputItem then return nil end
  local craftCost = self:GetRecipeCost(recipe, options)
  if not craftCost then return nil end
  local sellUnit, sellProvider = self:GetAuctionPrice(outputItem)
  if not validPrice(sellUnit) then return nil end
  local outputQty = recipe[SPP.R.OUTPUT_QTY] or 1
  local grossRevenue = sellUnit * outputQty
  local ahCut = grossRevenue * AH_CUT
  local netRevenue = grossRevenue - ahCut
  local profit = netRevenue - craftCost
  local margin = craftCost > 0 and (profit / craftCost) or nil
  return profit, {
    craftCost = craftCost,
    sellUnit = sellUnit,
    outputQty = outputQty,
    grossRevenue = grossRevenue,
    ahCut = ahCut,
    netRevenue = netRevenue,
    profit = profit,
    margin = margin,
    provider = sellProvider
  }
end

local function getOutputLearnThresholds(profession)
  SPP.Price.outputThresholds = SPP.Price.outputThresholds or {}
  local cached = SPP.Price.outputThresholds[profession]
  if cached then return cached end
  local seen, list = {}, {}
  for _, recipeList in pairs((SPP.Data and SPP.Data.outputs) or {}) do
    for _, recipe in ipairs(recipeList) do
      if recipe[SPP.R.PROFESSION] == profession then
        local learn = recipe[SPP.R.LEARN] or 1
        if not seen[learn] then
          seen[learn] = true
          table.insert(list, learn)
        end
      end
    end
  end
  table.sort(list)
  SPP.Price.outputThresholds[profession] = list
  return list
end

local function snapRankToOutputThreshold(profession, rank)
  if type(rank) ~= "number" then return rank end
  local thresholds = getOutputLearnThresholds(profession)
  local snapped = 0
  for i = 1, #thresholds do
    if thresholds[i] <= rank then
      snapped = thresholds[i]
    else
      break
    end
  end
  return snapped
end

local function getContextKey(options)
  local maxExp = options.maxExpansion or 3
  local maxPhase = options.maxPhase or 9
  local acqVer = options._acquiredVersion or 0
  local activeProf = options.activeProfession
  local activeSkill = options.activeSkill
  if not options.availableProfessions then
    return maxExp .. ":" .. maxPhase .. ":all:" .. acqVer
  end
  local effectiveActiveRank
  if activeProf and type(activeSkill) == "number" then
    local baseRank = (options.professionRanks and options.professionRanks[activeProf]) or 0
    effectiveActiveRank = snapRankToOutputThreshold(activeProf, math.max(activeSkill, baseRank))
  end
  if options._ctxKey
    and options._ctxExp == maxExp
    and options._ctxPhase == maxPhase
    and options._ctxAcqVer == acqVer
    and options._ctxActiveProf == activeProf
    and options._ctxActiveRank == effectiveActiveRank
    and options._ctxAvailRef == options.availableProfessions then
    return options._ctxKey
  end
  local names = {}
  local ranks = options.professionRanks
  for profession, available in pairs(options.availableProfessions) do
    if available then
      local rank = ranks and ranks[profession]
      if activeProf == profession and effectiveActiveRank ~= nil then
        rank = effectiveActiveRank
      elseif rank ~= nil then
        rank = snapRankToOutputThreshold(profession, rank)
      end
      table.insert(names, rank ~= nil and (profession .. ":" .. tostring(rank)) or profession)
    end
  end
  table.sort(names)
  local profKey = table.concat(names, ",")
  if not activeSkill then options.professionKey = profKey end
  local key = maxExp .. ":" .. maxPhase .. ":" .. acqVer .. ":" .. profKey
  options._ctxKey = key
  options._ctxExp = maxExp
  options._ctxPhase = maxPhase
  options._ctxAcqVer = acqVer
  options._ctxActiveProf = activeProf
  options._ctxActiveRank = effectiveActiveRank
  options._ctxAvailRef = options.availableProfessions
  return key
end

function SPP.Price:GetContextKey(options)
  return getContextKey(options or {})
end

local function getPriceBuckets(self, options)
  local ctxKey = getContextKey(options)
  local craftBuckets = self.craftBuckets
  if not craftBuckets then
    craftBuckets = {}
    self.craftBuckets = craftBuckets
  end
  local choiceBuckets = self.choiceBuckets
  if not choiceBuckets then
    choiceBuckets = {}
    self.choiceBuckets = choiceBuckets
  end
  local craftBucket = craftBuckets[ctxKey]
  local choiceBucket = choiceBuckets[ctxKey]
  if not craftBucket then
    craftBucket = {}
    choiceBucket = {}
    craftBuckets[ctxKey] = craftBucket
    choiceBuckets[ctxKey] = choiceBucket
  end
  return craftBucket, choiceBucket
end

function SPP.Price:CanCraftRecipe(recipe, options)
  if not recipe then return false end
  if SPP.Data and SPP.Data.IsCooldownRecipe and SPP.Data:IsCooldownRecipe(recipe) then
    return false
  end
  if not options or not options.availableProfessions then return true end
  local prof = recipe[SPP.R.PROFESSION]
  if options.availableProfessions[prof] ~= true then return false end

  local learn = recipe[SPP.R.LEARN] or 1
  local ranks = options.professionRanks
  local rankCap
  if options.activeProfession == prof and type(options.activeSkill) == "number" then
    rankCap = math.max(options.activeSkill, (ranks and ranks[prof]) or 0)
  elseif ranks and ranks[prof] ~= nil then
    rankCap = ranks[prof]
  end
  if rankCap ~= nil and learn > rankCap then
    return false
  end

  -- Do not decompose intermediates via specialization-locked recipes unless the player has that specialization.
  if ranks and SPP.Data and SPP.Data.GetRecipeSpecialization then
    local reqSpec = SPP.Data:GetRecipeSpecialization(recipe, options.maxExpansion or 2, options.maxPhase or 9)
    if reqSpec then
      local hasSpec = (options.knownRecipes and options.knownRecipes[reqSpec])
        or (IsSpellKnown and IsSpellKnown(reqSpec))
        or (IsPlayerSpell and IsPlayerSpell(reqSpec))
      if not hasSpec then return false end
    end
  end

  -- Do not decompose intermediates via non-trainer (vendor/drop/quest/reputation) recipes unless
  -- the recipe is already known on this character/alt or already acquired earlier in this route.
  if ranks and SPP.Data and SPP.Data.IsCommonRecipe
    and not SPP.Data:IsCommonRecipe(recipe, options.maxExpansion or 2, options.maxPhase or 9) then
    local spellId = recipe[SPP.R.SPELL]
    local known = (options.knownRecipes and options.knownRecipes[spellId])
      or (options.acquiredRecipes and options.acquiredRecipes[spellId])
      or (IsSpellKnown and IsSpellKnown(spellId))
      or (IsPlayerSpell and IsPlayerSpell(spellId))
      or (SPP.Client and SPP.Client.GetCharactersKnowingRecipe and #SPP.Client:GetCharactersKnowingRecipe(spellId) > 0)
    if not known then return false end
  end

  return true
end

function SPP.Price:GetEffectivePrice(itemId, options, visiting)
  options = options or {}
  visiting = visiting or {}
  local craftBucket, choiceBucket = getPriceBuckets(self, options)
  local cached = craftBucket[itemId]
  if cached ~= nil then return cached or nil, false end
  if visiting[itemId] then return self:GetUnitPrice(itemId), true end
  visiting[itemId] = true

  local best, buyProvider = self:GetUnitPrice(itemId)
  local choice = best and { type = "buy" } or nil
  local dependedOnCycle = false
  for _, recipe in ipairs(SPP.Data.outputs[itemId] or {}) do
    if self:CanCraftRecipe(recipe, options)
      and SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], options.maxExpansion or 3, options.maxPhase or 9) then
      local cost, _, subCycled = self:GetRecipeCost(recipe, options, visiting)
      if subCycled then dependedOnCycle = true end
      local isBulkLeatherUpgrade = BULK_LEATHER_UPGRADES[recipe[SPP.R.SPELL]]
      local reliableBulkPrices = true
      if isBulkLeatherUpgrade then
        reliableBulkPrices = best and reliableBulkProvider(buyProvider)
        local reagents = recipe[SPP.R.REAGENTS]
        for index = 1, #reagents, 2 do
          local _, provider = self:GetUnitPrice(reagents[index])
          if not reliableBulkProvider(provider) then reliableBulkPrices = false break end
        end
      end
      if cost and reliableBulkPrices then
        cost = cost / (recipe[SPP.R.OUTPUT_QTY] or 1)
        local requiredSavings = isBulkLeatherUpgrade and BULK_CRAFT_SAVINGS_THRESHOLD or 0
        if (not best and not isBulkLeatherUpgrade) or (best and cost <= best * (1 - requiredSavings)) then
          best, choice = cost, { type = "recipe", recipe = recipe }
        end
      end
    end
  end

  for _, entry in ipairs(SPP.Data.conversionOutputs[itemId] or {}) do
    local conversion = entry.conversion
    if SPP.Data:IsAvailable(conversion[2], conversion[3], options.maxExpansion or 3, options.maxPhase or 9) then
      local inputs = entry.reverse and conversion[6] or conversion[5]
      local outputs = entry.reverse and conversion[5] or conversion[6]
      local inputCost, outputQuantity = 0, nil
      for index = 1, #inputs, 2 do
        local price, subCycled = self:GetEffectivePrice(inputs[index], options, visiting)
        if subCycled then dependedOnCycle = true end
        if not price then inputCost = nil break end
        inputCost = inputCost + price * inputs[index + 1]
      end
      for index = 1, #outputs, 2 do
        if outputs[index] == itemId then outputQuantity = outputs[index + 1] break end
      end
      if inputCost and outputQuantity then
        local unitCost = inputCost / outputQuantity
        if not best or unitCost < best then best, choice = unitCost, { type = "conversion", entry = entry } end
      end
    end
  end

  visiting[itemId] = nil
  local isRoot = next(visiting) == nil
  if not dependedOnCycle or isRoot then
    craftBucket[itemId] = best or false
    choiceBucket[itemId] = choice or false
  end
  return best, dependedOnCycle and not isRoot
end

function SPP.Price:GetChoice(itemId, options)
  options = options or {}
  local craftBucket, choiceBucket = getPriceBuckets(self, options)
  local cachedPrice = craftBucket[itemId]
  if cachedPrice ~= nil then
    return choiceBucket[itemId] or nil, cachedPrice or nil
  end
  local price = self:GetEffectivePrice(itemId, options, {})
  return choiceBucket[itemId] or nil, price
end

function SPP.Price:AddShoppingMaterials(itemId, quantity, options, shopping, visiting, prepOps)
  options = options or {}
  shopping = shopping or {}
  visiting = visiting or {}
  local choice = self:GetChoice(itemId, options)
  if visiting[itemId] or not choice or choice.type == "buy" then
    shopping[itemId] = (shopping[itemId] or 0) + quantity
    return shopping
  end

  visiting[itemId] = true
  if choice.type == "recipe" then
    local recipe = choice.recipe
    local outputQuantity = recipe[SPP.R.OUTPUT_QTY] or 1
    local craftsNeeded = quantity / outputQuantity
    local reagents = recipe[SPP.R.REAGENTS]
    local directInputs = prepOps and {} or nil
    for index = 1, #reagents, 2 do
      local reqItem = reagents[index]
      local reqQty = craftsNeeded * reagents[index + 1]
      if directInputs then directInputs[reqItem] = (directInputs[reqItem] or 0) + reqQty end
      self:AddShoppingMaterials(reqItem, reqQty, options, shopping, visiting, prepOps)
    end
    if prepOps then
      table.insert(prepOps, {
        recipe = recipe,
        outputItem = itemId,
        outputQty = quantity,
        crafts = craftsNeeded,
        inputs = directInputs
      })
    end
  elseif choice.type == "conversion" then
    local entry = choice.entry
    local conversion = entry.conversion
    local inputs = entry.reverse and conversion[6] or conversion[5]
    local outputs = entry.reverse and conversion[5] or conversion[6]
    local outputQuantity = 1
    for index = 1, #outputs, 2 do
      if outputs[index] == itemId then outputQuantity = outputs[index + 1] break end
    end
    for index = 1, #inputs, 2 do
      self:AddShoppingMaterials(inputs[index], quantity * inputs[index + 1] / outputQuantity, options, shopping, visiting, prepOps)
    end
  end
  visiting[itemId] = nil
  return shopping
end

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

function SPP.Price:FormatProviderName(provider)
  if not provider then return nil end
  local pct = provider:match("^Vendor %(%-(%d+)%%%)$")
  if pct then return T("Vendor (-%d%%)", tonumber(pct)) end
  return T(provider)
end

function SPP.Price:GetProviderLabel()
  local providers = {}
  local useAuc = self:IsAuctionatorPricesEnabled()
  if useAuc and (Auctionator or Atr_GetAuctionBuyout) then
    table.insert(providers, "Auctionator")
  end
  local fullMeta = SPP.VanillaScanner and SPP.VanillaScanner.GetFullScanMeta and SPP.VanillaScanner:GetFullScanMeta()
  if fullMeta and (fullMeta.itemCount or 0) > 0 then
    table.insert(providers, T("Cole AH (%d items, %s)", fullMeta.itemCount, SPP.VanillaScanner:GetFullScanAgeText()))
  end
  if TSM_API or TSMAPI then table.insert(providers, "TSM") end
  if AucAdvanced then table.insert(providers, "Auctioneer") end
  if #providers == 0 then
    if SPP.VanillaScanner and SPP.VanillaScanner.GetApiMode and SPP.VanillaScanner:GetApiMode() then
      return T("Blizzard AH (built-in)")
    end
    return T("Manual / vendor prices")
  end
  return table.concat(providers, ", ")
end

function SPP.Price:GetProviderDiagnostics(itemId)
  local result = {}
  local function addResult(name, ok, value, detail)
    if ok and validPrice(value) then
      table.insert(result, name .. ": " .. SPP:FormatMoney(value))
    elseif ok then
      table.insert(result, T("%s: no price data", name))
    else
      table.insert(result, T("%s: error - %s", name, tostring(value or detail)))
    end
  end

  if SPP.VanillaScanner and SPP.VanillaScanner.GetStoredPrice then
    local vanillaPrice = SPP.VanillaScanner:GetStoredPrice(itemId)
    addResult("Blizzard AH", true, vanillaPrice)
  end

  if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
    local ok, value = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, CALLER, itemId)
    addResult("Auctionator", ok, value)
  else
    table.insert(result, T("Auctionator: API unavailable"))
  end

  if TSM_API and TSM_API.GetCustomPriceValue then
    local ok, value, detail = pcall(TSM_API.GetCustomPriceValue, "dbmarket", "i:" .. itemId)
    addResult("TSM dbmarket", ok, value, detail)
  else
    table.insert(result, T("TSM dbmarket: API unavailable"))
  end

  local appHelperLoaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("TradeSkillMaster_AppHelper")
    or IsAddOnLoaded and IsAddOnLoaded("TradeSkillMaster_AppHelper")
  table.insert(result, T(appHelperLoaded and "TSM AppHelper: loaded" or "TSM AppHelper: not loaded"))
  return result
end
