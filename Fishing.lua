SPP = SPP or {}
SPP.Fishing = SPP.Fishing or {}

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local function currentTime()
  if GetServerTime then
    local ok, ts = pcall(GetServerTime)
    if ok and type(ts) == "number" and ts > 0 then return ts end
  end
  return time and time() or 0
end

local function formatCoins(copper)
  if SPP.FormatCoinText then return SPP:FormatCoinText(copper) end
  if SPP.FormatMoney then return SPP:FormatMoney(copper) end
  return tostring(copper or 0) .. "c"
end

local FISHING_SPELL_IDS = {
  [7620] = true,   -- Apprentice Fishing
  [7731] = true,   -- Journeyman Fishing
  [7732] = true,   -- Expert Fishing
  [18248] = true,  -- Artisan Fishing
  [33095] = true,  -- Master Fishing (TBC)
  [51294] = true,
  [131474] = true,
  [131490] = true
}

-- Verified Classic / WoW Forever / TBC Fishing Poles (ordered highest bonus first)
SPP.Fishing.POLES = {
  { itemId = 19970, name = "Arcanite Fishing Pole", bonus = 35, reqSkill = 300, expansion = 1, source = "Stranglethorn Fishing Extravaganza" },
  { itemId = 19022, name = "Nat Pagle's Extreme Angler FC-5000", bonus = 25, reqSkill = 100, expansion = 1, source = "Quest: Snapjaws, Mon! (Horde, Hinterlands)" },
  { itemId = 25978, name = "Seth's Graphite Fishing Pole", bonus = 20, reqSkill = 200, expansion = 2, source = "Quest: Rather Be Fishin' (Shattrath)" },
  { itemId = 6367,  name = "Big Iron Fishing Pole", bonus = 20, reqSkill = 100, expansion = 1, source = "Shellfish Traps (Desolace)" },
  { itemId = 6366,  name = "Darkwood Fishing Pole", bonus = 15, reqSkill = 50, expansion = 1, source = "World drop / Auction House" },
  { itemId = 6365,  name = "Strong Fishing Pole", bonus = 5, reqSkill = 10, expansion = 1, source = "Fishing Supplies Vendor" },
  { itemId = 12225, name = "Blump Family Fishing Pole", bonus = 3, reqSkill = 1, expansion = 1, source = "Quest: Gubber Blump (Darkshore)" },
  { itemId = 6256,  name = "Fishing Pole", bonus = 0, reqSkill = 1, expansion = 1, source = "Fishing Supplies Vendor" }
}

-- Verified Classic / WoW Forever / TBC Fishing Lures (ordered highest bonus first)
SPP.Fishing.LURES = {
  { itemId = 34861, name = "Sharpened Fish Hook", bonus = 100, reqSkill = 100, duration = 600, expansion = 2 },
  { itemId = 6533,  name = "Aquadynamic Fish Attractor", bonus = 100, reqSkill = 100, duration = 300, expansion = 1 },
  { itemId = 7307,  name = "Flesh Eating Worm", bonus = 75, reqSkill = 100, duration = 600, expansion = 1 },
  { itemId = 6532,  name = "Bright Baubles", bonus = 75, reqSkill = 100, duration = 600, expansion = 1 },
  { itemId = 6530,  name = "Nightcrawlers", bonus = 50, reqSkill = 50, duration = 600, expansion = 1 },
  { itemId = 6529,  name = "Shiny Bauble", bonus = 25, reqSkill = 1, duration = 600, expansion = 1 }
}

-- Verified Fishing Armor Pieces (Head slot 1, Feet slot 8)
SPP.Fishing.GEAR = {
  { itemId = 19972, slot = 1, name = "Lucky Fishing Hat", bonus = 5, expansion = 1, source = "Stranglethorn Fishing Extravaganza" },
  { itemId = 33820, slot = 1, name = "Weather-Beaten Fishing Hat", bonus = 5, expansion = 2, source = "TBC Fishing Daily Bag" },
  { itemId = 7996,  slot = 1, name = "Worn Fishing Hat", bonus = 2, expansion = 1, source = "World drop / Auction House" },
  { itemId = 19969, slot = 8, name = "Nat Pagle's Extreme Anglin' Boots", bonus = 5, expansion = 1, source = "Stranglethorn Fishing Extravaganza" }
}

-- Curated Classic (1-300) + TBC (300-375) Fishing Zones with verified item IDs and map coords
SPP.Fishing.ZONES = {
  {
    name = "Elwynn Forest / Durotar / Dun Morogh",
    minSkill = 1, noMissSkill = 75, expansion = 1, mapId = 1429, x = 44.0, y = 66.0,
    note = "Starter waters (1-75): fast skill-ups, zero getaways at 75.",
    fish = { 6291, 6289 }
  },
  {
    name = "The Barrens (Wailing Caverns / Oases)",
    minSkill = 1, noMissSkill = 95, expansion = 1, mapId = 1413, x = 55.2, y = 42.6,
    note = "Deviate Fish gold farm in Lushwater / Stagnant / Forgotten Oases.",
    fish = { 6522, 6289, 6291 }
  },
  {
    name = "Westfall / Darkshore / Silverpine Coast",
    minSkill = 55, noMissSkill = 150, expansion = 1, mapId = 1436, x = 31.2, y = 46.8,
    note = "Oily Blackmouth pools along coastal waters (Alchemy Free Action Potion).",
    fish = { 6358, 6289 }
  },
  {
    name = "Hillsbrad Foothills / Ashenvale / Wetlands",
    minSkill = 55, noMissSkill = 150, expansion = 1, mapId = 1424, x = 51.0, y = 58.0,
    note = "Sagefish schools & Bristle Whisker Catfish in inland rivers.",
    fish = { 21071, 6308, 6358 }
  },
  {
    name = "Stranglethorn Vale (Coast & Pools)",
    minSkill = 130, noMissSkill = 225, expansion = 1, mapId = 1434, x = 27.4, y = 76.8,
    note = "Firefin Snapper, Oily Blackmouth & Stonescale Eel pools. Sunday Extravaganza.",
    fish = { 6359, 6358, 13422, 4603 }
  },
  {
    name = "Alterac Mountains / Arathi / Dustwallow",
    minSkill = 130, noMissSkill = 225, expansion = 1, mapId = 1445, x = 58.6, y = 60.1,
    note = "Mithril Head Trout & Greater Sagefish; Nat Pagle (Artisan quest) at 58.6, 60.1.",
    fish = { 8365, 21153, 6308 }
  },
  {
    name = "Tanaris (Steamwheedle & Bay of Storms)",
    minSkill = 205, noMissSkill = 300, expansion = 1, mapId = 1446, x = 67.2, y = 23.8,
    note = "Stonescale Eel, Firefin Snapper, Winter Squid (Autumn/Winter) & Summer Bass.",
    fish = { 13422, 6359, 13755, 13756, 13754 }
  },
  {
    name = "Feralas (Verdantis River & Forgotten Coast)",
    minSkill = 205, noMissSkill = 300, expansion = 1, mapId = 1444, x = 44.8, y = 43.4,
    note = "Nightfin Snapper (00:00-06:00 peak), Sunscale Salmon (12:00-18:00), Stonescale Eel.",
    fish = { 13759, 13760, 13422, 13889 }
  },
  {
    name = "Moonglade / Felwood / Hinterlands",
    minSkill = 205, noMissSkill = 300, expansion = 1, mapId = 1450, x = 54.0, y = 45.0,
    note = "Safe Nightfin Snapper (night) & Sunscale Salmon (day) inland lakes.",
    fish = { 13759, 13760, 13889 }
  },
  {
    name = "Azshara (Bay of Storms)",
    minSkill = 205, noMissSkill = 330, expansion = 1, mapId = 1447, x = 56.0, y = 52.0,
    note = "Best Stonescale Eel density + Elemental Water pools + Winter Squid (needs lure).",
    fish = { 13422, 13755, 13754, 13756 }
  },
  {
    name = "Zangarmarsh (Outland)",
    minSkill = 305, noMissSkill = 400, expansion = 2, mapId = 1946, x = 78.0, y = 66.0,
    note = "Zangarian Sporefish, Spotted Feltail & Barbed Gill Trout. Master Fishing book at 78, 66.",
    fish = { 27429, 27425, 27422 }
  },
  {
    name = "Terokkar Forest (Rivers & Lakes)",
    minSkill = 355, noMissSkill = 450, expansion = 2, mapId = 1952, x = 45.0, y = 36.0,
    note = "Golden Darter & Spotted Feltail (requires pole + lure).",
    fish = { 27438, 27425, 27422 }
  },
  {
    name = "Nagrand (Lakes & Elemental Plateau)",
    minSkill = 380, noMissSkill = 475, expansion = 2, mapId = 1951, x = 55.0, y = 69.0,
    note = "Figluster's Mudfish, Icefin Bluefish & Pure Water pools (Mote of Water).",
    fish = { 27435, 27437, 27422 }
  },
  {
    name = "Terokkar Highlands (Skettis / Blackwind)",
    minSkill = 405, noMissSkill = 500, expansion = 2, mapId = 1952, x = 64.0, y = 66.0,
    note = "Highland Mixed Schools: Furious Crawdad & Mr. Pinchy (flying + 405+ skill).",
    fish = { 27439, 27438 }
  },
  {
    name = "Deadwind Pass / Karazhan (TBC)",
    minSkill = 330, noMissSkill = 425, expansion = 2, mapId = 1430, x = 46.0, y = 74.0,
    note = "Crescent-Tail Skullfish for Skullfish Soup (+20 Spell Crit).",
    fish = { 33824 }
  }
}

SPP.Fishing.MILESTONES = {
  { cap = 75,  tier = "Journeyman", expansion = 1, note = "Any capital Fishing Trainer (5s)" },
  { cap = 150, tier = "Expert",     expansion = 1, note = "Buy Expert Fishing - The Bass and You (Old Man Heming, Booty Bay 27.4, 77.0)" },
  { cap = 225, tier = "Artisan",    expansion = 1, note = "Quest: Nat Pagle, Angler Extreme (Dustwallow Marsh 58.6, 60.1)" },
  { cap = 300, tier = "Master",     expansion = 2, note = "Buy Master Fishing (Juno Dufrain, Zangarmarsh 78.0, 66.0)" }
}

local POLE_BY_ID = {}
for _, pole in ipairs(SPP.Fishing.POLES) do POLE_BY_ID[pole.itemId] = pole end
local LURE_BY_ID = {}
for _, lure in ipairs(SPP.Fishing.LURES) do LURE_BY_ID[lure.itemId] = lure end
local GEAR_BY_ID = {}
for _, gear in ipairs(SPP.Fishing.GEAR) do GEAR_BY_ID[gear.itemId] = gear end

function SPP.Fishing:EnsureDB()
  if not ColeProfessionPlannerDB then ColeProfessionPlannerDB = {} end
  local db = ColeProfessionPlannerDB.fishing
  if type(db) ~= "table" then
    db = {}
    ColeProfessionPlannerDB.fishing = db
  end
  if db.doubleClickCast == nil then db.doubleClickCast = true end
  if db.spaceCast == nil then db.spaceCast = true end
  if type(db.castKey) ~= "string" or db.castKey == "" then db.castKey = "SPACE" end
  if db.autoShowBar == nil then db.autoShowBar = true end
  if db.autoBoostSound == nil then db.autoBoostSound = false end
  if db.barShown == nil then db.barShown = false end
  if type(db.savedGear) ~= "table" then db.savedGear = {} end
  if type(db.lifetime) ~= "table" then
    db.lifetime = { totalCatches = 0, items = {}, zones = {} }
  end
  if type(db.lifetime.items) ~= "table" then db.lifetime.items = {} end
  if type(db.lifetime.zones) ~= "table" then db.lifetime.zones = {} end
  return db
end

function SPP.Fishing:ResetSession()
  self.session = {
    startedAt = nil,
    lastCatchAt = nil,
    totalCatches = 0,
    casts = 0,
    items = {},
    zones = {}
  }
  self:UpdateBar()
  if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
end

function SPP.Fishing:GetSession()
  if not self.session then self:ResetSession() end
  return self.session
end

function SPP.Fishing:GetFishingSpellName()
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, 7620)
    if ok and type(info) == "table" and info.name then return info.name end
  end
  if GetSpellInfo then
    local ok, name = pcall(GetSpellInfo, 7620)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return T("Fishing")
end

local function isFishingSpell(spellId, spellName)
  if spellId and FISHING_SPELL_IDS[spellId] then return true end
  if type(spellName) == "string" then
    local lower = spellName:lower()
    if lower == "fishing" or lower == "рыбная ловля" then return true end
  end
  return false
end

function SPP.Fishing:GetItemIdInSlot(slotId)
  if GetInventoryItemID then
    local ok, id = pcall(GetInventoryItemID, "player", slotId)
    if ok and id then return id end
  end
  if GetInventoryItemLink then
    local ok, link = pcall(GetInventoryItemLink, "player", slotId)
    if ok and type(link) == "string" then
      return tonumber(link:match("item:(%d+)"))
    end
  end
  return nil
end

function SPP.Fishing:IsPoleItem(itemId)
  if not itemId then return false end
  if POLE_BY_ID[itemId] then return true end
  if C_Item and C_Item.GetItemInfoInstant then
    local ok, _, _, _, _, _, classID, subClassID = pcall(C_Item.GetItemInfoInstant, itemId)
    if ok and classID == 2 and subClassID == 20 then return true end
  elseif GetItemInfoInstant then
    local ok, _, _, _, _, _, classID, subClassID = pcall(GetItemInfoInstant, itemId)
    if ok and classID == 2 and subClassID == 20 then return true end
  end
  return false
end

function SPP.Fishing:GetEquippedPole()
  local mainId = self:GetItemIdInSlot(16)
  if not mainId or not self:IsPoleItem(mainId) then return nil end
  local known = POLE_BY_ID[mainId]
  if known then return known end
  return { itemId = mainId, name = SPP.Data and SPP.Data:GetItemName(mainId) or T("Fishing Pole"), bonus = 0, reqSkill = 1 }
end

function SPP.Fishing:GetActiveLureInfo()
  if not self:GetEquippedPole() or not GetWeaponEnchantInfo then return false, 0 end
  local ok, hasMain, mainExp = pcall(GetWeaponEnchantInfo)
  if ok and hasMain and type(mainExp) == "number" and mainExp > 0 then
    return true, math.floor(mainExp / 1000)
  end
  return false, 0
end

function SPP.Fishing:GetSkillInfo()
  local base, maxRank, modifier = 0, 0, 0
  local found = false
  if GetProfessions and GetProfessionInfo then
    local ok, _, _, _, fishingIdx = pcall(GetProfessions)
    if ok and fishingIdx then
      local okInfo, _, _, skillLevel, maxSkillLevel, _, _, _, skillModifier = pcall(GetProfessionInfo, fishingIdx)
      if okInfo and skillLevel then
        base = skillLevel
        maxRank = maxSkillLevel or 300
        modifier = skillModifier or 0
        found = true
      end
    end
  end
  if not found and GetNumSkillLines and GetSkillLineInfo then
    local num = GetNumSkillLines() or 0
    for i = 1, num do
      local name, isHeader, _, rank, tempPoints, mod, maxR = GetSkillLineInfo(i)
      if not isHeader and type(name) == "string" then
        local lower = name:lower()
        if lower == "fishing" or lower == "рыбная ловля" then
          base = rank or 0
          maxRank = maxR or 300
          modifier = (tempPoints or 0) + (mod or 0)
          found = true
          break
        end
      end
    end
  end
  -- Compute known gear bonus if client didn't report a modifier
  local gearBonus = 0
  local pole = self:GetEquippedPole()
  if pole then gearBonus = gearBonus + (pole.bonus or 0) end
  for _, slotId in ipairs({ 1, 8 }) do
    local eqId = self:GetItemIdInSlot(slotId)
    local g = eqId and GEAR_BY_ID[eqId]
    if g then gearBonus = gearBonus + (g.bonus or 0) end
  end
  local effectiveBonus = math.max(modifier, gearBonus)
  return {
    learned = found and base > 0,
    base = base,
    maxRank = maxRank,
    bonus = effectiveBonus,
    effective = base + effectiveBonus
  }
end

local function scanBagItems()
  local counts = {}
  local locations = {}
  local getNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local getItemInfo = (C_Container and C_Container.GetContainerItemInfo) or nil
  local getItemId = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  if not getNumSlots then return counts, locations end

  local bagIds = {}
  local maxBag = NUM_BAG_SLOTS or 4
  for b = 0, maxBag do table.insert(bagIds, b) end
  local reagentBag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if type(reagentBag) == "number" and reagentBag > maxBag then
    table.insert(bagIds, reagentBag)
  end

  for _, bag in ipairs(bagIds) do
    local okSlots, slots = pcall(getNumSlots, bag)
    if okSlots and type(slots) == "number" and slots > 0 then
      for slot = 1, slots do
        local itemId, stackCount = nil, 1
        if getItemInfo then
          local okInfo, info = pcall(getItemInfo, bag, slot)
          if okInfo and type(info) == "table" and info.itemID then
            itemId = info.itemID
            stackCount = info.stackCount or 1
          end
        elseif getItemId then
          local okId, id = pcall(getItemId, bag, slot)
          if okId and id then
            itemId = id
            if GetContainerItemInfo then
              local _, cnt = GetContainerItemInfo(bag, slot)
              stackCount = cnt or 1
            end
          end
        end
        if itemId then
          counts[itemId] = (counts[itemId] or 0) + (stackCount or 1)
          if not locations[itemId] then
            locations[itemId] = { bag = bag, slot = slot }
          end
        end
      end
    end
  end
  return counts, locations
end

function SPP.Fishing:FindBestPoleInBags(baseSkill)
  local counts, locations = scanBagItems()
  local skill = baseSkill or self:GetSkillInfo().base or 0
  local best = nil
  for _, pole in ipairs(self.POLES) do
    if (counts[pole.itemId] or 0) > 0 and (pole.reqSkill or 0) <= math.max(1, skill) then
      best = { pole = pole, count = counts[pole.itemId], loc = locations[pole.itemId] }
      break
    end
  end
  return best
end

function SPP.Fishing:FindBestLureInBags(baseSkill)
  local counts, locations = scanBagItems()
  local skill = baseSkill or self:GetSkillInfo().base or 0
  for _, lure in ipairs(self.LURES) do
    if (counts[lure.itemId] or 0) > 0 and (lure.reqSkill or 0) <= math.max(1, skill) then
      return { lure = lure, count = counts[lure.itemId], loc = locations[lure.itemId] }
    end
  end
  return nil
end

function SPP.Fishing:FindAvailableLures(baseSkill)
  local counts = scanBagItems()
  local skill = baseSkill or self:GetSkillInfo().base or 0
  local list = {}
  for _, lure in ipairs(self.LURES) do
    local c = counts[lure.itemId] or 0
    if c > 0 then
      table.insert(list, { lure = lure, count = c, usable = (lure.reqSkill or 0) <= math.max(1, skill) })
    end
  end
  return list
end

function SPP.Fishing:FindBestFishingGearInBags()
  local counts, locations = scanBagItems()
  local bySlot = {}
  for _, gear in ipairs(self.GEAR) do
    if (counts[gear.itemId] or 0) > 0 and not bySlot[gear.slot] then
      bySlot[gear.slot] = { gear = gear, loc = locations[gear.itemId] }
    end
  end
  return bySlot
end

local function equipItemFromBag(itemId, loc, slotId)
  if C_Item and C_Item.EquipItemByName then
    local ok = pcall(C_Item.EquipItemByName, itemId, slotId)
    if ok then return true end
  end
  if EquipItemByName then
    local ok = pcall(EquipItemByName, itemId, slotId)
    if ok then return true end
  end
  local pickup = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
  if loc and pickup and EquipCursorItem then
    local ok = pcall(pickup, loc.bag, loc.slot)
    if ok then
      pcall(EquipCursorItem, slotId)
      return true
    end
  end
  return false
end

function SPP.Fishing:SwapGear()
  if InCombatLockdown and InCombatLockdown() then
    return false, T("Cannot swap fishing gear during combat.")
  end
  local db = self:EnsureDB()
  local equippedPole = self:GetEquippedPole()
  if equippedPole then
    -- Restore saved combat gear
    local _, locations = scanBagItems()
    local restored = 0
    for _, slotId in ipairs({ 16, 17, 1, 8 }) do
      local savedId = db.savedGear[slotId]
      if savedId and locations[savedId] then
        if equipItemFromBag(savedId, locations[savedId], slotId) then
          restored = restored + 1
        end
      end
    end
    db.gearSwapped = false
    if db.autoBoostSound and self.soundBoosted then
      self:SetSoundBoost(false)
    end
    self:RefreshKeyBinding()
    self:UpdateBar()
    if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
    if restored > 0 then
      return true, T("Restored combat gear (%d item(s)).", restored)
    end
    return false, T("No saved combat gear found in bags to restore.")
  else
    -- Save current combat gear & equip fishing pole + hat/boots
    local skill = self:GetSkillInfo().base
    local bestPole = self:FindBestPoleInBags(skill)
    if not bestPole then
      return false, T("No usable fishing pole found in your bags.")
    end
    db.savedGear = {}
    for _, slotId in ipairs({ 16, 17, 1, 8 }) do
      local curId = self:GetItemIdInSlot(slotId)
      if curId and not self:IsPoleItem(curId) and not GEAR_BY_ID[curId] then
        db.savedGear[slotId] = curId
      end
    end
    equipItemFromBag(bestPole.pole.itemId, bestPole.loc, 16)
    local extraCount = 0
    for slotId, entry in pairs(self:FindBestFishingGearInBags()) do
      if equipItemFromBag(entry.gear.itemId, entry.loc, slotId) then
        extraCount = extraCount + 1
      end
    end
    db.gearSwapped = true
    if db.autoShowBar then self:SetBarShown(true) end
    if db.autoBoostSound then self:SetSoundBoost(true) end
    self:RefreshKeyBinding()
    self:UpdateBar()
    if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
    local poleName = SPP.Data and SPP.Data:GetItemName(bestPole.pole.itemId) or bestPole.pole.name
    if extraCount > 0 then
      return true, T("Equipped %s and %d fishing gear item(s).", poleName, extraCount)
    end
    return true, T("Equipped %s.", poleName)
  end
end

function SPP.Fishing:SetSoundBoost(enabled)
  local db = self:EnsureDB()
  local getCvar = (C_CVar and C_CVar.GetCVar) or GetCVar
  local setCvar = (C_CVar and C_CVar.SetCVar) or SetCVar
  if enabled then
    if not self.soundBoosted then
      if getCvar then
        db.savedSound = {
          master = select(2, pcall(getCvar, "Sound_MasterVolume")),
          sfx = select(2, pcall(getCvar, "Sound_SFXVolume")),
          music = select(2, pcall(getCvar, "Sound_MusicVolume")),
          ambience = select(2, pcall(getCvar, "Sound_AmbienceVolume"))
        }
      end
      if setCvar then
        local curMaster = tonumber(db.savedSound and db.savedSound.master) or 0.7
        pcall(setCvar, "Sound_MasterVolume", tostring(math.max(curMaster, 0.85)))
        pcall(setCvar, "Sound_SFXVolume", "1.0")
        pcall(setCvar, "Sound_MusicVolume", "0.05")
        pcall(setCvar, "Sound_AmbienceVolume", "0.05")
      end
      self.soundBoosted = true
    end
    self:UpdateBar()
    if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
    return true, T("Fishing splash sound boost enabled.")
  else
    if self.soundBoosted or db.savedSound then
      if setCvar and type(db.savedSound) == "table" then
        if db.savedSound.master then pcall(setCvar, "Sound_MasterVolume", tostring(db.savedSound.master)) end
        if db.savedSound.sfx then pcall(setCvar, "Sound_SFXVolume", tostring(db.savedSound.sfx)) end
        if db.savedSound.music then pcall(setCvar, "Sound_MusicVolume", tostring(db.savedSound.music)) end
        if db.savedSound.ambience then pcall(setCvar, "Sound_AmbienceVolume", tostring(db.savedSound.ambience)) end
      end
      db.savedSound = nil
      self.soundBoosted = false
    end
    self:UpdateBar()
    if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
    return false, T("Original sound levels restored.")
  end
end

function SPP.Fishing:ToggleSoundBoost()
  return self:SetSoundBoost(not self.soundBoosted)
end

-- Item valuation (Auctionator / Cole AH Scan -> Vendor Sell fallback)
function SPP.Fishing:GetItemValuation(itemId)
  if not itemId then return 0, nil end
  if SPP.Price and SPP.Price.GetAuctionPrice then
    local ahPrice, ahProvider = SPP.Price:GetAuctionPrice(itemId)
    if ahPrice and ahPrice > 0 then
      return ahPrice, ahProvider or "Auction"
    end
  end
  if SPP.Data and SPP.Data.GetVendorSellPrice then
    local sell = SPP.Data:GetVendorSellPrice(itemId)
    if sell and sell > 0 then
      return sell, "Vendor Sell"
    end
  end
  return 0, nil
end

function SPP.Fishing:GetCookingRecipesForFish(itemId)
  if not itemId or not SPP.Data or not SPP.Data.professions or not SPP.Data.professions.cooking then
    return {}
  end
  if not self._fishCookingIndex then
    local idx = {}
    for _, recipe in ipairs(SPP.Data.professions.cooking) do
      local reagents = recipe[SPP.R.REAGENTS] or {}
      for i = 1, #reagents, 2 do
        local rid = reagents[i]
        idx[rid] = idx[rid] or {}
        table.insert(idx[rid], recipe)
      end
    end
    self._fishCookingIndex = idx
  end
  return self._fishCookingIndex[itemId] or {}
end

function SPP.Fishing:GetCurrentZoneName()
  local zone = GetRealZoneText and GetRealZoneText() or (GetZoneText and GetZoneText()) or ""
  if not zone or zone == "" then return T("Unknown Zone") end
  return zone
end

function SPP.Fishing:RecordCatch(itemId, quantity, zoneName)
  itemId = tonumber(itemId)
  quantity = math.max(1, tonumber(quantity) or 1)
  if not itemId then return end
  local now = currentTime()
  local zone = (zoneName and zoneName ~= "") and zoneName or self:GetCurrentZoneName()
  local session = self:GetSession()
  if not session.startedAt then session.startedAt = now end
  session.lastCatchAt = now
  session.totalCatches = (session.totalCatches or 0) + quantity
  session.items[itemId] = (session.items[itemId] or 0) + quantity
  session.zones[zone] = session.zones[zone] or { catches = 0, items = {} }
  session.zones[zone].catches = session.zones[zone].catches + quantity
  session.zones[zone].items[itemId] = (session.zones[zone].items[itemId] or 0) + quantity

  local db = self:EnsureDB()
  db.lifetime.totalCatches = (db.lifetime.totalCatches or 0) + quantity
  db.lifetime.items[itemId] = (db.lifetime.items[itemId] or 0) + quantity
  db.lifetime.zones[zone] = db.lifetime.zones[zone] or { catches = 0, items = {} }
  db.lifetime.zones[zone].catches = db.lifetime.zones[zone].catches + quantity
  db.lifetime.zones[zone].items[itemId] = (db.lifetime.zones[zone].items[itemId] or 0) + quantity

  self:UpdateBar()
  if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
end

function SPP.Fishing:GetStats(scope)
  local db = self:EnsureDB()
  local source = scope == "lifetime" and db.lifetime or self:GetSession()
  local rows = {}
  local totalValue = 0
  local totalCatches = source.totalCatches or 0
  for itemId, count in pairs(source.items or {}) do
    local unitPrice, provider = self:GetItemValuation(itemId)
    local lineValue = unitPrice * count
    totalValue = totalValue + lineValue
    table.insert(rows, {
      itemId = itemId,
      name = SPP.Data and SPP.Data:GetItemName(itemId) or ("Item " .. tostring(itemId)),
      count = count,
      unitPrice = unitPrice,
      provider = provider,
      totalValue = lineValue,
      pct = totalCatches > 0 and ((count / totalCatches) * 100) or 0
    })
  end
  table.sort(rows, function(a, b)
    if a.totalValue ~= b.totalValue then return a.totalValue > b.totalValue end
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
  end)

  local zoneRows = {}
  for zName, zData in pairs(source.zones or {}) do
    local zVal = 0
    for itemId, cnt in pairs(zData.items or {}) do
      zVal = zVal + self:GetItemValuation(itemId) * cnt
    end
    table.insert(zoneRows, { name = zName, catches = zData.catches or 0, totalValue = zVal, items = zData.items or {} })
  end
  table.sort(zoneRows, function(a, b)
    if a.totalValue ~= b.totalValue then return a.totalValue > b.totalValue end
    return a.catches > b.catches
  end)

  local elapsed = 0
  local gph = 0
  if scope ~= "lifetime" and source.startedAt then
    elapsed = math.max(1, currentTime() - source.startedAt)
    gph = math.floor((totalValue * 3600 / elapsed) + 0.5)
  end
  return {
    totalCatches = totalCatches,
    totalValue = totalValue,
    elapsedSeconds = elapsed,
    goldPerHour = gph,
    casts = source.casts or 0,
    rows = rows,
    zones = zoneRows
  }
end

function SPP.Fishing:GetAvailableZones(maxExpansion, query)
  local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or {}
  local maxExp = maxExpansion or (client.isForever and 1 or client.expansion or 2)
  local q = type(query) == "string" and query:lower() or ""
  local skillInfo = self:GetSkillInfo()
  local effSkill = skillInfo.effective or 0
  local result = {}
  for _, z in ipairs(self.ZONES) do
    if (z.expansion or 1) <= maxExp then
      local fishList = {}
      local bestFishPrice, sumPrice, pricedCount = 0, 0, 0
      local matchesQuery = q == "" or z.name:lower():find(q, 1, true) or (z.note and z.note:lower():find(q, 1, true))
      for _, fid in ipairs(z.fish or {}) do
        local fname = SPP.Data and SPP.Data:GetItemName(fid) or ("Item " .. tostring(fid))
        if not matchesQuery and fname:lower():find(q, 1, true) then matchesQuery = true end
        local fprice, fprov = self:GetItemValuation(fid)
        if fprice > 0 then
          if fprice > bestFishPrice then bestFishPrice = fprice end
          sumPrice = sumPrice + fprice
          pricedCount = pricedCount + 1
        end
        table.insert(fishList, {
          itemId = fid,
          name = fname,
          price = fprice,
          provider = fprov,
          cookingCount = #(self:GetCookingRecipesForFish(fid))
        })
      end
      if matchesQuery then
        local status = "red"
        if effSkill >= z.noMissSkill then status = "green"
        elseif effSkill >= z.minSkill then status = "yellow" end
        table.insert(result, {
          zone = z,
          status = status,
          fish = fishList,
          bestFishPrice = bestFishPrice,
          avgFishPrice = pricedCount > 0 and math.floor((sumPrice / pricedCount) + 0.5) or 0
        })
      end
    end
  end
  return result
end

-- Event Handling: Fishing cast detection, loot capture, gear change, combat lockdown, logout sound restore
function SPP.Fishing:HandleEvent(event, arg1, arg2, arg3)
  if event == "UNIT_SPELLCAST_CHANNEL_START" then
    if arg1 ~= "player" then return end
    local spellId = tonumber(arg3) or tonumber(arg2)
    local spellName = nil
    if UnitChannelInfo then
      local ok, name = pcall(UnitChannelInfo, "player")
      if ok then spellName = name end
    end
    if isFishingSpell(spellId, spellName) then
      self.lastFishingChannelAt = currentTime()
      self.isChannelingFishing = true
      local session = self:GetSession()
      if not session.startedAt then session.startedAt = self.lastFishingChannelAt end
      session.casts = (session.casts or 0) + 1
      self:RefreshKeyBinding()
    end
  elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
    if arg1 ~= "player" then return end
    if self.isChannelingFishing then
      self.isChannelingFishing = false
      self:RefreshKeyBinding()
    end
  elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
    if self.lootRecordedForWindow then return end
    local isFish = (IsFishingLoot and IsFishingLoot())
      or (self.lastFishingChannelAt and (currentTime() - self.lastFishingChannelAt) <= 35)
    if not isFish then return end
    self.lootRecordedForWindow = true
    local num = GetNumLootItems and GetNumLootItems() or 0
    local zone = self:GetCurrentZoneName()
    for slot = 1, num do
      local link = GetLootSlotLink and GetLootSlotLink(slot) or nil
      local itemId = link and tonumber(link:match("item:(%d+)")) or nil
      if itemId then
        local qty = 1
        if GetLootSlotInfo then
          local _, _, q = GetLootSlotInfo(slot)
          if type(q) == "number" and q > 0 then qty = q end
        end
        self:RecordCatch(itemId, qty, zone)
      end
    end
  elseif event == "LOOT_CLOSED" then
    self.lootRecordedForWindow = false
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    local db = self:EnsureDB()
    local hasPole = self:GetEquippedPole() ~= nil
    if hasPole then
      if db.autoShowBar then self:SetBarShown(true) end
      if db.autoBoostSound and not self.soundBoosted then self:SetSoundBoost(true) end
    else
      if db.autoBoostSound and self.soundBoosted then self:SetSoundBoost(false) end
      if db.autoShowBar and not db.barShown and self.bar then self.bar:Hide() end
    end
    self:RefreshKeyBinding()
    self:UpdateBar()
    if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
  elseif event == "PLAYER_MOUNT_DISPLAY_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
    self:RefreshKeyBinding()
  elseif event == "BAG_UPDATE_DELAYED" or event == "SKILL_LINES_CHANGED" then
    if self.bar and self.bar.IsShown and self.bar:IsShown() then
      self:UpdateBar()
    end
    if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
  elseif event == "PLAYER_REGEN_DISABLED" then
    self.isChannelingFishing = false
    self:ClearDoubleClickBinding()
    self:ClearKeyBinding()
  elseif event == "PLAYER_REGEN_ENABLED" then
    self:RefreshKeyBinding()
  elseif event == "PLAYER_LOGOUT" then
    self:RestoreSoftTargetCVar()
    if self.soundBoosted then
      self:SetSoundBoost(false)
    end
  end
end

-- One-key Fishing binding (default: SPACE) — casts Fishing when idle, reels bobber via INTERACTTARGET while channeling
function SPP.Fishing:EnsureSoftTargetCVar(enable)
  local db = self:EnsureDB()
  local getCvar = (C_CVar and C_CVar.GetCVar) or GetCVar
  local setCvar = (C_CVar and C_CVar.SetCVar) or SetCVar
  if not getCvar or not setCvar then return end
  if enable then
    if not self.softTargetActive then
      local okCur, cur = pcall(getCvar, "SoftTargetInteract")
      if okCur and cur ~= nil then
        db.savedSoftTarget = tostring(cur)
        if tostring(cur) ~= "3" then
          pcall(setCvar, "SoftTargetInteract", "3")
        end
        self.softTargetActive = true
      end
    end
  else
    self:RestoreSoftTargetCVar()
  end
end

function SPP.Fishing:RestoreSoftTargetCVar()
  local db = self:EnsureDB()
  local setCvar = (C_CVar and C_CVar.SetCVar) or SetCVar
  if (self.softTargetActive or db.savedSoftTarget ~= nil) and setCvar and db.savedSoftTarget ~= nil then
    pcall(setCvar, "SoftTargetInteract", tostring(db.savedSoftTarget))
  end
  db.savedSoftTarget = nil
  self.softTargetActive = false
end

function SPP.Fishing:ClearKeyBinding()
  if self.keyOwner and ClearOverrideBindings and not (InCombatLockdown and InCombatLockdown()) then
    pcall(ClearOverrideBindings, self.keyOwner)
  end
  self.keyBindingMode = nil
end

function SPP.Fishing:RefreshKeyBinding()
  if InCombatLockdown and InCombatLockdown() then return false end
  local db = self:EnsureDB()
  if not self.keyOwner and CreateFrame then
    self.keyOwner = CreateFrame("Frame", "ColeFishingKeyOwner", UIParent)
  end
  if not self.castButton then
    self:InstallDoubleClickCast()
  end
  local canArm = db.spaceCast == true
    and type(db.castKey) == "string" and db.castKey ~= ""
    and self:GetEquippedPole() ~= nil
    and not (IsMounted and IsMounted())

  if not canArm then
    self:ClearKeyBinding()
    self:EnsureSoftTargetCVar(false)
    return false
  end

  if self.keyOwner and ClearOverrideBindings then
    pcall(ClearOverrideBindings, self.keyOwner)
  end
  local key = db.castKey
  if self.isChannelingFishing and SetOverrideBinding then
    self:EnsureSoftTargetCVar(true)
    pcall(SetOverrideBinding, self.keyOwner, true, key, "INTERACTTARGET")
    self.keyBindingMode = "reel"
  elseif self.castButton and SetOverrideBindingClick then
    self:EnsureSoftTargetCVar(true)
    pcall(SetOverrideBindingClick, self.keyOwner, true, key, "ColeFishingCastBtn")
    self.keyBindingMode = "cast"
  end
  return self.keyBindingMode ~= nil
end

function SPP.Fishing:SetSpaceCast(enabled, customKey)
  local db = self:EnsureDB()
  if type(customKey) == "string" and customKey ~= "" then
    db.castKey = customKey:upper()
  end
  db.spaceCast = enabled == true
  self:RefreshKeyBinding()
  self:UpdateBar()
  if SPP.UI and SPP.UI.mode == "fishing" and SPP.UI.Refresh then SPP.UI:Refresh() end
  if db.spaceCast then
    return true, T("One-key fishing (%s) enabled while a fishing pole is equipped.", db.castKey)
  end
  return false, T("One-key fishing disabled (normal Jump restored).")
end

function SPP.Fishing:ToggleSpaceCast()
  local db = self:EnsureDB()
  return self:SetSpaceCast(not db.spaceCast)
end

-- Secure Double Right-Click Easy Cast (strictly out-of-combat, clears binding immediately)
function SPP.Fishing:ClearDoubleClickBinding()
  if self.castButton and ClearOverrideBindings and not (InCombatLockdown and InCombatLockdown()) then
    pcall(ClearOverrideBindings, self.castButton)
  end
  self.doubleClickArmed = false
end

function SPP.Fishing:InstallDoubleClickCast()
  if self.doubleClickInstalled or not CreateFrame then return end
  self.doubleClickInstalled = true
  local okBtn, btn = pcall(CreateFrame, "Button", "ColeFishingCastBtn", UIParent, "SecureActionButtonTemplate")
  if not okBtn or not btn then return end
  self.castButton = btn
  if btn.RegisterForClicks then pcall(btn.RegisterForClicks, btn, "AnyDown", "AnyUp") end
  if btn.SetAttribute then
    pcall(btn.SetAttribute, btn, "type", "spell")
    pcall(btn.SetAttribute, btn, "spell", self:GetFishingSpellName())
  end
  if WorldFrame and WorldFrame.HookScript then
    pcall(WorldFrame.HookScript, WorldFrame, "OnMouseDown", function(_, mouseButton)
      if mouseButton ~= "RightButton" then return end
      local db = SPP.Fishing:EnsureDB()
      if not db.doubleClickCast then return end
      if InCombatLockdown and InCombatLockdown() then return end
      if not SPP.Fishing:GetEquippedPole() then return end
      if IsMounted and IsMounted() then return end
      if UnitChannelInfo and UnitChannelInfo("player") then return end
      local now = GetTime and GetTime() or currentTime()
      if SPP.Fishing.lastRightClick and (now - SPP.Fishing.lastRightClick) <= 0.40 then
        SPP.Fishing.lastRightClick = 0
        if SetOverrideBindingClick then
          pcall(SetOverrideBindingClick, btn, true, "BUTTON2", "ColeFishingCastBtn")
          SPP.Fishing.doubleClickArmed = true
          if C_Timer and C_Timer.After then
            C_Timer.After(0.05, function() SPP.Fishing:ClearDoubleClickBinding() end)
          end
        end
      else
        SPP.Fishing.lastRightClick = now
      end
    end)
  end
end

-- Compact Floating Fishing Bar (Mastercraft Angler style)
function SPP.Fishing:CreateBar()
  if self.bar or not CreateFrame then return self.bar end
  local bar = CreateFrame("Frame", "ColeProfessionPlannerFishingBar", UIParent,
    BackdropTemplateMixin and "BackdropTemplate" or nil)
  self.bar = bar
  bar:SetSize(392, 68)
  local db = self:EnsureDB()
  if db.barPos and db.barPos.point then
    bar:SetPoint(db.barPos.point, UIParent, db.barPos.point, db.barPos.x or 0, db.barPos.y or -180)
  else
    bar:SetPoint("TOP", UIParent, "TOP", 0, -140)
  end
  if bar.SetMovable then bar:SetMovable(true) end
  if bar.EnableMouse then bar:EnableMouse(true) end
  if bar.SetClampedToScreen then bar:SetClampedToScreen(true) end
  if bar.RegisterForDrag then bar:RegisterForDrag("LeftButton") end
  if bar.SetScript then
    bar:SetScript("OnDragStart", function(f) if f.StartMoving then f:StartMoving() end end)
    bar:SetScript("OnDragStop", function(f)
      if f.StopMovingOrSizing then f:StopMovingOrSizing() end
      if f.GetPoint then
        local pt, _, _, x, y = f:GetPoint()
        local d = SPP.Fishing:EnsureDB()
        d.barPos = { point = pt or "TOP", x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) }
      end
    end)
  end
  if bar.SetBackdrop then
    bar:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      edgeSize = 14,
      insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    bar:SetBackdropColor(0.13, 0.08, 0.045, 0.96)
    bar:SetBackdropBorderColor(0.55, 0.45, 0.22, 1)
  end

  -- 1) Secure Cast Button
  local okCast, castBtn = pcall(CreateFrame, "Button", "ColeFishingBarCastBtn", bar, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  if not okCast or not castBtn then
    castBtn = CreateFrame("Button", "ColeFishingBarCastBtn", bar, "UIPanelButtonTemplate")
  end
  castBtn:SetSize(64, 24)
  castBtn:SetPoint("TOPLEFT", 10, -10)
  castBtn:SetText(T("Cast"))
  if castBtn.SetAttribute then
    pcall(castBtn.SetAttribute, castBtn, "type", "spell")
    pcall(castBtn.SetAttribute, castBtn, "spell", self:GetFishingSpellName())
  end
  bar.castBtn = castBtn

  -- 2) Secure Apply Best Lure Button
  local okLure, lureBtn = pcall(CreateFrame, "Button", "ColeFishingBarLureBtn", bar, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  if not okLure or not lureBtn then
    lureBtn = CreateFrame("Button", "ColeFishingBarLureBtn", bar, "UIPanelButtonTemplate")
  end
  lureBtn:SetSize(74, 24)
  lureBtn:SetPoint("LEFT", castBtn, "RIGHT", 4, 0)
  lureBtn:SetText(T("Lure"))
  if lureBtn.SetAttribute then
    pcall(lureBtn.SetAttribute, lureBtn, "type", "macro")
  end
  bar.lureBtn = lureBtn

  -- 3) Swap Gear Button
  local gearBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  gearBtn:SetSize(62, 24)
  gearBtn:SetPoint("LEFT", lureBtn, "RIGHT", 4, 0)
  gearBtn:SetText(T("Gear"))
  gearBtn:SetScript("OnClick", function()
    local _, msg = SPP.Fishing:SwapGear()
    if msg then print("|cff75c94fCole:|r " .. msg) end
  end)
  bar.gearBtn = gearBtn

  -- 4) Spacebar One-Key Cast Toggle
  local spaceBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  spaceBtn:SetSize(58, 24)
  spaceBtn:SetPoint("LEFT", gearBtn, "RIGHT", 4, 0)
  spaceBtn:SetText(T("Space"))
  spaceBtn:SetScript("OnClick", function()
    local _, msg = SPP.Fishing:ToggleSpaceCast()
    if msg then print("|cff75c94fCole:|r " .. msg) end
  end)
  spaceBtn:SetScript("OnEnter", function(ctrl)
    GameTooltip:SetOwner(ctrl, "ANCHOR_TOP")
    local d = SPP.Fishing:EnsureDB()
    GameTooltip:SetText(T("One-Key Fishing (%s)", d.castKey or "SPACE"), 1, 1, 1)
    GameTooltip:AddLine(T("Press %s while a fishing pole is equipped to cast Fishing, and press again on splash to reel in. Automatically restores normal Jump when unequipping pole, mounting, or entering combat.", d.castKey or "SPACE"), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  spaceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  bar.spaceBtn = spaceBtn

  -- 5) Sound Boost Toggle
  local soundBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  soundBtn:SetSize(58, 24)
  soundBtn:SetPoint("LEFT", spaceBtn, "RIGHT", 4, 0)
  soundBtn:SetText(T("Sound"))
  soundBtn:SetScript("OnClick", function()
    local _, msg = SPP.Fishing:ToggleSoundBoost()
    if msg then print("|cff75c94fCole:|r " .. msg) end
  end)
  bar.soundBtn = soundBtn

  -- 6) Open Fishing Tab Button
  local hubBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  hubBtn:SetSize(38, 24)
  hubBtn:SetPoint("LEFT", soundBtn, "RIGHT", 4, 0)
  hubBtn:SetText(T("Log"))
  hubBtn:SetScript("OnClick", function()
    if SPP.UI and SPP.UI.Show then
      SPP.UI:Show()
      SPP.UI:SetMode("fishing")
    end
  end)
  bar.hubBtn = hubBtn

  -- Bottom live status strip
  local status = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  status:SetPoint("BOTTOMLEFT", 12, 10)
  status:SetPoint("BOTTOMRIGHT", -12, 10)
  status:SetJustifyH("LEFT")
  bar.status = status

  bar:Hide()
  self:UpdateBar()
  return bar
end

function SPP.Fishing:UpdateBar()
  if not self.bar then return end
  local bar = self.bar
  local skill = self:GetSkillInfo()
  local pole = self:GetEquippedPole()
  local hasLure, lureLeft = self:GetActiveLureInfo()
  local bestLure = self:FindBestLureInBags(skill.base)
  local stats = self:GetStats("session")

  if bar.castBtn then bar.castBtn:SetText(T("Cast")) end
  if bar.lureBtn then
    if hasLure and lureLeft > 0 then
      local mins = math.max(1, math.ceil(lureLeft / 60))
      bar.lureBtn:SetText(T("Lure %dm", mins))
    elseif bestLure then
      bar.lureBtn:SetText(string.format("+%d (%d)", bestLure.lure.bonus, bestLure.count))
    else
      bar.lureBtn:SetText(T("No lure"))
    end
    if bar.lureBtn.SetAttribute and not (InCombatLockdown and InCombatLockdown()) then
      if bestLure then
        pcall(bar.lureBtn.SetAttribute, bar.lureBtn, "macrotext",
          string.format("/use item:%d\n/use 16", bestLure.lure.itemId))
      else
        pcall(bar.lureBtn.SetAttribute, bar.lureBtn, "macrotext", "")
      end
    end
  end
  if bar.gearBtn then
    bar.gearBtn:SetText(pole and T("Combat") or T("Pole"))
  end
  if bar.spaceBtn then
    local db = self:EnsureDB()
    local keyLabel = db.castKey == "SPACE" and T("Space") or (db.castKey or T("Space"))
    bar.spaceBtn:SetText(db.spaceCast and ("|cff40e659" .. keyLabel .. "|r") or keyLabel)
  end
  if bar.soundBtn then
    bar.soundBtn:SetText(self.soundBoosted and ("|cff40e659" .. T("SFX+") .. "|r") or T("Sound"))
  end
  if bar.hubBtn then bar.hubBtn:SetText(T("Log")) end

  if bar.status then
    local skillStr = skill.bonus > 0
      and string.format("%d|cff40e659+%d|r", skill.base, skill.bonus)
      or tostring(skill.base)
    local gphStr = stats.goldPerHour > 0 and (" (" .. formatCoins(stats.goldPerHour) .. "/" .. T("hr") .. ")") or ""
    bar.status:SetText(T("Skill %s  •  %d catches  •  %s%s",
      skillStr, stats.totalCatches, formatCoins(stats.totalValue), gphStr))
  end
end

function SPP.Fishing:SetBarShown(shown)
  local db = self:EnsureDB()
  db.barShown = shown == true
  if shown then
    self:CreateBar()
    if self.bar then
      self:UpdateBar()
      self.bar:Show()
    end
  elseif self.bar then
    self.bar:Hide()
  end
  return db.barShown
end

function SPP.Fishing:ToggleBar()
  local isShown = self.bar and self.bar.IsShown and self.bar:IsShown()
  return self:SetBarShown(not isShown)
end

function SPP.Fishing:Initialize()
  if self.initialized then return end
  self.initialized = true
  self:EnsureDB()
  self:GetSession()
  self:InstallDoubleClickCast()
  if CreateFrame then
    local frame = CreateFrame("Frame")
    self.eventFrame = frame
    local events = {
      "UNIT_SPELLCAST_CHANNEL_START",
      "UNIT_SPELLCAST_CHANNEL_STOP",
      "LOOT_READY",
      "LOOT_OPENED",
      "LOOT_CLOSED",
      "PLAYER_EQUIPMENT_CHANGED",
      "PLAYER_MOUNT_DISPLAY_CHANGED",
      "PLAYER_ENTERING_WORLD",
      "BAG_UPDATE_DELAYED",
      "SKILL_LINES_CHANGED",
      "PLAYER_REGEN_DISABLED",
      "PLAYER_REGEN_ENABLED",
      "PLAYER_LOGOUT"
    }
    for _, ev in ipairs(events) do
      if frame.RegisterEvent then pcall(frame.RegisterEvent, frame, ev) end
    end
    if frame.SetScript then
      frame:SetScript("OnEvent", function(_, event, a1, a2, a3)
        SPP.Fishing:HandleEvent(event, a1, a2, a3)
      end)
    end
  end
  local db = self:EnsureDB()
  self:RefreshKeyBinding()
  if db.barShown or (db.autoShowBar and self:GetEquippedPole()) then
    self:SetBarShown(true)
  end
end

-- Embedded Fishing Tab Panel inside Cole Profession Planner main frame
local function formatElapsed(seconds)
  seconds = math.max(0, math.floor(tonumber(seconds) or 0))
  if seconds < 60 then return tostring(seconds) .. T("s") end
  local mins = math.floor(seconds / 60)
  local secs = seconds % 60
  if mins < 60 then return string.format("%d%s %d%s", mins, T("m"), secs, T("s")) end
  local hrs = math.floor(mins / 60)
  mins = mins % 60
  return string.format("%d%s %d%s", hrs, T("h"), mins, T("m"))
end

function SPP.Fishing:CreateTabPanel(parent, ui)
  if self.tabPanel then return self.tabPanel end
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetPoint("TOPLEFT", 18, -90)
  panel:SetPoint("BOTTOMRIGHT", -18, 16)
  panel:Hide()
  self.tabPanel = panel
  self.uiHelpers = ui
  self.subMode = self.subMode or "session"
  self.listOffset = 0

  local createCard = ui.createCard
  local createStatPill = ui.createStatPill
  local button = ui.button
  local label = ui.label
  local constrain = ui.constrainFontString

  -- Left Card: Controls, Skill, Pole/Lure Status & Options
  local leftCard = createCard(panel, T("Angler Controls"))
  leftCard:SetPoint("TOPLEFT", 0, 0)
  leftCard:SetPoint("BOTTOMLEFT", 0, 0)
  leftCard:SetWidth(244)
  self.leftCard = leftCard

  self.skillTitle = label(leftCard, T("Fishing Skill"), "GameFontNormalSmall")
  self.skillTitle:SetPoint("TOPLEFT", 12, -34)
  self.skillValue = label(leftCard, "", "GameFontNormalLarge")
  self.skillValue:SetPoint("TOPLEFT", 12, -50)
  self.skillValue:SetWidth(220)
  self.skillValue:SetJustifyH("LEFT")

  self.gearStatus = label(leftCard, "", "GameFontHighlightSmall")
  self.gearStatus:SetPoint("TOPLEFT", 12, -76)
  self.gearStatus:SetWidth(220)
  self.gearStatus:SetJustifyH("LEFT")

  self.lureStatus = label(leftCard, "", "GameFontDisableSmall")
  self.lureStatus:SetPoint("TOPLEFT", 12, -104)
  self.lureStatus:SetWidth(220)
  self.lureStatus:SetJustifyH("LEFT")

  self.toggleBarBtn = button(leftCard, T("Show Fishing Bar"), 220, 24)
  self.toggleBarBtn:SetPoint("TOPLEFT", 12, -134)
  self.toggleBarBtn:SetScript("OnClick", function()
    SPP.Fishing:ToggleBar()
    SPP.Fishing:RefreshTabPanel()
  end)

  self.swapGearBtn = button(leftCard, T("Swap Fishing Gear"), 220, 24)
  self.swapGearBtn:SetPoint("TOPLEFT", 12, -163)
  self.swapGearBtn:SetScript("OnClick", function()
    local ok, msg = SPP.Fishing:SwapGear()
    if self.actionStatus then
      self.actionStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.4, ok and 0.45 or 0.25)
      self.actionStatus:SetText(msg or "")
    end
    SPP.Fishing:RefreshTabPanel()
  end)

  self.soundBoostBtn = button(leftCard, T("Boost Splash Sound"), 220, 24)
  self.soundBoostBtn:SetPoint("TOPLEFT", 12, -192)
  self.soundBoostBtn:SetScript("OnClick", function()
    local on, msg = SPP.Fishing:ToggleSoundBoost()
    if self.actionStatus then
      self.actionStatus:SetTextColor(on and 0.45 or 0.85, on and 1 or 0.85, on and 0.45 or 0.85)
      self.actionStatus:SetText(msg or "")
    end
    SPP.Fishing:RefreshTabPanel()
  end)

  self.resetSessionBtn = button(leftCard, T("Reset Session"), 220, 24)
  self.resetSessionBtn:SetPoint("TOPLEFT", 12, -221)
  self.resetSessionBtn:SetScript("OnClick", function()
    SPP.Fishing:ResetSession()
    if self.actionStatus then
      self.actionStatus:SetTextColor(0.7, 0.9, 1)
      self.actionStatus:SetText(T("Fishing session reset."))
    end
  end)

  local db = self:EnsureDB()
  local function makeCheck(y, checked, textKey, tipKey, onClick)
    local cb = CreateFrame("CheckButton", nil, leftCard, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb:SetPoint("TOPLEFT", 10, y)
    cb:SetChecked(checked == true)
    local lbl = label(leftCard, T(textKey))
    lbl:SetPoint("LEFT", cb, "RIGHT", 3, 0)
    lbl:SetWidth(190)
    lbl:SetJustifyH("LEFT")
    cb:SetScript("OnClick", function(ctrl)
      onClick(ctrl:GetChecked() == true)
      SPP.Fishing:RefreshTabPanel()
    end)
    cb:SetScript("OnEnter", function(ctrl)
      GameTooltip:SetOwner(ctrl, "ANCHOR_RIGHT")
      GameTooltip:SetText(T(textKey))
      GameTooltip:AddLine(T(tipKey), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return cb, lbl
  end

  self.spaceCastCb, self.spaceCastLabel = makeCheck(
    -254, db.spaceCast, "Spacebar cast & reel",
    "Press Space (or custom key via /cole fishkey) while a fishing pole is equipped to cast Fishing and reel in on splash. Restores normal Jump automatically when unequipping pole, mounting, or entering combat.",
    function(v) SPP.Fishing:SetSpaceCast(v) end
  )
  self.doubleClickCb, self.doubleClickLabel = makeCheck(
    -276, db.doubleClickCast, "Double right-click cast",
    "Double right-click anywhere in the world while a fishing pole is equipped to cast Fishing (out of combat).",
    function(v) SPP.Fishing:EnsureDB().doubleClickCast = v end
  )
  self.autoBarCb, self.autoBarLabel = makeCheck(
    -298, db.autoShowBar, "Auto-show bar with pole",
    "Automatically shows the compact Fishing Bar whenever you equip a fishing pole.",
    function(v) SPP.Fishing:EnsureDB().autoShowBar = v end
  )
  self.autoSoundCb, self.autoSoundLabel = makeCheck(
    -320, db.autoBoostSound, "Auto-boost sound with pole",
    "Automatically boosts splash SFX and lowers music/ambience while a fishing pole is equipped, restoring exact volumes afterwards.",
    function(v) SPP.Fishing:EnsureDB().autoBoostSound = v end
  )

  self.cookingBridgeBtn = button(leftCard, T("Open Cooking Planner"), 220, 24)
  self.cookingBridgeBtn:SetPoint("TOPLEFT", 12, -354)
  self.cookingBridgeBtn:SetScript("OnClick", function()
    if SPP.UI and SPP.UI.CalculateRouteForProfession then
      local profs = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions() or {}
      local cook = profs.cooking
      SPP.UI:CalculateRouteForProfession("cooking", cook and cook.rank or 1, cook and cook.maxRank or nil)
    end
  end)

  self.actionStatus = label(leftCard, "", "GameFontDisableSmall")
  self.actionStatus:SetPoint("TOPLEFT", 12, -386)
  self.actionStatus:SetWidth(220)
  self.actionStatus:SetJustifyH("LEFT")

  -- Right Card: Poles, Lures & Skill Milestones
  local rightCard = createCard(panel, T("Gear, Lures & Milestones"))
  rightCard:SetPoint("TOPRIGHT", 0, 0)
  rightCard:SetPoint("BOTTOMRIGHT", 0, 0)
  rightCard:SetWidth(294)
  self.rightCard = rightCard

  self.gearInfoBody = label(rightCard, "", "GameFontHighlightSmall")
  self.gearInfoBody:SetPoint("TOPLEFT", 12, -36)
  self.gearInfoBody:SetPoint("BOTTOMRIGHT", -12, 12)
  self.gearInfoBody:SetJustifyH("LEFT")
  if self.gearInfoBody.SetJustifyV then self.gearInfoBody:SetJustifyV("TOP") end

  -- Center Card: KPI Strip + Sub-tabs + Scrollable Catches / Zones Table
  local centerCard = createCard(panel, T("Angler Hub"))
  centerCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
  centerCard:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMLEFT", -10, 0)
  self.centerCard = centerCard

  self.kpiValue = createStatPill(centerCard, T("Session Value"))
  self.kpiValue:SetPoint("TOPLEFT", 8, -36)
  self.kpiValue:SetWidth(164)
  self.kpiGph = createStatPill(centerCard, T("Gold / Hour"))
  self.kpiGph:SetPoint("LEFT", self.kpiValue, "RIGHT", 6, 0)
  self.kpiGph:SetWidth(156)
  self.kpiCatches = createStatPill(centerCard, T("Catches & Time"))
  self.kpiCatches:SetPoint("LEFT", self.kpiGph, "RIGHT", 6, 0)
  self.kpiCatches:SetPoint("TOPRIGHT", -8, -36)

  self.subSessionBtn = button(centerCard, T("Session"), 92, 22)
  self.subSessionBtn:SetPoint("TOPLEFT", 10, -82)
  self.subLifetimeBtn = button(centerCard, T("Lifetime"), 96, 22)
  self.subLifetimeBtn:SetPoint("LEFT", self.subSessionBtn, "RIGHT", 4, 0)
  self.subZonesBtn = button(centerCard, T("Zones & Fish"), 114, 22)
  self.subZonesBtn:SetPoint("LEFT", self.subLifetimeBtn, "RIGHT", 4, 0)

  self.subSessionBtn:SetScript("OnClick", function()
    SPP.Fishing.subMode = "session"
    SPP.Fishing.listOffset = 0
    SPP.Fishing:RefreshTabPanel()
  end)
  self.subLifetimeBtn:SetScript("OnClick", function()
    SPP.Fishing.subMode = "lifetime"
    SPP.Fishing.listOffset = 0
    SPP.Fishing:RefreshTabPanel()
  end)
  self.subZonesBtn:SetScript("OnClick", function()
    SPP.Fishing.subMode = "zones"
    SPP.Fishing.listOffset = 0
    SPP.Fishing:RefreshTabPanel()
  end)

  local searchBox = CreateFrame("EditBox", nil, centerCard, "InputBoxTemplate")
  searchBox:SetSize(166, 20)
  searchBox:SetPoint("TOPRIGHT", -12, -83)
  searchBox:SetAutoFocus(false)
  searchBox:SetScript("OnTextChanged", function()
    SPP.Fishing.listOffset = 0
    SPP.Fishing:RefreshTabPanel()
  end)
  searchBox:SetScript("OnEscapePressed", function(ctrl) ctrl:ClearFocus() end)
  self.zoneSearch = searchBox

  self.colLeftHeader = label(centerCard, T("Item"), "GameFontNormalSmall")
  self.colLeftHeader:SetPoint("TOPLEFT", 14, -110)
  self.colMidHeader = label(centerCard, T("Qty"), "GameFontNormalSmall")
  self.colMidHeader:SetPoint("TOPRIGHT", -168, -110)
  self.colRightHeader = label(centerCard, T("Value"), "GameFontNormalSmall")
  self.colRightHeader:SetPoint("TOPRIGHT", -16, -110)

  self.listRows = {}
  local visibleRows = 9
  for i = 1, visibleRows do
    local row = CreateFrame("Button", nil, centerCard)
    row:SetHeight(40)
    row:SetPoint("TOPLEFT", 8, -128 - ((i - 1) * 44))
    row:SetPoint("TOPRIGHT", -8, -128 - ((i - 1) * 44))
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    if i % 2 == 0 then
      row.bg:SetVertexColor(0.26, 0.17, 0.115, 0.62)
    else
      row.bg:SetVertexColor(0.17, 0.11, 0.07, 0.62)
    end
    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetWidth(3)
    row.accent:SetPoint("TOPLEFT", 0, -2)
    row.accent:SetPoint("BOTTOMLEFT", 0, 2)
    row.accent:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.accent:SetVertexColor(0.97, 0.65, 0.25, 0.9)

    row.title = label(row, "")
    row.title:SetPoint("TOPLEFT", 10, -4)
    row.title:SetPoint("TOPRIGHT", -190, -4)
    row.title:SetJustifyH("LEFT")
    constrain(row.title, 14, 1, false)

    row.sub = label(row, "", "GameFontDisableSmall")
    row.sub:SetPoint("TOPLEFT", 10, -21)
    row.sub:SetPoint("TOPRIGHT", -190, -21)
    row.sub:SetJustifyH("LEFT")
    constrain(row.sub, 14, 1, false)

    row.mid = label(row, "")
    row.mid:SetPoint("RIGHT", -114, 0)
    row.mid:SetWidth(72)
    row.mid:SetJustifyH("RIGHT")

    row.right = label(row, "")
    row.right:SetPoint("RIGHT", -8, 0)
    row.right:SetWidth(104)
    row.right:SetJustifyH("RIGHT")

    row:SetScript("OnEnter", function(btn)
      if not btn.entry then return end
      GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
      if btn.entryKind == "zone" then
        local e = btn.entry
        local z = e.zone
        GameTooltip:SetText(z.name, 1, 0.85, 0.25)
        GameTooltip:AddDoubleLine(T("Skill required"), string.format("%d (%s: %d)", z.minSkill, T("no getaway"), z.noMissSkill), 0.7, 0.8, 1, 1, 1, 1)
        if z.note then GameTooltip:AddLine(T(z.note), 0.9, 0.9, 0.9, true) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("Key fish & current prices"), 1, 0.82, 0)
        for _, f in ipairs(e.fish or {}) do
          local cookTag = f.cookingCount > 0 and (" [" .. T("Cooking") .. "]") or ""
          local priceStr = f.price > 0 and formatCoins(f.price) or T("No AH price")
          GameTooltip:AddDoubleLine(f.name .. cookTag, priceStr, 1, 1, 1, 1, 0.92, 0.6)
        end
        if z.mapId and z.x and z.y then
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine(T("Click to set map / TomTom waypoint (%.1f, %.1f).", z.x, z.y), 0.45, 1, 0.45, true)
        end
      else
        local e = btn.entry
        SPP.UI:BeginPreview(btn, nil, e.itemId)
        GameTooltip:AddDoubleLine(T("Caught"), "x" .. tostring(e.count) .. string.format(" (%.1f%%)", e.pct or 0), 0.7, 0.8, 1, 1, 1, 1)
        if e.unitPrice and e.unitPrice > 0 then
          GameTooltip:AddDoubleLine(T("Unit value"), formatCoins(e.unitPrice), 0.7, 0.8, 1, 1, 1, 1)
          GameTooltip:AddDoubleLine(T("Total value"), formatCoins(e.totalValue), 0.7, 0.8, 1, 1, 0.92, 0.55)
        end
        local cookRecipes = SPP.Fishing:GetCookingRecipesForFish(e.itemId)
        if #cookRecipes > 0 then
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine(T("Used in Cooking recipes:"), 1, 0.82, 0)
          for _, rec in ipairs(cookRecipes) do
            local rName = SPP.Data:GetRecipeName(rec)
            local prof = SPP.Price and SPP.Price.GetRecipeProfit and SPP.Price:GetRecipeProfit(rec) or nil
            local pText = prof and ((prof >= 0 and "+" or "-") .. formatCoins(math.abs(prof))) or ""
            GameTooltip:AddDoubleLine(rName, pText, 0.85, 0.95, 1, prof and prof >= 0 and 0.35 or 1, prof and prof >= 0 and 1 or 0.35, 0.35)
          end
        end
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(owner) SPP.UI:HidePreview(owner) end)
    row:SetScript("OnHide", function(owner) SPP.UI:HidePreview(owner) end)
    row:SetScript("OnClick", function(btn)
      if btn.entryKind == "zone" and btn.entry and btn.entry.zone and SPP.Map and SPP.Map.OpenSource then
        local z = btn.entry.zone
        if z.mapId and z.x and z.y then
          local synthSource = {
            [SPP.S.TYPE] = 8,
            [SPP.S.NAME] = z.name,
            [SPP.S.NPC_NAME] = z.name,
            [SPP.S.LOCATION] = z.name,
            [SPP.S.MAP_ID] = z.mapId,
            [SPP.S.X] = z.x,
            [SPP.S.Y] = z.y
          }
          local _, msg = SPP.Map:OpenSource(synthSource)
          if msg then print("|cff75c94fCole:|r " .. msg) end
        end
      end
    end)
    row:Hide()
    table.insert(self.listRows, row)
  end

  self.emptyLabel = label(centerCard, "", "GameFontDisableSmall")
  self.emptyLabel:SetPoint("CENTER", centerCard, "CENTER", 0, -20)
  self.emptyLabel:SetWidth(420)
  self.emptyLabel:SetJustifyH("CENTER")

  centerCard:EnableMouseWheel(true)
  centerCard:SetScript("OnMouseWheel", function(_, delta)
    local maxOffset = math.max(0, (SPP.Fishing.lastTotalRows or 0) - #SPP.Fishing.listRows)
    SPP.Fishing.listOffset = math.max(0, math.min(maxOffset, (SPP.Fishing.listOffset or 0) - delta))
    SPP.Fishing:RefreshTabPanel()
  end)

  self:RefreshTabPanel()
  return panel
end

function SPP.Fishing:ApplyLocale()
  if not self.tabPanel then return end
  if self.leftCard and self.leftCard.headerTitle then self.leftCard.headerTitle:SetText(T("Angler Controls")) end
  if self.rightCard and self.rightCard.headerTitle then self.rightCard.headerTitle:SetText(T("Gear, Lures & Milestones")) end
  if self.centerCard and self.centerCard.headerTitle then self.centerCard.headerTitle:SetText(T("Angler Hub")) end
  if self.skillTitle then self.skillTitle:SetText(T("Fishing Skill")) end
  if self.spaceCastLabel then self.spaceCastLabel:SetText(T("Spacebar cast & reel")) end
  if self.doubleClickLabel then self.doubleClickLabel:SetText(T("Double right-click cast")) end
  if self.autoBarLabel then self.autoBarLabel:SetText(T("Auto-show bar with pole")) end
  if self.autoSoundLabel then self.autoSoundLabel:SetText(T("Auto-boost sound with pole")) end
  if self.cookingBridgeBtn then self.cookingBridgeBtn:SetText(T("Open Cooking Planner")) end
  if self.resetSessionBtn then self.resetSessionBtn:SetText(T("Reset Session")) end
  if self.subSessionBtn then self.subSessionBtn:SetText(T("Session")) end
  if self.subLifetimeBtn then self.subLifetimeBtn:SetText(T("Lifetime")) end
  if self.subZonesBtn then self.subZonesBtn:SetText(T("Zones & Fish")) end
  if self.kpiValue and self.kpiValue.label then self.kpiValue.label:SetText(T("Session Value")) end
  if self.kpiGph and self.kpiGph.label then self.kpiGph.label:SetText(T("Gold / Hour")) end
  if self.kpiCatches and self.kpiCatches.label then self.kpiCatches.label:SetText(T("Catches & Time")) end
  self:UpdateBar()
  self:RefreshTabPanel()
end

function SPP.Fishing:RefreshTabPanel()
  if not self.tabPanel then return end
  local skill = self:GetSkillInfo()
  local pole = self:GetEquippedPole()
  local hasLure, lureLeft = self:GetActiveLureInfo()
  local bestLure = self:FindBestLureInBags(skill.base)
  local barShown = self.bar and self.bar.IsShown and self.bar:IsShown()

  if self.skillValue then
    if skill.learned then
      local bonusStr = skill.bonus > 0 and string.format(" |cff40e659(+%d)|r", skill.bonus) or ""
      self.skillValue:SetText(string.format("|cffffd200%d|r / %d%s", skill.base, skill.maxRank, bonusStr))
    else
      self.skillValue:SetText("|cff999999" .. T("Not learned") .. "|r")
    end
  end
  if self.gearStatus then
    if pole then
      local pName = SPP.Data and SPP.Data:GetItemName(pole.itemId) or pole.name
      self.gearStatus:SetText(T("Pole: |cff40e659%s (+%d)|r", pName, pole.bonus or 0))
    else
      local bagPole = self:FindBestPoleInBags(skill.base)
      if bagPole then
        local pName = SPP.Data and SPP.Data:GetItemName(bagPole.pole.itemId) or bagPole.pole.name
        self.gearStatus:SetText(T("In bags: |cffffd200%s (+%d)|r", pName, bagPole.pole.bonus or 0))
      else
        self.gearStatus:SetText("|cff999999" .. T("No fishing pole equipped or in bags") .. "|r")
      end
    end
  end
  if self.lureStatus then
    if hasLure and lureLeft > 0 then
      self.lureStatus:SetText(T("Active lure: |cff40e659%s left|r", formatElapsed(lureLeft)))
    elseif bestLure then
      local lName = SPP.Data and SPP.Data:GetItemName(bestLure.lure.itemId) or bestLure.lure.name
      self.lureStatus:SetText(T("Best lure: |cffffffff%s (+%d, x%d)|r", lName, bestLure.lure.bonus, bestLure.count))
    else
      self.lureStatus:SetText(T("No lures in bags"))
    end
  end
  if self.toggleBarBtn then
    self.toggleBarBtn:SetText(barShown and T("Hide Fishing Bar") or T("Show Fishing Bar"))
  end
  if self.swapGearBtn then
    self.swapGearBtn:SetText(pole and T("Restore Combat Gear") or T("Equip Fishing Gear"))
  end
  if self.soundBoostBtn then
    self.soundBoostBtn:SetText(self.soundBoosted and T("Splash Sound: ON") or T("Boost Splash Sound"))
  end
  if self.spaceCastCb then
    self.spaceCastCb:SetChecked(self:EnsureDB().spaceCast == true)
  end

  local scope = self.subMode == "lifetime" and "lifetime" or "session"
  local stats = self:GetStats(scope)
  if self.kpiValue and self.kpiValue.label then
    self.kpiValue.label:SetText(scope == "lifetime" and T("Lifetime Value") or T("Session Value"))
    self.kpiValue.value:SetText(stats.totalValue > 0 and formatCoins(stats.totalValue) or "|cff888888—|r")
  end
  if self.kpiGph and self.kpiGph.value then
    self.kpiGph.value:SetText(stats.goldPerHour > 0 and (formatCoins(stats.goldPerHour) .. "/" .. T("hr")) or "|cff888888—|r")
  end
  if self.kpiCatches and self.kpiCatches.value then
    local timePart = stats.elapsedSeconds > 0 and ("  •  " .. formatElapsed(stats.elapsedSeconds)) or ""
    self.kpiCatches.value:SetText(T("%d catches%s", stats.totalCatches, timePart))
  end

  local subButtons = { session = self.subSessionBtn, lifetime = self.subLifetimeBtn, zones = self.subZonesBtn }
  for k, b in pairs(subButtons) do
    if b and b.LockHighlight then
      if k == self.subMode then b:LockHighlight() else b:UnlockHighlight() end
    end
  end
  if self.zoneSearch then
    self.zoneSearch:SetShown(self.subMode == "zones")
  end

  if self.subMode == "zones" then
    if self.colLeftHeader then self.colLeftHeader:SetText(T("Zone & Key Fish")) end
    if self.colMidHeader then self.colMidHeader:SetText(T("Skill")) end
    if self.colRightHeader then self.colRightHeader:SetText(T("Top Fish AH")) end
    local q = self.zoneSearch and self.zoneSearch:GetText() or ""
    local zones = self:GetAvailableZones(nil, q)
    self.lastTotalRows = #zones
    self.emptyLabel:SetText(#zones == 0 and T("No fishing zones match your filter.") or "")
    for i, row in ipairs(self.listRows) do
      local entry = zones[(self.listOffset or 0) + i]
      if not entry then
        row:Hide()
      else
        row.entry = entry
        row.entryKind = "zone"
        local z = entry.zone
        row.title:SetText(z.name)
        local fishNames = {}
        for j = 1, math.min(3, #(entry.fish or {})) do
          table.insert(fishNames, entry.fish[j].name)
        end
        row.sub:SetText(table.concat(fishNames, ", "))
        row.mid:SetText(string.format("%d-%d", z.minSkill, z.noMissSkill))
        if entry.status == "green" then
          row.accent:SetVertexColor(0.25, 0.9, 0.35, 0.95)
          row.mid:SetTextColor(0.35, 1, 0.45)
        elseif entry.status == "yellow" then
          row.accent:SetVertexColor(1, 0.85, 0.2, 0.95)
          row.mid:SetTextColor(1, 0.9, 0.3)
        else
          row.accent:SetVertexColor(1, 0.35, 0.25, 0.95)
          row.mid:SetTextColor(1, 0.45, 0.35)
        end
        row.right:SetText(entry.bestFishPrice > 0 and formatCoins(entry.bestFishPrice) or "|cff888888—|r")
        row:Show()
      end
    end
  else
    if self.colLeftHeader then self.colLeftHeader:SetText(T("Caught Item")) end
    if self.colMidHeader then self.colMidHeader:SetText(T("Count")) end
    if self.colRightHeader then self.colRightHeader:SetText(T("Total Value")) end
    local rows = stats.rows or {}
    self.lastTotalRows = #rows
    if #rows == 0 then
      self.emptyLabel:SetText(T("No catches logged yet. Cast your line — every catch is tracked and valued automatically using Auctionator / Cole AH prices."))
    else
      self.emptyLabel:SetText("")
    end
    for i, row in ipairs(self.listRows) do
      local entry = rows[(self.listOffset or 0) + i]
      if not entry then
        row:Hide()
      else
        row.entry = entry
        row.entryKind = "catch"
        row.accent:SetVertexColor(0.97, 0.65, 0.25, 0.9)
        row.title:SetText(entry.name)
        local unitStr = entry.unitPrice > 0 and formatCoins(entry.unitPrice) or T("No price")
        row.sub:SetText(string.format("%s  •  %.1f%%", unitStr, entry.pct or 0))
        row.mid:SetTextColor(1, 1, 1)
        row.mid:SetText("x" .. tostring(entry.count))
        row.right:SetText(entry.totalValue > 0 and formatCoins(entry.totalValue) or "|cff888888—|r")
        row:Show()
      end
    end
  end

  -- Right panel summary: Lures in bags + Poles + Milestones
  if self.gearInfoBody then
    local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or {}
    local maxExp = client.isForever and 1 or (client.expansion or 2)
    local lines = {}
    table.insert(lines, "|cffffd200" .. T("Lures in Bags") .. "|r")
    local lures = self:FindAvailableLures(skill.base)
    if #lures == 0 then
      table.insert(lines, "|cff999999" .. T("None — buy Bright Baubles or Nightcrawlers from any Fishing vendor.") .. "|r")
    else
      for _, entry in ipairs(lures) do
        local lName = SPP.Data and SPP.Data:GetItemName(entry.lure.itemId) or entry.lure.name
        local color = entry.usable and "|cff40e659" or "|cffff6655"
        table.insert(lines, string.format("%s+%d|r %s x%d", color, entry.lure.bonus, lName, entry.count))
      end
    end
    table.insert(lines, "")
    table.insert(lines, "|cffffd200" .. T("Top Poles & Gear") .. "|r")
    local counts = scanBagItems()
    for _, p in ipairs(self.POLES) do
      if (p.expansion or 1) <= maxExp and p.bonus >= 5 then
        local owned = (pole and pole.itemId == p.itemId) or (counts[p.itemId] or 0) > 0
        local pName = SPP.Data and SPP.Data:GetItemName(p.itemId) or p.name
        local mark = owned and "|cff40e659•|r " or "|cff777777•|r "
        table.insert(lines, string.format("%s+%d %s", mark, p.bonus, pName))
      end
    end
    table.insert(lines, "")
    table.insert(lines, "|cffffd200" .. T("Skill Cap Milestones") .. "|r")
    for _, m in ipairs(self.MILESTONES) do
      if (m.expansion or 1) <= maxExp then
        local reached = skill.maxRank > m.cap
        local color = reached and "|cff40e659" or "|cffffd200"
        table.insert(lines, string.format("%s%d (%s)|r — %s", color, m.cap, T(m.tier), T(m.note)))
      end
    end
    self.gearInfoBody:SetText(table.concat(lines, "\n"))
  end
end

