local ADDON_NAME = ...
local addon = CreateFrame("Frame")

local function T(key, ...)
  return SPP.T and SPP:T(key, ...) or (select("#", ...) > 0 and string.format(key, ...) or key)
end

local function safeRegisterEvent(frame, eventName)
  if frame and frame.RegisterEvent then
    pcall(frame.RegisterEvent, frame, eventName)
  end
end

safeRegisterEvent(addon, "ADDON_LOADED")
safeRegisterEvent(addon, "PLAYER_LOGIN")
safeRegisterEvent(addon, "TRADE_SKILL_SHOW")
safeRegisterEvent(addon, "TRADE_SKILL_UPDATE")
safeRegisterEvent(addon, "TRADE_SKILL_LIST_UPDATE")
safeRegisterEvent(addon, "TRADE_SKILL_DATA_SOURCE_CHANGED")
safeRegisterEvent(addon, "CRAFT_SHOW")
safeRegisterEvent(addon, "CRAFT_UPDATE")
safeRegisterEvent(addon, "SKILL_LINES_CHANGED")
safeRegisterEvent(addon, "MERCHANT_SHOW")
safeRegisterEvent(addon, "MERCHANT_UPDATE")
safeRegisterEvent(addon, "AUCTION_HOUSE_SHOW")
safeRegisterEvent(addon, "BAG_UPDATE_DELAYED")
safeRegisterEvent(addon, "TRAIT_CONFIG_UPDATED")
safeRegisterEvent(addon, "SPELLS_CHANGED")

local function currentTime()
  local serverTime = GetServerTime and GetServerTime() or nil
  if serverTime and serverTime > 0 then return serverTime end
  return time and time() or 0
end

local function npcIdFromGuid(guid)
  return guid and tonumber(guid:match("^[^-]+%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)")) or nil
end

local function scanVendorRecipeStock()
  local npcId = npcIdFromGuid(UnitGUID and UnitGUID("npc"))
  local recipes = npcId and SPP.Data:GetVendorRecipesForNpc(npcId) or {}
  if #recipes == 0 then return 0 end
  local merchantStock = {}
  for index = 1, GetMerchantNumItems and GetMerchantNumItems() or 0 do
    local link = GetMerchantItemLink and GetMerchantItemLink(index)
    local itemId = link and tonumber(link:match("item:(%d+)")) or nil
    if itemId then
      local _, _, _, _, available = GetMerchantItemInfo(index)
      merchantStock[itemId] = { available = available == nil or available == -1 or available > 0, quantity = available }
    end
  end
  ColeProfessionPlannerDB.vendorRecipeStock = ColeProfessionPlannerDB.vendorRecipeStock or {}
  local checkedAt, count = currentTime(), 0
  for _, recipe in ipairs(recipes) do
    local itemId = recipe[SPP.R.RECIPE_ITEM]
    if itemId then
      local stock = merchantStock[itemId]
      ColeProfessionPlannerDB.vendorRecipeStock[itemId] = {
        npcId = npcId,
        checkedAt = checkedAt,
        available = stock and stock.available or false,
        quantity = stock and stock.quantity or 0
      }
      count = count + 1
    end
  end
  return count
end

local function scheduleVendorRecipeScan()
  SPP.vendorScanGeneration = (SPP.vendorScanGeneration or 0) + 1
  local generation = SPP.vendorScanGeneration
  local function run()
    if generation ~= SPP.vendorScanGeneration then return end
    local count = scanVendorRecipeStock()
    if count > 0 and SPP.UI and SPP.UI.OnVendorRecipesUpdated then SPP.UI:OnVendorRecipesUpdated(count) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(0.15, run) else run() end
end

local function parseMoney(text)
  local normalized = text and text:lower():gsub("%s+", "") or ""
  if normalized == "" then return nil end
  local value = tonumber(normalized)
  if value then return value > 0 and math.floor(value * 10000 + 0.5) or nil end
  local gold = tonumber(normalized:match("(%d+%.?%d*)g")) or 0
  local silver = tonumber(normalized:match("(%d+%.?%d*)s")) or 0
  local copper = tonumber(normalized:match("(%d+%.?%d*)c")) or 0
  local total = gold * 10000 + silver * 100 + copper
  return total > 0 and math.floor(total + 0.5) or nil
end

local function slashCommand(message)
  local command, rest = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
  command = command:lower()
  if command == "price" then
    local itemId, priceText = rest:match("^(%d+)%s+(.+)$")
    local price = priceText and parseMoney(priceText)
    if not itemId or not price then
      print("|cff75c94fCole:|r /cole price <itemId> <gold or 12g34s56c>")
      return
    end
    local numericId = tonumber(itemId)
    ColeProfessionPlannerDB.manualPrices[numericId] = price
    SPP.Price:ClearCache()
    print("|cff75c94fCole:|r " .. SPP.Data:GetItemName(numericId) .. " = " .. SPP:FormatMoney(price))
  elseif command == "clearprice" then
    local itemId = tonumber(rest)
    if not itemId then
      print("|cff75c94fCole:|r /cole clearprice <itemId>")
      return
    end
    ColeProfessionPlannerDB.manualPrices[itemId] = nil
    SPP.Price:ClearCache()
    print("|cff75c94fCole:|r " .. T("cleared manual price for %s (%d)", SPP.Data:GetItemName(itemId), itemId))
  elseif command == "minimap" then
    SPP.Minimap:Show()
  elseif command == "lang" or command == "language" or command == "locale" then
    local _, resultMessage = SPP.Locale:SetLanguage(rest)
    print("|cff75c94fCole:|r " .. resultMessage)
  elseif command == "list" or command == "craftlist" then
    local action = rest:lower()
    if action == "clear" then
      local _, resultMessage = SPP.CraftList:Clear()
      print("|cff75c94fCole:|r " .. resultMessage)
    elseif action == "search" then
      local _, resultMessage = SPP.CraftList:OpenAtAuctionHouse()
      print("|cff75c94fCole:|r " .. resultMessage)
    else
      SPP.CraftList:OpenManager()
    end
  elseif command == "pricecheck" then
    local itemId = tonumber(rest)
    if not itemId then
      print("|cff75c94fCole:|r /cole pricecheck <itemId>")
      return
    end
    print("|cff75c94fCole:|r " .. SPP.Data:GetItemName(itemId) .. " (" .. itemId .. ")")
    for _, line in ipairs(SPP.Price:GetProviderDiagnostics(itemId)) do print("  " .. line) end
  elseif command == "phase" then
    local phaseArg = rest:lower()
    local phase = tonumber(phaseArg)
    if phaseArg == "auto" then
      ColeProfessionPlannerDB.phaseOverride = nil
    elseif phase and phase >= 1 and phase <= 6 and phase == math.floor(phase) then
      ColeProfessionPlannerDB.phaseOverride = phase
    else
      print("|cff75c94fCole:|r /cole phase <1-6|auto>")
      return
    end
    local info = SPP.Client:Detect()
    if SPP.UI.frame then
      SPP.UI.phase = info.phase
      if SPP.UI.phaseMenu then
        local phaseText = phaseArg == "auto" and T("Phase %d (auto)", info.phase) or T("Phase %d", info.phase)
        SPP.UI:SetDropdownSelection(SPP.UI.phaseMenu, info.phase, phaseText)
      end
      SPP.UI:Refresh()
    end
    print("|cff75c94fCole:|r " .. T("Phase %d", info.phase) .. " (" .. info.phaseBasis .. ")")
  elseif command == "fullscan" then
    local _, resultMessage = SPP.VanillaScanner:StartFullScan()
    print("|cff75c94fCole:|r " .. (resultMessage or T("Full AH scan started")))
  elseif command == "tooltips" then
    local nextState = not SPP.VanillaScanner:IsTooltipEnabled()
    ColeProfessionPlannerDB.showTooltipPrices = nextState
    print("|cff75c94fCole:|r " .. T(nextState and "AH item tooltip prices enabled." or "AH item tooltip prices disabled."))
  elseif command == "auctionator" then
    local nextState = SPP.Price:SetAuctionatorPricesEnabled(not SPP.Price:IsAuctionatorPricesEnabled())
    print("|cff75c94fCole:|r " .. T(nextState and "Auctionator price sync enabled." or "Auctionator price sync disabled (using built-in AH scan)."))
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if SPP.UI and SPP.UI.frame then
      if SPP.UI.useAuctionatorPrices then SPP.UI.useAuctionatorPrices:SetChecked(nextState) end
      SPP.UI.useAuctionatorPricesValue = nextState
      if SPP.UI.frame:IsShown() then
        if SPP.UI.mode == "planner" and SPP.UI.plan and not SPP.UI.plan.priceDiscovery then
          SPP.UI:BuildPlan()
        else
          SPP.UI:Refresh()
        end
      end
    end
  elseif command == "discount" then
    local val = rest:lower()
    if val == "auto" or val == "clear" then
      ColeProfessionPlannerDB.vendorDiscount = nil
      SPP.Price:ClearCache()
      local pct = SPP.Data:GetVendorDiscountInfo()
      print("|cff75c94fCole:|r " .. T("vendor discount set to auto (-%d%%).", pct))
    else
      local pct = tonumber(val)
      if pct and (pct == 0 or pct == 5 or pct == 10 or pct == 15 or pct == 20) then
        ColeProfessionPlannerDB.vendorDiscount = pct
        SPP.Price:ClearCache()
        print("|cff75c94fCole:|r " .. T("vendor discount set to -%d%%.", pct))
      else
        local active = SPP.Data:GetVendorDiscountInfo()
        print("|cff75c94fCole:|r " .. T("current vendor discount: -%d%%. Usage: /cole discount <auto|0|5|10|15|20>", active))
      end
    end
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if SPP.UI and SPP.UI.frame and SPP.UI.frame:IsShown() then SPP.UI:Refresh() end
  elseif command == "overtime" then
    local val = rest:lower()
    if val == "auto" or val == "clear" then
      ColeProfessionPlannerDB.workingOvertimeRank = nil
      if SPP.Data and SPP.Data.ClearOvertimeCache then SPP.Data:ClearOvertimeCache() end
      local pct, rank = SPP.Data:GetWorkingOvertimeInfo()
      print("|cff75c94fCole:|r " .. T("Working Overtime set to auto (%d/5, +%d%%).", rank, pct))
    else
      local num = tonumber(val)
      local rank = nil
      if num and num >= 0 and num <= 5 and num == math.floor(num) then
        rank = num
      elseif num and (num == 8 or num == 12 or num == 16 or num == 20) then
        rank = math.floor(num / 4)
      end
      if rank ~= nil then
        ColeProfessionPlannerDB.workingOvertimeRank = rank
        if SPP.Data and SPP.Data.ClearOvertimeCache then SPP.Data:ClearOvertimeCache() end
        print("|cff75c94fCole:|r " .. T("Working Overtime set to %d/5 (+%d%%).", rank, rank * 4))
      else
        local pct, activeRank = SPP.Data:GetWorkingOvertimeInfo()
        print("|cff75c94fCole:|r " .. T("current Working Overtime: %d/5 (+%d%%). Usage: /cole overtime <auto|0-5>", activeRank, pct))
      end
    end
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if SPP.UI and SPP.UI.frame then
      if SPP.UI.overtimeMenu and SPP.UI.getCurrentOvertimeLabel then
        local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.workingOvertimeRank
        SPP.UI:SetDropdownSelection(SPP.UI.overtimeMenu, saved ~= nil and saved or "auto", SPP.UI.getCurrentOvertimeLabel())
      end
      if SPP.UI.frame:IsShown() then
        if SPP.UI.mode == "planner" and SPP.UI.plan and not SPP.UI.plan.priceDiscovery then
          SPP.UI:BuildPlan()
        else
          SPP.UI:Refresh()
        end
      end
    end
  elseif command == "scan" then
    local action = rest:lower()
    if action == "stop" or action == "cancel" then
      local _, resultMessage = SPP.VanillaScanner:Cancel(T("stopped by user"))
      print("|cff75c94fCole:|r " .. resultMessage)
      return
    end
    SPP.UI:Create()
    local refreshPlan, buildMessage = SPP.UI:BuildFullRefreshPlan()
    if not refreshPlan then
      print("|cff75c94fCole:|r " .. (buildMessage or T("Unable to build scan list")))
      return
    end
    local scanPlan = SPP.Auctionator:GetRefreshPlan(refreshPlan)
    scanPlan.preferVanillaScanner = true
    local _, resultMessage = SPP.Auctionator:Search(scanPlan)
    print("|cff75c94fCole:|r " .. (resultMessage or T("Blizzard AH scan started")))
  elseif command == "guide" then
    local enabled = SPP.Companion:SetEnabled(not SPP.Companion:IsEnabled())
    print("|cff75c94fCole:|r " .. T(enabled and "docked profession guide enabled." or "docked profession guide hidden."))
  elseif command == "who" or command == "crafters" then
    local query = rest:lower()
    if query == "" then
      print("|cff75c94fCole:|r /cole who <recipe name or spellId>")
      return
    end
    local numericSpell = tonumber(query)
    local matches = 0
    for profession, recipes in pairs(SPP.Data.professions) do
      for _, recipe in ipairs(recipes) do
        local spellId = recipe[SPP.R.SPELL]
        local recipeName = SPP.Data:GetRecipeName(recipe)
        if (numericSpell and spellId == numericSpell)
          or recipe[SPP.R.NAME]:lower():find(query, 1, true)
          or recipeName:lower():find(query, 1, true) then
          local crafters = SPP.Client:GetCharactersKnowingRecipe(spellId)
          if #crafters > 0 then
            matches = matches + 1
            if matches <= 10 then
              local profLabel = SPP.Client:GetProfessionDisplayName(profession)
              print(string.format("|cff75c94fCole:|r %s (%s) -> %s",
                recipeName, profLabel, table.concat(crafters, ", ")))
            end
          end
        end
      end
    end
    if matches == 0 then
      print("|cff75c94fCole:|r " .. T("no recorded character knows a recipe matching '%s'.", rest))
    elseif matches > 10 then
      print("|cff75c94fCole:|r " .. T("...and %d more matching recipes.", matches - 10))
    end
  elseif command == "buy" then
    local ok, msg
    if SPP.CraftList:GetStats() > 0 then
      ok, msg = SPP.CraftList:OpenAtAuctionHouse()
    elseif SPP.RecipeOverlay and SPP.RecipeOverlay.ResolveSelectedRecipe then
      local recipe, selected = SPP.RecipeOverlay:ResolveSelectedRecipe(SPP.RecipeOverlay.activeMode or "trade")
      if recipe or selected then
        ok, msg = SPP.VanillaScanner:SearchRecipeReagents(recipe, selected)
      else
        ok, msg = false, T("Craft List is empty and no profession recipe is selected")
      end
    else
      ok, msg = false, T("Craft List is empty")
    end
    print("|cff75c94fCole:|r " .. (msg or T(ok and "Searching Auction House" or "Unable to search")))
  elseif command == "lf" then
    local text, err = SPP.CraftList:BuildLFMessage()
    if not text then
      print("|cff75c94fCole:|r " .. (err or T("Add recipes to Cole Craft List first")))
      return
    end
    SPP.CraftList:ShowCopyDialog(text)
    print("|cff75c94fCole:|r " .. text)
  elseif command == "fish" or command == "fishing" or command == "angler" then
    SPP.UI:Create()
    SPP.UI:SetMode("fishing")
    SPP.UI.frame:Show()
    if SPP.UI.frame.Raise then SPP.UI.frame:Raise() end
  elseif command == "fishbar" then
    if SPP.Fishing then
      local shown = SPP.Fishing:ToggleBar()
      print("|cff75c94fCole:|r " .. T(shown and "Fishing Bar shown." or "Fishing Bar hidden."))
    end
  elseif command == "fishswap" then
    if SPP.Fishing then
      local _, msg = SPP.Fishing:SwapGear()
      if msg then print("|cff75c94fCole:|r " .. msg) end
    end
  elseif command == "fishsound" then
    if SPP.Fishing then
      local _, msg = SPP.Fishing:ToggleSoundBoost()
      if msg then print("|cff75c94fCole:|r " .. msg) end
    end
  elseif command == "fishkey" then
    if SPP.Fishing then
      local arg = rest:lower()
      local _, msg
      if arg == "" then
        _, msg = SPP.Fishing:ToggleSpaceCast()
      elseif arg == "off" or arg == "disable" or arg == "0" then
        _, msg = SPP.Fishing:SetSpaceCast(false)
      elseif arg == "on" or arg == "space" then
        _, msg = SPP.Fishing:SetSpaceCast(true, "SPACE")
      else
        _, msg = SPP.Fishing:SetSpaceCast(true, rest:upper())
      end
      if msg then print("|cff75c94fCole:|r " .. msg) end
    end
  elseif command == "help" or command == "?" then
    print("|cff75c94f" .. T("Cole Profession Planner commands:") .. "|r")
    print(T("  /cole  - open or close the planner"))
    print(T("  /cole fish  - open the Fishing (Angler) hub"))
    print(T("  /cole fishbar | fishswap | fishsound | fishkey <space|key|off>  - Fishing bar, gear, sound, or cast key"))
    print(T("  /cole lang <auto|en|ru>  - switch interface language"))
    print(T("  /cole guide  - toggle docked profession mini-guide"))
    print(T("  /cole who <recipe>  - show which recorded characters can craft a recipe"))
    print(T("  /cole buy  - batch-search Craft List or selected recipe reagents at the AH"))
    print(T("  /cole lf  - build copyable LF crafter message from Cole Craft List"))
    print(T("  /cole fullscan  - scan the entire Auction House (no Auctionator needed)"))
    print(T("  /cole scan [stop]  - scan range prices via Blizzard AH (no Auctionator needed)"))
    print(T("  /cole tooltips  - toggle item & recipe tooltip prices"))
    print(T("  /cole auctionator  - toggle pulling AH prices from Auctionator"))
    print(T("  /cole discount <auto|0|5|10|15|20>  - set or auto-detect vendor discount"))
    print(T("  /cole overtime <auto|0-5>  - set or auto-detect Working Overtime rank (WoW Forever)"))
    print(T("  /cole list [search|clear]  - manage, search, or clear Cole Craft List"))
    print(T("  /cole phase <1-6|auto>  - override or restore content phase"))
    print(T("  /cole price <itemId> <12g34s56c>  - set manual unit price"))
    print(T("  /cole clearprice <itemId>  - clear manual unit price"))
    print(T("  /cole pricecheck <itemId>  - inspect Blizzard AH, Auctionator, and TSM prices"))
    print(T("  /cole minimap  - restore hidden minimap icon"))
  else
    SPP.UI:Toggle()
  end
end

local function isAddonLoaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
  return IsAddOnLoaded and IsAddOnLoaded(name) or false
end

local function positionProfessionButton(tradeSkillParent, closeButton)
  local control = SPP.professionButtons and SPP.professionButtons[tradeSkillParent]
  local toolbar = SPP.professionToolbars and SPP.professionToolbars[tradeSkillParent]
  if not control or not tradeSkillParent then return end
  local nineSliceLevel = tradeSkillParent.NineSlice and tradeSkillParent.NineSlice.GetFrameLevel
    and tradeSkillParent.NineSlice:GetFrameLevel() or 0
  local closeLevel = closeButton and closeButton.GetFrameLevel and closeButton:GetFrameLevel() or 0
  local parentLevel = tradeSkillParent.GetFrameLevel and tradeSkillParent:GetFrameLevel() or 1
  local elevatedLevel = math.max(parentLevel + 50, nineSliceLevel + 30, closeLevel + 10, 600)
  if toolbar then
    toolbar:ClearAllPoints()
    toolbar:SetPoint("BOTTOMRIGHT", tradeSkillParent, "TOPRIGHT", -4, 2)
    toolbar:SetFrameLevel(elevatedLevel)
    control:ClearAllPoints()
    control:SetPoint("RIGHT", toolbar, "RIGHT", -6, 0)
    control:SetFrameLevel(elevatedLevel + 2)
    local routeBtn = SPP.professionRouteButtons and SPP.professionRouteButtons[tradeSkillParent]
    if routeBtn then
      routeBtn:ClearAllPoints()
      routeBtn:SetPoint("RIGHT", control, "LEFT", -132, 0)
      routeBtn:SetFrameLevel(elevatedLevel + 2)
    end
  else
    control:ClearAllPoints()
    control:SetPoint("TOPRIGHT", tradeSkillParent, "TOPRIGHT", -58, -10)
    control:SetFrameLevel(elevatedLevel)
  end
end

function SPP:RefreshProfessionToolbars()
  for _, control in pairs(self.professionButtons or {}) do
    control:SetText(T("Planner"))
  end
  for _, routeBtn in pairs(self.professionRouteButtons or {}) do
    routeBtn:SetText(T("Plan Route"))
  end
end

local function addProfessionButton(tradeSkillParent, closeButton, mode)
  if not tradeSkillParent then return end
  SPP.professionButtons = SPP.professionButtons or {}
  SPP.professionToolbars = SPP.professionToolbars or {}
  SPP.professionRouteButtons = SPP.professionRouteButtons or {}
  if SPP.professionButtons[tradeSkillParent] then
    if SPP.professionRouteButtons[tradeSkillParent] then
      SPP.professionRouteButtons[tradeSkillParent].mode = mode or "trade"
    end
    positionProfessionButton(tradeSkillParent, closeButton)
    return
  end

  local toolbar = CreateFrame("Frame", nil, tradeSkillParent,
    BackdropTemplateMixin and "BackdropTemplate" or nil)
  toolbar:SetSize(344, 30)
  if toolbar.SetBackdrop then
    toolbar:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    toolbar:SetBackdropColor(0.07, 0.08, 0.11, 0.95)
    toolbar:SetBackdropBorderColor(0.45, 0.39, 0.24, 0.95)
  end
  local icon = toolbar:CreateTexture(nil, "ARTWORK")
  icon:SetSize(16, 16)
  icon:SetPoint("LEFT", toolbar, "LEFT", 8, 0)
  icon:SetTexture("Interface\\AddOns\\ColeProfessionPlanner\\Media\\ColeIcon.tga")
  SPP.professionToolbars[tradeSkillParent] = toolbar

  local control = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
  control:SetSize(92, 22)
  control:SetText(T("Planner"))
  control:SetScript("OnClick", function() SPP.UI:Toggle() end)
  control:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(T("Open Profession Planner"), 1, 1, 1)
    GameTooltip:AddLine(T("Opens the full leveling planner, recipe library, and shopping list."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  control:SetScript("OnLeave", function() GameTooltip:Hide() end)
  SPP.professionButtons[tradeSkillParent] = control

  local routeBtn = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
  routeBtn:SetSize(82, 22)
  routeBtn:SetText(T("Plan Route"))
  routeBtn.mode = mode or "trade"
  routeBtn:SetScript("OnClick", function(btn)
    local profession, _, rank, maxRank = SPP.Companion and SPP.Companion.DetectOpenProfession
      and SPP.Companion:DetectOpenProfession(btn.mode) or nil
    if SPP.UI and SPP.UI.CalculateRouteForProfession then
      SPP.UI:CalculateRouteForProfession(profession, rank, maxRank)
    end
  end)
  routeBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(T("Calculate Leveling Route"), 1, 1, 1)
    GameTooltip:AddLine(T("Calculates the cheapest leveling path for this profession from your current skill to max level."), 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  routeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  SPP.professionRouteButtons[tradeSkillParent] = routeBtn

  positionProfessionButton(tradeSkillParent, closeButton)
end

addon:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" and (name == ADDON_NAME or name == "ColeProfessionPlanner") then
    ColeProfessionPlannerDB = ColeProfessionPlannerDB or SolProfessionPlannerDB or {}
    ColeProfessionPlannerDB.manualPrices = ColeProfessionPlannerDB.manualPrices or {}
    ColeProfessionPlannerDB.volumePrices = ColeProfessionPlannerDB.volumePrices or {}
    ColeProfessionPlannerDB.vanillaPrices = ColeProfessionPlannerDB.vanillaPrices or {}
    ColeProfessionPlannerDB.fullScanPrices = ColeProfessionPlannerDB.fullScanPrices or {}
    ColeProfessionPlannerDB.savedPlans = ColeProfessionPlannerDB.savedPlans or {}
    ColeProfessionPlannerDB.characterRecipes = ColeProfessionPlannerDB.characterRecipes or {}
    ColeProfessionPlannerDB.vendorRecipeStock = ColeProfessionPlannerDB.vendorRecipeStock or {}
    ColeProfessionPlannerDB.craftShopping = ColeProfessionPlannerDB.craftShopping or {}
    SPP.CraftList:Initialize()
    ColeProfessionPlannerDB.routeMode = ColeProfessionPlannerDB.routeMode == "fast" and "fast" or "economy"
    ColeProfessionPlannerDB.includeVendorRecipes = ColeProfessionPlannerDB.includeVendorRecipes == true
    ColeProfessionPlannerDB.skipUnavailableProgression = ColeProfessionPlannerDB.skipUnavailableProgression == true
    SPP.Data:Finalize()
    SPP.Client:Detect()
    SLASH_COLEPROFESSIONPLANNER1 = "/cole"
    SLASH_COLEPROFESSIONPLANNER2 = "/cpp"
    SLASH_COLEPROFESSIONPLANNER3 = "/spp"
    SlashCmdList.COLEPROFESSIONPLANNER = slashCommand
    if IsLoggedIn and IsLoggedIn() then
      SPP.Minimap:Create()
      if SPP.VanillaScanner and SPP.VanillaScanner.InstallTooltipHooks then
        SPP.VanillaScanner:InstallTooltipHooks()
      end
      if SPP.VanillaScanner and SPP.VanillaScanner.InstallPassiveListener then
        SPP.VanillaScanner:InstallPassiveListener()
      end
      if SPP.Auctionator and SPP.Auctionator.RegisterPriceUpdateEvents then
        SPP.Auctionator:RegisterPriceUpdateEvents()
      end
      if SPP.Fishing and SPP.Fishing.Initialize then
        SPP.Fishing:Initialize()
      end
    end
  elseif event == "PLAYER_LOGIN" then
    SPP.Minimap:Create()
    if SPP.VanillaScanner and SPP.VanillaScanner.InstallTooltipHooks then
      SPP.VanillaScanner:InstallTooltipHooks()
    end
    if SPP.VanillaScanner and SPP.VanillaScanner.InstallPassiveListener then
      SPP.VanillaScanner:InstallPassiveListener()
    end
    if SPP.Auctionator and SPP.Auctionator.RegisterPriceUpdateEvents then
      SPP.Auctionator:RegisterPriceUpdateEvents()
    end
    if SPP.Fishing and SPP.Fishing.Initialize then
      SPP.Fishing:Initialize()
    end
    SPP.CraftList:UpdateButtons()
    SPP.Client:RecordCharacterProfessions()
    if C_Timer and C_Timer.After then
      C_Timer.After(1, function()
        SPP.Minimap:RefreshPosition()
        SPP.Client:RecordCharacterProfessions()
      end)
    end
  elseif event == "TRADE_SKILL_SHOW" then
    SPP.UI:CacheTradeSkillIcons()
    SPP.UI:TrySelectPendingRecipe("trade")
    local parent = ProfessionsFrame or TradeSkillFrame
    local closeButton = TradeSkillFrameCloseButton or parent and parent.CloseButton
    addProfessionButton(parent, closeButton, "trade")
    SPP.CraftList:AttachProfessionButton(parent, "trade")
    if SPP.Companion then SPP.Companion:Attach(parent, "trade") end
    if SPP.RecipeOverlay then SPP.RecipeOverlay:Attach(parent, "trade") end
    if C_Timer and C_Timer.After then
      C_Timer.After(0, function()
        positionProfessionButton(parent, closeButton)
        SPP.CraftList:PositionProfessionButton(parent, "trade")
        if SPP.Companion then SPP.Companion:Attach(parent, "trade") end
        if SPP.RecipeOverlay then SPP.RecipeOverlay:Attach(parent, "trade") end
        SPP.UI:TrySelectPendingRecipe("trade")
      end)
    end
  elseif event == "CRAFT_SHOW" then
    SPP.UI:CacheTradeSkillIcons()
    SPP.UI:TrySelectPendingRecipe("craft")
    local parent = CraftFrame
    local closeButton = CraftFrameCloseButton or parent and parent.CloseButton
    addProfessionButton(parent, closeButton, "craft")
    SPP.CraftList:AttachProfessionButton(parent, "craft")
    if SPP.Companion then SPP.Companion:Attach(parent, "craft") end
    if SPP.RecipeOverlay then SPP.RecipeOverlay:Attach(parent, "craft") end
    if C_Timer and C_Timer.After then
      C_Timer.After(0, function()
        positionProfessionButton(parent, closeButton)
        SPP.CraftList:PositionProfessionButton(parent, "craft")
        if SPP.Companion then SPP.Companion:Attach(parent, "craft") end
        if SPP.RecipeOverlay then SPP.RecipeOverlay:Attach(parent, "craft") end
        SPP.UI:TrySelectPendingRecipe("craft")
      end)
    end
  elseif (event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED")
    and (ProfessionsFrame or TradeSkillFrame) then
    SPP.UI:CacheTradeSkillIcons()
    SPP.UI:TrySelectPendingRecipe("trade")
    SPP.CraftList:AttachProfessionButton(ProfessionsFrame or TradeSkillFrame, "trade")
    SPP.CraftList:UpdateManager()
    if SPP.Companion then SPP.Companion:Update() end
    if SPP.RecipeOverlay then SPP.RecipeOverlay:Update(ProfessionsFrame or TradeSkillFrame, "trade") end
  elseif event == "CRAFT_UPDATE" and CraftFrame then
    SPP.UI:CacheTradeSkillIcons()
    SPP.UI:TrySelectPendingRecipe("craft")
    SPP.CraftList:AttachProfessionButton(CraftFrame, "craft")
    SPP.CraftList:UpdateManager()
    if SPP.Companion then SPP.Companion:Update() end
    if SPP.RecipeOverlay then SPP.RecipeOverlay:Update(CraftFrame, "craft") end
  elseif event == "SKILL_LINES_CHANGED" then
    SPP.Client:RecordCharacterProfessions()
    if SPP.UI.frame then
      SPP.UI:SyncProfessionSkill(SPP.UI.plan == nil)
      SPP.UI:Refresh()
    end
    if SPP.Companion then SPP.Companion:Update() end
    if SPP.RecipeOverlay then SPP.RecipeOverlay:Update() end
  elseif event == "BAG_UPDATE_DELAYED" then
    if SPP.Companion then SPP.Companion:Update() end
    if SPP.UI and SPP.UI.OnBagsUpdated then SPP.UI:OnBagsUpdated() end
  elseif event == "TRAIT_CONFIG_UPDATED" or event == "SPELLS_CHANGED" then
    if SPP.Data and SPP.Data.ClearOvertimeCache then SPP.Data:ClearOvertimeCache() end
    if SPP.UI and SPP.UI.overtimeMenu and SPP.UI.getCurrentOvertimeLabel then
      local saved = ColeProfessionPlannerDB and ColeProfessionPlannerDB.workingOvertimeRank
      SPP.UI:SetDropdownSelection(SPP.UI.overtimeMenu, saved ~= nil and saved or "auto", SPP.UI.getCurrentOvertimeLabel())
    end
    if SPP.RecipeOverlay and SPP.RecipeOverlay.Update then SPP.RecipeOverlay:Update() end
    if SPP.Companion then SPP.Companion:Update() end
  elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
    scheduleVendorRecipeScan()
  elseif event == "AUCTION_HOUSE_SHOW" then
    if C_Timer and C_Timer.After then
      C_Timer.After(0, function() SPP.CraftList:AttachAuctionButton() end)
    else
      SPP.CraftList:AttachAuctionButton()
    end
  end
end)
