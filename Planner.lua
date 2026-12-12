SPP.Planner = SPP.Planner or {}

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local BLOCK_SKILL_POINTS = 5
local ECONOMY_SWITCH_THRESHOLD = 0.015
local FAST_SWITCH_THRESHOLD = 0.05
local RETURN_RECIPE_BIAS = 1.05
local INTERMEDIATE_CREDIT_RATIO = 0.85
local INTERMEDIATE_STOCK_CAP = 45
local REFRESH_QUANTITY_CAP = 500
local VENDOR_STOCK_TTL_SECONDS = 10 * 60

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  if time then return time() end
  return os and os.time and os.time() or 0
end

local function getRecipeCraftTime(recipe)
  local spellId = recipe[SPP.R.SPELL]
  local castTime
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, spellId)
    if ok and type(info) == "table" then castTime = info.castTime end
  end
  if (not castTime or castTime <= 0) and GetSpellInfo then
    local ok, _, _, _, legacyCastTime = pcall(GetSpellInfo, spellId)
    if ok then castTime = legacyCastTime end
  end
  if type(castTime) == "number" and castTime > 0 then return castTime / 1000, false end
  return 3, true
end

local function getRecipeVendorRecovery(recipe, expectedCrafts, options)
  if not options or not options.subtractVendorSell or not recipe then return 0 end
  local outputItem = recipe[SPP.R.OUTPUT]
  if not outputItem then return 0 end
  local sellPrice = SPP.Data and SPP.Data.GetVendorSellPrice and SPP.Data:GetVendorSellPrice(outputItem) or 0
  if not sellPrice or sellPrice <= 0 then return 0 end
  return expectedCrafts * (recipe[SPP.R.OUTPUT_QTY] or 1) * sellPrice
end

local function appendPrepOps(target, source)
  if not source or #source == 0 then return target end
  target = target or {}
  for _, op in ipairs(source) do
    table.insert(target, op)
  end
  return target
end

local function consumeMaterialWithDecomp(itemId, quantity, craftedTrial, inventoryTrial, options, shopping, prepOps, trackVendor, visiting)
  if quantity <= 0 then return 0, nil, false, 0, 0, 0 end
  visiting = visiting or {}
  local remaining = SPP.Inventory:Consume(itemId, quantity, craftedTrial)
  local consumedCrafted = quantity - remaining
  local vendorClawback = 0
  if trackVendor and consumedCrafted > 0 then
    local sellPrice = SPP.Data and SPP.Data.GetVendorSellPrice and SPP.Data:GetVendorSellPrice(itemId) or 0
    if sellPrice and sellPrice > 0 then
      vendorClawback = vendorClawback + consumedCrafted * sellPrice
    end
  end
  local afterInventory = SPP.Inventory:Consume(itemId, remaining, inventoryTrial)
  local usedInventory = afterInventory < remaining
  remaining = afterInventory
  if remaining <= 0.0001 then
    return 0, nil, usedInventory, vendorClawback, 0, 0
  end

  local choice, unitPrice
  if not visiting[itemId] and SPP.Price and SPP.Price.GetChoice then
    choice, unitPrice = SPP.Price:GetChoice(itemId, options)
  else
    unitPrice = SPP.Price:GetEffectivePrice(itemId, options, {})
  end

  if not visiting[itemId] and choice and choice.type == "recipe" and choice.recipe then
    visiting[itemId] = true
    local subRecipe = choice.recipe
    local outQty = subRecipe[SPP.R.OUTPUT_QTY] or 1
    local craftsNeeded = remaining / outQty
    local subReagents = subRecipe[SPP.R.REAGENTS] or {}
    local directInputs = {}
    local subTotal, leafBoughtCost, subUsedInv, subClawback = 0, 0, false, 0
    for idx = 1, #subReagents, 2 do
      local reqItem = subReagents[idx]
      local reqQty = craftsNeeded * (subReagents[idx + 1] or 1)
      directInputs[reqItem] = (directInputs[reqItem] or 0) + reqQty
      local childCost, missingItem, childUsedInv, childClawback, childLeafCost = consumeMaterialWithDecomp(
        reqItem, reqQty, craftedTrial, inventoryTrial, options, shopping, prepOps, trackVendor, visiting
      )
      if not childCost then
        visiting[itemId] = nil
        return nil, missingItem
      end
      subTotal = subTotal + childCost
      leafBoughtCost = leafBoughtCost + (childLeafCost or 0)
      if childUsedInv then subUsedInv = true end
      subClawback = subClawback + (childClawback or 0)
    end
    visiting[itemId] = nil
    if prepOps then
      table.insert(prepOps, {
        recipe = subRecipe,
        outputItem = itemId,
        outputQty = remaining,
        crafts = craftsNeeded,
        inputs = directInputs,
        boughtCost = leafBoughtCost,
        usedInventory = subUsedInv
      })
    end
    return subTotal, nil, usedInventory or subUsedInv, vendorClawback + subClawback, 0, remaining
  elseif not visiting[itemId] and choice and choice.type == "conversion" and choice.entry then
    visiting[itemId] = true
    local entry = choice.entry
    local conversion = entry.conversion
    local inputs = entry.reverse and conversion[6] or conversion[5]
    local outputs = entry.reverse and conversion[5] or conversion[6]
    local outQty = 1
    for idx = 1, #outputs, 2 do
      if outputs[idx] == itemId then outQty = outputs[idx + 1] break end
    end
    local subTotal, subLeafCost, subUsedInv, subClawback = 0, 0, false, 0
    for idx = 1, #inputs, 2 do
      local reqItem = inputs[idx]
      local reqQty = remaining * (inputs[idx + 1] or 1) / outQty
      local childCost, missingItem, childUsedInv, childClawback, childLeafCost = consumeMaterialWithDecomp(
        reqItem, reqQty, craftedTrial, inventoryTrial, options, shopping, prepOps, trackVendor, visiting
      )
      if not childCost then
        visiting[itemId] = nil
        return nil, missingItem
      end
      subTotal = subTotal + childCost
      subLeafCost = subLeafCost + (childLeafCost or 0)
      if childUsedInv then subUsedInv = true end
      subClawback = subClawback + (childClawback or 0)
    end
    visiting[itemId] = nil
    return subTotal, nil, usedInventory or subUsedInv, vendorClawback + subClawback, subLeafCost, remaining
  end

  if not unitPrice then return nil, itemId end
  shopping[itemId] = (shopping[itemId] or 0) + remaining
  local boughtCost = unitPrice * remaining
  return boughtCost, nil, usedInventory, vendorClawback, boughtCost, remaining
end

local function overlayStock(base)
  if not base or not next(base) then return {} end
  return setmetatable({}, { __index = base })
end

local function applyStockDelta(target, delta)
  if not delta then return end
  for k, v in pairs(delta) do
    target[k] = v
  end
end

local function recipeCostWithStock(recipe, expectedCrafts, craftedStock, inventoryStock, options, intermediateOutputs, producedStock, mutateInPlace)
  local craftedTrial = mutateInPlace and craftedStock or overlayStock(craftedStock)
  local inventoryTrial = mutateInPlace and inventoryStock or overlayStock(inventoryStock)
  local shopping = {}
  local directMaterials = {}
  local prepOps = {}
  local reagents = recipe[SPP.R.REAGENTS]
  local total, usedInventory, vendorClawback = 0, false, 0
  local trackVendor = options and options.subtractVendorSell == true
  for index = 1, #reagents, 2 do
    local itemId = reagents[index]
    local required = reagents[index + 1] * expectedCrafts
    local itemCost, missingItem, itemUsedInv, itemClawback, _, directRemaining = consumeMaterialWithDecomp(
      itemId, required, craftedTrial, inventoryTrial, options, shopping, prepOps, trackVendor, {}
    )
    if not itemCost then return nil, missingItem end
    total = total + itemCost
    if itemUsedInv then usedInventory = true end
    vendorClawback = vendorClawback + (itemClawback or 0)
    if (directRemaining or 0) > 0.0001 then
      directMaterials[itemId] = (directMaterials[itemId] or 0) + directRemaining
    end
  end
  local vendorRecovery = getRecipeVendorRecovery(recipe, expectedCrafts, options)
  local netVendorDelta = vendorRecovery - vendorClawback
  -- Clamp per-craft net cost at 0 for scoring so a vendor-profitable green recipe cannot exploit 1/chance.
  local scoredCost = trackVendor and math.max(0, total - netVendorDelta) or total
  -- Intermediate-craft lookahead: credit output items up to demandCap cumulative production (never refill 1-by-1 as a consumer drains stock).
  if intermediateOutputs then
    local outputItem = recipe[SPP.R.OUTPUT]
    local demandCap = outputItem and intermediateOutputs[outputItem]
    if demandCap and demandCap > 0 then
      local alreadyProduced = (producedStock and producedStock[outputItem])
        or (craftedStock and craftedStock[outputItem]) or 0
      local produced = expectedCrafts * (recipe[SPP.R.OUTPUT_QTY] or 1)
      local usefulQty = math.min(produced, math.max(0, demandCap - alreadyProduced))
      if usefulQty > 0 then
        local outPrice = SPP.Price:GetEffectivePrice(outputItem, options, {})
        if outPrice and outPrice > 0 then
          local unitCredit = math.min(outPrice, total / math.max(0.001, produced))
          local credit = usefulQty * unitCredit * INTERMEDIATE_CREDIT_RATIO
          scoredCost = math.max(0, scoredCost - credit)
        end
      end
    end
  end
  return total, nil, craftedTrial, inventoryTrial, shopping, usedInventory, netVendorDelta, scoredCost, directMaterials, prepOps
end

local function addRecipeOutput(recipe, expectedCrafts, stock)
  local outputItem = recipe[SPP.R.OUTPUT]
  if outputItem then
    stock[outputItem] = (stock[outputItem] or 0) + expectedCrafts * (recipe[SPP.R.OUTPUT_QTY] or 1)
  end
end

local function mergeShopping(target, source)
  for itemId, quantity in pairs(source or {}) do
    target[itemId] = (target[itemId] or 0) + quantity
  end
end

local function collectTouchedItems(itemId, options, touchedSet, touchedList, visiting)
  if not touchedSet[itemId] then
    touchedSet[itemId] = true
    table.insert(touchedList, itemId)
  end
  for _, entry in ipairs((SPP.Data and SPP.Data.conversionOutputs and SPP.Data.conversionOutputs[itemId]) or {}) do
    local conv = entry.conversion
    local inputs = entry.reverse and conv[6] or conv[5]
    for i = 1, #inputs, 2 do
      local inId = inputs[i]
      if not touchedSet[inId] then
        touchedSet[inId] = true
        table.insert(touchedList, inId)
      end
    end
  end
  if visiting[itemId] then return end
  local choice = SPP.Price and SPP.Price.GetChoice and SPP.Price:GetChoice(itemId, options) or nil
  if not choice or choice.type == "buy" then return end
  visiting[itemId] = true
  if choice.type == "recipe" and choice.recipe then
    local subReagents = choice.recipe[SPP.R.REAGENTS] or {}
    for i = 1, #subReagents, 2 do
      collectTouchedItems(subReagents[i], options, touchedSet, touchedList, visiting)
    end
  elseif choice.type == "conversion" and choice.entry then
    local conv = choice.entry.conversion
    local inputs = choice.entry.reverse and conv[6] or conv[5]
    for i = 1, #inputs, 2 do
      collectTouchedItems(inputs[i], options, touchedSet, touchedList, visiting)
    end
  end
  visiting[itemId] = nil
end

local function getRecipeTemplate(recipe, options)
  local bucket = options and options._activeTmplBucket
  if not bucket then
    local ctxKey = (options and options._activeCtxKey)
      or (SPP.Price and SPP.Price.GetContextKey and SPP.Price:GetContextKey(options)) or "default"
    local subKey = ctxKey .. (options and options.subtractVendorSell and ":v" or "")
    local cache = options and options._tmplCache
    if not cache then
      cache = {}
      if options then options._tmplCache = cache end
    end
    bucket = cache[subKey]
    if not bucket then
      bucket = {}
      cache[subKey] = bucket
    end
  end
  local tmpl = bucket[recipe]
  if tmpl then return tmpl end

  local touchedSet, touchedList = {}, {}
  local reagents = recipe[SPP.R.REAGENTS] or {}
  local unitCost, missingItem = 0, nil
  for idx = 1, #reagents, 2 do
    local itemId, qty = reagents[idx], reagents[idx + 1] or 1
    collectTouchedItems(itemId, options, touchedSet, touchedList, {})
    if unitCost then
      local _, itemUnit = SPP.Price:GetChoice(itemId, options)
      if not itemUnit then
        unitCost = nil
        missingItem = itemId
      else
        unitCost = unitCost + itemUnit * qty
      end
    end
  end
  local outItem = recipe[SPP.R.OUTPUT]
  local selfConsumesOutput = outItem and touchedSet[outItem] == true or false
  local vendorRec = getRecipeVendorRecovery(recipe, 1, options)
  local castSec, castEst = getRecipeCraftTime(recipe)
  tmpl = {
    unitCost = unitCost,
    missingItem = missingItem,
    vendorRecovery = vendorRec,
    touched = touchedList,
    selfConsumesOutput = selfConsumesOutput,
    craftSeconds = castSec,
    craftTimeEstimated = castEst
  }
  bucket[recipe] = tmpl
  return tmpl
end

local function evaluateRecipeBlock(recipe, skill, targetSkill, craftedStock, inventoryStock, options, blockLimit, intermediateOutputs, producedStock, forceMaterialize)
  local firstChance = SPP.Data:GetSkillupChance(recipe, skill)
  if firstChance <= 0 then return nil end

  local limit = blockLimit or BLOCK_SKILL_POINTS
  local lastSkill = math.min(targetSkill - 1, skill + limit - 1)
  local trackVendor = options and options.subtractVendorSell == true

  -- O(1) fast-path when no reagent (or decomposed sub-reagent) of this recipe exists in craftedStock or inventoryStock
  if not forceMaterialize then
    local tmpl = getRecipeTemplate(recipe, options)
    local hasStock = tmpl.selfConsumesOutput and limit > 1
    if not hasStock then
      local touched = tmpl.touched
      for i = 1, #touched do
        local id = touched[i]
        if (craftedStock and (craftedStock[id] or 0) > 0) or (inventoryStock and (inventoryStock[id] or 0) > 0) then
          hasStock = true
          break
        end
      end
    end
    if not hasStock then
      if not tmpl.unitCost then
        -- Fall back to full path to preserve exact leaf missingItem ID if a sub-reagent is missing
        local _, exactMissing = recipeCostWithStock(recipe, 1, craftedStock, inventoryStock, options)
        return nil, exactMissing or tmpl.missingItem
      end
      local unitCost = tmpl.unitCost
      local unitVendor = tmpl.vendorRecovery or 0
      local unitScored = trackVendor and math.max(0, unitCost - unitVendor) or unitCost
      local outputItem = recipe[SPP.R.OUTPUT]
      local demandCap = intermediateOutputs and outputItem and intermediateOutputs[outputItem] or nil
      local outQty = recipe[SPP.R.OUTPUT_QTY] or 1
      local outPrice
      local alreadyProduced = 0
      if demandCap and demandCap > 0 then
        outPrice = SPP.Price:GetEffectivePrice(outputItem, options, {})
        alreadyProduced = (producedStock and producedStock[outputItem])
          or (craftedStock and craftedStock[outputItem]) or 0
      end
      local totalGross, totalScored, totalVendorDelta, expectedCrafts, covered = 0, 0, 0, 0, 0
      for futureSkill = skill, lastSkill do
        local chance = futureSkill == skill and firstChance or SPP.Data:GetSkillupChance(recipe, futureSkill)
        if chance <= 0 then break end
        local crafts = 1 / chance
        local gross = unitCost * crafts
        local vDelta = unitVendor * crafts
        local scored = unitScored * crafts
        if demandCap and demandCap > 0 and outPrice and outPrice > 0 then
          local produced = crafts * outQty
          local usefulQty = math.min(produced, math.max(0, demandCap - alreadyProduced))
          if usefulQty > 0 then
            local unitCredit = math.min(outPrice, gross / math.max(0.001, produced))
            scored = math.max(0, scored - usefulQty * unitCredit * INTERMEDIATE_CREDIT_RATIO)
          end
          alreadyProduced = alreadyProduced + produced
        end
        totalGross = totalGross + gross
        totalScored = totalScored + scored
        totalVendorDelta = totalVendorDelta + vDelta
        expectedCrafts = expectedCrafts + crafts
        covered = covered + 1
      end
      if covered == 0 then return nil end
      local desired = lastSkill - skill + 1
      local shortRoutePenalty = limit > 1 and (1 + ((desired - covered) * 0.02)) or 1
      return {
        reagentCost = totalGross,
        scoredCost = totalScored,
        vendorDelta = totalVendorDelta,
        expectedCrafts = expectedCrafts,
        covered = covered,
        score = (totalScored / covered) * shortRoutePenalty,
        usedInventory = false,
        fromTemplate = true,
        craftSecondsPerCast = tmpl.craftSeconds
      }
    end
  end

  local craftedTrial = overlayStock(craftedStock)
  local producedTrial = producedStock and overlayStock(producedStock) or nil
  local inventoryTrial = overlayStock(inventoryStock)
  local shopping = {}
  local directMaterials = {}
  local prepOps = {}
  local totalGross, totalScored, totalVendorDelta, expectedCrafts, covered, usedInventory = 0, 0, 0, 0, 0, false
  for futureSkill = skill, lastSkill do
    local chance = futureSkill == skill and firstChance or SPP.Data:GetSkillupChance(recipe, futureSkill)
    if chance <= 0 then break end
    local crafts = 1 / chance
    local grossCost, missingItem, nextCrafted, nextInventory, stepShopping, stepUsedInventory, vendorDelta, scoredCost, stepDirect, stepPrep =
      recipeCostWithStock(recipe, crafts, craftedTrial, inventoryTrial, options, intermediateOutputs, producedTrial, true)
    if not grossCost then return nil, missingItem end
    totalGross = totalGross + grossCost
    totalScored = totalScored + (scoredCost or grossCost)
    totalVendorDelta = totalVendorDelta + (vendorDelta or 0)
    expectedCrafts = expectedCrafts + crafts
    covered = covered + 1
    craftedTrial = nextCrafted
    inventoryTrial = nextInventory
    mergeShopping(shopping, stepShopping)
    mergeShopping(directMaterials, stepDirect)
    appendPrepOps(prepOps, stepPrep)
    usedInventory = usedInventory or stepUsedInventory
    addRecipeOutput(recipe, crafts, craftedTrial)
    if producedTrial then addRecipeOutput(recipe, crafts, producedTrial) end
  end
  if covered == 0 then return nil end
  local desired = lastSkill - skill + 1
  local shortRoutePenalty = limit > 1 and (1 + ((desired - covered) * 0.02)) or 1
  return {
    reagentCost = totalGross,
    scoredCost = totalScored,
    vendorDelta = totalVendorDelta,
    expectedCrafts = expectedCrafts,
    covered = covered,
    score = (totalScored / covered) * shortRoutePenalty,
    craftedStock = craftedTrial,
    inventoryStock = inventoryTrial,
    shopping = shopping,
    directMaterials = directMaterials,
    prepOps = prepOps,
    usedInventory = usedInventory
  }
end

local function isBetterCandidate(candidate, current, routeMode)
  if not current then return true end
  if routeMode == "fast" and math.abs(candidate.fastScore - current.fastScore) > 0.001 then
    return candidate.fastScore < current.fastScore
  end
  local cScore = candidate.effectiveScore or candidate.score
  local curScore = current.effectiveScore or current.score
  if math.abs(cScore - curScore) > 0.0001 then
    return cScore < curScore
  end
  return candidate.fastScore < current.fastScore
end

local function shouldSwitchRecipe(previous, best, routeMode)
  if routeMode == "fast" then
    local speedSavings = previous.fastScore > 0 and ((previous.fastScore - best.fastScore) / previous.fastScore) or 0
    if speedSavings >= FAST_SWITCH_THRESHOLD then return true end
    local prevScore = previous.effectiveScore or previous.score
    local bestScore = best.effectiveScore or best.score
    local costSavings = prevScore > 0 and ((prevScore - bestScore) / prevScore) or 0
    return math.abs(speedSavings) < 0.01 and costSavings >= ECONOMY_SWITCH_THRESHOLD
  end
  local prevScore = previous.effectiveScore or previous.score
  local bestScore = best.effectiveScore or best.score
  if prevScore <= 0 then return bestScore < prevScore end
  local savings = (prevScore - bestScore) / prevScore
  return savings >= ECONOMY_SWITCH_THRESHOLD
end

local function isSpellKnownByPlayer(spellId, options)
  if not spellId then return false end
  return (options and options.knownRecipes and options.knownRecipes[spellId])
    or (IsSpellKnown and IsSpellKnown(spellId))
    or (IsPlayerSpell and IsPlayerSpell(spellId))
    or false
end

local function isRecipeKnown(recipe, options)
  return isSpellKnownByPlayer(recipe[SPP.R.SPELL], options)
end

local function shouldEvaluateRecipe(recipe, options)
  if SPP.Data and SPP.Data.IsCooldownRecipe and SPP.Data:IsCooldownRecipe(recipe) then
    return false
  end
  if not isRecipeKnown(recipe, options)
    and SPP.Data:IsSeasonalRecipe(recipe, options.maxExpansion or 2, options.maxPhase or 9) then
    return false
  end
  return isRecipeKnown(recipe, options)
    or SPP.Data:IsCommonRecipe(recipe, options.maxExpansion or 2, options.maxPhase or 9)
    or SPP.Data:IsVendorRecipe(recipe, options.maxExpansion or 2, options.maxPhase or 9)
    or options.includeRareRecipes
end

local function getCompletedMandatoryRank(recipes, craftedStock, inventoryStock)
  local completedRank = 0
  for _, recipe in ipairs(recipes) do
    local rank = recipe[SPP.R.MANDATORY]
    local output = recipe[SPP.R.OUTPUT]
    if rank and output and ((craftedStock[output] or 0) + (inventoryStock[output] or 0)) >= 1 then
      completedRank = math.max(completedRank, rank)
    end
  end
  return completedRank
end

local function hasRequiredCraft(recipe, craftedStock, inventoryStock)
  local output = recipe[SPP.R.OUTPUT]
  return output and ((craftedStock[output] or 0) + (inventoryStock[output] or 0)) >= 1
end

local function isProgressionRecipe(recipe)
  return recipe[SPP.R.MANDATORY] or recipe[SPP.R.REQUIRED]
end

local function shouldSkipProgressionRecipe(recipe, options)
  if not isProgressionRecipe(recipe) or not options.skipUnavailableProgression
    or not recipe[SPP.R.RECIPE_ITEM] then return false end
  if isRecipeKnown(recipe, options) then return false end
  local recipeItem = recipe[SPP.R.RECIPE_ITEM]
  return not options.inventory or (options.inventory[recipeItem] or 0) < 1
end

local function getMandatoryProgression(recipes, skill, targetSkill, craftedStock, inventoryStock, options)
  local completedRank = getCompletedMandatoryRank(recipes, craftedStock, inventoryStock)
  local dueRecipe, nextSkill
  for _, recipe in ipairs(recipes) do
    local rank = recipe[SPP.R.MANDATORY]
    local requiredCraft = recipe[SPP.R.REQUIRED]
    local learn = recipe[SPP.R.LEARN]
    local missingRequiredCraft = requiredCraft and not hasRequiredCraft(recipe, craftedStock, inventoryStock)
    local missingRank = rank and rank > completedRank
    if not shouldSkipProgressionRecipe(recipe, options)
      and (missingRequiredCraft or missingRank) and learn < targetSkill
      and SPP.Data:IsAvailable(
        recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], options.maxExpansion or 2, options.maxPhase or 9
      ) then
      if learn <= skill then
        if not dueRecipe or learn < dueRecipe[SPP.R.LEARN]
          or (learn == dueRecipe[SPP.R.LEARN]
            and (rank or math.huge) < (dueRecipe[SPP.R.MANDATORY] or math.huge)) then
          dueRecipe = recipe
        end
      elseif not nextSkill or learn < nextSkill then
        nextSkill = learn
      end
    end
  end
  return dueRecipe, nextSkill
end

local function recipeOverlapsSkillRange(recipe, startSkill, targetSkill)
  local firstSkill = math.max(startSkill, recipe[SPP.R.LEARN])
  local lastSkillExclusive = math.min(targetSkill, recipe[SPP.R.GRAY])
  return firstSkill < lastSkillExclusive, firstSkill, lastSkillExclusive
end

local function addRefreshMaterial(shopping, itemId, quantity, options, visiting)
  quantity = math.max(0, quantity - ((options.inventory and options.inventory[itemId]) or 0))
  if quantity <= 0 then return end
  quantity = math.min(quantity, options.refreshQuantityCap or REFRESH_QUANTITY_CAP)
  shopping[itemId] = math.max(shopping[itemId] or 0, quantity)
  if visiting[itemId] then return end
  visiting[itemId] = true

  for _, recipe in ipairs(SPP.Data.outputs[itemId] or {}) do
    if SPP.Price:CanCraftRecipe(recipe, options)
      and SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], options.maxExpansion or 2, options.maxPhase or 9) then
      local outputQuantity = recipe[SPP.R.OUTPUT_QTY] or 1
      local reagents = recipe[SPP.R.REAGENTS]
      for index = 1, #reagents, 2 do
        addRefreshMaterial(shopping, reagents[index], quantity * reagents[index + 1] / outputQuantity, options, visiting)
      end
    end
  end

  for _, entry in ipairs(SPP.Data.conversionOutputs[itemId] or {}) do
    local conversion = entry.conversion
    if SPP.Data:IsAvailable(conversion[2], conversion[3], options.maxExpansion or 2, options.maxPhase or 9) then
      local inputs = entry.reverse and conversion[6] or conversion[5]
      local outputs = entry.reverse and conversion[5] or conversion[6]
      local outputQuantity = 1
      for index = 1, #outputs, 2 do
        if outputs[index] == itemId then outputQuantity = outputs[index + 1] break end
      end
      for index = 1, #inputs, 2 do
        addRefreshMaterial(shopping, inputs[index], quantity * inputs[index + 1] / outputQuantity, options, visiting)
      end
    end
  end
  visiting[itemId] = nil
end

local function getRecipeAccess(recipe, options, acquiredRecipes)
  local spellId = recipe[SPP.R.SPELL]
  if options and options._bannedSpells and options._bannedSpells[spellId] then
    return false
  end
  if acquiredRecipes and acquiredRecipes[spellId] then return true end
  local accessCache = options and options._accessCache
  if accessCache then
    local cached = accessCache[spellId]
    if cached then
      return cached[1], cached[2], cached[3], cached[4], cached[5]
    end
  end
  local function storeAndReturn(a, b, c, d, e)
    if accessCache then
      accessCache[spellId] = { a, b, c, d, e }
    end
    return a, b, c, d, e
  end
  -- Never build leveling steps on long-cooldown crafts (Mooncloth 4d, Transmutes 20-48h, Void Sphere, etc.)
  if SPP.Data and SPP.Data.IsCooldownRecipe and SPP.Data:IsCooldownRecipe(recipe) then
    return storeAndReturn(false, nil, nil, "cooldown")
  end
  if isRecipeKnown(recipe, options) then return storeAndReturn(true) end
  local maxExpansion, maxPhase = options.maxExpansion or 2, options.maxPhase or 9
  local recipeItem = recipe[SPP.R.RECIPE_ITEM]
  if SPP.Data:IsSeasonalRecipe(recipe, maxExpansion, maxPhase) then
    return storeAndReturn(false, recipeItem, nil, "seasonal")
  end
  if SPP.Data:IsCommonRecipe(recipe, maxExpansion, maxPhase) then
    local reqSpec = SPP.Data.GetRecipeSpecialization and SPP.Data:GetRecipeSpecialization(recipe, maxExpansion, maxPhase) or nil
    if reqSpec and not isSpellKnownByPlayer(reqSpec, options) then
      return storeAndReturn(false, nil, nil, "specialization")
    end
    -- Recipes learned automatically do not require a trainer visit.
    if not SPP.Data:HasRecipeSourceType(recipe, 1, maxExpansion, maxPhase) then
      return storeAndReturn(true)
    end
    return storeAndReturn(true, nil, nil, "trainer")
  end
  if recipeItem and options.inventory and (options.inventory[recipeItem] or 0) >= 1 then
    return storeAndReturn(true, nil, 0, "owned", recipeItem)
  end
  local vendorRecipe = SPP.Data:IsVendorRecipe(recipe, maxExpansion, maxPhase)
  local dungeonOnlyVendor = vendorRecipe and SPP.Data.IsDungeonVendorOnly
    and SPP.Data:IsDungeonVendorOnly(recipe, maxExpansion, maxPhase) or false
  local discountedVendorPrice = nil
  if vendorRecipe and recipeItem then
    if SPP.Data.GetDiscountedVendorPrice then
      discountedVendorPrice = SPP.Data:GetDiscountedVendorPrice(recipeItem)
    end
    discountedVendorPrice = discountedVendorPrice or SPP.Data:GetVendorPrice(recipeItem) or 0
  end
  if vendorRecipe then
    local limited = SPP.Data:IsLimitedVendorRecipe(recipe, maxExpansion, maxPhase)
    local stock = recipeItem and ColeProfessionPlannerDB and ColeProfessionPlannerDB.vendorRecipeStock
      and ColeProfessionPlannerDB.vendorRecipeStock[recipeItem] or nil
    local freshStock = stock and currentTime() - (stock.checkedAt or 0) <= VENDOR_STOCK_TTL_SECONDS
    if options.includeVendorRecipes and not dungeonOnlyVendor and (not limited or (freshStock and stock.available)) then
      return storeAndReturn(true, recipeItem, discountedVendorPrice or 0, "vendor", recipeItem)
    end
  end
  local blockedKind = vendorRecipe
    and (dungeonOnlyVendor and "dungeon-vendor" or (options.includeVendorRecipes and "vendor-unconfirmed" or "vendor-optional"))
    or nil
  local blockedCost = vendorRecipe and (discountedVendorPrice or 0) or nil
  if not options.includeRareRecipes then return storeAndReturn(false, recipeItem, blockedCost, blockedKind, recipeItem) end
  if not recipeItem then return storeAndReturn(false) end
  local available, price
  if SPP.Auctionator and SPP.Auctionator.IsItemCurrentlyAvailable then
    available, price = SPP.Auctionator:IsItemCurrentlyAvailable(recipeItem)
  end
  if available and price then return storeAndReturn(true, recipeItem, price, "auction", recipeItem) end
  -- If a fresh volume scan explicitly recorded available == 0, respect that the recipe is absent on AH.
  local volRec = ColeProfessionPlannerDB and ColeProfessionPlannerDB.volumePrices
    and ColeProfessionPlannerDB.volumePrices[recipeItem]
  local volFreshAbsent = volRec and volRec.timestamp and (currentTime() - volRec.timestamp) <= (30 * 60)
    and (volRec.available or 0) == 0
  if not volFreshAbsent then
    if SPP.Price and SPP.Price.IsAuctionatorPricesEnabled and SPP.Price:IsAuctionatorPricesEnabled()
      and SPP.Price.GetAuctionatorDirectPrice then
      local aucPrice = SPP.Price:GetAuctionatorDirectPrice(recipeItem)
      if aucPrice and aucPrice > 0 then
        return storeAndReturn(true, recipeItem, aucPrice, "auction", recipeItem)
      end
    end
    if SPP.VanillaScanner and SPP.VanillaScanner.GetStoredPrice then
      local storedPrice = SPP.VanillaScanner:GetStoredPrice(recipeItem)
      if storedPrice and storedPrice > 0 then
        return storeAndReturn(true, recipeItem, storedPrice, "auction", recipeItem)
      end
    end
  end
  local kind = blockedKind or "auction"
  return storeAndReturn(false, recipeItem, blockedCost, kind, recipeItem)
end

local function computeIntermediateOutputs(recipes, startSkill, targetSkill, options)
  local maxExp, maxPhase = options.maxExpansion or 2, options.maxPhase or 9
  local producedAt = {}
  for _, recipe in ipairs(recipes) do
    local out = recipe[SPP.R.OUTPUT]
    if out and not isProgressionRecipe(recipe)
      and SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExp, maxPhase)
      and recipe[SPP.R.LEARN] < targetSkill and recipe[SPP.R.GRAY] > startSkill then
      local allowed = getRecipeAccess(recipe, options, {})
      if allowed then
        if not producedAt[out] or recipe[SPP.R.LEARN] < producedAt[out] then
          producedAt[out] = recipe[SPP.R.LEARN]
        end
      end
    end
  end
  local demand = {}
  for _, recipe in ipairs(recipes) do
    if not isProgressionRecipe(recipe)
      and SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExp, maxPhase)
      and recipe[SPP.R.LEARN] < targetSkill and recipe[SPP.R.GRAY] > startSkill then
      local allowed = getRecipeAccess(recipe, options, {})
      if allowed then
        local reagents = recipe[SPP.R.REAGENTS] or {}
        for i = 1, #reagents, 2 do
          local itemId, qty = reagents[i], reagents[i + 1] or 1
          if producedAt[itemId] and recipe[SPP.R.LEARN] >= producedAt[itemId] then
            demand[itemId] = math.min(INTERMEDIATE_STOCK_CAP, (demand[itemId] or 0) + qty * 5)
          end
        end
      end
    end
  end
  return next(demand) and demand or nil
end

local function getRecipeUnitNetCost(recipe, options)
  local tmpl = getRecipeTemplate(recipe, options)
  if not tmpl or not tmpl.unitCost then return nil end
  if options and options.subtractVendorSell then
    return math.max(0, tmpl.unitCost - (tmpl.vendorRecovery or 0))
  end
  return tmpl.unitCost
end

local function isUsedAsReagent(itemId)
  if not itemId then return false end
  local cache = SPP.Planner._reagentItemSet
  if not cache then
    cache = {}
    for _, recipeList in pairs((SPP.Data and SPP.Data.professions) or {}) do
      for _, rec in ipairs(recipeList) do
        local reagents = rec[SPP.R.REAGENTS]
        if reagents then
          for i = 1, #reagents, 2 do
            cache[reagents[i]] = true
          end
        end
      end
    end
    SPP.Planner._reagentItemSet = cache
  end
  return cache[itemId] == true
end

local function recordAcquisition(recipe, kind, options)
  if not kind then return end
  local spell = recipe[SPP.R.SPELL]
  if options.acquiredRecipes[spell] then return end
  options.acquiredRecipes[spell] = true
  if kind ~= "trainer" and isUsedAsReagent(recipe[SPP.R.OUTPUT]) then
    -- Alternative routes share price/template buckets. A count alone
    -- collides when each route learns a different intermediate recipe.
    options._acquiredVersion = options._acquiredVersion .. "." .. spell
  end
end

local function updateBaselineWithRecipe(baseline, recipe, startSkill, targetSkill, options)
  if not baseline or not recipe then return false end
  local unitCost = getRecipeUnitNetCost(recipe, options)
  if not unitCost then return false end
  local first = math.max(startSkill, recipe[SPP.R.LEARN] or 1)
  local last = math.min(targetSkill - 1, (recipe[SPP.R.GRAY] or first) - 1)
  local improved = false
  for s = first, last do
    local chance = SPP.Data:GetSkillupChance(recipe, s)
    if chance > 0 then
      local stepCost = unitCost / chance
      if not baseline[s] or stepCost < baseline[s] then
        baseline[s] = stepCost
        improved = true
      end
    end
  end
  if improved and baseline._amortSuffix then
    for _, ctxBucket in pairs(baseline._amortSuffix) do
      for rec in pairs(ctxBucket) do
        local rLearn = rec[SPP.R.LEARN] or 1
        local rGray = rec[SPP.R.GRAY] or rLearn
        if rLearn <= last and rGray > first then
          ctxBucket[rec] = nil
        end
      end
    end
  end
  return improved
end

local function computeBaselinePerSkill(recipes, startSkill, targetSkill, options, acquiredRecipes)
  local baseline = {}
  local maxExp, maxPhase = options.maxExpansion or 2, options.maxPhase or 9
  for _, recipe in ipairs(recipes) do
    if SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExp, maxPhase)
      and not isProgressionRecipe(recipe)
      and recipe[SPP.R.LEARN] < targetSkill
      and recipe[SPP.R.GRAY] > startSkill then
      local allowed, _, acqCost = getRecipeAccess(recipe, options, acquiredRecipes)
      if allowed and (not acqCost or acqCost <= 0) then
        local unitCost = getRecipeUnitNetCost(recipe, options)
        if unitCost then
          local first = math.max(startSkill, recipe[SPP.R.LEARN])
          local last = math.min(targetSkill - 1, recipe[SPP.R.GRAY] - 1)
          for s = first, last do
            local chance = SPP.Data:GetSkillupChance(recipe, s)
            if chance > 0 then
              local stepCost = unitCost / chance
              if not baseline[s] or stepCost < baseline[s] then
                baseline[s] = stepCost
              end
            end
          end
        end
      end
    end
  end
  baseline._amortSuffix = {}
  return baseline
end

local function amortizeAcquisitionCost(recipe, skill, targetSkill, acquisitionCost, fallbackCovered, baseline, options)
  if not acquisitionCost or acquisitionCost <= 0 then return 0 end
  local ctxKey = (options and options._activeCtxKey)
    or (SPP.Price and SPP.Price.GetContextKey and SPP.Price:GetContextKey(options)) or "default"
  local cacheBucket = baseline._amortSuffix
  if not cacheBucket then
    cacheBucket = {}
    baseline._amortSuffix = cacheBucket
  end
  local ctxBucket = cacheBucket[ctxKey]
  if not ctxBucket then
    ctxBucket = {}
    cacheBucket[ctxKey] = ctxBucket
  end
  local entry = ctxBucket[recipe]
  if entry == nil then
    local unitCost = getRecipeUnitNetCost(recipe, options)
    if not unitCost then
      entry = false
    else
      local first = math.max(1, recipe[SPP.R.LEARN] or 1)
      local last = math.min(targetSkill - 1, (recipe[SPP.R.GRAY] or first) - 1)
      local useful, savings, gaps = {}, {}, {}
      local u, sav, g = 0, 0, 0
      for s = last, first, -1 do
        local chance = SPP.Data:GetSkillupChance(recipe, s)
        if chance > 0 then
          local stepCost = unitCost / chance
          local base = baseline[s]
          if not base then
            u = u + 1
            g = g + 1
          elseif stepCost < base then
            u = u + 1
            sav = sav + (base - stepCost)
          end
        end
        useful[s] = u
        savings[s] = sav
        gaps[s] = g
      end
      entry = { useful = useful, savings = savings, gaps = gaps }
    end
    ctxBucket[recipe] = entry
  end
  if entry then
    local usefulPoints = entry.useful[skill] or 0
    if usefulPoints > 0 and ((entry.gaps[skill] or 0) > 0 or (entry.savings[skill] or 0) > acquisitionCost) then
      return acquisitionCost / usefulPoints
    end
  end
  return acquisitionCost / math.max(1, fallbackCovered or 1)
end

local function createRankUnlockStep(profession, cap, maxExpansion)
  local unlock = SPP.Data and SPP.Data.GetProfessionRankUnlock
    and SPP.Data:GetProfessionRankUnlock(profession, cap, maxExpansion) or nil
  if not unlock then return nil end
  local synthRecipe = {
    [SPP.R.SPELL] = 0,
    [SPP.R.NAME] = string.format("Unlock %s (%d-%d)", unlock.tier or "Artisan", unlock.cap, unlock.nextCap),
    [SPP.R.EXPANSION] = cap >= 300 and 2 or 1,
    [SPP.R.PHASE] = 1,
    [SPP.R.PHASE_EXACT] = 1,
    [SPP.R.LEARN] = cap,
    [SPP.R.ORANGE] = cap,
    [SPP.R.YELLOW] = cap,
    [SPP.R.GREEN] = cap,
    [SPP.R.GRAY] = cap,
    [SPP.R.SOURCE] = {},
    [SPP.R.REAGENTS] = {},
    [SPP.R.PROFESSION] = profession
  }
  return {
    recipe = synthRecipe,
    fromSkill = cap,
    toSkill = cap,
    expectedCrafts = 0,
    unitCost = 0,
    cost = 0,
    grossCost = 0,
    vendorRecovery = 0,
    materials = {},
    craftSeconds = 0,
    craftTimeEstimated = false,
    rankUnlock = true,
    unlockCap = cap,
    unlockInfo = unlock
  }
end

local RANK_UNLOCK_CAPS = { 150, 225, 300 }

local function getDueOrNextRankUnlock(profession, skill, targetSkill, options, unlockedCaps)
  if not (options and options.includeRankUnlocks) then return nil, nil end
  local maxExp = options.maxExpansion or 2
  local currentMaxRank = options.currentMaxRank
  local nextCap
  for _, cap in ipairs(RANK_UNLOCK_CAPS) do
    if not unlockedCaps[cap]
      and cap < targetSkill
      and (currentMaxRank == nil or currentMaxRank <= cap)
      and SPP.Data and SPP.Data.GetProfessionRankUnlock
      and SPP.Data:GetProfessionRankUnlock(profession, cap, maxExp) then
      if skill >= cap then
        return cap, nil
      elseif not nextCap or cap < nextCap then
        nextCap = cap
      end
    end
  end
  return nil, nextCap
end

local function createMiningGatherStep(fromSkill, toSkill)
  local synthRecipe = {
    [SPP.R.SPELL] = 0,
    [SPP.R.NAME] = "Mine ore veins",
    [SPP.R.EXPANSION] = 1,
    [SPP.R.PHASE] = 1,
    [SPP.R.PHASE_EXACT] = 1,
    [SPP.R.LEARN] = fromSkill,
    [SPP.R.ORANGE] = fromSkill,
    [SPP.R.YELLOW] = toSkill,
    [SPP.R.GREEN] = toSkill,
    [SPP.R.GRAY] = toSkill,
    [SPP.R.SOURCE] = {},
    [SPP.R.REAGENTS] = {},
    [SPP.R.PROFESSION] = "mining"
  }
  return {
    recipe = synthRecipe,
    fromSkill = fromSkill,
    toSkill = toSkill,
    expectedCrafts = 0,
    unitCost = 0,
    cost = 0,
    grossCost = 0,
    vendorRecovery = 0,
    materials = {},
    craftSeconds = 0,
    craftTimeEstimated = false,
    gathering = true
  }
end

local function getNextRecipeUnlock(recipes, skill, targetSkill, options, acquiredRecipes)
  local nextSkill
  for _, recipe in ipairs(recipes) do
    local learn = recipe[SPP.R.LEARN]
    if not isProgressionRecipe(recipe) and learn > skill and learn < targetSkill
      and SPP.Data:IsAvailable(
        recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], options.maxExpansion or 2, options.maxPhase or 9
      ) then
      local allowed = getRecipeAccess(recipe, options, acquiredRecipes)
      if allowed and (not nextSkill or learn < nextSkill) then nextSkill = learn end
    end
  end
  return nextSkill
end

function SPP.Planner:BuildRefreshShopping(profession, startSkill, targetSkill, options)
  options = options or {}
  options.refreshQuantityCap = options.refreshQuantityCap or REFRESH_QUANTITY_CAP
  local savedActiveProf, savedActiveSkill = options.activeProfession, options.activeSkill
  options.activeProfession = profession
  options.activeSkill = targetSkill
  local shopping = {}
  local recipes = SPP.Data.professions[profession] or {}
  local completedMandatoryRank = getCompletedMandatoryRank(recipes, {}, options.inventory or {})
  for _, recipe in ipairs(recipes) do
    local overlaps, firstSkill, lastSkillExclusive = recipeOverlapsSkillRange(recipe, startSkill, targetSkill)
    local mandatoryRank = recipe[SPP.R.MANDATORY]
    local skipProgression = shouldSkipProgressionRecipe(recipe, options)
    local requiredCraft = recipe[SPP.R.REQUIRED]
      and not hasRequiredCraft(recipe, {}, options.inventory or {})
      and recipe[SPP.R.LEARN] < targetSkill
    local mandatory = not skipProgression and ((mandatoryRank and mandatoryRank > completedMandatoryRank
      and recipe[SPP.R.LEARN] < targetSkill) or requiredCraft
    )
    local eligible = mandatory or (not isProgressionRecipe(recipe) and overlaps)
    if eligible and SPP.Data:IsAvailable(
      recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], options.maxExpansion or 2, options.maxPhase or 9
    ) and shouldEvaluateRecipe(recipe, options) then
      if options.includeRareRecipes
        and not isRecipeKnown(recipe, options)
        and not SPP.Data:IsCommonRecipe(recipe, options.maxExpansion or 2, options.maxPhase or 9)
        and recipe[SPP.R.RECIPE_ITEM] then
        shopping[recipe[SPP.R.RECIPE_ITEM]] = math.max(shopping[recipe[SPP.R.RECIPE_ITEM]] or 0, 1)
      end
      local expectedCrafts = mandatory and 1 or 0
      if not mandatory then
        for skill = firstSkill, lastSkillExclusive - 1 do
          local chance = SPP.Data:GetSkillupChance(recipe, skill)
          if chance > 0 then expectedCrafts = expectedCrafts + (1 / chance) end
        end
      end
      if expectedCrafts > 0 then
        local reagents = recipe[SPP.R.REAGENTS]
        for index = 1, #reagents, 2 do
          local itemId = reagents[index]
          local quantity = reagents[index + 1] * expectedCrafts
          addRefreshMaterial(shopping, itemId, quantity, options, {})
        end
      end
    end
  end
  options.activeProfession = savedActiveProf
  options.activeSkill = savedActiveSkill
  return shopping
end

function SPP.Planner:GetRefreshQuantityCap()
  return REFRESH_QUANTITY_CAP
end

function SPP.Planner:GetInventoryFilter(profession, startSkill, targetSkill, options)
  options = options or {}
  local filter = self:BuildRefreshShopping(profession, startSkill, targetSkill, options)
  local maxExpansion, maxPhase = options.maxExpansion or 2, options.maxPhase or 9
  for _, recipe in ipairs(SPP.Data.professions[profession] or {}) do
    if SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExpansion, maxPhase) then
      if isProgressionRecipe(recipe) then
        local output = recipe[SPP.R.OUTPUT]
        if output and not filter[output] then filter[output] = 1 end
        local recipeItem = recipe[SPP.R.RECIPE_ITEM]
        if recipeItem and not filter[recipeItem] then filter[recipeItem] = 1 end
      elseif recipe[SPP.R.RECIPE_ITEM] and recipeOverlapsSkillRange(recipe, startSkill, targetSkill) then
        local recipeItem = recipe[SPP.R.RECIPE_ITEM]
        if not filter[recipeItem] then filter[recipeItem] = 1 end
      end
    end
  end
  return filter
end

local function buildPriceScan(profession, startSkill, targetSkill, options, refreshShopping, requiredItems)
  local shopping, count = {}, 0
  for itemId, quantity in pairs(refreshShopping) do
    if (not requiredItems or requiredItems[itemId]) and not SPP.Price:GetUnitPrice(itemId) then
      shopping[itemId] = math.ceil(quantity)
      count = count + 1
    end
  end
  if count == 0 then return nil end
  return {
    profession = profession, fromSkill = startSkill, toSkill = targetSkill,
    maxExpansion = options.maxExpansion or 2, maxPhase = options.maxPhase or 9,
    routeMode = options.routeMode or "economy",
    includeVendorRecipes = options.includeVendorRecipes == true,
    totalCost = nil, steps = {}, shopping = shopping, usedInventory = options.inventory ~= nil,
    refreshShopping = refreshShopping, priceDiscovery = true, missingPriceCount = count
  }
end

function SPP.Planner:BuildPriceScan(profession, startSkill, targetSkill, options)
  options = options or {}
  local refreshShopping = self:BuildRefreshShopping(profession, startSkill, targetSkill, options)
  return buildPriceScan(profession, startSkill, targetSkill, options, refreshShopping)
end

local expandPrepSteps

function SPP.Planner:Build(profession, startSkill, targetSkill, options)
  options = options or {}
  local routeMode = options.routeMode == "fast" and "fast" or "economy"
  local subtractVendorSell = options.subtractVendorSell == true
  local recipes = SPP.Data.professions[profession]
  if not recipes then return nil, T("Unknown profession") end
  local maxSkill = (options.maxExpansion or 2) == 1 and 300 or 375
  if startSkill < 1 or targetSkill > maxSkill or startSkill >= targetSkill then return nil, T("Invalid skill range") end

  if not options._skipCrossCheck then
    SPP.Price:ClearCache()
    options._accessCache = {}
    options._tmplCache = {}
  else
    options._accessCache = options._accessCache or {}
    options._tmplCache = options._tmplCache or {}
  end
  local acquiredRecipes = {}
  options.acquiredRecipes = acquiredRecipes
  options._acquiredVersion = 0
  options._activeCtxKey, options._activeTmplBucket = nil, nil
  local refreshShopping = options._refreshShopping or self:BuildRefreshShopping(profession, startSkill, targetSkill, options)
  options.activeProfession = profession
  options.activeSkill = startSkill
  local steps, grossTotal, vendorRecoveryTotal, shopping = {}, 0, 0, {}
  local acquisitionByItem = {}
  local skippedMissingItems = {}
  local craftedStock = {}
  local craftedProduced = {}
  local inventoryStock = SPP.Inventory:Copy(options.inventory)
  local previousRecipe, previousUsedInventory, inventoryApplied = nil, false, false
  local opportunityMap, seasonalMap, usedRecipes = {}, {}, {}
  local maxExp, maxPhase = options.maxExpansion or 2, options.maxPhase or 9
  local eligibleRecipes = options._baseEligibleRecipes
  if not eligibleRecipes then
    eligibleRecipes = {}
    for _, recipe in ipairs(recipes) do
      if not isProgressionRecipe(recipe)
        and recipe[SPP.R.LEARN] < targetSkill
        and (recipe[SPP.R.GRAY] or 0) > startSkill
        and not (SPP.Data and SPP.Data.IsCooldownRecipe and SPP.Data:IsCooldownRecipe(recipe))
        and SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExp, maxPhase) then
        table.insert(eligibleRecipes, recipe)
      end
    end
  end
  local recipesAtSkill = options._recipesAtSkill
  if not recipesAtSkill then
    recipesAtSkill = {}
    for _, recipe in ipairs(eligibleRecipes) do
      local first = math.max(startSkill, recipe[SPP.R.LEARN] or 1)
      local last = math.min(targetSkill - 1, (recipe[SPP.R.GRAY] or first) - 1)
      for s = first, last do
        local list = recipesAtSkill[s]
        if not list then
          list = {}
          recipesAtSkill[s] = list
        end
        table.insert(list, recipe)
      end
    end
  end
  if options._bannedSpells then
    local filtered = {}
    for _, recipe in ipairs(eligibleRecipes) do
      if not options._bannedSpells[recipe[SPP.R.SPELL]] then
        table.insert(filtered, recipe)
      end
    end
    eligibleRecipes = filtered
  end
  local skippedProgressionRecipes = {}
  local completedMandatoryRank = getCompletedMandatoryRank(recipes, {}, inventoryStock)
  for _, recipe in ipairs(recipes) do
    local rank = recipe[SPP.R.MANDATORY]
    local alreadyOwnedTool = recipe[SPP.R.REQUIRED] and hasRequiredCraft(recipe, {}, inventoryStock)
    if isProgressionRecipe(recipe) and recipe[SPP.R.LEARN] < targetSkill
      and SPP.Data:IsAvailable(
        recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExp, maxPhase
      )
      and shouldSkipProgressionRecipe(recipe, options)
      and not alreadyOwnedTool
      and (not rank or rank > completedMandatoryRank) then
      table.insert(skippedProgressionRecipes, recipe)
    end
  end
  local baseline = computeBaselinePerSkill(eligibleRecipes, startSkill, targetSkill, options, acquiredRecipes)
  local intermediateOutputs = (routeMode == "economy" and options._useIntermediateLookahead)
    and computeIntermediateOutputs(eligibleRecipes, startSkill, targetSkill, options) or nil
  local stepBlockLimit = routeMode == "fast" and BLOCK_SKILL_POINTS or 1
  local skill = startSkill
  local completedMandatorySpells = {}
  local unlockedCaps = {}
  while skill < targetSkill do
    options.activeSkill = skill
    local activeCtxKey = (SPP.Price and SPP.Price.GetContextKey and SPP.Price:GetContextKey(options)) or "default"
    options._activeCtxKey = activeCtxKey
    local activeSubKey = activeCtxKey .. (subtractVendorSell and ":v" or "")
    local activeTmplBucket = options._tmplCache[activeSubKey]
    if not activeTmplBucket then
      activeTmplBucket = {}
      options._tmplCache[activeSubKey] = activeTmplBucket
    end
    options._activeTmplBucket = activeTmplBucket
    local dueUnlockCap, nextUnlockCap = getDueOrNextRankUnlock(profession, skill, targetSkill, options, unlockedCaps)
    if dueUnlockCap then
      unlockedCaps[dueUnlockCap] = true
      local unlockStep = createRankUnlockStep(profession, dueUnlockCap, options.maxExpansion or 2)
      if unlockStep then
        table.insert(steps, unlockStep)
        previousRecipe = nil
        previousUsedInventory = false
      end
    else
    local mandatoryRecipe, nextMandatorySkill = getMandatoryProgression(
      recipes, skill, targetSkill, craftedStock, inventoryStock, options
    )
    if mandatoryRecipe and not completedMandatorySpells[mandatoryRecipe[SPP.R.SPELL]] then
      local allowed, acquisitionItem, acquisitionCost, acquisitionKind, recipeItem = getRecipeAccess(
        mandatoryRecipe, options, acquiredRecipes
      )
      if not allowed then
        local missingRecipeItem = mandatoryRecipe[SPP.R.RECIPE_ITEM]
        local hint = acquisitionKind == "vendor-optional"
          and T(" (enable Vendor trips or Skip missing reqs)")
          or acquisitionKind == "vendor-unconfirmed"
          and T(" (verify vendor stock, scan AH, or enable Skip missing reqs)")
          or T(" (scan AH or enable Skip missing reqs)")
        return nil, T("Required progression recipe is unavailable: %s%s", SPP.Data:GetRecipeName(mandatoryRecipe), hint),
          missingRecipeItem and buildPriceScan(
            profession, startSkill, targetSkill, options, refreshShopping, { [missingRecipeItem] = true }
          ) or nil
      end
      local reagentCost, missingItem, nextCrafted, nextInventory, stepShopping, stepUsedInventory, vendorDelta, _, stepDirect, stepPrep =
        recipeCostWithStock(mandatoryRecipe, 1, craftedStock, inventoryStock, options)
      if not reagentCost then
        return nil, T("Missing price for required progression material: %s", SPP.Data:GetItemName(missingItem)),
          buildPriceScan(profession, startSkill, targetSkill, options, refreshShopping, { [missingItem] = true })
      end
      completedMandatorySpells[mandatoryRecipe[SPP.R.SPELL]] = true
      applyStockDelta(craftedStock, nextCrafted)
      applyStockDelta(inventoryStock, nextInventory)
      addRecipeOutput(mandatoryRecipe, 1, craftedStock)
      local stepMaterials = {}
      mergeShopping(stepMaterials, stepShopping)
      mergeShopping(shopping, stepShopping)
      if acquisitionItem then
        shopping[acquisitionItem] = (shopping[acquisitionItem] or 0) + 1
        stepMaterials[acquisitionItem] = (stepMaterials[acquisitionItem] or 0) + 1
        acquisitionByItem[acquisitionItem] = { kind = acquisitionKind, cost = acquisitionCost or 0 }
      end
      recordAcquisition(mandatoryRecipe, acquisitionKind, options)
      local craftSeconds, craftTimeEstimated = getRecipeCraftTime(mandatoryRecipe)
      local skillupChance = SPP.Data:GetSkillupChance(mandatoryRecipe, skill)
      local skillGain = skillupChance >= 0.999 and 1 or 0
      local stepEnd = math.min(targetSkill, skill + skillGain)
      local stepGross = reagentCost + (acquisitionCost or 0)
      local stepVendorDelta = subtractVendorSell and (vendorDelta or 0) or 0
      local stepDisplayCost = subtractVendorSell and math.max(0, stepGross - stepVendorDelta) or stepGross
      table.insert(steps, {
        recipe = mandatoryRecipe,
        fromSkill = skill,
        toSkill = stepEnd,
        expectedCrafts = 1,
        cost = stepDisplayCost,
        grossCost = stepGross,
        vendorRecovery = stepVendorDelta,
        materials = stepMaterials,
        _directMaterials = stepDirect,
        _prepOps = stepPrep,
        craftSeconds = craftSeconds,
        craftTimeEstimated = craftTimeEstimated,
        usedInventory = stepUsedInventory,
        acquisitionItem = acquisitionItem,
        acquisitionKind = acquisitionKind,
        acquisitionCost = acquisitionCost or 0,
        recipeItem = recipeItem,
        mandatory = true,
        skillGain = skillGain
      })
      grossTotal = grossTotal + stepGross
      vendorRecoveryTotal = vendorRecoveryTotal + stepVendorDelta
      inventoryApplied = inventoryApplied or stepUsedInventory
      previousRecipe = nil
      previousUsedInventory = false
      skill = stepEnd
    else
    local candidates, best, rareCandidates, missingItems = nil, nil, nil, {}
    local blockedVendorSample, blockedAuctionSample = nil, nil
    local blockTargetSkill = targetSkill
    if nextMandatorySkill then blockTargetSkill = math.min(blockTargetSkill, nextMandatorySkill) end
    if nextUnlockCap then blockTargetSkill = math.min(blockTargetSkill, nextUnlockCap) end
    if stepBlockLimit > 1 then
      local nextUnlockSkill = getNextRecipeUnlock(eligibleRecipes, skill, targetSkill, options, acquiredRecipes)
      if nextUnlockSkill then blockTargetSkill = math.min(blockTargetSkill, nextUnlockSkill) end
    end
    local skipOpps = options._skipCrossCheck == true
    local bannedSpells = options._bannedSpells
    local activeList = recipesAtSkill[skill]
    for _, recipe in ipairs(activeList or {}) do
      if not (bannedSpells and bannedSpells[recipe[SPP.R.SPELL]]) then
        local allowed, acquisitionItem, acquisitionCost, acquisitionKind, recipeItem = getRecipeAccess(
          recipe, options, acquiredRecipes
        )
        if allowed then
          local block, missingItem = evaluateRecipeBlock(
            recipe, skill, blockTargetSkill, craftedStock, inventoryStock, options, stepBlockLimit, intermediateOutputs, craftedProduced
          )
          if block then
            local totalGrossCost = block.reagentCost + (acquisitionCost or 0)
            local stepVendorDelta = subtractVendorSell and (block.vendorDelta or 0) or 0
            local stepDisplayCost = subtractVendorSell and math.max(0, totalGrossCost - stepVendorDelta) or totalGrossCost
            local amortizedAcq = amortizeAcquisitionCost(
              recipe, skill, targetSkill, acquisitionCost, block.covered, baseline, options
            )
            local rawScore = block.score + amortizedAcq
            -- Avoid noisy A->B->A oscillations for <2% differences without ever blocking a return after bag mats run out.
            local effectiveScore = rawScore
            if usedRecipes[recipe] and recipe ~= previousRecipe and not previousUsedInventory then
              effectiveScore = rawScore * RETURN_RECIPE_BIAS
            end
            local craftSecondsPerCast = block.craftSecondsPerCast or getRecipeCraftTime(recipe)
            local candidate = {
              recipe = recipe, expectedCost = stepDisplayCost, grossCost = totalGrossCost,
              vendorDelta = stepVendorDelta, reagentCost = block.reagentCost,
              expectedCrafts = block.expectedCrafts, covered = block.covered,
              craftedStock = block.craftedStock, inventoryStock = block.inventoryStock,
              shopping = block.shopping, directMaterials = block.directMaterials, prepOps = block.prepOps,
              usedInventory = block.usedInventory, fromTemplate = block.fromTemplate,
              acquisitionItem = acquisitionItem, acquisitionCost = acquisitionCost,
              acquisitionKind = acquisitionKind, recipeItem = recipeItem,
              score = rawScore, effectiveScore = effectiveScore,
              fastScore = (block.expectedCrafts * craftSecondsPerCast) / block.covered
            }
            candidates = candidates or {}
            table.insert(candidates, candidate)
            if isBetterCandidate(candidate, best, routeMode) then
              best = candidate
            end
          elseif missingItem then
            missingItems[missingItem] = true
            skippedMissingItems[missingItem] = true
          end
        elseif not skipOpps then
          if acquisitionKind == "seasonal" then
            seasonalMap[recipe[SPP.R.SPELL]] = recipe
          elseif acquisitionItem and (options.includeRareRecipes or acquisitionKind == "vendor-optional"
            or acquisitionKind == "vendor-unconfirmed") then
            local block, missingItem = evaluateRecipeBlock(
              recipe, skill, blockTargetSkill, craftedStock, inventoryStock, options, stepBlockLimit, intermediateOutputs, craftedProduced
            )
            if block then
              local amortizedRareAcq = amortizeAcquisitionCost(
                recipe, skill, targetSkill, acquisitionCost, block.covered, baseline, options
              )
              rareCandidates = rareCandidates or {}
              table.insert(rareCandidates, {
                recipe = recipe, itemId = acquisitionItem,
                expectedCost = block.reagentCost + (acquisitionCost or 0),
                score = block.score + amortizedRareAcq,
                covered = block.covered, acquisitionKind = acquisitionKind
              })
            elseif missingItem then
              skippedMissingItems[missingItem] = true
            end
          elseif acquisitionItem then
            if acquisitionKind == "vendor-optional" or acquisitionKind == "vendor-unconfirmed" then
              blockedVendorSample = blockedVendorSample or SPP.Data:GetRecipeName(recipe)
            else
              blockedAuctionSample = blockedAuctionSample or SPP.Data:GetRecipeName(recipe)
            end
          end
        end
      end
    end
    if not best then
      if profession == "mining" and not next(missingItems) then
        local nextSmeltSkill
        for _, recipe in ipairs(recipes) do
          if SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], options.maxExpansion or 2, options.maxPhase or 9)
            and not isProgressionRecipe(recipe)
            and recipe[SPP.R.LEARN] > skill
            and recipe[SPP.R.LEARN] < targetSkill
            and (recipe[SPP.R.GRAY] or 0) > recipe[SPP.R.LEARN] then
            local allowed = getRecipeAccess(recipe, options, acquiredRecipes)
            if allowed and (not nextSmeltSkill or recipe[SPP.R.LEARN] < nextSmeltSkill) then
              nextSmeltSkill = recipe[SPP.R.LEARN]
            end
          end
        end
        local gatherEnd = nextSmeltSkill and math.min(targetSkill, nextSmeltSkill) or targetSkill
        if nextUnlockCap then gatherEnd = math.min(gatherEnd, nextUnlockCap) end
        local previous = steps[#steps]
        if previous and previous.gathering then
          previous.toSkill = gatherEnd
          previous.recipe[SPP.R.YELLOW] = gatherEnd
          previous.recipe[SPP.R.GREEN] = gatherEnd
          previous.recipe[SPP.R.GRAY] = gatherEnd
        else
          table.insert(steps, createMiningGatherStep(skill, gatherEnd))
        end
        previousRecipe = nil
        previousUsedInventory = false
        skill = gatherEnd
      else
        local missing = {}
        for itemId in pairs(missingItems) do table.insert(missing, SPP.Data:GetItemName(itemId)) end
        table.sort(missing)
        local priceScan = buildPriceScan(
          profession, startSkill, targetSkill, options, refreshShopping, missingItems
        )
        local message
        if #missing > 0 then
          message = T("Missing prices at skill %d: %s", skill, table.concat(missing, ", "))
        elseif (rareCandidates and #rareCandidates > 0) or blockedVendorSample or blockedAuctionSample then
          local hasVendorOpt = blockedVendorSample ~= nil
          local hasAuctionOpt = blockedAuctionSample ~= nil
          local sampleName = blockedVendorSample or blockedAuctionSample
          for _, rc in ipairs(rareCandidates or {}) do
            if not sampleName and rc.recipe then sampleName = SPP.Data:GetRecipeName(rc.recipe) end
            if rc.acquisitionKind == "vendor-optional" or rc.acquisitionKind == "vendor-unconfirmed" then
              hasVendorOpt = true
            else
              hasAuctionOpt = true
            end
          end
          if hasVendorOpt and hasAuctionOpt then
            message = T("No trainer recipe at skill %d — enable Vendor trips or scan Auction recipes.", skill)
          elseif hasVendorOpt then
            message = sampleName
              and T("No trainer recipe at skill %d — enable Vendor trips (e.g. %s).", skill, sampleName)
              or T("No trainer recipe at skill %d — enable Vendor trips.", skill)
          else
            message = sampleName
              and T("No trainer recipe at skill %d — scan the Auction House for recipe scrolls (e.g. %s).", skill, sampleName)
              or T("No trainer recipe at skill %d — scan the Auction House for recipe scrolls.", skill)
          end
        else
          message = T("No usable recipe at skill %d", skill)
        end
        return nil, message, priceScan
      end
    else
    if previousRecipe and best.recipe ~= previousRecipe then
      for _, candidate in ipairs(candidates or {}) do
        if candidate.recipe == previousRecipe then
          -- Avoid 1-point ping-pong (craft 1 powder/bolt -> craft 1 consumer -> craft 1 powder/bolt):
          -- finish stacking the producer while it is orange, or if we already bounced back from this consumer at equal/better skill-up chance.
          local prevOutput = previousRecipe[SPP.R.OUTPUT]
          local isImmediateConsumer = false
          if prevOutput and (craftedStock[prevOutput] or 0) > 0 then
            local prevChance = SPP.Data:GetSkillupChance(previousRecipe, skill)
            local bestChance = SPP.Data:GetSkillupChance(best.recipe, skill)
            if prevChance >= 0.999 or (usedRecipes[best.recipe] and prevChance >= bestChance - 0.001) then
              local reagents = best.recipe[SPP.R.REAGENTS] or {}
              for idx = 1, #reagents, 2 do
                if reagents[idx] == prevOutput then
                  isImmediateConsumer = true
                  break
                end
              end
            end
          end
          if isImmediateConsumer or not shouldSwitchRecipe(candidate, best, routeMode) then
            best = candidate
          end
          break
        end
      end
    end

    for _, opportunity in ipairs(rareCandidates or {}) do
      local comparablePoints = math.min(best.covered, opportunity.covered)
      local savings = (best.score - opportunity.score) * comparablePoints
      if savings > 0 then
        local entry = opportunityMap[opportunity.itemId]
        if not entry then
          entry = {
            itemId = opportunity.itemId, recipe = opportunity.recipe,
            fromSkill = skill, toSkill = skill + comparablePoints, estimatedSavings = 0,
            acquisitionKind = opportunity.acquisitionKind
          }
          opportunityMap[opportunity.itemId] = entry
        end
        entry.fromSkill = math.min(entry.fromSkill, skill)
        entry.toSkill = math.max(entry.toSkill, skill + comparablePoints)
        entry.estimatedSavings = entry.estimatedSavings + savings
      end
    end

    if best.fromTemplate then
      local matBlock = evaluateRecipeBlock(
        best.recipe, skill, blockTargetSkill, craftedStock, inventoryStock, options, stepBlockLimit, intermediateOutputs, craftedProduced, true
      )
      if matBlock then
        best.craftedStock = matBlock.craftedStock
        best.inventoryStock = matBlock.inventoryStock
        best.shopping = matBlock.shopping
        best.directMaterials = matBlock.directMaterials
        best.prepOps = matBlock.prepOps
        best.usedInventory = matBlock.usedInventory
        best.reagentCost = matBlock.reagentCost
        best.grossCost = matBlock.reagentCost + (best.acquisitionCost or 0)
        best.vendorDelta = subtractVendorSell and (matBlock.vendorDelta or 0) or 0
        best.expectedCost = subtractVendorSell and math.max(0, best.grossCost - best.vendorDelta) or best.grossCost
        best.expectedCrafts = matBlock.expectedCrafts
        best.covered = matBlock.covered
      end
    end

    if previousRecipe and best.recipe ~= previousRecipe then
      usedRecipes[previousRecipe] = true
    end
    applyStockDelta(craftedStock, best.craftedStock)
    addRecipeOutput(best.recipe, best.expectedCrafts, craftedProduced)
    applyStockDelta(inventoryStock, best.inventoryStock)
    local stepMaterials = {}
    mergeShopping(stepMaterials, best.shopping)
    for itemId, quantity in pairs(best.shopping or {}) do shopping[itemId] = (shopping[itemId] or 0) + quantity end
    if best.acquisitionItem then
      shopping[best.acquisitionItem] = (shopping[best.acquisitionItem] or 0) + 1
      stepMaterials[best.acquisitionItem] = (stepMaterials[best.acquisitionItem] or 0) + 1
      acquisitionByItem[best.acquisitionItem] = { kind = best.acquisitionKind, cost = best.acquisitionCost or 0 }
    end
    if best.acquisitionKind then
      recordAcquisition(best.recipe, best.acquisitionKind, options)
      if (best.acquisitionCost or 0) > 0 then
        updateBaselineWithRecipe(baseline, best.recipe, skill, targetSkill, options)
      end
    end
    inventoryApplied = inventoryApplied or best.usedInventory
    local blockEnd = skill + best.covered
    local craftSecondsPerCast, craftTimeEstimated = getRecipeCraftTime(best.recipe)
    local blockCraftSeconds = craftSecondsPerCast * best.expectedCrafts
    local previous = steps[#steps]
    if previous and previous.recipe == best.recipe then
      previous.toSkill = blockEnd
      previous.expectedCrafts = previous.expectedCrafts + best.expectedCrafts
      previous.grossCost = (previous.grossCost or previous.cost or 0) + best.grossCost
      previous.vendorRecovery = (previous.vendorRecovery or 0) + best.vendorDelta
      previous.cost = subtractVendorSell
        and math.max(0, previous.grossCost - previous.vendorRecovery)
        or previous.grossCost
      previous.craftSeconds = previous.craftSeconds + blockCraftSeconds
      previous.craftTimeEstimated = previous.craftTimeEstimated or craftTimeEstimated
      mergeShopping(previous.materials, stepMaterials)
      previous._directMaterials = previous._directMaterials or {}
      mergeShopping(previous._directMaterials, best.directMaterials)
      previous._prepOps = appendPrepOps(previous._prepOps, best.prepOps)
      previous.usedInventory = previous.usedInventory or best.usedInventory
      previous.acquisitionItem = previous.acquisitionItem or best.acquisitionItem
      previous.acquisitionKind = previous.acquisitionKind or best.acquisitionKind
      previous.acquisitionCost = (previous.acquisitionCost or 0) + (best.acquisitionCost or 0)
      previous.recipeItem = previous.recipeItem or best.recipeItem
    else
      local stepDirect = {}
      mergeShopping(stepDirect, best.directMaterials)
      table.insert(steps, {
        recipe = best.recipe,
        fromSkill = skill,
        toSkill = blockEnd,
        expectedCrafts = best.expectedCrafts,
        cost = best.expectedCost,
        grossCost = best.grossCost,
        vendorRecovery = best.vendorDelta,
        materials = stepMaterials,
        _directMaterials = stepDirect,
        _prepOps = appendPrepOps({}, best.prepOps),
        craftSeconds = blockCraftSeconds,
        craftTimeEstimated = craftTimeEstimated,
        usedInventory = best.usedInventory,
        acquisitionItem = best.acquisitionItem,
        acquisitionKind = best.acquisitionKind,
        acquisitionCost = best.acquisitionCost or 0,
        recipeItem = best.recipeItem
      })
    end
    grossTotal = grossTotal + best.grossCost
    vendorRecoveryTotal = vendorRecoveryTotal + best.vendorDelta
    previousRecipe = best.recipe
    previousUsedInventory = best.usedInventory == true
    skill = blockEnd
    end
    end
    end
  end
  local netRecovery = math.max(0, vendorRecoveryTotal)
  local total = subtractVendorSell and math.max(0, grossTotal - netRecovery) or grossTotal
  local recipeOpportunities = {}
  for _, opportunity in pairs(opportunityMap) do table.insert(recipeOpportunities, opportunity) end
  table.sort(recipeOpportunities, function(a, b) return a.estimatedSavings > b.estimatedSavings end)
  local seasonalExclusions = {}
  for _, recipe in pairs(seasonalMap) do table.insert(seasonalExclusions, recipe) end
  table.sort(seasonalExclusions, function(a, b) return a[SPP.R.LEARN] < b[SPP.R.LEARN] end)
  local skippedMissingPriceCount = 0
  for _ in pairs(skippedMissingItems) do skippedMissingPriceCount = skippedMissingPriceCount + 1 end
  local overtimePct = SPP.Data and SPP.Data.GetWorkingOvertimeInfo and SPP.Data:GetWorkingOvertimeInfo() or 0
  local selectionText = (routeMode == "fast"
    and T("Fast: up to %d-point blocks, %d%% faster to switch", BLOCK_SKILL_POINTS, math.floor(FAST_SWITCH_THRESHOLD * 100 + 0.5))
    or T("Economy: optimal cost (%.1f%% switch threshold)", ECONOMY_SWITCH_THRESHOLD * 100))
    .. (options.includeVendorRecipes and T(" | vendor trips allowed") or T(" | no vendor travel"))
    .. (subtractVendorSell and T(" | vendor sellback") or "")
    .. (overtimePct > 0 and T(" | Working Overtime +%d%%", overtimePct) or "")
    .. (#skippedProgressionRecipes > 0 and T(" | missing requirements skipped") or "")
  local plan = {
    profession = profession, fromSkill = startSkill, toSkill = targetSkill,
    maxExpansion = options.maxExpansion or 2, maxPhase = options.maxPhase or 9,
    routeMode = routeMode,
    includeVendorRecipes = options.includeVendorRecipes == true,
    skipUnavailableProgression = options.skipUnavailableProgression == true,
    subtractVendorSell = subtractVendorSell,
    totalCost = total, grossCost = grossTotal, vendorRecovery = netRecovery,
    steps = steps, shopping = shopping, acquisitionByItem = acquisitionByItem, usedInventory = inventoryApplied,
    refreshShopping = refreshShopping,
    recipeOpportunities = recipeOpportunities,
    seasonalExclusions = seasonalExclusions,
    skippedProgressionRecipes = skippedProgressionRecipes,
    skippedMissingPriceCount = skippedMissingPriceCount,
    calculatedAt = currentTime(),
    selection = selectionText,
    _remainingInventory = inventoryStock
  }
  -- Compare complete shopping lists. Fractional prep batches can make a
  -- candidate look cheaper until the last batch is rounded up. Finalize
  -- each candidate once, using its own acquired recipes and remaining stock.
  plan = expandPrepSteps(plan, options)
  if routeMode == "economy" and not options._skipCrossCheck then
    local function cloneOpts(extra)
      local copy = {}
      for k, v in pairs(options) do copy[k] = v end
      copy._skipCrossCheck = true
      copy._refreshShopping = refreshShopping
      copy._baseEligibleRecipes = eligibleRecipes
      copy._recipesAtSkill = recipesAtSkill
      copy._ctxKey = nil
      if extra then for k, v in pairs(extra) do copy[k] = v end end
      return copy
    end

    local bestPlan = plan
    local lookaheadPlan = self:Build(profession, startSkill, targetSkill, cloneOpts({ _useIntermediateLookahead = true }))
    if lookaheadPlan and lookaheadPlan.totalCost and lookaheadPlan.totalCost + 0.01 < bestPlan.totalCost then
      bestPlan = lookaheadPlan
    end

    local fastPlan = self:Build(profession, startSkill, targetSkill, cloneOpts({ routeMode = "fast" }))
    if fastPlan and fastPlan.totalCost and fastPlan.totalCost + 0.01 < bestPlan.totalCost then
      fastPlan.routeMode = "economy"
      fastPlan.selection = selectionText
      bestPlan = fastPlan
    end

    -- Verify highest-cost paid recipe scrolls actually lower total route cost (bounded to stay instant on large professions)
    local banned = {}
    for k, v in pairs(options._bannedSpells or {}) do banned[k] = v end
    local usedLookahead = (bestPlan == lookaheadPlan)
    local pruneBudget = 4
    for _ = 1, 2 do
      if pruneBudget <= 0 then break end
      local paidList, paidSeen = {}, {}
      for _, st in ipairs(bestPlan.steps or {}) do
        if st.acquisitionItem and st.recipe and not st.mandatory then
          local spellId = st.recipe[SPP.R.SPELL]
          if spellId and not banned[spellId] and not paidSeen[spellId] then
            paidSeen[spellId] = true
            table.insert(paidList, { spellId = spellId, cost = st.acquisitionCost or 0 })
          end
        end
      end
      table.sort(paidList, function(a, b) return a.cost > b.cost end)
      local improved = false
      for idx = 1, math.min(#paidList, 4) do
        if pruneBudget <= 0 then break end
        pruneBudget = pruneBudget - 1
        local spellId = paidList[idx].spellId
        local trialBanned = {}
        for k, v in pairs(banned) do trialBanned[k] = v end
        trialBanned[spellId] = true
        local trial = self:Build(profession, startSkill, targetSkill, cloneOpts({
          _bannedSpells = trialBanned,
          _useIntermediateLookahead = usedLookahead
        }))
        if trial and trial.totalCost and trial.totalCost + 0.01 < bestPlan.totalCost then
          bestPlan = trial
          banned = trialBanned
          improved = true
          break
        end
      end
      if not improved then break end
    end

    bestPlan.routeMode = "economy"
    bestPlan.selection = selectionText
    return bestPlan
  end
  return plan
end

expandPrepSteps = function(plan, options)
  if not plan or not plan.steps or #plan.steps == 0 then
    if plan then plan._remainingInventory = nil end
    return plan
  end
  local remInv = plan._remainingInventory
  plan._remainingInventory = nil
  local priceOpts = options or {}

  -- Pass 1: aggregate all intermediate prep recipes across the ENTIRE route so each prep recipe
  -- appears ONCE with its total craft count (instead of repeating before every consumer step).
  local globalOrdered = {}
  local globalBySpell = {}

  for stepIdx, step in ipairs(plan.steps) do
    local rawOps = step._prepOps
    local directMats = step._directMaterials
    step._prepOps = nil
    step._directMaterials = nil

    if not step.rankUnlock and not step.gathering and rawOps and #rawOps > 0 then
      local consumerName = step.recipe and SPP.Data:GetRecipeName(step.recipe) or ""
      local remainingGross = math.max(0, (step.grossCost or step.cost or 0) - (step.acquisitionCost or 0))
      local stepPrepTotalCost = 0
      local producedInStep = {}

      for _, op in ipairs(rawOps) do
        local spellId = op.recipe and op.recipe[SPP.R.SPELL]
        if spellId and (op.crafts or 0) > 0.001 then
          local opCost
          if op.boughtCost ~= nil then
            opCost = op.boughtCost
          else
            opCost = 0
            for itemId, qty in pairs(op.inputs or {}) do
              if not producedInStep[itemId] then
                local unit = SPP.Price:GetEffectivePrice(itemId, priceOpts, {})
                if unit and unit > 0 then opCost = opCost + unit * qty end
              end
            end
          end
          if opCost > remainingGross then opCost = remainingGross end
          remainingGross = math.max(0, remainingGross - opCost)
          stepPrepTotalCost = stepPrepTotalCost + opCost

          local agg = globalBySpell[spellId]
          if agg then
            agg.crafts = agg.crafts + op.crafts
            agg.outputQty = agg.outputQty + (op.outputQty or 0)
            agg.allocatedCost = agg.allocatedCost + opCost
            agg.usedInventory = agg.usedInventory or (op.usedInventory == true)
            if consumerName ~= "" and not agg.consumerSeen[consumerName] then
              agg.consumerSeen[consumerName] = true
              table.insert(agg.consumerNames, consumerName)
            end
          else
            agg = {
              spellId = spellId,
              recipe = op.recipe,
              outputItem = op.outputItem,
              outputQty = op.outputQty or 0,
              crafts = op.crafts,
              allocatedCost = opCost,
              usedInventory = op.usedInventory == true,
              firstStepIdx = stepIdx,
              firstSkill = step.fromSkill,
              consumerSeen = consumerName ~= "" and { [consumerName] = true } or {},
              consumerNames = consumerName ~= "" and { consumerName } or {}
            }
            globalBySpell[spellId] = agg
            table.insert(globalOrdered, agg)
          end
          if op.outputItem then producedInStep[op.outputItem] = true end
        end
      end

      if directMats then
        local newMaterials = {}
        mergeShopping(newMaterials, directMats)
        if step.acquisitionItem then
          newMaterials[step.acquisitionItem] = (newMaterials[step.acquisitionItem] or 0) + 1
        end
        step.materials = newMaterials
        step.grossCost = math.max(0, (step.grossCost or step.cost or 0) - stepPrepTotalCost)
        step.cost = plan.subtractVendorSell
          and math.max(0, step.grossCost - (step.vendorRecovery or 0))
          or step.grossCost
      end
    end
    -- A merged step may mix free inventory and paid crafts. Prep and
    -- one-time scroll costs are separate from its per-craft reagent cost.
    if (step.expectedCrafts or 0) > 0 and not step.rankUnlock and not step.gathering then
      step.unitCost = math.max(0, step.grossCost - (step.acquisitionCost or 0)) / step.expectedCrafts
    end
  end

  if #globalOrdered == 0 then return plan end

  -- Ensure true topological dependency order: if Prep A produces an input reagent of Prep B,
  -- Prep A must appear strictly before Prep B (both in firstStepIdx and within the same anchor bucket).
  local prepByOutput = {}
  for _, agg in ipairs(globalOrdered) do
    if agg.outputItem and not prepByOutput[agg.outputItem] then
      prepByOutput[agg.outputItem] = agg
    end
  end
  local topoOrdered, topoVisited, topoActive = {}, {}, {}
  local function visitTopo(agg)
    if topoVisited[agg] or topoActive[agg] then return end
    topoActive[agg] = true
    local reagents = agg.recipe and agg.recipe[SPP.R.REAGENTS] or {}
    for rIdx = 1, #reagents, 2 do
      local dep = prepByOutput[reagents[rIdx]]
      if dep and dep ~= agg then
        if dep.firstStepIdx > agg.firstStepIdx then
          dep.firstStepIdx = agg.firstStepIdx
          dep.firstSkill = agg.firstSkill
        end
        visitTopo(dep)
      end
    end
    topoActive[agg] = nil
    topoVisited[agg] = true
    table.insert(topoOrdered, agg)
  end
  for _, agg in ipairs(globalOrdered) do
    visitTopo(agg)
  end
  -- Propagate earliest anchor step across transitive dependency chains
  for _ = 1, #topoOrdered do
    local changed = false
    for _, agg in ipairs(topoOrdered) do
      local reagents = agg.recipe and agg.recipe[SPP.R.REAGENTS] or {}
      for rIdx = 1, #reagents, 2 do
        local dep = prepByOutput[reagents[rIdx]]
        if dep and dep ~= agg and dep.firstStepIdx > agg.firstStepIdx then
          dep.firstStepIdx = agg.firstStepIdx
          dep.firstSkill = agg.firstSkill
          changed = true
        end
      end
    end
    if not changed then break end
  end

  -- Round each prep step up to whole crafts in reverse topological order (consumers before dependencies)
  -- so parent preps and plan.shopping NEVER under-buy by 1+ materials compared to the displayed whole Prep crafts.
  for _, agg in ipairs(topoOrdered) do
    agg.origCrafts = agg.crafts or 0
  end
  for i = #topoOrdered, 1, -1 do
    local agg = topoOrdered[i]
    local wholeCrafts = math.max(1, math.ceil((agg.crafts or 0) - 0.001))
    agg.wholeCrafts = wholeCrafts
    local extraCrafts = math.max(0, wholeCrafts - (agg.origCrafts or agg.crafts or 0))
    if extraCrafts > 0.0001 then
      local prepReagents = agg.recipe and agg.recipe[SPP.R.REAGENTS] or {}
      for rIdx = 1, #prepReagents, 2 do
        local rItem, rQty = prepReagents[rIdx], prepReagents[rIdx + 1] or 1
        local extraQty = extraCrafts * rQty
        if remInv and extraQty > 0.0001 then
          local afterRem = SPP.Inventory:Consume(rItem, extraQty, remInv)
          if afterRem < extraQty then
            agg.usedInventory = true
            plan.usedInventory = true
          end
          extraQty = afterRem
        end
        if extraQty > 0.0001 then
          local dep = prepByOutput[rItem]
          if dep and dep ~= agg then
            local depOutQty = (dep.recipe and dep.recipe[SPP.R.OUTPUT_QTY]) or 1
            dep.outputQty = (dep.outputQty or 0) + extraQty
            dep.crafts = (dep.crafts or 0) + (extraQty / depOutQty)
          else
            plan.shopping = plan.shopping or {}
            plan.shopping[rItem] = (plan.shopping[rItem] or 0) + extraQty
            local unitPrice = SPP.Price:GetUnitPrice(rItem) or SPP.Price:GetEffectivePrice(rItem, priceOpts, {}) or 0
            if unitPrice > 0 then
              local extraCost = unitPrice * extraQty
              agg.allocatedCost = (agg.allocatedCost or 0) + extraCost
              plan.grossCost = (plan.grossCost or plan.totalCost or 0) + extraCost
              plan.totalCost = plan.subtractVendorSell
                and math.max(0, plan.grossCost - (plan.vendorRecovery or 0))
                or plan.grossCost
            end
          end
        end
      end
    end
  end

  -- Group consolidated prep steps by their anchor stepIdx, preserving topological dependency order
  local prepsBeforeStep = {}
  for _, agg in ipairs(topoOrdered) do
    prepsBeforeStep[agg.firstStepIdx] = prepsBeforeStep[agg.firstStepIdx] or {}
    table.insert(prepsBeforeStep[agg.firstStepIdx], agg)
  end

  local expanded = {}
  for stepIdx, step in ipairs(plan.steps) do
    local bucket = prepsBeforeStep[stepIdx]
    if bucket then
      for _, prep in ipairs(bucket) do
        local wholeCrafts = prep.wholeCrafts or math.max(1, math.ceil((prep.crafts or 0) - 0.001))
        local wholeInputs = {}
        local prepReagents = prep.recipe and prep.recipe[SPP.R.REAGENTS] or {}
        for rIdx = 1, #prepReagents, 2 do
          local rItem, rQty = prepReagents[rIdx], prepReagents[rIdx + 1] or 1
          wholeInputs[rItem] = (wholeInputs[rItem] or 0) + rQty * wholeCrafts
        end
        local wholeOutQty = wholeCrafts * ((prep.recipe and prep.recipe[SPP.R.OUTPUT_QTY]) or 1)
        local craftSecondsPerCast, craftTimeEstimated = getRecipeCraftTime(prep.recipe)
        local prepForLabel = table.concat(prep.consumerNames or {}, ", ")
        table.insert(expanded, {
          recipe = prep.recipe,
          prep = true,
          prepForName = prepForLabel,
          prepOutputItem = prep.outputItem,
          prepOutputQty = wholeOutQty,
          fromSkill = prep.firstSkill or step.fromSkill,
          toSkill = prep.firstSkill or step.fromSkill,
          expectedCrafts = wholeCrafts,
          unitCost = wholeCrafts > 0 and (prep.allocatedCost / wholeCrafts) or 0,
          cost = prep.allocatedCost,
          grossCost = prep.allocatedCost,
          vendorRecovery = 0,
          materials = wholeInputs,
          craftSeconds = craftSecondsPerCast * wholeCrafts,
          craftTimeEstimated = craftTimeEstimated,
          usedInventory = prep.usedInventory == true,
          acquisitionCost = 0
        })
      end
    end
    table.insert(expanded, step)
  end

  plan.steps = expanded
  return plan
end

local function copyNumberMap(source)
  local result = {}
  for key, value in pairs(source or {}) do
    if type(key) == "number" and type(value) == "number" then result[key] = value end
  end
  return result
end

function SPP.Planner:SerializePlan(plan)
  if not plan or plan.priceDiscovery or not plan.profession then return nil end
  local saved = {
    schema = 1,
    profession = plan.profession,
    fromSkill = plan.fromSkill,
    toSkill = plan.toSkill,
    maxExpansion = plan.maxExpansion,
    maxPhase = plan.maxPhase,
    routeMode = plan.routeMode,
    includeVendorRecipes = plan.includeVendorRecipes == true,
    skipUnavailableProgression = plan.skipUnavailableProgression == true,
    subtractVendorSell = plan.subtractVendorSell == true,
    totalCost = plan.totalCost,
    grossCost = plan.grossCost,
    vendorRecovery = plan.vendorRecovery,
    usedInventory = plan.usedInventory,
    skippedMissingPriceCount = plan.skippedMissingPriceCount,
    calculatedAt = plan.calculatedAt,
    selection = plan.selection,
    shopping = copyNumberMap(plan.shopping),
    steps = {},
    recipeOpportunities = {},
    seasonalExclusions = {},
    skippedProgressionRecipes = {}
  }
  for _, recipe in ipairs(plan.skippedProgressionRecipes or {}) do
    table.insert(saved.skippedProgressionRecipes, recipe[SPP.R.SPELL])
  end
  for _, step in ipairs(plan.steps or {}) do
    table.insert(saved.steps, {
      spellId = step.recipe and step.recipe[SPP.R.SPELL],
      fromSkill = step.fromSkill,
      toSkill = step.toSkill,
      expectedCrafts = step.expectedCrafts,
      unitCost = step.unitCost,
      cost = step.cost,
      grossCost = step.grossCost,
      vendorRecovery = step.vendorRecovery,
      materials = copyNumberMap(step.materials),
      craftSeconds = step.craftSeconds,
      craftTimeEstimated = step.craftTimeEstimated,
      usedInventory = step.usedInventory,
      acquisitionItem = step.acquisitionItem,
      acquisitionKind = step.acquisitionKind,
      acquisitionCost = step.acquisitionCost,
      recipeItem = step.recipeItem,
      mandatory = step.mandatory,
      gathering = step.gathering == true or nil,
      rankUnlock = step.rankUnlock == true or nil,
      unlockCap = step.unlockCap,
      prep = step.prep == true or nil,
      prepForName = step.prepForName,
      prepOutputItem = step.prepOutputItem,
      prepOutputQty = step.prepOutputQty,
      skillGain = step.skillGain
    })
  end
  for _, opportunity in ipairs(plan.recipeOpportunities or {}) do
    table.insert(saved.recipeOpportunities, {
      spellId = opportunity.recipe and opportunity.recipe[SPP.R.SPELL],
      itemId = opportunity.itemId,
      fromSkill = opportunity.fromSkill,
      toSkill = opportunity.toSkill,
      estimatedSavings = opportunity.estimatedSavings,
      acquisitionKind = opportunity.acquisitionKind
    })
  end
  for _, recipe in ipairs(plan.seasonalExclusions or {}) do
    table.insert(saved.seasonalExclusions, recipe[SPP.R.SPELL])
  end
  return saved
end

function SPP.Planner:RestorePlan(saved)
  if type(saved) ~= "table" or saved.schema ~= 1 or not SPP.Data.professions[saved.profession] then return nil end
  local recipesBySpell = {}
  for _, recipe in ipairs(SPP.Data.professions[saved.profession]) do
    recipesBySpell[recipe[SPP.R.SPELL]] = recipe
  end
  local includeVendorRecipes = saved.includeVendorRecipes == true
  if saved.includeVendorRecipes == nil then
    for _, savedStep in ipairs(saved.steps or {}) do
      if savedStep.acquisitionKind == "vendor" then
        includeVendorRecipes = true
        break
      end
    end
  end
  local plan = {
    profession = saved.profession,
    fromSkill = saved.fromSkill,
    toSkill = saved.toSkill,
    maxExpansion = saved.maxExpansion,
    maxPhase = saved.maxPhase,
    routeMode = saved.routeMode == "fast" and "fast" or "economy",
    includeVendorRecipes = includeVendorRecipes,
    skipUnavailableProgression = saved.skipUnavailableProgression == true,
    subtractVendorSell = saved.subtractVendorSell == true,
    totalCost = saved.totalCost,
    grossCost = saved.grossCost,
    vendorRecovery = saved.vendorRecovery or 0,
    usedInventory = saved.usedInventory,
    skippedMissingPriceCount = saved.skippedMissingPriceCount or 0,
    calculatedAt = saved.calculatedAt,
    selection = saved.selection,
    shopping = copyNumberMap(saved.shopping),
    acquisitionByItem = {},
    steps = {},
    recipeOpportunities = {},
    seasonalExclusions = {},
    skippedProgressionRecipes = {},
    restored = true
  }
  for _, savedStep in ipairs(saved.steps or {}) do
    if savedStep.rankUnlock and savedStep.unlockCap then
      local restoredUnlock = createRankUnlockStep(saved.profession, savedStep.unlockCap, saved.maxExpansion or 2)
      if restoredUnlock then table.insert(plan.steps, restoredUnlock) end
    elseif savedStep.gathering then
      table.insert(plan.steps, createMiningGatherStep(savedStep.fromSkill, savedStep.toSkill))
    else
    local recipe = recipesBySpell[savedStep.spellId]
      or (SPP.Data and SPP.Data.GetRecipeBySpellId and SPP.Data:GetRecipeBySpellId(savedStep.spellId))
    if not recipe then return nil end
    table.insert(plan.steps, {
      recipe = recipe,
      fromSkill = savedStep.fromSkill,
      toSkill = savedStep.toSkill,
      expectedCrafts = savedStep.expectedCrafts,
      unitCost = savedStep.unitCost,
      cost = savedStep.cost,
      grossCost = savedStep.grossCost,
      vendorRecovery = savedStep.vendorRecovery,
      materials = copyNumberMap(savedStep.materials),
      craftSeconds = savedStep.craftSeconds,
      craftTimeEstimated = savedStep.craftTimeEstimated,
      usedInventory = savedStep.usedInventory,
      acquisitionItem = savedStep.acquisitionItem,
      acquisitionKind = savedStep.acquisitionKind,
      acquisitionCost = savedStep.acquisitionCost or 0,
      recipeItem = savedStep.recipeItem,
      mandatory = savedStep.mandatory,
      prep = savedStep.prep == true or nil,
      prepForName = savedStep.prepForName,
      prepOutputItem = savedStep.prepOutputItem,
      prepOutputQty = savedStep.prepOutputQty,
      skillGain = savedStep.skillGain ~= nil and savedStep.skillGain
        or math.max(0, (savedStep.toSkill or savedStep.fromSkill or 0) - (savedStep.fromSkill or 0))
    })
    if savedStep.acquisitionItem then
      plan.acquisitionByItem[savedStep.acquisitionItem] = {
        kind = savedStep.acquisitionKind,
        cost = savedStep.acquisitionCost or 0
      }
    end
    end
  end
  for _, savedOpportunity in ipairs(saved.recipeOpportunities or {}) do
    local recipe = recipesBySpell[savedOpportunity.spellId]
    if recipe then
      table.insert(plan.recipeOpportunities, {
        recipe = recipe,
        itemId = savedOpportunity.itemId,
        fromSkill = savedOpportunity.fromSkill,
        toSkill = savedOpportunity.toSkill,
        estimatedSavings = savedOpportunity.estimatedSavings,
        acquisitionKind = savedOpportunity.acquisitionKind
      })
    end
  end
  for _, spellId in ipairs(saved.seasonalExclusions or {}) do
    if recipesBySpell[spellId] then table.insert(plan.seasonalExclusions, recipesBySpell[spellId]) end
  end
  for _, spellId in ipairs(saved.skippedProgressionRecipes or {}) do
    if recipesBySpell[spellId] then table.insert(plan.skippedProgressionRecipes, recipesBySpell[spellId]) end
  end
  return plan
end

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"

local function formatGroupedNumber(value)
  if BreakUpLargeNumbers then
    local ok, formatted = pcall(BreakUpLargeNumbers, value)
    if ok and formatted then return formatted end
  end
  local text = tostring(math.floor(value or 0))
  while true do
    local updated, count = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    text = updated
    if count == 0 then break end
  end
  return text
end

function SPP:FormatMoney(copper)
  if not copper then return "?" end
  local rounded = math.floor(copper + 0.5)
  local gold = math.floor(rounded / 10000)
  local silver = math.floor((rounded % 10000) / 100)
  local bronze = rounded % 100
  if gold > 0 then return string.format("%dg %02ds %02dc", gold, silver, bronze) end
  if silver > 0 then return string.format("%ds %02dc", silver, bronze) end
  return bronze .. "c"
end

function SPP:FormatCoinText(copper)
  if not copper then return "?" end
  local neg = copper < 0
  local rounded = math.floor(math.abs(copper) + 0.5)
  local gold = math.floor(rounded / 10000)
  local silver = math.floor((rounded % 10000) / 100)
  local bronze = rounded % 100
  local parts = {}
  if gold > 0 then
    table.insert(parts, formatGroupedNumber(gold) .. GOLD_ICON)
  end
  if silver > 0 or gold > 0 then
    table.insert(parts, (gold > 0 and string.format("%02d", silver) or tostring(silver)) .. SILVER_ICON)
  end
  table.insert(parts, ((gold > 0 or silver > 0) and string.format("%02d", bronze) or tostring(bronze)) .. COPPER_ICON)
  return (neg and "-" or "") .. table.concat(parts, " ")
end
