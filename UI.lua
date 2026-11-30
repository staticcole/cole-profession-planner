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

local function searchBox(parent, width)
  local ok, edit = pcall(CreateFrame, "EditBox", nil, parent, "SearchBoxTemplate")
  if not ok or not edit then
    edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  end
  edit:SetSize(width, 22)
  edit:SetAutoFocus(false)
  return edit
end

local function applyVerticalGradient(tex, r1, g1, b1, a1, r2, g2, b2, a2)
  if tex.SetGradient and CreateColor then
    pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(r2, g2, b2, a2), CreateColor(r1, g1, b1, a1))
  else
    tex:SetVertexColor((r1 + r2) * 0.5, (g1 + g2) * 0.5, (b1 + b2) * 0.5, (a1 + a2) * 0.5)
  end
end

local function createFramedIcon(parent, size, layer)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(size + 2, size + 2)
  local border = holder:CreateTexture(nil, "BACKGROUND")
  border:SetAllPoints()
  border:SetTexture("Interface\\Buttons\\WHITE8X8")
  border:SetVertexColor(0.36, 0.31, 0.20, 0.92)
  local tex = holder:CreateTexture(nil, layer or "ARTWORK")
  tex:SetPoint("TOPLEFT", 1, -1)
  tex:SetPoint("BOTTOMRIGHT", -1, 1)
  if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  holder.border = border
  holder.tex = tex
  return tex, holder
end

local function createCard(parent, titleText)
  local card = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  if card.SetBackdrop then
    card:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    card:SetBackdropColor(0.048, 0.054, 0.064, 0.95)
    card:SetBackdropBorderColor(0.38, 0.33, 0.22, 0.92)
  end
  if titleText then
    local headerBg = card:CreateTexture(nil, "ARTWORK")
    headerBg:SetPoint("TOPLEFT", 3, -3)
    headerBg:SetPoint("TOPRIGHT", -3, -3)
    headerBg:SetHeight(26)
    headerBg:SetTexture("Interface\\Buttons\\WHITE8X8")
    applyVerticalGradient(headerBg, 0.145, 0.155, 0.185, 0.98, 0.085, 0.092, 0.112, 0.98)
    local divider = card:CreateTexture(nil, "OVERLAY")
    divider:SetPoint("TOPLEFT", 3, -29)
    divider:SetPoint("TOPRIGHT", -3, -29)
    divider:SetHeight(1)
    divider:SetTexture("Interface\\Buttons\\WHITE8X8")
    divider:SetVertexColor(0.46, 0.39, 0.23, 0.85)
    card.headerTitle = label(card, titleText, "GameFontNormal")
    card.headerTitle:SetPoint("TOPLEFT", 10, -9)
  end
  return card
end

local function createStatPill(parent, titleText)
  local pill = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  pill:SetHeight(38)
  if pill.SetBackdrop then
    pill:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 10,
      insets = { left = 2, right = 2, top = 2, bottom = 2 }
    })
    pill:SetBackdropColor(0.075, 0.085, 0.102, 0.96)
    pill:SetBackdropBorderColor(0.36, 0.31, 0.20, 0.85)
  end
  pill.label = label(pill, titleText, "GameFontDisableSmall")
  pill.label:SetPoint("TOPLEFT", 8, -5)
  pill.label:SetTextColor(0.68, 0.72, 0.78)
  pill.value = label(pill, "—", "GameFontHighlight")
  pill.value:SetPoint("BOTTOMLEFT", 8, 5)
  pill.value:SetPoint("BOTTOMRIGHT", -6, 5)
  pill.value:SetJustifyH("LEFT")
  constrainFontString(pill.value, 16, 1, false)
  return pill
end

local function createSlimScrollBar(parent, topOffset, bottomOffset, onOffsetChanged)
  local track = CreateFrame("Frame", nil, parent)
  track:SetWidth(8)
  track:SetPoint("TOPRIGHT", -6, topOffset)
  track:SetPoint("BOTTOMRIGHT", -6, bottomOffset)
  track.bg = track:CreateTexture(nil, "BACKGROUND")
  track.bg:SetAllPoints()
  track.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
  track.bg:SetVertexColor(0.12, 0.13, 0.15, 0.85)

  local thumb = CreateFrame("Button", nil, track)
  thumb:SetWidth(8)
  thumb:SetHeight(24)
  thumb:SetPoint("TOP", track, "TOP", 0, 0)
  thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
  thumb.tex:SetAllPoints()
  thumb.tex:SetTexture("Interface\\Buttons\\WHITE8X8")
  thumb.tex:SetVertexColor(0.58, 0.50, 0.30, 0.9)
  track.thumb = thumb

  function track:Update(offset, visibleCount, totalCount)
    self.visibleCount = visibleCount or 1
    self.totalCount = totalCount or 0
    local maxOffset = math.max(0, self.totalCount - self.visibleCount)
    if maxOffset <= 0 then
      self:Hide()
      return
    end
    self:Show()
    local trackHeight = (self.GetHeight and self:GetHeight()) or 0
    if trackHeight < 24 then trackHeight = 260 end
    local thumbHeight = math.max(22, math.floor(trackHeight * (self.visibleCount / self.totalCount)))
    local travel = math.max(1, trackHeight - thumbHeight)
    local ratio = math.max(0, math.min(1, (offset or 0) / maxOffset))
    self.thumb:SetHeight(thumbHeight)
    self.thumb:ClearAllPoints()
    self.thumb:SetPoint("TOP", self, "TOP", 0, -math.floor(ratio * travel + 0.5))
  end

  if track.EnableMouse and GetCursorPosition then
    track:EnableMouse(true)
    local function jumpFromCursor()
      local maxOffset = math.max(0, (track.totalCount or 0) - (track.visibleCount or 1))
      if maxOffset <= 0 or not track.GetTop or not track.GetBottom then return end
      local scale = (track.GetEffectiveScale and track:GetEffectiveScale()) or 1
      local _, cy = GetCursorPosition()
      cy = cy / scale
      local top, bottom = track:GetTop(), track:GetBottom()
      if not top or not bottom or top <= bottom then return end
      local ratio = math.max(0, math.min(1, (top - cy) / (top - bottom)))
      onOffsetChanged(math.floor(ratio * maxOffset + 0.5))
    end
    track:SetScript("OnMouseDown", jumpFromCursor)
    thumb:SetScript("OnMouseDown", function()
      track.dragging = true
      track:SetScript("OnUpdate", function()
        if track.dragging then jumpFromCursor() end
      end)
    end)
    thumb:SetScript("OnMouseUp", function()
      track.dragging = false
      track:SetScript("OnUpdate", nil)
    end)
  end

  track:Hide()
  return track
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
  local spellId = recipe[SPP.R.SPELL]
  local isKnown = (SPP.UI.knownRecipes and SPP.UI.knownRecipes[spellId])
    or (IsSpellKnown and IsSpellKnown(spellId))
    or (IsPlayerSpell and IsPlayerSpell(spellId))
  row.name:SetText((isKnown and "|cff40e659•|r " or "") .. recipe[SPP.R.NAME])
  row.name:SetTextColor(color[1], color[2], color[3])
  if row.accent then row.accent:SetVertexColor(color[1], color[2], color[3], 0.9) end
  row.range:SetText(string.format("|cffff8000%d|r / |cffffe626%d|r / |cff40e659%d|r / |cff999999%d|r",
    recipe[SPP.R.ORANGE], recipe[SPP.R.YELLOW], recipe[SPP.R.GREEN], recipe[SPP.R.GRAY]))
  row.source:SetText(SPP.Data:GetSourceSummary(recipe, SPP.UI.expansion, SPP.UI.phase))
  local priceOpts = { maxExpansion = SPP.UI.expansion, maxPhase = SPP.UI.phase }
  if row.craftCost then
    local cost = SPP.Price:GetRecipeCost(recipe, priceOpts)
    row.craftCost:SetText(cost and formatTooltipCoins(cost) or "|cff666666—|r")
  end
  if row.profit then
    local profit = SPP.Price:GetRecipeProfit(recipe, priceOpts)
    if profit then
      row.profit:SetText(formatSignedCoins(profit))
      if profit >= 0 then
        row.profit:SetTextColor(0.2, 1, 0.2)
      else
        row.profit:SetTextColor(1, 0.3, 0.25)
      end
    else
      row.profit:SetText("")
    end
  end
  if row.ahButton then
    local ids = SPP.VanillaScanner and SPP.VanillaScanner.GetRecipeAuctionReagentIds
      and SPP.VanillaScanner:GetRecipeAuctionReagentIds(recipe) or {}
    row.ahButton:SetShown(#ids > 0)
  end
  if row.queueButton then row.queueButton:Show() end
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
  row:SetPoint("TOPLEFT", 8, -62 - ((index - 1) * 34))
  row:SetPoint("TOPRIGHT", -20, -62 - ((index - 1) * 34))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

  row.background = row:CreateTexture(nil, "BACKGROUND")
  row.background:SetAllPoints()
  row.background:SetTexture("Interface\\Buttons\\WHITE8X8")
  if index % 2 == 0 then
    row.background:SetVertexColor(0.095, 0.105, 0.12, 0.72)
  else
    row.background:SetVertexColor(0.06, 0.068, 0.08, 0.72)
  end

  row.accent = row:CreateTexture(nil, "ARTWORK")
  row.accent:SetWidth(3)
  row.accent:SetPoint("TOPLEFT", 0, -2)
  row.accent:SetPoint("BOTTOMLEFT", 0, 2)
  row.accent:SetTexture("Interface\\Buttons\\WHITE8X8")
  row.accent:SetVertexColor(0.5, 0.5, 0.5, 0.8)

  local iconTex, iconHolder = createFramedIcon(row, 24, "OVERLAY")
  iconHolder:SetPoint("LEFT", 7, 0)
  row.icon = iconTex
  row.name = label(row, "")
  row.name:SetPoint("LEFT", iconHolder, "RIGHT", 7, 0)
  row.name:SetSize(202, 28)
  row.name:SetJustifyH("LEFT")
  constrainFontString(row.name, 28, 1, false)
  row.range = label(row, "")
  row.range:SetPoint("LEFT", 248, 0)
  row.range:SetSize(174, 28)
  row.range:SetJustifyH("LEFT")
  row.source = label(row, "")
  row.source:SetPoint("LEFT", 432, 0)
  row.source:SetPoint("RIGHT", -326, 0)
  row.source:SetHeight(28)
  row.source:SetJustifyH("LEFT")
  constrainFontString(row.source, 28, 1, false)
  row.craftCost = label(row, "")
  row.craftCost:SetPoint("RIGHT", -228, 0)
  row.craftCost:SetWidth(94)
  row.craftCost:SetJustifyH("RIGHT")
  row.profit = label(row, "")
  row.profit:SetPoint("RIGHT", -124, 0)
  row.profit:SetWidth(100)
  row.profit:SetJustifyH("RIGHT")
  row.ahButton = button(row, "AH", 32, 20)
  row.ahButton:SetPoint("RIGHT", -88, 0)
  row.ahButton:SetScript("OnClick", function()
    if row.recipe and SPP.VanillaScanner and SPP.VanillaScanner.SearchRecipeReagents then
      local _, message = SPP.VanillaScanner:SearchRecipeReagents(row.recipe)
      if message then print("|cff75c94fCole:|r " .. message) end
    end
  end)
  row.ahButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText("Search Reagents at Auction House", 1, 1, 1)
    GameTooltip:AddLine("Opens all non-vendor reagents for this recipe in one Auction House list.", 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  row.ahButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row.queueButton = button(row, "+", 24, 20)
  row.queueButton:SetPoint("RIGHT", -60, 0)
  row.queueButton:SetScript("OnClick", function()
    if not row.recipe or not SPP.CraftList then return end
    local reagents = {}
    local raw = row.recipe[SPP.R.REAGENTS] or {}
    for i = 1, #raw, 2 do
      table.insert(reagents, { itemId = raw[i], quantity = raw[i + 1], name = SPP.Data:GetItemName(raw[i]) })
    end
    local _, message = SPP.CraftList:AddRecipe({
      spellId = row.recipe[SPP.R.SPELL],
      name = row.recipe[SPP.R.NAME],
      crafts = 1,
      icon = recipeIcon(row.recipe),
      reagents = reagents
    }, "trade")
    if message then print("|cff75c94fCole:|r " .. message) end
  end)
  row.queueButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText("Add to Craft List", 1, 1, 1)
    GameTooltip:AddLine("Adds 1x of this recipe to your Craft List.", 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  row.queueButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row.map = button(row, "Map", 54, 20)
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
  row:SetPoint("TOPRIGHT", -18, -30 - ((index - 1) * 58))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.background = row:CreateTexture(nil, "BACKGROUND")
  row.background:SetAllPoints()
  row.background:SetTexture("Interface\\Buttons\\WHITE8X8")
  if index % 2 == 0 then
    row.background:SetVertexColor(0.095, 0.105, 0.12, 0.62)
  else
    row.background:SetVertexColor(0.06, 0.068, 0.08, 0.62)
  end
  row.accent = row:CreateTexture(nil, "ARTWORK")
  row.accent:SetWidth(3)
  row.accent:SetPoint("TOPLEFT", 0, -2)
  row.accent:SetPoint("BOTTOMLEFT", 0, 2)
  row.accent:SetTexture("Interface\\Buttons\\WHITE8X8")
  row.accent:SetVertexColor(1, 0.65, 0.1, 0.9)

  row.skill = label(row, "")
  row.skill:SetPoint("LEFT", 38, 0)
  row.skill:SetWidth(58)
  row.skill:SetTextColor(0.95, 0.85, 0.55)
  constrainFontString(row.skill, 14, 1, false)
  local iconTex, iconHolder = createFramedIcon(row, 26, "ARTWORK")
  iconHolder:SetPoint("LEFT", 7, 0)
  row.icon = iconTex
  row.name = label(row, "")
  row.name:SetPoint("TOPLEFT", 98, -3)
  row.name:SetPoint("TOPRIGHT", -208, -3)
  row.name:SetJustifyH("LEFT")
  constrainFontString(row.name, 14, 1, false)
  row.materials = label(row, "", "GameFontDisableSmall")
  row.materials:SetPoint("TOPLEFT", 98, -20)
  row.materials:SetPoint("TOPRIGHT", -208, -20)
  row.materials:SetJustifyH("LEFT")
  row.materials:SetTextColor(0.72, 0.76, 0.78)
  constrainFontString(row.materials, 28, 2, true)
  row.crafts = label(row, "")
  row.crafts:SetPoint("RIGHT", -160, 0)
  row.crafts:SetWidth(42)
  row.crafts:SetJustifyH("RIGHT")
  constrainFontString(row.crafts, 14, 1, false)
  row.time = label(row, "")
  row.time:SetPoint("RIGHT", -108, 0)
  row.time:SetWidth(48)
  row.time:SetJustifyH("RIGHT")
  constrainFontString(row.time, 14, 1, false)
  row.cost = label(row, "")
  row.cost:SetPoint("TOPRIGHT", -6, -5)
  row.cost:SetWidth(100)
  row.cost:SetJustifyH("RIGHT")
  constrainFontString(row.cost, 14, 1, false)
  row.flags = label(row, "", "GameFontDisableSmall")
  row.flags:SetPoint("BOTTOMRIGHT", -6, 5)
  row.flags:SetWidth(100)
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
    if not self.step then return end
    if self.step.acquisitionKind then
      SPP.UI:ShowRecipeOptions(self.step.recipe)
    elseif SPP.Companion and SPP.Companion.SelectRecipeInWindow then
      SPP.Companion:SelectRecipeInWindow(self.step.recipe, SPP.Companion.activeMode or "trade")
    end
  end)
  row:Hide()
  return row
end

function SPP.UI:CreateShoppingRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(32)
  row:SetPoint("TOPLEFT", 8, -74 - ((index - 1) * 34))
  row:SetPoint("TOPRIGHT", -18, -74 - ((index - 1) * 34))
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.background = row:CreateTexture(nil, "BACKGROUND")
  row.background:SetAllPoints()
  row.background:SetTexture("Interface\\Buttons\\WHITE8X8")
  if index % 2 == 0 then
    row.background:SetVertexColor(0.095, 0.105, 0.12, 0.58)
  else
    row.background:SetVertexColor(0.06, 0.068, 0.08, 0.58)
  end
  local iconTex, iconHolder = createFramedIcon(row, 22, "ARTWORK")
  iconHolder:SetPoint("LEFT", 5, 0)
  row.icon = iconTex
  row.name = label(row, "")
  row.name:SetPoint("LEFT", iconHolder, "RIGHT", 7, 0)
  row.name:SetPoint("RIGHT", -150, 0)
  row.name:SetJustifyH("LEFT")
  constrainFontString(row.name, 26, 1, false)
  row.quantity = label(row, "")
  row.quantity:SetPoint("RIGHT", -112, 0)
  row.quantity:SetWidth(36)
  row.quantity:SetJustifyH("RIGHT")
  row.cost = label(row, "")
  row.cost:SetPoint("RIGHT", -6, 0)
  row.cost:SetWidth(104)
  row.cost:SetJustifyH("RIGHT")
  constrainFontString(row.cost, 16, 1, false)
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
  frame:SetSize(1110, 652)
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
  frame:SetBackdropColor(0.035, 0.04, 0.048, 1)
  frame:SetBackdropBorderColor(0.50, 0.44, 0.30, 1)
  local background = frame:CreateTexture(nil, "BACKGROUND")
  background:SetPoint("TOPLEFT", 9, -9)
  background:SetPoint("BOTTOMRIGHT", -9, 9)
  background:SetTexture("Interface\\Buttons\\WHITE8X8")
  background:SetVertexColor(0.038, 0.044, 0.054, 0.98)
  self.background = background

  -- Modern top header banner with Cole emblem and subtle depth gradient
  local headerBanner = frame:CreateTexture(nil, "ARTWORK")
  headerBanner:SetPoint("TOPLEFT", 10, -10)
  headerBanner:SetPoint("TOPRIGHT", -10, -10)
  headerBanner:SetHeight(38)
  headerBanner:SetTexture("Interface\\Buttons\\WHITE8X8")
  applyVerticalGradient(headerBanner, 0.13, 0.145, 0.175, 0.98, 0.07, 0.078, 0.098, 0.98)
  local headerLine = frame:CreateTexture(nil, "OVERLAY")
  headerLine:SetPoint("TOPLEFT", 10, -48)
  headerLine:SetPoint("TOPRIGHT", -10, -48)
  headerLine:SetHeight(1)
  headerLine:SetTexture("Interface\\Buttons\\WHITE8X8")
  headerLine:SetVertexColor(0.55, 0.46, 0.25, 0.9)

  local emblem, emblemHolder = createFramedIcon(frame, 26, "OVERLAY")
  emblemHolder:SetPoint("TOPLEFT", 16, -15)
  emblem:SetTexture("Interface\\AddOns\\ColeProfessionPlanner\\Media\\ColeIcon.tga")
  if emblem.SetTexCoord then emblem:SetTexCoord(0.04, 0.96, 0.04, 0.96) end

  frame:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "ColeProfessionPlannerFrame") end

  local title = label(frame, "Cole Profession Planner", "GameFontNormalLarge")
  title:SetPoint("LEFT", emblemHolder, "RIGHT", 9, 0)
  local clientBadge = CreateFrame("Frame", nil, frame)
  clientBadge:SetSize(280, 18)
  clientBadge:SetPoint("TOPRIGHT", -44, -20)
  clientBadge:EnableMouse(true)
  self.clientLabel = label(clientBadge, formatClientBadge(client))
  self.clientLabel:SetPoint("RIGHT", 0, 0)
  self.clientLabel:SetJustifyH("RIGHT")
  self.clientLabel:SetTextColor(0.55, 0.88, 0.50)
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
  close:SetPoint("TOPRIGHT", -6, -6)

  -- Navigation tabs + active tab gold indicator + AH actions bar
  self.planTab = button(frame, "Planner", 104, 24)
  self.planTab:SetPoint("TOPLEFT", 18, -56)
  self.browserTab = button(frame, "Recipe Library", 122, 24)
  self.browserTab:SetPoint("LEFT", self.planTab, "RIGHT", 6, 0)
  self.planTab:SetScript("OnClick", function() SPP.UI:SetMode("planner") end)
  self.browserTab:SetScript("OnClick", function() SPP.UI:SetMode("browser") end)
  self.tabIndicator = frame:CreateTexture(nil, "OVERLAY")
  self.tabIndicator:SetHeight(2)
  self.tabIndicator:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.tabIndicator:SetVertexColor(1, 0.82, 0, 1)

  self.provider = label(frame, "")
  self.provider:SetPoint("TOPRIGHT", -294, -63)
  self.provider:SetTextColor(0.62, 0.82, 1)
  self.fullScanButton = button(frame, "Scan Full AH", 106, 24)
  self.fullScanButton:SetPoint("TOPRIGHT", -180, -56)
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
    GameTooltip:SetText("Full Auction House Scan", 1, 1, 1)
    GameTooltip:AddLine("Updates prices for all recipes, craft pages, profit margins, and item tooltips.", 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  self.fullScanButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.refreshPricesButton = button(frame, "Refresh Range", 156, 24)
  self.refreshPricesButton:SetPoint("TOPRIGHT", -18, -56)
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
    GameTooltip:SetText("Refresh Range Prices", 1, 1, 1)
    GameTooltip:AddLine("Scans materials and recipes for the selected From/To skill range.", 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  self.refreshPricesButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.refreshPricesButton:SetEnabled(true)

  -- Slim scan progress strip under toolbar (shown while scanning AH)
  self.scanBar = CreateFrame("Frame", nil, frame)
  self.scanBar:SetPoint("TOPLEFT", 18, -83)
  self.scanBar:SetPoint("TOPRIGHT", -18, -83)
  self.scanBar:SetHeight(4)
  self.scanBar.bg = self.scanBar:CreateTexture(nil, "BACKGROUND")
  self.scanBar.bg:SetAllPoints()
  self.scanBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.scanBar.bg:SetVertexColor(0.14, 0.16, 0.20, 0.9)
  self.scanBar.fill = self.scanBar:CreateTexture(nil, "ARTWORK")
  self.scanBar.fill:SetPoint("TOPLEFT", 0, 0)
  self.scanBar.fill:SetPoint("BOTTOMLEFT", 0, 0)
  self.scanBar.fill:SetWidth(1)
  self.scanBar.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.scanBar.fill:SetVertexColor(0.35, 0.82, 0.45, 1)
  self.scanBar:Hide()

  -- Recipe Library card (modern search box, quick filters, sort modes, Craft Cost + Profit, AH/+/Map actions, scrollbar)
  self.browserPanel = createCard(frame)
  self.browserPanel:SetPoint("TOPLEFT", 16, -90)
  self.browserPanel:SetPoint("BOTTOMRIGHT", -16, 16)
  self.browserPanel:EnableMouseWheel(true)
  self.browserPanel:SetScript("OnMouseWheel", function(_, delta)
    local count = #(self.filtered or {})
    self.offset = math.max(0, math.min(math.max(0, count - 13), self.offset - delta * 3))
    self:UpdateBrowserRows()
  end)
  local browserTopBg = self.browserPanel:CreateTexture(nil, "ARTWORK")
  browserTopBg:SetPoint("TOPLEFT", 3, -3)
  browserTopBg:SetPoint("TOPRIGHT", -3, -3)
  browserTopBg:SetHeight(34)
  browserTopBg:SetTexture("Interface\\Buttons\\WHITE8X8")
  applyVerticalGradient(browserTopBg, 0.14, 0.15, 0.18, 0.98, 0.085, 0.092, 0.112, 0.98)
  local browserDivider = self.browserPanel:CreateTexture(nil, "OVERLAY")
  browserDivider:SetPoint("TOPLEFT", 3, -37)
  browserDivider:SetPoint("TOPRIGHT", -3, -37)
  browserDivider:SetHeight(1)
  browserDivider:SetTexture("Interface\\Buttons\\WHITE8X8")
  browserDivider:SetVertexColor(0.46, 0.39, 0.23, 0.8)

  self.search = searchBox(self.browserPanel, 194)
  self.search:SetPoint("TOPLEFT", 12, -9)
  self.search:SetScript("OnTextChanged", function() self.offset = 0 self:UpdateBrowser() end)
  self.search:SetScript("OnEnterPressed", function(control) control:ClearFocus() end)
  self.search:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)

  self.browserFilter = self.browserFilter or "all"
  local function setBrowserFilter(filterKey)
    self.browserFilter = filterKey
    self.offset = 0
    self:UpdateBrowser()
  end
  self.filterAllBtn = button(self.browserPanel, "All", 46, 22)
  self.filterAllBtn:SetPoint("LEFT", self.search, "RIGHT", 8, 0)
  self.filterAllBtn:SetScript("OnClick", function() setBrowserFilter("all") end)
  self.filterKnownBtn = button(self.browserPanel, "Known", 60, 22)
  self.filterKnownBtn:SetPoint("LEFT", self.filterAllBtn, "RIGHT", 4, 0)
  self.filterKnownBtn:SetScript("OnClick", function() setBrowserFilter("known") end)
  self.filterProfitBtn = button(self.browserPanel, "Profitable", 78, 22)
  self.filterProfitBtn:SetPoint("LEFT", self.filterKnownBtn, "RIGHT", 4, 0)
  self.filterProfitBtn:SetScript("OnClick", function() setBrowserFilter("profitable") end)
  self.filterIndicator = self.browserPanel:CreateTexture(nil, "OVERLAY")
  self.filterIndicator:SetHeight(2)
  self.filterIndicator:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.filterIndicator:SetVertexColor(1, 0.82, 0, 1)

  self.browserSort = self.browserSort or "skill"
  self.browserSortButton = button(self.browserPanel, "Sort: Skill", 92, 22)
  self.browserSortButton:SetPoint("TOPRIGHT", -12, -9)
  self.browserSortButton:SetScript("OnClick", function(control)
    if self.browserSort == "skill" then
      self.browserSort = "profit"
      control:SetText("Sort: Profit")
    elseif self.browserSort == "profit" then
      self.browserSort = "cost"
      control:SetText("Sort: Cost")
    else
      self.browserSort = "skill"
      control:SetText("Sort: Skill")
    end
    self.offset = 0
    self:UpdateBrowser()
  end)

  local recipeColHeader = label(self.browserPanel, "Recipe", "GameFontNormalSmall")
  recipeColHeader:SetPoint("TOPLEFT", 44, -44)
  local rangeHeader = label(self.browserPanel, "Orange / Yellow / Green / Gray", "GameFontNormalSmall")
  rangeHeader:SetPoint("TOPLEFT", 256, -44)
  rangeHeader:SetSize(174, 16)
  rangeHeader:SetJustifyH("LEFT")
  local sourceHeader = label(self.browserPanel, "Source", "GameFontNormalSmall")
  sourceHeader:SetPoint("TOPLEFT", 440, -44)
  sourceHeader:SetSize(220, 16)
  sourceHeader:SetJustifyH("LEFT")
  local craftCostHeader = label(self.browserPanel, "Craft Cost", "GameFontNormalSmall")
  craftCostHeader:SetPoint("TOPRIGHT", -248, -44)
  craftCostHeader:SetSize(94, 16)
  craftCostHeader:SetJustifyH("RIGHT")
  local profitHeader = label(self.browserPanel, "Net Profit", "GameFontNormalSmall")
  profitHeader:SetPoint("TOPRIGHT", -144, -44)
  profitHeader:SetSize(100, 16)
  profitHeader:SetJustifyH("RIGHT")
  local actionHeader = label(self.browserPanel, "Actions", "GameFontNormalSmall")
  actionHeader:SetPoint("TOPRIGHT", -30, -44)
  actionHeader:SetSize(90, 16)
  actionHeader:SetJustifyH("RIGHT")

  self.recipeRows = {}
  for i = 1, 13 do self.recipeRows[i] = self:CreateRecipeRow(self.browserPanel, i) end
  self.browserScrollBar = createSlimScrollBar(self.browserPanel, -62, 28, function(newOffset)
    self.offset = newOffset
    self:UpdateBrowserRows()
  end)
  self.browserCount = label(self.browserPanel, "", "GameFontDisableSmall")
  self.browserCount:SetPoint("BOTTOMLEFT", 12, 8)

  -- Main Planner 3-Card Layout
  self.planPanel = CreateFrame("Frame", nil, frame)
  self.planPanel:SetPoint("TOPLEFT", 16, -90)
  self.planPanel:SetPoint("BOTTOMRIGHT", -16, 16)

  self.settingsPanel = createCard(self.planPanel, "Settings")
  self.settingsPanel:SetPoint("TOPLEFT")
  self.settingsPanel:SetPoint("BOTTOMLEFT")
  self.settingsPanel:SetWidth(246)

  self.shoppingPanel = createCard(self.planPanel, "Shopping List")
  self.shoppingPanel:SetPoint("TOPRIGHT")
  self.shoppingPanel:SetPoint("BOTTOMRIGHT")
  self.shoppingPanel:SetWidth(312)
  self.shoppingPanel:EnableMouseWheel(true)
  self.shoppingPanel:SetScript("OnMouseWheel", function(_, delta)
    local count = self.shoppingRowsData and #self.shoppingRowsData or 0
    self.shoppingOffset = math.max(0, math.min(math.max(0, count - VISIBLE_SHOPPING_ROWS), self.shoppingOffset - delta * 3))
    self:UpdateShoppingRows()
  end)

  self.routePanel = createCard(self.planPanel, "Leveling Route")
  self.routePanel:SetPoint("TOPLEFT", self.settingsPanel, "TOPRIGHT", 8, 0)
  self.routePanel:SetPoint("BOTTOMRIGHT", self.shoppingPanel, "BOTTOMLEFT", -8, 0)
  self.routePanel:EnableMouseWheel(true)
  self.routePanel:SetScript("OnMouseWheel", function(_, delta)
    local count = self.plan and #self.plan.steps or 0
    self.planOffset = math.max(0, math.min(math.max(0, count - VISIBLE_PLAN_ROWS), self.planOffset - delta * 3))
    self:UpdatePlanRows()
  end)

  local professionValues = function()
    return SPP.Client:GetProfessionChoices()
  end
  self.professionMenu = dropdown(self.settingsPanel, 168, professionValues, function(value)
    self.plan = nil
    self.profession = value
    self.skill = 1
    self:SyncProfessionSkill(true)
    self:LoadSavedPlan(value)
    self.offset, self.planOffset, self.shoppingOffset = 0, 0, 0
    self:Refresh()
  end)
  positionDropdown(self.professionMenu, self.settingsPanel, 36, -38)
  local selectedProfessionLabel = "Alchemy"
  for _, choice in ipairs(professionChoices) do
    if choice.value == self.profession then selectedProfessionLabel = choice.label break end
  end
  self:SetDropdownSelection(self.professionMenu, self.profession, selectedProfessionLabel)
  self.openProfessionButton = CreateFrame("Button", nil, self.settingsPanel, "UIPanelButtonTemplate")
  self.openProfessionButton:SetSize(26, 26)
  self.openProfessionButton:SetPoint("TOPLEFT", 12, -39)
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

  local yShift = client.isForever and 68 or 0
  if not client.isForever then
    self.expansionMenu = dropdown(self.settingsPanel, 198, function() return EXPANSIONS end, function(value)
      self.expansion = value
      self.phase = SPP.Client:GetDefaultPhase(value)
      if self.phaseMenu then
        self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
      end
      self.offset, self.plan = 0, nil
      self:Refresh()
    end)
    positionDropdown(self.expansionMenu, self.settingsPanel, 4, -74)
    self:SetDropdownSelection(self.expansionMenu, self.expansion, EXPANSIONS[self.expansion])

    self.phaseMenu = dropdown(self.settingsPanel, 198, function()
      local maxPhase = self.expansion == 1 and 6 or self.expansion == 2 and 5 or 4
      local values = {}
      for phase = 1, maxPhase do table.insert(values, { value = phase, label = phaseLabel(self.expansion, phase) }) end
      return values
    end, function(value)
      self.phase = value
      self.offset, self.plan = 0, nil
      self:Refresh()
    end)
    positionDropdown(self.phaseMenu, self.settingsPanel, 4, -108)
    self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
  else
    self.expansionMenu = nil
    self.phaseMenu = nil
  end

  local fromLabel = label(self.settingsPanel, "From")
  fromLabel:SetPoint("TOPLEFT", 12, -150 + yShift)
  self.fromBox = editBox(self.settingsPanel, 48, true)
  self.fromBox:SetPoint("LEFT", fromLabel, "RIGHT", 6, 0)
  self.fromBox:SetText(self.plan and self.plan.fromSkill or self.skill)
  self.fromBox:SetScript("OnEnterPressed", function(control) control:ClearFocus() self:BuildPlan() end)
  self.fromBox:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
  local toLabel = label(self.settingsPanel, "To")
  toLabel:SetPoint("LEFT", self.fromBox, "RIGHT", 10, 0)
  self.toBox = editBox(self.settingsPanel, 48, true)
  self.toBox:SetPoint("LEFT", toLabel, "RIGHT", 6, 0)
  self.toBox:SetText(self.plan and self.plan.toSkill or client.maxSkill)
  self.toBox:SetScript("OnEnterPressed", function(control) control:ClearFocus() self:BuildPlan() end)
  self.toBox:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
  self.maxRangeButton = button(self.settingsPanel, "Max", 38, 22)
  self.maxRangeButton:SetPoint("LEFT", self.toBox, "RIGHT", 6, 0)
  self.maxRangeButton:SetScript("OnClick", function()
    local cap = self.expansion == 1 and 300 or 375
    self:SyncProfessionSkill(true)
    if self.toBox then self.toBox:SetText(tostring(cap)) end
  end)

  local modeLabel = label(self.settingsPanel, "Calculation mode", "GameFontNormalSmall")
  modeLabel:SetPoint("TOPLEFT", 12, -182 + yShift)
  self.routeModeMenu = dropdown(self.settingsPanel, 198, function() return ROUTE_MODES end, function(value)
    self.routeMode = value == "fast" and "fast" or "economy"
    ColeProfessionPlannerDB.routeMode = self.routeMode
    self.plan, self.planMessage = nil, nil
    self.planOffset, self.shoppingOffset = 0, 0
    self:Refresh()
  end)
  positionDropdown(self.routeModeMenu, self.settingsPanel, 4, -197 + yShift)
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

  -- Vendor discount dropdown right in the Settings sidebar
  local discountLabel = label(self.settingsPanel, "Vendor discount", "GameFontNormalSmall")
  discountLabel:SetPoint("TOPLEFT", 12, -230 + yShift)
  local function discountChoices()
    local activeAuto = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    if client.isForever then
      return {
        { value = "auto", label = string.format("Auto (-%d%%)", activeAuto) },
        { value = 0, label = "0% (Base)" },
        { value = 10, label = "-10% (Honored)" },
        { value = 20, label = "-20% (Honored + Rank 3)" }
      }
    end
    return {
      { value = "auto", label = string.format("Auto (-%d%%)", activeAuto) },
      { value = 0, label = "0% (Neutral)" },
      { value = 5, label = "-5% (Friendly)" },
      { value = 10, label = "-10% (Honored)" },
      { value = 15, label = "-15% (Revered)" },
      { value = 20, label = "-20% (Exalted)" }
    }
  end
  local function currentDiscountLabel()
    local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.vendorDiscount
    local active = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    if saved == nil then return string.format("Auto (-%d%%)", active) end
    if saved == 0 then return "0% (Base)" end
    return string.format("-%d%%", saved)
  end
  self.discountMenu = dropdown(self.settingsPanel, 198, discountChoices, function(value)
    if value == "auto" then
      ColeProfessionPlannerDB.vendorDiscount = nil
    else
      ColeProfessionPlannerDB.vendorDiscount = tonumber(value)
    end
    SPP.Price:ClearCache()
    self:SetDropdownSelection(self.discountMenu, value, currentDiscountLabel())
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if self.plan and not self.plan.priceDiscovery then
      self:BuildPlan()
    else
      self:Refresh()
    end
  end)
  positionDropdown(self.discountMenu, self.settingsPanel, 4, -245 + yShift)
  self:SetDropdownSelection(self.discountMenu,
    (ColeProfessionPlannerDB and ColeProfessionPlannerDB.vendorDiscount ~= nil) and ColeProfessionPlannerDB.vendorDiscount or "auto",
    currentDiscountLabel())

  local cbShift = yShift - 44
  self.useBags = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.useBags:SetSize(22, 22)
  self.useBags:SetPoint("TOPLEFT", 10, -240 + cbShift)
  self.useBags:SetChecked(self.useBagsValue)
  self.useBagsLabel = label(self.settingsPanel, "Bags/bank")
  self.useBagsLabel:SetPoint("LEFT", self.useBags, "RIGHT", 3, 0)
  self.useBagsLabel:SetWidth(180)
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
  self.useAlts:SetSize(22, 22)
  self.useAlts:SetPoint("TOPLEFT", 10, -264 + cbShift)
  self.useAlts:SetChecked(ColeProfessionPlannerDB.useAltInventory == true)
  self.useAltsLabel = label(self.settingsPanel, "Alts/banks")
  self.useAltsLabel:SetPoint("LEFT", self.useAlts, "RIGHT", 3, 0)
  self.useAltsLabel:SetWidth(180)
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
  self.includeRareRecipes:SetSize(22, 22)
  self.includeRareRecipes:SetPoint("TOPLEFT", 10, -288 + cbShift)
  self.includeRareRecipes:SetChecked(self.includeRareRecipesValue)
  self.includeRareRecipesLabel = label(self.settingsPanel, "Auction recipes")
  self.includeRareRecipesLabel:SetPoint("LEFT", self.includeRareRecipes, "RIGHT", 3, 0)
  self.includeRareRecipes:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.includeRareRecipesValue = enabled
    ColeProfessionPlannerDB.includeRareRecipes = enabled
  end)
  self.includeRareRecipes:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText("Consider unknown recipes")
    GameTooltip:AddLine("An unknown drop, quest or reputation recipe is used only after a fresh scan confirms at least one copy for sale.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.includeRareRecipes:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.includeVendorRecipes = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.includeVendorRecipes:SetSize(22, 22)
  self.includeVendorRecipes:SetPoint("TOPLEFT", 10, -312 + cbShift)
  self.includeVendorRecipes:SetChecked(self.includeVendorRecipesValue)
  self.includeVendorRecipesLabel = label(self.settingsPanel, "Vendor trips")
  self.includeVendorRecipesLabel:SetPoint("LEFT", self.includeVendorRecipes, "RIGHT", 3, 0)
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
  self.skipUnavailableProgression:SetSize(22, 22)
  self.skipUnavailableProgression:SetPoint("TOPLEFT", 10, -336 + cbShift)
  self.skipUnavailableProgression:SetChecked(self.skipUnavailableProgressionValue)
  self.skipUnavailableProgressionLabel = label(self.settingsPanel, "Skip missing reqs")
  self.skipUnavailableProgressionLabel:SetPoint("LEFT", self.skipUnavailableProgression, "RIGHT", 3, 0)
  self.skipUnavailableProgressionLabel:SetWidth(180)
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

  self.buildButton = button(self.settingsPanel, "Calculate Route", 220, 28)
  self.buildButton:SetPoint("TOPLEFT", 12, -368 + cbShift)
  self.buildButton:SetScript("OnClick", function() self:BuildPlan() end)

  self.totalLabel = label(self.settingsPanel, "")
  self.totalLabel:SetPoint("TOPLEFT", 12, -406 + cbShift)
  self.totalLabel:SetWidth(220)
  self.totalLabel:SetJustifyH("LEFT")
  self.totalLabel:SetFontObject("GameFontNormal")
  self.selectionLabel = label(self.settingsPanel, "", "GameFontDisableSmall")
  self.selectionLabel:SetPoint("TOPLEFT", 12, -428 + cbShift)
  self.selectionLabel:SetWidth(220)
  self.selectionLabel:SetJustifyH("LEFT")
  self.miningNote = label(self.settingsPanel, "")
  self.miningNote:SetPoint("BOTTOMLEFT", 12, 10)
  self.miningNote:SetWidth(220)
  self.miningNote:SetJustifyH("LEFT")
  self:UpdateMiningNote()

  self.routeCountLabel = label(self.routePanel, "", "GameFontDisableSmall")
  self.routeCountLabel:SetPoint("TOPRIGHT", -12, -10)

  -- 3-metric KPI Summary Strip inside Leveling Route card
  self.kpiCost = createStatPill(self.routePanel, "Estimated Cost")
  self.kpiCost:SetPoint("TOPLEFT", 8, -36)
  self.kpiCost:SetWidth(182)
  self.kpiSkill = createStatPill(self.routePanel, "Skill Path")
  self.kpiSkill:SetPoint("LEFT", self.kpiCost, "RIGHT", 6, 0)
  self.kpiSkill:SetWidth(144)
  self.kpiTime = createStatPill(self.routePanel, "Crafts & Time")
  self.kpiTime:SetPoint("LEFT", self.kpiSkill, "RIGHT", 6, 0)
  self.kpiTime:SetPoint("TOPRIGHT", -8, -36)

  local planSkillHeader = label(self.routePanel, "Skill", "GameFontNormalSmall")
  planSkillHeader:SetPoint("TOPLEFT", 16, -82)
  local planRecipeHeader = label(self.routePanel, "Recipe & Materials", "GameFontNormalSmall")
  planRecipeHeader:SetPoint("TOPLEFT", 104, -82)
  local planCraftHeader = label(self.routePanel, "Crafts", "GameFontNormalSmall")
  planCraftHeader:SetPoint("TOPRIGHT", -174, -82)
  local planTimeHeader = label(self.routePanel, "Time", "GameFontNormalSmall")
  planTimeHeader:SetPoint("TOPRIGHT", -122, -82)
  local planCostHeader = label(self.routePanel, "Cost", "GameFontNormalSmall")
  planCostHeader:SetPoint("TOPRIGHT", -24, -82)
  self.planRows = {}
  for i = 1, VISIBLE_PLAN_ROWS do
    self.planRows[i] = self:CreatePlanRow(self.routePanel, i)
    self.planRows[i]:ClearAllPoints()
    self.planRows[i]:SetPoint("TOPLEFT", 8, -100 - ((i - 1) * 58))
    self.planRows[i]:SetPoint("TOPRIGHT", -18, -100 - ((i - 1) * 58))
  end
  self.planEmptyState = label(self.routePanel, "Click Calculate Route to build the cheapest leveling path for your skill range.", "GameFontDisable")
  self.planEmptyState:SetPoint("CENTER", self.routePanel, "CENTER", 0, -18)
  self.planEmptyState:SetWidth(340)
  self.planEmptyState:SetJustifyH("CENTER")
  self.planScrollBar = createSlimScrollBar(self.routePanel, -100, 28, function(newOffset)
    self.planOffset = newOffset
    self:UpdatePlanRows()
  end)
  self.planError = label(self.routePanel, "")
  self.planError:SetPoint("BOTTOMLEFT", 10, 8)
  self.planError:SetPoint("BOTTOMRIGHT", -10, 8)
  self.planError:SetTextColor(1, 0.35, 0.25)

  self.shoppingTotal = label(self.shoppingPanel, "", "GameFontHighlightSmall")
  self.shoppingTotal:SetPoint("TOPLEFT", 10, -35)
  self.shoppingTotal:SetPoint("TOPRIGHT", -10, -35)
  self.shoppingTotal:SetJustifyH("LEFT")
  local materialHeader = label(self.shoppingPanel, "Material", "GameFontNormalSmall")
  materialHeader:SetPoint("TOPLEFT", 42, -56)
  local quantityHeader = label(self.shoppingPanel, "Need", "GameFontNormalSmall")
  quantityHeader:SetPoint("TOPRIGHT", -130, -56)
  local materialCostHeader = label(self.shoppingPanel, "Cost", "GameFontNormalSmall")
  materialCostHeader:SetPoint("TOPRIGHT", -24, -56)
  self.shoppingRows = {}
  for i = 1, VISIBLE_SHOPPING_ROWS do self.shoppingRows[i] = self:CreateShoppingRow(self.shoppingPanel, i) end
  self.shoppingScrollBar = createSlimScrollBar(self.shoppingPanel, -74, 112, function(newOffset)
    self.shoppingOffset = newOffset
    self:UpdateShoppingRows()
  end)
  self.shoppingStatus = label(self.shoppingPanel, "")
  self.shoppingStatus:SetPoint("BOTTOMLEFT", 10, 68)
  self.shoppingStatus:SetPoint("BOTTOMRIGHT", -10, 68)
  self.shoppingStatus:SetHeight(36)
  self.shoppingStatus:SetJustifyH("LEFT")
  self.shoppingStatus:SetTextColor(1, 0.35, 0.25)

  self.listButton = button(self.shoppingPanel, "Create list", 142, 24)
  self.listButton:SetPoint("BOTTOMLEFT", 10, 38)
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
  self.recipeSearchButton = button(self.shoppingPanel, "Recipe options", 142, 24)
  self.recipeSearchButton:SetPoint("BOTTOMRIGHT", -10, 38)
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
  self.searchButton = button(self.shoppingPanel, "Search at Auction House", 292, 26)
  self.searchButton:SetPoint("BOTTOM", 0, 8)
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
  if self.tabIndicator then
    local activeTab = self.mode == "browser" and self.browserTab or self.planTab
    if activeTab then
      self.tabIndicator:ClearAllPoints()
      self.tabIndicator:SetPoint("TOPLEFT", activeTab, "BOTTOMLEFT", 2, -1)
      self.tabIndicator:SetPoint("TOPRIGHT", activeTab, "BOTTOMRIGHT", -2, -1)
      self.tabIndicator:Show()
    end
  end
  self:Refresh()
end

function SPP.UI:UpdateBrowser()
  self.filtered = {}
  local query = self.search and self.search:GetText():lower() or ""
  local filterMode = self.browserFilter or "all"
  local priceOptions = { maxExpansion = self.expansion, maxPhase = self.phase }
  local profitBySpell, costBySpell = {}, {}
  local profitableCount = 0

  if self.filterAllBtn and self.filterAllBtn.LockHighlight then
    if filterMode == "all" then self.filterAllBtn:LockHighlight() else self.filterAllBtn:UnlockHighlight() end
  end
  if self.filterKnownBtn and self.filterKnownBtn.LockHighlight then
    if filterMode == "known" then self.filterKnownBtn:LockHighlight() else self.filterKnownBtn:UnlockHighlight() end
  end
  if self.filterProfitBtn and self.filterProfitBtn.LockHighlight then
    if filterMode == "profitable" then self.filterProfitBtn:LockHighlight() else self.filterProfitBtn:UnlockHighlight() end
  end
  if self.filterIndicator then
    local activeBtn = filterMode == "known" and self.filterKnownBtn
      or filterMode == "profitable" and self.filterProfitBtn
      or self.filterAllBtn
    if activeBtn then
      self.filterIndicator:ClearAllPoints()
      self.filterIndicator:SetPoint("TOPLEFT", activeBtn, "BOTTOMLEFT", 2, -1)
      self.filterIndicator:SetPoint("TOPRIGHT", activeBtn, "BOTTOMRIGHT", -2, -1)
      self.filterIndicator:Show()
    end
  end

  for _, recipe in ipairs(SPP.Data.professions[self.profession] or {}) do
    if SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], self.expansion, self.phase) then
      local spellId = recipe[SPP.R.SPELL]
      local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
        and SPP.Client:GetCharactersKnowingRecipe(spellId) or {}
      local isKnown = (self.knownRecipes and self.knownRecipes[spellId])
        or (IsSpellKnown and IsSpellKnown(spellId))
        or (IsPlayerSpell and IsPlayerSpell(spellId))
        or (#crafters > 0)
      local profit = SPP.Price:GetRecipeProfit(recipe, priceOptions)
      profitBySpell[spellId] = profit
      if profit and profit > 0 then profitableCount = profitableCount + 1 end
      local passesFilter = (filterMode == "all")
        or (filterMode == "known" and isKnown)
        or (filterMode == "profitable" and profit ~= nil and profit > 0)
      if passesFilter then
        local matchesQuery = query == ""
        if not matchesQuery then
          local haystack = (recipe[SPP.R.NAME] .. " " .. SPP.Data:GetSourceSummary(recipe, self.expansion, self.phase)
            .. (#crafters > 0 and (" " .. table.concat(crafters, " ")) or "")):lower()
          matchesQuery = haystack:find(query, 1, true) ~= nil
          if not matchesQuery then
            local reagents = recipe[SPP.R.REAGENTS] or {}
            for i = 1, #reagents, 2 do
              if SPP.Data:GetItemName(reagents[i]):lower():find(query, 1, true) then
                matchesQuery = true
                break
              end
            end
          end
        end
        if matchesQuery then
          if self.browserSort == "cost" then
            costBySpell[spellId] = SPP.Price:GetRecipeCost(recipe, priceOptions)
          end
          table.insert(self.filtered, recipe)
        end
      end
    end
  end

  if self.browserSort == "profit" then
    table.sort(self.filtered, function(a, b)
      local pa, pb = profitBySpell[a[SPP.R.SPELL]], profitBySpell[b[SPP.R.SPELL]]
      if (pa ~= nil) ~= (pb ~= nil) then return pa ~= nil end
      if pa and pb and pa ~= pb then return pa > pb end
      if a[SPP.R.LEARN] == b[SPP.R.LEARN] then return a[SPP.R.NAME] < b[SPP.R.NAME] end
      return a[SPP.R.LEARN] < b[SPP.R.LEARN]
    end)
  elseif self.browserSort == "cost" then
    table.sort(self.filtered, function(a, b)
      local ca, cb = costBySpell[a[SPP.R.SPELL]], costBySpell[b[SPP.R.SPELL]]
      if (ca ~= nil) ~= (cb ~= nil) then return ca ~= nil end
      if ca and cb and ca ~= cb then return ca < cb end
      if a[SPP.R.LEARN] == b[SPP.R.LEARN] then return a[SPP.R.NAME] < b[SPP.R.NAME] end
      return a[SPP.R.LEARN] < b[SPP.R.LEARN]
    end)
  else
    table.sort(self.filtered, function(a, b)
      if a[SPP.R.LEARN] == b[SPP.R.LEARN] then return a[SPP.R.NAME] < b[SPP.R.NAME] end
      return a[SPP.R.LEARN] < b[SPP.R.LEARN]
    end)
  end
  self.browserProfitableTotal = profitableCount
  self.offset = math.min(self.offset, math.max(0, #self.filtered - #self.recipeRows))
  self:UpdateBrowserRows()
end

function SPP.UI:UpdateBrowserRows()
  local filtered = self.filtered or {}
  local visible = #(self.recipeRows or {})
  for index, row in ipairs(self.recipeRows) do setRowRecipe(row, filtered[self.offset + index], self.skill) end
  if self.browserScrollBar then
    self.browserScrollBar:Update(self.offset or 0, visible, #filtered)
  end
  local profSuffix = (self.browserProfitableTotal and self.browserProfitableTotal > 0)
    and string.format("  |  %d profitable", self.browserProfitableTotal) or ""
  if #filtered > visible then
    self.browserCount:SetText(string.format("Showing %d-%d of %d recipes%s",
      (self.offset or 0) + 1, math.min(#filtered, (self.offset or 0) + visible), #filtered, profSuffix))
  else
    self.browserCount:SetText(string.format("%d recipes%s", #filtered, profSuffix))
  end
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
      if row.accent then
        local stepColor = COLORS[SPP.Data:GetColor(step.recipe, step.fromSkill or 1)] or COLORS.orange
        row.accent:SetVertexColor(stepColor[1], stepColor[2], stepColor[3], 0.92)
      end
      row.materials:SetText(formatStepMaterials(step))
      row.crafts:SetText(string.format("%.1f", step.expectedCrafts))
      row.time:SetText(formatDuration(step.craftSeconds, step.craftTimeEstimated))
      row.cost:SetText(formatTooltipCoins(step.cost))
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
  if self.planEmptyState then
    if #steps > 0 then
      self.planEmptyState:Hide()
    elseif self.plan and self.plan.priceDiscovery then
      self.planEmptyState:SetText(string.format("%d auction prices needed.\nOpen the Auction House and click Scan Full AH.", self.plan.missingPriceCount or 0))
      self.planEmptyState:Show()
    else
      self.planEmptyState:SetText("Click Calculate Route to build the cheapest leveling path for your skill range.")
      self.planEmptyState:Show()
    end
  end
  if self.routeCountLabel then
    self.routeCountLabel:SetText(#steps > 0 and string.format("%d step%s", #steps, #steps == 1 and "" or "s") or "")
  end
  if self.planScrollBar then
    self.planScrollBar:Update(self.planOffset or 0, VISIBLE_PLAN_ROWS, #steps)
  end
  local bagSuffix = self.plan and self.plan.usedInventory and " + bags" or ""
  if self.plan and self.plan.priceDiscovery then
    self.totalLabel:SetText("Prices needed: " .. self.plan.missingPriceCount)
  else
    self.totalLabel:SetText(self.plan and ("Total: " .. formatTooltipCoins(self.plan.totalCost) .. bagSuffix) or "")
  end
  local totalSeconds, totalCrafts = 0, 0
  for _, step in ipairs(steps) do
    totalSeconds = totalSeconds + (step.craftSeconds or 0)
    totalCrafts = totalCrafts + (step.expectedCrafts or 0)
  end
  if self.kpiCost then
    if self.plan and self.plan.priceDiscovery then
      self.kpiCost.value:SetText("|cffffd200" .. tostring(self.plan.missingPriceCount or 0) .. " prices needed|r")
    elseif self.plan and self.plan.totalCost then
      self.kpiCost.value:SetText(formatTooltipCoins(self.plan.totalCost) .. (self.plan.usedInventory and " |cff75c94f+bags|r" or ""))
    else
      self.kpiCost.value:SetText("|cff888888—|r")
    end
  end
  if self.kpiSkill then
    if self.plan and not self.plan.priceDiscovery and self.plan.fromSkill and self.plan.toSkill then
      local gain = math.max(0, (self.plan.toSkill or 0) - (self.plan.fromSkill or 0))
      self.kpiSkill.value:SetText(string.format("|cffffd200%d - %d|r  |cff75c94f(+%d)|r",
        self.plan.fromSkill, self.plan.toSkill, gain))
    else
      self.kpiSkill.value:SetText("|cff888888—|r")
    end
  end
  if self.kpiTime then
    if #steps > 0 then
      self.kpiTime.value:SetText(string.format("~%d crafts  •  %s", math.ceil(totalCrafts), formatDuration(totalSeconds)))
    else
      self.kpiTime.value:SetText("|cff888888—|r")
    end
  end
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
  if self.scanBar then
    self.scanBar:Show()
    local barWidth = (self.scanBar.GetWidth and self.scanBar:GetWidth()) or 1070
    if barWidth < 100 then barWidth = 1070 end
    local pct = math.min(0.95, math.max(0.08, ((itemCount or 0) % 2500) / 2500))
    self.scanBar.fill:SetWidth(math.max(8, math.floor(barWidth * pct)))
  end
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
  if self.scanBar then self.scanBar:Hide() end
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
  if self.scanBar and total and total > 0 then
    self.scanBar:Show()
    local barWidth = (self.scanBar.GetWidth and self.scanBar:GetWidth()) or 1070
    if barWidth < 100 then barWidth = 1070 end
    self.scanBar.fill:SetWidth(math.max(8, math.floor(barWidth * math.min(1, (done or 0) / total))))
  end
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
  if self.scanBar then self.scanBar:Hide() end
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
      row.name:SetText(material.vendor and (material.name .. " |cff75c94f(Vendor)|r") or material.name)
      if material.recipe then
        row.name:SetTextColor(1, 0.82, 0.2)
      elseif material.vendor then
        row.name:SetTextColor(0.75, 0.96, 0.78)
      else
        row.name:SetTextColor(1, 1, 1)
      end
      if row.background then
        if material.vendor then
          row.background:SetVertexColor(0.055, 0.095, 0.068, 0.65)
        elseif index % 2 == 0 then
          row.background:SetVertexColor(0.095, 0.105, 0.12, 0.58)
        else
          row.background:SetVertexColor(0.06, 0.068, 0.08, 0.58)
        end
      end
      row.quantity:SetText("x" .. material.quantity)
      row.cost:SetText(unitPrice and formatTooltipCoins(unitPrice * material.quantity) or "|cffff5544Price needed|r")
      row:Show()
    end
  end
  if self.shoppingScrollBar then
    self.shoppingScrollBar:Update(self.shoppingOffset or 0, VISIBLE_SHOPPING_ROWS, #self.shoppingRowsData)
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
      formatTooltipCoins(estimatedTotal)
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
      local hasAuc = SPP.Auctionator and SPP.Auctionator.HasAuctionatorSearch and SPP.Auctionator:HasAuctionatorSearch()
      table.insert(notes, string.format("Vendor supplies: %d (excluded from %s).", vendorCount, hasAuc and "Auctionator" or "AH search"))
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
