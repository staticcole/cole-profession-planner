SPP.RecipeOverlay = SPP.RecipeOverlay or {}

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local COLOR_HEX = {
  orange = "|cffff8000",
  yellow = "|cffffe626",
  green = "|cff40e659",
  gray = "|cff999999",
  locked = "|cff888888"
}

local function label(parent, text, template)
  local font = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  font:SetText(text or "")
  return font
end

local function constrainLine(fontString, height)
  fontString:SetHeight(height)
  if fontString.SetWordWrap then fontString:SetWordWrap(false) end
  if fontString.SetNonSpaceWrap then fontString:SetNonSpaceWrap(false) end
  if fontString.SetMaxLines then fontString:SetMaxLines(1) end
end

local function formatCoins(copper)
  if SPP.FormatCoinText then return SPP:FormatCoinText(copper) end
  return SPP:FormatMoney(copper)
end

local function formatSignedMoney(copper)
  if not copper then return "" end
  if copper < 0 then return "-" .. formatCoins(-copper) end
  return "+" .. formatCoins(copper)
end

function SPP.RecipeOverlay:GetCurrentSkill(mode)
  if SPP.Companion and SPP.Companion.DetectOpenProfession then
    local profKey, _, rank = SPP.Companion:DetectOpenProfession(mode)
    if profKey then return profKey, rank or 1 end
  end
  return nil, 1
end

function SPP.RecipeOverlay:ResolveSelectedRecipe(mode)
  local profKey, currentSkill = self:GetCurrentSkill(mode)
  local selected = SPP.CraftList and SPP.CraftList.GetSelected and SPP.CraftList:GetSelected(mode) or nil
  if not selected then return nil, nil, profKey, currentSkill end
  local recipe
  if selected.spellId and SPP.Data and SPP.Data.GetRecipeBySpellId then
    recipe = SPP.Data:GetRecipeBySpellId(selected.spellId)
  end
  if not recipe and selected.name and SPP.Data and SPP.Data.GetRecipeByName then
    recipe = SPP.Data:GetRecipeByName(selected.name, profKey)
  end
  return recipe, selected, profKey, currentSkill
end

function SPP.RecipeOverlay:ComputeCostSummary(recipe, selected)
  local client = SPP.Client and SPP.Client.GetInfo and SPP.Client:GetInfo() or {}
  local available = SPP.Client and SPP.Client.GetAvailableProfessions and SPP.Client:GetAvailableProfessions() or nil
  local ranks = SPP.Client and SPP.Client.GetAvailableProfessionRanks and SPP.Client:GetAvailableProfessionRanks() or nil
  local recipeProf = recipe and recipe[SPP.R.PROFESSION] or nil
  local activeSkill = recipeProf and ranks and ranks[recipeProf] or (recipe and recipe[SPP.R.LEARN]) or nil
  local priceOptions = {
    maxExpansion = (SPP.UI and SPP.UI.expansion) or client.expansion or 2,
    maxPhase = (SPP.UI and SPP.UI.phase) or client.phase or 6,
    availableProfessions = available,
    professionRanks = ranks,
    activeProfession = recipeProf,
    activeSkill = activeSkill
  }

  local lines, total, missingCount = {}, 0, 0
  if recipe then
    local reagents = recipe[SPP.R.REAGENTS] or {}
    for index = 1, #reagents, 2 do
      local itemId, qty = reagents[index], reagents[index + 1]
      local unitPrice, provider = SPP.Price:GetUnitPrice(itemId)
      local effPrice = SPP.Price:GetEffectivePrice(itemId, priceOptions, {})
      local usedPrice = effPrice or unitPrice
      local usedProvider = (effPrice and unitPrice and effPrice < unitPrice - 0.01) and "Craft/Convert" or provider
      if usedPrice then
        local lineCost = usedPrice * qty
        total = total + lineCost
        table.insert(lines, {
          itemId = itemId, name = SPP.Data:GetItemName(itemId),
          quantity = qty, unitPrice = usedPrice, lineCost = lineCost, provider = usedProvider
        })
      else
        missingCount = missingCount + 1
        table.insert(lines, {
          itemId = itemId, name = SPP.Data:GetItemName(itemId),
          quantity = qty, unitPrice = nil, lineCost = nil, provider = nil
        })
      end
    end
  elseif selected and selected.reagents then
    for _, reagent in ipairs(selected.reagents) do
      local unitPrice, provider = SPP.Price:GetUnitPrice(reagent.itemId)
      if unitPrice then
        local lineCost = unitPrice * (reagent.quantity or 1)
        total = total + lineCost
        table.insert(lines, {
          itemId = reagent.itemId, name = reagent.name or SPP.Data:GetItemName(reagent.itemId),
          quantity = reagent.quantity or 1, unitPrice = unitPrice, lineCost = lineCost, provider = provider
        })
      else
        missingCount = missingCount + 1
        table.insert(lines, {
          itemId = reagent.itemId, name = reagent.name or SPP.Data:GetItemName(reagent.itemId),
          quantity = reagent.quantity or 1, unitPrice = nil, lineCost = nil, provider = nil
        })
      end
    end
  end

  local craftCost = (missingCount == 0 and #lines > 0) and total or nil
  local profit, profitDetails
  if recipe and craftCost then
    profit, profitDetails = SPP.Price:GetRecipeProfit(recipe, priceOptions)
  end
  local deSummary
  if recipe and SPP.Disenchant and SPP.Disenchant.EvaluateRecipe then
    deSummary = SPP.Disenchant:EvaluateRecipe(recipe, priceOptions)
  end

  return {
    recipe = recipe,
    priceOptions = priceOptions,
    craftCost = craftCost,
    partialCost = total,
    missingCount = missingCount,
    lines = lines,
    profit = profit,
    profitDetails = profitDetails,
    deSummary = deSummary
  }
end

function SPP.RecipeOverlay:FormatChanceText(breakdown)
  if not breakdown then return "" end
  local hex = COLOR_HEX[breakdown.color] or "|cffffffff"
  if breakdown.chance >= 0.999 then
    return hex .. T("100% skill-up") .. "|r"
  elseif breakdown.chance > 0 then
    local pct = math.floor(breakdown.chance * 100 + 0.5)
    return string.format("%s%d%% (~%.1fx)|r", hex, pct, breakdown.expectedCrafts or (1 / breakdown.chance))
  elseif breakdown.color == "locked" then
    return hex .. T("Req. %d", breakdown.learn or 1) .. "|r"
  end
  return hex .. T("0% (gray)") .. "|r"
end

function SPP.RecipeOverlay:FormatBreakpointsText(breakdown)
  if not breakdown then return T("Skill range unavailable") end
  return string.format("|cffff8000%d|r  |cffffe626%d|r  |cff40e659%d|r  |cff999999%d|r",
    breakdown.orange, breakdown.yellow, breakdown.green, breakdown.gray)
end

local function getActiveRouteForProfession(profession)
  if not profession then return nil end
  if SPP.UI and SPP.UI.plan and not SPP.UI.plan.priceDiscovery and SPP.UI.plan.profession == profession then
    return SPP.UI.plan
  end
  if SPP.Companion and SPP.Companion.activePlan and not SPP.Companion.activePlan.priceDiscovery
    and SPP.Companion.activePlan.profession == profession then
    return SPP.Companion.activePlan
  end
  return nil
end

local function computeRouteComparison(recipe, breakdown, costSummary)
  local costPerSkill = nil
  if costSummary and costSummary.craftCost and breakdown and breakdown.chance and breakdown.chance > 0 then
    costPerSkill = math.floor((costSummary.craftCost / breakdown.chance) + 0.5)
  end
  local prof = recipe and recipe[SPP.R.PROFESSION] or nil
  local plan = getActiveRouteForProfession(prof)
  local skill = breakdown and breakdown.skill or nil
  if not plan or not skill then
    return { costPerSkill = costPerSkill }
  end
  local matchedStep = nil
  for _, step in ipairs(plan.steps or {}) do
    if step and not step.prep and not step.rankUnlock and not step.gathering
      and step.fromSkill and step.toSkill and skill >= step.fromSkill and skill < step.toSkill then
      matchedStep = step
      break
    end
  end
  if not matchedStep or not matchedStep.recipe then
    return { costPerSkill = costPerSkill }
  end
  local inRoute = (matchedStep.recipe == recipe)
    or (recipe and matchedStep.recipe[SPP.R.SPELL] == recipe[SPP.R.SPELL])
  local routeCostPerSkill = nil
  if not inRoute and SPP.Price and SPP.Price.GetRecipeCost and SPP.Data and SPP.Data.GetSkillupChance then
    local routeCraftCost = SPP.Price:GetRecipeCost(matchedStep.recipe, costSummary and costSummary.priceOptions or nil)
    local routeChance = SPP.Data:GetSkillupChance(matchedStep.recipe, skill)
    if routeCraftCost and routeChance and routeChance > 0 then
      routeCostPerSkill = math.floor((routeCraftCost / routeChance) + 0.5)
    end
  end
  return {
    costPerSkill = costPerSkill,
    step = matchedStep,
    inRoute = inRoute,
    routeCostPerSkill = routeCostPerSkill,
    routeName = SPP.Data:GetRecipeName(matchedStep.recipe),
    skill = skill
  }
end

local function appendRouteComparisonLines(tooltip, cmp)
  if not cmp then return end
  if cmp.costPerSkill then
    tooltip:AddDoubleLine(T("Cost per +1 skill"), formatCoins(cmp.costPerSkill), 0.7, 0.8, 1, 1, 1, 1)
  end
  if cmp.step then
    if cmp.inRoute then
      tooltip:AddDoubleLine(
        T("Route at skill %d", cmp.skill),
        T("In current route (%d - %d)", cmp.step.fromSkill, cmp.step.toSkill),
        0.7, 0.8, 1, 0.35, 1, 0.45
      )
    elseif cmp.routeName then
      if cmp.routeCostPerSkill and cmp.costPerSkill and cmp.routeCostPerSkill < cmp.costPerSkill then
        local savings = cmp.costPerSkill - cmp.routeCostPerSkill
        tooltip:AddDoubleLine(
          T("Route at skill %d", cmp.skill),
          T("%s (%s / +1)", cmp.routeName, formatCoins(cmp.routeCostPerSkill)),
          0.7, 0.8, 1, 1, 0.82, 0.2
        )
        tooltip:AddDoubleLine(
          T("Why not in route"),
          T("Route recipe saves %s per +1 skill", formatCoins(savings)),
          0.7, 0.8, 1, 0.55, 1, 0.55
        )
      elseif cmp.routeCostPerSkill then
        tooltip:AddDoubleLine(
          T("Route at skill %d", cmp.skill),
          T("%s (%s / +1)", cmp.routeName, formatCoins(cmp.routeCostPerSkill)),
          0.7, 0.8, 1, 1, 0.82, 0.2
        )
      else
        tooltip:AddDoubleLine(
          T("Route at skill %d", cmp.skill),
          cmp.routeName,
          0.7, 0.8, 1, 1, 0.82, 0.2
        )
      end
    end
  end
end

local function showBarTooltip(region, breakdown, recipeName, routeCmp)
  if not breakdown then return end
  GameTooltip:SetOwner(region, "ANCHOR_TOP")
  GameTooltip:SetText(T("%s — Skill-up chance", recipeName or T("Recipe")), 1, 1, 1)
  GameTooltip:AddDoubleLine(T("Current skill"), tostring(breakdown.skill), 0.7, 0.8, 1, 1, 1, 1)
  local pctText = breakdown.chance > 0
    and T("%.0f%% (~%.2f crafts / point)", breakdown.chance * 100, breakdown.expectedCrafts or 1)
    or T("0% (no skill-up)")
  GameTooltip:AddDoubleLine(T("Chance right now"), pctText, 0.7, 0.8, 1, 1, 0.82, 0)
  if (breakdown.overtimeBonusPct or 0) > 0 then
    local otValue = string.format("+%d%%", breakdown.overtimeBonusPct)
    if (breakdown.color == "yellow" or breakdown.color == "green") and breakdown.chance > 0 then
      local basePct = math.floor((breakdown.chance / (1 + breakdown.overtimeBonusPct / 100)) * 100 + 0.5)
      local boostedPct = math.floor(breakdown.chance * 100 + 0.5)
      otValue = string.format("+%d%% (%d%% -> %d%%)", breakdown.overtimeBonusPct, basePct, boostedPct)
    end
    GameTooltip:AddDoubleLine(T("Working Overtime"), otValue, 0.7, 0.8, 1, 0.45, 1, 0.55)
  end
  appendRouteComparisonLines(GameTooltip, routeCmp)
  GameTooltip:AddLine(" ")
  if breakdown.orangeSpan > 0 then
    GameTooltip:AddDoubleLine(
      T("Orange (100%%): %d - %d", breakdown.orange, breakdown.yellow - 1),
      T("%d pts (%d left)", breakdown.orangeSpan, breakdown.orangeLeft),
      1, 0.5, 0, 1, 1, 1
    )
  end
  if breakdown.yellowSpan > 0 then
    GameTooltip:AddDoubleLine(
      T("Yellow (100%%->50%%): %d - %d", breakdown.yellow, breakdown.green - 1),
      T("%d pts (%d left)", breakdown.yellowSpan, breakdown.yellowLeft),
      1, 0.9, 0.15, 1, 1, 1
    )
  end
  if breakdown.greenSpan > 0 then
    GameTooltip:AddDoubleLine(
      T("Green (50%%->0%%): %d - %d", breakdown.green, breakdown.gray - 1),
      T("%d pts (%d left)", breakdown.greenSpan, breakdown.greenLeft),
      0.25, 0.9, 0.35, 1, 1, 1
    )
  end
  GameTooltip:AddDoubleLine(T("Gray (0%):"), tostring(breakdown.gray) .. "+", 0.65, 0.65, 0.65, 0.65, 0.65, 0.65)
  GameTooltip:Show()
end

local function showCostTooltip(region, costSummary, recipeName, routeCmp, recipe)
  if not costSummary then return end
  if recipe then
    SPP.UI:BeginPreview(region, recipe, nil, "ANCHOR_TOP")
  else
    GameTooltip:SetOwner(region, "ANCHOR_TOP")
    GameTooltip:SetText(T("%s — Craft Cost", recipeName or T("Recipe")), 1, 1, 1)
  end
  local hasVendorLine = false
  for _, line in ipairs(costSummary.lines or {}) do
    local isVendor = line.provider and line.provider:find("Vendor", 1, true)
    if isVendor then hasVendorLine = true end
    local displayProv = isVendor and (SPP.Price and SPP.Price.FormatProviderName and SPP.Price:FormatProviderName(line.provider) or line.provider) or nil
    local left = string.format("%s x%d%s", line.name, line.quantity, displayProv and (" (" .. displayProv .. ")") or "")
    if line.lineCost then
      GameTooltip:AddDoubleLine(left, formatCoins(line.lineCost), 1, 1, 1, 1, 1, 1)
    else
      GameTooltip:AddDoubleLine(left, T("No price"), 1, 1, 1, 1, 0.25, 0.25)
    end
  end
  GameTooltip:AddLine(" ")
  if costSummary.craftCost then
    local activePct = SPP.Data and SPP.Data.GetVendorDiscountInfo and SPP.Data:GetVendorDiscountInfo() or 0
    local costLabel = (hasVendorLine and activePct > 0)
      and T("Craft Cost (-%d%%)", activePct) or T("Craft Cost")
    GameTooltip:AddDoubleLine(costLabel, formatCoins(costSummary.craftCost), 1, 0.82, 0, 1, 1, 1)
    if hasVendorLine and costSummary.recipe and SPP.Price and SPP.Price.GetRecipeCostWithDiscount then
      local labels, values, seen = {}, {}, {}
      for _, pct in ipairs({ 0, 10, 20 }) do
        if pct ~= activePct then
          local c = SPP.Price:GetRecipeCostWithDiscount(costSummary.recipe, costSummary.priceOptions, pct)
          if c and c ~= costSummary.craftCost and not seen[c] then
            seen[c] = true
            table.insert(labels, pct == 0 and "0%" or string.format("-%d%%", pct))
            table.insert(values, formatCoins(c))
          end
        end
      end
      if #labels > 0 then
        GameTooltip:AddDoubleLine(
          T("Craft Cost (%s)", table.concat(labels, " / ")),
          table.concat(values, " / "),
          0.8, 0.8, 0.8, 0.9, 0.9, 0.9
        )
      end
    end
  elseif costSummary.missingCount > 0 then
    GameTooltip:AddDoubleLine(T("Missing Prices"), T("%d reagent(s) — scan AH", costSummary.missingCount), 1, 0.45, 0.25, 1, 0.82, 0.2)
  end
  local details = costSummary.profitDetails
  if costSummary.profit and details then
    GameTooltip:AddDoubleLine(T("Auction Value"), formatCoins(details.grossRevenue), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(T("After 5% AH Cut"), formatCoins(details.netRevenue), 1, 0.82, 0, 1, 1, 1)
    local marginText = details.margin and string.format(" (%s%.0f%%)", costSummary.profit >= 0 and "+" or "", details.margin * 100) or ""
    local r, g, b = costSummary.profit >= 0 and 0.1 or 1, costSummary.profit >= 0 and 1 or 0.25, costSummary.profit >= 0 and 0.1 or 0.25
    GameTooltip:AddDoubleLine(T("Craft Profit"), formatSignedMoney(costSummary.profit) .. marginText, 1, 0.82, 0, r, g, b)
  end
  local de = costSummary.deSummary
  if de and de.eval then
    GameTooltip:AddLine(" ")
    if SPP.Disenchant and SPP.Disenchant.AppendTooltip then
      SPP.Disenchant:AppendTooltip(GameTooltip, de.outputItem)
    end
    if de.deProfit then
      local marginText = de.deMargin and string.format(" (%s%.0f%%)", de.deProfit >= 0 and "+" or "", de.deMargin * 100) or ""
      local r, g, b = de.deProfit >= 0 and 0.1 or 1, de.deProfit >= 0 and 1 or 0.25, de.deProfit >= 0 and 0.1 or 0.25
      GameTooltip:AddDoubleLine(T("DE Profit"), formatSignedMoney(de.deProfit) .. marginText, 0.72, 0.52, 1, r, g, b)
    end
  end
  if routeCmp and (routeCmp.costPerSkill or routeCmp.step) then
    GameTooltip:AddLine(" ")
    appendRouteComparisonLines(GameTooltip, routeCmp)
  end
  GameTooltip:Show()
end

function SPP.RecipeOverlay:GetOrCreatePanel(parent)
  self.panels = self.panels or {}
  if self.panels[parent] then return self.panels[parent] end

  local schematicForm = parent == ProfessionsFrame and parent.CraftingPage and parent.CraftingPage.SchematicForm or nil
  local host = schematicForm or parent
  local initialWidth = schematicForm
    and math.max(240, ((schematicForm.GetWidth and schematicForm:GetWidth()) or 320) - 24)
    or 334
  local barWidth = math.max(160, initialWidth - 24)

  local panel = CreateFrame("Frame", nil, host, BackdropTemplateMixin and "BackdropTemplate" or nil)
  panel:SetHeight(82)
  if schematicForm then
    panel:SetPoint("BOTTOMLEFT", schematicForm, "BOTTOMLEFT", 12, 8)
    panel:SetPoint("BOTTOMRIGHT", schematicForm, "BOTTOMRIGHT", -12, 8)
  else
    panel:SetWidth(initialWidth)
    panel:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 14, 2)
  end
  panel:SetClampedToScreen(true)
  panel:EnableMouse(true)
  panel:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 }
  })
  panel:SetBackdropColor(0.045, 0.052, 0.064, 0.96)
  panel:SetBackdropBorderColor(0.48, 0.41, 0.25, 0.95)
  local bg = panel:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", 4, -4)
  bg:SetPoint("BOTTOMRIGHT", -4, 4)
  bg:SetTexture("Interface\\Buttons\\WHITE8X8")
  if bg.SetGradient and CreateColor then
    pcall(bg.SetGradient, bg, "VERTICAL", CreateColor(0.042, 0.048, 0.058, 0.97), CreateColor(0.085, 0.095, 0.115, 0.97))
  else
    bg:SetVertexColor(0.055, 0.062, 0.075, 0.97)
  end
  local sectionDivider = panel:CreateTexture(nil, "ARTWORK")
  sectionDivider:SetPoint("TOPLEFT", 10, -41)
  sectionDivider:SetPoint("TOPRIGHT", -10, -41)
  sectionDivider:SetHeight(1)
  sectionDivider:SetTexture("Interface\\Buttons\\WHITE8X8")
  sectionDivider:SetVertexColor(0.44, 0.38, 0.23, 0.65)

  if panel.SetFrameLevel and host.GetFrameLevel then
    panel:SetFrameLevel(host:GetFrameLevel() + 15)
  end

  panel.barWidth = barWidth
  panel.schematicForm = schematicForm

  -- Top strip: breakpoint numbers (left) + live skill-up % (right)
  panel.breakpointsText = label(panel, "", "GameFontHighlightSmall")
  panel.breakpointsText:SetPoint("TOPLEFT", 12, -8)
  panel.breakpointsText:SetPoint("TOPRIGHT", -124, -8)
  panel.breakpointsText:SetJustifyH("LEFT")
  constrainLine(panel.breakpointsText, 14)

  panel.chanceText = label(panel, "", "GameFontHighlightSmall")
  panel.chanceText:SetPoint("TOPRIGHT", -12, -8)
  panel.chanceText:SetWidth(116)
  panel.chanceText:SetJustifyH("RIGHT")
  constrainLine(panel.chanceText, 14)

  -- Interactive 3-segment skill-up color bar
  local barFrame = CreateFrame("Frame", nil, panel)
  barFrame:SetHeight(12)
  barFrame:SetPoint("TOPLEFT", 12, -25)
  barFrame:SetPoint("TOPRIGHT", -12, -25)
  barFrame:EnableMouse(true)
  barFrame.track = barFrame:CreateTexture(nil, "BACKGROUND")
  barFrame.track:SetAllPoints()
  barFrame.track:SetTexture("Interface\\Buttons\\WHITE8X8")
  barFrame.track:SetVertexColor(0.18, 0.19, 0.18, 1)

  barFrame.orangeSeg = barFrame:CreateTexture(nil, "ARTWORK")
  barFrame.orangeSeg:SetHeight(10)
  barFrame.orangeSeg:SetPoint("LEFT", 1, 0)
  barFrame.orangeSeg:SetTexture("Interface\\Buttons\\WHITE8X8")
  barFrame.orangeSeg:SetVertexColor(1, 0.5, 0, 1)

  barFrame.yellowSeg = barFrame:CreateTexture(nil, "ARTWORK")
  barFrame.yellowSeg:SetHeight(10)
  barFrame.yellowSeg:SetTexture("Interface\\Buttons\\WHITE8X8")
  barFrame.yellowSeg:SetVertexColor(1, 0.9, 0.15, 1)

  barFrame.greenSeg = barFrame:CreateTexture(nil, "ARTWORK")
  barFrame.greenSeg:SetHeight(10)
  barFrame.greenSeg:SetTexture("Interface\\Buttons\\WHITE8X8")
  barFrame.greenSeg:SetVertexColor(0.25, 0.9, 0.35, 1)

  barFrame.markerShadow = barFrame:CreateTexture(nil, "OVERLAY")
  barFrame.markerShadow:SetSize(4, 16)
  barFrame.markerShadow:SetTexture("Interface\\Buttons\\WHITE8X8")
  barFrame.markerShadow:SetVertexColor(0, 0, 0, 0.85)

  barFrame.marker = barFrame:CreateTexture(nil, "OVERLAY")
  barFrame.marker:SetSize(2, 14)
  barFrame.marker:SetTexture("Interface\\Buttons\\WHITE8X8")
  barFrame.marker:SetVertexColor(1, 1, 1, 1)

  barFrame:SetScript("OnEnter", function(region)
    showBarTooltip(region, panel.breakdown, panel.recipeName, panel.routeComparison)
  end)
  barFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  barFrame:SetScript("OnSizeChanged", function()
    if panel.breakdown then SPP.RecipeOverlay:RenderBar(panel, panel.breakdown) end
  end)
  panel.barFrame = barFrame

  -- Bottom interactive cost & profit strip + one-click Search AH button
  local costFrame = CreateFrame("Frame", nil, panel)
  costFrame:SetHeight(34)
  costFrame:SetPoint("BOTTOMLEFT", 12, 6)
  costFrame:SetPoint("BOTTOMRIGHT", -12, 6)
  costFrame:EnableMouse(true)

  panel.costText = label(costFrame, "", "GameFontNormalSmall")
  panel.costText:SetPoint("TOPLEFT", 0, -3)
  panel.costText:SetPoint("TOPRIGHT", -102, -3)
  panel.costText:SetJustifyH("LEFT")
  constrainLine(panel.costText, 14)

  panel.profitText = label(costFrame, "", "GameFontDisableSmall")
  panel.profitText:SetPoint("BOTTOMLEFT", 0, 1)
  panel.profitText:SetPoint("BOTTOMRIGHT", 0, 1)
  panel.profitText:SetJustifyH("LEFT")
  constrainLine(panel.profitText, 14)

  costFrame:SetScript("OnEnter", function(region)
    showCostTooltip(region, panel.costSummary, panel.recipeName, panel.routeComparison, panel.recipe)
  end)
  costFrame:SetScript("OnLeave", function(owner) SPP.UI:HidePreview(owner) end)
  costFrame:SetScript("OnHide", function(owner) SPP.UI:HidePreview(owner) end)
  panel.costFrame = costFrame

  local searchBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  searchBtn:SetSize(98, 20)
  searchBtn:SetPoint("TOPRIGHT", costFrame, "TOPRIGHT", 0, 1)
  if searchBtn.SetFrameLevel and panel.GetFrameLevel then
    searchBtn:SetFrameLevel(panel:GetFrameLevel() + 5)
  end
  searchBtn:SetText(T("Search AH"))
  searchBtn:SetScript("OnClick", function()
    if SPP.VanillaScanner and SPP.VanillaScanner.SearchRecipeReagents then
      local _, msg = SPP.VanillaScanner:SearchRecipeReagents(panel.recipe, panel.selected)
      if msg then print("|cff75c94fCole:|r " .. msg) end
    end
  end)
  searchBtn:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:SetText(T("Search Reagents at Auction House"), 1, 1, 1)
    GameTooltip:AddLine(T("Searches all non-vendor reagents for this recipe in a single Auction House list."), 1, 0.82, 0, true)
    local ids = SPP.VanillaScanner and SPP.VanillaScanner.GetRecipeAuctionReagentIds
      and SPP.VanillaScanner:GetRecipeAuctionReagentIds(panel.recipe, panel.selected) or {}
    if #ids > 0 then
      GameTooltip:AddLine(" ")
      for _, id in ipairs(ids) do
        GameTooltip:AddLine(SPP.Data:GetItemName(id), 1, 1, 1)
      end
    end
    GameTooltip:Show()
  end)
  searchBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  panel.searchButton = searchBtn

  panel:Hide()
  self.panels[parent] = panel
  return panel
end

function SPP.RecipeOverlay:RenderBar(panel, breakdown)
  local bar = panel.barFrame
  local liveBarWidth = (bar.GetWidth and bar:GetWidth()) or 0
  if not liveBarWidth or liveBarWidth < 80 then
    local panelWidth = (panel.GetWidth and panel:GetWidth()) or 0
    if panelWidth >= 100 then
      liveBarWidth = panelWidth - 24
    elseif panel.schematicForm and panel.schematicForm.GetWidth then
      local sfWidth = panel.schematicForm:GetWidth() or 0
      if sfWidth >= 120 then liveBarWidth = sfWidth - 48 end
    end
  end
  if not liveBarWidth or liveBarWidth < 80 then liveBarWidth = panel.barWidth or 280 end
  panel.barWidth = liveBarWidth
  local innerWidth = math.max(40, liveBarWidth - 2)
  if not breakdown or breakdown.totalSpan <= 0 then
    bar.orangeSeg:Hide()
    bar.yellowSeg:Hide()
    bar.greenSeg:Hide()
    if bar.markerShadow then bar.markerShadow:Hide() end
    bar.marker:Hide()
    return
  end

  local cursor = 1
  local function placeSegment(tex, span)
    if span > 0 then
      local w = math.max(1, math.floor((span / breakdown.totalSpan) * innerWidth + 0.5))
      if cursor + w > innerWidth + 1 then w = math.max(1, innerWidth + 1 - cursor) end
      tex:ClearAllPoints()
      tex:SetPoint("LEFT", bar, "LEFT", cursor, 0)
      tex:SetWidth(w)
      tex:Show()
      cursor = cursor + w
    else
      tex:Hide()
    end
  end

  placeSegment(bar.orangeSeg, breakdown.orangeSpan)
  placeSegment(bar.yellowSeg, breakdown.yellowSpan)
  placeSegment(bar.greenSeg, breakdown.greenSpan)

  local markerX = 1 + math.floor(breakdown.markerRatio * (innerWidth - 2) + 0.5)
  if bar.markerShadow then
    bar.markerShadow:ClearAllPoints()
    bar.markerShadow:SetPoint("LEFT", bar, "LEFT", markerX - 1, 0)
    bar.markerShadow:Show()
  end
  bar.marker:ClearAllPoints()
  bar.marker:SetPoint("LEFT", bar, "LEFT", markerX, 0)
  bar.marker:Show()
end

function SPP.RecipeOverlay:Update(parent, mode)
  parent = parent or self.activeParent
  mode = mode or self.activeMode or "trade"
  if not parent then return false end
  self.activeParent = parent
  self.activeMode = mode

  if parent.IsShown and not parent:IsShown() then
    local existing = self.panels and self.panels[parent]
    if existing then existing:Hide() end
    return false
  end

  local recipe, selected, _, currentSkill = self:ResolveSelectedRecipe(mode)
  local panel = self:GetOrCreatePanel(parent)
  if not recipe and not selected then
    panel:Hide()
    return false
  end

  panel.recipe = recipe
  panel.selected = selected
  panel.recipeName = (recipe and SPP.Data:GetRecipeName(recipe)) or (selected and selected.name) or T("Recipe")
  if panel.searchButton then
    panel.searchButton:SetText(T("Search AH"))
    local ahReagents = SPP.VanillaScanner and SPP.VanillaScanner.GetRecipeAuctionReagentIds
      and SPP.VanillaScanner:GetRecipeAuctionReagentIds(recipe, selected) or {}
    panel.searchButton:SetEnabled(#ahReagents > 0)
    if panel.searchButton.SetAlpha then panel.searchButton:SetAlpha(#ahReagents > 0 and 1 or 0.45) end
  end
  local breakdown = recipe and SPP.Data:GetSkillupBreakdown(recipe, currentSkill) or nil
  -- Safety alignment: if the player already sees the recipe in their profession window below
  -- a stale static learn rank, shift the orange start down to currentSkill so it never shows Req./0%.
  if breakdown and breakdown.color == "locked" and selected and currentSkill and currentSkill < breakdown.yellow then
    local adjusted = {
      [SPP.R.LEARN] = currentSkill,
      [SPP.R.ORANGE] = currentSkill,
      [SPP.R.YELLOW] = breakdown.yellow,
      [SPP.R.GREEN] = breakdown.green,
      [SPP.R.GRAY] = breakdown.gray
    }
    breakdown = SPP.Data:GetSkillupBreakdown(adjusted, currentSkill)
  end
  panel.breakdown = breakdown
  panel.breakpointsText:SetText(self:FormatBreakpointsText(breakdown))
  panel.chanceText:SetText(self:FormatChanceText(breakdown))
  self:RenderBar(panel, breakdown)

  local costSummary = self:ComputeCostSummary(recipe, selected)
  panel.costSummary = costSummary
  local routeCmp = computeRouteComparison(recipe, breakdown, costSummary)
  panel.routeComparison = routeCmp
  if costSummary.craftCost then
    panel.costText:SetText(T("Craft cost: |cffffffff%s|r", formatCoins(costSummary.craftCost)))
  elseif costSummary.missingCount > 0 then
    panel.costText:SetText(T("Craft cost: |cffffd34e? (%d missing — scan AH)|r", costSummary.missingCount))
  else
    panel.costText:SetText(T("Craft cost: |cff999999n/a|r"))
  end

  local details = costSummary.profitDetails
  local de = costSummary.deSummary
  local useDeLine = de and de.deGross and de.deProfit and (not costSummary.profit or de.deProfit > costSummary.profit)
  if useDeLine then
    local color = de.deProfit >= 0 and "|cff19ff19" or "|cffff4040"
    local margin = de.deMargin and string.format(" (%s%.0f%%)", de.deProfit >= 0 and "+" or "", de.deMargin * 100) or ""
    panel.profitText:SetText(T("DE: |cffc896ff%s|r  |  Profit: %s%s%s|r",
      formatCoins(de.deGross), color, formatSignedMoney(de.deProfit), margin))
  elseif costSummary.profit and details then
    local color = costSummary.profit >= 0 and "|cff19ff19" or "|cffff4040"
    local margin = details.margin and string.format(" (%s%.0f%%)", costSummary.profit >= 0 and "+" or "", details.margin * 100) or ""
    panel.profitText:SetText(T("AH: |cffffffff%s|r  |  Profit: %s%s%s|r",
      formatCoins(details.grossRevenue), color, formatSignedMoney(costSummary.profit), margin))
  elseif de and de.deGross then
    panel.profitText:SetText(T("DE: |cffc896ff%s|r  (hover for drop chances)", formatCoins(de.deGross)))
  elseif routeCmp and routeCmp.inRoute and routeCmp.costPerSkill then
    panel.profitText:SetText(T("|cff40e659In route|r  •  +1 skill: |cffffffff%s|r", formatCoins(routeCmp.costPerSkill)))
  elseif routeCmp and not routeCmp.inRoute and routeCmp.routeCostPerSkill and routeCmp.costPerSkill and routeCmp.routeCostPerSkill < routeCmp.costPerSkill then
    panel.profitText:SetText(T("+1 skill: |cffffffff%s|r  •  |cffffd34eRoute: %s|r",
      formatCoins(routeCmp.costPerSkill), formatCoins(routeCmp.routeCostPerSkill)))
  elseif routeCmp and routeCmp.costPerSkill then
    panel.profitText:SetText(T("+1 skill: |cffffffff%s|r  (hover for details)", formatCoins(routeCmp.costPerSkill)))
  elseif recipe and recipe[SPP.R.OUTPUT] then
    panel.profitText:SetText(T("AH output price not cached (hover for reagent costs)"))
  else
    panel.profitText:SetText(T("Hover bar or cost for full breakdown"))
  end

  panel:Show()
  return true
end

function SPP.RecipeOverlay:ApplyLocale()
  for _, panel in pairs(self.panels or {}) do
    if panel.searchButton then panel.searchButton:SetText(T("Search AH")) end
  end
  if self.activeParent then self:Update(self.activeParent, self.activeMode) end
end

function SPP.RecipeOverlay:InstallHooks()
  if not hooksecurefunc then return end
  if ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
    and ProfessionsFrame.CraftingPage.SchematicForm.Init and not self.hookedSchematic then
    self.hookedSchematic = true
    hooksecurefunc(ProfessionsFrame.CraftingPage.SchematicForm, "Init", function()
      SPP.RecipeOverlay:Update(ProfessionsFrame, "trade")
    end)
  end
  if TradeSkillFrame_SetSelection and not self.hookedTradeSkill then
    self.hookedTradeSkill = true
    hooksecurefunc("TradeSkillFrame_SetSelection", function()
      SPP.RecipeOverlay:Update(ProfessionsFrame or TradeSkillFrame, "trade")
    end)
  end
  if CraftFrame_SetSelection and not self.hookedCraft then
    self.hookedCraft = true
    hooksecurefunc("CraftFrame_SetSelection", function()
      SPP.RecipeOverlay:Update(CraftFrame, "craft")
    end)
  end
end

function SPP.RecipeOverlay:Attach(parent, mode)
  if not parent then return false end
  self:InstallHooks()
  return self:Update(parent, mode)
end
