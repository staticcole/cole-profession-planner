SPP.UI = SPP.UI or { offset = 0, planOffset = 0, shoppingOffset = 0, mode = "planner", recipeIcons = {}, knownRecipes = {} }

local COLORS = {
  orange = { 1, 0.5, 0 }, yellow = { 1, 0.9, 0.15 }, green = { 0.25, 0.9, 0.35 },
  gray = { 0.55, 0.55, 0.55 }, locked = { 0.45, 0.45, 0.45 }
}
local EXPANSIONS = { "Vanilla", "The Burning Crusade" }
local PRICE_TTL_SECONDS = 30 * 60
local VISIBLE_PLAN_ROWS = 7
local VISIBLE_SHOPPING_ROWS = 10
local BAR_RELATED_PROFESSIONS = { blacksmithing = true, engineering = true, jewelcrafting = true }
local ROUTE_MODES = {
  { value = "fast", label = "Fast - orange first" },
  { value = "economy", label = "Economy - green allowed" }
}

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  if time then return time() end
  return os and os.time and os.time() or 0
end

local function phaseLabel(expansion, phase)
  local client = SPP.Client:GetInfo()
  local isCurrent = expansion == client.expansion and phase == client.phase
  return "Phase " .. phase .. (isCurrent and " (auto)" or "")
end

local PROFESSION_ICONS = {
  alchemy = "Interface\\Icons\\Trade_Alchemy", blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
  cooking = "Interface\\Icons\\INV_Misc_Food_15", enchanting = "Interface\\Icons\\Trade_Engraving",
  engineering = "Interface\\Icons\\Trade_Engineering", ["first-aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
  jewelcrafting = "Interface\\Icons\\INV_Misc_Gem_01", leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
  mining = "Interface\\Icons\\Trade_Mining", tailoring = "Interface\\Icons\\Trade_Tailoring"
}

local function spellIdFromLink(link)
  return link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")) or nil
end

local function recipeIcon(recipe)
  if not recipe then return "Interface\\Icons\\INV_Misc_Note_01" end
  local spellId = recipe[SPP.R.SPELL]
  local texture = SPP.UI.recipeIcons[spellId] or SPP.UI.recipeIcons[recipe[SPP.R.NAME]]
  if texture then return texture end
  if C_Spell and C_Spell.GetSpellTexture then texture = C_Spell.GetSpellTexture(spellId) end
  if not texture and spellId and GetSpellTexture then texture = GetSpellTexture(spellId) end
  if not texture and spellId and GetSpellInfo then texture = select(3, GetSpellInfo(spellId)) end
  local output = recipe[SPP.R.OUTPUT]
  if not texture and output and C_Item and C_Item.GetItemIconByID then texture = C_Item.GetItemIconByID(output) end
  if not texture and output and GetItemIcon then texture = GetItemIcon(output) end
  local recipeItem = recipe[SPP.R.RECIPE_ITEM]
  if not texture and recipeItem and C_Item and C_Item.GetItemIconByID then texture = C_Item.GetItemIconByID(recipeItem) end
  if not texture and recipeItem and GetItemIcon then texture = GetItemIcon(recipeItem) end
  return texture or PROFESSION_ICONS[recipe[SPP.R.PROFESSION]] or "Interface\\Icons\\INV_Misc_Note_01"
end

local function itemTexture(itemId)
  local texture
  if itemId and C_Item and C_Item.GetItemIconByID then texture = C_Item.GetItemIconByID(itemId) end
  if not texture and itemId and GetItemIcon then texture = GetItemIcon(itemId) end
  return texture or "Interface\\Icons\\INV_Misc_Bag_10"
end

local function formatQuantity(quantity)
  local rounded = math.floor(quantity + 0.5)
  if math.abs(quantity - rounded) < 0.05 then return tostring(rounded) end
  return string.format("%.1f", quantity)
end

local function formatDuration(seconds, estimated)
  local total = math.max(0, math.floor((seconds or 0) + 0.5))
  local minutes = math.floor(total / 60)
  local remainder = total % 60
  local text = minutes > 0 and string.format("%dm %02ds", minutes, remainder) or (remainder .. "s")
  return estimated and ("~" .. text) or text
end

local function getStepMaterialRows(step)
  local rows = {}
  for itemId, quantity in pairs(step and step.materials or {}) do
    if quantity > 0.001 then
      table.insert(rows, { itemId = itemId, name = SPP.Data:GetItemName(itemId), quantity = quantity })
    end
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows
end

local function formatStepMaterials(step)
  local parts = {}
  if step and step.acquisitionKind == "trainer" then
    table.insert(parts, "TRAIN RECIPE")
  elseif step and step.acquisitionKind == "owned" then
    table.insert(parts, "LEARN " .. SPP.Data:GetItemName(step.recipeItem))
  elseif step and (step.acquisitionKind == "vendor" or step.acquisitionKind == "auction") then
    table.insert(parts, "BUY RECIPE: " .. SPP.Data:GetItemName(step.recipeItem or step.acquisitionItem))
  end
  for _, material in ipairs(getStepMaterialRows(step)) do
    if material.itemId ~= step.acquisitionItem then
      table.insert(parts, material.name .. " x" .. formatQuantity(material.quantity))
    end
  end
  return #parts > 0 and table.concat(parts, ", ") or "No shopping materials"
end

function SPP.UI:CacheTradeSkillIcons()
  self.recipeIcons = self.recipeIcons or {}
  self.knownRecipes = self.knownRecipes or {}
  if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillIcon then
    for index = 1, GetNumTradeSkills() do
      local name, skillType = GetTradeSkillInfo(index)
      if name and skillType ~= "header" then
        local texture = GetTradeSkillIcon(index)
        local spellId = spellIdFromLink(GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(index))
        if texture then
          self.recipeIcons[name] = texture
          if spellId then self.recipeIcons[spellId] = texture end
        end
        if spellId then self.knownRecipes[spellId] = true end
      end
    end
  end
  if GetNumCrafts and GetCraftInfo and GetCraftIcon then
    for index = 1, GetNumCrafts() do
      local name, _, craftType = GetCraftInfo(index)
      if name and craftType ~= "header" then
        local texture = GetCraftIcon(index)
        local spellId = spellIdFromLink(GetCraftRecipeLink and GetCraftRecipeLink(index))
        if texture then
          self.recipeIcons[name] = texture
          if spellId then self.recipeIcons[spellId] = texture end
        end
        if spellId then self.knownRecipes[spellId] = true end
      end
    end
  end
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
    local ok, recipeIds = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if ok and type(recipeIds) == "table" then
      for _, recipeId in ipairs(recipeIds) do
        local infoOk, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeId)
        if infoOk and type(info) == "table" then
          if info.icon then
            self.recipeIcons[recipeId] = info.icon
            if info.name then self.recipeIcons[info.name] = info.icon end
          end
          if info.learned then self.knownRecipes[recipeId] = true end
        end
      end
    end
  end
  if SPP.Client and SPP.Client.RecordCharacterRecipes then
    SPP.Client:RecordCharacterRecipes(self.knownRecipes)
  end
  if self.frame and self.frame:IsShown() then self:Refresh() end
end

local function label(parent, text, size)
  local font = parent:CreateFontString(nil, "OVERLAY", size or "GameFontHighlightSmall")
  font:SetText(text)
  return font
end

local function button(parent, text, width, height)
  local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  control:SetSize(width, height or 22)
  control:SetText(text)
  return control
end

local function constrainFontString(fontString, height, maxLines, wordWrap)
  fontString:SetHeight(height)
  if fontString.SetWordWrap then fontString:SetWordWrap(wordWrap == true) end
  if fontString.SetNonSpaceWrap then fontString:SetNonSpaceWrap(false) end
  if fontString.SetMaxLines then fontString:SetMaxLines(maxLines) end
end

local function editBox(parent, width, numeric)
  local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  edit:SetSize(width, 22)
  edit:SetAutoFocus(false)
  if numeric then edit:SetNumeric(true) end
  return edit
end

function SPP.UI:SetDropdownSelection(menu, value, text)
  if not menu then return end
  menu.selectedValue = value
  if menu.isModernDropdown then
    if text then
      if menu.OverrideText then
        menu:OverrideText(text)
      elseif menu.SetText then
        menu:SetText(text)
      end
    end
  else
    if UIDropDownMenu_SetSelectedValue then UIDropDownMenu_SetSelectedValue(menu, value) end
    if text and UIDropDownMenu_SetText then UIDropDownMenu_SetText(menu, text) end
  end
end

local function dropdown(parent, width, values, onSelect)
  if UIDropDownMenu_Initialize and UIDropDownMenu_CreateInfo and UIDropDownMenu_AddButton then
    local menu = CreateFrame("Frame", nil, parent, "UIDropDownMenuTemplate")
    UIDropDownMenu_SetWidth(menu, width)
    UIDropDownMenu_Initialize(menu, function()
      for index, value in ipairs(values()) do
        local info = UIDropDownMenu_CreateInfo()
        info.text = value.label or value
        info.value = value.value or index
        info.func = function()
          SPP.UI:SetDropdownSelection(menu, info.value, info.text)
          onSelect(info.value, info.text)
        end
        UIDropDownMenu_AddButton(info)
      end
    end)
    return menu
  end

  local ok, menu = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  if not ok or not menu then
    menu = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  end
  menu.isModernDropdown = true
  menu:SetSize(width + 16, 24)
  if menu.SetupMenu then
    menu:SetupMenu(function(_, rootDescription)
      for index, value in ipairs(values()) do
        local itemText = type(value) == "table" and value.label or tostring(value)
        local itemValue = type(value) == "table" and value.value or index
        local function isSelected() return menu.selectedValue == itemValue end
        local function setSelected()
          SPP.UI:SetDropdownSelection(menu, itemValue, itemText)
          onSelect(itemValue, itemText)
        end
        if rootDescription.CreateRadio then
          rootDescription:CreateRadio(itemText, isSelected, setSelected)
        elseif rootDescription.CreateButton then
          rootDescription:CreateButton(itemText, setSelected)
        end
      end
    end)
  end
  return menu
end

local function positionDropdown(menu, parent, classicX, classicY)
  if menu.isModernDropdown then
    menu:SetPoint("TOPLEFT", parent, "TOPLEFT", classicX + 10, classicY - 2)
  else
    menu:SetPoint("TOPLEFT", parent, "TOPLEFT", classicX, classicY)
  end
end

local function formatClientBadge(client)
  if client and client.isForever then
    return string.format("%s %s", client.label or "WoW Forever", client.version or "")
  end
  return string.format("%s %s  |  Phase %d", client.label, client.version or "", client.phase)
end

local function formatTooltipCoins(copper)
  if SPP.FormatCoinText then return SPP:FormatCoinText(copper) end
  return SPP:FormatMoney(copper)
end

local function formatSignedMoney(copper)
  if not copper then return "" end
  if copper < 0 then return "-" .. SPP:FormatMoney(-copper) end
  return "+" .. SPP:FormatMoney(copper)
end

local function formatSignedCoins(copper)
  if not copper then return "" end
  if copper < 0 then return "-" .. formatTooltipCoins(-copper) end
  return "+" .. formatTooltipCoins(copper)
end

local function setRowRecipe(row, recipe, skill)
  row.recipe = recipe
  if not recipe then row:Hide() return end
  row:Hide()
  row.map:Hide()
  local colorName = SPP.Data:GetColor(recipe, skill)
  local color = COLORS[colorName]
  row.name:SetText(recipe[SPP.R.NAME])
  row.name:SetTextColor(color[1], color[2], color[3])
  row.range:SetText(string.format("%d / %d / %d / %d", recipe[SPP.R.ORANGE], recipe[SPP.R.YELLOW], recipe[SPP.R.GREEN], recipe[SPP.R.GRAY]))
  row.source:SetText(SPP.Data:GetSourceSummary(recipe, SPP.UI.expansion, SPP.UI.phase))
  if row.profit then
    local profit = SPP.Price:GetRecipeProfit(recipe, { maxExpansion = SPP.UI.expansion, maxPhase = SPP.UI.phase })
    if profit then
      row.profit:SetText(formatSignedMoney(profit))
      if profit >= 0 then
        row.profit:SetTextColor(0.45, 1, 0.45)
      else
        row.profit:SetTextColor(1, 0.35, 0.25)
      end
    else
      row.profit:SetText("")
    end
  end
  row.icon:SetTexture(recipeIcon(recipe))
  row.mapSources = SPP.Data:GetMappableSources(recipe, SPP.UI.expansion, SPP.UI.phase)
  row.map:SetText(#row.mapSources > 1 and "Sources" or "Map")
  row.map:SetShown(#row.mapSources > 0)
  row:Show()
end

function SPP.UI:CreateRecipeRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(32)
  row:SetFrameLevel(parent:GetFrameLevel() + 1)
  row:SetPoint("TOPLEFT", 8, -30 - ((index - 1) * 34))
  row:SetPoint("TOPRIGHT", -8, -30 - ((index - 1) * 34))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

  row.background = row:CreateTexture(nil, "BACKGROUND")
  row.background:SetAllPoints()
  row.background:SetTexture("Interface\\Buttons\\WHITE8X8")
  if index % 2 == 0 then
    row.background:SetVertexColor(0.09, 0.11, 0.09, 0.72)
  else
    row.background:SetVertexColor(0.055, 0.065, 0.055, 0.72)
  end

  row.icon = row:CreateTexture(nil, "OVERLAY")
  row.icon:SetSize(26, 26)
  row.icon:SetPoint("LEFT", 2, 0)
  row.name = label(row, "")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 7, 0)
  row.name:SetSize(205, 28)
  row.name:SetJustifyH("LEFT")
  row.range = label(row, "")
  row.range:SetPoint("LEFT", 248, 0)
  row.range:SetSize(174, 28)
  row.range:SetJustifyH("LEFT")
  row.source = label(row, "")
  row.source:SetPoint("LEFT", 432, 0)
  row.source:SetPoint("RIGHT", -176, 0)
  row.source:SetHeight(28)
  row.source:SetJustifyH("LEFT")
  row.profit = label(row, "")
  row.profit:SetPoint("RIGHT", -68, 0)
  row.profit:SetWidth(104)
  row.profit:SetJustifyH("RIGHT")
  row.map = button(row, "Map", 60, 20)
  row.map:SetPoint("RIGHT", -2, 0)
  row.map:SetScript("OnClick", function()
    local ok, message = SPP.Map:OpenRecipeSources(row.recipe, SPP.UI.expansion, SPP.UI.phase, row.map)
    if message then print("|cff75c94fCole:|r " .. message) end
  end)

  row:SetScript("OnEnter", function(self)
    if not self.recipe then return end
    local recipe = self.recipe
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(recipe[SPP.R.NAME], 1, 1, 1)
    local phaseSuffix = recipe[SPP.R.PHASE_EXACT] == 1 and "" or " (assumed)"
    GameTooltip:AddLine(EXPANSIONS[recipe[SPP.R.EXPANSION]] .. " - Phase " .. recipe[SPP.R.PHASE] .. phaseSuffix, 0.7, 0.8, 1)
    for _, source in ipairs(SPP.Data:GetAvailableSources(recipe, SPP.UI.expansion, SPP.UI.phase)) do
      local expansion = EXPANSIONS[source[SPP.S.EXPANSION]] or "Unknown"
      GameTooltip:AddLine(" ")
      local isForeverClient = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo().isForever
      if not isForeverClient then
        GameTooltip:AddLine(string.format("%s - Phase %d", expansion, source[SPP.S.PHASE]), 0.45, 0.75, 1)
      end
      GameTooltip:AddLine(SPP.Data:GetSourceText(source, true), 0.9, 0.9, 0.9, true)
      local command = SPP.Map:GetTomTomCommand(source)
      if command then GameTooltip:AddLine(command, 0.45, 1, 0.45, true) end
    end
    GameTooltip:AddLine(" ")
    local reagents = recipe[SPP.R.REAGENTS]
    for i = 1, #reagents, 2 do
      GameTooltip:AddDoubleLine(SPP.Data:GetItemName(reagents[i]), "x" .. reagents[i + 1], 1, 0.82, 0, 1, 1, 1)
    end
    local priceOptions = { maxExpansion = SPP.UI.expansion, maxPhase = SPP.UI.phase }
    local cost = SPP.Price:GetRecipeCost(recipe, priceOptions)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Craft Cost", formatTooltipCoins(cost), 1, 0.82, 0, 1, 1, 1)
    local profit, details = SPP.Price:GetRecipeProfit(recipe, priceOptions)
    if profit and details then
      GameTooltip:AddDoubleLine("Auction Value", formatTooltipCoins(details.grossRevenue), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddDoubleLine("After 5% AH Cut", formatTooltipCoins(details.netRevenue), 1, 0.82, 0, 1, 1, 1)
      local marginText = details.margin and string.format(" (%s%.0f%%)", profit >= 0 and "+" or "", details.margin * 100) or ""
      local r, g, b = profit >= 0 and 0.1 or 1, profit >= 0 and 1 or 0.25, profit >= 0 and 0.1 or 0.25
      GameTooltip:AddDoubleLine("Craft Profit", formatSignedCoins(profit) .. marginText, 1, 0.82, 0, r, g, b)
    end
    local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
      and SPP.Client:GetCharactersKnowingRecipe(recipe[SPP.R.SPELL]) or {}
    if #crafters > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Known by: " .. table.concat(crafters, ", "), 0.45, 1, 0.75, true)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row.map:Hide()
  row:Hide()
  return row
end

function SPP.UI:CreatePlanRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(52)
  row:SetFrameLevel(parent:GetFrameLevel() + 1)
  row:SetPoint("TOPLEFT", 8, -30 - ((index - 1) * 58))
  row:SetPoint("TOPRIGHT", -8, -30 - ((index - 1) * 58))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.skill = label(row, "")
  row.skill:SetPoint("LEFT", 34, 0)
  row.skill:SetWidth(58)
  constrainFontString(row.skill, 14, 1, false)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(26, 26)
  row.icon:SetPoint("LEFT", 3, 0)
  row.name = label(row, "")
  row.name:SetPoint("TOPLEFT", 94, -3)
  row.name:SetPoint("TOPRIGHT", -199, -3)
  row.name:SetJustifyH("LEFT")
  constrainFontString(row.name, 14, 1, false)
  row.materials = label(row, "", "GameFontDisableSmall")
  row.materials:SetPoint("TOPLEFT", 94, -20)
  row.materials:SetPoint("TOPRIGHT", -199, -20)
  row.materials:SetJustifyH("LEFT")
  row.materials:SetTextColor(0.68, 0.74, 0.68)
  constrainFontString(row.materials, 28, 2, true)
  row.crafts = label(row, "")
  row.crafts:SetPoint("RIGHT", -151, 0)
  row.crafts:SetWidth(42)
  row.crafts:SetJustifyH("RIGHT")
  constrainFontString(row.crafts, 14, 1, false)
  row.time = label(row, "")
  row.time:SetPoint("RIGHT", -99, 0)
  row.time:SetWidth(48)
  row.time:SetJustifyH("RIGHT")
  constrainFontString(row.time, 14, 1, false)
  row.cost = label(row, "")
  row.cost:SetPoint("TOPRIGHT", -5, -5)
  row.cost:SetWidth(90)
  row.cost:SetJustifyH("RIGHT")
  constrainFontString(row.cost, 14, 1, false)
  row.flags = label(row, "", "GameFontDisableSmall")
  row.flags:SetPoint("BOTTOMRIGHT", -5, 5)
  row.flags:SetWidth(94)
  row.flags:SetJustifyH("RIGHT")
  constrainFontString(row.flags, 12, 1, false)
  row:SetScript("OnEnter", function(self)
    if not self.step then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.step.recipe[SPP.R.NAME], 1, 1, 1)
    GameTooltip:AddDoubleLine("Skill", self.step.fromSkill .. " - " .. self.step.toSkill, 0.7, 0.8, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Expected crafts", string.format("%.1f", self.step.expectedCrafts), 0.7, 0.8, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Craft time", formatDuration(self.step.craftSeconds, self.step.craftTimeEstimated), 0.7, 0.8, 1, 1, 1, 1)
    if self.step.mandatory then
      if self.step.recipe[SPP.R.REQUIRED] then
        GameTooltip:AddLine("Required reusable profession tool; planned exactly once unless it is already in the selected inventory.", 1, 0.82, 0.2, true)
      elseif (self.step.skillGain or 0) > 0 then
        GameTooltip:AddLine("Required progression craft; planned exactly once with a guaranteed skill-up.", 1, 0.82, 0.2, true)
      else
        GameTooltip:AddLine("Required progression craft; planned exactly once without assuming a skill-up at this level.", 1, 0.82, 0.2, true)
      end
    end
    if self.step.acquisitionKind then
      GameTooltip:AddLine(" ")
      if self.step.acquisitionKind == "trainer" then
        GameTooltip:AddLine("Recipe must be trained before this step.", 1, 0.82, 0.2, true)
      elseif self.step.acquisitionKind == "owned" then
        GameTooltip:AddLine("Learn " .. SPP.Data:GetItemName(self.step.recipeItem) .. " from your inventory before this step.", 1, 0.82, 0.2, true)
      elseif self.step.acquisitionKind == "vendor" then
        GameTooltip:AddLine("Buy and learn " .. SPP.Data:GetItemName(self.step.recipeItem) .. " before this step.", 1, 0.82, 0.2, true)
      elseif self.step.acquisitionKind == "auction" then
        GameTooltip:AddLine("Buy and learn " .. SPP.Data:GetItemName(self.step.recipeItem) .. "; a fresh auction listing was confirmed.", 1, 0.82, 0.2, true)
      end
      for _, source in ipairs(SPP.Data:GetAvailableSources(self.step.recipe, SPP.UI.expansion, SPP.UI.phase)) do
        GameTooltip:AddLine(SPP.Data:GetSourceText(source, false), 0.8, 0.9, 1, true)
      end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Shopping materials for this step", 1, 0.82, 0)
    local materials = getStepMaterialRows(self.step)
    if #materials == 0 then
      GameTooltip:AddLine("None; covered by bags or earlier crafted outputs.", 0.55, 0.85, 0.55, true)
    else
      for _, material in ipairs(materials) do
        GameTooltip:AddDoubleLine(material.name, "x" .. formatQuantity(material.quantity), 0.9, 0.9, 0.9, 1, 1, 1)
      end
    end
    if self.step.craftTimeEstimated then
      GameTooltip:AddLine("Time uses the 3-second fallback because the client did not expose this recipe's cast time.", 0.75, 0.75, 0.75, true)
    end
    local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
      and SPP.Client:GetCharactersKnowingRecipe(self.step.recipe[SPP.R.SPELL]) or {}
    if #crafters > 0 then
      GameTooltip:AddLine("Known by: " .. table.concat(crafters, ", "), 0.45, 1, 0.75, true)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row:SetScript("OnClick", function(self)
    if self.step and self.step.acquisitionKind then
      SPP.UI:ShowRecipeOptions(self.step.recipe)
    end
  end)
  row:Hide()
  return row
end

function SPP.UI:CreateShoppingRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(32)
  row:SetPoint("TOPLEFT", 5, -72 - ((index - 1) * 34))
  row:SetPoint("TOPRIGHT", -5, -72 - ((index - 1) * 34))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(24, 24)
  row.icon:SetPoint("LEFT", 3, 0)
  row.name = label(row, "")
  row.name:SetPoint("LEFT", 33, 0)
  row.name:SetPoint("RIGHT", -128, 0)
  row.name:SetJustifyH("LEFT")
  row.quantity = label(row, "")
  row.quantity:SetPoint("RIGHT", -88, 0)
  row.quantity:SetWidth(38)
  row.quantity:SetJustifyH("RIGHT")
  row.cost = label(row, "")
  row.cost:SetPoint("RIGHT", -6, 0)
  row.cost:SetWidth(84)
  row.cost:SetJustifyH("RIGHT")
  row:SetScript("OnEnter", function(self)
    local material = self.material
    if not material then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(material.name, 1, 1, 1)
    if material.recipe then
      GameTooltip:AddLine("Recipe required by the leveling route.", 1, 0.82, 0.2, true)
      GameTooltip:AddLine(SPP.Data:GetSourceSummary(material.recipe, SPP.UI.expansion, SPP.UI.phase), 0.8, 0.9, 1, true)
      GameTooltip:AddLine("Click to see every source and map location.", 0.45, 1, 0.45, true)
    else
      local unitPrice, provider
      if material.vendor then
        unitPrice, provider = material.vendorPrice, "Vendor"
      else
        unitPrice, provider = SPP.Price:GetUnitPrice(material.itemId)
      end
      GameTooltip:AddDoubleLine("Need to buy", "x" .. tostring(material.quantity or 0), 1, 0.82, 0, 1, 1, 1)
      if unitPrice then
        local lineCost = unitPrice * (material.quantity or 0)
        GameTooltip:AddDoubleLine("Unit Price", formatTooltipCoins(unitPrice), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Total Cost", formatTooltipCoins(lineCost), 1, 0.82, 0, 1, 1, 1)
        if provider then
          GameTooltip:AddDoubleLine("Source", provider, 1, 0.82, 0, 1, 1, 1)
        end
        local routeTotal = SPP.UI.shoppingEstimatedTotal or 0
        if routeTotal > 0 and lineCost > 0 then
          local share = (lineCost / routeTotal) * 100
          local sr, sg, sb = share >= 25 and 1 or 1, share >= 25 and 0.82 or 1, share >= 25 and 0.2 or 1
          GameTooltip:AddDoubleLine("Share of Shopping Cost", string.format("%.0f%%", share), 1, 0.82, 0, sr, sg, sb)
          if share >= 25 and not material.vendor then
            GameTooltip:AddLine("High-cost bottleneck material — consider farming or checking alt banks.", 1, 0.82, 0.2, true)
          end
        end
      else
        GameTooltip:AddLine("Price missing — scan at the Auction House.", 1, 0.25, 0.25, true)
      end
      local bagCounts = SPP.Inventory and SPP.Inventory.GetBagCounts and SPP.Inventory:GetBagCounts() or {}
      local inBags = bagCounts[material.itemId] or 0
      if inBags > 0 then
        GameTooltip:AddDoubleLine("Currently in bags", "x" .. inBags, 0.7, 0.8, 1, 0.45, 1, 0.45)
      end
      if material.vendor then
        GameTooltip:AddLine("Fixed-price profession vendor supply (excluded from AH scans).", 0.45, 1, 0.45, true)
      end
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row:SetScript("OnClick", function(self)
    if self.material and self.material.recipe then SPP.UI:ShowRecipeOptions(self.material.recipe) end
  end)
  row:Hide()
  return row
end

function SPP.UI:CreateRecipeOptionsFrame()
  if self.recipeOptionsFrame then return self.recipeOptionsFrame end
  local frame = CreateFrame("Frame", "ColeProfessionPlannerRecipeOptionsFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  frame:SetSize(700, 430)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("FULLSCREEN_DIALOG")
  frame:SetFrameLevel(100)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  if frame.SetToplevel then frame:SetToplevel(true) end
  frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
    insets = { left = 8, right = 8, top = 8, bottom = 8 }
  })
  frame:SetBackdropColor(0.025, 0.03, 0.025, 1)
  frame:SetBackdropBorderColor(0.45, 0.48, 0.42, 1)
  local solidBackground = frame:CreateTexture(nil, "BACKGROUND")
  solidBackground:SetPoint("TOPLEFT", 9, -9)
  solidBackground:SetPoint("BOTTOMRIGHT", -9, 9)
  solidBackground:SetTexture("Interface\\Buttons\\WHITE8X8")
  solidBackground:SetVertexColor(0.008, 0.012, 0.008, 1)
  frame.solidBackground = solidBackground
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta)
    local count = #(self.recipeOptionEntries or {})
    self.recipeOptionOffset = math.max(0, math.min(math.max(0, count - 6), (self.recipeOptionOffset or 0) - delta))
    self:UpdateRecipeOptionsFrame()
  end)
  local title = label(frame, "Recipe acquisition", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 18, -16)
  title:SetPoint("TOPRIGHT", -42, -16)
  title:SetJustifyH("LEFT")
  constrainFontString(title, 20, 1, false)
  frame.title = title
  frame.subtitle = label(frame, "Required route recipes first; choose Sources for trainers, vendors and distances.", "GameFontHighlightSmall")
  frame.subtitle:SetPoint("TOPLEFT", 18, -42)
  frame.subtitle:SetPoint("TOPRIGHT", -18, -42)
  frame.subtitle:SetJustifyH("LEFT")
  constrainFontString(frame.subtitle, 16, 1, false)
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -5, -5)
  frame.rows = {}
  for index = 1, 6 do
    local row = CreateFrame("Frame", nil, frame)
    row:SetHeight(48)
    row:SetPoint("TOPLEFT", 16, -70 - ((index - 1) * 50))
    row:SetPoint("TOPRIGHT", -16, -70 - ((index - 1) * 50))
    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()
    row.background:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.background:SetVertexColor(index % 2 == 0 and 0.065 or 0.035, index % 2 == 0 and 0.075 or 0.045, index % 2 == 0 and 0.065 or 0.035, 1)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = label(row, "")
    row.name:SetPoint("TOPLEFT", 40, -3)
    row.name:SetPoint("TOPRIGHT", -220, -3)
    row.name:SetJustifyH("LEFT")
    constrainFontString(row.name, 14, 1, false)
    row.details = label(row, "", "GameFontDisableSmall")
    row.details:SetPoint("TOPLEFT", 40, -20)
    row.details:SetPoint("TOPRIGHT", -100, -20)
    row.details:SetJustifyH("LEFT")
    constrainFontString(row.details, 26, 2, true)
    row.savings = label(row, "")
    row.savings:SetPoint("TOPRIGHT", -92, -3)
    row.savings:SetWidth(120)
    row.savings:SetJustifyH("RIGHT")
    constrainFontString(row.savings, 14, 1, false)
    row.sources = button(row, "Sources", 78, 22)
    row.sources:SetPoint("RIGHT", -2, 0)
    row.sources:SetScript("OnClick", function()
      if not row.entry then return end
      local ok, message = SPP.Map:OpenRecipeSources(row.entry.recipe, self.expansion, self.phase)
      if message then print("|cff75c94fCole:|r " .. message) end
    end)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function()
      if not row.entry then return end
      local recipe = row.entry.recipe
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:SetText(recipe[SPP.R.NAME], 1, 1, 1)
      if row.entry.seasonal then
        GameTooltip:AddLine("Excluded from the route until this character has learned it.", 1, 0.45, 0.25, true)
      elseif row.entry.acquisitionKind == "vendor-optional" then
        GameTooltip:AddLine("The no-travel route is active. Enable vendor trips only if this saving is worth the journey.", 1, 0.82, 0.2, true)
      elseif row.entry.acquisitionKind == "vendor-unconfirmed" then
        GameTooltip:AddLine("The route does not assume this recipe until vendor stock or an auction listing is confirmed.", 1, 0.82, 0.2, true)
      end
      for _, source in ipairs(SPP.Data:GetAvailableSources(recipe, self.expansion, self.phase)) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(SPP.Data:GetSourceText(source, true), 0.85, 0.9, 1, true)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    table.insert(frame.rows, row)
  end
  frame.search = button(frame, "Search recipe items at AH", 190, 24)
  frame.search:SetPoint("BOTTOMRIGHT", -18, 16)
  frame.search:SetScript("OnClick", function()
    local ok, message = SPP.Auctionator:SearchRecipeOpportunities(self.plan)
    self.shoppingStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.shoppingStatus:SetText(message or "")
  end)
  frame.travel = button(frame, "Allow vendor trips", 150, 24)
  frame.travel:SetPoint("BOTTOM", 0, 16)
  frame.travel:SetScript("OnClick", function()
    local focusedRecipe = self.recipeOptionsFocused
    local enabled = not (self.includeVendorRecipes and self.includeVendorRecipes:GetChecked())
    self.includeVendorRecipesValue = enabled
    ColeProfessionPlannerDB.includeVendorRecipes = enabled
    if self.includeVendorRecipes then self.includeVendorRecipes:SetChecked(enabled) end
    self:BuildPlan()
    self:ShowRecipeOptions(focusedRecipe)
  end)
  frame.count = label(frame, "")
  frame.count:SetPoint("BOTTOMLEFT", 18, 21)
  frame:Hide()
  self.recipeOptionsFrame = frame
  if UISpecialFrames then table.insert(UISpecialFrames, "ColeProfessionPlannerRecipeOptionsFrame") end
  return frame
end

local function routeAcquisitionDetails(entry, summary)
  local skill = entry.fromSkill and (" before skill " .. entry.fromSkill) or ""
  if entry.acquisitionKind == "trainer" then
    return "Train" .. skill .. " | " .. summary
  elseif entry.acquisitionKind == "vendor" then
    return "Buy " .. SPP.Data:GetItemName(entry.itemId or entry.recipe[SPP.R.RECIPE_ITEM]) .. skill .. " | " .. summary
  elseif entry.acquisitionKind == "auction" then
    return "Buy at the Auction House" .. skill .. " | Original source: " .. summary
  elseif entry.acquisitionKind == "owned" then
    return "Learn the recipe from your bags" .. skill .. " | " .. summary
  end
  return "Required" .. skill .. " | " .. summary
end

function SPP.UI:UpdateRecipeOptionsFrame()
  local frame = self.recipeOptionsFrame
  if not frame then return end
  local entries = self.recipeOptionEntries or {}
  for index, row in ipairs(frame.rows) do
    local entry = entries[(self.recipeOptionOffset or 0) + index]
    row.entry = entry
    if not entry then
      row:Hide()
    else
      local recipe = entry.recipe
      local summary = SPP.Data:GetSourceSummary(recipe, self.expansion, self.phase)
      local details
      if entry.required then
        details = routeAcquisitionDetails(entry, summary)
      elseif entry.skippedRequirement then
        details = "Skipped manually | Turn off Skip missing reqs to restore it"
      elseif entry.seasonal then
        local requirement
        for _, source in ipairs(SPP.Data:GetAvailableSources(recipe, self.expansion, self.phase)) do
          local extra = source[SPP.S.EXTRA]
          if type(extra) == "string" and extra ~= "" then requirement = extra break end
        end
        details = "Unavailable unless already learned | " .. (requirement or summary)
      elseif entry.acquisitionKind == "vendor-optional" then
        details = "Skipped: vendor travel disabled | " .. summary
      elseif entry.acquisitionKind == "vendor-unconfirmed" then
        details = (SPP.Data:IsLimitedVendorRecipe(recipe, self.expansion, self.phase) and "Limited stock not confirmed | " or "Vendor not confirmed | ") .. summary
      else
        details = "No confirmed auction listing | " .. summary
      end
      row.icon:SetTexture(recipeIcon(recipe))
      row.name:SetText(recipe[SPP.R.NAME])
      row.details:SetText(details)
      row.savings:SetText(entry.required and "Required"
        or entry.skippedRequirement and "Skipped"
        or entry.estimatedSavings and ("Save ~" .. SPP:FormatMoney(entry.estimatedSavings))
        or "Blocked")
      if entry.required then
        row.savings:SetTextColor(1, 0.82, 0.2)
      else
        row.savings:SetTextColor(1, 0.55, 0.25)
      end
      local mappableCount = #SPP.Data:GetMappableSources(recipe, self.expansion, self.phase)
      row.sources:SetEnabled(mappableCount > 0)
      row.sources:SetText(mappableCount > 1 and "Sources" or "Map")
      row:Show()
    end
  end
  local auctionCount = #(self.plan and self.plan.recipeOpportunities or {})
  frame.search:SetShown(not self.recipeOptionsFocused and auctionCount > 0)
  frame.search:SetEnabled(auctionCount > 0)
  local tripsAllowed = self.includeVendorRecipes and self.includeVendorRecipes:GetChecked()
  frame.travel:SetText(tripsAllowed and "Use no-travel route" or "Allow vendor trips")
  local hasVendorAlternative = false
  for _, entry in ipairs(entries) do
    if entry.acquisitionKind == "vendor-optional" or entry.acquisitionKind == "vendor-unconfirmed" then
      hasVendorAlternative = true
      break
    end
  end
  frame.travel:SetShown(tripsAllowed or hasVendorAlternative)
  frame.count:SetText(string.format("%d recipe%s", #entries, #entries == 1 and "" or "s"))
end

function SPP.UI:ShowRecipeOptions(focusRecipe)
  local frame = self:CreateRecipeOptionsFrame()
  self.recipeOptionsFocused = focusRecipe
  self.recipeOptionEntries, self.recipeOptionOffset = {}, 0
  local seen = {}
  local function append(entry)
    local spellId = entry.recipe and entry.recipe[SPP.R.SPELL]
    if spellId and not seen[spellId] and (not focusRecipe or entry.recipe == focusRecipe) then
      seen[spellId] = true
      table.insert(self.recipeOptionEntries, entry)
    end
  end
  for _, step in ipairs(self.plan and self.plan.steps or {}) do
    if step.acquisitionKind then
      append({
        recipe = step.recipe, itemId = step.recipeItem or step.acquisitionItem,
        fromSkill = step.fromSkill, acquisitionKind = step.acquisitionKind, required = true
      })
    end
  end
  for _, opportunity in ipairs(self.plan and self.plan.recipeOpportunities or {}) do
    append(opportunity)
  end
  for _, recipe in ipairs(self.plan and self.plan.seasonalExclusions or {}) do
    append({ recipe = recipe, seasonal = true })
  end
  for _, recipe in ipairs(self.plan and self.plan.skippedProgressionRecipes or {}) do
    append({ recipe = recipe, skippedRequirement = true })
  end
  if focusRecipe and not seen[focusRecipe[SPP.R.SPELL]] then
    append({ recipe = focusRecipe, acquisitionKind = SPP.Data:IsVendorRecipe(focusRecipe, self.expansion, self.phase)
      and "vendor" or "source", required = true })
  end
  frame.title:SetText(focusRecipe and ("How to learn: " .. focusRecipe[SPP.R.NAME]) or "Recipe acquisition")
  frame.subtitle:SetText(focusRecipe
    and "Required by this route. Sources lists valid faction and phase locations, nearest first."
    or "Required route recipes first; alternatives and seasonal exclusions follow.")
  self:UpdateRecipeOptionsFrame()
  frame:Show()
  return frame
end

function SPP.UI:GetPlanPriceFreshness(plan, now)
  if not plan or plan.priceDiscovery then return false end
  local usesAuction, auctionAgeDays = SPP.Price:GetPlanAuctionAge(plan)
  if not usesAuction then return false end
  if auctionAgeDays and auctionAgeDays >= 1 then
    return true, string.format("Auctionator prices are at least %d day%s old.", auctionAgeDays, auctionAgeDays == 1 and "" or "s")
  end
  local calculatedAt = plan.calculatedAt or 0
  local elapsed = calculatedAt > 0 and math.max(0, (now or currentTime()) - calculatedAt) or 0
  if elapsed >= PRICE_TTL_SECONDS then
    return true, string.format("Route prices were checked %d minutes ago.", math.floor(elapsed / 60))
  end
  return false
end

function SPP.UI:UpdateProfessionButton()
  if not self.openProfessionButton then return end
  local known = SPP.Client:GetProfessions()[self.profession]
  self.openProfessionButton:SetEnabled(known ~= nil)
  self.openProfessionButton:SetAlpha(known and 1 or 0.35)
  self.openProfessionIcon:SetTexture(known and known.icon or PROFESSION_ICONS[self.profession])
end

function SPP.UI:GetPricingOptions()
  local available = SPP.Client:GetAvailableProfessions()
  available[self.profession] = true
  local includeRareRecipes
  if self.includeRareRecipes then
    includeRareRecipes = self.includeRareRecipes:GetChecked() == true
  else
    includeRareRecipes = self.includeRareRecipesValue ~= false
  end
  local includeVendorRecipes
  if self.includeVendorRecipes then
    includeVendorRecipes = self.includeVendorRecipes:GetChecked() == true
  else
    includeVendorRecipes = self.includeVendorRecipesValue == true
  end
  local skipUnavailableProgression
  if self.skipUnavailableProgression then
    skipUnavailableProgression = self.skipUnavailableProgression:GetChecked() == true
  else
    skipUnavailableProgression = self.skipUnavailableProgressionValue == true
  end
  return {
    maxExpansion = self.expansion, maxPhase = self.phase,
    includeRareRecipes = includeRareRecipes,
    includeVendorRecipes = includeVendorRecipes,
    skipUnavailableProgression = skipUnavailableProgression,
    routeMode = self.routeMode == "fast" and "fast" or "economy",
    knownRecipes = self.knownRecipes, availableProfessions = available
  }
end

function SPP.UI:UpdateMiningNote()
  if not self.miningNote then return end
  if not BAR_RELATED_PROFESSIONS[self.profession] then self.miningNote:Hide() return end
  local currentMining = SPP.Client:GetProfessions().mining ~= nil
  local availableMining = SPP.Client:HasAvailableProfession("mining")
  if currentMining then
    self.miningNote:SetText("Mining available: ore smelting is included in price comparisons.")
    self.miningNote:SetTextColor(0.45, 1, 0.45)
  elseif availableMining then
    self.miningNote:SetText("Mining alt recorded: ore smelting is included in price comparisons.")
    self.miningNote:SetTextColor(0.45, 1, 0.45)
  else
    self.miningNote:SetText("No Mining recorded: bars stay direct. Log into a Mining alt once to enable ore pricing.")
    self.miningNote:SetTextColor(1, 0.82, 0.2)
  end
  self.miningNote:Show()
end

function SPP.UI:SyncProfessionSkill(force)
  local known = SPP.Client:GetProfessions()[self.profession]
  local previousSkill = self.skill
  if known then
    self.skill = known.rank or self.skill or 1
    local currentFrom = self.fromBox and tonumber(self.fromBox:GetText()) or nil
    if self.fromBox and (force or not currentFrom or currentFrom == previousSkill) then
      self.fromBox:SetText(self.skill)
    end
  end
  self:UpdateProfessionButton()
end

function SPP.UI:OpenProfession()
  local known = SPP.Client:GetProfessions()[self.profession]
  if not known then return false, "This profession is not learned" end
  if InCombatLockdown and InCombatLockdown() then return false, "Cannot open a profession during combat" end
  if C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill and known.skillLineId then
    local ok = pcall(C_TradeSkillUI.OpenTradeSkill, known.skillLineId)
    if ok then return true end
  end
  if CastSpellByName then
    local ok = pcall(CastSpellByName, known.name)
    if ok then return true end
  end
  return false, "The client could not open " .. (known.name or self.profession)
end

function SPP.UI:LoadSavedPlan(profession)
  local savedPlans = ColeProfessionPlannerDB and ColeProfessionPlannerDB.savedPlans
  local plan = SPP.Planner:RestorePlan(savedPlans and savedPlans[profession])
  if not plan then return false end
  self.profession = plan.profession
  self.expansion = plan.maxExpansion or self.expansion
  self.phase = plan.maxPhase or self.phase
  self.routeMode = plan.routeMode
  self.includeVendorRecipesValue = plan.includeVendorRecipes == true
  self.skipUnavailableProgressionValue = plan.skipUnavailableProgression == true
  self.plan, self.planMessage = plan, nil
  self.planOffset, self.shoppingOffset = 0, 0
  local client = SPP.Client:GetInfo()
  if self.expansionMenu then
    local expLabel = client.isForever and "WoW Forever" or EXPANSIONS[self.expansion]
    self:SetDropdownSelection(self.expansionMenu, self.expansion, expLabel)
  end
  if self.phaseMenu then
    self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
  end
  if self.routeModeMenu then
    self:SetDropdownSelection(self.routeModeMenu, self.routeMode,
      self.routeMode == "fast" and ROUTE_MODES[1].label or ROUTE_MODES[2].label)
  end
  if self.includeVendorRecipes then self.includeVendorRecipes:SetChecked(self.includeVendorRecipesValue) end
  if self.skipUnavailableProgression then
    self.skipUnavailableProgression:SetChecked(self.skipUnavailableProgressionValue)
  end
  if self.fromBox then self.fromBox:SetText(plan.fromSkill) end
  if self.toBox then self.toBox:SetText(plan.toSkill) end
  return true
end

function SPP.UI:SavePlan(plan)
  local saved = SPP.Planner:SerializePlan(plan)
  if not saved then return end
  ColeProfessionPlannerDB.savedPlans = ColeProfessionPlannerDB.savedPlans or {}
  ColeProfessionPlannerDB.savedPlans[plan.profession] = saved
  ColeProfessionPlannerDB.lastPlanProfession = plan.profession
  if SPP.Companion and SPP.Companion.Update then SPP.Companion:Update() end
end

function SPP.UI:Create()
  if self.frame then return end
  local client = SPP.Client:GetInfo()
  local professionChoices, knownProfessions = SPP.Client:GetProfessionChoices()
  self.profession = professionChoices[1] and professionChoices[1].value or "alchemy"
  self.expansion = client.expansion
  self.phase = client.phase
  self.skill = knownProfessions[self.profession] and knownProfessions[self.profession].rank or 1
  self.routeMode = ColeProfessionPlannerDB.routeMode == "fast" and "fast" or "economy"
  self.useBagsValue = ColeProfessionPlannerDB.useBags ~= false
  self.includeRareRecipesValue = ColeProfessionPlannerDB.includeRareRecipes ~= false
  self.includeVendorRecipesValue = ColeProfessionPlannerDB.includeVendorRecipes == true
  self.skipUnavailableProgressionValue = ColeProfessionPlannerDB.skipUnavailableProgression == true
  self:LoadSavedPlan(ColeProfessionPlannerDB.lastPlanProfession)

  local frame = CreateFrame("Frame", "ColeProfessionPlannerFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  self.frame = frame
  frame:SetSize(1050, 620)
  local savedPos = ColeProfessionPlannerDB and ColeProfessionPlannerDB.windowPos
  if type(savedPos) == "table" and savedPos.point and savedPos.x and savedPos.y then
    frame:SetPoint(savedPos.point, UIParent, savedPos.relativePoint or savedPos.point, savedPos.x, savedPos.y)
  else
    frame:SetPoint("CENTER")
  end
  frame:SetFrameStrata("DIALOG")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(selfFrame)
    selfFrame:StopMovingOrSizing()
    if ColeProfessionPlannerDB and selfFrame.GetPoint then
      local point, _, relativePoint, x, y = selfFrame:GetPoint()
      if point and x and y then
        ColeProfessionPlannerDB.windowPos = {
          point = point, relativePoint = relativePoint,
          x = math.floor(x + 0.5), y = math.floor(y + 0.5)
        }
      end
    end
  end)
  frame:SetScript("OnUpdate", function(_, elapsed)
    self.freshnessElapsed = (self.freshnessElapsed or 0) + elapsed
    if self.freshnessElapsed >= 30 then
      self.freshnessElapsed = 0
      self:UpdatePriceFreshness()
    end
  end)
  frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24,
    insets = { left = 8, right = 8, top = 8, bottom = 8 }
  })
  frame:SetBackdropColor(0.025, 0.03, 0.025, 1)
  frame:SetBackdropBorderColor(0.45, 0.48, 0.42, 1)
  local background = frame:CreateTexture(nil, "BACKGROUND")
  background:SetPoint("TOPLEFT", 9, -9)
  background:SetPoint("BOTTOMRIGHT", -9, 9)
  background:SetTexture("Interface\\Buttons\\WHITE8X8")
  background:SetVertexColor(0.025, 0.03, 0.025, 0.97)
  self.background = background
  frame:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "ColeProfessionPlannerFrame") end

  local title = label(frame, "Cole Profession Planner", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 18, -17)
  local clientBadge = CreateFrame("Frame", nil, frame)
  clientBadge:SetSize(280, 18)
  clientBadge:SetPoint("TOPRIGHT", -42, -18)
  clientBadge:EnableMouse(true)
  self.clientLabel = label(clientBadge, formatClientBadge(client))
  self.clientLabel:SetPoint("RIGHT", 0, 0)
  self.clientLabel:SetJustifyH("RIGHT")
  self.clientLabel:SetTextColor(0.55, 0.85, 0.45)
  clientBadge:SetScript("OnEnter", function(badge)
    local currentClient = SPP.Client:GetInfo()
    GameTooltip:SetOwner(badge, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Client detection")
    GameTooltip:AddLine("Build: " .. tostring(currentClient.build), 1, 1, 1)
    GameTooltip:AddLine("Interface: " .. tostring(currentClient.interface), 1, 1, 1)
    if not currentClient.isForever then
      GameTooltip:AddLine("Phase: " .. tostring(currentClient.phaseBasis), 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  clientBadge:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.clientBadge = clientBadge
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -5, -5)

  self.planTab = button(frame, "Planner", 100, 24)
  self.planTab:SetPoint("TOPLEFT", 18, -48)
  self.browserTab = button(frame, "Recipe library", 112, 24)
  self.browserTab:SetPoint("LEFT", self.planTab, "RIGHT", 4, 0)
  self.planTab:SetScript("OnClick", function() SPP.UI:SetMode("planner") end)
  self.browserTab:SetScript("OnClick", function() SPP.UI:SetMode("browser") end)

  self.provider = label(frame, "")
  self.provider:SetPoint("TOPRIGHT", -286, -55)
  self.provider:SetTextColor(0.55, 0.75, 1)
  self.fullScanButton = button(frame, "Scan Full AH", 104, 24)
  self.fullScanButton:SetPoint("TOPRIGHT", -176, -48)
  self.fullScanButton:SetScript("OnClick", function()
    local ok, message
    if SPP.VanillaScanner and SPP.VanillaScanner:IsScanning() then
      ok, message = SPP.VanillaScanner:Cancel("stopped by user")
    else
      ok, message = SPP.VanillaScanner:StartFullScan()
    end
    self.planError:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.planError:SetText(message or "")
  end)
  self.fullScanButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Scan entire Auction House")
    GameTooltip:AddLine("Updates prices for all recipes, craft pages, profit margins, and item tooltips without Auctionator.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.fullScanButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.refreshPricesButton = button(frame, "Refresh range prices", 154, 24)
  self.refreshPricesButton:SetPoint("TOPRIGHT", -18, -48)
  self.refreshPricesButton:SetScript("OnClick", function()
    local refreshPlan, buildMessage = self:BuildFullRefreshPlan()
    local ok, message
    if refreshPlan then
      ok, message = SPP.Auctionator:RefreshPrices(refreshPlan)
    else
      ok, message = false, buildMessage
    end
    self.planError:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.planError:SetText(message or "")
  end)
  self.refreshPricesButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Refresh prices for the selected range")
    GameTooltip:AddLine("Scans materials and unknown recipe items only for recipes that can give skill between From and To.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.refreshPricesButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.refreshPricesButton:SetEnabled(true)

  self.browserPanel = CreateFrame("Frame", nil, frame)
  self.browserPanel:SetPoint("TOPLEFT", 16, -82)
  self.browserPanel:SetPoint("BOTTOMRIGHT", -16, 16)
  self.browserPanel:EnableMouseWheel(true)
  self.browserPanel:SetScript("OnMouseWheel", function(_, delta)
    local count = #(self.filtered or {})
    self.offset = math.max(0, math.min(math.max(0, count - 12), self.offset - delta * 3))
    self:UpdateBrowserRows()
  end)
  self.search = editBox(self.browserPanel, 154, false)
  self.search:SetPoint("TOPLEFT", 4, -2)
  self.search:SetScript("OnTextChanged", function() self.offset = 0 self:UpdateBrowser() end)
  self.search:SetScript("OnEnterPressed", function(control) control:ClearFocus() end)
  self.search:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
  self.browserSort = self.browserSort or "skill"
  self.browserSortButton = button(self.browserPanel, "Sort: Skill", 84, 22)
  self.browserSortButton:SetPoint("LEFT", self.search, "RIGHT", 6, 0)
  self.browserSortButton:SetScript("OnClick", function(control)
    self.browserSort = self.browserSort == "profit" and "skill" or "profit"
    control:SetText(self.browserSort == "profit" and "Sort: Profit" or "Sort: Skill")
    self.offset = 0
    self:UpdateBrowser()
  end)
  local rangeHeader = label(self.browserPanel, "Orange / Yellow / Green / Gray")
  rangeHeader:SetPoint("TOPLEFT", 256, -7)
  rangeHeader:SetSize(174, 18)
  rangeHeader:SetJustifyH("LEFT")
  local sourceHeader = label(self.browserPanel, "Source")
  sourceHeader:SetPoint("TOPLEFT", 440, -7)
  sourceHeader:SetSize(250, 18)
  sourceHeader:SetJustifyH("LEFT")
  local profitHeader = label(self.browserPanel, "Net profit")
  profitHeader:SetPoint("TOPRIGHT", -76, -7)
  profitHeader:SetSize(104, 18)
  profitHeader:SetJustifyH("RIGHT")
  self.recipeRows = {}
  for i = 1, 12 do self.recipeRows[i] = self:CreateRecipeRow(self.browserPanel, i) end
  self.browserCount = label(self.browserPanel, "")
  self.browserCount:SetPoint("BOTTOMLEFT", 6, 1)

  self.planPanel = CreateFrame("Frame", nil, frame)
  self.planPanel:SetPoint("TOPLEFT", 16, -82)
  self.planPanel:SetPoint("BOTTOMRIGHT", -16, 16)

  self.settingsPanel = CreateFrame("Frame", nil, self.planPanel)
  self.settingsPanel:SetPoint("TOPLEFT")
  self.settingsPanel:SetPoint("BOTTOMLEFT")
  self.settingsPanel:SetWidth(220)
  local settingsSeparator = self.planPanel:CreateTexture(nil, "BORDER")
  settingsSeparator:SetPoint("TOPLEFT", self.settingsPanel, "TOPRIGHT", 2, 0)
  settingsSeparator:SetPoint("BOTTOMLEFT", self.settingsPanel, "BOTTOMRIGHT", 2, 0)
  settingsSeparator:SetWidth(1)
  settingsSeparator:SetTexture("Interface\\Buttons\\WHITE8X8")
  settingsSeparator:SetVertexColor(0.28, 0.32, 0.27, 0.8)

  self.shoppingPanel = CreateFrame("Frame", nil, self.planPanel)
  self.shoppingPanel:SetPoint("TOPRIGHT")
  self.shoppingPanel:SetPoint("BOTTOMRIGHT")
  self.shoppingPanel:SetWidth(278)
  self.shoppingPanel:EnableMouseWheel(true)
  self.shoppingPanel:SetScript("OnMouseWheel", function(_, delta)
    local count = self.shoppingRowsData and #self.shoppingRowsData or 0
    self.shoppingOffset = math.max(0, math.min(math.max(0, count - VISIBLE_SHOPPING_ROWS), self.shoppingOffset - delta * 3))
    self:UpdateShoppingRows()
  end)
  local shoppingSeparator = self.planPanel:CreateTexture(nil, "BORDER")
  shoppingSeparator:SetPoint("TOPRIGHT", self.shoppingPanel, "TOPLEFT", -2, 0)
  shoppingSeparator:SetPoint("BOTTOMRIGHT", self.shoppingPanel, "BOTTOMLEFT", -2, 0)
  shoppingSeparator:SetWidth(1)
  shoppingSeparator:SetTexture("Interface\\Buttons\\WHITE8X8")
  shoppingSeparator:SetVertexColor(0.28, 0.32, 0.27, 0.8)

  self.routePanel = CreateFrame("Frame", nil, self.planPanel)
  self.routePanel:SetPoint("TOPLEFT", self.settingsPanel, "TOPRIGHT", 8, 0)
  self.routePanel:SetPoint("BOTTOMRIGHT", self.shoppingPanel, "BOTTOMLEFT", -8, 0)
  self.routePanel:EnableMouseWheel(true)
  self.routePanel:SetScript("OnMouseWheel", function(_, delta)
    local count = self.plan and #self.plan.steps or 0
    self.planOffset = math.max(0, math.min(math.max(0, count - VISIBLE_PLAN_ROWS), self.planOffset - delta * 3))
    self:UpdatePlanRows()
  end)

  local settingsTitle = label(self.settingsPanel, "Plan profession", "GameFontNormal")
  settingsTitle:SetPoint("TOPLEFT", 10, -8)

  local professionValues = function()
    return SPP.Client:GetProfessionChoices()
  end
  self.professionMenu = dropdown(self.settingsPanel, 145, professionValues, function(value)
    self.plan = nil
    self.profession = value
    self.skill = 1
    self:SyncProfessionSkill(true)
    self:LoadSavedPlan(value)
    self.offset, self.planOffset, self.shoppingOffset = 0, 0, 0
    self:Refresh()
  end)
  positionDropdown(self.professionMenu, self.settingsPanel, 38, -31)
  local selectedProfessionLabel = "Alchemy"
  for _, choice in ipairs(professionChoices) do
    if choice.value == self.profession then selectedProfessionLabel = choice.label break end
  end
  self:SetDropdownSelection(self.professionMenu, self.profession, selectedProfessionLabel)
  self.openProfessionButton = CreateFrame("Button", nil, self.settingsPanel, "UIPanelButtonTemplate")
  self.openProfessionButton:SetSize(26, 26)
  self.openProfessionButton:SetPoint("TOPLEFT", 8, -32)
  self.openProfessionIcon = self.openProfessionButton:CreateTexture(nil, "ARTWORK")
  self.openProfessionIcon:SetSize(18, 18)
  self.openProfessionIcon:SetPoint("CENTER")
  self.openProfessionButton:SetScript("OnClick", function()
    local ok, message = self:OpenProfession()
    if not ok and message then print("|cff75c94fCole:|r " .. message) end
  end)
  self.openProfessionButton:SetScript("OnEnter", function(control)
    local known = SPP.Client:GetProfessions()[self.profession]
    GameTooltip:SetOwner(control, "ANCHOR_BOTTOM")
    GameTooltip:SetText(known and ("Open " .. known.name) or "Profession not learned")
    GameTooltip:Show()
  end)
  self.openProfessionButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self:UpdateProfessionButton()

  local yShift = client.isForever and 72 or 0
  if not client.isForever then
    self.expansionMenu = dropdown(self.settingsPanel, 174, function() return EXPANSIONS end, function(value)
      self.expansion = value
      self.phase = SPP.Client:GetDefaultPhase(value)
      if self.phaseMenu then
        self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
      end
      self.offset, self.plan = 0, nil
      self:Refresh()
    end)
    positionDropdown(self.expansionMenu, self.settingsPanel, 0, -70)
    self:SetDropdownSelection(self.expansionMenu, self.expansion, EXPANSIONS[self.expansion])

    self.phaseMenu = dropdown(self.settingsPanel, 174, function()
      local maxPhase = self.expansion == 1 and 6 or self.expansion == 2 and 5 or 4
      local values = {}
      for phase = 1, maxPhase do table.insert(values, { value = phase, label = phaseLabel(self.expansion, phase) }) end
      return values
    end, function(value)
      self.phase = value
      self.offset, self.plan = 0, nil
      self:Refresh()
    end)
    positionDropdown(self.phaseMenu, self.settingsPanel, 0, -105)
    self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
  else
    self.expansionMenu = nil
    self.phaseMenu = nil
  end

  local fromLabel = label(self.settingsPanel, "From")
  fromLabel:SetPoint("TOPLEFT", 10, -151 + yShift)
  self.fromBox = editBox(self.settingsPanel, 50, true)
  self.fromBox:SetPoint("LEFT", fromLabel, "RIGHT", 7, 0)
  self.fromBox:SetText(self.plan and self.plan.fromSkill or self.skill)
  self.fromBox:SetScript("OnEnterPressed", function(control) control:ClearFocus() self:BuildPlan() end)
  self.fromBox:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
  local toLabel = label(self.settingsPanel, "To")
  toLabel:SetPoint("LEFT", self.fromBox, "RIGHT", 14, 0)
  self.toBox = editBox(self.settingsPanel, 50, true)
  self.toBox:SetPoint("LEFT", toLabel, "RIGHT", 7, 0)
  self.toBox:SetText(self.plan and self.plan.toSkill or client.maxSkill)
  self.toBox:SetScript("OnEnterPressed", function(control) control:ClearFocus() self:BuildPlan() end)
  self.toBox:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)

  local modeLabel = label(self.settingsPanel, "Calculation mode")
  modeLabel:SetPoint("TOPLEFT", 10, -184 + yShift)
  self.routeModeMenu = dropdown(self.settingsPanel, 174, function() return ROUTE_MODES end, function(value)
    self.routeMode = value == "fast" and "fast" or "economy"
    ColeProfessionPlannerDB.routeMode = self.routeMode
    self.plan, self.planMessage = nil, nil
    self.planOffset, self.shoppingOffset = 0, 0
    self:Refresh()
  end)
  positionDropdown(self.routeModeMenu, self.settingsPanel, 0, -199 + yShift)
  self:SetDropdownSelection(self.routeModeMenu, self.routeMode,
    self.routeMode == "fast" and ROUTE_MODES[1].label or ROUTE_MODES[2].label)
  local hookOrSet = self.routeModeMenu.HookScript or self.routeModeMenu.SetScript
  hookOrSet(self.routeModeMenu, "OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Calculation mode")
    GameTooltip:AddLine("Fast favors guaranteed orange skill-ups and shorter craft time.", 1, 1, 1, true)
    GameTooltip:AddLine("Economy allows green recipes and minimizes the full material cost.", 0.75, 0.9, 0.75, true)
    GameTooltip:Show()
  end)
  hookOrSet(self.routeModeMenu, "OnLeave", function() GameTooltip:Hide() end)

  self.useBags = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.useBags:SetSize(24, 24)
  self.useBags:SetPoint("TOPLEFT", 7, -240 + yShift)
  self.useBags:SetChecked(self.useBagsValue)
  self.useBagsLabel = label(self.settingsPanel, "Bags/bank")
  self.useBagsLabel:SetPoint("LEFT", self.useBags, "RIGHT", 2, 0)
  self.useBagsLabel:SetWidth(150)
  self.useBagsLabel:SetJustifyH("LEFT")
  self.useBags:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.useBagsValue = enabled
    ColeProfessionPlannerDB.useBags = enabled
  end)
  self.useBags:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Use current bags and bank")
    local provider = SPP.Inventory:GetAltProviderName()
    GameTooltip:AddLine(provider and ("Bank cache: " .. provider) or "Current bags are available; install Baganator or Bagnon to include the bank while away from it.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.useBags:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.useAlts = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.useAlts:SetSize(24, 24)
  self.useAlts:SetPoint("TOPLEFT", 7, -269 + yShift)
  self.useAlts:SetChecked(ColeProfessionPlannerDB.useAltInventory == true)
  self.useAltsLabel = label(self.settingsPanel, "Alts/banks")
  self.useAltsLabel:SetPoint("LEFT", self.useAlts, "RIGHT", 2, 0)
  self.useAltsLabel:SetWidth(150)
  self.useAltsLabel:SetJustifyH("LEFT")
  self.useAlts:SetScript("OnClick", function(control)
    ColeProfessionPlannerDB.useAltInventory = control:GetChecked() == true
  end)
  self.useAlts:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Use alt bags and banks")
    local provider = SPP.Inventory:GetAltProviderName()
    GameTooltip:AddLine(provider and ("Inventory cache: " .. provider) or "Install Baganator or Bagnon to cache alt inventory.", 1, 1, 1, true)
    GameTooltip:AddLine("The current character is excluded to avoid counting its bags twice.", 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
  end)
  self.useAlts:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.includeRareRecipes = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.includeRareRecipes:SetSize(24, 24)
  self.includeRareRecipes:SetPoint("TOPLEFT", 7, -298 + yShift)
  self.includeRareRecipes:SetChecked(self.includeRareRecipesValue)
  self.includeRareRecipesLabel = label(self.settingsPanel, "Auction recipes")
  self.includeRareRecipesLabel:SetPoint("LEFT", self.includeRareRecipes, "RIGHT", 2, 0)
  self.includeRareRecipes:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.includeRareRecipesValue = enabled
    ColeProfessionPlannerDB.includeRareRecipes = enabled
  end)
  self.includeRareRecipes:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Consider unknown recipes")
    GameTooltip:AddLine("An unknown drop, quest or reputation recipe is used only after a fresh Auctionator scan confirms at least one copy for sale.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.includeRareRecipes:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.includeVendorRecipes = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.includeVendorRecipes:SetSize(24, 24)
  self.includeVendorRecipes:SetPoint("TOPLEFT", 7, -327 + yShift)
  self.includeVendorRecipes:SetChecked(self.includeVendorRecipesValue)
  self.includeVendorRecipesLabel = label(self.settingsPanel, "Vendor trips")
  self.includeVendorRecipesLabel:SetPoint("LEFT", self.includeVendorRecipes, "RIGHT", 2, 0)
  self.includeVendorRecipes:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.includeVendorRecipesValue = enabled
    ColeProfessionPlannerDB.includeVendorRecipes = enabled
    if self.plan and not self.plan.priceDiscovery then self:BuildPlan() end
  end)
  self.includeVendorRecipes:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Allow vendor trips")
    GameTooltip:AddLine("Off builds a fallback route without traveling for unknown vendor recipes.", 1, 1, 1, true)
    GameTooltip:AddLine("Recipe options shows the possible savings and mapped source. Learned recipes and confirmed auction copies remain usable.", 0.75, 0.9, 0.75, true)
    GameTooltip:Show()
  end)
  self.includeVendorRecipes:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.skipUnavailableProgression = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.skipUnavailableProgression:SetSize(24, 24)
  self.skipUnavailableProgression:SetPoint("TOPLEFT", 7, -356 + yShift)
  self.skipUnavailableProgression:SetChecked(self.skipUnavailableProgressionValue)
  self.skipUnavailableProgressionLabel = label(self.settingsPanel, "Skip missing reqs")
  self.skipUnavailableProgressionLabel:SetPoint("LEFT", self.skipUnavailableProgression, "RIGHT", 2, 0)
  self.skipUnavailableProgressionLabel:SetWidth(150)
  self.skipUnavailableProgressionLabel:SetJustifyH("LEFT")
  self.skipUnavailableProgression:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.skipUnavailableProgressionValue = enabled
    ColeProfessionPlannerDB.skipUnavailableProgression = enabled
    if self.plan then self:BuildPlan() end
  end)
  self.skipUnavailableProgression:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Skip missing required recipes")
    GameTooltip:AddLine("Builds a fallback route without unlearned progression formulas that are not in the selected inventory.", 1, 1, 1, true)
    GameTooltip:AddLine("Skipped requirements remain listed in Recipe options so you can restore them later.", 1, 0.82, 0.2, true)
    GameTooltip:Show()
  end)
  self.skipUnavailableProgression:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.buildButton = button(self.settingsPanel, "Calculate route", 188, 28)
  self.buildButton:SetPoint("TOPLEFT", 10, -393 + yShift)
  self.buildButton:SetScript("OnClick", function() self:BuildPlan() end)

  self.totalLabel = label(self.settingsPanel, "")
  self.totalLabel:SetPoint("TOPLEFT", 10, -435 + yShift)
  self.totalLabel:SetWidth(190)
  self.totalLabel:SetJustifyH("LEFT")
  self.totalLabel:SetFontObject("GameFontNormal")
  self.selectionLabel = label(self.settingsPanel, "", "GameFontDisableSmall")
  self.selectionLabel:SetPoint("TOPLEFT", 10, -458 + yShift)
  self.selectionLabel:SetWidth(190)
  self.selectionLabel:SetJustifyH("LEFT")
  self.miningNote = label(self.settingsPanel, "")
  self.miningNote:SetPoint("TOPLEFT", 10, -493 + yShift)
  self.miningNote:SetWidth(190)
  self.miningNote:SetJustifyH("LEFT")
  self:UpdateMiningNote()

  local routeTitle = label(self.routePanel, "Leveling route", "GameFontNormal")
  routeTitle:SetPoint("TOPLEFT", 8, -8)
  local planSkillHeader = label(self.routePanel, "Skill")
  planSkillHeader:SetPoint("TOPLEFT", 12, -34)
  local planRecipeHeader = label(self.routePanel, "Recipe and materials")
  planRecipeHeader:SetPoint("TOPLEFT", 102, -34)
  local planCraftHeader = label(self.routePanel, "Crafts")
  planCraftHeader:SetPoint("TOPRIGHT", -151, -34)
  local planTimeHeader = label(self.routePanel, "Time")
  planTimeHeader:SetPoint("TOPRIGHT", -101, -34)
  local planCostHeader = label(self.routePanel, "Cost")
  planCostHeader:SetPoint("TOPRIGHT", -8, -34)
  self.planRows = {}
  for i = 1, VISIBLE_PLAN_ROWS do
    self.planRows[i] = self:CreatePlanRow(self.routePanel, i)
    self.planRows[i]:ClearAllPoints()
    self.planRows[i]:SetPoint("TOPLEFT", 4, -48 - ((i - 1) * 58))
    self.planRows[i]:SetPoint("TOPRIGHT", -4, -48 - ((i - 1) * 58))
  end
  self.planError = label(self.routePanel, "")
  self.planError:SetPoint("BOTTOMLEFT", 6, 2)
  self.planError:SetPoint("BOTTOMRIGHT", -6, 2)
  self.planError:SetTextColor(1, 0.35, 0.25)

  local shoppingTitle = label(self.shoppingPanel, "Shopping list", "GameFontNormal")
  shoppingTitle:SetPoint("TOPLEFT", 8, -8)
  self.shoppingTotal = label(self.shoppingPanel, "")
  self.shoppingTotal:SetPoint("TOPLEFT", 8, -29)
  self.shoppingTotal:SetPoint("TOPRIGHT", -8, -29)
  self.shoppingTotal:SetJustifyH("LEFT")
  self.shoppingTotal:SetFontObject("GameFontNormal")
  local materialHeader = label(self.shoppingPanel, "Material")
  materialHeader:SetPoint("TOPLEFT", 38, -56)
  local quantityHeader = label(self.shoppingPanel, "Need")
  quantityHeader:SetPoint("TOPRIGHT", -91, -56)
  local materialCostHeader = label(self.shoppingPanel, "Cost")
  materialCostHeader:SetPoint("TOPRIGHT", -8, -56)
  self.shoppingRows = {}
  for i = 1, VISIBLE_SHOPPING_ROWS do self.shoppingRows[i] = self:CreateShoppingRow(self.shoppingPanel, i) end
  self.shoppingStatus = label(self.shoppingPanel, "")
  self.shoppingStatus:SetPoint("BOTTOMLEFT", 7, 64)
  self.shoppingStatus:SetPoint("BOTTOMRIGHT", -7, 64)
  self.shoppingStatus:SetHeight(38)
  self.shoppingStatus:SetJustifyH("LEFT")
  self.shoppingStatus:SetTextColor(1, 0.35, 0.25)

  self.listButton = button(self.shoppingPanel, "Create list", 124, 24)
  self.listButton:SetPoint("BOTTOMLEFT", 7, 35)
  self.listButton:SetScript("OnClick", function()
    local hasAuctionator = SPP.Auctionator and SPP.Auctionator.HasAuctionatorSearch and SPP.Auctionator:HasAuctionatorSearch()
    local ok, message
    if hasAuctionator then
      ok, message = SPP.Auctionator:CreateList(self.plan)
    elseif SPP.VanillaScanner and SPP.VanillaScanner:IsScanning() then
      ok, message = SPP.VanillaScanner:Cancel("stopped by user")
    else
      ok, message = SPP.VanillaScanner:StartFullScan()
    end
    self.shoppingStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.shoppingStatus:SetText(message or "")
  end)
  self.recipeSearchButton = button(self.shoppingPanel, "Recipe options", 124, 24)
  self.recipeSearchButton:SetPoint("BOTTOMRIGHT", -7, 35)
  self.recipeSearchButton:SetScript("OnClick", function()
    self:ShowRecipeOptions()
  end)
  self.recipeSearchButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_TOP")
    GameTooltip:SetText("Recipe acquisition options")
    GameTooltip:AddLine("Shows vendor stock checks, mapped sources, auction alternatives and seasonal recipes excluded from the route.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.recipeSearchButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.searchButton = button(self.shoppingPanel, "Search at Auction House", 250, 26)
  self.searchButton:SetPoint("BOTTOM", 0, 6)
  self.searchButton:SetScript("OnClick", function()
    local ok, message = SPP.Auctionator:Search(self.plan)
    self.shoppingStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.shoppingStatus:SetText(message or "")
  end)

  self:SetMode("planner")
end

function SPP.UI:SetMode(mode)
  self.mode = mode == "browser" and "browser" or "planner"
  self.browserPanel:SetShown(self.mode == "browser")
  self.planPanel:SetShown(self.mode == "planner")
  if self.planTab and self.planTab.LockHighlight then
    if self.mode == "planner" then self.planTab:LockHighlight() else self.planTab:UnlockHighlight() end
  end
  if self.browserTab and self.browserTab.LockHighlight then
    if self.mode == "browser" then self.browserTab:LockHighlight() else self.browserTab:UnlockHighlight() end
  end
  self:Refresh()
end

function SPP.UI:UpdateBrowser()
  self.filtered = {}
  local query = self.search and self.search:GetText():lower() or ""
  for _, recipe in ipairs(SPP.Data.professions[self.profession] or {}) do
    if SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], self.expansion, self.phase) then
      local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
        and SPP.Client:GetCharactersKnowingRecipe(recipe[SPP.R.SPELL]) or {}
      local haystack = (recipe[SPP.R.NAME] .. " " .. SPP.Data:GetSourceSummary(recipe, self.expansion, self.phase)
        .. (#crafters > 0 and (" " .. table.concat(crafters, " ")) or "")):lower()
      if query == "" or haystack:find(query, 1, true) then table.insert(self.filtered, recipe) end
    end
  end
  if self.browserSort == "profit" then
    local priceOptions = { maxExpansion = self.expansion, maxPhase = self.phase }
    local profitBySpell = {}
    for _, recipe in ipairs(self.filtered) do
      profitBySpell[recipe[SPP.R.SPELL]] = SPP.Price:GetRecipeProfit(recipe, priceOptions)
    end
    table.sort(self.filtered, function(a, b)
      local pa, pb = profitBySpell[a[SPP.R.SPELL]], profitBySpell[b[SPP.R.SPELL]]
      if (pa ~= nil) ~= (pb ~= nil) then return pa ~= nil end
      if pa and pb and pa ~= pb then return pa > pb end
      if a[SPP.R.LEARN] == b[SPP.R.LEARN] then return a[SPP.R.NAME] < b[SPP.R.NAME] end
      return a[SPP.R.LEARN] < b[SPP.R.LEARN]
    end)
  else
    table.sort(self.filtered, function(a, b)
      if a[SPP.R.LEARN] == b[SPP.R.LEARN] then return a[SPP.R.NAME] < b[SPP.R.NAME] end
      return a[SPP.R.LEARN] < b[SPP.R.LEARN]
    end)
  end
  self.offset = math.min(self.offset, math.max(0, #self.filtered - 12))
  self:UpdateBrowserRows()
end

function SPP.UI:UpdateBrowserRows()
  local filtered = self.filtered or {}
  for index, row in ipairs(self.recipeRows) do setRowRecipe(row, filtered[self.offset + index], self.skill) end
  self.browserCount:SetText(string.format("%d recipes", #filtered))
end

function SPP.UI:BuildPlan()
  self.planError:SetTextColor(1, 0.35, 0.25)
  local fromSkill = tonumber(self.fromBox:GetText()) or 1
  local toSkill = tonumber(self.toBox:GetText()) or (self.expansion == 1 and 300 or 375)
  local options = self:GetPricingOptions()
  local candidateItems
  if self.useBags:GetChecked() or self.useAlts:GetChecked() then
    candidateItems = SPP.Planner:GetInventoryFilter(self.profession, fromSkill, toSkill, options)
  end
  local inventory, currentInventory
  if self.useBags:GetChecked() then
    currentInventory = SPP.Inventory:GetBagCounts()
    local bankCounts = SPP.Inventory:GetCurrentBankCounts(candidateItems)
    currentInventory = SPP.Inventory:Merge(currentInventory, bankCounts)
    inventory = SPP.Inventory:Copy(currentInventory)
  end
  local altInfo
  if self.useAlts:GetChecked() then
    local altCounts
    altCounts, altInfo = SPP.Inventory:GetAltCounts(candidateItems)
    inventory = SPP.Inventory:Merge(inventory, altCounts)
    self.useAltsLabel:SetText("Alts/banks " .. SPP.Inventory:GetRelevantCount(altCounts))
  else
    self.useAltsLabel:SetText("Alts/banks")
  end
  options.inventory = inventory
  local plan, message, priceScan = SPP.Planner:Build(self.profession, fromSkill, toSkill, options)
  if plan then
    plan.restored = false
    self:SavePlan(plan)
  end
  self.plan, self.planMessage = plan or priceScan, message
  if self.useBags:GetChecked() then
    self.useBagsLabel:SetText("Bags/bank " .. SPP.Inventory:GetRelevantCount(currentInventory))
  else
    self.useBagsLabel:SetText("Bags/bank")
  end
  local altProviderMissing = self.useAlts:GetChecked() and altInfo and not altInfo.provider
  self.planOffset, self.shoppingOffset = 0, 0
  self:UpdatePlanRows()
  self:UpdateShoppingRows()
  if altProviderMissing then
    local status = self.shoppingStatus or self.planError
    status:SetTextColor(1, 0.82, 0.2)
    status:SetText("Alt inventory needs Baganator or Bagnon; the route used current bags only.")
  end
end

function SPP.UI:BuildFullRefreshPlan()
  local fromSkill = tonumber(self.fromBox:GetText()) or 1
  local toSkill = tonumber(self.toBox:GetText()) or (self.expansion == 1 and 300 or 375)
  if fromSkill < 1 or toSkill <= fromSkill or toSkill > (self.expansion == 1 and 300 or 375) then
    return nil, "Choose a valid From/To range before refreshing prices"
  end
  local options = self:GetPricingOptions()
  local refreshShopping = SPP.Planner:BuildRefreshShopping(self.profession, fromSkill, toSkill, options)
  if not next(refreshShopping) then return nil, "No eligible recipe materials in this range" end
  local existingPlan = self.plan
  local planMatchesRange = existingPlan
    and existingPlan.profession == self.profession
    and existingPlan.fromSkill == fromSkill
    and existingPlan.toSkill == toSkill
    and existingPlan.maxExpansion == self.expansion
    and existingPlan.maxPhase == self.phase
    and existingPlan.routeMode == options.routeMode
    and existingPlan.includeVendorRecipes == (options.includeVendorRecipes == true)
    and (existingPlan.skipUnavailableProgression == true) == (options.skipUnavailableProgression == true)
  return {
    profession = self.profession, fromSkill = fromSkill, toSkill = toSkill,
    maxExpansion = self.expansion, maxPhase = self.phase,
    routeMode = options.routeMode, includeVendorRecipes = options.includeVendorRecipes == true,
    skipUnavailableProgression = options.skipUnavailableProgression == true,
    shopping = planMatchesRange and existingPlan.shopping or {},
    refreshShopping = refreshShopping,
    recipeOpportunities = planMatchesRange and existingPlan.recipeOpportunities or {},
    refreshQuantityCap = SPP.Planner:GetRefreshQuantityCap(), fullMarketRefresh = true
  }
end

function SPP.UI:UpdatePlanRows()
  local steps = self.plan and self.plan.steps or {}
  for index, row in ipairs(self.planRows) do
    local step = steps[self.planOffset + index]
    if not step then row:Hide() else
      row.step = step
      row:Show()
      row.skill:SetText(step.mandatory and (step.skillGain or 0) == 0
        and (step.fromSkill .. " craft")
        or (step.fromSkill .. " - " .. step.toSkill))
      row.name:SetText(step.recipe[SPP.R.NAME])
      row.icon:SetTexture(recipeIcon(step.recipe))
      row.materials:SetText(formatStepMaterials(step))
      row.crafts:SetText(string.format("%.1f", step.expectedCrafts))
      row.time:SetText(formatDuration(step.craftSeconds, step.craftTimeEstimated))
      row.cost:SetText(SPP:FormatMoney(step.cost))
      local flags = {}
      if step.usedInventory then table.insert(flags, "|cff75c94fbags|r") end
      if step.acquisitionItem then table.insert(flags, "|cffffd34erecipe|r") end
      if step.recipe[SPP.R.REQUIRED] then
        table.insert(flags, "|cffffd34etool|r")
      elseif step.mandatory then
        table.insert(flags, "|cffffd34ereq.|r")
      end
      row.flags:SetText(table.concat(flags, "  "))
    end
    if not step then
      row.step = nil
      row.flags:SetText("")
    end
  end
  local bagSuffix = self.plan and self.plan.usedInventory and " + bags" or ""
  if self.plan and self.plan.priceDiscovery then
    self.totalLabel:SetText("Prices needed: " .. self.plan.missingPriceCount)
  else
    self.totalLabel:SetText(self.plan and ("Total: " .. SPP:FormatMoney(self.plan.totalCost) .. bagSuffix) or "")
  end
  local totalSeconds = 0
  for _, step in ipairs(steps) do totalSeconds = totalSeconds + (step.craftSeconds or 0) end
  if self.selectionLabel then
    local selection = self.plan and self.plan.selection or (self.routeMode == "fast"
      and "Fast: orange recipes first"
      or "Economy: green recipes allowed")
    self.selectionLabel:SetText(selection .. (self.plan and ("\nCraft time: " .. formatDuration(totalSeconds)) or ""))
  end
  self.listButton:SetText(self.plan and self.plan.priceDiscovery and "Create scan list" or "Create list")
  self.searchButton:SetText(self.plan and self.plan.priceDiscovery and "Scan prices at Auction House" or "Search at Auction House")
  self.listButton:SetEnabled(self.plan ~= nil)
  self.searchButton:SetEnabled(self.plan ~= nil)
  if self.plan and self.plan.priceDiscovery then
    self.planError:SetTextColor(1, 0.82, 0.2)
    self.planError:SetText(string.format(
      "%d auction prices are missing. Use Search at Auction House on the right.",
      self.plan.missingPriceCount
    ))
  else
    local skippedRequirements = self.plan and #(self.plan.skippedProgressionRecipes or {}) or 0
    local skipped = self.plan and self.plan.skippedMissingPriceCount or 0
    if skippedRequirements > 0 then
      self.planError:SetTextColor(1, 0.82, 0.2)
      self.planError:SetText(string.format(
        "Fallback route: %d required recipe%s skipped. Turn off Skip missing reqs to restore.",
        skippedRequirements, skippedRequirements == 1 and " was" or "s were"
      ))
    elseif skipped > 0 then
      self.planError:SetTextColor(1, 0.82, 0.2)
      self.planError:SetText(string.format(
        "Route calculated; %d optional material price%s missing. Refresh range prices for a complete comparison.",
        skipped, skipped == 1 and " is" or "s are"
      ))
    elseif self.plan and self.plan.restored then
      self.planError:SetTextColor(0.45, 1, 0.45)
      self.planError:SetText("Restored the last saved route. Recalculate only when you want to replace it.")
    else
      self.planError:SetTextColor(1, 0.35, 0.25)
      self.planError:SetText(self.plan and "" or (self.planMessage or ""))
    end
  end
  self:UpdatePriceFreshness()
end

function SPP.UI:UpdatePriceFreshness()
  if not self.refreshPricesButton then return end
  local stale, message = self:GetPlanPriceFreshness(self.plan)
  self.refreshPricesButton:Show()
  self.refreshPricesButton:SetEnabled(true)
  if stale then
    self.planError:SetTextColor(1, 0.82, 0.2)
    self.planError:SetText((message or "Auction prices are stale.") .. " Refresh at the Auction House; the route will recalculate after the scan.")
    if self.shoppingStatus then
      self.shoppingStatus:SetTextColor(1, 0.82, 0.2)
      self.shoppingStatus:SetText((message or "Auction prices are stale.") .. " Refresh prices to update the route.")
    end
  end
end

function SPP.UI:OnFullScanProgress(itemCount, detailText)
  if not self.frame then return end
  if self.fullScanButton then self.fullScanButton:SetText(string.format("Stop (%d)", itemCount or 0)) end
  local message = string.format("Full AH scan: %d items (%s)", itemCount or 0, detailText or "scanning...")
  if self.planError then
    self.planError:SetTextColor(0.55, 0.85, 1)
    self.planError:SetText(message)
  end
  if self.shoppingStatus then
    self.shoppingStatus:SetTextColor(0.55, 0.85, 1)
    self.shoppingStatus:SetText(message)
  end
end

function SPP.UI:OnFullScanComplete(itemCount, cancelledReason)
  if not self.frame then return end
  if self.fullScanButton then self.fullScanButton:SetText("Scan Full AH") end
  if self.provider then self.provider:SetText(SPP.Price:GetProviderLabel()) end
  if not cancelledReason and (itemCount or 0) > 0 then
    if self.mode == "browser" then
      self:UpdateBrowser()
    else
      self:BuildPlan()
    end
  end
  local message = cancelledReason
    and string.format("Full AH scan stopped (%s); saved %d items.", cancelledReason, itemCount or 0)
    or string.format("Full AH scan complete: %d items priced.", itemCount or 0)
  if self.planError then
    self.planError:SetTextColor(0.45, 1, 0.45)
    self.planError:SetText(message)
  end
  if self.shoppingStatus then
    self.shoppingStatus:SetTextColor(0.45, 1, 0.45)
    self.shoppingStatus:SetText(message)
  end
end

function SPP.UI:OnVanillaScanProgress(done, total, itemName)
  if not self.frame then return end
  local message = string.format("Scanning Blizzard AH: %d/%d (%s)...", done or 0, total or 0, itemName or "")
  if self.planError then
    self.planError:SetTextColor(0.55, 0.85, 1)
    self.planError:SetText(message)
  end
  if self.shoppingStatus then
    self.shoppingStatus:SetTextColor(0.55, 0.85, 1)
    self.shoppingStatus:SetText(message)
  end
end

function SPP.UI:OnAuctionPricesUpdated(count, isCraftShopping, sourceLabel)
  if isCraftShopping or not self.frame then return end
  self:BuildPlan()
  local via = sourceLabel and (" via " .. sourceLabel) or ""
  local message = string.format("Updated quantity pricing for %d auction items%s and recalculated the route.", count or 0, via)
  self.planError:SetTextColor(0.45, 1, 0.45)
  self.planError:SetText(message)
  self.shoppingStatus:SetTextColor(0.45, 1, 0.45)
  self.shoppingStatus:SetText(message)
end

function SPP.UI:OnVendorRecipesUpdated(count)
  if not self.frame or not self.frame:IsShown() or self.mode ~= "planner" then return end
  self:BuildPlan()
  local message = string.format("Checked %d vendor recipe%s and recalculated the route.", count or 0, count == 1 and "" or "s")
  self.planError:SetTextColor(0.45, 1, 0.45)
  self.planError:SetText(message)
  self.shoppingStatus:SetTextColor(0.45, 1, 0.45)
  self.shoppingStatus:SetText(message)
  if self.recipeOptionsFrame and self.recipeOptionsFrame:IsShown() then
    self:ShowRecipeOptions(self.recipeOptionsFocused)
  end
end

function SPP.UI:UpdateShoppingRows()
  self.shoppingRowsData = SPP.Auctionator:GetShoppingRows(self.plan)
  local auctionRows = SPP.Auctionator:GetShoppingRows(self.plan, true)
  self.shoppingOffset = math.min(self.shoppingOffset or 0, math.max(0, #self.shoppingRowsData - VISIBLE_SHOPPING_ROWS))
  local estimatedTotal, vendorCount = 0, 0
  for index, row in ipairs(self.shoppingRows or {}) do
    local material = self.shoppingRowsData[self.shoppingOffset + index]
    if not material then
      row.material = nil
      row:Hide()
    else
      row.material = material
      local unitPrice = material.vendor and material.vendorPrice or SPP.Price:GetUnitPrice(material.itemId)
      row.icon:SetTexture(itemTexture(material.itemId))
      row.name:SetText(material.name)
      if material.recipe then
        row.name:SetTextColor(1, 0.82, 0.2)
      else
        row.name:SetTextColor(1, 1, 1)
      end
      row.quantity:SetText("x" .. material.quantity)
      row.cost:SetText((unitPrice and SPP:FormatMoney(unitPrice * material.quantity) or "Price needed")
        .. (material.vendor and "  |cff75c94fVendor|r" or ""))
      row:Show()
    end
  end
  for _, material in ipairs(self.shoppingRowsData) do
    local unitPrice = material.vendor and material.vendorPrice or SPP.Price:GetUnitPrice(material.itemId)
    if unitPrice then estimatedTotal = estimatedTotal + unitPrice * material.quantity end
    if material.vendor then vendorCount = vendorCount + 1 end
  end
  self.shoppingEstimatedTotal = estimatedTotal
  if not self.plan then
    self.shoppingTotal:SetText("")
    self.shoppingStatus:SetTextColor(0.8, 0.8, 0.8)
    self.shoppingStatus:SetText("Calculate a profession route to build its shopping list.")
  elseif self.plan.priceDiscovery then
    self.shoppingTotal:SetText(string.format("%d prices needed", self.plan.missingPriceCount or #self.shoppingRowsData))
    self.shoppingStatus:SetTextColor(1, 0.82, 0.2)
    self.shoppingStatus:SetText("Open the Auction House and scan these items. The route recalculates when the scan finishes.")
  else
    self.shoppingTotal:SetText(string.format(
      "%d materials%s  |  %s",
      #self.shoppingRowsData, vendorCount > 0 and (" (" .. vendorCount .. " vendor)") or "",
      SPP:FormatMoney(estimatedTotal)
    ))
    local opportunityCount, vendorTripCount, routeRecipeCount = 0, 0, 0
    local routeRecipes = {}
    for _, step in ipairs(self.plan.steps or {}) do
      local spellId = step.recipe and step.recipe[SPP.R.SPELL]
      if step.acquisitionKind and spellId and not routeRecipes[spellId] then
        routeRecipes[spellId] = true
        routeRecipeCount = routeRecipeCount + 1
      end
    end
    for _, opportunity in ipairs(self.plan.recipeOpportunities or {}) do
      if opportunity.acquisitionKind == "vendor-optional" then
        vendorTripCount = vendorTripCount + 1
      else
        opportunityCount = opportunityCount + 1
      end
    end
    local notes = {}
    local skippedRequirementCount = #(self.plan.skippedProgressionRecipes or {})
    if skippedRequirementCount > 0 then
      table.insert(notes, string.format(
        "Required recipes skipped: %d. Turn off Skip missing reqs when reachable.", skippedRequirementCount
      ))
    end
    if vendorCount > 0 then
      table.insert(notes, string.format("Vendor supplies: %d (excluded from Auctionator).", vendorCount))
    end
    if routeRecipeCount > 0 then
      table.insert(notes, string.format("Route recipes: %d; click a highlighted formula or Recipe sources.", routeRecipeCount))
    end
    if vendorTripCount > 0 then
      table.insert(notes, string.format("No-travel route active; %d vendor alternative%s available.",
        vendorTripCount, vendorTripCount == 1 and "" or "s"))
    end
    if opportunityCount > 0 then
      table.insert(notes, string.format("Unconfirmed recipe options: %d.", opportunityCount))
    end
    local seasonalCount = #(self.plan.seasonalExclusions or {})
    if seasonalCount > 0 then
      table.insert(notes, string.format("Seasonal recipes excluded: %d.", seasonalCount))
    end
    if skippedRequirementCount > 0 then
      self.shoppingStatus:SetTextColor(1, 0.82, 0.2)
    else
      self.shoppingStatus:SetTextColor(0.85, 0.88, 0.82)
    end
    self.shoppingStatus:SetText(table.concat(notes, "  "))
  end
  local hasAuctionator = SPP.Auctionator and SPP.Auctionator.HasAuctionatorSearch and SPP.Auctionator:HasAuctionatorSearch()
  if hasAuctionator then
    self.listButton:SetText(self.plan and self.plan.priceDiscovery and "Create scan list" or "Create list")
    self.listButton:SetEnabled(self.plan ~= nil and #auctionRows > 0)
  else
    self.listButton:SetText(SPP.VanillaScanner and SPP.VanillaScanner:IsScanning() and "Stop AH scan" or "Scan Full AH")
    self.listButton:SetEnabled(true)
  end
  self.searchButton:SetText(self.plan and self.plan.priceDiscovery and "Scan prices at Auction House" or "Search at Auction House")
  self.searchButton:SetEnabled(self.plan ~= nil and #auctionRows > 0)
  local requiredRecipeCount, requiredRecipes = 0, {}
  for _, step in ipairs(self.plan and self.plan.steps or {}) do
    local spellId = step.recipe and step.recipe[SPP.R.SPELL]
    if step.acquisitionKind and spellId and not requiredRecipes[spellId] then
      requiredRecipes[spellId] = true
      requiredRecipeCount = requiredRecipeCount + 1
    end
  end
  local opportunityCount = self.plan and (#(self.plan.recipeOpportunities or {})
    + #(self.plan.seasonalExclusions or {}) + #(self.plan.skippedProgressionRecipes or {})) or 0
  self.recipeSearchButton:SetShown(not (self.plan and self.plan.priceDiscovery))
  self.recipeSearchButton:SetText(requiredRecipeCount > 0 and ("Sources (" .. requiredRecipeCount .. ")") or "Recipe options")
  self.recipeSearchButton:SetEnabled(requiredRecipeCount + opportunityCount > 0)
  self:UpdatePriceFreshness()
end

function SPP.UI:Refresh()
  if not self.frame then return end
  local client = SPP.Client:GetInfo()
  self.clientLabel:SetText(formatClientBadge(client))
  local choices = SPP.Client:GetProfessionChoices()
  for _, choice in ipairs(choices) do
    if choice.value == self.profession then
      self:SetDropdownSelection(self.professionMenu, self.profession, choice.label)
      break
    end
  end
  self.provider:SetText(SPP.Price:GetProviderLabel())
  self:UpdateProfessionButton()
  self:UpdateMiningNote()
  if self.mode == "browser" then
    self:UpdateBrowser()
  else
    self:UpdatePlanRows()
    self:UpdateShoppingRows()
  end
end

function SPP.UI:CalculateRouteForProfession(profession, currentSkill, maxSkill)
  self:Create()
  if profession and SPP.Data.professions[profession] then
    self.profession = profession
    local choices = SPP.Client:GetProfessionChoices()
    for _, choice in ipairs(choices) do
      if choice.value == profession then
        self:SetDropdownSelection(self.professionMenu, profession, choice.label)
        break
      end
    end
  end
  local client = SPP.Client:GetInfo()
  local fromSkill = tonumber(currentSkill) or self.skill or 1
  if fromSkill < 1 then fromSkill = 1 end
  local targetCap = client.maxSkill or (self.expansion == 1 and 300 or 375)
  if maxSkill and maxSkill > targetCap then targetCap = maxSkill end
  local toSkill = math.max(fromSkill, targetCap)
  self.skill = fromSkill
  if self.fromBox then self.fromBox:SetText(tostring(fromSkill)) end
  if self.toBox then self.toBox:SetText(tostring(toSkill)) end
  self:SetMode("planner")
  self.frame:Show()
  if self.frame.Raise then self.frame:Raise() end
  self:BuildPlan()
  if SPP.Companion and SPP.Companion.Update then SPP.Companion:Update() end
  return self.plan
end

function SPP.UI:Toggle()
  self:Create()
  if self.frame:IsShown() then
    self.frame:Hide()
  else
    self:SyncProfessionSkill(self.plan == nil)
    self.frame:Show()
    self:Refresh()
  end
end
