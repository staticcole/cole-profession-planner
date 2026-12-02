SPP = SPP or {}
SPP.Disenchant = SPP.Disenchant or {}

local AH_CUT = 0.05

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local EXCLUDED_EQUIP_LOCS = {
  INVTYPE_TABARD = true,
  INVTYPE_BODY = true,
  INVTYPE_BAG = true,
  INVTYPE_QUIVER = true,
  INVTYPE_AMMO = true,
  INVTYPE_NON_EQUIP = true,
  INVTYPE_NON_EQUIP_IGNORE = true,
  [""] = true
}

-- Enchanting reagent quality colors for MasterCraft-style tooltip & table display
local REAGENT_COLOR = {
  -- Dusts (Common / White)
  [10940] = "|cffffffff", [11083] = "|cffffffff", [11137] = "|cffffffff",
  [11176] = "|cffffffff", [16204] = "|cffffffff", [22445] = "|cffffffff",
  -- Essences (Uncommon / Green)
  [10938] = "|cff1eff00", [10939] = "|cff1eff00", [10998] = "|cff1eff00",
  [11082] = "|cff1eff00", [11134] = "|cff1eff00", [11135] = "|cff1eff00",
  [11174] = "|cff1eff00", [11175] = "|cff1eff00", [16202] = "|cff1eff00",
  [16203] = "|cff1eff00", [22447] = "|cff1eff00", [22446] = "|cff1eff00",
  -- Shards (Rare / Blue)
  [10978] = "|cff0070dd", [11084] = "|cff0070dd", [11138] = "|cff0070dd",
  [11139] = "|cff0070dd", [11177] = "|cff0070dd", [11178] = "|cff0070dd",
  [14343] = "|cff0070dd", [14344] = "|cff0070dd", [22448] = "|cff0070dd",
  [22449] = "|cff0070dd",
  -- Crystals (Epic / Purple)
  [20725] = "|cffa335ee", [22450] = "|cffa335ee"
}

-- Uncommon (Green, quality=2) brackets by itemLevel:
-- { minIlvl, maxIlvl, dustId, dustMin, dustMax, essId, essMin, essMax, shardId }
-- Armor: 75% dust / 20% essence / 5% shard (80/20 when shardId == nil)
-- Weapon: 20% dust / 75% essence / 5% shard (20/80 when shardId == nil)
local UNCOMMON_VANILLA = {
  { 5,  15, 10940, 1, 2, 10938, 1, 2, nil },
  { 16, 20, 10940, 2, 3, 10939, 1, 2, 10978 },
  { 21, 25, 10940, 4, 6, 10998, 1, 2, 10978 },
  { 26, 30, 11083, 1, 2, 11082, 1, 2, 11084 },
  { 31, 35, 11083, 2, 5, 11134, 1, 2, 11138 },
  { 36, 40, 11137, 1, 2, 11135, 1, 2, 11139 },
  { 41, 45, 11137, 2, 5, 11174, 1, 2, 11177 },
  { 46, 50, 11176, 1, 2, 11175, 1, 2, 11178 },
  { 51, 55, 11176, 2, 5, 16202, 1, 2, 14343 },
  { 56, 60, 16204, 1, 2, 16203, 1, 2, 14344 },
  { 61, 65, 16204, 2, 5, 16203, 2, 3, 14344 }
}

local UNCOMMON_TBC = {
  { 66, 99,  22445, 1, 3, 22447, 1, 3, 22448 },
  { 100, 120, 22445, 2, 5, 22446, 1, 2, 22449 }
}

-- Rare (Blue, quality=3) brackets: { minIlvl, maxIlvl, drops = { { itemId, chance, minQty, maxQty }, ... } }
local RARE_VANILLA = {
  { 11, 25, { { 10978, 1.00, 1, 1 } } },
  { 26, 30, { { 11084, 1.00, 1, 1 } } },
  { 31, 35, { { 11138, 1.00, 1, 1 } } },
  { 36, 40, { { 11139, 1.00, 1, 1 } } },
  { 41, 45, { { 11177, 1.00, 1, 1 } } },
  { 46, 50, { { 11178, 1.00, 1, 1 } } },
  { 51, 55, { { 14343, 1.00, 1, 1 } } },
  { 56, 65, { { 14344, 0.995, 1, 1 }, { 20725, 0.005, 1, 1 } } }
}

local RARE_TBC = {
  { 66, 99,  { { 22448, 0.995, 1, 1 }, { 22450, 0.005, 1, 1 } } },
  { 100, 120, { { 22449, 0.995, 1, 1 }, { 22450, 0.005, 1, 1 } } }
}

-- Epic (Purple, quality=4) brackets
local EPIC_VANILLA = {
  { 40, 45, { { 11177, 1.00, 2, 4 } } },
  { 46, 50, { { 11178, 1.00, 2, 4 } } },
  { 51, 55, { { 14343, 1.00, 2, 4 } } },
  { 56, 60, { { 20725, 0.67, 1, 1 }, { 14344, 0.33, 1, 2 } } },
  { 61, 94, { { 20725, 1.00, 1, 1 } } }
}

local EPIC_TBC = {
  { 95, 164, { { 22450, 1.00, 1, 1 } } }
}

local function isForeverClient()
  local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or nil
  return client and client.isForever == true
end

local function formatCoins(copper)
  if SPP.FormatCoinText then return SPP:FormatCoinText(copper) end
  return SPP:FormatMoney(copper)
end

function SPP.Disenchant:GetReagentColor(itemId)
  return REAGENT_COLOR[itemId] or "|cffffffff"
end

function SPP.Disenchant:DecodeMeta(deMeta)
  if type(deMeta) ~= "number" or deMeta <= 0 then return nil end
  local isBop = deMeta >= 100000
  local base = isBop and (deMeta - 100000) or deMeta
  local quality = math.floor(base / 10000)
  local rem = base - quality * 10000
  local isWeapon = math.floor(rem / 1000) == 1
  local itemLevel = rem % 1000
  if quality < 2 or quality > 4 or itemLevel < 5 then return nil end
  return quality, itemLevel, isWeapon, isBop
end

function SPP.Disenchant:GetItemMeta(itemIdOrLink)
  if not itemIdOrLink then return nil end
  local itemId = type(itemIdOrLink) == "number" and itemIdOrLink
    or (type(itemIdOrLink) == "string" and tonumber(itemIdOrLink:match("item:(%d+)")))
    or tonumber(itemIdOrLink)

  local name, quality, itemLevel, equipLoc, classID, bindType
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if getInfo then
    local ok, n, _, q, ilvl, _, _, _, _, eLoc, _, _, cID, _, bType = pcall(getInfo, itemIdOrLink)
    if ok and n then
      name, quality, itemLevel, equipLoc, classID, bindType = n, q, ilvl, eLoc, cID, bType
    elseif itemId and itemId ~= itemIdOrLink then
      local ok2, n2, _, q2, ilvl2, _, _, _, _, eLoc2, _, _, cID2, _, bType2 = pcall(getInfo, itemId)
      if ok2 and n2 then
        name, quality, itemLevel, equipLoc, classID, bindType = n2, q2, ilvl2, eLoc2, cID2, bType2
      end
    end
  end
  local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if getInstant and (not classID or not equipLoc) then
    local ok, _, _, _, eLocInst, _, cIDInst = pcall(getInstant, itemIdOrLink)
    if ok then
      if not equipLoc or equipLoc == "" then equipLoc = eLocInst end
      if not classID then classID = cIDInst end
    end
  end
  if itemId and (not itemLevel or itemLevel <= 0) and C_Item and C_Item.GetDetailedItemLevelInfo then
    local ok, detailed = pcall(C_Item.GetDetailedItemLevelInfo, itemIdOrLink)
    if ok and type(detailed) == "number" and detailed > 0 then itemLevel = detailed end
  elseif itemId and (not itemLevel or itemLevel <= 0) and GetDetailedItemLevelInfo then
    local ok, detailed = pcall(GetDetailedItemLevelInfo, itemIdOrLink)
    if ok and type(detailed) == "number" and detailed > 0 then itemLevel = detailed end
  end

  local staticBop = itemId and SPP.Data and SPP.Data.IsItemBop and SPP.Data:IsItemBop(itemId) or false

  if quality and itemLevel and (classID == 2 or classID == 4) then
    if quality < 2 or quality > 4 or itemLevel < 5 then return nil end
    if equipLoc and EXCLUDED_EQUIP_LOCS[equipLoc] then return nil end
    return {
      itemId = itemId,
      name = name or (itemId and SPP.Data:GetItemName(itemId)) or "",
      quality = quality,
      itemLevel = itemLevel,
      isWeapon = classID == 2,
      isBop = (bindType == 1) or staticBop
    }
  end

  -- Fallback to compact exported deMeta in SPP_ITEM_DATA[itemId][4]
  if itemId and SPP_ITEM_DATA and SPP_ITEM_DATA[itemId] and SPP_ITEM_DATA[itemId][4] then
    local q, ilvl, isWep, metaBop = self:DecodeMeta(SPP_ITEM_DATA[itemId][4])
    if q then
      return {
        itemId = itemId,
        name = name or SPP.Data:GetItemName(itemId),
        quality = q,
        itemLevel = ilvl,
        isWeapon = isWep,
        isBop = (bindType == 1) or metaBop or staticBop
      }
    end
  end
  return nil
end

function SPP.Disenchant:GetTable(quality, itemLevel, isWeapon, forceForever)
  quality = tonumber(quality)
  itemLevel = tonumber(itemLevel)
  if not quality or not itemLevel or quality < 2 or quality > 4 or itemLevel < 5 then return nil end
  local forever = forceForever
  if forever == nil then forever = isForeverClient() end

  if quality == 2 then
    local bracket
    for _, row in ipairs(UNCOMMON_VANILLA) do
      if itemLevel >= row[1] and itemLevel <= row[2] then bracket = row break end
    end
    if not bracket and forever and itemLevel > 65 then
      bracket = UNCOMMON_VANILLA[#UNCOMMON_VANILLA]
    elseif not bracket and not forever then
      for _, row in ipairs(UNCOMMON_TBC) do
        if itemLevel >= row[1] and itemLevel <= row[2] then bracket = row break end
      end
      if not bracket and itemLevel > 120 then bracket = UNCOMMON_TBC[#UNCOMMON_TBC] end
    end
    if not bracket then return nil end
    local dustId, dustMin, dustMax, essId, essMin, essMax, shardId =
      bracket[3], bracket[4], bracket[5], bracket[6], bracket[7], bracket[8], bracket[9]
    local dustChance, essChance, shardChance
    if shardId then
      dustChance = isWeapon and 0.20 or 0.75
      essChance = isWeapon and 0.75 or 0.20
      shardChance = 0.05
    else
      dustChance = isWeapon and 0.20 or 0.80
      essChance = isWeapon and 0.80 or 0.20
      shardChance = 0
    end
    local drops = {}
    if isWeapon then
      table.insert(drops, { itemId = essId, chance = essChance, minQty = essMin, maxQty = essMax, avgQty = (essMin + essMax) / 2 })
      table.insert(drops, { itemId = dustId, chance = dustChance, minQty = dustMin, maxQty = dustMax, avgQty = (dustMin + dustMax) / 2 })
    else
      table.insert(drops, { itemId = dustId, chance = dustChance, minQty = dustMin, maxQty = dustMax, avgQty = (dustMin + dustMax) / 2 })
      table.insert(drops, { itemId = essId, chance = essChance, minQty = essMin, maxQty = essMax, avgQty = (essMin + essMax) / 2 })
    end
    if shardId and shardChance > 0 then
      table.insert(drops, { itemId = shardId, chance = shardChance, minQty = 1, maxQty = 1, avgQty = 1 })
    end
    return drops
  elseif quality == 3 then
    local entry
    for _, row in ipairs(RARE_VANILLA) do
      if itemLevel >= row[1] and itemLevel <= row[2] then entry = row break end
    end
    if not entry and forever and itemLevel > 65 then
      entry = RARE_VANILLA[#RARE_VANILLA]
    elseif not entry and not forever then
      for _, row in ipairs(RARE_TBC) do
        if itemLevel >= row[1] and itemLevel <= row[2] then entry = row break end
      end
      if not entry and itemLevel > 120 then entry = RARE_TBC[#RARE_TBC] end
    end
    if not entry then return nil end
    local drops = {}
    for _, d in ipairs(entry[3]) do
      table.insert(drops, { itemId = d[1], chance = d[2], minQty = d[3], maxQty = d[4], avgQty = (d[3] + d[4]) / 2 })
    end
    return drops
  elseif quality == 4 then
    local entry
    for _, row in ipairs(EPIC_VANILLA) do
      if itemLevel >= row[1] and itemLevel <= row[2] then entry = row break end
    end
    if not entry and forever and itemLevel > 94 then
      entry = EPIC_VANILLA[#EPIC_VANILLA]
    elseif not entry and not forever then
      for _, row in ipairs(EPIC_TBC) do
        if itemLevel >= row[1] and itemLevel <= row[2] then entry = row break end
      end
      if not entry and itemLevel > 164 then entry = EPIC_TBC[#EPIC_TBC] end
    end
    if not entry then return nil end
    local drops = {}
    for _, d in ipairs(entry[3]) do
      table.insert(drops, { itemId = d[1], chance = d[2], minQty = d[3], maxQty = d[4], avgQty = (d[3] + d[4]) / 2 })
    end
    return drops
  end
  return nil
end

function SPP.Disenchant:EvaluateSpec(quality, itemLevel, isWeapon, forceForever)
  local tableDrops = self:GetTable(quality, itemLevel, isWeapon, forceForever)
  if not tableDrops or #tableDrops == 0 then return nil end
  local drops, totalValue, pricedCount, missingCount = {}, 0, 0, 0
  for _, d in ipairs(tableDrops) do
    local unitPrice
    local manual = ColeProfessionPlannerDB and ColeProfessionPlannerDB.manualPrices and ColeProfessionPlannerDB.manualPrices[d.itemId]
    if type(manual) == "number" and manual > 0 then
      unitPrice = manual
    elseif SPP.Price then
      unitPrice = SPP.Price:GetAuctionPrice(d.itemId) or SPP.Price:GetUnitPrice(d.itemId)
    end
    local expectedQty = d.chance * d.avgQty
    local expectedValue = unitPrice and (expectedQty * unitPrice) or nil
    if expectedValue then
      totalValue = totalValue + expectedValue
      pricedCount = pricedCount + 1
    else
      missingCount = missingCount + 1
    end
    table.insert(drops, {
      itemId = d.itemId,
      name = SPP.Data and SPP.Data:GetItemName(d.itemId) or ("Item " .. tostring(d.itemId)),
      chance = d.chance,
      minQty = d.minQty,
      maxQty = d.maxQty,
      avgQty = d.avgQty,
      expectedQty = expectedQty,
      unitPrice = unitPrice,
      expectedValue = expectedValue
    })
  end
  local expectedValue = pricedCount > 0 and math.floor(totalValue + 0.5) or nil
  local netValue = expectedValue and math.floor(expectedValue * (1 - AH_CUT) + 0.5) or nil
  return {
    quality = quality,
    itemLevel = itemLevel,
    isWeapon = isWeapon == true,
    drops = drops,
    expectedValue = expectedValue,
    netValue = netValue,
    pricedCount = pricedCount,
    missingCount = missingCount
  }
end

function SPP.Disenchant:EvaluateItem(itemIdOrLink, forceForever)
  local meta = self:GetItemMeta(itemIdOrLink)
  if not meta then return nil end
  local eval = self:EvaluateSpec(meta.quality, meta.itemLevel, meta.isWeapon, forceForever)
  if not eval then return nil end
  eval.itemId = meta.itemId
  eval.name = meta.name
  eval.isBop = meta.isBop == true
  return eval
end

function SPP.Disenchant:EvaluateRecipe(recipe, priceOptions)
  if not recipe then return nil end
  local outputItem = recipe[SPP.R.OUTPUT]
  if not outputItem then return nil end
  local eval = self:EvaluateItem(outputItem)
  if not eval then return nil end
  local outputQty = recipe[SPP.R.OUTPUT_QTY] or 1
  local craftCost = SPP.Price and SPP.Price:GetRecipeCost(recipe, priceOptions) or nil
  local deGross = eval.expectedValue and (eval.expectedValue * outputQty) or nil
  local deNet = eval.netValue and (eval.netValue * outputQty) or nil
  local deProfit = (craftCost and deNet) and (deNet - craftCost) or nil
  local deMargin = (deProfit and craftCost and craftCost > 0) and (deProfit / craftCost) or nil
  return {
    recipe = recipe,
    outputItem = outputItem,
    outputQty = outputQty,
    craftCost = craftCost,
    deGross = deGross,
    deNet = deNet,
    deProfit = deProfit,
    deMargin = deMargin,
    eval = eval
  }
end

local function formatChancePct(chance)
  local pct = chance * 100
  if math.abs(pct - math.floor(pct + 0.5)) < 0.05 then
    return string.format("%d%%", math.floor(pct + 0.5))
  end
  return string.format("%.1f%%", pct)
end

local function formatQtyRange(minQty, maxQty)
  if minQty == maxQty then return tostring(minQty) end
  return string.format("%d-%d", minQty, maxQty)
end

function SPP.Disenchant:AppendTooltip(tooltip, itemIdOrLink)
  if not tooltip or not itemIdOrLink then return false end
  local eval = self:EvaluateItem(itemIdOrLink)
  if not eval then return false end

  local headerRight = eval.expectedValue
    and (formatCoins(eval.expectedValue) .. (eval.missingCount > 0 and " |cff999999?|r" or ""))
    or ("|cff999999" .. T("No price") .. "|r")
  tooltip:AddDoubleLine(T("Disenchant"), headerRight, 0.72, 0.52, 1, 1, 1, 1)

  for _, drop in ipairs(eval.drops) do
    local color = self:GetReagentColor(drop.itemId)
    local left = string.format("  |cffaaaaaa%s|r %s%s|r |cff999999(%s)|r",
      formatChancePct(drop.chance), color, drop.name, formatQtyRange(drop.minQty, drop.maxQty))
    local right = drop.expectedValue and formatCoins(drop.expectedValue)
      or ("|cff777777" .. T("No price") .. "|r")
    tooltip:AddDoubleLine(left, right, 0.85, 0.85, 0.85, 0.9, 0.9, 0.9)
  end
  return true
end
