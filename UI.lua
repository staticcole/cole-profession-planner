SPP.UI = SPP.UI or { offset = 0, planOffset = 0, shoppingOffset = 0, mode = "planner", recipeIcons = {}, knownRecipes = {} }

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local COLORS = {
  orange = { 1, 0.5, 0 }, yellow = { 1, 0.9, 0.15 }, green = { 0.25, 0.9, 0.35 },
  gray = { 0.55, 0.55, 0.55 }, locked = { 0.45, 0.45, 0.45 }
}
local EXPANSIONS = { "Vanilla", "The Burning Crusade" }
local PRICE_TTL_SECONDS = 30 * 60
local VISIBLE_PLAN_ROWS = 7
local VISIBLE_SHOPPING_ROWS = 10
local BAR_RELATED_PROFESSIONS = { blacksmithing = true, engineering = true, jewelcrafting = true }

local function getRouteModes()
  return {
    { value = "fast", label = T("Fast - orange first") },
    { value = "economy", label = T("Economy - green allowed") }
  }
end

local function routeModeLabel(mode)
  return mode == "fast" and T("Fast - orange first") or T("Economy - green allowed")
end

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  if time then return time() end
  return os and os.time and os.time() or 0
end

local function phaseLabel(expansion, phase)
  local client = SPP.Client:GetInfo()
  local isCurrent = expansion == client.expansion and phase == client.phase
  return isCurrent and T("Phase %d (auto)", phase) or T("Phase %d", phase)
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

local function isValidIcon(texture)
  if not texture or texture == "" or texture == 0 or texture == 134400 then return false end
  if type(texture) == "string" then
    local lowered = texture:lower()
    if lowered:find("inv_misc_questionmark", 1, true) then return false end
  end
  return true
end

local function itemIconLookup(itemId)
  if not itemId then return nil end
  if C_Item and C_Item.GetItemIconByID then
    local ok, tex = pcall(C_Item.GetItemIconByID, itemId)
    if ok and isValidIcon(tex) then return tex end
  end
  if GetItemIcon then
    local ok, tex = pcall(GetItemIcon, itemId)
    if ok and isValidIcon(tex) then return tex end
  end
  if C_Item and C_Item.GetItemInfoInstant then
    local ok, _, _, _, _, tex = pcall(C_Item.GetItemInfoInstant, itemId)
    if ok and isValidIcon(tex) then return tex end
  end
  if GetItemInfoInstant then
    local ok, _, _, _, _, tex = pcall(GetItemInfoInstant, itemId)
    if ok and isValidIcon(tex) then return tex end
  end
  if C_Item and C_Item.GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, tex = pcall(C_Item.GetItemInfo, itemId)
    if ok and isValidIcon(tex) then return tex end
  end
  if GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, tex = pcall(GetItemInfo, itemId)
    if ok and isValidIcon(tex) then return tex end
  end
  return nil
end

local function recipeIcon(recipe)
  if not recipe then return "Interface\\Icons\\INV_Misc_Note_01" end
  local output = recipe[SPP.R.OUTPUT]
  local texture = itemIconLookup(output)
  if texture then return texture end

  local spellId = recipe[SPP.R.SPELL]
  local cached = SPP.UI.recipeIcons[spellId] or SPP.UI.recipeIcons[recipe[SPP.R.NAME]]
  if isValidIcon(cached) then return cached end

  if spellId and C_Spell and C_Spell.GetSpellTexture then
    local ok, tex = pcall(C_Spell.GetSpellTexture, spellId)
    if ok and isValidIcon(tex) then return tex end
  end
  if spellId and GetSpellTexture then
    local ok, tex = pcall(GetSpellTexture, spellId)
    if ok and isValidIcon(tex) then return tex end
  end
  if spellId and GetSpellInfo then
    local ok, _, _, tex = pcall(GetSpellInfo, spellId)
    if ok and isValidIcon(tex) then return tex end
  end

  local recipeItem = recipe[SPP.R.RECIPE_ITEM]
  texture = itemIconLookup(recipeItem)
  if texture then return texture end

  return PROFESSION_ICONS[recipe[SPP.R.PROFESSION]] or "Interface\\Icons\\INV_Misc_Note_01"
end

local function itemTexture(itemId)
  return itemIconLookup(itemId) or "Interface\\Icons\\INV_Misc_Bag_10"
end

function SPP.UI:GetRecipeIcon(recipe)
  return recipeIcon(recipe)
end

function SPP.UI:GetItemIcon(itemId)
  return itemTexture(itemId)
end

local function formatQuantity(quantity)
  if not quantity or quantity <= 0 then return "0" end
  return tostring(math.max(1, math.ceil(quantity - 0.001)))
end

local function formatCraftCount(crafts)
  local c = crafts or 0
  if c <= 0 then return "0" end
  local rounded = math.floor(c + 0.5)
  if math.abs(c - rounded) < 0.05 then return tostring(math.max(1, rounded)) end
  return "~" .. tostring(math.max(1, math.ceil(c - 0.001)))
end

local function formatDuration(seconds, estimated)
  local total = math.max(0, math.floor((seconds or 0) + 0.5))
  local minutes = math.floor(total / 60)
  local remainder = total % 60
  local text = minutes > 0 and T("%dm %02ds", minutes, remainder) or T("%ds", remainder)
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

local function formatRankUnlockSummary(step)
  local unlock = step and step.unlockInfo
  if not unlock then return "" end
  local first = unlock.sources and unlock.sources[1]
  local parts = {}
  if first then
    local npc = first[SPP.S.NPC_NAME] or first[SPP.S.NAME] or ""
    local loc = first[SPP.S.LOCATION] or ""
    local coords = (first[SPP.S.X] and first[SPP.S.Y])
      and string.format(" (%.1f, %.1f)", first[SPP.S.X], first[SPP.S.Y]) or ""
    if npc ~= "" and loc ~= "" then
      table.insert(parts, npc .. " — " .. loc .. coords)
    elseif npc ~= "" then
      table.insert(parts, npc .. coords)
    elseif loc ~= "" then
      table.insert(parts, loc .. coords)
    end
  end
  if unlock.note and unlock.note ~= "" then
    table.insert(parts, T(unlock.note))
  end
  return table.concat(parts, "  •  ")
end

local acquisitionIcons = {
  trainer = "Interface\\Icons\\INV_Misc_Book_09",
  vendor = "Interface\\MoneyFrame\\UI-GoldIcon",
  auction = "Interface\\MoneyFrame\\UI-GoldIcon",
  owned = "Interface\\Icons\\INV_Scroll_03",
}

local acquisitionLabels = {
  trainer = "Visit trainer", vendor = "Buy at vendor",
  auction = "Buy on AH", owned = "Learn scroll",
}

local function formatStepMaterials(step)
  if step and step.rankUnlock then
    return formatRankUnlockSummary(step)
  end
  if step and step.gathering then
    return T("No smelting skill-up in this range — gather ore veins in the world")
  end
  local parts = {}
  if step and step.prep then
    local prepProf = step.recipe and step.recipe[SPP.R.PROFESSION]
    local planProf = SPP.UI and SPP.UI.plan and SPP.UI.plan.profession
    if prepProf and planProf and prepProf ~= planProf then
      local profName = SPP.Client and SPP.Client.GetProfessionDisplayName
        and SPP.Client:GetProfessionDisplayName(prepProf) or prepProf
      table.insert(parts, T("PREP (%s)", profName))
    else
      table.insert(parts, T("PREP CRAFT"))
    end
  end
  for _, material in ipairs(getStepMaterialRows(step)) do
    if material.itemId ~= step.acquisitionItem then
      table.insert(parts, material.name .. " x" .. formatQuantity(material.quantity))
    end
  end
  return #parts > 0 and table.concat(parts, ", ") or T("No shopping materials")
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

local WHITE = "Interface\\Buttons\\WHITE8X8"
local function surface(parent, edge, fill)
  local outline = parent:CreateTexture(nil, "BACKGROUND", nil, -2)
  outline:SetAllPoints()
  outline:SetTexture(WHITE)
  outline:SetVertexColor(edge[1], edge[2], edge[3], 1)
  local body = parent:CreateTexture(nil, "BACKGROUND", nil, -1)
  body:SetPoint("TOPLEFT", 1, -1)
  body:SetPoint("BOTTOMRIGHT", -1, 1)
  body:SetTexture(WHITE)
  body:SetVertexColor(fill[1], fill[2], fill[3], 1)
  return body
end

local function styleRow(row, index, vendor)
  if not row.background then
    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()
    row.background:SetTexture(WHITE)
    if row.SetHighlightTexture then
      row:SetHighlightTexture(WHITE, "ADD")
      if row.GetHighlightTexture then row:GetHighlightTexture():SetVertexColor(1, 0.61, 0.25, 0.16) end
    end
  end
  if vendor then
    row.background:SetVertexColor(0.21, 0.17, 0.085, 1)
  elseif index % 2 == 0 then
    row.background:SetVertexColor(0.217, 0.146, 0.101, 1)
  else
    row.background:SetVertexColor(0.165, 0.106, 0.078, 1)
  end
end

local function button(parent, text, width, height, primary)
  local control = CreateFrame("Button", nil, parent)
  control:SetSize(width, height or 22)
  if primary then
    surface(control, { 1, 0.69, 0.26 }, { 0.55, 0.225, 0.06 })
  else
    surface(control, { 0.54, 0.36, 0.195 }, { 0.265, 0.154, 0.09 })
  end
  if control.SetNormalFontObject then
    local font = primary and "GameFontHighlight" or "GameFontHighlightSmall"
    control:SetNormalFontObject(font)
    control:SetHighlightFontObject(font)
    control:SetDisabledFontObject("GameFontDisableSmall")
    control:SetPushedTextOffset(0, -1)
    control:SetPushedTexture(WHITE)
    control:GetPushedTexture():SetVertexColor(0, 0, 0, 0.32)
    control:SetDisabledTexture(WHITE)
    control:GetDisabledTexture():SetVertexColor(0.102, 0.06, 0.038, 0.78)
  end
  control:SetHighlightTexture(WHITE, "ADD")
  if control.GetHighlightTexture then control:GetHighlightTexture():SetVertexColor(1, 0.65, 0.26, 0.21) end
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

local function syncSearchBoxPlaceholder(control)
  if not control then return end
  local text = control.GetText and control:GetText() or ""
  local hasText = text ~= ""
  if control.Instructions and control.Instructions.SetShown then
    control.Instructions:SetShown(not hasText)
  end
  if control.clearButton and control.clearButton.SetShown then
    control.clearButton:SetShown(hasText)
  end
end

local function searchBox(parent, width)
  local ok, edit = pcall(CreateFrame, "EditBox", nil, parent, "SearchBoxTemplate")
  if not ok or not edit then
    edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  end
  edit:SetSize(width, 22)
  edit:SetAutoFocus(false)
  syncSearchBoxPlaceholder(edit)
  return edit
end

local function applyVerticalGradient(tex, r1, g1, b1, a1, r2, g2, b2, a2)
  if tex.SetGradient and CreateColor then
    if pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(r2, g2, b2, a2), CreateColor(r1, g1, b1, a1)) then return end
  end
  tex:SetVertexColor((r1 + r2) * 0.5, (g1 + g2) * 0.5, (b1 + b2) * 0.5, (a1 + a2) * 0.5)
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
  local card = CreateFrame("Frame", nil, parent)
  surface(card, { 0.42, 0.27, 0.15 }, { 0.116, 0.076, 0.054 })
  if titleText then
    local headerBg = card:CreateTexture(nil, "ARTWORK")
    headerBg:SetPoint("TOPLEFT", 1, -1)
    headerBg:SetPoint("TOPRIGHT", -1, -1)
    headerBg:SetHeight(28)
    headerBg:SetTexture("Interface\\Buttons\\WHITE8X8")
    applyVerticalGradient(headerBg, 0.32, 0.18, 0.09, 1, 0.19, 0.103, 0.059, 1)
    local divider = card:CreateTexture(nil, "OVERLAY")
    divider:SetPoint("TOPLEFT", 3, -29)
    divider:SetPoint("TOPRIGHT", -3, -29)
    divider:SetHeight(1)
    divider:SetTexture("Interface\\Buttons\\WHITE8X8")
    divider:SetVertexColor(0.56, 0.36, 0.17, 0.85)
    card.headerTitle = label(card, titleText, "GameFontNormal")
    card.headerTitle:SetTextColor(1, 0.84, 0.52)
    card.headerTitle:SetPoint("TOPLEFT", 10, -9)
  end
  return card
end

local function createStatPill(parent, titleText)
  local pill = CreateFrame("Frame", nil, parent)
  pill:SetHeight(38)
  surface(pill, { 0.50, 0.32, 0.16 }, { 0.215, 0.127, 0.072 })
  pill.label = label(pill, titleText, "GameFontDisableSmall")
  pill.label:SetPoint("TOPLEFT", 8, -5)
  pill.label:SetPoint("TOPRIGHT", -6, -5)
  pill.label:SetJustifyH("LEFT")
  constrainFontString(pill.label, 13, 1, false)
  pill.label:SetTextColor(0.96, 0.81, 0.60)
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
  track.bg:SetVertexColor(0.21, 0.13, 0.08, 0.85)

  local thumb = CreateFrame("Button", nil, track)
  thumb:SetWidth(8)
  thumb:SetHeight(24)
  thumb:SetPoint("TOP", track, "TOP", 0, 0)
  thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
  thumb.tex:SetAllPoints()
  thumb.tex:SetTexture("Interface\\Buttons\\WHITE8X8")
  thumb.tex:SetVertexColor(0.82, 0.53, 0.235, 0.95)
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
  return T("%s %s  |  Phase %d", client.label, client.version or "", client.phase)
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

local function getRecipeItemAuctionInfo(itemId)
  if not itemId then return nil end
  if SPP.Auctionator and SPP.Auctionator.GetVolumeUnitPrice then
    local volPrice, volRecord = SPP.Auctionator:GetVolumeUnitPrice(itemId)
    if volPrice and volPrice > 0 then
      return volPrice, volRecord and volRecord.timestamp or nil, "Cole AH Scan"
    end
  end
  if SPP.VanillaScanner and SPP.VanillaScanner.GetStoredPrice then
    local scanPrice, scanRecord = SPP.VanillaScanner:GetStoredPrice(itemId)
    if scanPrice and scanPrice > 0 then
      return scanPrice, scanRecord and scanRecord.timestamp or nil, "Cole AH Scan"
    end
  end
  if SPP.Price and SPP.Price.GetAuctionPrice then
    local extPrice, extProvider = SPP.Price:GetAuctionPrice(itemId)
    if extPrice and extPrice > 0 then
      return extPrice, nil, extProvider
    end
  end
  return nil
end

local function formatScanAge(timestamp)
  if not timestamp or timestamp <= 0 then return "" end
  if SPP.VanillaScanner and SPP.VanillaScanner.FormatAge then
    return SPP.VanillaScanner:FormatAge(currentTime() - timestamp)
  end
  return ""
end

function SPP.UI:AppendPurchasableRecipeTooltip(tooltip, recipe, options)
  if not tooltip or not recipe then return end
  options = options or {}
  local exp = options.expansion or self.expansion or 2
  local phase = options.phase or self.phase or 6
  local recipeItem = recipe[SPP.R.RECIPE_ITEM]
  local acquisitionKind = options.acquisitionKind

  if recipeItem then
    local sourceLabel = SPP.Data and SPP.Data.GetPrimarySourceLabel
      and SPP.Data:GetPrimarySourceLabel(recipe, exp, phase) or nil
    if acquisitionKind == "auction" then
      tooltip:AddDoubleLine(T("Found at"), T("Auction House"), 1, 0.82, 0, 0.45, 1, 0.75)
      if sourceLabel then
        tooltip:AddDoubleLine(T("Original source"), sourceLabel, 1, 0.82, 0, 0.72, 0.86, 1)
      end
    elseif options.includeSourceSummary and sourceLabel then
      tooltip:AddDoubleLine(T("Recipe Source"), sourceLabel, 1, 0.82, 0, 0.72, 0.86, 1)
    end

    local vendorBase = SPP.Data and SPP.Data.GetVendorPrice and SPP.Data:GetVendorPrice(recipeItem)
    if vendorBase and vendorBase > 0 then
      local activeVendor, activePct = SPP.Data:GetDiscountedVendorPrice(recipeItem)
      local vLabel = activePct > 0 and T("Recipe Vendor (-%d%%)", activePct) or T("Recipe Vendor")
      tooltip:AddDoubleLine(vLabel, formatTooltipCoins(activeVendor), 1, 0.82, 0, 1, 1, 1)
    end

    local ahPrice, ahTimestamp = getRecipeItemAuctionInfo(recipeItem)
    if ahPrice and ahPrice > 0 then
      local age = formatScanAge(ahTimestamp)
      local ahLabel = age ~= "" and T("Recipe on AH (%s)", age) or T("Recipe on AH")
      tooltip:AddDoubleLine(ahLabel, formatTooltipCoins(ahPrice), 1, 0.82, 0, 1, 1, 1)
    else
      tooltip:AddDoubleLine(T("Recipe on AH"), T("No AH price"), 1, 0.82, 0, 0.6, 0.6, 0.6)
    end
  end

  if options.includeCraftCost then
    local craftCost = SPP.Price and SPP.Price.GetRecipeCost
      and SPP.Price:GetRecipeCost(recipe, { maxExpansion = exp, maxPhase = phase }) or nil
    if craftCost then
      tooltip:AddDoubleLine(T("Cost per craft"), formatTooltipCoins(craftCost), 1, 0.82, 0, 1, 1, 1)
    end
  end
end

local function buildBrowserPriceOptions(recipe)
  local available = SPP.Client and SPP.Client.GetAvailableProfessions and SPP.Client:GetAvailableProfessions() or nil
  local ranks = SPP.Client and SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or nil
  local recipeProf = recipe and recipe[SPP.R.PROFESSION] or SPP.UI.profession
  if available and not next(available) then available = nil end
  if available and recipeProf then available[recipeProf] = true end
  local activeSkill = math.max((ranks and recipeProf and ranks[recipeProf]) or 0, (recipe and recipe[SPP.R.LEARN]) or 1)
  return {
    maxExpansion = SPP.UI.expansion,
    maxPhase = SPP.UI.phase,
    availableProfessions = available,
    professionRanks = ranks,
    activeProfession = recipeProf,
    activeSkill = activeSkill
  }
end

-- Keep the native item/spell lines (including use, equip and set effects).
-- For scrolls use the full item link, just like a hover in the player's bags.
local function nativeLines(tip, kind, id)
  if not id or id <= 0 then return false end
  local formula = kind == "formula"
  if formula then kind = "item" end
  local setter = kind == "item" and tip.SetItemByID or nil
  if kind == "spell" then setter = tip.SetSpellByID end
  local function populated(ok, result)
    return ok and result ~= false and (not tip.NumLines or tip:NumLines() > 0)
  end
  if tip.ClearLines then tip:ClearLines() end
  if formula and tip.SetHyperlink then
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    if info then
      local ok, _, link = pcall(info, id)
      if ok and link and populated(pcall(tip.SetHyperlink, tip, link)) then return true end
      if tip.ClearLines then tip:ClearLines() end
    end
  end
  if setter and populated(pcall(setter, tip, id)) then return true end
  if tip.SetHyperlink then
    if tip.ClearLines then tip:ClearLines() end
    return populated(pcall(tip.SetHyperlink, tip, kind .. ":" .. id))
  end
  return false
end

function SPP.UI:HidePreview(owner)
  if self.previewOwner == owner then
    self.previewOwner = nil
    if self.formulaTip then self.formulaTip:Hide() end
  end
  if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(owner)) then GameTooltip:Hide() end
end

local function closePreview(owner)
  SPP.UI:HidePreview(owner)
end

local function refreshAfterLoad(owner, id, generation)
  if not id or id <= 0 or not Item or not Item.CreateFromItemID or not owner.GetScript then return end
  if C_Item and C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(id) then return end
  local ok, item = pcall(Item.CreateFromItemID, Item, id)
  if not ok or not item or not item.IsItemDataCached or not item.ContinueOnItemLoad then return end
  if item:IsItemDataCached() then return end
  item:ContinueOnItemLoad(function()
    -- Buttons are recycled on scroll. Never revive a tooltip for a previous row.
    local ui = SPP.UI
    if ui.previewOwner ~= owner or ui.previewGeneration ~= generation then return end
    if not GameTooltip or not GameTooltip.IsOwned or not GameTooltip:IsOwned(owner) then return end
    local show = owner:GetScript("OnEnter")
    if show and item:IsItemDataCached() then show(owner) end
  end)
end

function SPP.UI:BeginPreview(owner, recipe, itemId, anchor)
  if self.formulaTip then self.formulaTip:Hide() end
  self.previewOwner = owner
  self.previewGeneration = (self.previewGeneration or 0) + 1
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
  local output = itemId
  if recipe then output = recipe[SPP.R.OUTPUT] end
  local spell = recipe and recipe[SPP.R.SPELL]
  local enchant = recipe and recipe[SPP.R.PROFESSION] == "enchanting" and (recipe[SPP.R.NAME] or ""):match("^Enchant ")
  local formula = recipe and recipe[SPP.R.RECIPE_ITEM]
  if formula == output or (formula and formula <= 0) then formula = nil end
  local function showResult(tip)
    if enchant and nativeLines(tip, "spell", spell) then return true end
    if nativeLines(tip, "item", output) then return true end
    return not enchant and nativeLines(tip, "spell", spell)
  end
  -- A formula in the shopping list, detail pane or sources window is
  -- itself the hovered item. Let the game's main tooltip own that item.
  local formulaFirst = formula and itemId == formula and nativeLines(GameTooltip, "formula", formula)
  local shown = formulaFirst or showResult(GameTooltip)
  if not enchant then refreshAfterLoad(owner, output, self.previewGeneration) end
  if not shown then
    GameTooltip:SetText(recipe and SPP.Data:GetRecipeName(recipe) or SPP.Data:GetItemName(itemId), 1, 1, 1)
    local description = C_Spell and C_Spell.GetSpellDescription or GetSpellDescription
    if description and spell then
      local ok, text = pcall(description, spell)
      if ok and text and text ~= "" then GameTooltip:AddLine(text, 0.45, 1, 0.55, true) end
    end
  else
    GameTooltip:AddLine(" ")
  end
  if not formula then return end
  refreshAfterLoad(owner, formula, self.previewGeneration)
  if not self.formulaTip then
    local ok, tip = pcall(CreateFrame, "GameTooltip", "ColeProfessionPlannerFormulaTooltip", UIParent, "GameTooltipTemplate")
    if ok and tip and tip.SetOwner then
      self.formulaTip = tip
      tip:SetClampedToScreen(true)
      tip:SetFrameStrata("TOOLTIP")
      tip:EnableMouse(false)
      -- Keep the Blizzard frame and border, mask the table behind its text.
      local backing = tip:CreateTexture(nil, "BACKGROUND", nil, -8)
      backing:SetPoint("TOPLEFT", 4, -4)
      backing:SetPoint("BOTTOMRIGHT", -4, 4)
      backing:SetTexture(WHITE)
      backing:SetVertexColor(0.035, 0.04, 0.075, 1)
    end
  end
  local tip = self.formulaTip
  if tip then
    tip:SetOwner(owner, "ANCHOR_NONE")
    local populated
    if formulaFirst then
      populated = showResult(tip)
    else
      populated = nativeLines(tip, "formula", formula)
    end
    if populated then
      -- The main tooltip can still grow as costs are added. Check the final
      -- screen position on the next frame before choosing the free side.
      local generation = self.previewGeneration
      local function place()
        if self.previewOwner ~= owner or self.previewGeneration ~= generation or not tip:IsShown() then return end
        local right = GameTooltip.GetRight and GameTooltip:GetRight()
        local width = UIParent and UIParent.GetWidth and UIParent:GetWidth()
        local scale = GameTooltip.GetEffectiveScale and GameTooltip:GetEffectiveScale() or 1
        local sideScale = tip.GetEffectiveScale and tip:GetEffectiveScale() or 1
        local screenScale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
        tip:ClearAllPoints()
        if right and width and right * scale + ((tip:GetWidth() or 300) + 12) * sideScale > width * screenScale then
          tip:SetPoint("TOPRIGHT", GameTooltip, "TOPLEFT", -6, 0)
        else
          tip:SetPoint("TOPLEFT", GameTooltip, "TOPRIGHT", 6, 0)
        end
      end
      tip:ClearAllPoints()
      tip:SetPoint("TOPLEFT", GameTooltip, "TOPRIGHT", 6, 0)
      tip:Show()
      if C_Timer and C_Timer.After then C_Timer.After(0, place) else place() end
      return
    end
    tip:Hide()
  end
  if formulaFirst then
    GameTooltip:AddLine(SPP.Data:GetRecipeName(recipe), 1, 1, 1, true)
  else
    GameTooltip:AddLine(T("Recipe") .. " • " .. SPP.Data:GetItemName(formula), 1, 0.82, 0.35, true)
  end
end

local function addSkillChance(recipe, skill)
  if not skill then return end
  local learn = recipe[SPP.R.LEARN] or 1
  if skill < learn then
    GameTooltip:AddDoubleLine(T("Skill required"), tostring(learn), 0.7, 0.84, 1, 1, 0.72, 0.35)
    return
  end
  local chance = SPP.Data:GetSkillupChance(recipe, skill)
  local color = COLORS[SPP.Data:GetColor(recipe, skill)] or COLORS.gray
  local value = chance == 0 and T("0% (no skill-up)") or string.format("%.0f%%", chance * 100)
  GameTooltip:AddDoubleLine(T("Skill-up chance at %d", skill), value, 0.7, 0.84, 1, color[1], color[2], color[3])
end

local function addRecipeReagents(recipe)
  local reagents = recipe[SPP.R.REAGENTS] or {}
  if #reagents == 0 then return end
  local bags = SPP.Inventory:GetBagCounts()
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(T("Recipe reagents (per craft)"), T("In bags / needed"), 1, 0.82, 0.35, 0.7, 0.84, 1)
  for i = 1, #reagents, 2 do
    local id, need = reagents[i], reagents[i + 1]
    local count = bags[id] or 0
    local enough = count >= need
    GameTooltip:AddDoubleLine(SPP.Data:GetItemName(id), count .. " / " .. need,
      0.9, 0.94, 1, enough and 0.45 or 1, enough and 1 or 0.67, enough and 0.7 or 0.35)
  end
end

-- A scroll reuses the same button under the cursor without firing OnEnter.
local function refreshOwnedTooltip(row)
  if not GameTooltip or not GameTooltip.IsOwned or not GameTooltip:IsOwned(row) then return end
  if not row:IsShown() then
    GameTooltip:Hide()
    return
  end
  if SPP.UI.previewOwner == row then closePreview(row) end
  local show = row:GetScript("OnEnter")
  if show then show(row) end
end

-- The rows and their headings use one coordinate system, relative to the
-- left edge of the row. Each numeric cell ends before the next button.
local libraryCols = {
  name = {40, 195}, range = {242, 139}, cost = {388, 106, "RIGHT"},
  profit = {502, 116, "RIGHT"}, actions = {630, 62, "CENTER"}
}
local analysisCols = {
  name = {40, 183}, profession = {230, 114}, detail = {352, 152},
  cost = {512, 105, "RIGHT"}, value = {625, 105, "RIGHT"},
  profit = {738, 110, "RIGHT"}, roi = {855, 54, "RIGHT"}, actions = {921, 127, "CENTER"}
}
local function gridLabel(parent, column, heading)
  local cell = label(parent, heading or "", heading and "GameFontNormalSmall" or "GameFontHighlightSmall")
  if heading then
    cell:SetPoint("TOPLEFT", 8 + column[1], -43)
  else
    cell:SetPoint("LEFT", column[1], 0)
  end
  cell:SetWidth(column[2])
  cell:SetJustifyH(column[3] or "LEFT")
  constrainFontString(cell, heading and 16 or 28, 1, false)
  return cell
end

local function formatCompactBuyPrice(copper)
  if not copper then return "?" end
  local rounded = math.floor(math.abs(copper) + 0.5)
  local gold = math.floor(rounded / 10000)
  local silver = math.floor((rounded % 10000) / 100)
  local bronze = rounded % 100
  local gIcon = "|TInterface\\MoneyFrame\\UI-GoldIcon:10:10:1:0|t"
  local sIcon = "|TInterface\\MoneyFrame\\UI-SilverIcon:10:10:1:0|t"
  local cIcon = "|TInterface\\MoneyFrame\\UI-CopperIcon:10:10:1:0|t"
  if gold > 0 then
    if silver > 0 then
      return string.format("%d%s %02d%s", gold, gIcon, silver, sIcon)
    end
    return string.format("%d%s", gold, gIcon)
  end
  if silver > 0 then
    if bronze > 0 then
      return string.format("%d%s %02d%s", silver, sIcon, bronze, cIcon)
    end
    return string.format("%d%s", silver, sIcon)
  end
  return string.format("%d%s", bronze, cIcon)
end

local function setCoinCell(cell, value, signed)
  if not value then cell:SetText("|cff8296a8—|r") return end
  cell:SetText(signed and formatSignedCoins(value) or formatTooltipCoins(value))
  if cell.IsTruncated and cell:IsTruncated() then
    local prefix = signed and (value < 0 and "-" or "+") or ""
    cell:SetText(prefix .. formatCompactBuyPrice(value))
  end
end

local function setRowRecipe(row, recipe, skill)
  row.recipe = recipe
  if not recipe then row:Hide() return end
  local colorName = SPP.Data:GetColor(recipe, skill)
  local color = COLORS[colorName]
  local spellId = recipe[SPP.R.SPELL]
  local isKnown = (SPP.UI.knownRecipes and SPP.UI.knownRecipes[spellId])
    or (IsSpellKnown and IsSpellKnown(spellId))
    or (IsPlayerSpell and IsPlayerSpell(spellId))
  row.name:SetText((isKnown and "|cff40e659•|r " or "") .. SPP.Data:GetRecipeName(recipe))
  row.name:SetTextColor(color[1], color[2], color[3])
  if row.accent then row.accent:SetVertexColor(color[1], color[2], color[3], 0.9) end
  row.range:SetText(string.format("|cffff8000%d|r / |cffffe626%d|r / |cff40e659%d|r / |cff999999%d|r",
    recipe[SPP.R.ORANGE], recipe[SPP.R.YELLOW], recipe[SPP.R.GREEN], recipe[SPP.R.GRAY]))
  local priceOpts = buildBrowserPriceOptions(recipe)
  if row.craftCost then
    local cost = SPP.Price:GetRecipeCost(recipe, priceOpts)
    setCoinCell(row.craftCost, cost)
  end
  if row.profit then
    local profit = SPP.Price:GetRecipeProfit(recipe, priceOpts)
    if profit then
      setCoinCell(row.profit, profit, true)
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
    row.ahButton:SetText(T("AH"))
    local ids = SPP.VanillaScanner and SPP.VanillaScanner.GetRecipeAuctionReagentIds
      and SPP.VanillaScanner:GetRecipeAuctionReagentIds(recipe) or {}
    row.ahButton:SetShown(#ids > 0)
  end
  if row.queueButton then row.queueButton:Show() end
  row.icon:SetTexture(recipeIcon(recipe))
  if recipe == SPP.UI.selectedRecipe then row:LockHighlight() else row:UnlockHighlight() end
  row:Show()
end

function SPP.UI:QueueRecipe(recipe)
  if not recipe or not SPP.CraftList then return end
  local reagents, raw = {}, recipe[SPP.R.REAGENTS] or {}
  for i = 1, #raw, 2 do
    table.insert(reagents, { itemId = raw[i], quantity = raw[i + 1], name = SPP.Data:GetItemName(raw[i]) })
  end
  local _, message = SPP.CraftList:AddRecipe({
    spellId = recipe[SPP.R.SPELL], name = SPP.Data:GetRecipeName(recipe),
    crafts = 1, icon = recipeIcon(recipe), reagents = reagents
  }, "trade")
  if message then print("|cff75c94fCole:|r " .. message) end
end

function SPP.UI:CreateRecipeRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(32)
  row:SetFrameLevel(parent:GetFrameLevel() + 1)
  row:SetPoint("TOPLEFT", 8, -62 - ((index - 1) * 34))
  row:SetPoint("TOPRIGHT", -20, -62 - ((index - 1) * 34))
  styleRow(row, index)

  row.accent = row:CreateTexture(nil, "ARTWORK")
  row.accent:SetWidth(3)
  row.accent:SetPoint("TOPLEFT", 0, -2)
  row.accent:SetPoint("BOTTOMLEFT", 0, 2)
  row.accent:SetTexture("Interface\\Buttons\\WHITE8X8")
  row.accent:SetVertexColor(0.5, 0.5, 0.5, 0.8)

  local iconTex, iconHolder = createFramedIcon(row, 24, "OVERLAY")
  iconHolder:SetPoint("LEFT", 7, 0)
  row.icon = iconTex
  row.name = gridLabel(row, libraryCols.name)
  row.range = gridLabel(row, libraryCols.range)
  row.craftCost = gridLabel(row, libraryCols.cost)
  row.profit = gridLabel(row, libraryCols.profit)
  row.ahButton = button(row, T("AH"), 34, 20)
  row.ahButton:SetPoint("LEFT", libraryCols.actions[1], 0)
  row.ahButton:SetScript("OnClick", function()
    if row.recipe and SPP.VanillaScanner and SPP.VanillaScanner.SearchRecipeReagents then
      local _, message = SPP.VanillaScanner:SearchRecipeReagents(row.recipe)
      if message then print("|cff75c94fCole:|r " .. message) end
    end
  end)
  row.ahButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText(T("Search Reagents at Auction House"), 1, 1, 1)
    GameTooltip:AddLine(T("Opens all non-vendor reagents for this recipe in one Auction House list."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  row.ahButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row.queueButton = button(row, "+", 24, 20)
  row.queueButton:SetPoint("LEFT", libraryCols.actions[1] + 38, 0)
  row.queueButton:SetScript("OnClick", function() SPP.UI:QueueRecipe(row.recipe) end)
  row.queueButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText(T("Add to Craft List"), 1, 1, 1)
    GameTooltip:AddLine(T("Adds 1x of this recipe to your Craft List."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  row.queueButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", function(self, mouseButton)
    if not self.recipe then return end
    if mouseButton == "RightButton" then
      local ok, message = SPP.UI:OpenProfessionRecipe(self.recipe)
      if not ok and message then print("|cff75c94fCole:|r " .. message) end
    else
      SPP.UI:SelectLibraryRecipe(self.recipe)
      closePreview(self)
    end
  end)

  row:SetScript("OnEnter", function(self)
    if not self.recipe then return end
    local recipe = self.recipe
    SPP.UI:BeginPreview(self, recipe)
    addSkillChance(recipe, SPP.UI.skill)
    local isForeverClient = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo().isForever
    if not isForeverClient then
      local phaseSuffix = recipe[SPP.R.PHASE_EXACT] == 1 and "" or T(" (assumed)")
      GameTooltip:AddLine(EXPANSIONS[recipe[SPP.R.EXPANSION]] .. " - " .. T("Phase %d", recipe[SPP.R.PHASE]) .. phaseSuffix, 0.7, 0.8, 1)
    end
    addRecipeReagents(recipe)
    if recipe[SPP.R.RECIPE_ITEM] then
      GameTooltip:AddLine(" ")
      SPP.UI:AppendPurchasableRecipeTooltip(GameTooltip, recipe, {
        expansion = SPP.UI.expansion,
        phase = SPP.UI.phase,
        includeSourceSummary = false,
        includeCraftCost = false
      })
    end
    GameTooltip:AddLine(SPP.Data:GetSourceSummary(recipe, SPP.UI.expansion, SPP.UI.phase), 0.8, 0.88, 1, true)
    local priceOptions = buildBrowserPriceOptions(recipe)
    local cost = SPP.Price:GetRecipeCost(recipe, priceOptions)
    GameTooltip:AddLine(" ")
    if cost then
      GameTooltip:AddDoubleLine(T("Craft Cost"), formatTooltipCoins(cost), 1, 0.82, 0, 1, 1, 1)
    else
      GameTooltip:AddLine(T("Price missing — scan at the Auction House."), 1, 0.65, 0.35, true)
    end
    local profit, details = SPP.Price:GetRecipeProfit(recipe, priceOptions)
    if profit and details then
      GameTooltip:AddDoubleLine(T("Auction Value"), formatTooltipCoins(details.grossRevenue), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddDoubleLine(T("After 5% AH Cut"), formatTooltipCoins(details.netRevenue), 1, 0.82, 0, 1, 1, 1)
      local marginText = details.margin and string.format(" (%s%.0f%%)", profit >= 0 and "+" or "", details.margin * 100) or ""
      local r, g, b = profit >= 0 and 0.1 or 1, profit >= 0 and 1 or 0.25, profit >= 0 and 0.1 or 0.25
      GameTooltip:AddDoubleLine(T("Craft Profit"), formatSignedCoins(profit) .. marginText, 1, 0.82, 0, r, g, b)
    end
    if SPP.Disenchant and SPP.Disenchant.EvaluateRecipe then
      local de = SPP.Disenchant:EvaluateRecipe(recipe, priceOptions)
      if de and de.deGross then
        GameTooltip:AddDoubleLine(T("Disenchant Value"), formatTooltipCoins(de.deGross), 0.72, 0.52, 1, 1, 1, 1)
        if de.deProfit then
          local marginText = de.deMargin and string.format(" (%s%.0f%%)", de.deProfit >= 0 and "+" or "", de.deMargin * 100) or ""
          local r, g, b = de.deProfit >= 0 and 0.1 or 1, de.deProfit >= 0 and 1 or 0.25, de.deProfit >= 0 and 0.1 or 0.25
          GameTooltip:AddDoubleLine(T("DE Profit"), formatSignedCoins(de.deProfit) .. marginText, 0.72, 0.52, 1, r, g, b)
        end
      end
    end
    local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
      and SPP.Client:GetCharactersKnowingRecipe(recipe[SPP.R.SPELL]) or {}
    if #crafters > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Known by: %s", table.concat(crafters, ", ")), 0.45, 1, 0.75, true)
    end
    GameTooltip:AddLine(T("Click for details. Right-click to open the recipe."), 0.45, 0.9, 1, true)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", closePreview)
  row:SetScript("OnHide", closePreview)
  row:Hide()
  return row
end

local function detailText(parent, x, y, width, height, lines, font)
  local text = label(parent, "", font)
  text:SetPoint("TOPLEFT", x, -y)
  text:SetWidth(width)
  text:SetJustifyH("LEFT")
  constrainFontString(text, height, lines, lines > 1)
  return text
end

local function openLibraryRecipe()
  local recipe = SPP.UI.selectedRecipe
  if not recipe then return end
  local ok, message = SPP.UI:OpenProfessionRecipe(recipe)
  if not ok and message then print("|cff75c94fCole:|r " .. message) end
end

local function previewDetailItem(control)
  if not control.itemId and not control.recipe then return end
  SPP.UI:BeginPreview(control, control.recipe, control.itemId, "ANCHOR_LEFT")
  if control.need then
    GameTooltip:AddDoubleLine(T("In bags / needed"), control.have .. " / " .. control.need, 0.7, 0.84, 1, 1, 1, 1)
  end
  GameTooltip:Show()
end

local function detailItem(parent, y, height)
  local control = CreateFrame("Button", nil, parent)
  control:SetPoint("TOPLEFT", 12, -y)
  control:SetPoint("TOPRIGHT", -12, -y)
  control:SetHeight(height)
  control:SetScript("OnEnter", previewDetailItem)
  control:SetScript("OnLeave", closePreview)
  control:SetScript("OnHide", closePreview)
  return control
end

function SPP.UI:CreateLibraryDetail(choices, selectProfession)
  local panel = createCard(self.browserPanel)
  self.libraryDetail = panel
  panel:SetPoint("TOPLEFT", self.browserPanel, "TOPRIGHT", 10, 0)
  panel:SetSize(346, 546)
  self.libraryProfession = dropdown(panel, 296, choices, selectProfession)
  positionDropdown(self.libraryProfession, panel, 5, -7)
  panel.empty = detailText(panel, 20, 214, 306, 68, 4, "GameFontHighlight")
  panel.empty:SetJustifyH("CENTER")
  local body = CreateFrame("Frame", nil, panel)
  panel.body = body
  body:SetAllPoints()
  panel.result = detailItem(body, 46, 52)
  local icon, holder = createFramedIcon(panel.result, 46)
  holder:SetPoint("LEFT", 0, 0)
  panel.icon = icon
  panel.title = detailText(panel.result, 59, 0, 260, 36, 2, "GameFontNormal")
  panel.skill = detailText(panel.result, 59, 35, 260, 16, 1)
  panel.result:SetScript("OnClick", openLibraryRecipe)

  panel.segments = {}
  for i, color in ipairs({COLORS.orange, COLORS.yellow, COLORS.green, COLORS.gray}) do
    local stripe = body:CreateTexture(nil, "ARTWORK")
    stripe:SetTexture(WHITE)
    stripe:SetVertexColor(color[1], color[2], color[3], 0.95)
    stripe:SetPoint("TOPLEFT", 13 + (i - 1) * 81, -108)
    stripe:SetSize(77, 3)
    panel.segments[i] = detailText(body, 13 + (i - 1) * 81, 114, 77, 16, 1)
    panel.segments[i]:SetJustifyH("CENTER")
  end
  panel.cost = createStatPill(body, T("Craft Cost"))
  panel.cost:SetPoint("TOPLEFT", 12, -139)
  panel.cost:SetWidth(158)
  panel.profit = createStatPill(body, T("Net Profit"))
  panel.profit:SetPoint("TOPRIGHT", -12, -139)
  panel.profit:SetWidth(158)
  panel.source = detailText(body, 14, 185, 318, 30, 2)
  panel.source:SetTextColor(0.97, 0.82, 0.62)
  panel.formula = detailItem(body, 217, 30)
  panel.formula.icon = panel.formula:CreateTexture(nil, "ARTWORK")
  panel.formula.icon:SetPoint("LEFT")
  panel.formula.icon:SetSize(24, 24)
  panel.formula.name = detailText(panel.formula, 31, 0, 287, 30, 2)
  panel.formula.name:SetTextColor(1, 0.84, 0.45)
  panel.formula:SetScript("OnClick", function() self:ShowRecipeOptions(self.selectedRecipe, true) end)
  panel.reagentTitle = detailText(body, 14, 254, 180, 16, 1, "GameFontNormalSmall")
  panel.bagTitle = detailText(body, 196, 254, 136, 16, 1, "GameFontNormalSmall")
  panel.bagTitle:SetJustifyH("RIGHT")
  panel.inputs = {}
  for i = 1, 8 do
    local input = detailItem(body, 274 + (i - 1) * 24, 23)
    styleRow(input, i)
    input.icon = input:CreateTexture(nil, "ARTWORK")
    input.icon:SetPoint("LEFT", 3, 0)
    input.icon:SetSize(19, 19)
    input.name = detailText(input, 28, 0, 202, 23, 1)
    input.count = detailText(input, 232, 0, 84, 23, 1)
    input.count:SetJustifyH("RIGHT")
    panel.inputs[i] = input
  end
  panel:EnableMouseWheel(true)
  panel:SetScript("OnMouseWheel", function(_, delta)
    local recipe = self.selectedRecipe
    if not recipe then return end
    local n = #(recipe[SPP.R.REAGENTS] or {}) / 2
    panel.offset = math.max(0, math.min(n - #panel.inputs, (panel.offset or 0) - delta))
    self:UpdateLibraryInputs()
  end)
  panel.map = button(body, T("Sources"), 158, 24)
  panel.map:SetPoint("BOTTOMLEFT", 12, 45)
  panel.map:SetScript("OnClick", function()
    local ok, message = SPP.Map:OpenRecipeSources(self.selectedRecipe, self.expansion, self.phase, panel.map)
    if not ok and message then print("|cff75c94fCole:|r " .. message) end
  end)
  panel.open = button(body, T("Open recipe"), 158, 24)
  panel.open:SetPoint("BOTTOMRIGHT", -12, 45)
  panel.open:SetScript("OnClick", openLibraryRecipe)
  panel.queue = button(body, T("Add to Craft List"), 322, 28, true)
  panel.queue:SetPoint("BOTTOM", 0, 10)
  panel.queue:SetScript("OnClick", function() self:QueueRecipe(self.selectedRecipe) end)
end

function SPP.UI:UpdateLibraryInputs()
  local panel, recipe = self.libraryDetail, self.selectedRecipe
  if not panel or not recipe then return end
  local raw = recipe[SPP.R.REAGENTS] or {}
  local bags = SPP.Inventory:GetBagCounts()
  panel.reagentTitle:SetText(T("Reagents") .. (#raw > 16 and ("  " .. (panel.offset + 1) .. "-" .. (panel.offset + 8) .. "/" .. (#raw / 2)) or ""))
  for i, input in ipairs(panel.inputs) do
    local j = (panel.offset + i) * 2
    local id, need = raw[j - 1], raw[j]
    input.itemId = id
    input:SetShown(id ~= nil)
    if id then
      input.have, input.need = bags[id] or 0, need
      input.icon:SetTexture(itemTexture(id))
      input.name:SetText(SPP.Data:GetItemName(id))
      input.count:SetText(input.have .. " / " .. need)
      if input.have >= need then input.count:SetTextColor(0.42, 1, 0.68)
      else input.count:SetTextColor(1, 0.7, 0.35) end
      refreshOwnedTooltip(input)
    end
  end
end

function SPP.UI:SelectLibraryRecipe(recipe)
  local panel = self.libraryDetail
  if not panel then return end
  if self.selectedRecipe ~= recipe then panel.offset = 0 end
  self.selectedRecipe = recipe
  for _, row in ipairs(self.recipeRows) do
    if recipe and row.recipe == recipe then row:LockHighlight() else row:UnlockHighlight() end
  end
  panel.empty:SetText(T("No recipes match. Try a different search or filter."))
  panel.empty:SetShown(not recipe)
  panel.body:SetShown(recipe ~= nil)
  if not recipe then return end
  panel.offset = panel.offset or 0
  panel.result.recipe = recipe
  panel.icon:SetTexture(recipeIcon(recipe))
  panel.title:SetText(SPP.Data:GetRecipeName(recipe))
  local skill = self.skill or 1
  local chance = SPP.Data:GetSkillupChance(recipe, skill)
  panel.skill:SetText(skill < recipe[SPP.R.LEARN] and (T("Skill required") .. " " .. recipe[SPP.R.LEARN])
    or (T("Skill-up chance at %d", skill) .. string.format("  %.0f%%", chance * 100)))
  for i, key in ipairs({SPP.R.ORANGE, SPP.R.YELLOW, SPP.R.GREEN, SPP.R.GRAY}) do
    panel.segments[i]:SetText(tostring(recipe[key]))
  end
  local opts = buildBrowserPriceOptions(recipe)
  local cost = SPP.Price:GetRecipeCost(recipe, opts)
  local profit = SPP.Price:GetRecipeProfit(recipe, opts)
  panel.cost.label:SetText(T("Craft Cost"))
  panel.profit.label:SetText(T("Net Profit"))
  panel.cost.value:SetText(cost and formatTooltipCoins(cost) or T("Price needed"))
  panel.profit.value:SetText(profit and formatSignedCoins(profit) or "—")
  if profit and profit < 0 then panel.profit.value:SetTextColor(1, 0.4, 0.35)
  else panel.profit.value:SetTextColor(0.45, 1, 0.72) end
  panel.source:SetText(SPP.Data:GetSourceSummary(recipe, self.expansion, self.phase))
  local formula = recipe[SPP.R.RECIPE_ITEM]
  panel.formula:SetShown(formula ~= nil)
  panel.formula.itemId = formula
  panel.formula.recipe = recipe
  if formula then
    panel.formula.icon:SetTexture(itemTexture(formula))
    panel.formula.name:SetText(SPP.Data:GetItemName(formula))
  end
  panel.bagTitle:SetText(T("In bags / needed"))
  panel.map:SetText(T("Sources"))
  panel.map:SetEnabled(#SPP.Data:GetMappableSources(recipe, self.expansion, self.phase) > 0)
  panel.open:SetText(T("Open recipe"))
  panel.queue:SetText(T("Add to Craft List"))
  self:UpdateLibraryInputs()
end

local function formatDeSummaryShort(deEval)
  local drops = deEval and deEval.eval and deEval.eval.drops
  if not drops or #drops == 0 then return "" end
  local parts = {}
  for i = 1, math.min(2, #drops) do
    local out = drops[i]
    local pct = math.floor((out.chance or 0) * 100 + 0.5)
    local name = SPP.Data:GetItemName(out.itemId)
    table.insert(parts, string.format("%d%% %s", pct, name))
  end
  return table.concat(parts, ", ")
end

local function getAnalysisRecipeBuyInfo(recipe, isKnown, maxExp, maxPhase)
  if not recipe or isKnown then return nil end
  local recipeItem = recipe[SPP.R.RECIPE_ITEM]
  if not recipeItem then return nil end

  local ownedCount = 0
  local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount
  if getCount then
    local ok, count = pcall(getCount, recipeItem, true)
    if ok and type(count) == "number" then ownedCount = count end
  end
  if ownedCount > 0 then
    return {
      needsBuy = false,
      inBags = true,
      recipeItem = recipeItem,
      badgeText = "|cff75c94f" .. T("Learn recipe (in bags)") .. "|r"
    }
  end

  local ahPrice
  if SPP.Price and SPP.Price.GetAuctionPrice then
    ahPrice = SPP.Price:GetAuctionPrice(recipeItem)
  end
  if not ahPrice and SPP.VanillaScanner and SPP.VanillaScanner.GetStoredPrice then
    ahPrice = SPP.VanillaScanner:GetStoredPrice(recipeItem)
  end
  local vendorBase = SPP.Data and SPP.Data.GetVendorPrice and SPP.Data:GetVendorPrice(recipeItem) or nil
  local vendorPrice
  if vendorBase and vendorBase > 0 then
    vendorPrice = (SPP.Data.GetDiscountedVendorPrice and select(1, SPP.Data:GetDiscountedVendorPrice(recipeItem)))
      or vendorBase
  end
  local isBopRecipe = SPP.Data and SPP.Data.IsItemBop and SPP.Data:IsItemBop(recipeItem) or false

  local badgeText
  if ahPrice and ahPrice > 0 then
    badgeText = "|cffffb84d" .. T("Buy recipe: AH %s", formatCompactBuyPrice(ahPrice)) .. "|r"
  elseif vendorPrice and vendorPrice > 0 then
    badgeText = "|cffffb84d" .. T("Buy recipe: Vendor %s", formatCompactBuyPrice(vendorPrice)) .. "|r"
  elseif isBopRecipe then
    badgeText = "|cffff9944" .. T("Recipe required (BoP)") .. "|r"
  else
    badgeText = "|cffff9944" .. T("Buy recipe: no AH price") .. "|r"
  end

  return {
    needsBuy = true,
    inBags = false,
    recipeItem = recipeItem,
    ahPrice = ahPrice,
    vendorPrice = vendorPrice,
    isBopRecipe = isBopRecipe,
    badgeText = badgeText
  }
end

function SPP.UI:CreateAnalysisRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(32)
  row:SetFrameLevel(parent:GetFrameLevel() + 1)
  row:SetPoint("TOPLEFT", 8, -62 - ((index - 1) * 34))
  row:SetPoint("TOPRIGHT", -20, -62 - ((index - 1) * 34))
  styleRow(row, index)

  row.accent = row:CreateTexture(nil, "ARTWORK")
  row.accent:SetWidth(3)
  row.accent:SetPoint("TOPLEFT", 0, -2)
  row.accent:SetPoint("BOTTOMLEFT", 0, 2)
  row.accent:SetTexture("Interface\\Buttons\\WHITE8X8")
  row.accent:SetVertexColor(0.25, 0.9, 0.35, 0.9)

  local iconTex, iconHolder = createFramedIcon(row, 24, "OVERLAY")
  iconHolder:SetPoint("LEFT", 7, 0)
  row.icon = iconTex

  row.name = gridLabel(row, analysisCols.name)
  row.professionBtn = CreateFrame("Button", nil, row)
  row.professionBtn:SetPoint("LEFT", analysisCols.profession[1], 0)
  row.professionBtn:SetSize(analysisCols.profession[2], 28)
  row.profession = label(row.professionBtn, "", "GameFontDisableSmall")
  row.profession:SetAllPoints()
  row.profession:SetJustifyH("LEFT")
  row.profession:SetTextColor(0.93, 0.78, 0.57)
  constrainFontString(row.profession, 28, 1, false)

  row.buyBadge = label(row, "", "GameFontDisableSmall")
  row.buyBadge:SetPoint("TOPLEFT", analysisCols.detail[1], -2)
  row.buyBadge:SetWidth(analysisCols.detail[2])
  row.buyBadge:SetJustifyH("LEFT")
  constrainFontString(row.buyBadge, 14, 1, false)
  row.buyBadge:Hide()

  row.detail = gridLabel(row, analysisCols.detail)
  row.detail:SetTextColor(0.90, 0.80, 0.66)
  row.craftCost = gridLabel(row, analysisCols.cost)
  row.value = gridLabel(row, analysisCols.value)
  row.profit = gridLabel(row, analysisCols.profit)
  row.roi = gridLabel(row, analysisCols.roi)
  row.ahButton = button(row, T("AH"), 34, 20)
  row.ahButton:SetPoint("LEFT", analysisCols.actions[1], 0)
  row.ahButton:SetScript("OnClick", function()
    if row.entry and row.entry.recipe and SPP.VanillaScanner and SPP.VanillaScanner.SearchRecipeReagents then
      local _, message = SPP.VanillaScanner:SearchRecipeReagents(row.entry.recipe)
      if message then print("|cff75c94fCole:|r " .. message) end
    end
  end)
  row.ahButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText(T("Search Reagents at Auction House"), 1, 1, 1)
    GameTooltip:AddLine(T("Opens all non-vendor reagents for this recipe in one Auction House list."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  row.ahButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  row.queueButton = button(row, "+", 24, 20)
  row.queueButton:SetPoint("LEFT", analysisCols.actions[1] + 38, 0)
  row.queueButton:SetScript("OnClick", function() SPP.UI:QueueRecipe(row.entry and row.entry.recipe) end)
  row.queueButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText(T("Add to Craft List"), 1, 1, 1)
    GameTooltip:AddLine(T("Adds 1x of this recipe to your Craft List."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  row.queueButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  row.map = button(row, T("Map"), 58, 20)
  row.map:SetPoint("LEFT", analysisCols.actions[1] + 66, 0)
  row.map:SetScript("OnClick", function()
    if not row.entry or not row.entry.recipe then return end
    local ok, message = SPP.Map:OpenRecipeSources(row.entry.recipe, SPP.UI.expansion, SPP.UI.phase, row.map)
    if message then print("|cff75c94fCole:|r " .. message) end
  end)

  local function openRowProfession()
    if not row.entry or not row.entry.recipe then return end
    local ok, message = SPP.UI:OpenProfessionRecipe(row.entry.recipe)
    if not ok and message then print("|cff75c94fCole:|r " .. message) end
  end
  row:SetScript("OnClick", openRowProfession)
  row.professionBtn:SetScript("OnClick", openRowProfession)

  local function showAnalysisTooltip(owner)
    local entry = row.entry
    if not entry or not entry.recipe then return end
    local recipe = entry.recipe
    SPP.UI:BeginPreview(owner, recipe)
    local profLabel = SPP.Client and SPP.Client.GetProfessionDisplayName
      and SPP.Client:GetProfessionDisplayName(entry.profession) or entry.profession
    GameTooltip:AddDoubleLine(profLabel, T("Skill") .. " " .. tostring(recipe[SPP.R.LEARN] or 1), 0.7, 0.85, 1, 1, 1, 1)
    if entry.buyInfo and entry.buyInfo.needsBuy then
      if entry.buyInfo.ahPrice and entry.buyInfo.ahPrice > 0 then
        GameTooltip:AddDoubleLine(T("Recipe not learned"), T("Buy on AH: %s", formatTooltipCoins(entry.buyInfo.ahPrice)), 1, 0.65, 0.2, 1, 0.85, 0.25)
      elseif entry.buyInfo.vendorPrice and entry.buyInfo.vendorPrice > 0 then
        GameTooltip:AddDoubleLine(T("Recipe not learned"), T("Buy from Vendor: %s", formatTooltipCoins(entry.buyInfo.vendorPrice)), 1, 0.65, 0.2, 1, 0.85, 0.25)
      else
        GameTooltip:AddDoubleLine(T("Recipe not learned"), T("Recipe must be purchased / obtained"), 1, 0.65, 0.2, 1, 0.55, 0.3)
      end
    elseif entry.buyInfo and entry.buyInfo.inBags then
      GameTooltip:AddDoubleLine(T("Recipe not learned"), T("Scroll is in your bags"), 0.45, 1, 0.45, 0.45, 1, 0.45)
    end
    if recipe[SPP.R.RECIPE_ITEM] then
      SPP.UI:AppendPurchasableRecipeTooltip(GameTooltip, recipe, {
        expansion = SPP.UI.expansion,
        phase = SPP.UI.phase,
        includeSourceSummary = true,
        includeCraftCost = false
      })
    else
      local summary = SPP.Data:GetPrimarySourceLabel(recipe, SPP.UI.expansion, SPP.UI.phase)
        or SPP.Data:GetSourceSummary(recipe, SPP.UI.expansion, SPP.UI.phase)
      if summary then
        GameTooltip:AddDoubleLine(T("Source"), summary, 1, 0.82, 0, 0.78, 0.88, 1)
      end
    end

    GameTooltip:AddLine(" ")
    local reagents = recipe[SPP.R.REAGENTS] or {}
    local priceOpts = entry.priceOptions or buildBrowserPriceOptions(recipe)
    for i = 1, #reagents, 2 do
      local itemId, qty = reagents[i], reagents[i + 1]
      local unit = SPP.Price:GetEffectivePrice(itemId, priceOpts, {}) or SPP.Price:GetUnitPrice(itemId)
      local rightText = unit
        and ("x" .. qty .. "  (" .. formatTooltipCoins(unit * qty) .. ")")
        or ("x" .. qty)
      GameTooltip:AddDoubleLine(SPP.Data:GetItemName(itemId), rightText, 1, 0.82, 0, 1, 1, 1)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(T("Craft Cost"), formatTooltipCoins(entry.craftCost), 1, 0.82, 0, 1, 1, 1)
    if entry.ahDetails then
      GameTooltip:AddDoubleLine(T("Auction Value"), formatTooltipCoins(entry.ahDetails.grossRevenue), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddDoubleLine(T("After 5% AH Cut"), formatTooltipCoins(entry.ahDetails.netRevenue), 1, 0.82, 0, 1, 1, 1)
      local ap = entry.ahDetails.profit
      local marginText = entry.ahDetails.margin and string.format(" (%s%.0f%%)", ap >= 0 and "+" or "", entry.ahDetails.margin * 100) or ""
      local r, g, b = ap >= 0 and 0.1 or 1, ap >= 0 and 1 or 0.25, ap >= 0 and 0.1 or 0.25
      GameTooltip:AddDoubleLine(T("Craft Profit"), formatSignedCoins(ap) .. marginText, 1, 0.82, 0, r, g, b)
    end
    if entry.deEval and entry.deEval.deGross then
      GameTooltip:AddLine(" ")
      GameTooltip:AddDoubleLine(T("Disenchant Value"), formatTooltipCoins(entry.deEval.deGross), 0.72, 0.52, 1, 1, 1, 1)
      if entry.deEval.deNet then
        GameTooltip:AddDoubleLine(T("After 5% AH Cut"), formatTooltipCoins(entry.deEval.deNet), 0.72, 0.52, 1, 1, 1, 1)
      end
      if entry.deEval.deProfit then
        local dp = entry.deEval.deProfit
        local marginText = entry.deEval.deMargin and string.format(" (%s%.0f%%)", dp >= 0 and "+" or "", entry.deEval.deMargin * 100) or ""
        local r, g, b = dp >= 0 and 0.1 or 1, dp >= 0 and 1 or 0.25, dp >= 0 and 0.1 or 0.25
        GameTooltip:AddDoubleLine(T("DE Profit"), formatSignedCoins(dp) .. marginText, 0.72, 0.52, 1, r, g, b)
      end
      for _, out in ipairs((entry.deEval.eval and entry.deEval.eval.drops) or {}) do
        local qtyText = out.minQty == out.maxQty and tostring(out.minQty) or (out.minQty .. "-" .. out.maxQty)
        local leftText = string.format("  %d%% %s (%s)", math.floor(out.chance * 100 + 0.5), SPP.Data:GetItemName(out.itemId), qtyText)
        local rightText = out.expectedValue and formatTooltipCoins(out.expectedValue) or "|cff888888—|r"
        GameTooltip:AddDoubleLine(leftText, rightText, 0.82, 0.76, 0.96, 0.9, 0.9, 0.9)
      end
    end
    if entry.crafters and #entry.crafters > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Known by: %s", table.concat(entry.crafters, ", ")), 0.45, 1, 0.75, true)
    end
    local myProfs = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions() or {}
    if myProfs[entry.profession] then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Click to open %s at this recipe.", profLabel), 0.45, 0.9, 1, true)
    end
    GameTooltip:Show()
  end

  row:SetScript("OnEnter", function(self) showAnalysisTooltip(self) end)
  row:SetScript("OnLeave", closePreview)
  row:SetScript("OnHide", closePreview)
  row.professionBtn:SetScript("OnEnter", function(btn)
    if row.entry then
      local myProfs = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions() or {}
      if myProfs[row.entry.profession] then
        row.profession:SetTextColor(1, 0.88, 0.45)
      end
    end
    showAnalysisTooltip(row)
  end)
  row.professionBtn:SetScript("OnLeave", function()
    row.profession:SetTextColor(0.93, 0.78, 0.57)
    closePreview(row)
  end)

  row.map:Hide()
  row:Hide()
  return row
end

function SPP.UI:CreatePlanRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(52)
  row:SetFrameLevel(parent:GetFrameLevel() + 1)
  row:SetPoint("TOPLEFT", 8, -96 - ((index - 1) * 53))
  row:SetPoint("TOPRIGHT", -18, -96 - ((index - 1) * 53))
  styleRow(row, index)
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
  -- Keep the action in a predictable column, clear of the item and materials.
  local badge = CreateFrame("Frame", nil, row)
  badge:SetSize(130, 21)
  badge:SetPoint("TOPRIGHT", -218, -1)
  badge:EnableMouse(false)
  surface(badge, { 0.94, 0.65, 0.27 }, { 0.37, 0.17, 0.055 })
  row.acquisitionBadge = badge
  row.acquisitionIcon = badge:CreateTexture(nil, "ARTWORK")
  row.acquisitionIcon:SetSize(17, 17)
  row.acquisitionIcon:SetPoint("LEFT", 4, 0)
  row.acquisitionLabel = label(badge, "", "GameFontHighlightSmall")
  row.acquisitionLabel:SetPoint("LEFT", 24, 0)
  row.acquisitionLabel:SetPoint("RIGHT", -3, 0)
  row.acquisitionLabel:SetJustifyH("CENTER")
  row.acquisitionLabel:SetTextColor(1, 0.91, 0.65)
  constrainFontString(row.acquisitionLabel, 16, 1, false)
  badge:Hide()
  row.name = label(row, "")
  row.name:SetPoint("TOPLEFT", 98, -3)
  row.name:SetPoint("TOPRIGHT", -218, -3)
  row.name:SetJustifyH("LEFT")
  constrainFontString(row.name, 14, 1, false)
  row.materials = label(row, "", "GameFontDisableSmall")
  row.materials:SetPoint("TOPLEFT", 98, -22)
  row.materials:SetPoint("TOPRIGHT", -218, -22)
  row.materials:SetJustifyH("LEFT")
  row.materials:SetTextColor(0.92, 0.81, 0.66)
  constrainFontString(row.materials, 28, 2, true)
  row.crafts = label(row, "")
  row.crafts:SetPoint("RIGHT", -160, 0)
  row.crafts:SetWidth(54)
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
    if self.step.rankUnlock and self.step.unlockInfo then
      local unlock = self.step.unlockInfo
      local profName = SPP.Client and SPP.Client.GetProfessionDisplayName
        and SPP.Client:GetProfessionDisplayName(unlock.profession) or unlock.profession
      GameTooltip:SetText(T("Unlock %s: %s (%d-%d)", T(unlock.tier), profName, unlock.cap, unlock.nextCap), 1, 0.85, 0.25)
      GameTooltip:AddLine(T("Required to raise %s above skill %d.", profName, unlock.cap), 0.9, 0.9, 0.9, true)
      if unlock.note and unlock.note ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T(unlock.note), 1, 0.82, 0.2, true)
      end
      local hasMappable = false
      for _, source in ipairs(unlock.sources or {}) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(SPP.Data:GetSourceText(source, false), 0.8, 0.9, 1, true)
        local command = SPP.Map and SPP.Map.GetTomTomCommand and SPP.Map:GetTomTomCommand(source) or nil
        if command then
          hasMappable = true
          GameTooltip:AddLine(command, 0.45, 1, 0.45, true)
        elseif source[SPP.S.MAP_ID] then
          hasMappable = true
        end
      end
      if hasMappable then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("Click to open map / set TomTom waypoint."), 0.45, 1, 0.45, true)
      end
      GameTooltip:Show()
      return
    end
    if self.step.gathering then
      GameTooltip:SetText(T("Mine ore veins"), 0.55, 0.85, 1)
      GameTooltip:AddDoubleLine(T("Skill"), self.step.fromSkill .. " - " .. self.step.toSkill, 0.7, 0.8, 1, 1, 1, 1)
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(
        T("No smelting recipe grants skill-ups in this range. Mine ore veins in the world until skill %d to continue smelting.", self.step.toSkill),
        0.9, 0.9, 0.9, true
      )
      GameTooltip:Show()
      return
    end
    if self.step.prep then
      local prepProf = self.step.recipe and self.step.recipe[SPP.R.PROFESSION]
      local profName = prepProf and SPP.Client and SPP.Client.GetProfessionDisplayName
        and SPP.Client:GetProfessionDisplayName(prepProf) or prepProf or ""
      SPP.UI:BeginPreview(self, self.step.recipe)
      if self.step.prepForName and self.step.prepForName ~= "" then
        GameTooltip:AddLine(T("Intermediate prep craft for %s", self.step.prepForName), 0.85, 0.92, 1, true)
      end
      if profName ~= "" then
        GameTooltip:AddDoubleLine(T("Profession"), profName, 0.7, 0.8, 1, 1, 1, 1)
      end
      GameTooltip:AddDoubleLine(T("Expected crafts"), formatCraftCount(self.step.expectedCrafts), 0.7, 0.8, 1, 1, 1, 1)
      if self.prepTotal and self.prepRemaining ~= nil then
        local prepDoneCount = math.max(0, self.prepTotal - self.prepRemaining)
        local progText = self.prepRemaining == 0
          and T("Done (%d / %d)", self.prepTotal, self.prepTotal)
          or T("%d / %d (%d left)", prepDoneCount, self.prepTotal, self.prepRemaining)
        local pr, pg, pb = self.prepRemaining == 0 and 0.35 or 1, self.prepRemaining == 0 and 1 or 0.85, self.prepRemaining == 0 and 0.45 or 0.25
        GameTooltip:AddDoubleLine(T("Progress"), progText, 0.7, 0.8, 1, pr, pg, pb)
      end
      if self.step.prepOutputItem and (self.step.prepOutputQty or 0) > 0 then
        GameTooltip:AddDoubleLine(T("Produces"), SPP.Data:GetItemName(self.step.prepOutputItem) .. " x" .. formatQuantity(self.step.prepOutputQty), 0.7, 0.8, 1, 0.55, 1, 0.65)
      end
      GameTooltip:AddDoubleLine(T("Craft time"), formatDuration(self.step.craftSeconds, self.step.craftTimeEstimated), 0.7, 0.8, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine(T("Step Total"), formatTooltipCoins(self.step.cost), 0.7, 0.84, 1, 1, 0.9, 0.55)
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Materials for this prep step"), 1, 0.82, 0)
      local prepMats = getStepMaterialRows(self.step)
      for _, material in ipairs(prepMats) do
        GameTooltip:AddDoubleLine(material.name, "x" .. formatQuantity(material.quantity), 0.9, 0.9, 0.9, 1, 1, 1)
      end
      local myProfs = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions() or {}
      if prepProf and myProfs[prepProf] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("Click to open %s at this recipe.", profName), 0.45, 0.9, 1, true)
      end
      GameTooltip:Show()
      return
    end
    SPP.UI:BeginPreview(self, self.step.recipe, self.step.recipeItem or self.step.acquisitionItem)
    GameTooltip:AddDoubleLine(T("Skill"), self.step.fromSkill .. " - " .. self.step.toSkill, 0.7, 0.8, 1, 1, 1, 1)
    if not self.step.mandatory then addSkillChance(self.step.recipe, self.step.fromSkill) end
    GameTooltip:AddDoubleLine(T("Expected crafts"), string.format("%.1f", self.step.expectedCrafts), 0.7, 0.8, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(T("Craft time"), formatDuration(self.step.craftSeconds, self.step.craftTimeEstimated), 0.7, 0.8, 1, 1, 1, 1)
    GameTooltip:AddLine(" ")
    -- Use only the stored step allocation. Repricing the full recipe here counts
    -- separate prep steps again and can mislabel their cost as bag savings.
    local acqCost = self.step.acquisitionCost or 0
    local grossCost = self.step.grossCost or self.step.cost or 0
    local matBuyCost = math.max(0, grossCost - acqCost)
    local showVendorRecovery = SPP.UI.plan and SPP.UI.plan.subtractVendorSell and (self.step.vendorRecovery or 0) > 0
    GameTooltip:AddDoubleLine(T("Materials (to buy)"), formatTooltipCoins(matBuyCost), 0.7, 0.8, 1, 1, 1, 1)
    if acqCost > 0 then
      local acqLabel = self.step.acquisitionKind == "vendor" and T("Recipe Cost (Vendor)")
        or (self.step.acquisitionKind == "auction" and T("Recipe Cost (AH)") or T("Recipe Cost"))
      GameTooltip:AddDoubleLine(acqLabel, formatTooltipCoins(acqCost), 0.7, 0.8, 1, 1, 0.82, 0.2)
    end
    if showVendorRecovery then
      GameTooltip:AddDoubleLine(T("Vendor Sellback"), "-" .. formatTooltipCoins(self.step.vendorRecovery), 0.7, 0.8, 1, 0.45, 1, 0.45)
    end
    local net = self.step.cost or grossCost
    GameTooltip:AddDoubleLine(T("Step Total"), formatTooltipCoins(net), 0.7, 0.8, 1, 1, 0.92, 0.55)
    if self.step.expectedCrafts > 0 then
      GameTooltip:AddDoubleLine(T("Cost per craft"), formatTooltipCoins(net / self.step.expectedCrafts), 0.7, 0.8, 1, 1, 1, 1)
    end
    local gain = self.step.toSkill - self.step.fromSkill
    if gain > 0 then
      GameTooltip:AddDoubleLine(T("Avg cost / +1 skill"), formatTooltipCoins(net / gain), 0.7, 0.8, 1, 0.85, 0.95, 1)
    end
    if self.step.usedInventory then
      GameTooltip:AddLine(T("This step already accounts for your supplies."), 0.45, 1, 0.75, true)
    end
    if self.step.mandatory then
      if self.step.recipe[SPP.R.REQUIRED] then
        GameTooltip:AddLine(T("Required reusable profession tool; planned exactly once unless it is already in the selected inventory."), 1, 0.82, 0.2, true)
      elseif (self.step.skillGain or 0) > 0 then
        GameTooltip:AddLine(T("Required progression craft; planned exactly once with a guaranteed skill-up."), 1, 0.82, 0.2, true)
      else
        GameTooltip:AddLine(T("Required progression craft; planned exactly once without assuming a skill-up at this level."), 1, 0.82, 0.2, true)
      end
    end
    if self.step.acquisitionKind or self.step.recipe[SPP.R.RECIPE_ITEM] then
      GameTooltip:AddLine(" ")
      local texture = acquisitionIcons[self.step.acquisitionKind]
      local marker = texture and ("|T" .. texture .. ":16:16|t ") or ""
      if self.step.acquisitionKind == "trainer" then
        GameTooltip:AddLine(marker .. T("Recipe must be trained before this step."), 1, 0.82, 0.2, true)
      elseif self.step.acquisitionKind == "owned" then
        GameTooltip:AddLine(marker .. T("Learn %s from your inventory before this step.", SPP.Data:GetItemName(self.step.recipeItem)), 1, 0.82, 0.2, true)
      elseif self.step.acquisitionKind == "vendor" then
        GameTooltip:AddLine(marker .. T("Buy and learn %s before this step.", SPP.Data:GetItemName(self.step.recipeItem)), 1, 0.82, 0.2, true)
      elseif self.step.acquisitionKind == "auction" then
        GameTooltip:AddLine(marker .. T("Buy and learn %s; a fresh auction listing was confirmed.", SPP.Data:GetItemName(self.step.recipeItem)), 1, 0.82, 0.2, true)
      end
      if self.step.recipe[SPP.R.RECIPE_ITEM] then
        SPP.UI:AppendPurchasableRecipeTooltip(GameTooltip, self.step.recipe, {
          acquisitionKind = self.step.acquisitionKind,
          expansion = SPP.UI.expansion,
          phase = SPP.UI.phase,
          includeSourceSummary = self.step.acquisitionKind ~= "auction",
          includeCraftCost = false
        })
      end
      local sources = SPP.Data:GetAvailableSources(self.step.recipe, SPP.UI.expansion, SPP.UI.phase)
      if sources[1] then GameTooltip:AddLine(SPP.Data:GetSourceText(sources[1], false), 0.8, 0.9, 1, true) end
      if self.step.acquisitionKind then
        GameTooltip:AddLine(T("Click to see every source and map location."), 0.45, 0.9, 1, true)
      end
    end
    local recipeReagents = self.step.recipe[SPP.R.REAGENTS] or {}
    local materials = getStepMaterialRows(self.step)
    local materialIds = {}
    for _, m in ipairs(materials) do materialIds[m.itemId] = true end
    local decomposed = false
    for i = 1, #recipeReagents, 2 do
      if #materials > 0 and not materialIds[recipeReagents[i]] then
        decomposed = true
        break
      end
    end
    if decomposed and #recipeReagents > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Recipe reagents (per craft)"), 0.7, 0.85, 1)
      for i = 1, #recipeReagents, 2 do
        GameTooltip:AddDoubleLine(SPP.Data:GetItemName(recipeReagents[i]), "x" .. tostring(recipeReagents[i + 1]), 0.85, 0.9, 1, 1, 1, 1)
      end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Shopping materials for this step"), 1, 0.82, 0)
    if #materials == 0 then
      GameTooltip:AddLine(T("None; covered by bags or earlier crafted outputs."), 0.55, 0.85, 0.55, true)
    else
      for _, material in ipairs(materials) do
        GameTooltip:AddDoubleLine(material.name, "x" .. formatQuantity(material.quantity), 0.9, 0.9, 0.9, 1, 1, 1)
      end
    end
    if self.step.craftTimeEstimated then
      GameTooltip:AddLine(T("Time uses the 3-second fallback because the client did not expose this recipe's cast time."), 0.75, 0.75, 0.75, true)
    end
    local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
      and SPP.Client:GetCharactersKnowingRecipe(self.step.recipe[SPP.R.SPELL]) or {}
    if #crafters > 0 then
      GameTooltip:AddLine(T("Known by: %s", table.concat(crafters, ", ")), 0.45, 1, 0.75, true)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", closePreview)
  row:SetScript("OnHide", closePreview)
  row:SetScript("OnClick", function(self)
    if not self.step or self.step.gathering then return end
    if self.step.prep and self.step.recipe then
      local ok, message = SPP.UI:OpenProfessionRecipe(self.step.recipe)
      if not ok and message then print("|cff75c94fCole:|r " .. message) end
      return
    end
    if self.step.rankUnlock and self.step.unlockInfo and SPP.Map then
      local sources = self.step.unlockInfo.sources or {}
      local ok, message
      if #sources > 1 and SPP.Map.OpenSourcePicker then
        ok, message = SPP.Map:OpenSourcePicker(self.step.recipe, sources, self)
      elseif sources[1] and SPP.Map.OpenSource then
        ok, message = SPP.Map:OpenSource(sources[1])
      end
      if message then print("|cff75c94fCole:|r " .. message) end
      return
    end
    if self.step.acquisitionKind then
      SPP.UI:ShowRecipeOptions(self.step.recipe)
    elseif SPP.Companion and SPP.Companion.SelectRecipeInWindow then
      SPP.Companion:SelectRecipeInWindow(self.step.recipe, SPP.Companion.activeMode or "trade")
    end
  end)
  row:Hide()
  return row
end

local function usesMaterial(step, itemId)
  return step and step.recipe and (step.acquisitionItem == itemId
    or (step.materials and (step.materials[itemId] or 0) > 0.001))
end

local function highlightMaterial(itemId)
  for _, row in ipairs(SPP.UI.planRows or {}) do
    if itemId and usesMaterial(row.step, itemId) then
      row:LockHighlight()
    else
      row:UnlockHighlight()
    end
  end
end

local function addMaterialSteps(plan, itemId)
  local count = 0
  for i, step in ipairs(plan and plan.steps or {}) do
    if usesMaterial(step, itemId) then
      count = count + 1
      if count == 1 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("Used in this route"), 1, 0.82, 0.35)
      end
      if count <= 4 then
        local name = SPP.Data:GetRecipeName(step.recipe)
        GameTooltip:AddLine(string.format("%d. %s", i, name), 0.82, 0.92, 1, true)
      end
    end
  end
  if count > 4 then GameTooltip:AddLine(T("Other steps: %d", count - 4), 0.7, 0.8, 1) end
  return count
end

function SPP.UI:CreateShoppingRow(parent, index)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(32)
  row:SetPoint("TOPLEFT", 8, -67 - ((index - 1) * 33))
  row:SetPoint("TOPRIGHT", -18, -67 - ((index - 1) * 33))
  styleRow(row, index)
  local iconTex, iconHolder = createFramedIcon(row, 22, "ARTWORK")
  iconHolder:SetPoint("LEFT", 5, 0)
  row.icon = iconTex
  row.name = label(row, "")
  row.name:SetPoint("LEFT", iconHolder, "RIGHT", 7, 0)
  row.name:SetPoint("RIGHT", -150, 0)
  row.name:SetJustifyH("LEFT")
  constrainFontString(row.name, 28, 2, true)
  row.quantity = label(row, "")
  row.quantity:SetPoint("RIGHT", -112, 0)
  row.quantity:SetWidth(36)
  row.quantity:SetJustifyH("RIGHT")
  row.cost = label(row, "")
  row.cost:SetPoint("RIGHT", -6, 0)
  row.cost:SetWidth(104)
  row.cost:SetJustifyH("RIGHT")
  constrainFontString(row.cost, 16, 1, false)
  local function showMaterial(self)
    local material = self.material
    if not material then return end
    SPP.UI.hoveredShoppingRow = self
    SPP.UI:BeginPreview(self, material.recipe, material.itemId, "ANCHOR_LEFT")
    local plan = SPP.UI.plan
    local discovery = plan and plan.priceDiscovery
    if discovery then
      GameTooltip:AddLine(T("Scan this item to compare routes. The shopping list will be calculated afterwards."), 1, 0.82, 0.35, true)
    else
      GameTooltip:AddDoubleLine(T("Planned purchase"), "x" .. material.quantity, 0.7, 0.84, 1, 1, 1, 1)
    end
    local unitPrice, provider = material.unitPrice, material.provider
    if unitPrice then
      GameTooltip:AddDoubleLine(T("Unit Price"), formatTooltipCoins(unitPrice), 0.7, 0.84, 1, 1, 1, 1)
      if provider then
        GameTooltip:AddDoubleLine(T("Source"), SPP.Price:FormatProviderName(provider), 0.7, 0.84, 1, 1, 1, 1)
      end
      if not discovery then
        local lineCost = unitPrice * material.quantity
        GameTooltip:AddDoubleLine(T("Total Cost"), formatTooltipCoins(lineCost), 1, 0.82, 0.35, 1, 0.92, 0.55)
        local total = SPP.UI.shoppingEstimatedTotal or 0
        if total > 0 and lineCost > 0 and not SPP.UI.shoppingMissingPrices then
          local share = lineCost * 100 / total
          GameTooltip:AddDoubleLine(T("Share of Shopping Cost"), string.format("%.0f%%", share), 0.7, 0.84, 1, 1, 0.92, 0.55)
          if share >= 25 and not material.vendor and not material.recipe then
            GameTooltip:AddLine(T("High-cost bottleneck material — consider farming or checking alt banks."), 1, 0.82, 0.2, true)
          end
        end
      end
    elseif not discovery then
      GameTooltip:AddLine(T("Price missing — scan at the Auction House."), 1, 0.65, 0.35, true)
    end
    local count = 0
    if not discovery then
      local bags = SPP.Inventory:GetBagCounts()
      GameTooltip:AddDoubleLine(T("Currently in bags"), "x" .. (bags[material.itemId] or 0), 0.7, 0.84, 1, 1, 1, 1)
      count = addMaterialSteps(plan, material.itemId)
      highlightMaterial(material.itemId)
    end
    if material.recipe then
      GameTooltip:AddLine(" ")
      SPP.UI:AppendPurchasableRecipeTooltip(GameTooltip, material.recipe, {
        acquisitionKind = material.acquisitionKind,
        expansion = SPP.UI.expansion,
        phase = SPP.UI.phase,
        includeSourceSummary = true,
        includeCraftCost = true
      })
      local sources = SPP.Data:GetAvailableSources(material.recipe, SPP.UI.expansion, SPP.UI.phase)
      for idx = 1, math.min(3, #sources) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(SPP.Data:GetSourceText(sources[idx], false), 0.8, 0.9, 1, true)
      end
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Click to see every source and map location."), 0.45, 1, 0.45, true)
    else
      if material.vendor then
        GameTooltip:AddLine(T("Fixed-price profession vendor supply (excluded from AH scans)."), 0.45, 1, 0.45, true)
      end
      if count > 0 then
        GameTooltip:AddLine(T("Click to jump to the first step that uses this material."), 0.45, 0.9, 1, true)
      end
    end
    GameTooltip:Show()
  end
  row:SetScript("OnEnter", showMaterial)
  local function clearHover(self)
    if SPP.UI.hoveredShoppingRow == self then
      SPP.UI.hoveredShoppingRow = nil
      highlightMaterial(nil)
      closePreview(self)
    end
  end
  row:SetScript("OnLeave", clearHover)
  row:SetScript("OnHide", clearHover)
  row:SetScript("OnClick", function(self)
    local material, ui = self.material, SPP.UI
    if not material then return end
    if material.recipe then
      ui:ShowRecipeOptions(material.recipe)
      return
    end
    local steps = ui.plan and ui.plan.steps or {}
    for i, step in ipairs(steps) do
      if usesMaterial(step, material.itemId) then
        ui.planOffset = math.min(i - 1, math.max(0, #steps - VISIBLE_PLAN_ROWS))
        ui:UpdatePlanRows()
        if ui.hoveredShoppingRow == self then highlightMaterial(material.itemId) end
        break
      end
    end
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
  frame.solidBackground = surface(frame, { 0.68, 0.45, 0.21 }, { 0.088, 0.052, 0.038 })
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta)
    local count = #(self.recipeOptionEntries or {})
    self.recipeOptionOffset = math.max(0, math.min(math.max(0, count - 6), (self.recipeOptionOffset or 0) - delta))
    self:UpdateRecipeOptionsFrame()
  end)
  local title = label(frame, T("Recipe acquisition"), "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 18, -16)
  title:SetPoint("TOPRIGHT", -42, -16)
  title:SetJustifyH("LEFT")
  constrainFontString(title, 20, 1, false)
  frame.title = title
  frame.subtitle = label(frame, T("Required route recipes first; choose Sources for trainers, vendors and distances."), "GameFontHighlightSmall")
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
    styleRow(row, index)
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
    row.sources = button(row, T("Sources"), 78, 22)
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
      SPP.UI:BeginPreview(row, recipe, recipe[SPP.R.RECIPE_ITEM])
      if row.entry.seasonal then
        GameTooltip:AddLine(T("Excluded from the route until this character has learned it."), 1, 0.45, 0.25, true)
      elseif row.entry.acquisitionKind == "vendor-optional" then
        GameTooltip:AddLine(T("The no-travel route is active. Enable vendor trips only if this saving is worth the journey."), 1, 0.82, 0.2, true)
      elseif row.entry.acquisitionKind == "vendor-unconfirmed" then
        GameTooltip:AddLine(T("The route does not assume this recipe until vendor stock or an auction listing is confirmed."), 1, 0.82, 0.2, true)
      end
      SPP.UI:AppendPurchasableRecipeTooltip(GameTooltip, recipe, {
        acquisitionKind = row.entry.acquisitionKind,
        expansion = self.expansion,
        phase = self.phase,
        includeSourceSummary = false,
        includeCraftCost = true
      })
      local sources = SPP.Data:GetAvailableSources(recipe, self.expansion, self.phase)
      for i = 1, math.min(3, #sources) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(SPP.Data:GetSourceText(sources[i], true), 0.85, 0.9, 1, true)
      end
      if #sources > 3 then
        GameTooltip:AddLine(T("Click to see every source and map location."), 0.45, 0.9, 1, true)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", closePreview)
    row:SetScript("OnHide", closePreview)
    table.insert(frame.rows, row)
  end
  frame.search = button(frame, T("Search recipe items at AH"), 190, 24)
  frame.search:SetPoint("BOTTOMRIGHT", -18, 16)
  frame.search:SetScript("OnClick", function()
    local ok, message = SPP.Auctionator:SearchRecipeOpportunities(self.plan)
    self.shoppingStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.shoppingStatus:SetText(message or "")
  end)
  frame.travel = button(frame, T("Allow vendor trips"), 160, 24)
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
  local skill = entry.fromSkill and T(" before skill %d", entry.fromSkill) or ""
  if entry.acquisitionKind == "trainer" then
    return T("Train%s | %s", skill, summary)
  elseif entry.acquisitionKind == "vendor" then
    return T("Buy %s%s | %s", SPP.Data:GetItemName(entry.itemId or entry.recipe[SPP.R.RECIPE_ITEM]), skill, summary)
  elseif entry.acquisitionKind == "auction" then
    return T("Buy at the Auction House%s | Original source: %s", skill, summary)
  elseif entry.acquisitionKind == "owned" then
    return T("Learn the recipe from your bags%s | %s", skill, summary)
  end
  return T("Required%s | %s", skill, summary)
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
      if entry.library then
        details = summary
      elseif entry.required then
        details = routeAcquisitionDetails(entry, summary)
      elseif entry.skippedRequirement then
        details = T("Skipped manually | Turn off Skip missing reqs to restore it")
      elseif entry.seasonal then
        local requirement
        for _, source in ipairs(SPP.Data:GetAvailableSources(recipe, self.expansion, self.phase)) do
          local extra = source[SPP.S.EXTRA]
          if type(extra) == "string" and extra ~= "" then requirement = extra break end
        end
        details = T("Unavailable unless already learned | %s", requirement or summary)
      elseif entry.acquisitionKind == "vendor-optional" then
        details = T("Skipped: vendor travel disabled | %s", summary)
      elseif entry.acquisitionKind == "vendor-unconfirmed" then
        details = T(SPP.Data:IsLimitedVendorRecipe(recipe, self.expansion, self.phase)
          and "Limited stock not confirmed | %s" or "Vendor not confirmed | %s", summary)
      else
        details = T("No confirmed auction listing | %s", summary)
      end
      row.icon:SetTexture(recipeIcon(recipe))
      row.name:SetText(SPP.Data:GetRecipeName(recipe))
      row.details:SetText(details)
      row.savings:SetText(entry.library and "" or entry.required and T("Required")
        or entry.skippedRequirement and T("Skipped")
        or entry.estimatedSavings and T("Save ~%s", SPP:FormatMoney(entry.estimatedSavings))
        or T("Blocked"))
      if entry.required then
        row.savings:SetTextColor(1, 0.82, 0.2)
      else
        row.savings:SetTextColor(1, 0.55, 0.25)
      end
      local mappableCount = #SPP.Data:GetMappableSources(recipe, self.expansion, self.phase)
      row.sources:SetEnabled(mappableCount > 0)
      row.sources:SetText(mappableCount > 1 and T("Sources") or T("Map"))
      row:Show()
    end
    refreshOwnedTooltip(row)
  end
  local auctionCount = #(self.plan and self.plan.recipeOpportunities or {})
  frame.search:SetText(T("Search recipe items at AH"))
  frame.search:SetShown(not self.recipeOptionsFocused and auctionCount > 0)
  frame.search:SetEnabled(auctionCount > 0)
  local tripsAllowed = self.includeVendorRecipes and self.includeVendorRecipes:GetChecked()
  frame.travel:SetText(tripsAllowed and T("Use no-travel route") or T("Allow vendor trips"))
  local hasVendorAlternative = false
  for _, entry in ipairs(entries) do
    if entry.acquisitionKind == "vendor-optional" or entry.acquisitionKind == "vendor-unconfirmed" then
      hasVendorAlternative = true
      break
    end
  end
  frame.travel:SetShown(tripsAllowed or hasVendorAlternative)
  frame.count:SetText(T(#entries == 1 and "%d recipe" or "%d recipes", #entries))
end

function SPP.UI:ShowRecipeOptions(focusRecipe, fromLibrary)
  local frame = self:CreateRecipeOptionsFrame()
  self.optionsFromLibrary = fromLibrary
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
      and "vendor" or "source", required = not fromLibrary, library = fromLibrary })
  end
  frame.title:SetText(focusRecipe and T("How to learn: %s", SPP.Data:GetRecipeName(focusRecipe)) or T("Recipe acquisition"))
  frame.subtitle:SetText(fromLibrary and T("Choose Sources to view available locations on the map.") or focusRecipe
    and T("Required by this route. Sources lists valid faction and phase locations, nearest first.")
    or T("Required route recipes first; alternatives and seasonal exclusions follow."))
  self:UpdateRecipeOptionsFrame()
  frame:Show()
  return frame
end

local STALE_SCAN_WARNING_SECONDS = 6 * 60 * 60

function SPP.UI:GetPlanPriceFreshness(plan, now)
  if not plan or plan.priceDiscovery then return false end
  local usesAuction, oldestSeconds
  if SPP.Price and SPP.Price.GetPlanAuctionAgeSeconds then
    usesAuction, oldestSeconds = SPP.Price:GetPlanAuctionAgeSeconds(plan)
  else
    local ageDays
    usesAuction, ageDays = SPP.Price:GetPlanAuctionAge(plan)
    oldestSeconds = ageDays and (ageDays * 86400) or nil
  end
  if not usesAuction then return false end
  if oldestSeconds and oldestSeconds >= 86400 then
    local days = math.floor(oldestSeconds / 86400)
    return true, T(days == 1 and "Prices are outdated (last scan: %d day ago)." or "Prices are outdated (last scan: %d days ago).", days), oldestSeconds
  end
  if oldestSeconds and oldestSeconds >= STALE_SCAN_WARNING_SECONDS then
    local hours = math.floor(oldestSeconds / 3600)
    return true, T("Prices are outdated (last scan: %dh ago).", hours), oldestSeconds
  end
  local calculatedAt = plan.calculatedAt or 0
  local elapsed = calculatedAt > 0 and math.max(0, (now or currentTime()) - calculatedAt) or 0
  if elapsed >= PRICE_TTL_SECONDS then
    return true, T("Route prices were checked %d minutes ago.", math.floor(elapsed / 60)), elapsed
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
  local ranks = SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or {}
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
  local subtractVendorSell
  if self.subtractVendorSell then
    subtractVendorSell = self.subtractVendorSell:GetChecked() == true
  else
    subtractVendorSell = self.subtractVendorSellValue ~= false
  end
  local knownProf = SPP.Client:GetProfessions()[self.profession]
  local currentMaxRank = knownProf and (knownProf.maxRank or 0) or 0
  return {
    maxExpansion = self.expansion, maxPhase = self.phase,
    includeRareRecipes = includeRareRecipes,
    includeVendorRecipes = includeVendorRecipes,
    skipUnavailableProgression = skipUnavailableProgression,
    subtractVendorSell = subtractVendorSell,
    routeMode = self.routeMode == "fast" and "fast" or "economy",
    knownRecipes = self.knownRecipes,
    availableProfessions = available,
    professionRanks = ranks,
    activeProfession = self.profession,
    activeSkill = self.skill,
    includeRankUnlocks = true,
    currentMaxRank = currentMaxRank
  }
end

function SPP.UI:UpdateMiningNote()
  if not self.miningNote then return end
  if not BAR_RELATED_PROFESSIONS[self.profession] then self.miningNote:Hide() return end
  local currentMining = SPP.Client:GetProfessions().mining
  local ranks = SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or {}
  local miningRank = ranks.mining
  if currentMining and (not miningRank or (currentMining.rank or 0) >= miningRank) then
    local rank = currentMining.rank or 0
    self.miningNote:SetText(T("Mining (%d): ore smelting up to skill %d is included.", rank, rank))
    self.miningNote:SetTextColor(0.45, 1, 0.45)
  elseif miningRank then
    self.miningNote:SetText(T("Mining alt (%d): ore smelting up to skill %d is included.", miningRank, miningRank))
    self.miningNote:SetTextColor(0.45, 1, 0.45)
  else
    self.miningNote:SetText(T("No Mining recorded: bars stay direct. Log into a Mining alt once to enable ore pricing."))
    self.miningNote:SetTextColor(1, 0.82, 0.2)
  end
  self.miningNote:Show()
end

function SPP.UI:SyncProfessionSkill(force)
  local known = SPP.Client:GetProfessions()[self.profession]
  local previousSkill = self.skill
  if known or force then
    self.skill = math.max(1, known and known.rank or 1)
    local currentFrom = self.fromBox and tonumber(self.fromBox:GetText()) or nil
    if self.fromBox and (force or not currentFrom or currentFrom == previousSkill) then
      self.fromBox:SetText(self.skill)
    end
  end
  self:UpdateProfessionButton()
end

function SPP.UI:OpenProfession(professionKey)
  local targetProf = professionKey or self.profession
  local known = targetProf and SPP.Client:GetProfessions()[targetProf] or nil
  if not known then return false, T("This profession is not learned") end
  if InCombatLockdown and InCombatLockdown() then return false, T("Cannot open a profession during combat") end
  if C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill and known.skillLineId then
    local ok = pcall(C_TradeSkillUI.OpenTradeSkill, known.skillLineId)
    if ok then return true end
  end
  if CastSpellByName then
    local ok = pcall(CastSpellByName, known.name)
    if ok then return true end
  end
  return false, T("The client could not open %s", known.name or targetProf)
end

function SPP.UI:TrySelectPendingRecipe(mode)
  local recipe = self.pendingOpenRecipe
  if not recipe then return false end
  if self.pendingOpenRecipeAt and GetTime and (GetTime() - self.pendingOpenRecipeAt) > 5 then
    self.pendingOpenRecipe = nil
    self.pendingOpenRecipeAt = nil
    return false
  end
  local profKey = recipe[SPP.R.PROFESSION]
  local openProf = SPP.Companion and SPP.Companion.DetectOpenProfession
    and SPP.Companion:DetectOpenProfession(mode) or nil
  if openProf and profKey and openProf ~= profKey then
    return false
  end
  if SPP.Companion and SPP.Companion.SelectRecipeInWindow then
    local ok = SPP.Companion:SelectRecipeInWindow(recipe, mode)
    if ok then
      self.pendingOpenRecipe = nil
      self.pendingOpenRecipeAt = nil
      return true
    end
  end
  return false
end

function SPP.UI:OpenProfessionRecipe(recipe)
  if not recipe then return false, T("No recipe selected") end
  local profKey = recipe[SPP.R.PROFESSION] or self.profession
  local known = profKey and SPP.Client:GetProfessions()[profKey] or nil
  if not known then return false, T("This profession is not learned") end
  if InCombatLockdown and InCombatLockdown() then return false, T("Cannot open a profession during combat") end

  local spellId = recipe[SPP.R.SPELL]
  local mode = (profKey == "enchanting" and CraftFrame and CraftFrame.IsShown and CraftFrame:IsShown()) and "craft" or "trade"

  self.pendingOpenRecipe = recipe
  self.pendingOpenRecipeAt = GetTime and GetTime() or 0

  if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe and spellId then
    local openProf = SPP.Companion and SPP.Companion.DetectOpenProfession
      and SPP.Companion:DetectOpenProfession("trade") or nil
    if openProf ~= profKey and C_TradeSkillUI.OpenTradeSkill and known.skillLineId then
      pcall(C_TradeSkillUI.OpenTradeSkill, known.skillLineId)
    end
    local ok = pcall(C_TradeSkillUI.OpenRecipe, spellId)
    if ok then
      if C_Timer and C_Timer.After then
        C_Timer.After(0.08, function()
          if SPP.UI.pendingOpenRecipe == recipe then
            pcall(C_TradeSkillUI.OpenRecipe, spellId)
            SPP.UI.pendingOpenRecipe = nil
            SPP.UI.pendingOpenRecipeAt = nil
          end
        end)
      else
        self.pendingOpenRecipe = nil
        self.pendingOpenRecipeAt = nil
      end
      return true
    end
  end

  local openProf = SPP.Companion and SPP.Companion.DetectOpenProfession
    and SPP.Companion:DetectOpenProfession(mode) or nil
  if openProf ~= profKey then
    local ok, err = self:OpenProfession(profKey)
    if not ok then
      self.pendingOpenRecipe = nil
      self.pendingOpenRecipeAt = nil
      return false, err
    end
  end

  if self:TrySelectPendingRecipe(mode) then
    return true
  end

  if C_Timer and C_Timer.After then
    C_Timer.After(0.12, function()
      local currentMode = (profKey == "enchanting" and CraftFrame and CraftFrame.IsShown and CraftFrame:IsShown()) and "craft" or "trade"
      SPP.UI:TrySelectPendingRecipe(currentMode)
    end)
  end
  return true
end

function SPP.UI:LoadSavedPlan(profession)
  if not profession then return false end
  local known = SPP.Client:GetProfessions()[profession]
  local plan = SPP.Client:GetSavedRoute(profession, known and known.rank)
  if not plan then return false end
  self.profession = plan.profession
  self.skill = known.rank
  self.expansion = plan.maxExpansion or self.expansion
  self.phase = plan.maxPhase or self.phase
  self.routeMode = plan.routeMode
  self.includeVendorRecipesValue = plan.includeVendorRecipes == true
  self.skipUnavailableProgressionValue = plan.skipUnavailableProgression == true
  self.subtractVendorSellValue = plan.subtractVendorSell == true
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
    self:SetDropdownSelection(self.routeModeMenu, self.routeMode, routeModeLabel(self.routeMode))
  end
  if self.includeVendorRecipes then self.includeVendorRecipes:SetChecked(self.includeVendorRecipesValue) end
  if self.skipUnavailableProgression then
    self.skipUnavailableProgression:SetChecked(self.skipUnavailableProgressionValue)
  end
  if self.subtractVendorSell then
    self.subtractVendorSell:SetChecked(self.subtractVendorSellValue)
  end
  if self.fromBox then self.fromBox:SetText(self.skill) end
  if self.toBox then self.toBox:SetText(plan.toSkill) end
  return true
end

function SPP.UI:SavePlan(plan)
  local saved = SPP.Planner:SerializePlan(plan)
  if not saved then return end
  local history = SPP.Client:GetPlanHistory(true)
  if history then
    history.savedPlans[plan.profession] = saved
    history.lastPlanProfession = plan.profession
  end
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
  self.subtractVendorSellValue = ColeProfessionPlannerDB.subtractVendorSell ~= false
  self.useAuctionatorPricesValue = ColeProfessionPlannerDB.useAuctionatorPrices ~= false
  local history = SPP.Client:GetPlanHistory(false) or ColeProfessionPlannerDB
  self:LoadSavedPlan(history.lastPlanProfession)

  local frame = CreateFrame("Frame", "ColeProfessionPlannerFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  self.frame = frame
  frame:SetSize(1110, 652)
  if frame.SetScale and UIParent and UIParent.GetWidth and UIParent.GetHeight then
    local function fitToScreen()
      local width, height = UIParent:GetWidth(), UIParent:GetHeight()
      if width and height and width > 0 and height > 0 then
        frame:SetScale(math.min(1, width / 1126, height / 668))
      end
    end
    fitToScreen()
    frame:SetScript("OnShow", fitToScreen)
    if frame.RegisterEvent then
      frame:RegisterEvent("UI_SCALE_CHANGED")
      frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
      frame:SetScript("OnEvent", fitToScreen)
    end
  end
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
  self.background = surface(frame, { 0.68, 0.45, 0.21 }, { 0.088, 0.052, 0.038 })

  -- Modern top header banner with Cole emblem and subtle depth gradient
  local headerBanner = frame:CreateTexture(nil, "ARTWORK")
  headerBanner:SetPoint("TOPLEFT", 10, -10)
  headerBanner:SetPoint("TOPRIGHT", -10, -10)
  headerBanner:SetHeight(38)
  headerBanner:SetTexture("Interface\\Buttons\\WHITE8X8")
  applyVerticalGradient(headerBanner, 0.38, 0.195, 0.096, 0.98, 0.18, 0.085, 0.049, 0.98)
  local headerLine = frame:CreateTexture(nil, "OVERLAY")
  headerLine:SetPoint("TOPLEFT", 10, -48)
  headerLine:SetPoint("TOPRIGHT", -10, -48)
  headerLine:SetHeight(1)
  headerLine:SetTexture("Interface\\Buttons\\WHITE8X8")
  headerLine:SetVertexColor(0.81, 0.53, 0.22, 1)

  local emblem, emblemHolder = createFramedIcon(frame, 26, "OVERLAY")
  emblemHolder:SetPoint("TOPLEFT", 16, -15)
  emblem:SetTexture("Interface\\AddOns\\ColeProfessionPlanner\\Media\\ColeIcon.tga")
  if emblem.SetTexCoord then emblem:SetTexCoord(0.04, 0.96, 0.04, 0.96) end

  frame:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "ColeProfessionPlannerFrame") end

  local title = label(frame, "Cole Profession Planner", "GameFontNormalLarge")
  title:SetPoint("LEFT", emblemHolder, "RIGHT", 9, 0)
  local clientBadge = CreateFrame("Frame", nil, frame)
  clientBadge:SetSize(208, 18)
  clientBadge:SetPoint("TOPRIGHT", -44, -20)
  clientBadge:EnableMouse(true)
  self.clientLabel = label(clientBadge, formatClientBadge(client))
  self.clientLabel:SetPoint("RIGHT", 0, 0)
  self.clientLabel:SetJustifyH("RIGHT")
  self.clientLabel:SetTextColor(0.55, 0.88, 0.50)
  clientBadge:SetScript("OnEnter", function(badge)
    local currentClient = SPP.Client:GetInfo()
    GameTooltip:SetOwner(badge, "ANCHOR_BOTTOM")
    GameTooltip:SetText(T("Client detection"))
    GameTooltip:AddLine(T("Build: %s", tostring(currentClient.build)), 1, 1, 1)
    GameTooltip:AddLine(T("Interface: %s", tostring(currentClient.interface)), 1, 1, 1)
    if not currentClient.isForever then
      GameTooltip:AddLine(T("Phase: %s", tostring(currentClient.phaseBasis)), 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  clientBadge:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.clientBadge = clientBadge

  -- Compact RU / EN language switcher in the top header bar
  self.langButton = button(frame, SPP.Locale:IsRussian() and "RU" or "EN", 42, 20)
  self.langButton:SetPoint("RIGHT", clientBadge, "LEFT", -8, 0)
  self.langButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  self.langButton:SetScript("OnClick", function(_, mouseButton)
    if mouseButton == "RightButton" then
      SPP.Locale:SetLanguage("auto")
    else
      SPP.Locale:SetLanguage(SPP.Locale:IsRussian() and "en" or "ru")
    end
  end)
  self.langButton:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
    local mode = SPP.Locale:GetMode()
    GameTooltip:SetText(T("Language: %s", SPP.Locale:GetLanguageDisplayName(mode)), 1, 1, 1)
    GameTooltip:AddLine(T("Click to switch between Russian and English.\nRight-click to restore automatic client language."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  self.langButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)

  -- Navigation tabs + active tab gold indicator + AH actions bar
  self.planTab = button(frame, T("Planner"), 120, 24)
  self.planTab:SetPoint("TOPLEFT", 18, -56)
  self.browserTab = button(frame, T("Recipe Library"), 146, 24)
  self.browserTab:SetPoint("LEFT", self.planTab, "RIGHT", 5, 0)
  self.ahProfitTab = button(frame, T("AH Profit"), 144, 24)
  self.ahProfitTab:SetPoint("LEFT", self.browserTab, "RIGHT", 5, 0)
  self.deProfitTab = button(frame, T("DE Profit"), 144, 24)
  self.deProfitTab:SetPoint("LEFT", self.ahProfitTab, "RIGHT", 5, 0)
  self.fishingTab = button(frame, T("Fishing"), 110, 24)
  self.fishingTab:SetPoint("LEFT", self.deProfitTab, "RIGHT", 5, 0)
  self.planTab:SetScript("OnClick", function() SPP.UI:SetMode("planner") end)
  self.browserTab:SetScript("OnClick", function() SPP.UI:SetMode("browser") end)
  self.ahProfitTab:SetScript("OnClick", function() SPP.UI:SetMode("ah-profit") end)
  self.deProfitTab:SetScript("OnClick", function() SPP.UI:SetMode("de-profit") end)
  self.fishingTab:SetScript("OnClick", function() SPP.UI:SetMode("fishing") end)
  self.tabIndicator = frame:CreateTexture(nil, "OVERLAY")
  self.tabIndicator:SetHeight(2)
  self.tabIndicator:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.tabIndicator:SetVertexColor(1, 0.78, 0.36, 1)

  self.provider = label(frame, "")
  self.provider:SetPoint("LEFT", title, "RIGHT", 22, 0)
  self.provider:SetPoint("RIGHT", self.langButton, "LEFT", -16, 0)
  self.provider:SetJustifyH("RIGHT")
  constrainFontString(self.provider, 28, 2, true)
  self.provider:SetTextColor(1, 0.83, 0.57)
  self.fullScanButton = button(frame, T("Scan Full AH"), 106, 24)
  self.fullScanButton:SetPoint("TOPRIGHT", -180, -56)
  self.fullScanButton:SetScript("OnClick", function()
    local ok, message
    if SPP.VanillaScanner and SPP.VanillaScanner:IsScanning() then
      ok, message = SPP.VanillaScanner:Cancel(T("stopped by user"))
    else
      ok, message = SPP.VanillaScanner:StartFullScan()
    end
    self.planError:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.planError:SetText(message or "")
  end)
  self.fullScanButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_BOTTOM")
    GameTooltip:SetText(T("Full Auction House Scan"), 1, 1, 1)
    GameTooltip:AddLine(T("Updates prices for all recipes, craft pages, profit margins, and item tooltips."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  self.fullScanButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.refreshPricesButton = button(frame, T("Refresh Range"), 156, 24)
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
    GameTooltip:SetText(T("Refresh Range Prices"), 1, 1, 1)
    GameTooltip:AddLine(T("Scans materials and recipes for the selected From/To skill range."), 1, 0.82, 0, true)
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
  self.scanBar.bg:SetVertexColor(0.265, 0.17, 0.1, 0.9)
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
  self.browserPanel:SetPoint("BOTTOMLEFT", 16, 16)
  self.browserPanel:SetWidth(722)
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
  applyVerticalGradient(browserTopBg, 0.32, 0.18, 0.098, 0.98, 0.18, 0.095, 0.05, 0.98)
  local browserDivider = self.browserPanel:CreateTexture(nil, "OVERLAY")
  browserDivider:SetPoint("TOPLEFT", 3, -37)
  browserDivider:SetPoint("TOPRIGHT", -3, -37)
  browserDivider:SetHeight(1)
  browserDivider:SetTexture("Interface\\Buttons\\WHITE8X8")
  browserDivider:SetVertexColor(0.56, 0.36, 0.17, 0.85)

  self.search = searchBox(self.browserPanel, 194)
  self.search:SetPoint("TOPLEFT", 12, -9)
  local hookSearch = self.search.HookScript or self.search.SetScript
  hookSearch(self.search, "OnTextChanged", function(control)
    syncSearchBoxPlaceholder(control)
    self.offset = 0
    self:UpdateBrowser()
  end)
  hookSearch(self.search, "OnEditFocusGained", function(control)
    syncSearchBoxPlaceholder(control)
  end)
  hookSearch(self.search, "OnEditFocusLost", function(control)
    syncSearchBoxPlaceholder(control)
  end)
  self.search:SetScript("OnEnterPressed", function(control) control:ClearFocus() end)
  self.search:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)

  self.browserFilter = self.browserFilter or "all"
  local function setBrowserFilter(filterKey)
    self.browserFilter = filterKey
    self.offset = 0
    self:UpdateBrowser()
  end
  self.filterAllBtn = button(self.browserPanel, T("All"), 48, 22)
  self.filterAllBtn:SetPoint("LEFT", self.search, "RIGHT", 8, 0)
  self.filterAllBtn:SetScript("OnClick", function() setBrowserFilter("all") end)
  self.filterKnownBtn = button(self.browserPanel, T("Known"), 62, 22)
  self.filterKnownBtn:SetPoint("LEFT", self.filterAllBtn, "RIGHT", 4, 0)
  self.filterKnownBtn:SetScript("OnClick", function() setBrowserFilter("known") end)
  self.filterProfitBtn = button(self.browserPanel, T("Profitable"), 86, 22)
  self.filterProfitBtn:SetPoint("LEFT", self.filterKnownBtn, "RIGHT", 4, 0)
  self.filterProfitBtn:SetScript("OnClick", function() setBrowserFilter("profitable") end)
  self.filterIndicator = self.browserPanel:CreateTexture(nil, "OVERLAY")
  self.filterIndicator:SetHeight(2)
  self.filterIndicator:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.filterIndicator:SetVertexColor(1, 0.82, 0, 1)

  self.browserSort = self.browserSort or "skill"
  self.browserSortButton = button(self.browserPanel, T("Sort: Skill"), 118, 22)
  self.browserSortButton:SetPoint("TOPRIGHT", -12, -9)
  self.browserSortButton:SetScript("OnClick", function(control)
    if self.browserSort == "skill" then
      self.browserSort = "profit"
      control:SetText(T("Sort: Profit"))
    elseif self.browserSort == "profit" then
      self.browserSort = "cost"
      control:SetText(T("Sort: Cost"))
    else
      self.browserSort = "skill"
      control:SetText(T("Sort: Skill"))
    end
    self.offset = 0
    self:UpdateBrowser()
  end)

  self.recipeColHeader = gridLabel(self.browserPanel, libraryCols.name, T("Recipe"))
  self.rangeHeader = gridLabel(self.browserPanel, libraryCols.range, T("Skill thresholds"))
  self.craftCostHeader = gridLabel(self.browserPanel, libraryCols.cost, T("Craft Cost"))
  self.profitHeader = gridLabel(self.browserPanel, libraryCols.profit, T("Net Profit"))
  self.actionHeader = gridLabel(self.browserPanel, libraryCols.actions, T("Actions"))

  self.recipeRows = {}
  for i = 1, 13 do self.recipeRows[i] = self:CreateRecipeRow(self.browserPanel, i) end
  self.browserScrollBar = createSlimScrollBar(self.browserPanel, -62, 28, function(newOffset)
    self.offset = newOffset
    self:UpdateBrowserRows()
  end)
  self.browserCount = label(self.browserPanel, "", "GameFontDisableSmall")
  self.browserCount:SetPoint("BOTTOMLEFT", 12, 8)

  -- Craft Analysis card (shared cleanly by AH Profit & DE Profit tabs)
  self.analysisPanel = createCard(frame)
  self.analysisPanel:SetPoint("TOPLEFT", 16, -90)
  self.analysisPanel:SetPoint("BOTTOMRIGHT", -16, 16)
  self.analysisPanel:EnableMouseWheel(true)
  self.analysisPanel:SetScript("OnMouseWheel", function(_, delta)
    local count = #(self.analysisEntries or {})
    self.analysisOffset = math.max(0, math.min(math.max(0, count - 13), (self.analysisOffset or 0) - delta * 3))
    self:UpdateAnalysisRows()
  end)
  local analysisTopBg = self.analysisPanel:CreateTexture(nil, "ARTWORK")
  analysisTopBg:SetPoint("TOPLEFT", 3, -3)
  analysisTopBg:SetPoint("TOPRIGHT", -3, -3)
  analysisTopBg:SetHeight(34)
  analysisTopBg:SetTexture("Interface\\Buttons\\WHITE8X8")
  applyVerticalGradient(analysisTopBg, 0.32, 0.18, 0.098, 0.98, 0.18, 0.095, 0.05, 0.98)
  local analysisDivider = self.analysisPanel:CreateTexture(nil, "OVERLAY")
  analysisDivider:SetPoint("TOPLEFT", 3, -37)
  analysisDivider:SetPoint("TOPRIGHT", -3, -37)
  analysisDivider:SetHeight(1)
  analysisDivider:SetTexture("Interface\\Buttons\\WHITE8X8")
  analysisDivider:SetVertexColor(0.56, 0.36, 0.17, 0.85)

  self.analysisSearch = searchBox(self.analysisPanel, 178)
  self.analysisSearch:SetPoint("TOPLEFT", 12, -9)
  local hookAnalysisSearch = self.analysisSearch.HookScript or self.analysisSearch.SetScript
  hookAnalysisSearch(self.analysisSearch, "OnTextChanged", function(control)
    syncSearchBoxPlaceholder(control)
    self.analysisOffset = 0
    self:UpdateAnalysis()
  end)
  hookAnalysisSearch(self.analysisSearch, "OnEditFocusGained", function(control)
    syncSearchBoxPlaceholder(control)
  end)
  hookAnalysisSearch(self.analysisSearch, "OnEditFocusLost", function(control)
    syncSearchBoxPlaceholder(control)
  end)
  self.analysisSearch:SetScript("OnEnterPressed", function(control) control:ClearFocus() end)
  self.analysisSearch:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)

  local hasAnyLearnedProf = next(SPP.Client:GetProfessions() or {}) ~= nil
  self.analysisScope = self.analysisScope or (hasAnyLearnedProf and "my" or "all")
  self.analysisKnownOnly = self.analysisKnownOnly == true
  self.analysisProfitOnly = self.analysisProfitOnly ~= false
  self.analysisSort = self.analysisSort or "profit"
  self.analysisOffset = 0

  local function setAnalysisScope(scopeKey)
    self.analysisScope = scopeKey
    self.analysisOffset = 0
    self:UpdateAnalysis()
  end
  self.analysisScopeMyBtn = button(self.analysisPanel, T("My Profs"), 86, 22)
  self.analysisScopeMyBtn:SetPoint("LEFT", self.analysisSearch, "RIGHT", 8, 0)
  self.analysisScopeMyBtn:SetScript("OnClick", function() setAnalysisScope("my") end)
  self.analysisScopeCurrBtn = button(self.analysisPanel, T("Current"), 78, 22)
  self.analysisScopeCurrBtn:SetPoint("LEFT", self.analysisScopeMyBtn, "RIGHT", 4, 0)
  self.analysisScopeCurrBtn:SetScript("OnClick", function() setAnalysisScope("current") end)
  self.analysisScopeAllBtn = button(self.analysisPanel, T("All Profs"), 82, 22)
  self.analysisScopeAllBtn:SetPoint("LEFT", self.analysisScopeCurrBtn, "RIGHT", 4, 0)
  self.analysisScopeAllBtn:SetScript("OnClick", function() setAnalysisScope("all") end)
  self.analysisScopeIndicator = self.analysisPanel:CreateTexture(nil, "OVERLAY")
  self.analysisScopeIndicator:SetHeight(2)
  self.analysisScopeIndicator:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.analysisScopeIndicator:SetVertexColor(1, 0.82, 0, 1)

  self.analysisKnownBtn = button(self.analysisPanel, T("Known only"), 98, 22)
  self.analysisKnownBtn:SetPoint("LEFT", self.analysisScopeAllBtn, "RIGHT", 14, 0)
  self.analysisKnownBtn:SetScript("OnClick", function()
    self.analysisKnownOnly = not self.analysisKnownOnly
    self.analysisOffset = 0
    self:UpdateAnalysis()
  end)
  self.analysisProfitOnlyBtn = button(self.analysisPanel, T("Profit > 0"), 88, 22)
  self.analysisProfitOnlyBtn:SetPoint("LEFT", self.analysisKnownBtn, "RIGHT", 6, 0)
  self.analysisProfitOnlyBtn:SetScript("OnClick", function()
    self.analysisProfitOnly = not self.analysisProfitOnly
    self.analysisOffset = 0
    self:UpdateAnalysis()
  end)

  self.analysisSortButton = button(self.analysisPanel, T("Sort: Profit"), 128, 22)
  self.analysisSortButton:SetPoint("TOPRIGHT", -12, -9)
  self.analysisSortButton:SetScript("OnClick", function(control)
    if self.analysisSort == "profit" then
      self.analysisSort = "roi"
      control:SetText(T("Sort: ROI %"))
    elseif self.analysisSort == "roi" then
      self.analysisSort = "cost"
      control:SetText(T("Sort: Cost"))
    else
      self.analysisSort = "profit"
      control:SetText(T("Sort: Profit"))
    end
    self.analysisOffset = 0
    self:UpdateAnalysis()
  end)

  self.analysisRecipeHeader = gridLabel(self.analysisPanel, analysisCols.name, T("Recipe"))
  self.analysisProfHeader = gridLabel(self.analysisPanel, analysisCols.profession, T("Profession"))
  self.analysisDetailHeader = gridLabel(self.analysisPanel, analysisCols.detail, T("Source"))
  self.analysisCostHeader = gridLabel(self.analysisPanel, analysisCols.cost, T("Craft Cost"))
  self.analysisValueHeader = gridLabel(self.analysisPanel, analysisCols.value, T("AH Net"))
  self.analysisProfitHeader = gridLabel(self.analysisPanel, analysisCols.profit, T("Net Profit"))
  self.analysisRoiHeader = gridLabel(self.analysisPanel, analysisCols.roi, T("ROI"))
  self.analysisActionHeader = gridLabel(self.analysisPanel, analysisCols.actions, T("Actions"))

  self.analysisRows = {}
  for i = 1, 13 do self.analysisRows[i] = self:CreateAnalysisRow(self.analysisPanel, i) end
  self.analysisScrollBar = createSlimScrollBar(self.analysisPanel, -62, 28, function(newOffset)
    self.analysisOffset = newOffset
    self:UpdateAnalysisRows()
  end)
  self.analysisEmptyState = label(self.analysisPanel, "", "GameFontDisable")
  self.analysisEmptyState:SetPoint("CENTER", 0, -10)
  self.analysisEmptyState:SetWidth(540)
  self.analysisEmptyState:SetJustifyH("CENTER")
  self.analysisEmptyState:Hide()
  self.analysisCount = label(self.analysisPanel, "", "GameFontDisableSmall")
  self.analysisCount:SetPoint("BOTTOMLEFT", 12, 8)
  self.analysisPanel:Hide()

  -- A single setup bar leaves the rest of the window for the route and purchases.
  self.planPanel = CreateFrame("Frame", nil, frame)
  self.planPanel:SetPoint("TOPLEFT", 16, -90)
  self.planPanel:SetPoint("BOTTOMRIGHT", -16, 16)

  local setup = createCard(self.planPanel)
  self.setupBar = setup
  setup:SetPoint("TOPLEFT")
  setup:SetPoint("TOPRIGHT")
  setup:SetHeight(40)
  self.settingsButton = button(setup, T("Settings"), 118, 26)
  self.settingsButton:SetPoint("RIGHT", -207, 0)
  self.settingsPanel = createCard(self.planPanel, T("Settings"))
  self.settingsPanel:SetSize(252, 394)
  self.settingsPanel:SetPoint("TOPRIGHT", self.settingsButton, "BOTTOMRIGHT", 0, -8)
  self.settingsPanel:SetFrameLevel(self.planPanel:GetFrameLevel() + 30)
  self.settingsPanel:EnableMouse(true)
  self.settingsPanel:Hide()
  local closeSettings = CreateFrame("Button", nil, self.settingsPanel, "UIPanelCloseButton")
  closeSettings:SetPoint("TOPRIGHT", 0, 1)
  closeSettings:SetScript("OnClick", function() self.settingsPanel:Hide() end)
  self.settingsButton:SetScript("OnClick", function()
    self.settingsPanel:SetShown(not self.settingsPanel:IsShown())
  end)
  self.settingsPanel:SetScript("OnShow", function() self.settingsButton:LockHighlight() end)
  self.settingsPanel:SetScript("OnHide", function() self.settingsButton:UnlockHighlight() end)

  self.shoppingPanel = createCard(self.planPanel, T("Shopping List"))
  self.shoppingPanel:SetPoint("TOPRIGHT", 0, -48)
  self.shoppingPanel:SetPoint("BOTTOMRIGHT")
  self.shoppingPanel:SetWidth(392)
  self.shoppingPanel:EnableMouseWheel(true)
  self.shoppingPanel:SetScript("OnMouseWheel", function(_, delta)
    local count = self.shoppingRowsData and #self.shoppingRowsData or 0
    self.shoppingOffset = math.max(0, math.min(math.max(0, count - VISIBLE_SHOPPING_ROWS), self.shoppingOffset - delta * 3))
    self:UpdateShoppingRows()
  end)

  self.routePanel = createCard(self.planPanel, T("Leveling Route"))
  self.routePanel:SetPoint("TOPLEFT", 0, -48)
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
  local function selectProfession(value)
    self.selectedRecipe = nil
    self.plan, self.planMessage = nil, nil
    self.profession = value
    self.skill = 1
    self:SyncProfessionSkill(true)
    self:LoadSavedPlan(value)
    self.offset, self.planOffset, self.shoppingOffset = 0, 0, 0
    self:Refresh()
  end
  self:CreateLibraryDetail(professionValues, selectProfession)
  self.professionMenu = dropdown(setup, 183, professionValues, selectProfession)
  positionDropdown(self.professionMenu, setup, 30, -6)
  local selectedProfessionLabel = "Alchemy"
  for _, choice in ipairs(professionChoices) do
    if choice.value == self.profession then selectedProfessionLabel = choice.label break end
  end
  self:SetDropdownSelection(self.professionMenu, self.profession, selectedProfessionLabel)
  self.openProfessionButton = button(setup, "", 26, 26)
  self.openProfessionButton:SetPoint("LEFT", 9, 0)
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
    GameTooltip:SetText(known and T("Open %s", SPP.Client:GetProfessionDisplayName(self.profession, known.name)) or T("Profession not learned"))
    GameTooltip:Show()
  end)
  self.openProfessionButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self:UpdateProfessionButton()

  local yShift = client.isForever and 190 or 120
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
    positionDropdown(self.expansionMenu, self.settingsPanel, 4, -38)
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
    positionDropdown(self.phaseMenu, self.settingsPanel, 4, -72)
    self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
  else
    self.expansionMenu = nil
    self.phaseMenu = nil
  end

  self.fromLabel = label(setup, T("From"))
  self.fromLabel:SetPoint("LEFT", 254, 0)
  self.fromBox = editBox(setup, 44, true)
  self.fromBox:SetPoint("LEFT", self.fromLabel, "RIGHT", 6, 0)
  self.fromBox:SetText(self.skill)
  self.fromBox:SetScript("OnEnterPressed", function(control) control:ClearFocus() self:BuildPlan() end)
  self.fromBox:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
  self.toLabel = label(setup, T("To"))
  self.toLabel:SetPoint("LEFT", self.fromBox, "RIGHT", 10, 0)
  self.toBox = editBox(setup, 44, true)
  self.toBox:SetPoint("LEFT", self.toLabel, "RIGHT", 6, 0)
  self.toBox:SetText(self.plan and self.plan.toSkill or client.maxSkill)
  self.toBox:SetScript("OnEnterPressed", function(control) control:ClearFocus() self:BuildPlan() end)
  self.toBox:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
  self.maxRangeButton = button(setup, T("Max"), 46, 22)
  self.maxRangeButton:SetPoint("LEFT", self.toBox, "RIGHT", 6, 0)
  self.maxRangeButton:SetScript("OnClick", function()
    local cap = self.expansion == 1 and 300 or 375
    self:SyncProfessionSkill(true)
    if self.toBox then self.toBox:SetText(tostring(cap)) end
  end)

  self.routeModeMenu = dropdown(setup, 214, getRouteModes, function(value)
    self.routeMode = value == "fast" and "fast" or "economy"
    ColeProfessionPlannerDB.routeMode = self.routeMode
    self.plan, self.planMessage = nil, nil
    self.planOffset, self.shoppingOffset = 0, 0
    self:Refresh()
  end)
  positionDropdown(self.routeModeMenu, setup, 484, -6)
  self:SetDropdownSelection(self.routeModeMenu, self.routeMode, routeModeLabel(self.routeMode))
  local hookOrSet = self.routeModeMenu.HookScript or self.routeModeMenu.SetScript
  hookOrSet(self.routeModeMenu, "OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Calculation mode"))
    GameTooltip:AddLine(T("Fast favors guaranteed orange skill-ups and shorter craft time."), 1, 1, 1, true)
    GameTooltip:AddLine(T("Economy allows green recipes and minimizes the full material cost."), 0.75, 0.9, 0.75, true)
    GameTooltip:Show()
  end)
  hookOrSet(self.routeModeMenu, "OnLeave", function() GameTooltip:Hide() end)

  -- Vendor discount dropdown right in the Settings sidebar
  self.discountLabel = label(self.settingsPanel, T("Vendor discount"), "GameFontNormalSmall")
  self.discountLabel:SetPoint("TOPLEFT", 12, -230 + yShift)
  local function discountChoices()
    local activeAuto = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    if client.isForever then
      return {
        { value = "auto", label = T("Auto (-%d%%)", activeAuto) },
        { value = 0, label = T("0% (Base)") },
        { value = 10, label = T("-10% (Honored)") },
        { value = 20, label = T("-20% (Honored + Rank 3)") }
      }
    end
    return {
      { value = "auto", label = T("Auto (-%d%%)", activeAuto) },
      { value = 0, label = T("0% (Neutral)") },
      { value = 5, label = T("-5% (Friendly)") },
      { value = 10, label = T("-10% (Honored)") },
      { value = 15, label = T("-15% (Revered)") },
      { value = 20, label = T("-20% (Exalted)") }
    }
  end
  local function currentDiscountLabel()
    local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.vendorDiscount
    local active = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    if saved == nil then return T("Auto (-%d%%)", active) end
    if saved == 0 then return T("0% (Base)") end
    return string.format("-%d%%", saved)
  end
  self.getCurrentDiscountLabel = currentDiscountLabel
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

  if client.isForever then
    self.overtimeLabel = label(self.settingsPanel, T("Working Overtime"), "GameFontNormalSmall")
    self.overtimeLabel:SetPoint("TOPLEFT", 12, -277 + yShift)
    local function overtimeChoices()
      local detRank, detPct = 0, 0
      if SPP.Data and SPP.Data.DetectWorkingOvertimeRank then
        detRank, detPct = SPP.Data:DetectWorkingOvertimeRank()
      end
      return {
        { value = "auto", label = T("Auto (%d/5, +%d%%)", detRank or 0, detPct or 0) },
        { value = 0, label = T("0/5 (0%)") },
        { value = 1, label = "1/5 (+4%)" },
        { value = 2, label = "2/5 (+8%)" },
        { value = 3, label = "3/5 (+12%)" },
        { value = 4, label = "4/5 (+16%)" },
        { value = 5, label = "5/5 (+20%)" }
      }
    end
    local function currentOvertimeLabel()
      local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.workingOvertimeRank
      local pct, rank = 0, 0
      if SPP.Data and SPP.Data.GetWorkingOvertimeInfo then
        pct, rank = SPP.Data:GetWorkingOvertimeInfo()
      end
      if saved == nil then return T("Auto (%d/5, +%d%%)", rank or 0, pct or 0) end
      if (rank or 0) == 0 then return T("0/5 (0%)") end
      return string.format("%d/5 (+%d%%)", rank, pct)
    end
    self.getCurrentOvertimeLabel = currentOvertimeLabel
    self.overtimeMenu = dropdown(self.settingsPanel, 198, overtimeChoices, function(value)
      if value == "auto" then
        ColeProfessionPlannerDB.workingOvertimeRank = nil
      else
        ColeProfessionPlannerDB.workingOvertimeRank = tonumber(value)
      end
      if SPP.Data and SPP.Data.ClearOvertimeCache then SPP.Data:ClearOvertimeCache() end
      self:SetDropdownSelection(self.overtimeMenu, value, currentOvertimeLabel())
      if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
      if self.plan and not self.plan.priceDiscovery then
        self:BuildPlan()
      else
        self:Refresh()
      end
    end)
    positionDropdown(self.overtimeMenu, self.settingsPanel, 4, -292 + yShift)
    self:SetDropdownSelection(self.overtimeMenu,
      (ColeProfessionPlannerDB and ColeProfessionPlannerDB.workingOvertimeRank ~= nil) and ColeProfessionPlannerDB.workingOvertimeRank or "auto",
      currentOvertimeLabel())
    hookOrSet(self.overtimeMenu, "OnEnter", function(control)
      GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
      GameTooltip:SetText(T("Working Overtime (Legacy Talent)"))
      GameTooltip:AddLine(T("Increases skill-up chance on yellow and green recipes by +4% per rank (up to +20% at 5/5)."), 1, 1, 1, true)
      GameTooltip:AddLine(T("Auto detects your active Legacy Talent rank; set manually if needed."), 0.75, 0.9, 0.75, true)
      GameTooltip:Show()
    end)
    hookOrSet(self.overtimeMenu, "OnLeave", function() GameTooltip:Hide() end)
  else
    self.overtimeLabel = nil
    self.overtimeMenu = nil
    self.getCurrentOvertimeLabel = nil
  end

  local cbShift = client.isForever and 98 or 76
  self.useBags = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.useBags:SetSize(20, 20)
  self.useBags:SetPoint("TOPLEFT", 10, -240 + cbShift)
  self.useBags:SetChecked(self.useBagsValue)
  self.useBagsLabel = label(self.settingsPanel, T("Bags/bank"))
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
    GameTooltip:SetText(T("Use current bags and bank"))
    local provider = SPP.Inventory:GetAltProviderName()
    GameTooltip:AddLine(provider and T("Bank cache: %s", provider) or T("Current bags are available; install Baganator or Bagnon to include the bank while away from it."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.useBags:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.useAlts = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.useAlts:SetSize(20, 20)
  self.useAlts:SetPoint("TOPLEFT", 10, -259 + cbShift)
  self.useAlts:SetChecked(ColeProfessionPlannerDB.useAltInventory == true)
  self.useAltsLabel = label(self.settingsPanel, T("Alts/banks"))
  self.useAltsLabel:SetPoint("LEFT", self.useAlts, "RIGHT", 3, 0)
  self.useAltsLabel:SetWidth(180)
  self.useAltsLabel:SetJustifyH("LEFT")
  self.useAlts:SetScript("OnClick", function(control)
    ColeProfessionPlannerDB.useAltInventory = control:GetChecked() == true
  end)
  self.useAlts:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Use alt bags and banks"))
    local provider = SPP.Inventory:GetAltProviderName()
    GameTooltip:AddLine(provider and T("Inventory cache: %s", provider) or T("Install Baganator or Bagnon to cache alt inventory."), 1, 1, 1, true)
    GameTooltip:AddLine(T("The current character is excluded to avoid counting its bags twice."), 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
  end)
  self.useAlts:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.includeRareRecipes = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.includeRareRecipes:SetSize(20, 20)
  self.includeRareRecipes:SetPoint("TOPLEFT", 10, -278 + cbShift)
  self.includeRareRecipes:SetChecked(self.includeRareRecipesValue)
  self.includeRareRecipesLabel = label(self.settingsPanel, T("Auction recipes"))
  self.includeRareRecipesLabel:SetPoint("LEFT", self.includeRareRecipes, "RIGHT", 3, 0)
  self.includeRareRecipes:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.includeRareRecipesValue = enabled
    ColeProfessionPlannerDB.includeRareRecipes = enabled
  end)
  self.includeRareRecipes:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Consider unknown recipes"))
    GameTooltip:AddLine(T("An unknown drop, quest or reputation recipe is used only after a fresh scan confirms at least one copy for sale."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.includeRareRecipes:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.includeVendorRecipes = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.includeVendorRecipes:SetSize(20, 20)
  self.includeVendorRecipes:SetPoint("TOPLEFT", 10, -297 + cbShift)
  self.includeVendorRecipes:SetChecked(self.includeVendorRecipesValue)
  self.includeVendorRecipesLabel = label(self.settingsPanel, T("Vendor trips"))
  self.includeVendorRecipesLabel:SetPoint("LEFT", self.includeVendorRecipes, "RIGHT", 3, 0)
  self.includeVendorRecipes:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.includeVendorRecipesValue = enabled
    ColeProfessionPlannerDB.includeVendorRecipes = enabled
    if self.plan and not self.plan.priceDiscovery then self:BuildPlan() end
  end)
  self.includeVendorRecipes:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Allow vendor trips"))
    GameTooltip:AddLine(T("Off builds a fallback route without traveling for unknown vendor recipes."), 1, 1, 1, true)
    GameTooltip:AddLine(T("Recipe options shows the possible savings and mapped source. Learned recipes and confirmed auction copies remain usable."), 0.75, 0.9, 0.75, true)
    GameTooltip:Show()
  end)
  self.includeVendorRecipes:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.skipUnavailableProgression = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.skipUnavailableProgression:SetSize(20, 20)
  self.skipUnavailableProgression:SetPoint("TOPLEFT", 10, -316 + cbShift)
  self.skipUnavailableProgression:SetChecked(self.skipUnavailableProgressionValue)
  self.skipUnavailableProgressionLabel = label(self.settingsPanel, T("Skip missing reqs"))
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
    GameTooltip:SetText(T("Skip missing required recipes"))
    GameTooltip:AddLine(T("Builds a fallback route without unlearned progression formulas that are not in the selected inventory."), 1, 1, 1, true)
    GameTooltip:AddLine(T("Skipped requirements remain listed in Recipe options so you can restore them later."), 1, 0.82, 0.2, true)
    GameTooltip:Show()
  end)
  self.skipUnavailableProgression:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.subtractVendorSell = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.subtractVendorSell:SetSize(20, 20)
  self.subtractVendorSell:SetPoint("TOPLEFT", 10, -335 + cbShift)
  self.subtractVendorSell:SetChecked(self.subtractVendorSellValue)
  self.subtractVendorSellLabel = label(self.settingsPanel, T("Vendor sellback"))
  self.subtractVendorSellLabel:SetPoint("LEFT", self.subtractVendorSell, "RIGHT", 3, 0)
  self.subtractVendorSellLabel:SetWidth(180)
  self.subtractVendorSellLabel:SetJustifyH("LEFT")
  self.subtractVendorSell:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.subtractVendorSellValue = enabled
    ColeProfessionPlannerDB.subtractVendorSell = enabled
    if self.plan and not self.plan.priceDiscovery then self:BuildPlan() end
  end)
  self.subtractVendorSell:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Subtract vendor sell price"))
    GameTooltip:AddLine(T("Subtracts guaranteed vendor sell value of crafted items (excluding intermediates reused in later steps) to compute true net leveling cost."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.subtractVendorSell:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.useAuctionatorPrices = CreateFrame("CheckButton", nil, self.settingsPanel, "UICheckButtonTemplate")
  self.useAuctionatorPrices:SetSize(20, 20)
  self.useAuctionatorPrices:SetPoint("TOPLEFT", 10, -354 + cbShift)
  self.useAuctionatorPrices:SetChecked(self.useAuctionatorPricesValue)
  self.useAuctionatorPricesLabel = label(self.settingsPanel, T("Auctionator prices"))
  self.useAuctionatorPricesLabel:SetPoint("LEFT", self.useAuctionatorPrices, "RIGHT", 3, 0)
  self.useAuctionatorPricesLabel:SetWidth(180)
  self.useAuctionatorPricesLabel:SetJustifyH("LEFT")
  local hasAucInstalled = SPP.Price and SPP.Price.HasAuctionator and SPP.Price:HasAuctionator()
  if not hasAucInstalled then
    self.useAuctionatorPricesLabel:SetTextColor(0.58, 0.62, 0.68)
  end
  self.useAuctionatorPrices:SetScript("OnClick", function(control)
    local enabled = control:GetChecked() == true
    self.useAuctionatorPricesValue = enabled
    if SPP.Price and SPP.Price.SetAuctionatorPricesEnabled then
      SPP.Price:SetAuctionatorPricesEnabled(enabled)
    elseif ColeProfessionPlannerDB then
      ColeProfessionPlannerDB.useAuctionatorPrices = enabled
      SPP.Price:ClearCache()
    end
    if self.provider then self.provider:SetText(SPP.Price:GetProviderLabel()) end
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if self.mode == "planner" and self.plan and not self.plan.priceDiscovery then
      self:BuildPlan()
    else
      self:Refresh()
    end
  end)
  self.useAuctionatorPrices:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Pull prices from Auctionator"))
    local detected = SPP.Price and SPP.Price.HasAuctionator and SPP.Price:HasAuctionator()
    if detected then
      GameTooltip:AddLine(T("Auctionator detected: uses Auctionator's scanned AH prices by default (falling back to Cole AH Scan for missing items)."), 0.55, 1, 0.55, true)
    else
      GameTooltip:AddLine(T("Auctionator is not detected. When installed, Cole automatically pulls AH prices from Auctionator while this option is enabled."), 0.8, 0.84, 0.9, true)
    end
    GameTooltip:AddLine(T("Turn off to use only Cole's built-in AH scanner (and TSM/Auctioneer fallbacks)."), 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
  end)
  self.useAuctionatorPrices:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Include the caption in each checkbox hit area without changing the check texture.
  for _, check in ipairs({ self.useBags, self.useAlts, self.includeRareRecipes, self.includeVendorRecipes,
    self.skipUnavailableProgression, self.subtractVendorSell, self.useAuctionatorPrices }) do
    if check.SetHitRectInsets then check:SetHitRectInsets(0, -184, 0, 1) end
  end

  self.buildButton = button(setup, T("Calculate Route"), 186, 28, true)
  self.buildButton:SetPoint("RIGHT", -10, 0)
  self.buildButton:SetScript("OnClick", function() self.settingsPanel:Hide() self:BuildPlan() end)
  self.buildButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Calculate Route"), 1, 1, 1)
    GameTooltip:AddLine(T("Choose a skill range and press Enter or click here. Recalculating replaces the saved route for this profession."), 0.82, 0.92, 1, true)
    GameTooltip:Show()
  end)
  self.buildButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.selectionLabel = label(self.settingsPanel, "", "GameFontHighlightSmall")
  self.selectionLabel:SetPoint("TOPLEFT", 12, -379 + cbShift)
  constrainFontString(self.selectionLabel, 28, 2, true)
  self.selectionLabel:SetTextColor(0.95, 0.80, 0.58)
  self.selectionLabel:SetWidth(220)
  self.selectionLabel:SetJustifyH("LEFT")
  self.miningNote = label(self.settingsPanel, "")
  self.miningNote:SetPoint("BOTTOMLEFT", 12, 10)
  self.miningNote:SetWidth(220)
  constrainFontString(self.miningNote, 42, 3, true)
  self.miningNote:SetJustifyH("LEFT")
  self:UpdateMiningNote()

  self.routeCountLabel = label(self.routePanel, "", "GameFontDisableSmall")
  self.routeCountLabel:SetPoint("TOPRIGHT", -12, -10)

  -- 3-metric KPI Summary Strip inside Leveling Route card
  self.kpiCost = createStatPill(self.routePanel, T("Estimated Cost"))
  self.kpiCost:SetPoint("TOPLEFT", 8, -36)
  self.kpiCost:SetWidth(234)
  self.kpiCost:EnableMouse(true)
  self.kpiCost:SetScript("OnEnter", function(pill)
    if not self.plan or self.plan.priceDiscovery then return end
    GameTooltip:SetOwner(pill, "ANCHOR_BOTTOM")
    GameTooltip:SetText(T("Estimated Cost"), 1, 1, 1)
    local recipeTotal = 0
    for _, step in ipairs(self.plan.steps or {}) do
      recipeTotal = recipeTotal + (step.acquisitionCost or 0)
    end
    local gross = self.plan.grossCost or self.plan.totalCost or 0
    local matTotal = math.max(0, gross - recipeTotal)
    if recipeTotal > 0 then
      GameTooltip:AddDoubleLine(T("Materials (to buy)"), formatTooltipCoins(matTotal), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddDoubleLine(T("Recipes"), formatTooltipCoins(recipeTotal), 1, 0.82, 0, 1, 0.82, 0.2)
    else
      GameTooltip:AddDoubleLine(T("Gross Material Cost"), formatTooltipCoins(gross), 1, 0.82, 0, 1, 1, 1)
    end
    if self.plan.subtractVendorSell and (self.plan.vendorRecovery or 0) > 0 then
      GameTooltip:AddDoubleLine(T("Vendor Sellback"), "-" .. formatTooltipCoins(self.plan.vendorRecovery), 1, 0.82, 0, 0.45, 1, 0.45)
    end
    if recipeTotal > 0 or (self.plan.subtractVendorSell and (self.plan.vendorRecovery or 0) > 0) then
      GameTooltip:AddDoubleLine(T("Net Route Cost"), formatTooltipCoins(self.plan.totalCost), 1, 0.82, 0, 1, 0.92, 0.55)
    end
    GameTooltip:Show()
  end)
  self.kpiCost:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.kpiSkill = createStatPill(self.routePanel, T("Skill Path"))
  self.kpiSkill:SetPoint("LEFT", self.kpiCost, "RIGHT", 6, 0)
  self.kpiSkill:SetWidth(186)
  self.kpiSkill.progress = self.kpiSkill:CreateTexture(nil, "ARTWORK")
  self.kpiSkill.progress:SetTexture(WHITE)
  self.kpiSkill.progress:SetVertexColor(1, 0.68, 0.24, 1)
  self.kpiSkill.progress:SetPoint("BOTTOMLEFT", 1, 1)
  self.kpiSkill.progress:SetHeight(2)
  self.kpiSkill.progress:Hide()
  self.kpiSkill:EnableMouse(true)
  self.kpiSkill:SetScript("OnEnter", function(pill)
    local plan = self.plan
    if not plan or plan.priceDiscovery or not plan.fromSkill or not plan.toSkill then return end
    GameTooltip:SetOwner(pill, "ANCHOR_BOTTOM")
    GameTooltip:SetText(T("Skill Path"), 1, 1, 1)
    GameTooltip:AddDoubleLine(T("Skill"), plan.fromSkill .. " - " .. plan.toSkill, 0.7, 0.84, 1, 1, 1, 1)
    if pill.rank then
      GameTooltip:AddDoubleLine(T("Current skill"), tostring(pill.rank), 0.7, 0.84, 1, 0.45, 1, 0.75)
      GameTooltip:AddDoubleLine(T("Points to goal"), tostring(math.max(0, plan.toSkill - pill.rank)), 0.7, 0.84, 1, 1, 1, 1)
    end
    if plan.totalCost and plan.toSkill > plan.fromSkill then
      GameTooltip:AddDoubleLine(T("Avg cost / +1 skill"), formatTooltipCoins(plan.totalCost / (plan.toSkill - plan.fromSkill)), 0.7, 0.84, 1, 1, 0.92, 0.55)
    end
    GameTooltip:AddDoubleLine(T("Calculation mode"), routeModeLabel(plan.routeMode), 0.7, 0.84, 1, 1, 1, 1)
    GameTooltip:Show()
  end)
  self.kpiSkill:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.kpiTime = createStatPill(self.routePanel, T("Crafts & Time"))
  self.kpiTime:SetPoint("LEFT", self.kpiSkill, "RIGHT", 6, 0)
  self.kpiTime:SetPoint("TOPRIGHT", -8, -36)
  self.kpiTime:EnableMouse(true)
  self.kpiTime:SetScript("OnEnter", function(pill)
    if not self.plan or self.plan.priceDiscovery then return end
    GameTooltip:SetOwner(pill, "ANCHOR_BOTTOM")
    GameTooltip:SetText(T("Crafts & Time"), 1, 1, 1)
    local prep, main, seconds, estimated = 0, 0, 0, false
    for _, step in ipairs(self.plan.steps or {}) do
      if step.prep then prep = prep + (step.expectedCrafts or 0)
      else main = main + (step.expectedCrafts or 0) end
      seconds = seconds + (step.craftSeconds or 0)
      if step.craftTimeEstimated then estimated = true end
    end
    GameTooltip:AddDoubleLine(T("Main crafts"), formatCraftCount(main), 0.7, 0.84, 1, 1, 1, 1)
    if prep > 0 then GameTooltip:AddDoubleLine(T("Prep"), formatCraftCount(prep), 0.7, 0.84, 1, 1, 1, 1) end
    GameTooltip:AddDoubleLine(T("Craft time"), formatDuration(seconds, estimated), 0.7, 0.84, 1, 1, 0.92, 0.55)
    GameTooltip:AddLine(T("Craft counts can vary with skill-ups. Time excludes travel, gathering and shopping."), 0.8, 0.86, 0.94, true)
    GameTooltip:Show()
  end)
  self.kpiTime:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.planSkillHeader = label(self.routePanel, T("Skill"), "GameFontNormalSmall")
  self.planSkillHeader:SetPoint("TOPLEFT", 52, -79)
  self.planRecipeHeader = label(self.routePanel, T("Recipe & Materials"), "GameFontNormalSmall")
  self.planRecipeHeader:SetPoint("TOPLEFT", 104, -79)
  self.planCraftHeader = label(self.routePanel, T("Crafts"), "GameFontNormalSmall")
  self.planCraftHeader:SetPoint("TOPRIGHT", -178, -79)
  self.planTimeHeader = label(self.routePanel, T("Time"), "GameFontNormalSmall")
  self.planTimeHeader:SetPoint("TOPRIGHT", -126, -79)
  self.planCostHeader = label(self.routePanel, T("Cost"), "GameFontNormalSmall")
  self.planCostHeader:SetPoint("TOPRIGHT", -24, -79)
  self.planRows = {}
  for i = 1, VISIBLE_PLAN_ROWS do self.planRows[i] = self:CreatePlanRow(self.routePanel, i) end
  self.planEmptyState = label(self.routePanel, T("Click Calculate Route to build the cheapest leveling path for your skill range."), "GameFontDisable")
  self.planEmptyState:SetPoint("CENTER", self.routePanel, "CENTER", 0, -18)
  self.planEmptyState:SetWidth(340)
  self.planEmptyState:SetJustifyH("CENTER")
  self.planScrollBar = createSlimScrollBar(self.routePanel, -96, 32, function(newOffset)
    self.planOffset = newOffset
    self:UpdatePlanRows()
  end)
  self.planError = label(self.routePanel, "")
  self.planError:SetPoint("BOTTOMLEFT", 10, 2)
  self.planError:SetPoint("BOTTOMRIGHT", -10, 2)
  constrainFontString(self.planError, 28, 2, true)
  self.planError:SetTextColor(1, 0.35, 0.25)

  self.shoppingTotal = label(self.shoppingPanel, "", "GameFontHighlightSmall")
  self.shoppingTotal:SetPoint("TOPLEFT", 10, -35)
  self.shoppingTotal:SetPoint("TOPRIGHT", -10, -35)
  self.shoppingTotal:SetJustifyH("LEFT")
  self.materialHeader = label(self.shoppingPanel, T("Material"), "GameFontNormalSmall")
  self.materialHeader:SetPoint("TOPLEFT", 42, -51)
  self.quantityHeader = label(self.shoppingPanel, T("Need"), "GameFontNormalSmall")
  self.quantityHeader:SetPoint("TOPRIGHT", -130, -51)
  self.materialCostHeader = label(self.shoppingPanel, T("Cost"), "GameFontNormalSmall")
  self.materialCostHeader:SetPoint("TOPRIGHT", -24, -51)
  self.shoppingRows = {}
  for i = 1, VISIBLE_SHOPPING_ROWS do self.shoppingRows[i] = self:CreateShoppingRow(self.shoppingPanel, i) end
  self.shoppingScrollBar = createSlimScrollBar(self.shoppingPanel, -67, 102, function(newOffset)
    self.shoppingOffset = newOffset
    self:UpdateShoppingRows()
  end)
  self.shoppingStatus = label(self.shoppingPanel, "")
  self.shoppingStatus:SetPoint("BOTTOMLEFT", 10, 68)
  self.shoppingStatus:SetPoint("BOTTOMRIGHT", -10, 68)
  constrainFontString(self.shoppingStatus, 30, 2, true)
  self.shoppingStatus:SetJustifyH("LEFT")
  self.shoppingStatus:SetTextColor(1, 0.35, 0.25)
  local shoppingInfo = CreateFrame("Frame", nil, self.shoppingPanel)
  shoppingInfo:SetAllPoints(self.shoppingStatus)
  shoppingInfo:EnableMouse(true)
  shoppingInfo:SetScript("OnEnter", function(control)
    local note = self.shoppingStatus:GetText()
    if not note or note == "" then return end
    GameTooltip:SetOwner(control, "ANCHOR_LEFT")
    GameTooltip:SetText(T("Shopping List"), 1, 1, 1)
    GameTooltip:AddLine(note, 0.82, 0.92, 1, true)
    GameTooltip:Show()
  end)
  shoppingInfo:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.listButton = button(self.shoppingPanel, T("Create list"), 182, 24)
  self.listButton:SetPoint("BOTTOMLEFT", 10, 38)
  self.listButton:SetScript("OnClick", function()
    local hasAuctionator = SPP.Auctionator and SPP.Auctionator.HasAuctionatorSearch and SPP.Auctionator:HasAuctionatorSearch()
    local ok, message
    if hasAuctionator then
      ok, message = SPP.Auctionator:CreateList(self.plan)
    elseif SPP.VanillaScanner and SPP.VanillaScanner:IsScanning() then
      ok, message = SPP.VanillaScanner:Cancel(T("stopped by user"))
    else
      ok, message = SPP.VanillaScanner:StartFullScan()
    end
    self.shoppingStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.shoppingStatus:SetText(message or "")
  end)
  self.recipeSearchButton = button(self.shoppingPanel, T("Recipe options"), 182, 24)
  self.recipeSearchButton:SetPoint("BOTTOMRIGHT", -10, 38)
  self.recipeSearchButton:SetScript("OnClick", function()
    self:ShowRecipeOptions()
  end)
  self.recipeSearchButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_TOP")
    GameTooltip:SetText(T("Recipe acquisition options"))
    GameTooltip:AddLine(T("Shows vendor stock checks, mapped sources, auction alternatives and seasonal recipes excluded from the route."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.recipeSearchButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.searchButton = button(self.shoppingPanel, T("Search at Auction House"), 372, 26, true)
  self.searchButton:SetPoint("BOTTOM", 0, 8)
  self.searchButton:SetScript("OnEnter", function(control)
    GameTooltip:SetOwner(control, "ANCHOR_TOP")
    GameTooltip:SetText(control:GetText(), 1, 1, 1)
    GameTooltip:AddLine(T("Open the Auction House first. Vendor supplies are excluded from the search."), 0.82, 0.92, 1, true)
    GameTooltip:Show()
  end)
  self.searchButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.searchButton:SetScript("OnClick", function()
    local ok, message = SPP.Auctionator:Search(self.plan)
    self.shoppingStatus:SetTextColor(ok and 0.45 or 1, ok and 1 or 0.35, ok and 0.45 or 0.25)
    self.shoppingStatus:SetText(message or "")
  end)

  if SPP.Fishing and SPP.Fishing.CreateTabPanel then
    self.fishingPanel = SPP.Fishing:CreateTabPanel(frame, {
      createCard = createCard,
      createStatPill = createStatPill,
      button = button,
      label = label,
      constrainFontString = constrainFontString
    })
  end

  self:SetMode("planner")
end

function SPP.UI:SetMode(mode)
  if mode ~= "browser" and mode ~= "ah-profit" and mode ~= "de-profit" and mode ~= "fishing" then
    mode = "planner"
  end
  self.mode = mode
  if self.settingsPanel then self.settingsPanel:Hide() end
  local isAnalysis = mode == "ah-profit" or mode == "de-profit"
  self.browserPanel:SetShown(mode == "browser")
  self.planPanel:SetShown(mode == "planner")
  if self.analysisPanel then self.analysisPanel:SetShown(isAnalysis) end
  if self.fishingPanel then self.fishingPanel:SetShown(mode == "fishing") end
  local tabMap = {
    planner = self.planTab,
    browser = self.browserTab,
    ["ah-profit"] = self.ahProfitTab,
    ["de-profit"] = self.deProfitTab,
    fishing = self.fishingTab
  }
  for key, tabBtn in pairs(tabMap) do
    if tabBtn and tabBtn.LockHighlight then
      if key == mode then tabBtn:LockHighlight() else tabBtn:UnlockHighlight() end
    end
  end
  if self.tabIndicator then
    local activeTab = tabMap[mode] or self.planTab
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
  local priceOptions = buildBrowserPriceOptions(nil)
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
          local haystack = (recipe[SPP.R.NAME] .. " " .. SPP.Data:GetRecipeName(recipe) .. " " .. SPP.Data:GetSourceSummary(recipe, self.expansion, self.phase)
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
  local selected = self.selectedRecipe
  local found = false
  for _, recipe in ipairs(self.filtered) do
    if recipe == selected then found = true break end
  end
  if not found then selected = self.filtered[1] end
  self:SelectLibraryRecipe(selected)
  self.browserProfitableTotal = profitableCount
  self.offset = math.min(self.offset, math.max(0, #self.filtered - #self.recipeRows))
  self:UpdateBrowserRows()
end

function SPP.UI:UpdateBrowserRows()
  local filtered = self.filtered or {}
  local visible = #(self.recipeRows or {})
  for index, row in ipairs(self.recipeRows) do
    setRowRecipe(row, filtered[self.offset + index], self.skill)
    refreshOwnedTooltip(row)
  end
  if self.browserScrollBar then
    self.browserScrollBar:Update(self.offset or 0, visible, #filtered)
  end
  local profSuffix = (self.browserProfitableTotal and self.browserProfitableTotal > 0)
    and T("  |  %d profitable", self.browserProfitableTotal) or ""
  if #filtered > visible then
    self.browserCount:SetText(T("Showing %d-%d of %d recipes%s",
      (self.offset or 0) + 1, math.min(#filtered, (self.offset or 0) + visible), #filtered, profSuffix))
  else
    self.browserCount:SetText(T("%d recipes%s", #filtered, profSuffix))
  end
end

function SPP.UI:ComputeProfitAnalysis(analysisMode, options)
  options = options or {}
  local isDe = analysisMode == "de-profit"
  local scope = options.scope or self.analysisScope or "all"
  local knownOnly = options.knownOnly ~= nil and options.knownOnly or (self.analysisKnownOnly == true)
  local profitOnly = options.profitOnly ~= nil and options.profitOnly or (self.analysisProfitOnly ~= false)
  local sortMode = options.sort or self.analysisSort or "profit"
  local query = (options.query or (self.analysisSearch and self.analysisSearch:GetText()) or ""):lower()
  local maxExp = options.expansion or self.expansion or 2
  local maxPhase = options.phase or self.phase or 6

  local targetProfs = {}
  if scope == "current" then
    if self.profession and SPP.Data.professions[self.profession] then
      table.insert(targetProfs, self.profession)
    end
  elseif scope == "my" then
    local myProfs = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions() or {}
    for profKey in pairs(myProfs) do
      if SPP.Data.professions[profKey] then table.insert(targetProfs, profKey) end
    end
    if #targetProfs == 0 and self.profession and SPP.Data.professions[self.profession] then
      table.insert(targetProfs, self.profession)
    end
  else
    for _, profKey in ipairs(SPP.Data:GetProfessionNames()) do
      table.insert(targetProfs, profKey)
    end
  end
  table.sort(targetProfs)

  local currentProfs = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions() or {}
  local hasCurrentEnchanting = currentProfs.enchanting ~= nil
  local available = SPP.Client and SPP.Client.GetAvailableProfessions and SPP.Client:GetAvailableProfessions() or nil
  local ranks = SPP.Client and SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or nil
  if available and not next(available) then available = nil end

  local entries = {}
  local evaluatedCount, profitableCount = 0, 0

  for _, profKey in ipairs(targetProfs) do
    local hasCurrentProf = currentProfs[profKey] ~= nil
    local profAvail
    if available then
      profAvail = {}
      for k, v in pairs(available) do profAvail[k] = v end
      profAvail[profKey] = true
    end
    local profRank = (ranks and ranks[profKey]) or 375
    local priceOpts = {
      maxExpansion = maxExp,
      maxPhase = maxPhase,
      availableProfessions = profAvail,
      professionRanks = ranks,
      activeProfession = profKey,
      activeSkill = profRank
    }
    local profDisplay = SPP.Client and SPP.Client.GetProfessionDisplayName
      and SPP.Client:GetProfessionDisplayName(profKey) or profKey

    for _, recipe in ipairs(SPP.Data.professions[profKey] or {}) do
      if SPP.Data:IsAvailable(recipe[SPP.R.EXPANSION], recipe[SPP.R.PHASE], maxExp, maxPhase) then
        local spellId = recipe[SPP.R.SPELL]
        local outputItem = recipe[SPP.R.OUTPUT]
        local crafters = SPP.Client and SPP.Client.GetCharactersKnowingRecipe
          and SPP.Client:GetCharactersKnowingRecipe(spellId) or {}
        local isKnownOnCurrent = (SPP.Client and SPP.Client.IsRecipeKnownOnCurrentCharacter
            and SPP.Client:IsRecipeKnownOnCurrentCharacter(spellId))
          or (self.knownRecipes and self.knownRecipes[spellId])
          or (IsSpellKnown and IsSpellKnown(spellId))
          or (IsPlayerSpell and IsPlayerSpell(spellId))
          or false
        local isKnown = isKnownOnCurrent or (#crafters > 0)
        local isBop = (outputItem and SPP.Data and SPP.Data.IsItemBop and SPP.Data:IsItemBop(outputItem)) or false
        local skipBop = false
        if isBop then
          if not isDe then
            skipBop = true
          elseif not (hasCurrentEnchanting and hasCurrentProf and isKnownOnCurrent) then
            skipBop = true
          end
        end

        if not skipBop and (not knownOnly or isKnown) then
          local craftCost, value, profit, margin, ahDetails, deEval
          if isDe then
            if SPP.Disenchant and SPP.Disenchant.EvaluateRecipe then
              deEval = SPP.Disenchant:EvaluateRecipe(recipe, priceOpts)
              local evalIsBop = deEval and deEval.eval and deEval.eval.isBop == true
              if evalIsBop and not (hasCurrentEnchanting and hasCurrentProf and isKnownOnCurrent) then
                deEval = nil
              end
              if evalIsBop then isBop = true end
              if deEval and deEval.craftCost and deEval.deGross and deEval.deProfit then
                craftCost = deEval.craftCost
                value = deEval.deGross
                profit = deEval.deProfit
                margin = deEval.deMargin
              end
            end
          else
            local ahProfit, details = SPP.Price:GetRecipeProfit(recipe, priceOpts)
            if ahProfit and details and details.craftCost and details.netRevenue then
              craftCost = details.craftCost
              value = details.netRevenue
              profit = ahProfit
              margin = details.margin
              ahDetails = details
            end
          end

          if profit ~= nil and craftCost ~= nil then
            evaluatedCount = evaluatedCount + 1
            if profit > 0 then profitableCount = profitableCount + 1 end
            if not profitOnly or profit > 0 then
              local detailText = isDe and formatDeSummaryShort(deEval)
                or SPP.Data:GetSourceSummary(recipe, maxExp, maxPhase)
              local buyInfo = getAnalysisRecipeBuyInfo(recipe, isKnown, maxExp, maxPhase)
              local matchesQuery = query == ""
              if not matchesQuery then
                local buySearch = buyInfo and buyInfo.badgeText and buyInfo.badgeText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or ""
                local haystack = (recipe[SPP.R.NAME] .. " " .. SPP.Data:GetRecipeName(recipe) .. " " .. profKey .. " " .. profDisplay .. " " .. detailText .. " " .. buySearch):lower()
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
                if not matchesQuery and deEval and deEval.eval and deEval.eval.drops then
                  for _, out in ipairs(deEval.eval.drops) do
                    if SPP.Data:GetItemName(out.itemId):lower():find(query, 1, true) then
                      matchesQuery = true
                      break
                    end
                  end
                end
              end

              if matchesQuery then
                -- Opportunistically attach secondary metric for rich tooltip comparison
                if isDe and not ahDetails and not isBop then
                  local _, details = SPP.Price:GetRecipeProfit(recipe, priceOpts)
                  ahDetails = details
                elseif not isDe and not deEval and SPP.Disenchant and SPP.Disenchant.EvaluateRecipe then
                  deEval = SPP.Disenchant:EvaluateRecipe(recipe, priceOpts)
                end
                table.insert(entries, {
                  recipe = recipe,
                  profession = profKey,
                  professionDisplay = profDisplay,
                  isKnown = isKnown,
                  crafters = crafters,
                  craftCost = craftCost,
                  value = value,
                  profit = profit,
                  margin = margin or (craftCost > 0 and (profit / craftCost) or 0),
                  detailText = detailText,
                  buyInfo = buyInfo,
                  ahDetails = ahDetails,
                  deEval = deEval,
                  priceOptions = priceOpts
                })
              end
            end
          end
        end
      end
    end
  end

  if sortMode == "roi" then
    table.sort(entries, function(a, b)
      if math.abs((a.margin or 0) - (b.margin or 0)) > 0.0001 then return (a.margin or 0) > (b.margin or 0) end
      if a.profit ~= b.profit then return a.profit > b.profit end
      return a.recipe[SPP.R.NAME] < b.recipe[SPP.R.NAME]
    end)
  elseif sortMode == "cost" then
    table.sort(entries, function(a, b)
      if a.craftCost ~= b.craftCost then return a.craftCost < b.craftCost end
      if a.profit ~= b.profit then return a.profit > b.profit end
      return a.recipe[SPP.R.NAME] < b.recipe[SPP.R.NAME]
    end)
  else
    table.sort(entries, function(a, b)
      if a.profit ~= b.profit then return a.profit > b.profit end
      if math.abs((a.margin or 0) - (b.margin or 0)) > 0.0001 then return (a.margin or 0) > (b.margin or 0) end
      return a.recipe[SPP.R.NAME] < b.recipe[SPP.R.NAME]
    end)
  end

  return entries, evaluatedCount, profitableCount
end

function SPP.UI:UpdateAnalysis()
  if not self.analysisPanel then return end
  local isDe = self.mode == "de-profit"
  local scope = self.analysisScope or "my"

  local scopeBtns = {
    my = self.analysisScopeMyBtn,
    current = self.analysisScopeCurrBtn,
    all = self.analysisScopeAllBtn
  }
  for key, btn in pairs(scopeBtns) do
    if btn and btn.LockHighlight then
      if key == scope then btn:LockHighlight() else btn:UnlockHighlight() end
    end
  end
  if self.analysisScopeIndicator then
    local activeBtn = scopeBtns[scope] or self.analysisScopeMyBtn
    if activeBtn then
      self.analysisScopeIndicator:ClearAllPoints()
      self.analysisScopeIndicator:SetPoint("TOPLEFT", activeBtn, "BOTTOMLEFT", 2, -1)
      self.analysisScopeIndicator:SetPoint("TOPRIGHT", activeBtn, "BOTTOMRIGHT", -2, -1)
      self.analysisScopeIndicator:Show()
    end
  end
  if self.analysisKnownBtn and self.analysisKnownBtn.LockHighlight then
    if self.analysisKnownOnly then self.analysisKnownBtn:LockHighlight() else self.analysisKnownBtn:UnlockHighlight() end
  end
  if self.analysisProfitOnlyBtn and self.analysisProfitOnlyBtn.LockHighlight then
    if self.analysisProfitOnly then self.analysisProfitOnlyBtn:LockHighlight() else self.analysisProfitOnlyBtn:UnlockHighlight() end
  end
  if self.analysisDetailHeader then
    self.analysisDetailHeader:SetText(isDe and T("DE Reagents") or T("Source"))
  end
  if self.analysisValueHeader then
    self.analysisValueHeader:SetText(isDe and T("DE Value") or T("AH Net"))
  end
  if self.analysisProfitHeader then
    self.analysisProfitHeader:SetText(isDe and T("DE Profit") or T("Net Profit"))
  end

  local entries, evaluatedCount, profitableCount = self:ComputeProfitAnalysis(self.mode)
  self.analysisEntries = entries
  self.analysisEvaluatedCount = evaluatedCount
  self.analysisProfitableCount = profitableCount
  self.analysisOffset = math.min(self.analysisOffset or 0, math.max(0, #entries - #(self.analysisRows or {})))
  self:UpdateAnalysisRows()
end

function SPP.UI:UpdateAnalysisRows()
  local entries = self.analysisEntries or {}
  local rows = self.analysisRows or {}
  local visible = #rows
  local isDe = self.mode == "de-profit"
  for index, row in ipairs(rows) do
    local entry = entries[(self.analysisOffset or 0) + index]
    row.entry = entry
    if not entry then
      row:Hide()
    else
      local recipe = entry.recipe
      local qty = recipe[SPP.R.OUTPUT_QTY] or 1
      local qtySuffix = qty > 1 and (" |cffaaaaaa(x" .. qty .. ")|r") or ""
      local prefix = entry.isKnown and "|cff40e659•|r "
        or (entry.buyInfo and entry.buyInfo.needsBuy and "|cffffb84d•|r ")
        or (entry.buyInfo and entry.buyInfo.inBags and "|cff75c94f•|r ")
        or ""
      row.name:SetText(prefix .. SPP.Data:GetRecipeName(recipe) .. qtySuffix)
      row.name:SetTextColor(1, 1, 1)
      row.icon:SetTexture(recipeIcon(recipe))
      row.profession:SetText(string.format("%s (%d)", entry.professionDisplay, recipe[SPP.R.LEARN] or 1))
      row.profession:SetTextColor(0.93, 0.78, 0.57)
      if entry.buyInfo and entry.buyInfo.badgeText then
        if row.buyBadge then
          row.buyBadge:SetText(entry.buyInfo.badgeText)
          row.buyBadge:Show()
        end
        row.detail:ClearAllPoints()
        row.detail:SetPoint("BOTTOMLEFT", analysisCols.detail[1], 2)
        row.detail:SetHeight(13)
        row.detail:SetText(entry.detailText or "")
      else
        if row.buyBadge then row.buyBadge:Hide() end
        row.detail:ClearAllPoints()
        row.detail:SetPoint("LEFT", analysisCols.detail[1], 0)
        row.detail:SetHeight(14)
        row.detail:SetText(entry.detailText or "")
      end
      setCoinCell(row.craftCost, entry.craftCost)
      setCoinCell(row.value, entry.value)
      if isDe then
        row.value:SetTextColor(0.84, 0.72, 1)
      else
        row.value:SetTextColor(1, 1, 1)
      end
      setCoinCell(row.profit, entry.profit, true)
      local roiPct = math.floor((entry.margin or 0) * 100 + 0.5)
      row.roi:SetText(string.format("%s%d%%", roiPct >= 0 and "+" or "", roiPct))
      if entry.profit >= 0 then
        row.profit:SetTextColor(0.2, 1, 0.2)
        row.roi:SetTextColor(roiPct >= 30 and 1 or 0.45, roiPct >= 30 and 0.85 or 1, roiPct >= 30 and 0.2 or 0.45)
        if row.accent then
          if isDe then row.accent:SetVertexColor(0.72, 0.48, 1, 0.92)
          else row.accent:SetVertexColor(0.2, 0.9, 0.35, 0.92) end
        end
      else
        row.profit:SetTextColor(1, 0.3, 0.25)
        row.roi:SetTextColor(1, 0.35, 0.3)
        if row.accent then row.accent:SetVertexColor(0.85, 0.25, 0.25, 0.85) end
      end
      if row.ahButton then
        row.ahButton:SetText(T("AH"))
        local ids = SPP.VanillaScanner and SPP.VanillaScanner.GetRecipeAuctionReagentIds
          and SPP.VanillaScanner:GetRecipeAuctionReagentIds(recipe) or {}
        row.ahButton:SetShown(#ids > 0)
      end
      if row.queueButton then row.queueButton:Show() end
      row.mapSources = SPP.Data:GetMappableSources(recipe, SPP.UI.expansion, SPP.UI.phase)
      row.map:SetText(#row.mapSources > 1 and T("Sources") or T("Map"))
      row.map:SetShown(#row.mapSources > 0)
      row:Show()
    end
    refreshOwnedTooltip(row)
  end
  if self.analysisScrollBar then
    self.analysisScrollBar:Update(self.analysisOffset or 0, visible, #entries)
  end
  if self.analysisEmptyState then
    if #entries > 0 then
      self.analysisEmptyState:Hide()
    elseif (self.analysisEvaluatedCount or 0) == 0 then
      self.analysisEmptyState:SetText(T("No priced crafts yet. Open the Auction House and click Scan Full AH to analyze craft profits."))
      self.analysisEmptyState:Show()
    else
      self.analysisEmptyState:SetText(T("No crafts match the current filters. Try turning off Profit > 0 or switching to All Profs."))
      self.analysisEmptyState:Show()
    end
  end
  if self.analysisCount then
    local profSuffix = (self.analysisProfitableCount and self.analysisProfitableCount > 0)
      and T("  |  %d profitable", self.analysisProfitableCount) or ""
    if #entries > visible then
      self.analysisCount:SetText(T("Showing %d-%d of %d crafts%s",
        (self.analysisOffset or 0) + 1, math.min(#entries, (self.analysisOffset or 0) + visible), #entries, profSuffix))
    else
      self.analysisCount:SetText(T("%d crafts%s", #entries, profSuffix))
    end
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
  local useBags = self.useBags:GetChecked()
  local useAlts = self.useAlts:GetChecked()
  local inventory, currentInventory, altCounts, altInfo
  if useBags and useAlts then
    currentInventory = SPP.Inventory:GetBagCounts()
    local bankCounts
    bankCounts, altCounts, altInfo = SPP.Inventory:GetCurrentBankAndAltCounts(candidateItems)
    self.cachedBankCounts = bankCounts
    currentInventory = SPP.Inventory:Merge(currentInventory, bankCounts)
    inventory = SPP.Inventory:Copy(currentInventory)
    inventory = SPP.Inventory:Merge(inventory, altCounts)
    self.useAltsLabel:SetText(T("Alts/banks") .. " " .. SPP.Inventory:GetRelevantCount(altCounts))
  elseif useBags then
    currentInventory = SPP.Inventory:GetBagCounts()
    local bankCounts = SPP.Inventory:GetCurrentBankCounts(candidateItems)
    self.cachedBankCounts = bankCounts
    currentInventory = SPP.Inventory:Merge(currentInventory, bankCounts)
    inventory = SPP.Inventory:Copy(currentInventory)
    self.useAltsLabel:SetText(T("Alts/banks"))
  elseif useAlts then
    self.cachedBankCounts = nil
    altCounts, altInfo = SPP.Inventory:GetAltCounts(candidateItems)
    inventory = SPP.Inventory:Merge(inventory, altCounts)
    self.useAltsLabel:SetText(T("Alts/banks") .. " " .. SPP.Inventory:GetRelevantCount(altCounts))
  else
    self.cachedBankCounts = nil
    self.useAltsLabel:SetText(T("Alts/banks"))
  end
  options.inventory = inventory
  local plan, message, priceScan = SPP.Planner:Build(self.profession, fromSkill, toSkill, options)
  if plan then
    plan.restored = false
    local knownProf = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions()[self.profession]
    plan.liveTracking = knownProf ~= nil and fromSkill == (knownProf.rank or 0)
    self:SavePlan(plan)
  end
  self.plan, self.planMessage = plan or priceScan, message
  if self.useBags:GetChecked() then
    self.useBagsLabel:SetText(T("Bags/bank") .. " " .. SPP.Inventory:GetRelevantCount(currentInventory))
  else
    self.useBagsLabel:SetText(T("Bags/bank"))
  end
  local altProviderMissing = self.useAlts:GetChecked() and altInfo and not altInfo.provider
  self.planOffset, self.shoppingOffset = 0, 0
  self:UpdatePlanRows()
  self:UpdateShoppingRows()
  if altProviderMissing then
    local status = self.shoppingStatus or self.planError
    status:SetTextColor(1, 0.82, 0.2)
    status:SetText(T("Alt inventory needs Baganator or Bagnon; the route used current bags only."))
  end
end

function SPP.UI:BuildFullRefreshPlan()
  local fromSkill = tonumber(self.fromBox:GetText()) or 1
  local toSkill = tonumber(self.toBox:GetText()) or (self.expansion == 1 and 300 or 375)
  if fromSkill < 1 or toSkill <= fromSkill or toSkill > (self.expansion == 1 and 300 or 375) then
    return nil, T("Choose a valid From/To range before refreshing prices")
  end
  local options = self:GetPricingOptions()
  local refreshShopping = SPP.Planner:BuildRefreshShopping(self.profession, fromSkill, toSkill, options)
  if not next(refreshShopping) then return nil, T("No eligible recipe materials in this range") end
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

function SPP.UI:OnBagsUpdated()
  if not self.frame or not self.frame:IsShown() then return end
  if self.mode == "browser" then self:UpdateLibraryInputs() end
  if self.useBags and self.useBagsLabel and self.useBags:GetChecked() then
    local liveCounts = SPP.Inventory:GetBagCounts()
    if self.cachedBankCounts then
      liveCounts = SPP.Inventory:Merge(liveCounts, self.cachedBankCounts)
    end
    self.useBagsLabel:SetText(T("Bags/bank") .. " " .. SPP.Inventory:GetRelevantCount(liveCounts))
  end
  if self.mode == "planner" and self.plan and not self.plan.priceDiscovery then
    self:UpdatePlanRows()
  end
end

function SPP.UI:UpdatePlanRows()
  local steps = self.plan and self.plan.steps or {}
  local prepRemaining
  if self.plan and not self.plan.priceDiscovery and SPP.Companion and SPP.Companion.GetPrepRemainingMap then
    local hasPrep = false
    for _, st in ipairs(steps) do
      if st.prep then hasPrep = true break end
    end
    if hasPrep then
      local knownProf = SPP.Client and SPP.Client.GetProfessions and SPP.Client:GetProfessions()[self.plan.profession]
      local liveSkill = self.plan.fromSkill or 1
      local liveMaxRank = knownProf and knownProf.maxRank or nil
      if knownProf and (self.plan.liveTracking or (knownProf.rank or 0) == (self.plan.fromSkill or 1)) then
        liveSkill = math.max(self.plan.fromSkill or 1, knownProf.rank or 1)
      end
      local bagCounts = SPP.Inventory and SPP.Inventory.GetBagCounts and SPP.Inventory:GetBagCounts() or {}
      prepRemaining = SPP.Companion:GetPrepRemainingMap(self.plan, liveSkill, bagCounts, liveMaxRank)
    end
  end
  for index, row in ipairs(self.planRows) do
    local stepIndex = self.planOffset + index
    local step = steps[stepIndex]
    local marker = step and acquisitionIcons[step.acquisitionKind]
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", 98, -4)
    if marker then
      row.name:SetPoint("TOPRIGHT", row.acquisitionBadge, "TOPLEFT", -6, -3)
      row.acquisitionIcon:SetTexture(marker)
      row.acquisitionLabel:SetText(T(acquisitionLabels[step.acquisitionKind]))
      row.acquisitionBadge:Show()
    else
      row.name:SetPoint("TOPRIGHT", -218, -4)
      row.acquisitionBadge:Hide()
    end
    if not step then row:Hide() else
      row.step = step
      row:Show()
      row.skill:SetText(step.prep
        and T("Prep")
        or (step.rankUnlock
          and tostring(step.fromSkill)
          or (step.mandatory and (step.skillGain or 0) == 0
            and T("%d craft", step.fromSkill)
            or (step.fromSkill .. " - " .. step.toSkill))))
      if step.prep then
        local totalPrep = math.max(1, math.ceil((step.expectedCrafts or 1) - 0.001))
        local remPrep = prepRemaining and prepRemaining[stepIndex]
        local prepDone = remPrep ~= nil and remPrep == 0
        row.prepTotal = totalPrep
        row.prepRemaining = remPrep
        row.skill:SetTextColor(prepDone and 0.35 or 1, prepDone and 0.92 or 0.78, prepDone and 0.45 or 0.38)
        row.name:SetText(SPP.Data:GetRecipeName(step.recipe))
        row.name:SetTextColor(prepDone and 0.55 or 1, prepDone and 0.96 or 0.88, prepDone and 0.62 or 0.68)
        row.icon:SetTexture(recipeIcon(step.recipe))
        if row.accent then
          if prepDone then row.accent:SetVertexColor(0.25, 0.9, 0.35, 0.95)
          else row.accent:SetVertexColor(0.97, 0.62, 0.24, 0.95) end
        end
        row.materials:SetText(formatStepMaterials(step))
        if prepDone then
          row.crafts:SetText("|cff40e659" .. T("Done") .. "|r")
        elseif remPrep ~= nil and remPrep < totalPrep then
          local donePrep = math.max(0, totalPrep - remPrep)
          row.crafts:SetText(string.format("|cffffd200%d|r/%d", donePrep, totalPrep))
        else
          row.crafts:SetText(formatCraftCount(step.expectedCrafts))
        end
        row.time:SetText(formatDuration(step.craftSeconds, step.craftTimeEstimated))
        row.cost:SetText((step.cost or 0) > 0 and formatTooltipCoins(step.cost) or "|cff888888—|r")
        if prepDone then
          row.flags:SetText("|cff40e659" .. T("done") .. "|r")
        else
          row.flags:SetText("|cffffc572" .. T("prep") .. "|r"
            .. (step.usedInventory and ("  |cff75c94f" .. T("bags") .. "|r") or ""))
        end
      elseif step.rankUnlock and step.unlockInfo then
        row.skill:SetTextColor(1, 0.82, 0.25)
        local unlock = step.unlockInfo
        row.name:SetText(T("Unlock %s (%d-%d)", T(unlock.tier), unlock.cap, unlock.nextCap))
        row.name:SetTextColor(1, 0.85, 0.25)
        row.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
        if row.accent then row.accent:SetVertexColor(1, 0.68, 0.25, 0.95) end
        row.materials:SetText(formatStepMaterials(step))
        row.crafts:SetText("—")
        row.time:SetText("—")
        row.cost:SetText("|cff888888—|r")
        row.flags:SetText("|cffffc572" .. T("trainer") .. "|r")
      elseif step.gathering then
        row.skill:SetTextColor(1, 0.82, 0.25)
        row.name:SetText(T("Mine ore veins"))
        row.name:SetTextColor(1, 0.81, 0.49)
        row.icon:SetTexture(PROFESSION_ICONS.mining)
        if row.accent then row.accent:SetVertexColor(0.93, 0.59, 0.28, 0.92) end
        row.materials:SetText(formatStepMaterials(step))
        row.crafts:SetText("—")
        row.time:SetText("—")
        row.cost:SetText("|cff888888—|r")
        row.flags:SetText("|cffffc572" .. T("gather") .. "|r")
      else
        row.skill:SetTextColor(1, 0.82, 0.25)
        row.name:SetText(SPP.Data:GetRecipeName(step.recipe))
        row.name:SetTextColor(1, 1, 1)
        row.icon:SetTexture(recipeIcon(step.recipe))
        if row.accent then
          local stepColor = COLORS[SPP.Data:GetColor(step.recipe, step.fromSkill or 1)] or COLORS.orange
          row.accent:SetVertexColor(stepColor[1], stepColor[2], stepColor[3], 0.92)
        end
        row.materials:SetText(formatStepMaterials(step))
        row.crafts:SetText(formatCraftCount(step.expectedCrafts))
        row.time:SetText(formatDuration(step.craftSeconds, step.craftTimeEstimated))
        row.cost:SetText(formatTooltipCoins(step.cost))
        local flags = {}
        if step.usedInventory then table.insert(flags, "|cff75c94f" .. T("bags") .. "|r") end
        if step.recipe[SPP.R.REQUIRED] then
          table.insert(flags, "|cffffd34e" .. T("tool") .. "|r")
        elseif step.mandatory then
          table.insert(flags, "|cffffd34e" .. T("req.") .. "|r")
        end
        row.flags:SetText(table.concat(flags, "  "))
      end
    end
    if not step then
      row.step = nil
      row.flags:SetText("")
    end
    refreshOwnedTooltip(row)
  end
  if self.planEmptyState then
    if #steps > 0 then
      self.planEmptyState:Hide()
    elseif self.plan and self.plan.priceDiscovery then
      self.planEmptyState:SetText(T("%d auction prices needed.\nOpen the Auction House and click Scan Full AH.", self.plan.missingPriceCount or 0))
      self.planEmptyState:Show()
    else
      self.planEmptyState:SetText(T("Click Calculate Route to build the cheapest leveling path for your skill range."))
      self.planEmptyState:Show()
    end
  end
  if self.routeCountLabel then
    self.routeCountLabel:SetText(#steps > 0 and T(#steps == 1 and "%d step" or "%d steps", #steps) or "")
  end
  if self.planScrollBar then
    self.planScrollBar:Update(self.planOffset or 0, VISIBLE_PLAN_ROWS, #steps)
  end
  local totalSeconds, totalCrafts = 0, 0
  for _, step in ipairs(steps) do
    totalSeconds = totalSeconds + (step.craftSeconds or 0)
    totalCrafts = totalCrafts + (step.expectedCrafts or 0)
  end
  local planStale, _, planStaleAge = self:GetPlanPriceFreshness(self.plan)
  if self.kpiCost then
    local isOutdated = planStale and planStaleAge and planStaleAge >= STALE_SCAN_WARNING_SECONDS
    if self.kpiCost.label then
      self.kpiCost.label:SetText(isOutdated
        and (T("Estimated Cost") .. "  |cffffb84d• " .. T("outdated") .. "|r")
        or T("Estimated Cost"))
    end
    if self.plan and self.plan.priceDiscovery then
      self.kpiCost.value:SetText("|cffffd200" .. T("%d prices needed", self.plan.missingPriceCount or 0) .. "|r")
    elseif self.plan and self.plan.totalCost then
      local bagTag = self.plan.usedInventory and (" |cff75c94f" .. T("+bags") .. "|r") or ""
      self.kpiCost.value:SetText(formatTooltipCoins(self.plan.totalCost) .. bagTag)
    else
      self.kpiCost.value:SetText("|cff888888—|r")
    end
  end
  if self.kpiSkill then
    self.kpiSkill.rank = nil
    self.kpiSkill.progress:Hide()
    if self.plan and not self.plan.priceDiscovery and self.plan.fromSkill and self.plan.toSkill then
      local gain = math.max(0, (self.plan.toSkill or 0) - (self.plan.fromSkill or 0))
      local known = SPP.Client:GetProfessions()[self.plan.profession]
      local rank = known and known.rank
      self.kpiSkill.rank = rank
      if rank and gain > 0 and rank > self.plan.fromSkill then
        local fraction = math.min(1, (rank - self.plan.fromSkill) / gain)
        self.kpiSkill.progress:SetWidth(math.max(1, 184 * fraction))
        self.kpiSkill.progress:Show()
      end
      self.kpiSkill.value:SetText(string.format("|cffffd200%d - %d|r  |cff75c94f(+%d)|r",
        self.plan.fromSkill, self.plan.toSkill, gain))
    else
      self.kpiSkill.value:SetText("|cff888888—|r")
    end
  end
  if self.kpiTime then
    if #steps > 0 then
      self.kpiTime.value:SetText(T("~%d crafts  •  %s", math.ceil(totalCrafts), formatDuration(totalSeconds)))
    else
      self.kpiTime.value:SetText("|cff888888—|r")
    end
  end
  if self.selectionLabel then
    local mode = self.plan and self.plan.routeMode or self.routeMode
    local selection = T(mode == "fast"
      and "Fast: orange recipes first"
      or "Economy: green recipes allowed")
    self.selectionLabel:SetText(selection)
  end
  if self.plan and self.plan.priceDiscovery then
    self.planError:SetTextColor(1, 0.82, 0.2)
    self.planError:SetText(T(
      "%d auction prices are missing. Use Search at Auction House on the right.",
      self.plan.missingPriceCount
    ))
  else
    local skippedRequirements = self.plan and #(self.plan.skippedProgressionRecipes or {}) or 0
    local skipped = self.plan and self.plan.skippedMissingPriceCount or 0
    if skippedRequirements > 0 then
      self.planError:SetTextColor(1, 0.82, 0.2)
      local fmt = skippedRequirements == 1
        and "Fallback route: %d required recipe was skipped. Turn off Skip missing reqs to restore."
        or "Fallback route: %d required recipes were skipped. Turn off Skip missing reqs to restore."
      self.planError:SetText(T(fmt, skippedRequirements))
    elseif skipped > 0 then
      self.planError:SetTextColor(1, 0.82, 0.2)
      local fmt = skipped == 1
        and "Route calculated; %d optional material price is missing. Refresh range prices for a complete comparison."
        or "Route calculated; %d optional material prices are missing. Refresh range prices for a complete comparison."
      self.planError:SetText(T(fmt, skipped))
    elseif self.plan and self.plan.restored then
      self.planError:SetTextColor(0.45, 1, 0.45)
      self.planError:SetText(T("Restored the last saved route. Recalculate only when you want to replace it."))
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
    local baseMsg = message or T("Auction prices are stale.")
    self.planError:SetTextColor(1, 0.82, 0.2)
    self.planError:SetText(T("%s Refresh at the Auction House; the route will recalculate after the scan.", baseMsg))
    if self.shoppingStatus then
      self.shoppingStatus:SetTextColor(1, 0.82, 0.2)
      self.shoppingStatus:SetText(T("%s Refresh prices to update the route.", baseMsg))
    end
  end
end

function SPP.UI:OnFullScanProgress(itemCount, detailText)
  if not self.frame then return end
  if self.fullScanButton then self.fullScanButton:SetText(T("Stop (%d)", itemCount or 0)) end
  if self.scanBar then
    self.scanBar:Show()
    local barWidth = (self.scanBar.GetWidth and self.scanBar:GetWidth()) or 1070
    if barWidth < 100 then barWidth = 1070 end
    local pct = math.min(0.95, math.max(0.08, ((itemCount or 0) % 2500) / 2500))
    self.scanBar.fill:SetWidth(math.max(8, math.floor(barWidth * pct)))
  end
  local message = T("Full AH scan: %d items (%s)", itemCount or 0, detailText or T("scanning..."))
  if self.planError then
    self.planError:SetTextColor(1, 0.81, 0.49)
    self.planError:SetText(message)
  end
  if self.shoppingStatus then
    self.shoppingStatus:SetTextColor(1, 0.81, 0.49)
    self.shoppingStatus:SetText(message)
  end
end

function SPP.UI:OnFullScanComplete(itemCount, cancelledReason)
  if not self.frame then return end
  if self.fullScanButton then self.fullScanButton:SetText(T("Scan Full AH")) end
  if self.scanBar then self.scanBar:Hide() end
  if self.provider then self.provider:SetText(SPP.Price:GetProviderLabel()) end
  if not cancelledReason and (itemCount or 0) > 0 then
    if self.mode == "browser" then
      self:UpdateBrowser()
    elseif self.mode == "ah-profit" or self.mode == "de-profit" then
      self:UpdateAnalysis()
    else
      self:BuildPlan()
    end
  end
  local message = cancelledReason
    and T("Full AH scan stopped (%s); saved %d items.", cancelledReason, itemCount or 0)
    or T("Full AH scan complete: %d items priced.", itemCount or 0)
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
  local message = T("Scanning Blizzard AH: %d/%d (%s)...", done or 0, total or 0, itemName or "")
  if self.planError then
    self.planError:SetTextColor(1, 0.81, 0.49)
    self.planError:SetText(message)
  end
  if self.shoppingStatus then
    self.shoppingStatus:SetTextColor(1, 0.81, 0.49)
    self.shoppingStatus:SetText(message)
  end
end

function SPP.UI:OnAuctionPricesUpdated(count, isCraftShopping, sourceLabel)
  if isCraftShopping or not self.frame then return end
  if self.scanBar then self.scanBar:Hide() end
  self:BuildPlan()
  local via = sourceLabel and T(" via %s", sourceLabel) or ""
  local message = T("Updated quantity pricing for %d auction items%s and recalculated the route.", count or 0, via)
  self.planError:SetTextColor(0.45, 1, 0.45)
  self.planError:SetText(message)
  self.shoppingStatus:SetTextColor(0.45, 1, 0.45)
  self.shoppingStatus:SetText(message)
end

function SPP.UI:OnVendorRecipesUpdated(count)
  if not self.frame or not self.frame:IsShown() or self.mode ~= "planner" then return end
  self:BuildPlan()
  local fmt = count == 1
    and "Checked %d vendor recipe and recalculated the route."
    or "Checked %d vendor recipes and recalculated the route."
  local message = T(fmt, count or 0)
  self.planError:SetTextColor(0.45, 1, 0.45)
  self.planError:SetText(message)
  self.shoppingStatus:SetTextColor(0.45, 1, 0.45)
  self.shoppingStatus:SetText(message)
  if self.recipeOptionsFrame and self.recipeOptionsFrame:IsShown() then
    self:ShowRecipeOptions(self.recipeOptionsFocused, self.optionsFromLibrary)
  end
end

local function shoppingRowUnitPrice(material)
  if not material then return nil end
  if material.vendor then return material.vendorPrice, "Vendor" end
  if material.recipe then
    if material.plannedPrice and material.plannedPrice > 0 then
      return material.plannedPrice, "Planned price"
    end
    local ahPrice, provider = SPP.Price:GetAuctionPrice(material.itemId)
    if ahPrice and ahPrice > 0 then return ahPrice, provider end
  end
  return SPP.Price:GetUnitPrice(material.itemId)
end

function SPP.UI:UpdateShoppingRows()
  self.shoppingRowsData = SPP.Auctionator:GetShoppingRows(self.plan)
  local auctionRows = SPP.Auctionator:GetShoppingRows(self.plan, true)
  self.shoppingOffset = math.min(self.shoppingOffset or 0, math.max(0, #self.shoppingRowsData - VISIBLE_SHOPPING_ROWS))
  local estimatedTotal, vendorCount, missing = 0, 0, 0
  for _, material in ipairs(self.shoppingRowsData) do
    material.unitPrice, material.provider = shoppingRowUnitPrice(material)
    if material.unitPrice then
      estimatedTotal = estimatedTotal + material.unitPrice * material.quantity
    else
      missing = missing + 1
    end
    if material.vendor then vendorCount = vendorCount + 1 end
  end
  self.shoppingEstimatedTotal = estimatedTotal
  self.shoppingMissingPrices = missing > 0
  for index, row in ipairs(self.shoppingRows or {}) do
    local material = self.shoppingRowsData[self.shoppingOffset + index]
    if not material then
      row.material = nil
      row:Hide()
    else
      row.material = material
      local unitPrice = material.unitPrice
      row.icon:SetTexture(itemTexture(material.itemId))
      row.name:SetText(material.vendor and (material.name .. " |cff75c94f" .. T("(Vendor)") .. "|r") or material.name)
      if material.recipe then
        row.name:SetTextColor(1, 0.82, 0.2)
      elseif material.vendor then
        row.name:SetTextColor(0.75, 0.96, 0.78)
      else
        row.name:SetTextColor(1, 1, 1)
      end
      styleRow(row, index, material.vendor)
      local discovery = self.plan and self.plan.priceDiscovery
      row.quantity:SetText(discovery and "—" or ("x" .. material.quantity))
      row.cost:SetText(unitPrice and formatTooltipCoins(unitPrice * (discovery and 1 or material.quantity)) or ("|cffff9966" .. T("Price needed") .. "|r"))
      row:Show()
    end
  end
  if self.shoppingScrollBar then
    self.shoppingScrollBar:Update(self.shoppingOffset or 0, VISIBLE_SHOPPING_ROWS, #self.shoppingRowsData)
  end
  local hovered = self.hoveredShoppingRow
  if hovered then
    highlightMaterial(nil)
    refreshOwnedTooltip(hovered)
  end
  if self.materialCostHeader then
    self.materialCostHeader:SetText(T(self.plan and self.plan.priceDiscovery and "Unit Price" or "Cost"))
  end
  if not self.plan then
    self.shoppingTotal:SetText("")
    self.shoppingStatus:SetTextColor(0.8, 0.8, 0.8)
    self.shoppingStatus:SetText(T("Calculate a profession route to build its shopping list."))
  elseif self.plan.priceDiscovery then
    self.shoppingTotal:SetText(T("%d prices needed", self.plan.missingPriceCount or #self.shoppingRowsData))
    self.shoppingStatus:SetTextColor(1, 0.82, 0.2)
    self.shoppingStatus:SetText(T("Open the Auction House and scan these items. The route recalculates when the scan finishes."))
  else
    self.shoppingTotal:SetText(missing > 0 and T("%d prices needed", missing) or T(
      "%d materials%s  |  %s",
      #self.shoppingRowsData, vendorCount > 0 and T(" (%d vendor)", vendorCount) or "",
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
      table.insert(notes, T(
        "Required recipes skipped: %d. Turn off Skip missing reqs when reachable.", skippedRequirementCount
      ))
    end
    if vendorCount > 0 then
      local hasAuc = SPP.Auctionator and SPP.Auctionator.HasAuctionatorSearch and SPP.Auctionator:HasAuctionatorSearch()
      table.insert(notes, T("Vendor supplies: %d (excluded from %s).", vendorCount, hasAuc and "Auctionator" or T("AH search")))
    end
    if routeRecipeCount > 0 then
      table.insert(notes, T("Route recipes: %d; click a highlighted formula or Recipe sources.", routeRecipeCount))
    end
    if vendorTripCount > 0 then
      local fmt = vendorTripCount == 1
        and "No-travel route active; %d vendor alternative available."
        or "No-travel route active; %d vendor alternatives available."
      table.insert(notes, T(fmt, vendorTripCount))
    end
    if opportunityCount > 0 then
      table.insert(notes, T("Unconfirmed recipe options: %d.", opportunityCount))
    end
    local seasonalCount = #(self.plan.seasonalExclusions or {})
    if seasonalCount > 0 then
      table.insert(notes, T("Seasonal recipes excluded: %d.", seasonalCount))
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
    self.listButton:SetText(T(self.plan and self.plan.priceDiscovery and "Create scan list" or "Create list"))
    self.listButton:SetEnabled(self.plan ~= nil and #auctionRows > 0)
  else
    self.listButton:SetText(T(SPP.VanillaScanner and SPP.VanillaScanner:IsScanning() and "Stop AH scan" or "Scan Full AH"))
    self.listButton:SetEnabled(true)
  end
  self.searchButton:SetText(T(self.plan and self.plan.priceDiscovery and "Scan prices at Auction House" or "Search at Auction House"))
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
  self.recipeSearchButton:SetText(requiredRecipeCount > 0 and T("Sources (%d)", requiredRecipeCount) or T("Recipe options"))
  self.recipeSearchButton:SetEnabled(requiredRecipeCount + opportunityCount > 0)
  self:UpdatePriceFreshness()
end

function SPP.UI:ApplyLocale()
  if not self.frame then return end
  if self.langButton then self.langButton:SetText(SPP.Locale:IsRussian() and "RU" or "EN") end
  if self.planTab then self.planTab:SetText(T("Planner")) end
  if self.browserTab then self.browserTab:SetText(T("Recipe Library")) end
  if self.ahProfitTab then self.ahProfitTab:SetText(T("AH Profit")) end
  if self.deProfitTab then self.deProfitTab:SetText(T("DE Profit")) end
  if self.fishingTab then self.fishingTab:SetText(T("Fishing")) end
  if self.analysisScopeMyBtn then self.analysisScopeMyBtn:SetText(T("My Profs")) end
  if self.analysisScopeCurrBtn then self.analysisScopeCurrBtn:SetText(T("Current")) end
  if self.analysisScopeAllBtn then self.analysisScopeAllBtn:SetText(T("All Profs")) end
  if self.analysisKnownBtn then self.analysisKnownBtn:SetText(T("Known only")) end
  if self.analysisProfitOnlyBtn then self.analysisProfitOnlyBtn:SetText(T("Profit > 0")) end
  if self.analysisSortButton then
    local aSortKey = self.analysisSort == "roi" and "Sort: ROI %"
      or self.analysisSort == "cost" and "Sort: Cost" or "Sort: Profit"
    self.analysisSortButton:SetText(T(aSortKey))
  end
  if self.analysisRecipeHeader then self.analysisRecipeHeader:SetText(T("Recipe")) end
  if self.analysisProfHeader then self.analysisProfHeader:SetText(T("Profession")) end
  if self.analysisCostHeader then self.analysisCostHeader:SetText(T("Craft Cost")) end
  if self.analysisRoiHeader then self.analysisRoiHeader:SetText(T("ROI")) end
  if self.analysisActionHeader then self.analysisActionHeader:SetText(T("Actions")) end
  if self.fullScanButton and not (SPP.VanillaScanner and SPP.VanillaScanner:IsScanning()) then
    self.fullScanButton:SetText(T("Scan Full AH"))
  end
  if self.refreshPricesButton then self.refreshPricesButton:SetText(T("Refresh Range")) end
  if self.filterAllBtn then self.filterAllBtn:SetText(T("All")) end
  if self.filterKnownBtn then self.filterKnownBtn:SetText(T("Known")) end
  if self.filterProfitBtn then self.filterProfitBtn:SetText(T("Profitable")) end
  if self.browserSortButton then
    local sortKey = self.browserSort == "profit" and "Sort: Profit"
      or self.browserSort == "cost" and "Sort: Cost" or "Sort: Skill"
    self.browserSortButton:SetText(T(sortKey))
  end
  if self.recipeColHeader then self.recipeColHeader:SetText(T("Recipe")) end
  if self.rangeHeader then self.rangeHeader:SetText(T("Skill thresholds")) end
  if self.craftCostHeader then self.craftCostHeader:SetText(T("Craft Cost")) end
  if self.profitHeader then self.profitHeader:SetText(T("Net Profit")) end
  if self.actionHeader then self.actionHeader:SetText(T("Actions")) end
  if self.settingsPanel and self.settingsPanel.headerTitle then self.settingsPanel.headerTitle:SetText(T("Settings")) end
  if self.routePanel and self.routePanel.headerTitle then self.routePanel.headerTitle:SetText(T("Leveling Route")) end
  if self.shoppingPanel and self.shoppingPanel.headerTitle then self.shoppingPanel.headerTitle:SetText(T("Shopping List")) end
  if self.fromLabel then self.fromLabel:SetText(T("From")) end
  if self.toLabel then self.toLabel:SetText(T("To")) end
  if self.maxRangeButton then self.maxRangeButton:SetText(T("Max")) end
  if self.settingsButton then self.settingsButton:SetText(T("Settings")) end
  if self.routeModeMenu then
    self:SetDropdownSelection(self.routeModeMenu, self.routeMode, routeModeLabel(self.routeMode))
  end
  if self.discountLabel then self.discountLabel:SetText(T("Vendor discount")) end
  if self.discountMenu and self.getCurrentDiscountLabel then
    local val = (ColeProfessionPlannerDB and ColeProfessionPlannerDB.vendorDiscount ~= nil)
      and ColeProfessionPlannerDB.vendorDiscount or "auto"
    self:SetDropdownSelection(self.discountMenu, val, self.getCurrentDiscountLabel())
  end
  if self.overtimeLabel then self.overtimeLabel:SetText(T("Working Overtime")) end
  if self.overtimeMenu and self.getCurrentOvertimeLabel then
    local val = (ColeProfessionPlannerDB and ColeProfessionPlannerDB.workingOvertimeRank ~= nil)
      and ColeProfessionPlannerDB.workingOvertimeRank or "auto"
    self:SetDropdownSelection(self.overtimeMenu, val, self.getCurrentOvertimeLabel())
  end
  if self.phaseMenu then
    self:SetDropdownSelection(self.phaseMenu, self.phase, phaseLabel(self.expansion, self.phase))
  end
  if self.useBagsLabel then self.useBagsLabel:SetText(T("Bags/bank")) end
  if self.useAltsLabel then self.useAltsLabel:SetText(T("Alts/banks")) end
  if self.includeRareRecipesLabel then self.includeRareRecipesLabel:SetText(T("Auction recipes")) end
  if self.includeVendorRecipesLabel then self.includeVendorRecipesLabel:SetText(T("Vendor trips")) end
  if self.skipUnavailableProgressionLabel then self.skipUnavailableProgressionLabel:SetText(T("Skip missing reqs")) end
  if self.subtractVendorSellLabel then self.subtractVendorSellLabel:SetText(T("Vendor sellback")) end
  if self.useAuctionatorPricesLabel then self.useAuctionatorPricesLabel:SetText(T("Auctionator prices")) end
  if self.buildButton then self.buildButton:SetText(T("Calculate Route")) end
  if self.kpiCost and self.kpiCost.label then self.kpiCost.label:SetText(T("Estimated Cost")) end
  if self.kpiSkill and self.kpiSkill.label then self.kpiSkill.label:SetText(T("Skill Path")) end
  if self.kpiTime and self.kpiTime.label then self.kpiTime.label:SetText(T("Crafts & Time")) end
  if self.planSkillHeader then self.planSkillHeader:SetText(T("Skill")) end
  if self.planRecipeHeader then self.planRecipeHeader:SetText(T("Recipe & Materials")) end
  if self.planCraftHeader then self.planCraftHeader:SetText(T("Crafts")) end
  if self.planTimeHeader then self.planTimeHeader:SetText(T("Time")) end
  if self.planCostHeader then self.planCostHeader:SetText(T("Cost")) end
  if self.materialHeader then self.materialHeader:SetText(T("Material")) end
  if self.quantityHeader then self.quantityHeader:SetText(T("Need")) end
  if self.materialCostHeader then self.materialCostHeader:SetText(T("Cost")) end
  if self.recipeOptionsFrame and self.recipeOptionsFrame:IsShown() then
    self:ShowRecipeOptions(self.recipeOptionsFocused)
  end
  self:Refresh()
end

function SPP.UI:Refresh()
  if not self.frame then return end
  local client = SPP.Client:GetInfo()
  self.clientLabel:SetText(formatClientBadge(client))
  local choices = SPP.Client:GetProfessionChoices()
  for _, choice in ipairs(choices) do
    if choice.value == self.profession then
      self:SetDropdownSelection(self.professionMenu, self.profession, choice.label)
      self:SetDropdownSelection(self.libraryProfession, self.profession, choice.label)
      break
    end
  end
  self.provider:SetText(SPP.Price:GetProviderLabel())
  self:UpdateProfessionButton()
  self:UpdateMiningNote()
  if self.mode == "browser" then
    self:UpdateBrowser()
  elseif self.mode == "ah-profit" or self.mode == "de-profit" then
    self:UpdateAnalysis()
  elseif self.mode == "fishing" then
    if SPP.Fishing and SPP.Fishing.RefreshTabPanel then SPP.Fishing:RefreshTabPanel() end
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
