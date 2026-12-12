SPP.Companion = SPP.Companion or {}

local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local function label(parent, text, template)
  local font = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  font:SetText(text or "")
  return font
end

local function constrainLine(fontString, height, maxLines, wordWrap)
  fontString:SetHeight(height)
  if fontString.SetWordWrap then fontString:SetWordWrap(wordWrap == true) end
  if fontString.SetNonSpaceWrap then fontString:SetNonSpaceWrap(false) end
  if fontString.SetMaxLines then fontString:SetMaxLines(maxLines or 1) end
end

local function button(parent, text, width, height)
  local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  control:SetSize(width, height or 22)
  control:SetText(text)
  return control
end

local function spellIdFromLink(link)
  return link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")) or nil
end

function SPP.Companion:IsEnabled()
  if not ColeProfessionPlannerDB then return true end
  return ColeProfessionPlannerDB.companionEnabled ~= false
end

function SPP.Companion:SetEnabled(enabled)
  if ColeProfessionPlannerDB then
    ColeProfessionPlannerDB.companionEnabled = enabled == true
  end
  if not enabled and self.frame then
    self.frame:Hide()
  elseif enabled and self.activeParent and self.activeParent.IsShown and self.activeParent:IsShown() then
    self:Attach(self.activeParent, self.activeMode)
  end
  return self:IsEnabled()
end

function SPP.Companion:DetectOpenProfession(mode)
  if mode == "craft" and GetCraftDisplaySkillLine then
    local name, rank, maxRank = GetCraftDisplaySkillLine()
    local key = SPP.Client:GetProfessionKeyByNameOrId(name)
    if key then return key, name, rank or 0, maxRank or 0 end
  end
  if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if ok and type(info) == "table" and info.professionID then
      local key = SPP.Client:GetProfessionKeyByNameOrId(info.professionID)
        or SPP.Client:GetProfessionKeyByNameOrId(info.professionName)
      if key then
        return key, info.professionName or key, info.skillLevel or 0, info.maxSkillLevel or 0
      end
    end
  end
  if GetTradeSkillLine then
    local name, rank, maxRank = GetTradeSkillLine()
    local key = SPP.Client:GetProfessionKeyByNameOrId(name)
    if key then return key, name, rank or 0, maxRank or 0 end
  end
  return nil
end

function SPP.Companion:GetPlanForProfession(profession)
  if not profession then return nil end
  if SPP.UI and SPP.UI.plan and not SPP.UI.plan.priceDiscovery and SPP.UI.plan.profession == profession then
    return SPP.UI.plan
  end
  local savedPlans = ColeProfessionPlannerDB and ColeProfessionPlannerDB.savedPlans
  if savedPlans and savedPlans[profession] then
    return SPP.Planner:RestorePlan(savedPlans[profession])
  end
  return nil
end

local function canCraftAtLeastOne(recipe, bagCounts)
  if not recipe or not bagCounts then return false end
  local reagents = recipe[SPP.R.REAGENTS] or {}
  if #reagents == 0 then return false end
  for i = 1, #reagents, 2 do
    if (bagCounts[reagents[i]] or 0) < (reagents[i + 1] or 1) then
      return false
    end
  end
  return true
end

local function isNonPrepStepPending(step, skill, bagCounts, maxRank)
  if not step or step.prep then return false end
  if step.rankUnlock then
    local cap = step.unlockCap or step.fromSkill or 0
    return skill >= cap and (maxRank == nil or maxRank <= cap)
  end
  if step.mandatory then
    local output = step.recipe and step.recipe[SPP.R.OUTPUT]
    local alreadyOwned = output and (bagCounts[output] or 0) >= 1
    if alreadyOwned then return false end
    return ((step.skillGain or 0) == 0 and skill <= (step.fromSkill or 0))
      or ((step.skillGain or 0) > 0 and skill < (step.toSkill or 0))
  end
  return skill < (step.toSkill or 0)
end

local function estimateNonPrepCrafts(step, skill)
  if not step or not step.recipe or step.rankUnlock or step.gathering then return 0 end
  if step.mandatory then return 1 end
  local fromSkill = math.max(step.fromSkill or 1, skill or step.fromSkill or 1)
  local toSkill = step.toSkill or fromSkill
  if fromSkill >= toSkill then return 0 end
  local crafts = 0
  for s = fromSkill, toSkill - 1 do
    local chance = SPP.Data:GetSkillupChance(step.recipe, s)
    if chance > 0 then crafts = crafts + (1 / chance) end
  end
  return crafts
end

local function reagentQtyForItem(recipe, itemId)
  if not recipe or not itemId then return 0 end
  local reagents = recipe[SPP.R.REAGENTS] or {}
  local total = 0
  for i = 1, #reagents, 2 do
    if reagents[i] == itemId then
      total = total + (reagents[i + 1] or 1)
    end
  end
  return total
end

function SPP.Companion:GetPrepRemainingMap(plan, currentSkill, bagCounts, maxRank)
  local remainingMap = {}
  if not plan or not plan.steps or #plan.steps == 0 then return remainingMap end
  bagCounts = bagCounts or {}
  local skill = currentSkill or plan.fromSkill or 1
  local steps = plan.steps
  local count = #steps

  -- Iterate backwards (topological order guarantees Prep A appears before Prep B)
  for idx = count, 1, -1 do
    local step = steps[idx]
    if step and step.prep then
      local outItem = step.prepOutputItem or (step.recipe and step.recipe[SPP.R.OUTPUT])
      local outQty = (step.recipe and step.recipe[SPP.R.OUTPUT_QTY]) or 1
      local totalDemand, futureProduced = 0, 0
      if outItem then
        for j = idx + 1, count do
          local later = steps[j]
          if later and later.recipe then
            if later.prep then
              local perCraft = reagentQtyForItem(later.recipe, outItem)
              if perCraft > 0 then
                local need = (remainingMap[j] or 0) * perCraft
                local fromFuture = math.min(futureProduced, need)
                futureProduced = futureProduced - fromFuture
                totalDemand = totalDemand + (need - fromFuture)
              end
            elseif isNonPrepStepPending(later, skill, bagCounts, maxRank) then
              local crafts = estimateNonPrepCrafts(later, skill)
              local perCraft = reagentQtyForItem(later.recipe, outItem)
              if perCraft > 0 and crafts > 0 then
                local need = crafts * perCraft
                local fromFuture = math.min(futureProduced, need)
                futureProduced = futureProduced - fromFuture
                totalDemand = totalDemand + (need - fromFuture)
              end
              if later.recipe[SPP.R.OUTPUT] == outItem and crafts > 0 then
                futureProduced = futureProduced + crafts * (later.recipe[SPP.R.OUTPUT_QTY] or 1)
              end
            end
          end
        end
      end
      local haveOut = outItem and (bagCounts[outItem] or 0) or 0
      local deficitOut = math.max(0, totalDemand - haveOut)
      if deficitOut <= 0.001 then
        remainingMap[idx] = 0
      else
        local rawCrafts = math.max(1, math.ceil((deficitOut - 0.001) / outQty))
        local cap = step.expectedCrafts and math.max(1, math.ceil(step.expectedCrafts - 0.001)) or rawCrafts
        remainingMap[idx] = math.min(cap, rawCrafts)
      end
    end
  end
  return remainingMap
end

function SPP.Companion:GetRemainingPrepCrafts(plan, stepIndex, currentSkill, bagCounts, maxRank)
  local map = self:GetPrepRemainingMap(plan, currentSkill, bagCounts, maxRank)
  return map[stepIndex] or 0
end

function SPP.Companion:GetActiveStep(plan, currentSkill, bagCounts, maxRank)
  if not plan or not plan.steps or #plan.steps == 0 then return nil, nil, nil end
  bagCounts = bagCounts or {}
  local skill = currentSkill or plan.fromSkill or 1
  if plan.toSkill and skill >= plan.toSkill then
    return nil, #plan.steps, nil, true
  end

  local steps = plan.steps
  local firstPendingIdx, firstPendingStep
  for index, step in ipairs(steps) do
    if isNonPrepStepPending(step, skill, bagCounts, maxRank) then
      firstPendingIdx, firstPendingStep = index, step
      break
    end
  end
  if not firstPendingStep then
    return nil, #steps, nil, true
  end

  -- Activate the earliest pending Prep step that directly or transitively feeds firstPendingStep
  if firstPendingStep.recipe and not firstPendingStep.rankUnlock and not firstPendingStep.gathering then
    local neededItems = {}
    local reagents = firstPendingStep.recipe[SPP.R.REAGENTS] or {}
    for i = 1, #reagents, 2 do neededItems[reagents[i]] = true end
    local prepRemaining = self:GetPrepRemainingMap(plan, skill, bagCounts, maxRank)
    -- Expand neededItems transitively through pending Prep steps that appear before firstPendingIdx
    for idx = firstPendingIdx - 1, 1, -1 do
      local step = steps[idx]
      if step and step.prep and (prepRemaining[idx] or 0) > 0 then
        local outItem = step.prepOutputItem or (step.recipe and step.recipe[SPP.R.OUTPUT])
        if outItem and neededItems[outItem] then
          local subReags = step.recipe and step.recipe[SPP.R.REAGENTS] or {}
          for i = 1, #subReags, 2 do neededItems[subReags[i]] = true end
        end
      end
    end
    for idx = 1, firstPendingIdx - 1 do
      local step = steps[idx]
      if step and step.prep and (prepRemaining[idx] or 0) > 0 then
        local outItem = step.prepOutputItem or (step.recipe and step.recipe[SPP.R.OUTPUT])
        if outItem and neededItems[outItem] and canCraftAtLeastOne(step.recipe, bagCounts) then
          return step, idx, steps[idx + 1], false
        end
      end
    end
  end

  return firstPendingStep, firstPendingIdx, steps[firstPendingIdx + 1], false
end

function SPP.Companion:EstimateRemainingCrafts(step, currentSkill, bagCounts, plan, stepIndex, maxRank)
  if not step or not step.recipe then return 1 end
  if step.prep then
    if plan and stepIndex then
      return math.max(1, self:GetRemainingPrepCrafts(plan, stepIndex, currentSkill, bagCounts, maxRank))
    end
    local outItem = step.prepOutputItem or step.recipe[SPP.R.OUTPUT]
    local haveOut = (bagCounts and outItem and bagCounts[outItem]) or 0
    local neededOut = math.max(0, (step.prepOutputQty or step.expectedCrafts or 1) - haveOut)
    local outQty = step.recipe[SPP.R.OUTPUT_QTY] or 1
    return math.max(1, math.ceil(neededOut / outQty))
  end
  if step.mandatory then return 1 end
  local crafts = estimateNonPrepCrafts(step, currentSkill)
  if crafts <= 0 then return 0 end
  return math.max(1, math.ceil(crafts))
end

function SPP.Companion:SelectRecipeInWindow(recipe, mode)
  if not recipe then return false, T("No active route recipe") end
  local targetSpell = recipe[SPP.R.SPELL]
  local targetName = SPP.Data:GetRecipeName(recipe)

  if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe and ProfessionsFrame and ProfessionsFrame.IsShown and ProfessionsFrame:IsShown() then
    local ok = pcall(C_TradeSkillUI.OpenRecipe, targetSpell)
    if ok then return true, T("Selected %s", targetName) end
  end

  if mode == "craft" and GetNumCrafts and GetCraftInfo and SelectCraft then
    for index = 1, GetNumCrafts() do
      local name, _, craftType = GetCraftInfo(index)
      if name and craftType ~= "header" then
        local spellId = spellIdFromLink(GetCraftRecipeLink and GetCraftRecipeLink(index))
        if spellId == targetSpell or name == targetName or name == recipe[SPP.R.NAME] then
          SelectCraft(index)
          if CraftFrame_SetSelection then pcall(CraftFrame_SetSelection, index) end
          if CraftFrame_Update then pcall(CraftFrame_Update) end
          return true, T("Selected %s", targetName)
        end
      end
    end
  elseif GetNumTradeSkills and GetTradeSkillInfo and SelectTradeSkill then
    for index = 1, GetNumTradeSkills() do
      local name, skillType = GetTradeSkillInfo(index)
      if name and skillType ~= "header" then
        local spellId = spellIdFromLink(GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(index))
        if spellId == targetSpell or name == targetName or name == recipe[SPP.R.NAME] then
          SelectTradeSkill(index)
          if TradeSkillFrame_SetSelection then pcall(TradeSkillFrame_SetSelection, index) end
          if TradeSkillFrame_Update then pcall(TradeSkillFrame_Update) end
          return true, T("Selected %s", targetName)
        end
      end
    end
  end
  return false, T("%s is not learned or filtered out in the profession window", targetName)
end

function SPP.Companion:CreateFrame(parent)
  if self.frame then return self.frame end
  local frame = CreateFrame("Frame", "ColeProfessionPlannerCompanionFrame", parent or UIParent,
    BackdropTemplateMixin and "BackdropTemplate" or nil)
  self.frame = frame
  frame:SetSize(276, 282)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 20,
    insets = { left = 6, right = 6, top = 6, bottom = 6 }
  })
  frame:SetBackdropColor(0.11, 0.068, 0.041, 1)
  frame:SetBackdropBorderColor(0.48, 0.41, 0.25, 1)
  local bg = frame:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", 7, -7)
  bg:SetPoint("BOTTOMRIGHT", -7, 7)
  bg:SetTexture("Interface\\Buttons\\WHITE8X8")
  bg:SetVertexColor(0.124, 0.08, 0.055, 0.98)
  local headerBg = frame:CreateTexture(nil, "ARTWORK")
  headerBg:SetPoint("TOPLEFT", 8, -8)
  headerBg:SetPoint("TOPRIGHT", -8, -8)
  headerBg:SetHeight(28)
  headerBg:SetTexture("Interface\\Buttons\\WHITE8X8")
  if headerBg.SetGradient and CreateColor then
    pcall(headerBg.SetGradient, headerBg, "VERTICAL", CreateColor(0.18, 0.085, 0.049, 0.98), CreateColor(0.32, 0.18, 0.098, 0.98))
  else
    headerBg:SetVertexColor(0.26, 0.14, 0.07, 0.98)
  end
  local headerLine = frame:CreateTexture(nil, "OVERLAY")
  headerLine:SetPoint("TOPLEFT", 8, -36)
  headerLine:SetPoint("TOPRIGHT", -8, -36)
  headerLine:SetHeight(1)
  headerLine:SetTexture("Interface\\Buttons\\WHITE8X8")
  headerLine:SetVertexColor(0.50, 0.42, 0.24, 0.85)

  frame.title = label(frame, T("Leveling Guide"), "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", 14, -15)
  frame.title:SetPoint("TOPRIGHT", -34, -15)
  frame.title:SetJustifyH("LEFT")
  constrainLine(frame.title, 16, 1, false)

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -4)
  close:SetScript("OnClick", function()
    SPP.Companion:SetEnabled(false)
    print("|cff75c94fCole:|r " .. T("docked guide hidden. Use /cole guide to restore it."))
  end)

  frame.progress = label(frame, "", "GameFontDisableSmall")
  frame.progress:SetPoint("TOPLEFT", 14, -41)
  frame.progress:SetPoint("TOPRIGHT", -14, -41)
  frame.progress:SetJustifyH("LEFT")
  constrainLine(frame.progress, 14, 1, false)

  frame.progressTrack = frame:CreateTexture(nil, "BACKGROUND")
  frame.progressTrack:SetPoint("TOPLEFT", 14, -57)
  frame.progressTrack:SetPoint("TOPRIGHT", -14, -57)
  frame.progressTrack:SetHeight(4)
  frame.progressTrack:SetTexture("Interface\\Buttons\\WHITE8X8")
  frame.progressTrack:SetVertexColor(0.265, 0.17, 0.1, 0.95)
  frame.progressFill = frame:CreateTexture(nil, "ARTWORK")
  frame.progressFill:SetPoint("TOPLEFT", 14, -57)
  frame.progressFill:SetHeight(4)
  frame.progressFill:SetWidth(1)
  frame.progressFill:SetTexture("Interface\\Buttons\\WHITE8X8")
  frame.progressFill:SetVertexColor(0.32, 0.82, 0.42, 1)

  frame.icon = frame:CreateTexture(nil, "ARTWORK")
  frame.icon:SetSize(28, 28)
  frame.icon:SetPoint("TOPLEFT", 14, -68)
  if frame.icon.SetTexCoord then frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

  frame.recipeName = label(frame, "", "GameFontHighlight")
  frame.recipeName:SetPoint("TOPLEFT", 48, -68)
  frame.recipeName:SetPoint("TOPRIGHT", -14, -68)
  frame.recipeName:SetJustifyH("LEFT")
  constrainLine(frame.recipeName, 16, 1, false)

  frame.stepMeta = label(frame, "", "GameFontNormalSmall")
  frame.stepMeta:SetPoint("TOPLEFT", 48, -85)
  frame.stepMeta:SetPoint("TOPRIGHT", -14, -85)
  frame.stepMeta:SetJustifyH("LEFT")
  constrainLine(frame.stepMeta, 14, 1, false)

  frame.actionNote = label(frame, "", "GameFontHighlightSmall")
  frame.actionNote:SetPoint("TOPLEFT", 14, -104)
  frame.actionNote:SetPoint("TOPRIGHT", -14, -104)
  frame.actionNote:SetJustifyH("LEFT")
  constrainLine(frame.actionNote, 16, 1, false)

  local function showActiveStepTooltip(owner)
    local recipe = frame.activeRecipe
    local step = frame.activeStep
    if not recipe or not GameTooltip then return end
    if step and step.rankUnlock and step.unlockInfo then
      local unlock = step.unlockInfo
      local profName = SPP.Client and SPP.Client.GetProfessionDisplayName
        and SPP.Client:GetProfessionDisplayName(unlock.profession) or unlock.profession
      GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
      GameTooltip:SetText(T("Unlock %s: %s (%d-%d)", T(unlock.tier), profName, unlock.cap, unlock.nextCap), 1, 0.85, 0.25)
      if unlock.note and unlock.note ~= "" then
        GameTooltip:AddLine(T(unlock.note), 1, 0.82, 0.2, true)
      end
      for _, source in ipairs(unlock.sources or {}) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(SPP.Data:GetSourceText(source, false), 0.8, 0.9, 1, true)
      end
      GameTooltip:Show()
      return
    end
    local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or nil
    local exp = (SPP.UI and SPP.UI.expansion) or (client and client.expansion) or 2
    local phase = (SPP.UI and SPP.UI.phase) or (client and client.phase) or 6
    SPP.UI:BeginPreview(owner, recipe, step and (step.recipeItem or step.acquisitionItem))
    if SPP.UI and SPP.UI.AppendPurchasableRecipeTooltip then
      SPP.UI:AppendPurchasableRecipeTooltip(GameTooltip, recipe, {
        acquisitionKind = step and step.acquisitionKind or nil,
        expansion = exp,
        phase = phase,
        includeSourceSummary = not step or step.acquisitionKind ~= "auction",
        includeCraftCost = true
      })
    end
    local sources = SPP.Data and SPP.Data.GetAvailableSources and SPP.Data:GetAvailableSources(recipe, exp, phase) or {}
    for idx = 1, math.min(3, #sources) do
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(SPP.Data:GetSourceText(sources[idx], false), 0.8, 0.9, 1, true)
    end
    GameTooltip:Show()
  end

  frame.recipeHover = CreateFrame("Frame", nil, frame)
  frame.recipeHover:SetPoint("TOPLEFT", 12, -64)
  frame.recipeHover:SetPoint("TOPRIGHT", -12, -64)
  frame.recipeHover:SetHeight(58)
  if frame.recipeHover.EnableMouse then frame.recipeHover:EnableMouse(true) end
  frame.recipeHover:SetScript("OnEnter", showActiveStepTooltip)
  local function hidePreview(owner) SPP.UI:HidePreview(owner) end
  frame.recipeHover:SetScript("OnLeave", hidePreview)
  frame.recipeHover:SetScript("OnHide", hidePreview)

  frame.reagentRows = {}
  for index = 1, 4 do
    local row = CreateFrame("Frame", nil, frame)
    row:SetHeight(18)
    row:SetPoint("TOPLEFT", 14, -124 - ((index - 1) * 19))
    row:SetPoint("TOPRIGHT", -14, -124 - ((index - 1) * 19))
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.bg:SetVertexColor(index % 2 == 0 and 0.26 or 0.17, index % 2 == 0 and 0.17 or 0.11, index % 2 == 0 and 0.115 or 0.07, 0.72)
    row.name = label(row, "", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", -62, 0)
    row.name:SetJustifyH("LEFT")
    constrainLine(row.name, 14, 1, false)
    row.count = label(row, "", "GameFontHighlightSmall")
    row.count:SetPoint("RIGHT", -4, 0)
    row.count:SetWidth(58)
    row.count:SetJustifyH("RIGHT")
    constrainLine(row.count, 14, 1, false)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(control)
      if not control.itemId then return end
      SPP.UI:BeginPreview(control, nil, control.itemId)
      GameTooltip:AddDoubleLine(T("In bags / needed"), control.count:GetText(), 0.7, 0.84, 1, 1, 1, 1)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", hidePreview)
    row:SetScript("OnHide", hidePreview)
    row:Hide()
    table.insert(frame.reagentRows, row)
  end

  frame.nextStep = label(frame, "", "GameFontDisableSmall")
  frame.nextStep:SetPoint("TOPLEFT", 14, -206)
  frame.nextStep:SetPoint("TOPRIGHT", -14, -206)
  frame.nextStep:SetJustifyH("LEFT")
  constrainLine(frame.nextStep, 26, 2, true)

  frame.selectButton = button(frame, T("Select recipe"), 118, 22)
  frame.selectButton:SetPoint("BOTTOMLEFT", 14, 14)
  frame.selectButton:SetScript("OnClick", function()
    if frame.selectMode == "rank-unlock" and frame.activeStep and frame.activeStep.unlockInfo and SPP.Map then
      local sources = frame.activeStep.unlockInfo.sources or {}
      local ok, message
      if #sources > 1 and SPP.Map.OpenSourcePicker then
        ok, message = SPP.Map:OpenSourcePicker(frame.activeRecipe, sources, frame.selectButton)
      elseif sources[1] and SPP.Map.OpenSource then
        ok, message = SPP.Map:OpenSource(sources[1])
      end
      if message then print("|cff75c94fCole:|r " .. message) end
      return
    end
    if frame.selectMode == "open-prep-prof" and frame.activeRecipe and SPP.UI and SPP.UI.OpenProfessionRecipe then
      local ok, message = SPP.UI:OpenProfessionRecipe(frame.activeRecipe)
      if not ok and message then print("|cff75c94fCole:|r " .. message) end
      return
    end
    if frame.selectMode == "sources" and frame.activeRecipe then
      if SPP.UI and SPP.UI.ShowRecipeOptions then
        SPP.UI:ShowRecipeOptions(frame.activeRecipe)
      elseif SPP.Map and SPP.Map.OpenRecipeSources then
        SPP.Map:OpenRecipeSources(frame.activeRecipe, SPP.UI and SPP.UI.expansion or 2, SPP.UI and SPP.UI.phase or 6)
      end
      return
    end
    local ok, message = SPP.Companion:SelectRecipeInWindow(frame.activeRecipe, SPP.Companion.activeMode)
    if not ok and message then print("|cff75c94fCole:|r " .. message) end
  end)
  frame.selectButton:SetScript("OnEnter", function(btn)
    if frame.selectMode == "sources" and frame.activeRecipe then
      showActiveStepTooltip(btn)
    end
  end)
  frame.selectButton:SetScript("OnLeave", hidePreview)
  frame.selectButton:SetScript("OnHide", hidePreview)

  frame.plannerButton = button(frame, T("Recalc Route"), 118, 22)
  frame.plannerButton:SetPoint("BOTTOMRIGHT", -14, 14)
  frame.plannerButton:SetScript("OnClick", function()
    local profession, _, rank, maxRank = SPP.Companion:DetectOpenProfession(SPP.Companion.activeMode)
    if SPP.UI and SPP.UI.CalculateRouteForProfession and profession then
      SPP.UI:CalculateRouteForProfession(profession, rank, maxRank)
    elseif SPP.UI and SPP.UI.Toggle then
      SPP.UI:Toggle()
    end
  end)

  frame:Hide()
  return frame
end

function SPP.Companion:Update()
  if not self:IsEnabled() or not self.activeParent then
    if self.frame then self.frame:Hide() end
    return false
  end
  if self.activeParent.IsShown and not self.activeParent:IsShown() then
    if self.frame then self.frame:Hide() end
    return false
  end

  local profession, displayName, rank, maxRank = self:DetectOpenProfession(self.activeMode)
  if not profession then
    if self.frame then self.frame:Hide() end
    return false
  end

  local plan = self:GetPlanForProfession(profession)
  if not plan then
    if self.frame then self.frame:Hide() end
    return false
  end

  local frame = self:CreateFrame(self.activeParent)
  frame:SetParent(self.activeParent)
  frame:ClearAllPoints()
  local xOffset = self.activeParent == ProfessionsFrame and 46 or 4
  frame:SetPoint("TOPLEFT", self.activeParent, "TOPRIGHT", xOffset, -12)
  if frame.SetFrameLevel and self.activeParent.GetFrameLevel then
    frame:SetFrameLevel(self.activeParent:GetFrameLevel() + 10)
  end

  local profLabel = SPP.Client and SPP.Client.GetProfessionDisplayName
    and SPP.Client:GetProfessionDisplayName(profession, displayName) or (displayName or profession)
  frame.title:SetText(T("Leveling Guide - %s (%d/%d)", profLabel, rank or 0, maxRank or 0))
  if frame.plannerButton then frame.plannerButton:SetText(T("Recalc Route")) end
  if frame.progressFill then
    local startSkill = plan.fromSkill or 1
    local targetSkill = plan.toSkill or maxRank or 300
    local span = math.max(1, targetSkill - startSkill)
    local pct = math.max(0.02, math.min(1, ((rank or startSkill) - startSkill) / span))
    frame.progressFill:SetWidth(math.max(4, math.floor(248 * pct + 0.5)))
  end

  local bagCounts = SPP.Inventory:GetBagCounts()
  local step, stepIndex, nextStep, completed = self:GetActiveStep(plan, rank, bagCounts, maxRank)
  if completed or not step then
    frame.activeRecipe = nil
    frame.activeStep = nil
    frame.progress:SetText(T("Target %d reached!", plan.toSkill or rank or 0))
    frame.icon:SetTexture(UNKNOWN_ICON)
    frame.recipeName:SetText(T("Route completed"))
    frame.stepMeta:SetText(T("Calculate a new target in Planner"))
    frame.actionNote:SetTextColor(0.45, 1, 0.45)
    frame.actionNote:SetText(T("All planned steps are complete."))
    for _, row in ipairs(frame.reagentRows) do row:Hide() end
    frame.nextStep:SetText("")
    frame.selectButton:SetText(T("Select recipe"))
    frame.selectButton:SetEnabled(false)
    frame:Show()
    return true
  end

  local recipe = step.recipe
  frame.activeRecipe = recipe
  frame.activeStep = step
  if step.rankUnlock and step.unlockInfo then
    local unlock = step.unlockInfo
    local first = unlock.sources and unlock.sources[1]
    local where = ""
    if first then
      local npc = first[SPP.S.NPC_NAME] or first[SPP.S.NAME] or ""
      local loc = first[SPP.S.LOCATION] or ""
      local coords = (first[SPP.S.X] and first[SPP.S.Y])
        and string.format(" (%.1f, %.1f)", first[SPP.S.X], first[SPP.S.Y]) or ""
      where = npc ~= "" and loc ~= "" and (npc .. " — " .. loc .. coords) or (npc .. loc .. coords)
    end
    frame.progress:SetText(T("Step %d of %d  |  Target %d", stepIndex, #plan.steps, plan.toSkill or 0))
    frame.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    frame.recipeName:SetText(T("Unlock %s (%d-%d)", T(unlock.tier), unlock.cap, unlock.nextCap))
    frame.stepMeta:SetText(where)
    frame.actionNote:SetTextColor(1, 0.85, 0.25)
    frame.actionNote:SetText(unlock.note and T(unlock.note) or T("Train higher profession cap before continuing"))
    for _, row in ipairs(frame.reagentRows) do row:Hide() end
    if nextStep and nextStep.recipe then
      frame.nextStep:SetText(T("Next (%d-%d): %s",
        nextStep.fromSkill or 0, nextStep.toSkill or 0,
        nextStep.gathering and T("Mine ore veins") or SPP.Data:GetRecipeName(nextStep.recipe)))
    else
      frame.nextStep:SetText(T("Final step of the planned route."))
    end
    frame.selectMode = "rank-unlock"
    frame.selectButton:SetText(T("Show on map"))
    frame.selectButton:SetEnabled(first ~= nil)
    frame:Show()
    return true
  end
  if step.gathering then
    frame.progress:SetText(T("Step %d of %d  |  Target %d", stepIndex, #plan.steps, plan.toSkill or 0))
    frame.icon:SetTexture("Interface\\Icons\\Trade_Mining")
    frame.recipeName:SetText(T("Mine ore veins"))
    frame.stepMeta:SetText(string.format("%d->%d", math.max(rank or 0, step.fromSkill or 0), step.toSkill or 0))
    frame.actionNote:SetTextColor(1, 0.81, 0.49)
    frame.actionNote:SetText(T("Gather ore veins in the world (no smelting)"))
    for _, row in ipairs(frame.reagentRows) do row:Hide() end
    if nextStep and nextStep.recipe then
      frame.nextStep:SetText(T("Next (%d-%d): %s",
        nextStep.fromSkill or 0, nextStep.toSkill or 0,
        nextStep.gathering and T("Mine ore veins") or SPP.Data:GetRecipeName(nextStep.recipe)))
    else
      frame.nextStep:SetText(T("Final step of the planned route."))
    end
    frame.selectMode = "select"
    frame.selectButton:SetText(T("Select recipe"))
    frame.selectButton:SetEnabled(false)
    frame:Show()
    return true
  end
  local remainingCrafts = self:EstimateRemainingCrafts(step, rank, bagCounts, plan, stepIndex, maxRank)
  frame.progress:SetText(T("Step %d of %d  |  Target %d", stepIndex, #plan.steps, plan.toSkill or 0))
  local texture = (SPP.UI and SPP.UI.GetRecipeIcon and SPP.UI:GetRecipeIcon(recipe))
    or (SPP.UI and SPP.UI.recipeIcons and (SPP.UI.recipeIcons[recipe[SPP.R.SPELL]] or SPP.UI.recipeIcons[recipe[SPP.R.NAME]]))
    or UNKNOWN_ICON
  frame.icon:SetTexture(texture)
  frame.recipeName:SetText(step.prep and (T("Prep") .. ": " .. SPP.Data:GetRecipeName(recipe)) or SPP.Data:GetRecipeName(recipe))
  if step.prep then
    local metaFmt = remainingCrafts == 1 and "Prep | ~%d craft" or "Prep | ~%d crafts"
    frame.stepMeta:SetText(T(metaFmt, remainingCrafts))
  else
    local chance = SPP.Data:GetSkillupChance(recipe, rank or step.fromSkill or 1)
    local chanceSuffix = chance > 0 and string.format(" (%d%%)", math.floor(chance * 100 + 0.5)) or ""
    local metaFmt = remainingCrafts == 1 and "%d->%d%s | ~%d craft" or "%d->%d%s | ~%d crafts"
    frame.stepMeta:SetText(T(metaFmt,
      math.max(rank or 0, step.fromSkill or 0), step.toSkill or 0, chanceSuffix, remainingCrafts))
  end

  local spellId = recipe[SPP.R.SPELL]
  local isCrossProfPrep = step.prep and recipe[SPP.R.PROFESSION] and recipe[SPP.R.PROFESSION] ~= plan.profession
  local known = (SPP.UI and SPP.UI.knownRecipes and SPP.UI.knownRecipes[spellId])
    or (IsSpellKnown and IsSpellKnown(spellId))
    or (IsPlayerSpell and IsPlayerSpell(spellId))
  if step.prep then
    frame.actionNote:SetTextColor(0.45, 0.88, 1)
    if step.prepForName and step.prepForName ~= "" then
      frame.actionNote:SetText(T("Craft intermediate for %s", step.prepForName))
    else
      frame.actionNote:SetText(T("Craft intermediate reagent first"))
    end
  elseif known then
    frame.actionNote:SetTextColor(0.45, 1, 0.45)
    frame.actionNote:SetText(T("Ready to craft"))
  elseif step.acquisitionKind == "trainer" then
    frame.actionNote:SetTextColor(1, 0.82, 0.2)
    frame.actionNote:SetText(T("Train recipe from profession trainer"))
  elseif step.acquisitionKind == "owned" then
    frame.actionNote:SetTextColor(1, 0.82, 0.2)
    frame.actionNote:SetText(T("Learn recipe item from your bags"))
  elseif step.acquisitionKind == "vendor" or step.acquisitionKind == "auction" then
    frame.actionNote:SetTextColor(1, 0.55, 0.25)
    frame.actionNote:SetText(T("Buy & learn: %s", SPP.Data:GetItemName(step.recipeItem or step.acquisitionItem)))
  else
    frame.actionNote:SetTextColor(0.85, 0.88, 0.82)
    frame.actionNote:SetText(T("Craft to advance skill"))
  end

  local reagents = recipe[SPP.R.REAGENTS] or {}
  local reagentCount = math.floor(#reagents / 2)
  for index, row in ipairs(frame.reagentRows) do
    if index <= reagentCount then
      local itemId = reagents[(index - 1) * 2 + 1]
      row.itemId = itemId
      local perCraft = reagents[(index - 1) * 2 + 2]
      local needed = perCraft * remainingCrafts
      local have = bagCounts[itemId] or 0
      row.name:SetText(SPP.Data:GetItemName(itemId))
      row.count:SetText(string.format("%d/%d", have, needed))
      if have >= needed then
        row.count:SetTextColor(0.45, 1, 0.45)
      elseif have >= perCraft then
        row.count:SetTextColor(1, 0.82, 0.2)
      else
        row.count:SetTextColor(1, 0.35, 0.25)
      end
      row:Show()
    else
      row:Hide()
    end
  end

  if nextStep and nextStep.recipe then
    local nextLabel = nextStep.rankUnlock and nextStep.unlockInfo
      and T("Unlock %s (%d-%d)", T(nextStep.unlockInfo.tier), nextStep.unlockInfo.cap, nextStep.unlockInfo.nextCap)
      or nextStep.gathering and T("Mine ore veins")
      or SPP.Data:GetRecipeName(nextStep.recipe)
    frame.nextStep:SetText(T("Next (%d-%d): %s",
      nextStep.fromSkill or 0, nextStep.toSkill or 0, nextLabel))
  else
    frame.nextStep:SetText(T("Final step of the planned route."))
  end

  if isCrossProfPrep then
    local profName = SPP.Client and SPP.Client.GetProfessionDisplayName
      and SPP.Client:GetProfessionDisplayName(recipe[SPP.R.PROFESSION]) or recipe[SPP.R.PROFESSION]
    frame.selectMode = "open-prep-prof"
    frame.selectButton:SetText(T("Open %s", profName))
    frame.selectButton:SetEnabled(true)
  elseif known or step.prep then
    frame.selectMode = "select"
    frame.selectButton:SetText(T("Select recipe"))
    frame.selectButton:SetEnabled(true)
  elseif step.acquisitionKind or SPP.Data:IsCommonRecipe(recipe, plan.maxExpansion or 2, plan.maxPhase or 9) then
    -- If the spellbook has not synced, keep the source button available
    -- even for recipes granted automatically with the profession.
    frame.selectMode = "sources"
    frame.selectButton:SetText(T("How to learn"))
    frame.selectButton:SetEnabled(true)
  else
    frame.selectMode = "select"
    frame.selectButton:SetText(T("Select recipe"))
    frame.selectButton:SetEnabled(false)
  end
  frame:Show()
  return true
end

function SPP.Companion:ApplyLocale()
  if self.frame then
    if self.frame.plannerButton then self.frame.plannerButton:SetText(T("Recalc Route")) end
  end
  if self.activeParent then self:Update() end
end

function SPP.Companion:Attach(parent, mode)
  if not parent then return false end
  self.activeParent = parent
  self.activeMode = mode or "trade"
  return self:Update()
end
