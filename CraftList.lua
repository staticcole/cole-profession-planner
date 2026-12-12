SPP.CraftList = SPP.CraftList or {}

local LIST_NAME = "Cole Craft List"
local STORE_VERSION = 1
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local function queue()
  ColeProfessionPlannerDB.craftShopping = ColeProfessionPlannerDB.craftShopping or {}
  return ColeProfessionPlannerDB.craftShopping
end

local function copyQuantities(source)
  local result = {}
  for itemId, quantity in pairs(source or {}) do
    if quantity and quantity > 0 then result[itemId] = quantity end
  end
  return result
end

local function hasEntries(value)
  return value and next(value) ~= nil
end

function SPP.CraftList:Initialize()
  ColeProfessionPlannerDB.craftShopping = ColeProfessionPlannerDB.craftShopping or {}
  if ColeProfessionPlannerDB.craftRecipesVersion ~= STORE_VERSION then
    if hasEntries(ColeProfessionPlannerDB.craftShopping) and not hasEntries(ColeProfessionPlannerDB.craftRecipes) then
      ColeProfessionPlannerDB.craftLegacyShopping = copyQuantities(ColeProfessionPlannerDB.craftShopping)
    end
    ColeProfessionPlannerDB.craftRecipes = ColeProfessionPlannerDB.craftRecipes or {}
    ColeProfessionPlannerDB.craftRecipesVersion = STORE_VERSION
  end
  ColeProfessionPlannerDB.craftRecipes = ColeProfessionPlannerDB.craftRecipes or {}
  return ColeProfessionPlannerDB.craftRecipes
end

local function recipeKey(recipe, mode)
  if recipe.key then return recipe.key end
  local identity = recipe.spellId or string.lower(recipe.name or "recipe")
  return (mode or recipe.mode or "trade") .. ":" .. identity
end

local function recipeIdFromLink(link)
  return link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")) or nil
end

local function itemIdFromLink(link, name)
  local itemId = link and tonumber(link:match("item:(%d+)")) or nil
  if itemId then return itemId end
  if C_Item and C_Item.GetItemInfoInstant then
    return select(1, C_Item.GetItemInfoInstant(link or name))
  end
  if GetItemInfoInstant then return select(1, GetItemInfoInstant(link or name)) end
end

local function craftQuantity(inputBox)
  if not inputBox then return 1 end
  local value = inputBox.GetNumber and inputBox:GetNumber()
    or inputBox.GetText and tonumber(inputBox:GetText())
  return math.max(1, math.floor(tonumber(value) or 1))
end

local function selectedModernProfessionRecipe()
  if not C_TradeSkillUI or not C_TradeSkillUI.GetRecipeSchematic then return nil end
  local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
  local info = form and form.GetRecipeInfo and form:GetRecipeInfo() or nil
  local recipeId = info and info.recipeID
  if not recipeId then return nil end
  local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeId, false)
  if not ok or type(schematic) ~= "table" then return nil end
  local reagents = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    if slot.required ~= false and slot.reagents and slot.reagents[1] then
      local itemId = slot.reagents[1].itemID
      local quantity = tonumber(slot.quantityRequired) or 0
      if itemId and quantity > 0 then
        table.insert(reagents, { itemId = itemId, quantity = quantity, name = SPP.Data:GetItemName(itemId) })
      end
    end
  end
  local createBox = ProfessionsFrame and ProfessionsFrame.CraftingPage
    and ProfessionsFrame.CraftingPage.CreateMultipleInputBox
  return {
    name = schematic.name or info.name,
    crafts = craftQuantity(createBox),
    reagents = reagents,
    spellId = recipeId,
    icon = schematic.icon or info.icon
  }
end

local function selectedTradeSkill()
  if GetTradeSkillSelectionIndex and GetTradeSkillNumReagents then
    local index = GetTradeSkillSelectionIndex()
    if index and index > 0 then
      local name, skillType = GetTradeSkillInfo(index)
      if name and skillType ~= "header" then
        local reagents = {}
        for reagentIndex = 1, GetTradeSkillNumReagents(index) do
          local reagentName, _, quantity = GetTradeSkillReagentInfo(index, reagentIndex)
          local link = GetTradeSkillReagentItemLink and GetTradeSkillReagentItemLink(index, reagentIndex)
          local itemId = itemIdFromLink(link, reagentName)
          if itemId and quantity and quantity > 0 then
            table.insert(reagents, { itemId = itemId, quantity = quantity, name = reagentName })
          end
        end
        local recipeLink = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(index)
        return {
          name = name, crafts = craftQuantity(TradeSkillInputBox), reagents = reagents,
          spellId = recipeIdFromLink(recipeLink), icon = GetTradeSkillIcon and GetTradeSkillIcon(index)
        }
      end
    end
  end
  return selectedModernProfessionRecipe()
end

local function selectedCraft()
  if not GetCraftSelectionIndex or not GetCraftNumReagents then return nil end
  local index = GetCraftSelectionIndex()
  if not index or index <= 0 then return nil end
  local name, _, craftType = GetCraftInfo(index)
  if not name or craftType == "header" then return nil end
  local reagents = {}
  for reagentIndex = 1, GetCraftNumReagents(index) do
    local reagentName, _, quantity = GetCraftReagentInfo(index, reagentIndex)
    local link = GetCraftReagentItemLink and GetCraftReagentItemLink(index, reagentIndex)
    local itemId = itemIdFromLink(link, reagentName)
    if itemId and quantity and quantity > 0 then
      table.insert(reagents, { itemId = itemId, quantity = quantity, name = reagentName })
    end
  end
  local recipeLink = GetCraftRecipeLink and GetCraftRecipeLink(index)
  return {
    name = name, crafts = craftQuantity(CraftInputBox), reagents = reagents,
    spellId = recipeIdFromLink(recipeLink), icon = GetCraftIcon and GetCraftIcon(index)
  }
end

function SPP.CraftList:GetSelected(mode)
  local parent
  if mode == "craft" then parent = CraftFrame else parent = ProfessionsFrame or TradeSkillFrame end
  if parent and parent.IsShown and not parent:IsShown() then return nil end
  return mode == "craft" and selectedCraft() or selectedTradeSkill()
end

function SPP.CraftList:GetRecipes()
  return self:Initialize()
end

function SPP.CraftList:RebuildShopping()
  local shopping = copyQuantities(ColeProfessionPlannerDB.craftLegacyShopping)
  for _, recipe in ipairs(self:GetRecipes()) do
    local crafts = math.max(0, math.floor(tonumber(recipe.crafts) or 0))
    for _, reagent in ipairs(recipe.reagents or {}) do
      local quantity = (tonumber(reagent.quantity) or 0) * crafts
      if reagent.itemId and quantity > 0 then
        shopping[reagent.itemId] = (shopping[reagent.itemId] or 0) + quantity
      end
    end
  end
  ColeProfessionPlannerDB.craftShopping = shopping
  return shopping
end

function SPP.CraftList:AddRecipe(recipe, mode)
  if not recipe or not recipe.name then return false, T("Select a recipe with reagents first") end
  if not recipe.reagents or #recipe.reagents == 0 then return false, T("%s has no purchasable reagents", recipe.name) end
  local recipes = self:GetRecipes()
  local key = recipeKey(recipe, mode)
  local entry
  for _, candidate in ipairs(recipes) do
    if candidate.key == key then entry = candidate break end
  end
  if not entry then
    entry = {
      key = key, name = recipe.name, mode = mode or recipe.mode or "trade",
      crafts = 0, icon = recipe.icon or UNKNOWN_ICON, spellId = recipe.spellId,
      reagents = recipe.reagents
    }
    table.insert(recipes, entry)
  else
    entry.reagents = recipe.reagents
    entry.icon = recipe.icon or entry.icon or UNKNOWN_ICON
  end
  entry.crafts = entry.crafts + math.max(1, math.floor(tonumber(recipe.crafts) or 1))
  self:RebuildShopping()
  self:UpdateButtons()
  self:UpdateManager()
  return true, entry
end

function SPP.CraftList:AdjustRecipe(key, delta)
  for _, recipe in ipairs(self:GetRecipes()) do
    if recipe.key == key then
      recipe.crafts = math.max(1, math.floor((tonumber(recipe.crafts) or 1) + delta))
      self:RebuildShopping()
      self:UpdateButtons()
      self:UpdateManager()
      return true
    end
  end
  return false
end

function SPP.CraftList:RemoveRecipe(key)
  local recipes = self:GetRecipes()
  for index, recipe in ipairs(recipes) do
    if recipe.key == key then
      table.remove(recipes, index)
      self:RebuildShopping()
      self:UpdateButtons()
      self:UpdateManager()
      return true
    end
  end
  return false
end

function SPP.CraftList:RemoveLegacyMaterials()
  ColeProfessionPlannerDB.craftLegacyShopping = nil
  self:RebuildShopping()
  self:UpdateButtons()
  self:UpdateManager()
end

function SPP.CraftList:GetRecipeStats()
  local recipeCount, craftCount = 0, 0
  for _, recipe in ipairs(self:GetRecipes()) do
    recipeCount = recipeCount + 1
    craftCount = craftCount + (tonumber(recipe.crafts) or 0)
  end
  return recipeCount, craftCount
end

function SPP.CraftList:GetStats()
  local itemCount, unitCount = 0, 0
  for _, quantity in pairs(queue()) do
    if quantity > 0 then
      itemCount = itemCount + 1
      unitCount = unitCount + quantity
    end
  end
  return itemCount, unitCount
end

function SPP.CraftList:AddSelected(mode)
  local recipe = self:GetSelected(mode)
  local ok, entryOrMessage = self:AddRecipe(recipe, mode)
  if not ok then return false, entryOrMessage end
  local itemCount = self:GetStats()
  return true, T("Added %s x%d to %s (%d materials)", recipe.name, recipe.crafts, T("Craft List"), itemCount)
end

function SPP.CraftList:Clear()
  ColeProfessionPlannerDB.craftShopping = {}
  ColeProfessionPlannerDB.craftRecipes = {}
  ColeProfessionPlannerDB.craftLegacyShopping = nil
  ColeProfessionPlannerDB.craftRecipesVersion = STORE_VERSION
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.CreateShoppingList then pcall(api.CreateShoppingList, "ColeProfessionPlanner", LIST_NAME, {}) end
  self:UpdateButtons()
  self:UpdateManager()
  return true, T("%s cleared", LIST_NAME)
end

function SPP.CraftList:GetPlan()
  local required, relevant = {}, {}
  for itemId, quantity in pairs(queue()) do
    if quantity > 0 then
      required[itemId] = quantity
      relevant[itemId] = true
    end
  end
  local stock = SPP.Inventory:GetBagCounts()
  stock = SPP.Inventory:Merge(stock, SPP.Inventory:GetCurrentBankCounts(relevant))
  local shopping = {}
  for itemId, quantity in pairs(required) do
    local remaining = math.max(0, quantity - (stock[itemId] or 0))
    if remaining > 0 then shopping[itemId] = remaining end
  end
  return {
    profession = "craft-list", fromSkill = 0, toSkill = 0,
    shopping = shopping, craftShopping = true
  }
end

function SPP.CraftList:GetEstimatedCost()
  local plan = self:GetPlan()
  local total, missing = 0, 0
  for itemId, quantity in pairs(plan.shopping or {}) do
    local price = SPP.Price and SPP.Price.GetUnitPrice and SPP.Price:GetUnitPrice(itemId)
    if price then
      total = total + price * quantity
    else
      missing = missing + 1
    end
  end
  return total, missing
end

function SPP.CraftList:BuildLFMessage()
  local recipes = self:GetRecipes()
  if #recipes == 0 then return nil, T("%s is empty", LIST_NAME) end
  local parts = {}
  for _, recipe in ipairs(recipes) do
    local crafts = math.max(1, math.floor(tonumber(recipe.crafts) or 1))
    local suffix = crafts > 1 and (" x" .. crafts) or ""
    table.insert(parts, "[" .. (recipe.name or T("Recipe")) .. "]" .. suffix)
  end
  return T("LF crafter: %s — have mats, tipping!", table.concat(parts, ", "))
end

function SPP.CraftList:ShowCopyDialog(text)
  if not self.copyFrame then
    local dialog = CreateFrame("Frame", "ColeProfessionPlannerCopyFrame", UIParent,
      BackdropTemplateMixin and "BackdropTemplate" or nil)
    dialog:SetSize(480, 120)
    dialog:SetPoint("CENTER")
    dialog:SetFrameStrata("FULLSCREEN_DIALOG")
    dialog:SetFrameLevel(140)
    dialog:SetClampedToScreen(true)
    dialog:EnableMouse(true)
    dialog:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 20,
      insets = { left = 6, right = 6, top = 6, bottom = 6 }
    })
    dialog:SetBackdropColor(0.095, 0.055, 0.032, 1)
    dialog.title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    dialog.title:SetText(T("Press Ctrl+C to copy for Trade / LFG chat"))
    dialog.title:SetPoint("TOPLEFT", 16, -16)
    local close = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    local box = CreateFrame("EditBox", nil, dialog, "InputBoxTemplate")
    box:SetSize(440, 26)
    box:SetPoint("CENTER", 0, -6)
    box:SetAutoFocus(true)
    box:SetScript("OnEscapePressed", function() dialog:Hide() end)
    box:SetScript("OnEnterPressed", function() dialog:Hide() end)
    dialog.box = box
    dialog:Hide()
    self.copyFrame = dialog
    if UISpecialFrames then table.insert(UISpecialFrames, "ColeProfessionPlannerCopyFrame") end
  end
  if self.copyFrame.title then
    self.copyFrame.title:SetText(T("Press Ctrl+C to copy for Trade / LFG chat"))
  end
  self.copyFrame.box:SetText(text or "")
  self.copyFrame:Show()
  if self.copyFrame.Raise then self.copyFrame:Raise() end
  if self.copyFrame.box.HighlightText then self.copyFrame.box:HighlightText() end
  if self.copyFrame.box.SetFocus then self.copyFrame.box:SetFocus() end
  return self.copyFrame
end

function SPP.CraftList:OpenAtAuctionHouse()
  local itemCount = self:GetStats()
  if itemCount == 0 then return false, T("%s is empty", LIST_NAME) end
  if not SPP.Auctionator:IsAuctionHouseOpen() then return false, T("Open the Auction House first") end
  local plan = self:GetPlan()
  local rows = SPP.Auctionator:GetShoppingRows(plan, true)
  if #rows == 0 then return false, T("Everything on the list is already owned or sold by vendors") end
  local hasAuctionator = SPP.Auctionator.HasAuctionatorSearch and SPP.Auctionator:HasAuctionatorSearch()
  if not hasAuctionator and SPP.VanillaScanner and SPP.VanillaScanner.HasBatchItemKeySearch
    and SPP.VanillaScanner:HasBatchItemKeySearch() then
    local itemIds = {}
    for _, row in ipairs(rows) do table.insert(itemIds, row.itemId) end
    return SPP.VanillaScanner:SearchItemKeys(itemIds, T("Craft List"))
  end
  if hasAuctionator then
    local created, createMessage = SPP.Auctionator:CreateList(plan, LIST_NAME)
    if not created then return false, createMessage end
  end
  local searched, searchMessage = SPP.Auctionator:Search(plan)
  local recipeCount = self:GetRecipeStats()
  if not searched then return false, searchMessage end
  if hasAuctionator then
    return true, T("Opened %s in Auctionator (%d recipes, %d auction materials)",
      LIST_NAME, recipeCount, #rows)
  end
  return true, T("Scanning %s via Blizzard AH (%d recipes, %d auction materials)",
    LIST_NAME, recipeCount, #rows)
end

local function managerLabel(parent, text, template)
  local value = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
  value:SetText(text or "")
  return value
end

local function constrainLine(fontString, height)
  fontString:SetHeight(height)
  if fontString.SetWordWrap then fontString:SetWordWrap(false) end
  if fontString.SetNonSpaceWrap then fontString:SetNonSpaceWrap(false) end
  if fontString.SetMaxLines then fontString:SetMaxLines(1) end
end

local function managerButton(parent, text, width)
  local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  control:SetSize(width, 24)
  control:SetText(text)
  return control
end

local function setEnabled(control, enabled)
  control:SetEnabled(enabled and true or false)
  if control.SetAlpha then control:SetAlpha(enabled and 1 or 0.55) end
end

local function recipeMaterialsText(recipe)
  local parts = {}
  for index, reagent in ipairs(recipe.reagents or {}) do
    if index <= 3 then
      local name = reagent.name or SPP.Data:GetItemName(reagent.itemId)
      table.insert(parts, string.format("%s x%d", name, (reagent.quantity or 0) * (recipe.crafts or 0)))
    end
  end
  if #(recipe.reagents or {}) > 3 then table.insert(parts, T("+%d more", #recipe.reagents - 3)) end
  return table.concat(parts, ", ")
end

function SPP.CraftList:GetManagerEntries()
  local result = {}
  for _, recipe in ipairs(self:GetRecipes()) do table.insert(result, recipe) end
  if hasEntries(ColeProfessionPlannerDB.craftLegacyShopping) then
    local itemCount, unitCount = 0, 0
    for _, quantity in pairs(ColeProfessionPlannerDB.craftLegacyShopping) do
      itemCount = itemCount + 1
      unitCount = unitCount + quantity
    end
    table.insert(result, {
      key = "legacy", legacy = true, name = T("Previous material list"),
      crafts = unitCount, icon = UNKNOWN_ICON,
      details = T("%d materials retained from the previous addon version", itemCount)
    })
  end
  return result
end

function SPP.CraftList:CreateManager()
  if self.managerFrame then return self.managerFrame end
  local frame = CreateFrame("Frame", "ColeProfessionPlannerCraftListFrame", UIParent,
    BackdropTemplateMixin and "BackdropTemplate" or nil)
  frame:SetSize(640, 500)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("FULLSCREEN_DIALOG")
  frame:SetFrameLevel(110)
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
  frame:SetBackdropColor(0.11, 0.068, 0.041, 1)
  frame:SetBackdropBorderColor(0.50, 0.44, 0.30, 1)
  local background = frame:CreateTexture(nil, "BACKGROUND")
  background:SetPoint("TOPLEFT", 9, -9)
  background:SetPoint("BOTTOMRIGHT", -9, 9)
  background:SetTexture("Interface\\Buttons\\WHITE8X8")
  background:SetVertexColor(0.124, 0.08, 0.055, 0.98)
  local headerBanner = frame:CreateTexture(nil, "ARTWORK")
  headerBanner:SetPoint("TOPLEFT", 10, -10)
  headerBanner:SetPoint("TOPRIGHT", -10, -10)
  headerBanner:SetHeight(34)
  headerBanner:SetTexture("Interface\\Buttons\\WHITE8X8")
  if headerBanner.SetGradient and CreateColor then
    pcall(headerBanner.SetGradient, headerBanner, "VERTICAL", CreateColor(0.18, 0.085, 0.049, 0.98), CreateColor(0.38, 0.195, 0.096, 0.98))
  else
    headerBanner:SetVertexColor(0.26, 0.14, 0.07, 0.98)
  end
  local headerLine = frame:CreateTexture(nil, "OVERLAY")
  headerLine:SetPoint("TOPLEFT", 10, -44)
  headerLine:SetPoint("TOPRIGHT", -10, -44)
  headerLine:SetHeight(1)
  headerLine:SetTexture("Interface\\Buttons\\WHITE8X8")
  headerLine:SetVertexColor(0.52, 0.44, 0.25, 0.85)
  local emblem = frame:CreateTexture(nil, "OVERLAY")
  emblem:SetSize(20, 20)
  emblem:SetPoint("TOPLEFT", 18, -17)
  emblem:SetTexture("Interface\\AddOns\\ColeProfessionPlanner\\Media\\ColeIcon.tga")

  frame.title = managerLabel(frame, T("Craft List"), "GameFontNormalLarge")
  frame.title:SetPoint("LEFT", emblem, "RIGHT", 8, 0)
  frame.summary = managerLabel(frame, "", "GameFontHighlightSmall")
  frame.summary:SetPoint("TOPLEFT", 20, -50)
  frame.summary:SetPoint("TOPRIGHT", -20, -50)
  frame.summary:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -5, -5)

  frame.recipeHeader = managerLabel(frame, T("Recipe and required materials"), "GameFontNormalSmall")
  frame.recipeHeader:SetPoint("TOPLEFT", 62, -72)
  frame.craftsHeader = managerLabel(frame, T("Crafts"), "GameFontNormalSmall")
  frame.craftsHeader:SetPoint("TOPRIGHT", -125, -72)
  frame.craftsHeader:SetWidth(100)
  frame.craftsHeader:SetJustifyH("CENTER")

  frame.rows = {}
  for index = 1, 7 do
    local row = CreateFrame("Frame", nil, frame)
    row:SetHeight(48)
    row:SetPoint("TOPLEFT", 18, -90 - ((index - 1) * 49))
    row:SetPoint("TOPRIGHT", -18, -90 - ((index - 1) * 49))
    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()
    row.background:SetTexture("Interface\\Buttons\\WHITE8X8")
    if index % 2 == 0 then
      row.background:SetVertexColor(0.26, 0.17, 0.115, 0.72)
    else
      row.background:SetVertexColor(0.17, 0.11, 0.07, 0.72)
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(34, 34)
    row.icon:SetPoint("LEFT", 6, 0)
    if row.icon.SetTexCoord then row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    row.name = managerLabel(row, "")
    row.name:SetPoint("TOPLEFT", 46, -5)
    row.name:SetPoint("TOPRIGHT", -210, -5)
    row.name:SetJustifyH("LEFT")
    constrainLine(row.name, 16)
    row.details = managerLabel(row, "", "GameFontDisableSmall")
    row.details:SetPoint("TOPLEFT", 46, -24)
    row.details:SetPoint("TOPRIGHT", -210, -24)
    row.details:SetJustifyH("LEFT")
    constrainLine(row.details, 16)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
      if not self.entry then return end
      local recipe = self.entry.spellId and SPP.Data:GetRecipeBySpellId(self.entry.spellId)
      if recipe then
        SPP.UI:BeginPreview(self, recipe)
      else
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.entry.name, 1, 1, 1)
      end
      if self.entry.legacy then
        GameTooltip:AddLine(self.entry.details or "", 0.8, 0.8, 0.8, true)
      else
        local crafts = self.entry.crafts or 1
        GameTooltip:AddDoubleLine(T("Crafts"), "x" .. crafts, 0.7, 0.8, 1, 1, 1, 1)
        GameTooltip:AddLine(" ")
        for _, reagent in ipairs(self.entry.reagents or {}) do
          local reagentName = reagent.name or SPP.Data:GetItemName(reagent.itemId)
          GameTooltip:AddDoubleLine(reagentName, "x" .. ((reagent.quantity or 0) * crafts), 1, 0.82, 0, 1, 1, 1)
        end
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(owner) SPP.UI:HidePreview(owner) end)
    row:SetScript("OnHide", function(owner) SPP.UI:HidePreview(owner) end)
    row.minus = managerButton(row, "-", 26)
    row.minus:SetPoint("RIGHT", -174, 0)
    row.quantity = managerLabel(row, "")
    row.quantity:SetPoint("RIGHT", -120, 0)
    row.quantity:SetWidth(48)
    row.quantity:SetJustifyH("CENTER")
    row.plus = managerButton(row, "+", 26)
    row.plus:SetPoint("RIGHT", -92, 0)
    row.remove = managerButton(row, T("Remove"), 76)
    row.remove:SetPoint("RIGHT", -5, 0)
    row.minus:SetScript("OnClick", function()
      if row.entry and not row.entry.legacy then SPP.CraftList:AdjustRecipe(row.entry.key, -1) end
    end)
    row.plus:SetScript("OnClick", function()
      if row.entry and not row.entry.legacy then SPP.CraftList:AdjustRecipe(row.entry.key, 1) end
    end)
    row.remove:SetScript("OnClick", function()
      if not row.entry then return end
      if row.entry.legacy then SPP.CraftList:RemoveLegacyMaterials()
      else SPP.CraftList:RemoveRecipe(row.entry.key) end
    end)
    row:Hide()
    table.insert(frame.rows, row)
  end

  frame.add = managerButton(frame, T("Add selected"), 112)
  frame.add:SetPoint("BOTTOMLEFT", 20, 18)
  frame.add:SetScript("OnClick", function()
    local ok, message = SPP.CraftList:AddSelected(SPP.CraftList.activeProfessionMode or "trade")
    frame.status:SetText(message or T(ok and "Recipe added" or "Select a recipe in the profession window"))
  end)
  frame.lf = managerButton(frame, T("LF Craft"), 84)
  frame.lf:SetPoint("LEFT", frame.add, "RIGHT", 6, 0)
  frame.lf:SetScript("OnClick", function()
    local text, err = SPP.CraftList:BuildLFMessage()
    if not text then
      frame.status:SetText(err or T("Add recipes first"))
      return
    end
    SPP.CraftList:ShowCopyDialog(text)
    frame.status:SetText(T("Ready to copy for Trade / LFG"))
  end)
  frame.clear = managerButton(frame, T("Clear"), 76)
  frame.clear:SetPoint("LEFT", frame.lf, "RIGHT", 6, 0)
  frame.clear:SetScript("OnClick", function()
    local _, message = SPP.CraftList:Clear()
    frame.status:SetText(message)
  end)
  frame.search = managerButton(frame, T("Search at AH"), 122)
  frame.search:SetPoint("BOTTOMRIGHT", -20, 18)
  frame.search:SetScript("OnClick", function()
    local _, message = SPP.CraftList:OpenAtAuctionHouse()
    frame.status:SetText(message or "")
  end)
  frame.status = managerLabel(frame, "", "GameFontHighlightSmall")
  frame.status:SetPoint("BOTTOMLEFT", frame.clear, "RIGHT", 8, 6)
  frame.status:SetPoint("BOTTOMRIGHT", frame.search, "LEFT", -8, 6)
  frame.status:SetJustifyH("CENTER")

  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta)
    local count = #SPP.CraftList:GetManagerEntries()
    SPP.CraftList.managerOffset = math.max(0,
      math.min(math.max(0, count - #frame.rows), (SPP.CraftList.managerOffset or 0) - delta))
    SPP.CraftList:UpdateManager()
  end)
  frame:Hide()
  self.managerFrame = frame
  if UISpecialFrames then table.insert(UISpecialFrames, "ColeProfessionPlannerCraftListFrame") end
  return frame
end

function SPP.CraftList:UpdateManager()
  local frame = self.managerFrame
  if not frame then return end
  local entries = self:GetManagerEntries()
  local maxOffset = math.max(0, #entries - #frame.rows)
  self.managerOffset = math.min(self.managerOffset or 0, maxOffset)
  for rowIndex, row in ipairs(frame.rows) do
    local entry = entries[self.managerOffset + rowIndex]
    row.entry = entry
    if entry then
      local liveRecipe = entry.spellId and SPP.Data and SPP.Data.GetRecipeBySpellId and SPP.Data:GetRecipeBySpellId(entry.spellId) or nil
      local icon = (liveRecipe and SPP.UI and SPP.UI.GetRecipeIcon and SPP.UI:GetRecipeIcon(liveRecipe))
        or entry.icon or UNKNOWN_ICON
      row.icon:SetTexture(icon)
      row.name:SetText(entry.name)
      row.details:SetText(entry.details or recipeMaterialsText(entry))
      row.quantity:SetText(entry.legacy and T("%d items", entry.crafts) or ("x" .. entry.crafts))
      row.minus:SetShown(not entry.legacy)
      row.plus:SetShown(not entry.legacy)
      row:Show()
    else
      row:Hide()
    end
  end
  local recipeCount, craftCount = self:GetRecipeStats()
  local materialCount, unitCount = self:GetStats()
  local estCost, missingPrices = self:GetEstimatedCost()
  local costSuffix = estCost > 0
    and T(" | Est: %s%s", SPP.FormatCoinText and SPP:FormatCoinText(estCost) or SPP:FormatMoney(estCost), missingPrices > 0 and "+" or "")
    or ""
  frame.summary:SetText(T("%d recipes | %d crafts | %d mats (%d)%s%s",
    recipeCount, craftCount, materialCount, unitCount, costSuffix,
    maxOffset > 0 and string.format(" | %d-%d/%d", self.managerOffset + 1,
      math.min(#entries, self.managerOffset + #frame.rows), #entries) or ""))
  setEnabled(frame.lf, recipeCount > 0)
  setEnabled(frame.clear, materialCount > 0 or #entries > 0)
  setEnabled(frame.search, materialCount > 0)
  setEnabled(frame.add, self:GetSelected(self.activeProfessionMode or "trade") ~= nil)
end

function SPP.CraftList:OpenManager(mode)
  if mode then self.activeProfessionMode = mode end
  local frame = self:CreateManager()
  self:UpdateManager()
  frame:Show()
  frame:Raise()
  return frame
end

local function addQueueTooltip(control, title, canClear)
  GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
  GameTooltip:SetText(title)
  local rows = SPP.Auctionator:GetShoppingRows(SPP.CraftList:GetPlan())
  if #rows == 0 then
    GameTooltip:AddLine(T("The list is empty or already covered by bags and bank."), 0.8, 0.8, 0.8, true)
  else
    for index = 1, math.min(8, #rows) do
      local row = rows[index]
      GameTooltip:AddDoubleLine(row.name, "x" .. row.quantity, 1, 1, 1, 1, 0.82, 0)
    end
    if #rows > 8 then GameTooltip:AddLine(T("...and %d more", #rows - 8), 0.8, 0.8, 0.8) end
  end
  if canClear then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Shift-right click to clear the list."), 1, 0.45, 0.25)
  end
  GameTooltip:Show()
end

local function handleClearClick(mouseButton)
  if mouseButton ~= "RightButton" or not IsShiftKeyDown or not IsShiftKeyDown() then return false end
  local _, message = SPP.CraftList:Clear()
  print("|cff75c94fCole:|r " .. message)
  return true
end

function SPP.CraftList:PositionProfessionButton(parent, mode)
  local control = self.professionButtons and self.professionButtons[parent]
  if not control then return end
  control:ClearAllPoints()
  local plannerButton = SPP.professionButtons and SPP.professionButtons[parent]
  if plannerButton then
    control:SetPoint("RIGHT", plannerButton, "LEFT", -4, 0)
    if plannerButton.GetFrameLevel then
      control:SetFrameLevel(plannerButton:GetFrameLevel())
    end
  else
    local closeButton
    if mode == "craft" then closeButton = CraftFrameCloseButton
    else closeButton = TradeSkillFrameCloseButton or parent.CloseButton end
    if closeButton then
      control:SetPoint("RIGHT", closeButton, "LEFT", -34, 0)
      if closeButton.GetFrameLevel then control:SetFrameLevel(closeButton:GetFrameLevel() + 1) end
    else
      control:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -72, -10)
      control:SetFrameLevel(parent:GetFrameLevel() + 20)
    end
  end
end

function SPP.CraftList:AttachProfessionButton(parent, mode)
  if not parent then return end
  self.professionButtons = self.professionButtons or {}
  if not self.professionButtons[parent] then
    local host = (SPP.professionToolbars and SPP.professionToolbars[parent]) or parent
    local control = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
    control:SetSize(124, 22)
    control:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    control:SetText(T("+ Craft List (%d)", 0))
    control.mode = mode
    control:SetScript("OnClick", function(button, mouseButton)
      if mouseButton == "RightButton" then
        SPP.CraftList:OpenManager(button.mode)
        return
      end
      local ok, message = SPP.CraftList:AddSelected(button.mode)
      print("|cff75c94fCole:|r " .. (message or T(ok and "Recipe added" or "Unable to add recipe")))
    end)
    control:SetScript("OnEnter", function(button)
      local recipe = SPP.CraftList:GetSelected(button.mode)
      addQueueTooltip(button, recipe and T("Add to Craft List: %s", recipe.name) or T("Craft List"), false)
      GameTooltip:AddLine(T("Left click: add the selected recipe"), 0.45, 1, 0.45)
      GameTooltip:AddLine(T("Right click: manage Craft List"), 0.6, 0.8, 1)
      GameTooltip:Show()
    end)
    control:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.professionButtons[parent] = control
  end
  self.professionButtons[parent].mode = mode
  self.activeProfessionMode = mode
  self:PositionProfessionButton(parent, mode)
  self:UpdateButtons()
end

function SPP.CraftList:UpdateFullScanButton(scanning, count, detailText)
  local btn = self.auctionFullScanButton
  if not btn then return end
  if scanning then
    btn:SetText(T("Stop (%d)", count or 0))
  else
    btn:SetText(T("Scan Full AH"))
  end
end

function SPP.CraftList:AttachAuctionButton()
  local parent = AuctionHouseFrame or AuctionFrame
  if not parent then return false end
  if not self.auctionButton then
    local nineSliceLevel = parent.NineSlice and parent.NineSlice.GetFrameLevel and parent.NineSlice:GetFrameLevel() or 0
    local closeButton = parent.CloseButton or AuctionHouseFrameCloseButton or AuctionFrameCloseButton
    local closeLevel = closeButton and closeButton.GetFrameLevel and closeButton:GetFrameLevel() or 0
    local parentLevel = parent.GetFrameLevel and parent:GetFrameLevel() or 1
    local baseLevel = math.max(parentLevel + 50, nineSliceLevel + 30, closeLevel + 10, 600)

    local toolbar = CreateFrame("Frame", "ColeProfessionPlannerAuctionBar", parent,
      BackdropTemplateMixin and "BackdropTemplate" or nil)
    toolbar:SetSize(366, 30)
    toolbar:ClearAllPoints()
    toolbar:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", -4, 2)
    toolbar:SetFrameLevel(baseLevel)
    if toolbar.SetBackdrop then
      toolbar:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
      })
      toolbar:SetBackdropColor(0.21, 0.12, 0.07, 0.95)
      toolbar:SetBackdropBorderColor(0.45, 0.39, 0.24, 0.95)
    end
    local icon = toolbar:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", toolbar, "LEFT", 8, 0)
    icon:SetTexture("Interface\\AddOns\\ColeProfessionPlanner\\Media\\ColeIcon.tga")
    self.auctionToolbar = toolbar

    local fullScan = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
    fullScan:SetSize(104, 22)
    fullScan:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    fullScan:SetFrameLevel(baseLevel + 2)
    fullScan:SetText(T("Scan Full AH"))
    fullScan:SetScript("OnClick", function()
      if SPP.VanillaScanner:IsScanning() then
        local _, msg = SPP.VanillaScanner:Cancel(T("stopped by user"))
        print("|cff75c94fCole:|r " .. msg)
      else
        local _, msg = SPP.VanillaScanner:StartFullScan()
        if msg then print("|cff75c94fCole:|r " .. msg) end
      end
    end)
    fullScan:SetScript("OnEnter", function(btn)
      GameTooltip:SetOwner(btn, "ANCHOR_TOP")
      GameTooltip:SetText(T("Full Auction House Scan"), 1, 1, 1)
      GameTooltip:AddLine(T("Scans every item listed on the Auction House and updates craft costs, profit margins, routes, and item tooltips."), 1, 1, 1, true)
      local meta = SPP.VanillaScanner and SPP.VanillaScanner:GetFullScanMeta()
      if meta and meta.itemCount then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(T("Last Scan"), SPP.VanillaScanner:GetFullScanAgeText(), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine(T("Items Priced"), tostring(meta.itemCount), 1, 0.82, 0, 1, 1, 1)
      else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(T("No full AH scan recorded yet. Click to scan now."), 1, 0.82, 0, true)
      end
      GameTooltip:Show()
    end)
    fullScan:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.auctionFullScanButton = fullScan

    local manage = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
    manage:SetSize(112, 22)
    manage:SetPoint("LEFT", fullScan, "RIGHT", 4, 0)
    manage:SetFrameLevel(baseLevel + 2)
    manage:SetText(T("Craft List (%d)", 0))
    manage:SetScript("OnClick", function() SPP.CraftList:OpenManager() end)
    manage:SetScript("OnEnter", function(btn)
      GameTooltip:SetOwner(btn, "ANCHOR_TOP")
      GameTooltip:SetText(T("Manage Craft List"), 1, 1, 1)
      GameTooltip:AddLine(T("View, edit quantities, or clear recipes queued in your Craft List."), 1, 0.82, 0, true)
      GameTooltip:Show()
    end)
    manage:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.auctionManageButton = manage

    local control = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
    control:SetSize(102, 22)
    control:SetPoint("LEFT", manage, "RIGHT", 4, 0)
    control:SetFrameLevel(baseLevel + 2)
    control:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    control:SetScript("OnClick", function(_, mouseButton)
      if handleClearClick(mouseButton) then return end
      if mouseButton ~= "LeftButton" then return end
      local ok, message = SPP.CraftList:OpenAtAuctionHouse()
      print("|cff75c94fCole:|r " .. (message or T(ok and "Opened" or "Unable to open list")))
    end)
    control:SetScript("OnEnter", function(button) addQueueTooltip(button, T("Buy Craft List Materials"), true) end)
    control:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.auctionButton = control
  end
  if self.auctionToolbar then self.auctionToolbar:Show() end
  self:UpdateButtons()
  return true
end

function SPP.CraftList:UpdateButtons()
  local itemCount = self:GetStats()
  local recipeCount = self:GetRecipeStats()
  if self.auctionButton then
    self.auctionButton:SetText(T("Buy List (%d)", itemCount))
    self.auctionButton:SetEnabled(itemCount > 0)
  end
  for _, control in pairs(self.professionButtons or {}) do
    control:SetText(T("+ Craft List (%d)", recipeCount))
  end
  if self.auctionManageButton then self.auctionManageButton:SetText(T("Craft List (%d)", recipeCount)) end
end

function SPP.CraftList:ApplyLocale()
  if self.auctionFullScanButton and not (SPP.VanillaScanner and SPP.VanillaScanner:IsScanning()) then
    self.auctionFullScanButton:SetText(T("Scan Full AH"))
  end
  self:UpdateButtons()
  if self.managerFrame then
    local frame = self.managerFrame
    if frame.title then frame.title:SetText(T("Craft List")) end
    if frame.recipeHeader then frame.recipeHeader:SetText(T("Recipe and required materials")) end
    if frame.craftsHeader then frame.craftsHeader:SetText(T("Crafts")) end
    if frame.add then frame.add:SetText(T("Add selected")) end
    if frame.lf then frame.lf:SetText(T("LF Craft")) end
    if frame.clear then frame.clear:SetText(T("Clear")) end
    if frame.search then frame.search:SetText(T("Search at AH")) end
    for _, row in ipairs(frame.rows or {}) do
      if row.remove then row.remove:SetText(T("Remove")) end
    end
    self:UpdateManager()
  end
  if self.copyFrame and self.copyFrame.title then
    self.copyFrame.title:SetText(T("Press Ctrl+C to copy for Trade / LFG chat"))
  end
end

function SPP.CraftList:GetListName()
  return LIST_NAME
end
