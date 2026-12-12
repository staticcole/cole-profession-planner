SPP.Client = SPP.Client or {}

local PROFESSION_IDS = {
  [171] = "alchemy", [164] = "blacksmithing", [185] = "cooking", [333] = "enchanting",
  [202] = "engineering", [129] = "first-aid", [755] = "jewelcrafting",
  [165] = "leatherworking", [186] = "mining", [197] = "tailoring"
}

local FALLBACK_NAMES = {
  alchemy = "Alchemy", blacksmithing = "Blacksmithing", cooking = "Cooking",
  enchanting = "Enchanting", engineering = "Engineering", ["first-aid"] = "First Aid",
  jewelcrafting = "Jewelcrafting", leatherworking = "Leatherworking", mining = "Mining",
  tailoring = "Tailoring"
}

local RU_PROFESSION_NAMES = {
  alchemy = "Алхимия", blacksmithing = "Кузнечное дело", cooking = "Кулинария",
  enchanting = "Наложение чар", engineering = "Инженерное дело", ["first-aid"] = "Первая помощь",
  jewelcrafting = "Ювелирное дело", leatherworking = "Кожевничество", mining = "Горное дело",
  tailoring = "Портняжное дело"
}

local ANNIVERSARY_INTERFACE_PHASES = {
  [20505] = 1,
  [20506] = 2
}

local ANNIVERSARY_PHASE_STARTS = {
  { phase = 2, timestamp = 1778796060 } -- 2026-05-14 22:01 UTC
}

local function getCurrentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  return time and time() or 0
end

local function getAnniversaryPhase(interface)
  local phase = ANNIVERSARY_INTERFACE_PHASES[interface] or 1
  local basis = ANNIVERSARY_INTERFACE_PHASES[interface] and "Anniversary client build" or "Anniversary release calendar"
  local currentTime = getCurrentTime()
  for _, release in ipairs(ANNIVERSARY_PHASE_STARTS) do
    if currentTime >= release.timestamp and release.phase > phase then
      phase = release.phase
      basis = "Anniversary release calendar"
    end
  end
  return phase, basis
end

function SPP.Client:Detect()
  local version, build, buildDate, interface = GetBuildInfo()
  local season = C_Seasons and C_Seasons.GetActiveSeason and C_Seasons.GetActiveSeason() or nil
  local isForever = (WOW_PROJECT_FOREVER_ERA and WOW_PROJECT_ID == WOW_PROJECT_FOREVER_ERA)
    or (interface and interface >= 16000 and interface < 17000)
    or (type(version) == "string" and version:match("^1%.60%.")) ~= nil
  local expansion = (not isForever and WOW_PROJECT_ID == WOW_PROJECT_BURNING_CRUSADE_CLASSIC) and 2 or 1
  local phase = expansion == 2 and 5 or 6
  local phaseBasis = "client family default"

  local isTbcAnniversaryBuild = not isForever and expansion == 2 and interface and interface >= 20505 and interface < 20600
  local isAnniversary = not isForever and (season == 11 or isTbcAnniversaryBuild)
  if isForever then
    expansion = 1
    phase = 6
    phaseBasis = "WoW Forever client"
  elseif isAnniversary then
    if expansion == 2 then
      phase, phaseBasis = getAnniversaryPhase(interface)
    else
      phase = 6
      phaseBasis = "Anniversary client family"
    end
  end
  if ColeProfessionPlannerDB and ColeProfessionPlannerDB.phaseOverride then
    phase = ColeProfessionPlannerDB.phaseOverride
    phaseBasis = "manual override"
  end

  self.info = {
    version = version, build = build, buildDate = buildDate, interface = interface,
    projectId = WOW_PROJECT_ID, seasonId = season, expansion = expansion, phase = phase,
    phaseBasis = phaseBasis, maxSkill = expansion == 2 and 375 or 300,
    isForever = isForever,
    label = isForever and "WoW Forever"
      or (expansion == 2 and (isAnniversary and "TBC Anniversary" or "Burning Crusade Classic") or "Classic")
  }
  return self.info
end

function SPP.Client:GetInfo()
  return self.info or self:Detect()
end

function SPP.Client:GetDefaultPhase(expansion)
  local info = self:GetInfo()
  if expansion == info.expansion then return info.phase end
  return expansion == 1 and 6 or expansion == 2 and 5 or 4
end

function SPP.Client:GetProfessions()
  local result = {}
  if GetProfessions and GetProfessionInfo then
    local indices = { GetProfessions() }
    for position = 1, 6 do
      local index = indices[position]
      if index then
        local name, icon, rank, maxRank, _, _, skillLineId = GetProfessionInfo(index)
        local key = PROFESSION_IDS[skillLineId]
        if key then result[key] = { name = name, icon = icon, rank = rank or 0, maxRank = maxRank or 0, skillLineId = skillLineId } end
      end
    end
  end
  if not next(result) and GetNumSkillLines and GetSkillLineInfo then
    local byName = {}
    for key, name in pairs(FALLBACK_NAMES) do byName[name:lower()] = key end
    for key, name in pairs(RU_PROFESSION_NAMES) do byName[name:lower()] = key end
    for index = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(index)
      local key = name and byName[name:lower()]
      if key and not isHeader then result[key] = { name = name, rank = rank or 0, maxRank = maxRank or 0 } end
    end
  end
  return result
end

local function characterIdentity()
  local name = UnitName and UnitName("player") or nil
  local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    or GetRealmName and GetRealmName():gsub("[%s%-]", "") or nil
  local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
  return name, realm, faction
end

-- Prices are shared by the account. A route depends on this character's
-- skill, learned recipes and inventory, so keep its history separate.
function SPP.Client:GetPlanHistory(create)
  local db = ColeProfessionPlannerDB
  local name, realm = characterIdentity()
  if not db or not name or not realm or name == "" or realm == "" then return nil end
  local key = name .. "-" .. realm
  if create then
    db.characterPlans = db.characterPlans or {}
    db.characterPlans[key] = db.characterPlans[key] or { savedPlans = {} }
  end
  return db.characterPlans and db.characterPlans[key]
end

function SPP.Client:GetSavedRoute(profession, rank, allowProgress)
  if not profession or not rank or rank < 1 then return nil end
  local history = self:GetPlanHistory(false)
  local saved = history and history.savedPlans[profession]
  local personal = saved ~= nil
  -- Old account-wide routes have no owner. Never infer skill from them.
  if not saved and not history and ColeProfessionPlannerDB then
    local legacy = ColeProfessionPlannerDB.savedPlans
    saved = legacy and legacy[profession]
  end
  if not saved or saved.profession ~= profession then return nil end
  if saved.fromSkill ~= rank and not (personal and allowProgress
    and rank > (saved.fromSkill or math.huge) and rank < (saved.toSkill or 0)) then return nil end
  return SPP.Planner:RestorePlan(saved)
end

local function connectedRealms(realm)
  local realms = {}
  if realm then realms[realm] = true end
  if GetAutoCompleteRealms then
    for _, connectedRealm in ipairs({ GetAutoCompleteRealms() }) do realms[connectedRealm] = true end
  end
  return realms
end

function SPP.Client:RecordCharacterProfessions()
  if not ColeProfessionPlannerDB then return false end
  local name, realm, faction = characterIdentity()
  if not name or not realm then return false end
  ColeProfessionPlannerDB.characterProfessions = ColeProfessionPlannerDB.characterProfessions or {}
  local professions = {}
  for key, details in pairs(self:GetProfessions()) do
    professions[key] = { rank = details.rank or 0, maxRank = details.maxRank or 0 }
  end
  ColeProfessionPlannerDB.characterProfessions[name .. "-" .. realm] = {
    name = name, realm = realm, faction = faction, professions = professions,
    updatedAt = getCurrentTime()
  }
  return true
end

function SPP.Client:GetAvailableProfessionRanks()
  local ranks = {}
  for key, details in pairs(self:GetProfessions()) do
    local rank = tonumber(details and details.rank) or 0
    if not ranks[key] or rank > ranks[key] then ranks[key] = rank end
  end
  local _, realm, faction = characterIdentity()
  local realms = connectedRealms(realm)
  for _, character in pairs(ColeProfessionPlannerDB and ColeProfessionPlannerDB.characterProfessions or {}) do
    if realms[character.realm] and (not faction or not character.faction or character.faction == faction) then
      for key, profInfo in pairs(character.professions or {}) do
        local rank = type(profInfo) == "table" and (tonumber(profInfo.rank) or 0) or 0
        if not ranks[key] or rank > ranks[key] then ranks[key] = rank end
      end
    end
  end
  return ranks
end

function SPP.Client:GetAvailableProfessions()
  local available = {}
  for key in pairs(self:GetAvailableProfessionRanks()) do available[key] = true end
  return available
end

function SPP.Client:HasAvailableProfession(profession)
  return self:GetAvailableProfessions()[profession] == true
end

function SPP.Client:RecordCharacterRecipes(knownRecipes)
  if not ColeProfessionPlannerDB or type(knownRecipes) ~= "table" then return false end
  local name, realm, faction = characterIdentity()
  if not name or not realm then return false end
  ColeProfessionPlannerDB.characterRecipes = ColeProfessionPlannerDB.characterRecipes or {}
  local key = name .. "-" .. realm
  local existing = ColeProfessionPlannerDB.characterRecipes[key]
  local recipes = existing and type(existing.recipes) == "table" and existing.recipes or {}
  local count = 0
  for spellId, known in pairs(knownRecipes) do
    if known and type(spellId) == "number" then
      recipes[spellId] = true
      count = count + 1
    end
  end
  if count == 0 and not existing then return false end
  ColeProfessionPlannerDB.characterRecipes[key] = {
    name = name, realm = realm, faction = faction, recipes = recipes,
    updatedAt = getCurrentTime()
  }
  return true
end

function SPP.Client:GetCharactersKnowingRecipe(spellId)
  if not spellId then return {} end
  local currentName, currentRealm, faction = characterIdentity()
  local realms = connectedRealms(currentRealm)
  local found, seen = {}, {}
  local function addChar(charName, charRealm)
    if not charName then return end
    local label = (charRealm and currentRealm and charRealm ~= currentRealm)
      and (charName .. "-" .. charRealm) or charName
    if not seen[label] then
      seen[label] = true
      table.insert(found, label)
    end
  end
  if currentName and ((SPP.UI and SPP.UI.knownRecipes and SPP.UI.knownRecipes[spellId])
    or (IsSpellKnown and IsSpellKnown(spellId))
    or (IsPlayerSpell and IsPlayerSpell(spellId))) then
    addChar(currentName, currentRealm)
  end
  for _, character in pairs(ColeProfessionPlannerDB and ColeProfessionPlannerDB.characterRecipes or {}) do
    if type(character) == "table"
      and realms[character.realm]
      and (not faction or not character.faction or character.faction == faction)
      and character.recipes and character.recipes[spellId] then
      addChar(character.name, character.realm)
    end
  end
  table.sort(found, function(a, b)
    if a == currentName and b ~= currentName then return true end
    if b == currentName and a ~= currentName then return false end
    return a < b
  end)
  return found
end

function SPP.Client:IsRecipeKnownOnCurrentCharacter(spellId)
  if not spellId then return false end
  if (SPP.UI and SPP.UI.knownRecipes and SPP.UI.knownRecipes[spellId])
    or (IsSpellKnown and IsSpellKnown(spellId))
    or (IsPlayerSpell and IsPlayerSpell(spellId)) then
    return true
  end
  local currentName, currentRealm = characterIdentity()
  if not currentName or not currentRealm then return false end
  local key = currentName .. "-" .. currentRealm
  local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.characterRecipes
    and ColeProfessionPlannerDB.characterRecipes[key]
  return type(saved) == "table" and type(saved.recipes) == "table" and saved.recipes[spellId] == true or false
end

function SPP.Client:GetProfessionKeyByNameOrId(nameOrId)
  if type(nameOrId) == "number" then return PROFESSION_IDS[nameOrId] end
  if type(nameOrId) ~= "string" then return nil end
  local lowered = nameOrId:lower()
  if FALLBACK_NAMES[lowered] then return lowered end
  for key, fallback in pairs(FALLBACK_NAMES) do
    if fallback:lower() == lowered then return key end
  end
  for key, ruName in pairs(RU_PROFESSION_NAMES) do
    if ruName:lower() == lowered then return key end
  end
  for key, details in pairs(self:GetProfessions()) do
    if details.name and details.name:lower() == lowered then return key end
  end
  return nil
end

function SPP.Client:GetProfessionDisplayName(key, clientName)
  if SPP.Locale and SPP.Locale.IsRussian and SPP.Locale:IsRussian() then
    return RU_PROFESSION_NAMES[key] or clientName or FALLBACK_NAMES[key] or key:gsub("^%l", string.upper)
  end
  return clientName or FALLBACK_NAMES[key] or key:gsub("^%l", string.upper)
end

function SPP.Client:GetProfessionChoices()
  local known = self:GetProfessions()
  local choices = {}
  for _, key in ipairs(SPP.Data:GetProfessionNames()) do
    local profession = known[key]
    local displayName = self:GetProfessionDisplayName(key, profession and profession.name)
    local label = profession and string.format("%s  (%d/%d)", displayName, profession.rank, profession.maxRank)
      or displayName
    table.insert(choices, { value = key, label = label, known = profession ~= nil, rank = profession and profession.rank or 0 })
  end
  table.sort(choices, function(a, b)
    if a.known ~= b.known then return a.known end
    if a.rank ~= b.rank then return a.rank > b.rank end
    return a.label < b.label
  end)
  return choices, known
end
