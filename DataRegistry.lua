SPP = SPP or {}
SPP.Data = SPP.Data or {
  professions = {}, outputs = {}, conversions = {}, conversionOutputs = {},
  vendorRecipesByNpc = {}, recipeVendorPrices = {}, vendorRecipeItems = {},
  recipesByRecipeItem = {}, bySpellId = {}
}

SPP.R = {
  SPELL = 1, NAME = 2, EXPANSION = 3, PHASE = 4, PHASE_EXACT = 5,
  OUTPUT = 6, OUTPUT_QTY = 7, RECIPE_ITEM = 8, LEARN = 9,
  ORANGE = 10, YELLOW = 11, GREEN = 12, GRAY = 13,
  SOURCE = 14, REAGENTS = 15, PROFESSION = 16, MANDATORY = 17, REQUIRED = 18
}

SPP.S = {
  TYPE = 1, NPC_ID = 2, NAME = 3, NPC_NAME = 4, LOCATION = 5,
  MAP_ID = 6, X = 7, Y = 8, MIN_LEVEL = 9, MAX_LEVEL = 10,
  RANK = 11, EXPANSION = 12, PHASE = 13, EXTRA = 14, FACTION = 15
}

local SOURCE_TYPES = {
  [0] = "Learned by default", [1] = "Trainer", [2] = "Vendor", [3] = "Mob drop",
  [4] = "Quest", [5] = "Seasonal", [6] = "Reputation", [7] = "World drop",
  [8] = "Special", [9] = "Crafted", [10] = "Unknown"
}
local NPC_RANKS = { [0] = "Normal", [1] = "Elite", [2] = "Rare Elite", [3] = "Boss", [4] = "Rare" }
local REPUTATION_STANDINGS = { [1] = "Friendly", [2] = "Honored", [3] = "Revered", [4] = "Exalted" }

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local function getReputationStanding(value)
  if value == nil or value == "" then return T("Required standing") end
  local numericValue = tonumber(value)
  if numericValue and REPUTATION_STANDINGS[numericValue] then
    return T(REPUTATION_STANDINGS[numericValue])
  end
  local formatted = tostring(value):gsub("^%l", string.upper)
  return T(formatted)
end

function SPP.Data:RegisterProfession(profession, recipes)
  self.professions[profession] = recipes
  for _, recipe in ipairs(recipes) do
    recipe[SPP.R.PROFESSION] = profession
  end
end

function SPP.Data:Finalize()
  wipe(self.outputs)
  wipe(self.vendorRecipesByNpc)
  wipe(self.recipeVendorPrices)
  wipe(self.vendorRecipeItems)
  wipe(self.recipesByRecipeItem)
  self.bySpellId = self.bySpellId or {}
  wipe(self.bySpellId)
  for _, recipes in pairs(self.professions) do
    for _, recipe in ipairs(recipes) do
      local spellId = recipe[SPP.R.SPELL]
      if spellId then self.bySpellId[spellId] = recipe end
      local output = recipe[SPP.R.OUTPUT]
      if output then
        self.outputs[output] = self.outputs[output] or {}
        table.insert(self.outputs[output], recipe)
      end
      local recipeItem = recipe[SPP.R.RECIPE_ITEM]
      if recipeItem then
        self.recipesByRecipeItem[recipeItem] = self.recipesByRecipeItem[recipeItem] or {}
        table.insert(self.recipesByRecipeItem[recipeItem], recipe)
        for _, sourceId in ipairs(recipe[SPP.R.SOURCE] or {}) do
          local source = SPP_SOURCE_DATA and SPP_SOURCE_DATA[sourceId]
          if source and source[SPP.S.TYPE] == 2 and source[SPP.S.NPC_ID] then
            self.vendorRecipeItems[recipeItem] = true
            local npcId = source[SPP.S.NPC_ID]
            self.vendorRecipesByNpc[npcId] = self.vendorRecipesByNpc[npcId] or {}
            table.insert(self.vendorRecipesByNpc[npcId], recipe)
            local price = type(source[SPP.S.EXTRA]) == "string"
              and tonumber(source[SPP.S.EXTRA]:match("^limited:(%d+)$")) or nil
            if price and price > 0 then self.recipeVendorPrices[recipeItem] = price end
          end
        end
      end
    end
  end

  self.conversions = SPP_CONVERSIONS or {}
  wipe(self.conversionOutputs)
  for _, conversion in ipairs(self.conversions) do
    local inputs, outputs = conversion[5], conversion[6]
    for index = 1, #outputs, 2 do
      local itemId = outputs[index]
      self.conversionOutputs[itemId] = self.conversionOutputs[itemId] or {}
      table.insert(self.conversionOutputs[itemId], { conversion = conversion, reverse = false })
    end
    if conversion[4] == 1 then
      for index = 1, #inputs, 2 do
        local itemId = inputs[index]
        self.conversionOutputs[itemId] = self.conversionOutputs[itemId] or {}
        table.insert(self.conversionOutputs[itemId], { conversion = conversion, reverse = true })
      end
    end
  end
end

function SPP.Data:IsAvailable(expansion, phase, maxExpansion, maxPhase)
  return expansion < maxExpansion or (expansion == maxExpansion and phase <= maxPhase)
end

function SPP.Data:GetProfessionNames()
  local names = {}
  for profession in pairs(self.professions) do table.insert(names, profession) end
  table.sort(names)
  return names
end

function SPP.Data:GetItemName(itemId)
  local name
  if C_Item and C_Item.GetItemInfo then name = C_Item.GetItemInfo(itemId) end
  if not name and GetItemInfo then name = GetItemInfo(itemId) end
  if name then return name end
  local item = SPP_ITEM_DATA and SPP_ITEM_DATA[itemId]
  return item and item[1] or T("Item %s", tostring(itemId))
end

function SPP.Data:GetRecipeName(recipe)
  if not recipe then return "" end
  local spellId = recipe[SPP.R.SPELL]
  if spellId and GetLocale and GetLocale() ~= "enUS" and GetLocale() ~= "enGB" then
    local localized
    if C_Spell and C_Spell.GetSpellName then
      local ok, val = pcall(C_Spell.GetSpellName, spellId)
      if ok and type(val) == "string" and val ~= "" then localized = val end
    elseif GetSpellInfo then
      local ok, val = pcall(GetSpellInfo, spellId)
      if ok and type(val) == "string" and val ~= "" then localized = val end
    end
    if localized then return localized end
  end
  return recipe[SPP.R.NAME] or ""
end

function SPP.Data:GetAvailableSources(recipe, maxExpansion, maxPhase)
  local result = {}
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  for _, sourceId in ipairs(recipe[SPP.R.SOURCE] or {}) do
    local source = SPP_SOURCE_DATA and SPP_SOURCE_DATA[sourceId]
    local factionCode = source and source[SPP.S.FACTION]
    local factionMatches = not factionCode or factionCode == 0
      or (factionCode == 1 and faction == "Alliance") or (factionCode == 2 and faction == "Horde")
    if source and factionMatches and self:IsAvailable(source[SPP.S.EXPANSION], source[SPP.S.PHASE], maxExpansion, maxPhase) then
      table.insert(result, source)
    end
  end
  return result
end

function SPP.Data:GetSourceText(source, includeDetails)
  if not source then return T("Unknown source") end
  local S = SPP.S
  local sourceType = source[S.TYPE]
  local typeName = T(SOURCE_TYPES[sourceType] or "Unknown")
  local name = source[S.NPC_NAME] or source[S.NAME]
  local location = source[S.LOCATION]
  local text
  if sourceType == 6 then
    local standing = getReputationStanding(source[S.EXTRA])
    text = T("Reputation: %s (%s)", source[S.NAME] or T("Unknown faction"), standing)
    if source[S.NPC_NAME] then text = text .. "\n" .. T("Vendor: %s", source[S.NPC_NAME]) end
  elseif sourceType == 7 then
    text = source[S.NAME] and T("World drop: %s", source[S.NAME]) or T("World drop")
  elseif sourceType == 8 then
    text = source[S.NAME] or T("Special acquisition")
  else
    text = typeName .. (name and (": " .. name) or "")
  end
  local extra = source[S.EXTRA]
  if sourceType == 2 and type(extra) == "string" and extra:find("^limited:") then
    text = text .. "\n" .. T("Availability: Limited stock; verify the vendor inventory")
  elseif sourceType ~= 6 and type(extra) == "string" and extra ~= "" then
    text = text .. "\n" .. T("Requirements: %s", extra)
  end
  if location then text = text .. "\n" .. T("Location: %s", location) end
  if includeDetails and sourceType == 3 then
    local minLevel, maxLevel = source[S.MIN_LEVEL], source[S.MAX_LEVEL]
    if minLevel then
      local lvl = tostring(minLevel) .. (maxLevel and maxLevel ~= minLevel and ("-" .. maxLevel) or "")
      text = text .. "\n" .. T("Level: %s", lvl)
    end
    text = text .. "\n" .. T("Rank: %s", T(NPC_RANKS[source[S.RANK] or 0] or "Unknown"))
  end
  return text
end

function SPP.Data:GetSourceKind(source)
  if not source then return T("Unknown") end
  local sourceType = source[SPP.S.TYPE]
  local sourceName = source[SPP.S.NAME]
  if sourceType == 8 and sourceName and sourceName:lower():find("learned by default", 1, true) then
    return T("Learned by default")
  end
  if sourceType == 6 and source[SPP.S.NPC_NAME] then return T("Reputation vendor") end
  return T(SOURCE_TYPES[sourceType] or "Unknown")
end

local COOLDOWN_SPELLS = {
  -- Tailoring (4-day cooldown cloths)
  [18560] = true, -- Mooncloth
  [26751] = true, -- Primal Mooncloth
  [31373] = true, -- Spellcloth
  [36686] = true, -- Shadowcloth
  -- Alchemy (20h-48h Transmutes)
  [11479] = true, [11480] = true, [17187] = true, [17559] = true, [17560] = true,
  [17561] = true, [17562] = true, [17563] = true, [17564] = true, [17565] = true,
  [17566] = true, [25146] = true, [28566] = true, [28567] = true, [28568] = true,
  [28569] = true, [28580] = true, [28581] = true, [28582] = true, [28583] = true,
  [28584] = true, [28585] = true, [29688] = true, [32765] = true, [32766] = true,
  [1317279] = true, -- Transmute: Legionite (WoW Forever)
  -- Enchanting / Engineering / Jewelcrafting long cooldowns
  [28028] = true, -- Void Sphere (48h)
  [21940] = true, -- Snowmaster 9000 (24h)
  [47280] = true  -- Brilliant Glass (20h)
}

local SPEC_TRAINER_SPELL = {
  -- Engineering: Goblin (20222) vs Gnomish (20219)
  [8126] = 20222, [8738] = 20222, [14742] = 20222,
  [7406] = 20219, [7944] = 20219, [14743] = 20219,
  -- Blacksmithing: Armorsmith (9788) vs Weaponsmith (9787)
  [5164] = 9788, [7230] = 9788, [11177] = 9788, [20125] = 9788,
  [7231] = 9787, [7232] = 9787, [11146] = 9787, [11178] = 9787, [20124] = 9787,
  -- Leatherworking: Dragonscale (10656), Elemental (10658), Tribal (10660)
  [7866] = 10656, [7867] = 10656,
  [7868] = 10658, [7869] = 10658,
  [7870] = 10660, [7871] = 10660
}

local DUNGEON_VENDOR_NPCS = {
  [2683] = true,  -- Namdo Bizzfizzle (Gnomeregan)
  [9499] = true,  -- Plugger Spazzring (Blackrock Depths)
  [12944] = true, -- Lokhtos Darkbargainer (Blackrock Depths)
  [14371] = true, -- Shen'dralar Provisioner (Dire Maul)
  [16388] = true, -- Koren (Karazhan)
  [17518] = true, -- Ythyar (Karazhan)
  [23159] = true, -- Okuno (Black Temple)
  [23437] = true  -- Indormi (Hyjal Summit)
}

-- Authoritative profession skill-cap unlocks (Expert 150-225 special books/trainers,
-- Artisan 225-300 for all 10 professions, and TBC Master 300-375 for all 10 professions).
-- Each source uses standard SPP.S indices: { type, npcId, name, npcName, location, mapId, x, y, nil, nil, nil, exp, phase, extra, faction }
local function rankSource(srcType, npcId, name, location, mapId, x, y, faction, extra, exp)
  return {
    [SPP.S.TYPE] = srcType,
    [SPP.S.NPC_ID] = npcId,
    [SPP.S.NAME] = name,
    [SPP.S.NPC_NAME] = name,
    [SPP.S.LOCATION] = location,
    [SPP.S.MAP_ID] = mapId,
    [SPP.S.X] = x,
    [SPP.S.Y] = y,
    [SPP.S.EXPANSION] = exp or 1,
    [SPP.S.PHASE] = 1,
    [SPP.S.EXTRA] = extra,
    [SPP.S.FACTION] = faction or 0
  }
end

local PROFESSION_RANK_UNLOCKS = {
  [150] = {
    cooking = {
      tier = "Expert",
      note = "Buy Expert Cookbook (1g)",
      sources = {
        rankSource(2, 3955, "Shandrina", "Ashenvale", 1440, 49.5, 67.1, 1, "Expert Cookbook"),
        rankSource(2, 12033, "Wulan", "Desolace", 1443, 26.2, 69.7, 2, "Expert Cookbook")
      }
    },
    ["first-aid"] = {
      tier = "Expert",
      note = "Buy Expert First Aid - Under Wraps (1g)",
      sources = {
        rankSource(2, 2805, "Deneb Walker", "Arathi Highlands", 1417, 27.0, 58.8, 1, "Expert First Aid - Under Wraps"),
        rankSource(2, 13476, "Balai Lok'Wein", "Dustwallow Marsh", 1445, 36.5, 30.4, 2, "Expert First Aid - Under Wraps")
      }
    },
    enchanting = {
      tier = "Expert",
      classicOnly = true,
      sources = {
        rankSource(1, 11072, "Kitta Firewind", "Elwynn Forest", 1429, 64.9, 70.6, 1),
        rankSource(1, 11074, "Hgarth", "Stonetalon Mountains", 1442, 49.2, 57.2, 2)
      }
    }
  },
  [225] = {
    alchemy = {
      tier = "Artisan",
      sources = {
        rankSource(1, 7948, "Kylanna Windwhisper", "Feralas", 1444, 32.6, 43.8, 1),
        rankSource(1, 1386, "Rogvar", "Swamp of Sorrows", 1435, 48.4, 55.7, 2)
      }
    },
    blacksmithing = {
      tier = "Artisan",
      sources = {
        rankSource(1, 2836, "Brikk Keencraft", "Stranglethorn Vale", 1434, 29.0, 75.6, 0)
      }
    },
    cooking = {
      tier = "Artisan",
      note = "Quest: Clamlette Surprise (12x Giant Egg, 10x Zesty Clam Meat, 20x Alterac Swiss)",
      sources = {
        rankSource(4, 8125, "Dirge Quikcleave", "Tanaris", 1446, 52.6, 28.1, 0, "Quest: Clamlette Surprise")
      }
    },
    enchanting = {
      tier = "Artisan",
      note = "Inside Uldaman dungeon (near the scorpion room)",
      tbcNote = "Capital city Enchanting trainers or Annora in Uldaman",
      sources = {
        rankSource(1, 11073, "Annora", "Uldaman", 230, nil, nil, 0)
      }
    },
    engineering = {
      tier = "Artisan",
      sources = {
        rankSource(1, 8736, "Buzzek Bracketswing", "Tanaris", 1446, 52.3, 27.7, 0)
      }
    },
    ["first-aid"] = {
      tier = "Artisan",
      note = "Quest: Triage (required at 225, level 35+)",
      sources = {
        rankSource(4, 12939, "Doctor Gustaf VanHowzen", "Dustwallow Marsh", 1445, 67.8, 49.0, 1, "Quest: Triage"),
        rankSource(4, 12920, "Doctor Gregory Victor", "Arathi Highlands", 1417, 73.4, 36.9, 2, "Quest: Triage")
      }
    },
    jewelcrafting = {
      tier = "Artisan",
      sources = {
        rankSource(1, 19778, "Farii", "The Exodar", 1947, 45.0, 24.0, 1, nil, 2),
        rankSource(1, 19775, "Kalinda", "Silvermoon City", 1954, 90.5, 74.1, 2, nil, 2)
      }
    },
    leatherworking = {
      tier = "Artisan",
      sources = {
        rankSource(1, 11097, "Drakk Stonehand", "The Hinterlands", 1425, 13.4, 43.4, 1),
        rankSource(1, 11098, "Hahrana Ironhide", "Feralas", 1444, 74.4, 43.1, 2)
      }
    },
    mining = {
      tier = "Artisan",
      sources = {
        rankSource(1, 4254, "Geofram Bouldertoe", "Ironforge", 1455, 50.3, 26.0, 1),
        rankSource(1, 3357, "Makaru", "Orgrimmar", 1454, 73.1, 26.5, 2)
      }
    },
    tailoring = {
      tier = "Artisan",
      sources = {
        rankSource(1, 11052, "Timothy Worthington", "Dustwallow Marsh", 1445, 66.2, 51.7, 1),
        rankSource(1, 2399, "Daryl Stack", "Hillsbrad Foothills", 1424, 63.7, 20.8, 2)
      }
    }
  },
  [300] = {
    alchemy = {
      tier = "Master",
      sources = {
        rankSource(1, 18802, "Alchemist Gribble", "Hellfire Peninsula", 1944, 53.8, 65.8, 1, nil, 2),
        rankSource(1, 16588, "Apothecary Antonivich", "Hellfire Peninsula", 1944, 52.4, 36.5, 2, nil, 2),
        rankSource(1, 19052, "Lorokeem", "Shattrath City", 1955, 45.4, 19.5, 0, nil, 2)
      }
    },
    blacksmithing = {
      tier = "Master",
      sources = {
        rankSource(1, 16823, "Humphry", "Hellfire Peninsula", 1944, 56.8, 63.8, 1, nil, 2),
        rankSource(1, 16583, "Rohok", "Hellfire Peninsula", 1944, 53.2, 38.2, 2, nil, 2)
      }
    },
    cooking = {
      tier = "Master",
      note = "Buy Master Cookbook (2g)",
      sources = {
        rankSource(2, 18987, "Gaston", "Hellfire Peninsula", 1944, 54.1, 63.5, 1, "Master Cookbook", 2),
        rankSource(2, 18988, "Baxter", "Hellfire Peninsula", 1944, 56.8, 37.5, 2, "Master Cookbook", 2)
      }
    },
    enchanting = {
      tier = "Master",
      sources = {
        rankSource(1, 18773, "Johan Barnes", "Hellfire Peninsula", 1944, 53.7, 66.1, 1, nil, 2),
        rankSource(1, 18753, "Felannia", "Hellfire Peninsula", 1944, 52.3, 36.1, 2, nil, 2),
        rankSource(1, 19252, "High Enchanter Bardolan", "Shattrath City", 1955, 43.2, 92.2, 0, nil, 2)
      }
    },
    engineering = {
      tier = "Master",
      sources = {
        rankSource(1, 18775, "Lebowski", "Hellfire Peninsula", 1944, 55.7, 65.5, 1, nil, 2),
        rankSource(1, 18752, "Zebig", "Hellfire Peninsula", 1944, 54.8, 38.5, 2, nil, 2)
      }
    },
    ["first-aid"] = {
      tier = "Master",
      note = "Buy Master First Aid - Doctor in the House (5g)",
      sources = {
        rankSource(2, 18990, "Burko", "Hellfire Peninsula", 1944, 22.3, 39.4, 1, "Master First Aid - Doctor in the House", 2),
        rankSource(2, 18991, "Aresella", "Hellfire Peninsula", 1944, 26.2, 62.1, 2, "Master First Aid - Doctor in the House", 2)
      }
    },
    jewelcrafting = {
      tier = "Master",
      sources = {
        rankSource(1, 18774, "Tatiana", "Hellfire Peninsula", 1944, 54.6, 63.6, 1, nil, 2),
        rankSource(1, 18751, "Kalaen", "Hellfire Peninsula", 1944, 56.8, 37.7, 2, nil, 2)
      }
    },
    leatherworking = {
      tier = "Master",
      sources = {
        rankSource(1, 18771, "Brumman", "Hellfire Peninsula", 1944, 54.1, 64.0, 1, nil, 2),
        rankSource(1, 18754, "Barim Spilthoof", "Hellfire Peninsula", 1944, 56.2, 38.6, 2, nil, 2),
        rankSource(1, 19187, "Darmari", "Shattrath City", 1955, 66.8, 67.1, 0, nil, 2)
      }
    },
    mining = {
      tier = "Master",
      sources = {
        rankSource(1, 18779, "Hurnak Grimmord", "Hellfire Peninsula", 1944, 56.7, 63.8, 1, nil, 2),
        rankSource(1, 18747, "Krugosh", "Hellfire Peninsula", 1944, 55.5, 37.6, 2, nil, 2)
      }
    },
    tailoring = {
      tier = "Master",
      sources = {
        rankSource(1, 18772, "Hama", "Hellfire Peninsula", 1944, 54.1, 63.6, 1, nil, 2),
        rankSource(1, 18749, "Dalinna", "Hellfire Peninsula", 1944, 56.6, 37.1, 2, nil, 2)
      }
    }
  }
}

function SPP.Data:GetProfessionRankUnlock(profession, cap, maxExpansion)
  if not profession or not cap then return nil end
  maxExpansion = maxExpansion or 2
  if cap >= 300 and maxExpansion < 2 then return nil end
  local byCap = PROFESSION_RANK_UNLOCKS[cap]
  local entry = byCap and byCap[profession] or nil
  if not entry then return nil end
  if entry.classicOnly and maxExpansion >= 2 then return nil end
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  local sources = {}
  for _, source in ipairs(entry.sources or {}) do
    local fCode = source[SPP.S.FACTION] or 0
    local matches = fCode == 0
      or not faction
      or (fCode == 1 and faction == "Alliance")
      or (fCode == 2 and faction == "Horde")
    if matches and (source[SPP.S.EXPANSION] or 1) <= maxExpansion then
      table.insert(sources, source)
    end
  end
  if #sources == 0 then return nil end
  return {
    profession = profession,
    tier = entry.tier,
    cap = cap,
    nextCap = cap + 75,
    note = (maxExpansion >= 2 and entry.tbcNote) or entry.note,
    sources = sources
  }
end

function SPP.Data:IsCooldownRecipe(recipe)
  if not recipe then return false end
  local spellId = recipe[SPP.R.SPELL]
  if COOLDOWN_SPELLS[spellId] then return true end
  local name = recipe[SPP.R.NAME]
  if type(name) == "string" and name:find("^Transmute:") then return true end
  if GetSpellBaseCooldown then
    local ok, baseMs = pcall(GetSpellBaseCooldown, spellId)
    if ok and type(baseMs) == "number" and baseMs >= 3600000 then return true end
  end
  return false
end

function SPP.Data:GetRecipeSpecialization(recipe, maxExpansion, maxPhase)
  if not recipe then return nil end
  local requiredSpec, sawTrainer = nil, false
  for _, source in ipairs(self:GetAvailableSources(recipe, maxExpansion, maxPhase)) do
    local sourceType = source[SPP.S.TYPE]
    if sourceType == 0 then return nil end
    if sourceType == 1 then
      sawTrainer = true
      local specSpell = SPEC_TRAINER_SPELL[source[SPP.S.NPC_ID]]
      if not specSpell then return nil end
      if requiredSpec and requiredSpec ~= specSpell then return nil end
      requiredSpec = specSpell
    end
  end
  return sawTrainer and requiredSpec or nil
end

function SPP.Data:IsDungeonVendorOnly(recipe, maxExpansion, maxPhase)
  local sawVendor = false
  for _, source in ipairs(self:GetAvailableSources(recipe, maxExpansion, maxPhase)) do
    if source[SPP.S.TYPE] == 2 then
      sawVendor = true
      if not DUNGEON_VENDOR_NPCS[source[SPP.S.NPC_ID]] then
        return false
      end
    end
  end
  return sawVendor
end

function SPP.Data:IsCommonRecipe(recipe, maxExpansion, maxPhase)
  for _, source in ipairs(self:GetAvailableSources(recipe, maxExpansion, maxPhase)) do
    local sourceType = source[SPP.S.TYPE]
    local sourceName = source[SPP.S.NAME]
    local learnedByDefault = sourceType == 8 and sourceName and sourceName:lower():find("learned by default", 1, true)
    if sourceType == 0 or sourceType == 1 or learnedByDefault then return true end
  end
  return false
end

function SPP.Data:HasRecipeSourceType(recipe, sourceType, maxExpansion, maxPhase)
  for _, source in ipairs(self:GetAvailableSources(recipe, maxExpansion, maxPhase)) do
    if source[SPP.S.TYPE] == sourceType then return true end
  end
  return false
end

function SPP.Data:IsSeasonalRecipe(recipe, maxExpansion, maxPhase)
  return self:HasRecipeSourceType(recipe, 5, maxExpansion, maxPhase)
end

function SPP.Data:IsVendorRecipe(recipe, maxExpansion, maxPhase)
  return self:HasRecipeSourceType(recipe, 2, maxExpansion, maxPhase)
end

function SPP.Data:IsLimitedVendorRecipe(recipe, maxExpansion, maxPhase)
  for _, source in ipairs(self:GetAvailableSources(recipe, maxExpansion, maxPhase)) do
    local extra = source[SPP.S.EXTRA]
    if source[SPP.S.TYPE] == 2 and type(extra) == "string" and extra:find("^limited:") then return true end
  end
  return false
end

function SPP.Data:GetVendorRecipesForNpc(npcId)
  return self.vendorRecipesByNpc[npcId] or {}
end

function SPP.Data:GetRecipeByItem(itemId, profession)
  for _, recipe in ipairs(self.recipesByRecipeItem[itemId] or {}) do
    if not profession or recipe[SPP.R.PROFESSION] == profession then return recipe end
  end
  return (self.recipesByRecipeItem[itemId] or {})[1]
end

function SPP.Data:GetSourceSummary(recipe, maxExpansion, maxPhase)
  local sources = self:GetAvailableSources(recipe, maxExpansion, maxPhase)
  if #sources == 0 then return T("No source available in this phase") end
  local firstLine = self:GetSourceText(sources[1], false):match("^[^\n]+")
  local kind = self:GetSourceKind(sources[1])
  local detail = firstLine:gsub("^" .. kind:gsub("([^%w])", "%%%1") .. ":?%s*", "")
  if kind == T("Reputation vendor") then
    local repPrefix = T("Reputation"):gsub("([^%w])", "%%%1")
    detail = detail:gsub("^" .. repPrefix .. ":?%s*", "")
  end
  return "[" .. kind .. "] " .. detail .. (#sources > 1 and ("  +" .. (#sources - 1)) or "")
end

function SPP.Data:GetPrimarySourceLabel(recipe, maxExpansion, maxPhase)
  local sources = self:GetAvailableSources(recipe, maxExpansion, maxPhase)
  if #sources == 0 then return nil end
  local best = sources[1]
  local bestRank = 99
  for _, source in ipairs(sources) do
    local sType = source[SPP.S.TYPE]
    local rank = 50
    if sType == 2 then
      rank = DUNGEON_VENDOR_NPCS[source[SPP.S.NPC_ID]] and 2 or 1
    elseif sType == 6 then
      rank = 3
    elseif sType == 4 then
      rank = 4
    elseif sType == 3 then
      rank = 5
    elseif sType == 7 then
      rank = 6
    elseif sType == 1 or sType == 0 then
      rank = 7
    end
    if rank < bestRank then
      best = source
      bestRank = rank
    end
  end
  local kind = self:GetSourceKind(best)
  local firstLine = self:GetSourceText(best, false):match("^[^\n]+") or ""
  local detail = firstLine:gsub("^" .. kind:gsub("([^%w])", "%%%1") .. ":?%s*", "")
  if kind == T("Reputation vendor") then
    local repPrefix = T("Reputation"):gsub("([^%w])", "%%%1")
    detail = detail:gsub("^" .. repPrefix .. ":?%s*", "")
    if best[SPP.S.NPC_NAME] and not detail:find(best[SPP.S.NPC_NAME], 1, true) then
      detail = best[SPP.S.NPC_NAME] .. " — " .. detail
    end
  end
  local location = best[SPP.S.LOCATION]
  if location and location ~= "" and not detail:find(location, 1, true) then
    detail = detail ~= "" and (detail .. " (" .. location .. ")") or location
  end
  local extraCount = #sources > 1 and (" (+" .. (#sources - 1) .. ")") or ""
  return "[" .. kind .. "] " .. detail .. extraCount
end

function SPP.Data:GetMappableSource(recipe, maxExpansion, maxPhase)
  return self:GetMappableSources(recipe, maxExpansion, maxPhase)[1]
end

function SPP.Data:GetMappableSources(recipe, maxExpansion, maxPhase)
  local result = {}
  for _, source in ipairs(self:GetAvailableSources(recipe, maxExpansion, maxPhase)) do
    if source[SPP.S.MAP_ID] then table.insert(result, source) end
  end
  table.sort(result, function(a, b)
    local aLocation = a[SPP.S.LOCATION] or ""
    local bLocation = b[SPP.S.LOCATION] or ""
    if aLocation ~= bLocation then return aLocation < bLocation end
    return (a[SPP.S.NPC_NAME] or a[SPP.S.NAME] or "") < (b[SPP.S.NPC_NAME] or b[SPP.S.NAME] or "")
  end)
  return result
end

function SPP.Data:GetVendorPrice(itemId)
  local item = SPP_ITEM_DATA and SPP_ITEM_DATA[itemId]
  if item and item[2] ~= nil then return item[2] end
  if self.recipeVendorPrices[itemId] ~= nil then return self.recipeVendorPrices[itemId] end
  return self.vendorRecipeItems[itemId] and 0 or nil
end

function SPP.Data:GetVendorSellPrice(itemId)
  if not itemId then return nil end
  local sellPrice
  if C_Item and C_Item.GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, liveSell = pcall(C_Item.GetItemInfo, itemId)
    if ok and type(liveSell) == "number" and liveSell > 0 then sellPrice = liveSell end
  end
  if not sellPrice and GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, liveSell = pcall(GetItemInfo, itemId)
    if ok and type(liveSell) == "number" and liveSell > 0 then sellPrice = liveSell end
  end
  if sellPrice then return sellPrice end
  local item = SPP_ITEM_DATA and SPP_ITEM_DATA[itemId]
  if item and type(item[3]) == "number" and item[3] > 0 then return item[3] end
  return nil
end

function SPP.Data:IsVendorItem(itemId)
  local price = self:GetVendorPrice(itemId)
  return type(price) == "number" and price > 0
end

function SPP.Data:IsStandardVendorReagent(itemId)
  if not itemId then return false end
  if self.recipesByRecipeItem[itemId] or self.vendorRecipeItems[itemId] then return false end
  local item = SPP_ITEM_DATA and SPP_ITEM_DATA[itemId]
  return item ~= nil and type(item[2]) == "number" and item[2] > 0
end

function SPP.Data:IsItemBop(itemId)
  if not itemId then return false end
  if C_Item and C_Item.GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(C_Item.GetItemInfo, itemId)
    if ok and bindType ~= nil then return bindType == 1 end
  end
  if GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(GetItemInfo, itemId)
    if ok and bindType ~= nil then return bindType == 1 end
  end
  local item = SPP_ITEM_DATA and SPP_ITEM_DATA[itemId]
  if not item then return false end
  if type(item[4]) == "number" and item[4] >= 100000 then return true end
  if item[5] == 1 then return true end
  return false
end

local CAPITAL_FACTIONS = {
  Alliance = { 72, 47, 69, 54, 930 }, -- Stormwind, Ironforge, Darnassus, Gnomeregan, Exodar
  Horde = { 76, 81, 68, 530, 911 }    -- Orgrimmar, Thunder Bluff, Undercity, Darkspear Trolls, Silvermoon
}

local function getBestCapitalStanding()
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  local ids = CAPITAL_FACTIONS[faction]
  if not ids then return 0 end
  local best = 0
  for _, factionId in ipairs(ids) do
    local standing
    if C_Reputation and C_Reputation.GetFactionDataByID then
      local ok, data = pcall(C_Reputation.GetFactionDataByID, factionId)
      if ok and type(data) == "table" then standing = data.reaction end
    elseif GetFactionInfoByID then
      local ok, _, _, s = pcall(GetFactionInfoByID, factionId)
      if ok then standing = s end
    end
    if type(standing) == "number" and standing > best then best = standing end
  end
  return best
end

function SPP.Data:GetVendorDiscountInfo()
  local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or nil
  local isForever = client and client.isForever == true
  local tiers = isForever and { 0, 10, 20 } or { 0, 5, 10, 15, 20 }
  local override = ColeProfessionPlannerDB and tonumber(ColeProfessionPlannerDB.vendorDiscount)
  if override and override >= 0 and override <= 20 then
    return override, tiers
  end
  local standing = getBestCapitalStanding()
  if isForever then
    local repPct = standing >= 6 and 10 or 0
    local pvpRank = UnitPVPRank and (UnitPVPRank("player") or 0) or 0
    local pvpPct = pvpRank >= 7 and 10 or 0 -- PvP Rank 3 (Sergeant) = -10%
    return math.min(20, repPct + pvpPct), tiers
  end
  local activePct = standing >= 8 and 20
    or standing == 7 and 15
    or standing == 6 and 10
    or standing == 5 and 5
    or 0
  return activePct, tiers
end

function SPP.Data:ApplyVendorDiscount(basePrice, discountPct)
  if type(basePrice) ~= "number" or basePrice <= 0 then return basePrice end
  discountPct = tonumber(discountPct) or 0
  if discountPct <= 0 then return basePrice end
  return math.max(1, math.floor((basePrice * (100 - discountPct)) / 100))
end

function SPP.Data:GetDiscountedVendorPrice(itemId, discountPct)
  local base = self:GetVendorPrice(itemId)
  if type(base) ~= "number" or base <= 0 then return base, 0, base end
  if discountPct == nil then discountPct = self:GetVendorDiscountInfo() end
  return self:ApplyVendorDiscount(base, discountPct), discountPct, base
end

function SPP.Data:GetColor(recipe, skill)
  local R = SPP.R
  if skill < recipe[R.LEARN] then return "locked" end
  local yellow, green, gray = recipe[R.YELLOW], recipe[R.GREEN], recipe[R.GRAY]
  if yellow > 0 and skill < yellow then return "orange" end
  if green > 0 and skill < green then return "yellow" end
  if gray > 0 and skill < gray then return "green" end
  return "gray"
end

function SPP.Data:GetRecipeBySpellId(spellId)
  if not spellId then return nil end
  if self.bySpellId and self.bySpellId[spellId] then return self.bySpellId[spellId] end
  for _, recipes in pairs(self.professions) do
    for _, recipe in ipairs(recipes) do
      if recipe[SPP.R.SPELL] == spellId then return recipe end
    end
  end
  return nil
end

function SPP.Data:GetRecipeByName(name, profession)
  if not name then return nil end
  if profession and self.professions[profession] then
    for _, recipe in ipairs(self.professions[profession]) do
      if recipe[SPP.R.NAME] == name then return recipe end
    end
  end
  for _, recipes in pairs(self.professions) do
    for _, recipe in ipairs(recipes) do
      if recipe[SPP.R.NAME] == name then return recipe end
    end
  end
  return nil
end

local WORKING_OVERTIME_SPELL = 1225451
local WORKING_OVERTIME_MAX_RANK = 5
local WORKING_OVERTIME_PCT_PER_RANK = 4

function SPP.Data:ClearOvertimeCache()
  self._overtimeCache = nil
end

function SPP.Data:DetectWorkingOvertimeRank()
  local isForever = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo().isForever
  if not isForever then return 0, 0 end

  -- 1. Check active passive player aura (most direct on 12.x engine)
  if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, WORKING_OVERTIME_SPELL)
    if ok and type(aura) == "table" then
      local pts = aura.points and tonumber(aura.points[1]) or nil
      if pts and pts > 0 and pts <= (WORKING_OVERTIME_MAX_RANK * WORKING_OVERTIME_PCT_PER_RANK) then
        local rank = math.max(1, math.min(WORKING_OVERTIME_MAX_RANK, math.floor((pts / WORKING_OVERTIME_PCT_PER_RANK) + 0.5)))
        return rank, pts
      end
      local apps = tonumber(aura.applications)
      if apps and apps > 0 and apps <= WORKING_OVERTIME_MAX_RANK then
        return apps, apps * WORKING_OVERTIME_PCT_PER_RANK
      end
    end
  end

  -- 2. Check modern C_Traits configs (Legacy talent tree on WoW Forever)
  if C_Traits and C_Traits.GetConfigIDsBySystemID and C_Traits.GetConfigInfo
    and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo and C_Traits.GetEntryInfo and C_Traits.GetDefinitionInfo then
    local checkedConfigs = {}
    local function scanConfig(configId)
      if not configId or checkedConfigs[configId] then return nil end
      checkedConfigs[configId] = true
      local okCfg, cfg = pcall(C_Traits.GetConfigInfo, configId)
      if not okCfg or type(cfg) ~= "table" or type(cfg.treeIDs) ~= "table" then return nil end
      for _, treeId in ipairs(cfg.treeIDs) do
        local okNodes, nodes = pcall(C_Traits.GetTreeNodes, treeId)
        if okNodes and type(nodes) == "table" then
          for _, nodeId in ipairs(nodes) do
            local okNode, node = pcall(C_Traits.GetNodeInfo, configId, nodeId)
            if okNode and type(node) == "table" then
              local rank = tonumber(node.activeRank) or tonumber(node.currentRank) or 0
              if rank > 0 then
                local entryIds = node.entryIDs or (node.activeEntry and { node.activeEntry.entryID }) or {}
                for _, entryId in ipairs(entryIds) do
                  local okEntry, entry = pcall(C_Traits.GetEntryInfo, configId, entryId)
                  if okEntry and type(entry) == "table" and entry.definitionID then
                    local okDef, def = pcall(C_Traits.GetDefinitionInfo, entry.definitionID)
                    if okDef and type(def) == "table" and def.spellID == WORKING_OVERTIME_SPELL then
                      local clamped = math.max(0, math.min(WORKING_OVERTIME_MAX_RANK, math.floor(rank)))
                      return clamped, clamped * WORKING_OVERTIME_PCT_PER_RANK
                    end
                  end
                end
              end
            end
          end
        end
      end
      return nil
    end
    for sysId = 1, 20 do
      local okIds, ids = pcall(C_Traits.GetConfigIDsBySystemID, sysId)
      if okIds and type(ids) == "table" then
        for _, cfgId in ipairs(ids) do
          local r, p = scanConfig(cfgId)
          if r and r > 0 then return r, p end
        end
      end
    end
  end

  -- 3. Fallback: parse spell description if the passive spell is known
  local known = (IsSpellKnown and IsSpellKnown(WORKING_OVERTIME_SPELL))
    or (IsPlayerSpell and IsPlayerSpell(WORKING_OVERTIME_SPELL))
  if known and C_Spell and C_Spell.GetSpellDescription then
    local ok, desc = pcall(C_Spell.GetSpellDescription, WORKING_OVERTIME_SPELL)
    if ok and type(desc) == "string" then
      local pct = tonumber(desc:match("(%d+)%%"))
      if pct and pct > 0 and pct <= (WORKING_OVERTIME_MAX_RANK * WORKING_OVERTIME_PCT_PER_RANK) then
        local rank = math.max(1, math.min(WORKING_OVERTIME_MAX_RANK, math.floor((pct / WORKING_OVERTIME_PCT_PER_RANK) + 0.5)))
        return rank, pct
      end
    end
  end

  return 0, 0
end

function SPP.Data:GetWorkingOvertimeInfo()
  local isForever = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo().isForever
  if not isForever then return 0, 0, false end
  local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.workingOvertimeRank
  local cached = self._overtimeCache
  if cached and cached.saved == saved and cached.isForever == isForever then
    return cached.pct, cached.rank, cached.isManual
  end
  local rank, pct, isManual
  if type(saved) == "number" then
    rank = math.max(0, math.min(WORKING_OVERTIME_MAX_RANK, math.floor(saved + 0.5)))
    pct = rank * WORKING_OVERTIME_PCT_PER_RANK
    isManual = true
  else
    rank, pct = self:DetectWorkingOvertimeRank()
    isManual = false
  end
  self._overtimeCache = { saved = saved, isForever = isForever, pct = pct, rank = rank, isManual = isManual }
  return pct, rank, isManual
end

function SPP.Data:GetSkillupBreakdown(recipe, skill)
  if not recipe then return nil end
  local R = SPP.R
  local learn = recipe[R.LEARN] or 1
  local orange = recipe[R.ORANGE] or learn
  local yellow = math.max(orange, recipe[R.YELLOW] or orange)
  local green = math.max(yellow, recipe[R.GREEN] or yellow)
  local gray = math.max(green, recipe[R.GRAY] or green)
  local current = skill or learn
  local chance = self:GetSkillupChance(recipe, current)
  local overtimeBonusPct = self:GetWorkingOvertimeInfo()
  local color = self:GetColor(recipe, current)
  local orangeSpan = math.max(0, yellow - orange)
  local yellowSpan = math.max(0, green - yellow)
  local greenSpan = math.max(0, gray - green)
  local totalSpan = orangeSpan + yellowSpan + greenSpan
  local markerRatio = 0
  if totalSpan > 0 then
    markerRatio = math.max(0, math.min(1, (current - orange) / totalSpan))
  elseif current >= gray then
    markerRatio = 1
  end
  return {
    learn = learn,
    orange = orange,
    yellow = yellow,
    green = green,
    gray = gray,
    skill = current,
    color = color,
    chance = chance,
    overtimeBonusPct = overtimeBonusPct or 0,
    expectedCrafts = chance > 0 and (1 / chance) or nil,
    orangeSpan = orangeSpan,
    yellowSpan = yellowSpan,
    greenSpan = greenSpan,
    totalSpan = totalSpan,
    orangeLeft = math.max(0, yellow - math.max(current, orange)),
    yellowLeft = math.max(0, green - math.max(current, yellow)),
    greenLeft = math.max(0, gray - math.max(current, green)),
    markerRatio = markerRatio
  }
end

function SPP.Data:GetSkillupChance(recipe, skill)
  local R = SPP.R
  if skill < recipe[R.LEARN] then return 0 end
  local orange, yellow, green, gray = recipe[R.ORANGE], recipe[R.YELLOW], recipe[R.GREEN], recipe[R.GRAY]
  if orange > 0 and yellow > 0 and skill < yellow then return 1 end
  local baseChance = 0
  if yellow > 0 and green > yellow and skill < green then
    baseChance = 1 - 0.5 * ((skill - yellow) / (green - yellow))
  elseif green > 0 and gray > green and skill < gray then
    baseChance = 0.5 * (1 - ((skill - green) / (gray - green)))
  else
    return 0
  end
  local bonusPct = self:GetWorkingOvertimeInfo()
  if bonusPct and bonusPct > 0 then
    return math.min(1, baseChance * (1 + bonusPct / 100))
  end
  return baseChance
end
