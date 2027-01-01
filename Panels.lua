local ADDON_NAME, NS = ...
local Flow = NS.Flow
local DB = NS.DB
local L = NS.L
local GetCurrentCharacterKey = NS.GetCurrentCharacterKey
local IsForbiddenFrame = NS.IsForbiddenFrame
local SafeIsShown = NS.SafeIsShown
local EnsureOverlapHooks = NS.EnsureOverlapHooks
local IsDragonRank = NS.IsDragonRank
local IsNpcHostileToPlayer = NS.IsNpcHostileToPlayer
local ELITE_PORTRAIT_SIZE = NS.ELITE_PORTRAIT_SIZE
local GetEliteRankColorHex = NS.GetEliteRankColorHex
local ApplyStaticMobPortrait = NS.ApplyStaticMobPortrait
local CreatePortraitLevelBadge = NS.CreatePortraitLevelBadge
local UpdatePortraitLevelBadge = NS.UpdatePortraitLevelBadge
local ShowEliteMobDBTooltip = NS.ShowEliteMobDBTooltip
local characterLayoutInitialized = NS.characterLayoutInitialized

-- ============================================================================
-- Settings, Minimap & Events
-- ============================================================================

local function GetEliteMobFilterZone(frame)
  local mapID = frame and frame.followMapID
  if mapID then
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    local areaID = DB:GetAreaID(mapID)
    return (areaID and areaID > 0) and areaID or nil, mapID, info and info.name
  end
  local selectedAreaID = frame and tonumber(frame.selectedZoneAreaID) or 0
  if selectedAreaID > 0 then
    return selectedAreaID, DB:GetUiMapID(selectedAreaID), DB:GetZoneDisplayName(selectedAreaID, DB:GetUiMapID(selectedAreaID))
  end
  local rawUiMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local zHierarchy = DB:ResolveZoneHierarchy(rawUiMapID)
  local areaID = (zHierarchy and zHierarchy.zoneAreaID) or (rawUiMapID and DB:GetAreaID(rawUiMapID))
  local uiMapID = (zHierarchy and zHierarchy.zoneUiMapID) or rawUiMapID
  local zoneName = (zHierarchy and zHierarchy.displayZoneName) or L.CURRENT_ZONE
  return areaID, uiMapID, zoneName
end

local function IsNpcInZone(npcID, targetAreaID, targetUiMapID)
  if not targetAreaID and not targetUiMapID then return true end
  local spawns = DB:GetNpcSpawns(npcID)
  if type(spawns) ~= "table" then return false end
  for zoneID, coords in pairs(spawns) do
    if type(coords) == "table" and #coords > 0 then
      local numericZoneID = tonumber(zoneID) or zoneID
      if not (type(numericZoneID) == "number" and DB:IsDungeonArea(numericZoneID)) then
        local spawnMapID = (type(numericZoneID) == "number" and DB:GetUiMapID(numericZoneID)) or numericZoneID
        local spawnAreaID = (type(numericZoneID) == "number" and DB:GetAreaID(numericZoneID)) or numericZoneID
        if (targetAreaID and (numericZoneID == targetAreaID or spawnAreaID == targetAreaID))
          or (targetUiMapID and (numericZoneID == targetUiMapID or spawnMapID == targetUiMapID)) then
          for _, point in ipairs(coords) do
            if type(point) == "table" then
              local x, y = point[1], point[2]
              if type(x) == "number" and type(y) == "number" and x > 0 and y > 0 and x <= 100 and y <= 100 then
                return true
              end
            end
          end
        end
      end
    end
  end
  return false
end

-- Show only this mob in the table and on the map; nil shows everyone again
function Flow:SetEliteMobFilter(npcID)
  self.focusedEliteMobNpcID = npcID
  if self.eliteMobFrame then
    self.eliteMobFrame.page = 1
    if self.eliteMobFrame:IsShown() then self:RenderEliteMobTable() end
  end
  self:UpdateEliteMobMarkers()
end

local function ShownWorldMapID()
  if not WorldMapFrame or IsForbiddenFrame(WorldMapFrame) or not SafeIsShown(WorldMapFrame) then return nil end
  local ok, mapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
  return ok and mapID or nil
end

-- Opening from the map: the table then lists whatever zone the map shows
function Flow:ShowEliteMobTable()
  if self.eliteMobFrame and self.eliteMobFrame:IsShown() then return end
  self:ToggleEliteMobTable()
  local frame = self.eliteMobFrame
  frame.followMapID = ShownWorldMapID()
  frame.selectedZoneAreaID = 0
  frame.page = 1
  self:RenderEliteMobTable()
end

function Flow:SyncEliteTableZone()
  local mapID = ShownWorldMapID()
  if not mapID or mapID == self.lastEliteMapID then return end
  local zoneChanged = self.lastEliteMapID ~= nil
  self.lastEliteMapID = mapID

  local frame = self.eliteMobFrame
  if frame and frame.followMapID then
    frame.followMapID = mapID
    frame.page = 1
  end
  -- Browsing to another zone drops the one-mob filter and the name search;
  -- not when the map moved only to show the mob just picked in the table
  if zoneChanged and not self.focusingEliteMob then
    self.focusedEliteMobNpcID = nil
    if frame and frame.searchBox then
      frame.searchBox:SetText("")
      frame.searchBox:ClearFocus()
      frame.page = 1
    end
  end
  if frame and frame:IsShown() then self:RenderEliteMobTable() end
end

function Flow:FocusEliteMobOnMap(npcID)
  if type(npcID) ~= "number" then return end
  local tableWasShown = self.eliteMobFrame and self.eliteMobFrame:IsShown()
  self:SetEliteMobFilter(npcID)

  local targetMapID = nil
  local spawns = DB:GetNpcSpawns(npcID)
  local preferredAreaID, preferredMapID = GetEliteMobFilterZone(self.eliteMobFrame)
  if type(spawns) == "table" then
    for zoneID, coords in pairs(spawns) do
      if type(coords) == "table" and #coords > 0 then
        local numericZoneID = tonumber(zoneID) or zoneID
        local spawnMapID = (type(numericZoneID) == "number" and DB:GetUiMapID(numericZoneID)) or numericZoneID
        local spawnAreaID = (type(numericZoneID) == "number" and DB:GetAreaID(numericZoneID)) or numericZoneID
        if not targetMapID and type(spawnMapID) == "number" then
          targetMapID = spawnMapID
        end
        if (preferredAreaID and (numericZoneID == preferredAreaID or spawnAreaID == preferredAreaID))
          or (preferredMapID and (numericZoneID == preferredMapID or spawnMapID == preferredMapID)) then
          if type(spawnMapID) == "number" then
            targetMapID = spawnMapID
          end
          break
        end
      end
    end
  end
  if not targetMapID then
    targetMapID = preferredMapID
  end
  self.focusingEliteMob = true
  if ToggleWorldMap and not SafeIsShown(WorldMapFrame) then
    pcall(ToggleWorldMap)
  elseif WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.Show then
    pcall(WorldMapFrame.Show, WorldMapFrame)
  end
  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.SetMapID and NS.CanShowMap(targetMapID) then
    local mapInfo = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(targetMapID)
    if mapInfo then
      pcall(WorldMapFrame.SetMapID, WorldMapFrame, targetMapID)
    end
  end
  self:SyncEliteTableZone()
  self.focusingEliteMob = false
  -- opening the map may have closed the table together with other "Esc" windows
  if tableWasShown then self.eliteMobFrame:Show() end
  self:UpdateEliteMobMarkers()
end

-- A portrait can only be drawn once the client has the creature's data. A tooltip
-- for a creature link makes it ask the server.
local portraitScanTooltip
local portraitLoadToken = 0

local function RequestCreatureData(npcID)
  if not portraitScanTooltip then
    portraitScanTooltip = CreateFrame("GameTooltip", "TheFlowPortraitScanTooltip", nil, "GameTooltipTemplate")
  end
  portraitScanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
  pcall(portraitScanTooltip.SetHyperlink, portraitScanTooltip,
    string.format("unit:Creature-0-0-0-0-%d-0000000000", npcID))
  portraitScanTooltip:Hide()
end

-- Loads the portraits of the elite mobs of the zone the character is in.
function Flow:PreloadElitePortraits()
  if not (C_Timer and C_Timer.After) then return end
  local areaID, uiMapID = GetEliteMobFilterZone({ selectedZoneAreaID = 0 })
  if not areaID and not uiMapID then return end
  local ids = {}
  for npcID, record in pairs(TheFlowDB.eliteMobCatalog or {}) do
    if type(npcID) == "number" and type(record) == "table"
      and IsDragonRank(record.rank or DB:GetNpcRank(npcID)) and IsNpcInZone(npcID, areaID, uiMapID) then
      ids[#ids + 1] = npcID
    end
  end
  portraitLoadToken = portraitLoadToken + 1
  local token = portraitLoadToken

  local function reload()
    if token ~= portraitLoadToken then return end
    NS.portraitGeneration = NS.portraitGeneration + 1
    if Flow.eliteMobFrame and Flow.eliteMobFrame:IsShown() then
      Flow:RenderEliteMobTable()
    end
  end

  local nextIndex = 1
  local function requestBatch()
    if token ~= portraitLoadToken then return end
    for i = nextIndex, math.min(nextIndex + 9, #ids) do
      RequestCreatureData(ids[i])
    end
    nextIndex = nextIndex + 10
    if nextIndex <= #ids then
      C_Timer.After(0.2, requestBatch)
    else
      -- The server answers with a delay; a second pass catches slow answers.
      C_Timer.After(1, reload)
      C_Timer.After(5, reload)
    end
  end
  requestBatch()
end

-- Lower case including Cyrillic, which string.lower leaves alone
local function FoldCase(text)
  return (text:lower():gsub("\208([\129\144-\175])", function(c)
    local b = c:byte()
    if b == 129 then return "\209\145" end
    if b < 160 then return "\208" .. string.char(b + 32) end
    return "\209" .. string.char(b - 32)
  end))
end

function Flow:RenderEliteMobTable()
  local frame = self.eliteMobFrame
  if not frame then return end

  local showKilled = (TheFlowDB.showKilledEliteMobs ~= false)
  local showUnkilled = (TheFlowDB.showUnkilledEliteMobs ~= false)

  if frame.killedFilterBtn then
    frame.killedFilterBtn:SetText(showKilled and ("|cff9ca3af" .. L.ELITE_MOBS_HIDE_KILLED .. "|r") or ("|cff35e06f" .. L.ELITE_MOBS_SHOW_KILLED .. "|r"))
  end
  if frame.unkilledFilterBtn then
    frame.unkilledFilterBtn:SetText(showUnkilled and ("|cffff5555" .. L.ELITE_MOBS_HIDE_UNKILLED .. "|r") or ("|cff35e06f" .. L.ELITE_MOBS_SHOW_UNKILLED .. "|r"))
  end

  local targetAreaID, targetUiMapID, zoneName = GetEliteMobFilterZone(frame)
  if frame.zoneDropdown and UIDropDownMenu_SetText then
    local selectedAreaID = tonumber(frame.selectedZoneAreaID) or 0
    if selectedAreaID > 0 or frame.followMapID then
      UIDropDownMenu_SetText(frame.zoneDropdown, zoneName or L.CURRENT_ZONE)
    else
      UIDropDownMenu_SetText(frame.zoneDropdown, L.CURRENT_ZONE)
    end
  end

  local search = FoldCase(strtrim(frame.searchBox and frame.searchBox:GetText() or ""))
  local mobs = {}
  for npcID, record in pairs(TheFlowDB.eliteMobCatalog or {}) do
    if type(npcID) == "number" and type(record) == "table" then
      local rank = record.rank
      if not IsDragonRank(rank) then
        rank = DB:GetNpcRank(npcID)
        if IsDragonRank(rank) then
          record.rank = rank
        end
      end
      local isKilled = (record.killed == true)
      local passesFilter = (isKilled and showKilled) or ((not isKilled) and showUnkilled)
      local focused = self.focusedEliteMobNpcID
      local listed
      if focused then
        listed = (npcID == focused)
      elseif search ~= "" then
        -- a name search looks through every zone
        local name = record.name or DB:GetNpcName(npcID)
        listed = passesFilter and name ~= nil and FoldCase(name):find(search, 1, true) ~= nil
      else
        listed = passesFilter and IsNpcInZone(npcID, targetAreaID, targetUiMapID)
      end
      if IsDragonRank(rank) and IsNpcHostileToPlayer(npcID) and listed then
        local npcInfo = DB:GetNpcInfo(npcID)
        mobs[#mobs + 1] = {
          npcID = npcID,
          name = record.name or DB:GetNpcName(npcID),
          killed = isKilled,
          rank = rank,
          minLevel = (npcInfo and npcInfo.minLevel) or 0,
        }
      end
    end
  end
  table.sort(mobs, function(a, b)
    if a.minLevel == b.minLevel then
      if a.name == b.name then return a.npcID < b.npcID end
      return a.name < b.name
    end
    return a.minLevel < b.minLevel
  end)

  local pageSize = 10
  local pageCount = math.max(1, math.ceil(#mobs / pageSize))
  frame.page = math.max(1, math.min(frame.page or 1, pageCount))
  frame.pageText:SetText(string.format(L.ELITE_MOBS_PAGE, frame.page, pageCount))
  frame.prevButton:SetEnabled(frame.page > 1)
  frame.nextButton:SetEnabled(frame.page < pageCount)
  for i, row in ipairs(frame.rows) do
    local mob = mobs[(frame.page - 1) * pageSize + i]
    if mob then
      row.npcID = mob.npcID
      ApplyStaticMobPortrait(row.portrait, mob.npcID)
      UpdatePortraitLevelBadge(row.levelBadge, DB:GetNpcInfo(mob.npcID), mob.rank)
      local nameColor = GetEliteRankColorHex(mob.rank)
      row.level:SetText(mob.minLevel > 0 and (nameColor .. tostring(mob.minLevel) .. "|r") or "")
      row.name:SetText(string.format("%s%s|r", nameColor, mob.name))
      row.status:SetText(mob.killed and ("|cff9ca3af" .. L.ELITE_MOBS_KILLED .. "|r")
        or ("|cffff5555" .. L.ELITE_MOBS_NOT_KILLED .. "|r"))
      row.action:SetText(mob.killed and L.ELITE_MOBS_MARK_NOT_KILLED or L.ELITE_MOBS_MARK_KILLED)
      row:Show()
    else
      row.npcID = nil
      row:Hide()
    end
  end
  frame.emptyText:SetShown(#mobs == 0)
end

function Flow:ToggleEliteMobTable()
  if not self.eliteMobFrame then
    local frame = CreateFrame("Frame", "TheFlowEliteMobFrame", UIParent, "BackdropTemplate")
    frame:SetSize(510, 582)
    frame:SetPoint("CENTER")
    NS.SetWindowStrata(frame, "FULLSCREEN_DIALOG", true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then
      frame:SetBackdrop(NS.BACKDROP)
      frame:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
      frame:SetBackdropBorderColor(unpack(NS.BORDER))
    end
    frame:Hide()
    NS.CloseOnEscape("TheFlowEliteMobFrame")
    frame.selectedZoneAreaID = 0

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("|cffffd100" .. L.ELITE_MOBS_TITLE .. "|r")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)

    local zoneLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    zoneLabel:SetPoint("TOPLEFT", 14, -40)
    zoneLabel:SetText(L.ZONE_LABEL)

    local levelHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    levelHeader:SetPoint("TOPLEFT", 68, -88)
    levelHeader:SetText("|cff9ca3af" .. (L.ELITE_MOBS_LEVEL or "Lvl") .. "|r")

    local nameHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameHeader:SetPoint("TOPLEFT", 118, -88)
    nameHeader:SetText("|cff9ca3af" .. (L.ELITE_MOBS_NAME or "Name") .. "|r")

    local zoneDropdown = CreateFrame("Frame", "TheFlowEliteMobZoneDropdown", frame, "UIDropDownMenuTemplate")
    zoneDropdown:SetPoint("LEFT", zoneLabel, "RIGHT", 0, -2)
    UIDropDownMenu_SetWidth(zoneDropdown, 150)
    UIDropDownMenu_SetText(zoneDropdown, L.CURRENT_ZONE)
    frame.zoneDropdown = zoneDropdown
    UIDropDownMenu_Initialize(zoneDropdown, function(_, level)
      if level ~= 1 then return end
      local info = UIDropDownMenu_CreateInfo()
      info.text = L.CURRENT_ZONE
      info.checked = not frame.followMapID and (tonumber(frame.selectedZoneAreaID) or 0) <= 0
      info.func = function()
        frame.selectedZoneAreaID = 0
        frame.followMapID = nil
        frame.page = 1
        Flow.focusedEliteMobNpcID = nil
        Flow:RenderEliteMobTable()
        Flow:UpdateEliteMobMarkers()
      end
      UIDropDownMenu_AddButton(info, level)

      for _, zone in ipairs(DB:GetAvailableZones()) do
        local areaID = zone.areaID
        info = UIDropDownMenu_CreateInfo()
        info.text = zone.name
        info.checked = tonumber(frame.selectedZoneAreaID) == areaID
        info.func = function()
          frame.selectedZoneAreaID = areaID
          frame.followMapID = nil
          frame.page = 1
          Flow.focusedEliteMobNpcID = nil
          Flow:RenderEliteMobTable()
          Flow:UpdateEliteMobMarkers()
        end
        UIDropDownMenu_AddButton(info, level)
      end
    end)

    local searchLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchLabel:SetPoint("TOPLEFT", 14, -66)
    searchLabel:SetText(L.ELITE_MOBS_SEARCH)

    local searchBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    searchBox:SetSize(240, 20)
    searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 12, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnEscapePressed", searchBox.ClearFocus)
    searchBox:SetScript("OnEnterPressed", searchBox.ClearFocus)
    searchBox:SetScript("OnTextChanged", function(_, userInput)
      if not userInput then return end
      frame.page = 1
      -- typing replaces the one-mob filter
      if Flow.focusedEliteMobNpcID then
        Flow:SetEliteMobFilter(nil)
      else
        Flow:RenderEliteMobTable()
      end
    end)
    frame.searchBox = searchBox

    local unkilledFilterBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    unkilledFilterBtn:SetSize(102, 22)
    unkilledFilterBtn:SetPoint("TOPRIGHT", -14, -36)
    unkilledFilterBtn:SetScript("OnClick", function()
      TheFlowDB.showUnkilledEliteMobs = not (TheFlowDB.showUnkilledEliteMobs ~= false)
      frame.page = 1
      Flow.focusedEliteMobNpcID = nil
      Flow:RenderEliteMobTable()
      Flow:UpdateEliteMobMarkers()
    end)
    frame.unkilledFilterBtn = unkilledFilterBtn

    local killedFilterBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    killedFilterBtn:SetSize(96, 22)
    killedFilterBtn:SetPoint("RIGHT", unkilledFilterBtn, "LEFT", -6, 0)
    killedFilterBtn:SetScript("OnClick", function()
      TheFlowDB.showKilledEliteMobs = not (TheFlowDB.showKilledEliteMobs ~= false)
      frame.page = 1
      Flow.focusedEliteMobNpcID = nil
      Flow:RenderEliteMobTable()
      Flow:UpdateEliteMobMarkers()
    end)
    frame.killedFilterBtn = killedFilterBtn

    frame.rows = {}
    for i = 1, 10 do
      local row = CreateFrame("Frame", nil, frame)
      row:SetPoint("TOPLEFT", 14, -98 - (i - 1) * 44)
      row:SetSize(482, 42)

      local portraitBg = row:CreateTexture(nil, "BACKGROUND")
      portraitBg:SetSize(ELITE_PORTRAIT_SIZE, ELITE_PORTRAIT_SIZE)
      portraitBg:SetPoint("LEFT", 2, 0)
      portraitBg:SetColorTexture(0.12, 0.14, 0.18, 0.9)

      local portrait = CreateFrame("PlayerModel", nil, row)
      portrait:SetSize(ELITE_PORTRAIT_SIZE, ELITE_PORTRAIT_SIZE)
      portrait:SetPoint("LEFT", 2, 0)
      row.portrait = portrait
      row.levelBadge = CreatePortraitLevelBadge(row, portrait)

      row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.level:SetPoint("LEFT", portrait, "RIGHT", 10, 0)
      row.level:SetWidth(40)
      row.level:SetJustifyH("LEFT")

      row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.name:SetPoint("LEFT", row.level, "RIGHT", 10, 0)
      row.name:SetWidth(198)
      row.name:SetJustifyH("LEFT")

      local selectBtn = CreateFrame("Button", nil, row)
      selectBtn:SetPoint("TOPLEFT", 0, 0)
      selectBtn:SetPoint("BOTTOMRIGHT", -186, 0)
      selectBtn:SetFrameLevel(row:GetFrameLevel() + 5)
      local hl = selectBtn:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 0.82, 0.15, 0.12)
      selectBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      selectBtn:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
          Flow:SetEliteMobFilter(nil)
        elseif row.npcID then
          Flow:FocusEliteMobOnMap(row.npcID)
        end
      end)
      selectBtn:SetScript("OnEnter", function(btn)
        if row.npcID then
          ShowEliteMobDBTooltip(btn, row.npcID, TheFlowDB.eliteMobCatalog[row.npcID])
        end
      end)
      selectBtn:SetScript("OnLeave", function()
        NS.Tooltip:Hide()
      end)
      row.selectBtn = selectBtn

      row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.status:SetPoint("RIGHT", -110, 0)
      row.status:SetWidth(70)
      row.status:SetJustifyH("RIGHT")
      row.action = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
      row.action:SetSize(104, 20)
      row.action:SetPoint("RIGHT", -2, 0)
      row.action:SetScript("OnClick", function()
        if row.npcID then
          local mobRecord = TheFlowDB.eliteMobCatalog[row.npcID]
          Flow:SetEliteMobKilled(row.npcID, not (mobRecord and mobRecord.killed))
        end
      end)
      frame.rows[i] = row
    end

    frame.emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.emptyText:SetPoint("CENTER", 0, 5)
    frame.emptyText:SetWidth(380)
    frame.emptyText:SetJustifyH("CENTER")
    frame.emptyText:SetText(L.ELITE_MOBS_EMPTY)

    frame.prevButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.prevButton:SetSize(30, 22)
    frame.prevButton:SetPoint("BOTTOMLEFT", 14, 12)
    frame.prevButton:SetText("<")
    frame.prevButton:SetScript("OnClick", function()
      frame.page = math.max(1, (frame.page or 1) - 1)
      Flow:RenderEliteMobTable()
    end)

    frame.pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.pageText:SetPoint("BOTTOM", 0, 17)

    frame.nextButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.nextButton:SetSize(30, 22)
    frame.nextButton:SetPoint("BOTTOMRIGHT", -14, 12)
    frame.nextButton:SetText(">")
    frame.nextButton:SetScript("OnClick", function()
      frame.page = (frame.page or 1) + 1
      Flow:RenderEliteMobTable()
    end)

    frame:SetScript("OnShow", function()
      Flow:RenderEliteMobTable()
    end)
    self.eliteMobFrame = frame
  end

  if self.eliteMobFrame:IsShown() then
    self.eliteMobFrame:Hide()
  else
    self.eliteMobFrame.followMapID = nil
    self.eliteMobFrame:Show()
    self:RenderEliteMobTable()
  end
end

local function InitSettings()
  if Flow.settingsInitialized then return end
  Flow.settingsInitialized = true

  local opts = CreateFrame("Frame", "TheFlowSettingsFrame", UIParent, "BackdropTemplate")
  opts:SetSize(270, 570)
  opts:SetPoint("CENTER", UIParent, "CENTER", 250, 0)
  NS.SetWindowStrata(opts, "FULLSCREEN_DIALOG", true)
  opts:SetClampedToScreen(true)
  opts:SetMovable(true)
  opts:EnableMouse(true)
  opts:RegisterForDrag("LeftButton")
  opts:SetScript("OnDragStart", opts.StartMoving)
  opts:SetScript("OnDragStop", opts.StopMovingOrSizing)

  if opts.SetBackdrop then
    opts:SetBackdrop(NS.BACKDROP)
    opts:SetBackdropColor(0.06, 0.07, 0.09, 0.96)
    opts:SetBackdropBorderColor(unpack(NS.BORDER))
  end
  opts:Hide()
  NS.CloseOnEscape("TheFlowSettingsFrame")
  Flow.settingsFrame = opts

  local title = opts:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetText(string.format(L.SETTINGS_TITLE, SETTINGS or "Settings"))

  local close = CreateFrame("Button", nil, opts, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -3)

  local function MakeCheck(parent, label, key, xPos, yPos, onToggle)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", xPos, yPos)
    cb:SetChecked(TheFlowDB[key] ~= false)
    local txt = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    txt:SetText(label)
    cb:SetScript("OnClick", function(self)
      TheFlowDB[key] = self:GetChecked() and true or false
      if onToggle then
        onToggle(TheFlowDB[key])
      else
        Flow:Refresh(true)
      end
    end)
    return cb
  end

  local questTypesBox = CreateFrame("Frame", nil, opts, "BackdropTemplate")
  questTypesBox:SetSize(246, 318)
  questTypesBox:SetPoint("TOPLEFT", 12, -38)
  if questTypesBox.SetBackdrop then
    questTypesBox:SetBackdrop(NS.BACKDROP)
    questTypesBox:SetBackdropColor(0.09, 0.11, 0.14, 0.85)
    questTypesBox:SetBackdropBorderColor(unpack(NS.BORDER))
  end
  local qtHeader = questTypesBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  qtHeader:SetPoint("TOPLEFT", 0, -8)
  qtHeader:SetText("|cffffd100" .. L.OPT_GROUP_QUEST_TYPES .. "|r")

  MakeCheck(questTypesBox, L.OPT_GREY, "showGreyQuests", 0, -24)
  MakeCheck(questTypesBox, L.OPT_GREEN, "showGreenQuests", 0, -50)
  MakeCheck(questTypesBox, L.OPT_ORANGE, "showOrangeQuests", 0, -76)
  MakeCheck(questTypesBox, L.OPT_RED, "showRedQuests", 0, -102)
  MakeCheck(questTypesBox, L.OPT_ELITE, "showEliteQuests", 0, -128)
  MakeCheck(questTypesBox, L.OPT_PVP, "showPvpQuests", 0, -154)
  MakeCheck(questTypesBox, L.OPT_SEASONAL, "showSeasonalQuests", 0, -180)
  MakeCheck(questTypesBox, L.OPT_CLASS, "showClassQuests", 0, -206)
  MakeCheck(questTypesBox, L.OPT_PROFESSION, "showProfessionQuests", 0, -232)
  MakeCheck(questTypesBox, L.OPT_REPEATABLE, "showRepeatableQuests", 0, -258)
  MakeCheck(questTypesBox, L.OPT_OTHER, "showOtherQuests", 0, -284)

  MakeCheck(opts, L.OPT_BLIZZ_TRACKER, "showBlizzardTracker", 12, -366, function()
    Flow:ApplyBlizzardTrackerVisibility()
  end)
  MakeCheck(opts, L.OPT_DISABLE_BLIZZ_AREA, "disableBlizzardAreaHighlights", 12, -394, function()
    Flow:ApplyBlizzardAreaHighlightSetting()
  end)
  MakeCheck(opts, L.OPT_AUTO_SELL_JUNK, "autoSellJunk", 12, -422, function() end)
  MakeCheck(opts, L.OPT_ELITE_MOB_MAP, "showEliteMobMapMarkers", 12, -450, function()
    Flow:UpdateEliteMobMarkers()
  end)

  MakeCheck(opts, L.OPT_ELITE_ALERT, "eliteAlert", 12, -478, function()
    Flow:ApplyNameplateRange()
    if not TheFlowDB.eliteAlert then Flow:HideEliteAlert() end
  end)

  local refreshBtn = CreateFrame("Button", nil, opts, "UIPanelButtonTemplate")
  refreshBtn:SetSize(220, 22)
  refreshBtn:SetPoint("TOPLEFT", 12, -518)
  refreshBtn:SetText(L.REFRESH_TIP)
  refreshBtn:SetScript("OnClick", function()
    Flow:ClearZoneCache()
    Flow:StartInitialLoadSpin()
  end)
  Flow.refreshBtn = refreshBtn
end

function Flow:ToggleSettings()
  InitSettings()
  if self.settingsFrame:IsShown() then
    self.settingsFrame:Hide()
  else
    self.settingsFrame:Show()
  end
end

local minimapBtn = CreateFrame("Button", "TheFlowMinimapButton", Minimap)
minimapBtn:SetSize(31, 31)
minimapBtn:SetFrameStrata("MEDIUM")
minimapBtn:SetFrameLevel(8)
minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
minimapBtn:RegisterForDrag("LeftButton")

local overlay = minimapBtn:CreateTexture(nil, "OVERLAY")
overlay:SetSize(53, 53)
overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
overlay:SetPoint("TOPLEFT")

local icon = minimapBtn:CreateTexture(nil, "BACKGROUND")
icon:SetSize(20, 20)
icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
icon:SetPoint("CENTER", 0, 1)

local hl = minimapBtn:CreateTexture(nil, "HIGHLIGHT")
hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
hl:SetBlendMode("ADD")
hl:SetAllPoints()

local function UpdateMinimapPosition()
  local angle = math.rad(TheFlowDB.minimapAngle or 220)
  local mmWidth = (Minimap and Minimap:GetWidth()) or 140
  local mmHeight = (Minimap and Minimap:GetHeight()) or 140
  local radius = (math.max(mmWidth, mmHeight) * 0.5) + 10
  minimapBtn:ClearAllPoints()
  minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

minimapBtn:SetScript("OnDragStart", function(self)
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    TheFlowDB.minimapAngle = math.deg(math.atan2((cy / scale) - my, (cx / scale) - mx))
    UpdateMinimapPosition()
  end)
end)
minimapBtn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
minimapBtn:SetScript("OnClick", function(_, btn)
  if btn == "RightButton" then
    if TheFlowDB.shown then
      Flow:ClearMapHighlight()
      Flow:Hide()
      TheFlowDB.shown = false
    else
      TheFlowDB.shown = true
      Flow:Show()
      Flow:Refresh(false)
    end
  else
    Flow:ToggleSettings()
  end
end)
minimapBtn:SetScript("OnEnter", function(self)
  NS.Tooltip:SetOwner(self, "ANCHOR_LEFT")
  NS.Tooltip:AddLine("|cffffd100The Flow|r")
  NS.Tooltip:AddLine(L.MINIMAP_LCLICK, 1, 1, 1)
  NS.Tooltip:AddLine(L.MINIMAP_RCLICK, 1, 1, 1)
  NS.Tooltip:Show()
end)
minimapBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)

SLASH_THEFLOW1 = "/flow"
SlashCmdList["THEFLOW"] = function()
  if TheFlowDB.shown then
    Flow:ClearMapHighlight()
    Flow:Hide()
    TheFlowDB.shown = false
  else
    TheFlowDB.shown = true
    Flow:Show()
    Flow:Refresh(false)
  end
end

local bankSnapshotFrame
local bankSnapshotItems = {}
local bankSnapshotHeaders = {}
local bankIsOpen = false

local function GetCurrentCharacterFaction()
  if UnitFactionGroup then
    local faction = UnitFactionGroup("player")
    if faction == "Alliance" or faction == "Horde" then
      return faction
    end
  end
  return "Neutral"
end

local function GetContainerItemSnapshot(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return nil end
    return {
      link = info.hyperlink or (C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)),
      icon = info.iconFileID,
      count = info.stackCount or 1,
    }
  end
  if GetContainerItemInfo then
    local icon, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
    if link then
      return { link = link, icon = icon, count = count or 1 }
    end
  end
  return nil
end

local function IsBankStorageBag(bag)
  if type(bag) ~= "number" then return false end
  local bankContainer = BANK_CONTAINER or -1
  local firstBankBag = BANK_BAG_1 or 5
  local lastBankBag = firstBankBag + (NUM_BANKBAGSLOTS or 7) - 1
  local reagentBag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  return bag ~= (REAGENTBANK_CONTAINER or -3)
    and bag ~= reagentBag
    and (bag == bankContainer or (bag >= firstBankBag and bag <= lastBankBag))
end

local function CaptureCharacterBankSnapshot()
  local items = {}
  local getNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  if not getNumSlots then return end

  local bankContainer = BANK_CONTAINER or -1
  local firstBankBag = BANK_BAG_1 or 5
  local bankBagCount = NUM_BANKBAGSLOTS or 7
  for bagIndex = 0, bankBagCount do
    local bag = (bagIndex == 0) and bankContainer or (firstBankBag + bagIndex - 1)
    if IsBankStorageBag(bag) then
      local slotCount = getNumSlots(bag) or 0
      for slot = 1, slotCount do
        local item = GetContainerItemSnapshot(bag, slot)
        if item then
          item.bag = bag
          item.slot = slot
          items[#items + 1] = item
        end
      end
    end
  end

  TheFlowDB.bankSnapshots = TheFlowDB.bankSnapshots or {}
  TheFlowDB.bankSnapshots[GetCurrentCharacterKey()] = {
    faction = GetCurrentCharacterFaction(),
    updatedAt = time and time() or 0,
    items = items,
  }
  if bankSnapshotFrame and bankSnapshotFrame:IsShown() then
    Flow:RefreshBankSnapshot()
  end
end

local function CaptureCharacterInventorySnapshot()
  local getNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  if not TheFlowDB or not getNumSlots or (getNumSlots(0) or 0) == 0 then return end

  -- Backpack, equipped bags and, where the client has one, the reagent bag
  local bags = {}
  for bag = 0, NUM_BAG_SLOTS or 4 do
    bags[#bags + 1] = bag
  end
  local reagentBag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if reagentBag and (NUM_REAGENTBAG_SLOTS or 0) > 0 then
    bags[#bags + 1] = reagentBag
  end

  local items = {}
  for _, bag in ipairs(bags) do
    for slot = 1, getNumSlots(bag) or 0 do
      local item = GetContainerItemSnapshot(bag, slot)
      if item then
        item.bag = bag
        item.slot = slot
        items[#items + 1] = item
      end
    end
  end

  TheFlowDB.inventorySnapshots = TheFlowDB.inventorySnapshots or {}
  TheFlowDB.inventorySnapshots[GetCurrentCharacterKey()] = {
    faction = GetCurrentCharacterFaction(),
    updatedAt = time and time() or 0,
    items = items,
  }
  if bankSnapshotFrame and bankSnapshotFrame:IsShown() then
    Flow:RefreshBankSnapshot()
  end
end

local inventoryCapturePending = false
local inventoryFrame = CreateFrame("Frame")
inventoryFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
inventoryFrame:RegisterEvent("BAG_UPDATE_DELAYED")
inventoryFrame:SetScript("OnEvent", function()
  if inventoryCapturePending then return end
  inventoryCapturePending = true
  C_Timer.After(1, function()
    inventoryCapturePending = false
    CaptureCharacterInventorySnapshot()
  end)
end)

function Flow:RefreshBankSnapshot()
  if not bankSnapshotFrame then return end
  local snapshots = type(TheFlowDB.bankSnapshots) == "table" and TheFlowDB.bankSnapshots or {}
  local currentCharKey = GetCurrentCharacterKey()
  local playerFaction = GetCurrentCharacterFaction()

  -- Backfill faction on legacy snapshot for the current character
  if type(snapshots[currentCharKey]) == "table" and not snapshots[currentCharKey].faction then
    snapshots[currentCharKey].faction = playerFaction
  end

  -- One view at a time: bank contents or inventories
  local showInventory = TheFlowDB.bankShowInventory and true or false
  local source = showInventory and (TheFlowDB.inventorySnapshots or {}) or snapshots

  -- Only characters whose data has been recorded for this view get a section
  local charKeys = {}
  for charKey, snapshot in pairs(source) do
    if type(snapshot) == "table" and snapshot.faction == playerFaction and type(snapshot.items) == "table" then
      charKeys[#charKeys + 1] = charKey
    end
  end
  table.sort(charKeys)

  local sections = {}
  local totalItems = 0
  for _, charKey in ipairs(charKeys) do
    local charItems = {}
    for _, item in ipairs(source[charKey].items) do
      if type(item) == "table" and (showInventory or IsBankStorageBag(item.bag)) then
        charItems[#charItems + 1] = item
        totalItems = totalItems + 1
      end
    end
    sections[#sections + 1] = { charKey = charKey, items = charItems }
  end

  local titleFormat = showInventory and L.INVENTORY_ITEMS_FACTION or L.BANK_ITEMS_FACTION
  local notScanned = showInventory and L.INVENTORY_NOT_SCANNED or L.BANK_NOT_SCANNED
  bankSnapshotFrame.title:SetText(string.format(titleFormat, playerFaction))
  bankSnapshotFrame.info:SetText(#charKeys > 0 and string.format(L.BANK_SUMMARY, #charKeys, totalItems) or notScanned)
  bankSnapshotFrame.empty:SetText(notScanned)

  for _, header in ipairs(bankSnapshotHeaders) do
    header:Hide()
  end
  for _, itemButton in ipairs(bankSnapshotItems) do
    itemButton:Hide()
  end
  if #sections == 0 then
    bankSnapshotFrame.empty:Show()
  else
    bankSnapshotFrame.empty:Hide()
  end

  local columns = 10
  local yOffset = 4
  local buttonIndex = 0
  for sectionIndex, section in ipairs(sections) do
    local header = bankSnapshotHeaders[sectionIndex]
    if not header then
      header = bankSnapshotFrame.content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      header:SetWidth(394)
      header:SetJustifyH("LEFT")
      bankSnapshotHeaders[sectionIndex] = header
    end
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", 6, -yOffset)
    header:SetText(string.format("|cffffd100%s|r  |cff9ca3af(%d)|r", section.charKey, #section.items))
    header:Show()
    yOffset = yOffset + 18

    for itemPos, item in ipairs(section.items) do
      buttonIndex = buttonIndex + 1
      local itemButton = bankSnapshotItems[buttonIndex]
      if not itemButton then
        itemButton = CreateFrame("Button", nil, bankSnapshotFrame.content)
        itemButton:SetSize(36, 36)
        itemButton.icon = itemButton:CreateTexture(nil, "ARTWORK")
        itemButton.icon:SetAllPoints()
        itemButton.count = itemButton:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        itemButton.count:SetPoint("BOTTOMRIGHT", -1, 1)
        local highlight = itemButton:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        highlight:SetBlendMode("ADD")
        itemButton:SetScript("OnEnter", function(button)
          if button.itemLink then
            NS.Tooltip:SetOwner(button, "ANCHOR_RIGHT")
            NS.Tooltip:SetHyperlink(button.itemLink)
            NS.Tooltip:Show()
          end
        end)
        itemButton:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
        bankSnapshotItems[buttonIndex] = itemButton
      end
      itemButton.itemLink = item.link
      itemButton.theFlowPlace = section.charKey == currentCharKey
        and (TheFlowDB.bankShowInventory and "bags" or "bank") or nil
      itemButton.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      itemButton.count:SetText((item.count or 1) > 1 and tostring(item.count) or "")
      local column = (itemPos - 1) % columns
      local row = math.floor((itemPos - 1) / columns)
      itemButton:ClearAllPoints()
      itemButton:SetPoint("TOPLEFT", 6 + column * 40, -(yOffset + row * 40))
      itemButton:Show()
    end

    local rows = math.ceil(#section.items / columns)
    yOffset = yOffset + rows * 40 + 8
  end
  bankSnapshotFrame.content:SetHeight(math.max(40, yOffset + 4))
end

local function EnsureBankSnapshotFrame()
  if bankSnapshotFrame then return end
  local frame = CreateFrame("Frame", "TheFlowBankSnapshotFrame", UIParent, "BackdropTemplate")
  NS.CloseOnEscape("TheFlowBankSnapshotFrame")
  frame:SetSize(442, 450)
  frame:SetPoint("CENTER")
  NS.SetWindowStrata(frame, "DIALOG", true)
  frame:SetFrameLevel(100)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(movingFrame)
    movingFrame:StopMovingOrSizing()
    movingFrame.userMoved = true
  end)
  if frame.SetBackdrop then
    frame:SetBackdrop(NS.BACKDROP)
    frame:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
    frame:SetBackdropBorderColor(unpack(NS.BORDER))
  end

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -3)

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", 10, -8)
  frame.info = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.info:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
  frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.empty:SetPoint("CENTER", 0, -12)
  frame.empty:Hide()

  frame.scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  frame.scroll:SetPoint("TOPLEFT", 8, -42)
  frame.scroll:SetPoint("BOTTOMRIGHT", -28, 8)

  -- Same framed bag icon as the panel's button; amber while inventories are shown
  local invToggle = NS.CreateHeaderIconButton(frame, 28, "Interface\\Icons\\INV_Misc_Bag_10")
  invToggle:SetPoint("TOPRIGHT", -34, -6)
  local function updateToggle()
    if TheFlowDB.bankShowInventory then
      invToggle:SetBackdropColor(0.40, 0.32, 0.08, 0.95)
    else
      invToggle:SetBackdropColor(0.12, 0.14, 0.19, 0.90)
    end
  end
  local function showTooltip(button)
    NS.Tooltip:SetOwner(button, "ANCHOR_TOP")
    NS.Tooltip:SetText(TheFlowDB.bankShowInventory and L.BANK_HIDE_INVENTORY or L.BANK_SHOW_INVENTORY)
    NS.Tooltip:Show()
  end
  invToggle:SetScript("OnClick", function(button)
    TheFlowDB.bankShowInventory = not TheFlowDB.bankShowInventory
    updateToggle()
    showTooltip(button)
    Flow:RefreshBankSnapshot()
    frame.scroll:SetVerticalScroll(0)
  end)
  invToggle:SetScript("OnEnter", showTooltip)
  invToggle:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
  updateToggle()

  local content = CreateFrame("Frame", nil, frame.scroll)
  content:SetSize(406, 40)
  frame.scroll:SetScrollChild(content)
  frame.content = content
  bankSnapshotFrame = frame
  Flow:RefreshBankSnapshot()
  frame:Hide()
end

function Flow:ToggleBankSnapshot()
  EnsureBankSnapshotFrame()
  if bankSnapshotFrame:IsShown() then
    bankSnapshotFrame:Hide()
  else
    self:RefreshBankSnapshot()
    bankSnapshotFrame.scroll:SetVerticalScroll(0)
    bankSnapshotFrame:Show()
  end
end

local RECALC_INTERVAL = 2.0
local INITIAL_SPIN_DURATION = 1.5
local initLoadTimer = 0
local recalcTimer = 0
local overlapCheckTimer = 0
local function ScheduleBankSnapshotCapture()
  if C_Timer and C_Timer.After then
    C_Timer.After(0.2, function()
      if bankIsOpen then
        CaptureCharacterBankSnapshot()
      end
    end)
  else
    CaptureCharacterBankSnapshot()
  end
end

local initialLoadDone = false
local pendingEventRefresh = false
local eventThrottleTimer = 0

function Flow:StartInitialLoadSpin()
  self:CreateUI()
  initialLoadDone = false
  initLoadTimer = 0
  recalcTimer = 0
  self:SetSpinnerMode("FAST", INITIAL_SPIN_DURATION)
  self:Refresh(true, true)
end

-- The timed refresh only matters when the player has moved (quest and zone changes
-- come as events), and it must not stutter the game where a rebuild is expensive.
local FULL_REFRESH_INTERVAL = 30
local SLOW_REFRESH_MS = 50
local lastSignature, lastRefreshAt, lastRefreshMs = nil, 0, 0

local function PlayerSignature()
  local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local pos = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
  if not pos then return tostring(mapID) end
  local x, y = pos:GetXY()
  return string.format("%d:%.3f:%.3f", mapID, x, y)
end

local function TimedRefresh(flow)
  local signature, now = PlayerSignature(), GetTime()
  if now - lastRefreshAt < FULL_REFRESH_INTERVAL
    and (signature == lastSignature or lastRefreshMs > SLOW_REFRESH_MS) then
    return
  end
  local started = debugprofilestop and debugprofilestop() or 0
  flow:Refresh(false, false)
  lastRefreshMs = debugprofilestop and (debugprofilestop() - started) or 0
  lastSignature, lastRefreshAt = signature, now
end

Flow:SetScript("OnUpdate", function(self, elapsed)
  overlapCheckTimer = overlapCheckTimer + elapsed
  if overlapCheckTimer >= 0.20 then
    overlapCheckTimer = 0
    EnsureOverlapHooks()
    if TheFlowDB and TheFlowDB.shown then
      self:CheckOverlapAndAutoCollapse()
    end
  end

  if self.spinnerMode == "FAST" then
    self:UpdateSpinnerVisual(elapsed)
  end

  -- Re-rendering would reload the hovered quest's tooltip and portraits, so wait
  local hovered = self.hoveredQuestBtn
  if hovered and hovered:IsVisible() and hovered:IsMouseOver() then return end

  if pendingEventRefresh then
    eventThrottleTimer = eventThrottleTimer + elapsed
    if eventThrottleTimer >= 0.25 then
      pendingEventRefresh = false
      eventThrottleTimer = 0
      if self:IsShown() then
        self:Refresh(false, initialLoadDone == false)
      end
    end
  end

  if not initialLoadDone then
    initLoadTimer = initLoadTimer + elapsed
    if initLoadTimer >= INITIAL_SPIN_DURATION then
      initialLoadDone = true
      recalcTimer = 0
      self:Refresh(true, false)
    end
  else
    recalcTimer = recalcTimer + elapsed
    if recalcTimer >= RECALC_INTERVAL then
      recalcTimer = 0
      TimedRefresh(self)
    end
  end
end)

Flow:RegisterEvent("PLAYER_ENTERING_WORLD")
Flow:RegisterEvent("QUEST_LOG_UPDATE")
Flow:RegisterEvent("ZONE_CHANGED_NEW_AREA")
Flow:RegisterEvent("ZONE_CHANGED")
Flow:RegisterEvent("BANKFRAME_OPENED")
Flow:RegisterEvent("BANKFRAME_CLOSED")
Flow:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
Flow:RegisterEvent("BAG_UPDATE")
Flow:RegisterEvent("BAG_UPDATE_DELAYED")
Flow:RegisterEvent("PLAYER_TARGET_CHANGED")
Flow:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
Flow:RegisterEvent("NAME_PLATE_UNIT_ADDED")
Flow:RegisterEvent("UNIT_HEALTH")
Flow:RegisterEvent("PLAYER_REGEN_ENABLED")
Flow:RegisterEvent("LOOT_READY")
Flow:RegisterEvent("LOOT_OPENED")
-- Instance map ID (GetInstanceInfo) -> dungeon area ID used by the quest data
local INSTANCE_DUNGEON_AREAS = {
  [33] = 209, [34] = 717, [36] = 1581, [43] = 718, [47] = 491, [48] = 719,
  [70] = 1337, [90] = 721, [109] = 1477, [129] = 722, [189] = 796, [209] = 1176,
  [229] = 1583, [230] = 1584, [289] = 2057, [329] = 2017, [349] = 2100,
  [389] = 2437, [429] = 2557,
  [2959] = 16544, [2970] = 16550, [2974] = 16554, [2981] = 16597, [2994] = 16620,
  [2998] = 16732, [2999] = 16611, [3001] = 16667, [3039] = 16842, [3052] = 16871,
  [3065] = 16919,
}

-- Entering a dungeon switches to dungeon mode with that dungeon selected. Done once
-- per visit, so the mode can still be changed by hand; leaving restores zone mode.
local function SyncDungeonMode()
  if not GetInstanceInfo then return end
  local _, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
  local areaID = (instanceType == "party" or instanceType == "raid") and INSTANCE_DUNGEON_AREAS[instanceID]
  local key = GetCurrentCharacterKey()
  TheFlowDB.autoDungeonByChar = TheFlowDB.autoDungeonByChar or {}
  if areaID then
    if TheFlowDB.autoDungeonByChar[key] ~= areaID then
      TheFlowDB.autoDungeonByChar[key] = areaID
      TheFlowDB.viewMode = "dungeon"
      Flow:SetSelectedDungeonAreaID(areaID)
    end
  elseif TheFlowDB.autoDungeonByChar[key] then
    TheFlowDB.autoDungeonByChar[key] = nil
    TheFlowDB.viewMode = "zone"
  end
end

local function SellAllJunkItems()
  if not TheFlowDB or TheFlowDB.autoSellJunk == false then return end
  local soldCount = 0
  local totalCopper = 0
  local getNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local getItemInfo = (C_Container and C_Container.GetContainerItemInfo) or nil
  local useContainerItem = (C_Container and C_Container.UseContainerItem) or UseContainerItem
  local getGlobalItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not getNumSlots or not useContainerItem or not getGlobalItemInfo then return end

  for bag = 0, 4 do
    local numSlots = getNumSlots(bag) or 0
    for slot = 1, numSlots do
      local itemLink, quality, stackCount
      if getItemInfo then
        local info = getItemInfo(bag, slot)
        if info and not info.hasNoValue then
          itemLink = info.hyperlink
          quality = info.quality
          stackCount = info.stackCount or 1
        end
      elseif GetContainerItemInfo then
        local _, count, _, q, _, _, link, _, noValue = GetContainerItemInfo(bag, slot)
        if not noValue then
          itemLink = link
          quality = q
          stackCount = count or 1
        end
      end
      if itemLink and quality == 0 then
        local _, _, _, _, _, _, _, _, _, _, sellPrice = getGlobalItemInfo(itemLink)
        if sellPrice and sellPrice > 0 then
          totalCopper = totalCopper + (sellPrice * (stackCount or 1))
          soldCount = soldCount + (stackCount or 1)
          useContainerItem(bag, slot)
        end
      end
    end
  end

  if soldCount > 0 then
    local getCoinTextureString = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    local priceStr = (getCoinTextureString and getCoinTextureString(totalCopper)) or string.format("%dg %ds %dc", math.floor(totalCopper / 10000), math.floor((totalCopper % 10000) / 100), totalCopper % 100)
    print(string.format(L.AUTO_SELL_MSG, soldCount, priceStr))
  end
end

-- Nameplates are what lets the alert see a mob, so show them as far as the client allows
-- (it clamps the value to its own maximum)
function Flow:ApplyNameplateRange()
  if not TheFlowDB.eliteAlert or not SetCVar then return end
  if InCombatLockdown and InCombatLockdown() then return end
  pcall(SetCVar, "nameplateMaxDistance", "100")
end

Flow:RegisterEvent("ZONE_CHANGED_INDOORS")
Flow:RegisterEvent("MERCHANT_SHOW")
Flow:SetScript("OnEvent", function(self, event, arg1)
  if event == "PLAYER_TARGET_CHANGED" then
    self:RecordEliteMobUnit("target")
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    self:RecordEliteMobUnit("mouseover")
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    self:RecordEliteMobUnit(arg1)
  elseif event == "UNIT_HEALTH" then
    if arg1 == "target" or arg1 == "mouseover" or (type(arg1) == "string" and arg1:sub(1, 9) == "nameplate") then
      self:RecordEliteMobUnit(arg1)
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    self:RecordEliteMobUnit("target")
    self:RecordEliteMobUnit("mouseover")
  elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
    self:CheckEliteMobLootSources()
  elseif event == "PLAYER_ENTERING_WORLD" then
    self:InitDB()
    SyncDungeonMode()
    if not characterLayoutInitialized then
      characterLayoutInitialized = true
      TheFlowDB.selectedZoneAreaID = 0
      TheFlowDB.userMoved = false
      TheFlowDB.point = "TOPLEFT"
      TheFlowDB.relPoint = "TOPLEFT"
      TheFlowDB.x = 0
      TheFlowDB.y = 0
    end
    self:CreateUI()
    UpdateMinimapPosition()
    if TheFlowDB.shown then
      self:Show()
    else
      self:Hide()
    end
    self:ApplyBlizzardTrackerVisibility()
    self:ApplyBlizzardAreaHighlightSetting()
    self:ApplyNameplateRange()
    self:SetSpinnerMode("FAST", 30)
    local okSeed = pcall(self.SeedEliteMobCatalogFromDB, self, false, function()
      self:UpdateEliteMobMarkers()
      self:StartInitialLoadSpin()
      self:PreloadElitePortraits()
    end)
    if not okSeed then
      self:UpdateEliteMobMarkers()
      self:StartInitialLoadSpin()
    end
  elseif event == "MERCHANT_SHOW" then
    SellAllJunkItems()
  elseif event == "BANKFRAME_OPENED" then
    bankIsOpen = true
    ScheduleBankSnapshotCapture()
  elseif event == "BANKFRAME_CLOSED" then
    bankIsOpen = false
  elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "BAG_UPDATE_DELAYED" then
    if bankIsOpen then
      ScheduleBankSnapshotCapture()
    end
  elseif event == "BAG_UPDATE" then
    if bankIsOpen and IsBankStorageBag(arg1) then
      ScheduleBankSnapshotCapture()
    end
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    if TheFlowDB and event == "ZONE_CHANGED_NEW_AREA" then
      SyncDungeonMode()
      self:PreloadElitePortraits()
    end
    if TheFlowDB and TheFlowDB.viewMode ~= "dungeon" then
      TheFlowDB.selectedZoneAreaID = 0
    end
    if self:IsShown() then
      pendingEventRefresh = true
    end
    if self.eliteMobFrame and self.eliteMobFrame:IsShown() and (tonumber(self.eliteMobFrame.selectedZoneAreaID) or 0) <= 0 then
      self.eliteMobFrame.page = 1
      self:RenderEliteMobTable()
    end
  else
    if self:IsShown() and initialLoadDone then
      pendingEventRefresh = true
    end
  end
end)

local restedBarrelFrame
local function UpdateRestedBarrel()
  if not restedBarrelFrame then return end
  local maxXP = (UnitXPMax and UnitXPMax("player")) or 0
  local restedXP = (GetXPExhaustion and GetXPExhaustion()) or 0
  local maxRested = maxXP * 1.5
  local pct = 0
  if maxRested > 0 and restedXP > 0 then
    pct = math.min(100, (restedXP / maxRested) * 100)
  end
  restedBarrelFrame:SetMinMaxValues(0, 100)
  restedBarrelFrame:SetValue(pct)
  restedBarrelFrame.text:SetText(string.format("Rested: %.0f%%", pct))
  if pct >= 100 then
    restedBarrelFrame:SetStatusBarColor(0.25, 0.85, 0.45, 0.95)
  elseif pct > 0 then
    restedBarrelFrame:SetStatusBarColor(0.22, 0.55, 0.95, 0.95)
  else
    restedBarrelFrame:SetStatusBarColor(0.35, 0.35, 0.40, 0.85)
  end
end

local function EnsureRestedBarrel()
  if restedBarrelFrame then
    UpdateRestedBarrel()
    return
  end
  local parent = _G.CharacterModelScene or _G.CharacterModelFrame
  if not parent then return end

  local holder = CreateFrame("Frame", "TheFlowRestedBarrel", parent, "BackdropTemplate")
  holder:SetSize(148, 20)
  holder:SetPoint("BOTTOM", parent, "BOTTOM", 0, 86)
  holder:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 5)
  if holder.SetBackdrop then
    holder:SetBackdrop(NS.BACKDROP)
    holder:SetBackdropColor(0.05, 0.06, 0.08, 0.90)
    holder:SetBackdropBorderColor(unpack(NS.BORDER))
  end

  local bar = CreateFrame("StatusBar", nil, holder)
  bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 3, -3)
  bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -3, 3)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.text:SetPoint("CENTER", 0, 0)
  holder:SetScript("OnEnter", function(self)
    local maxXP = (UnitXPMax and UnitXPMax("player")) or 0
    local restedXP = (GetXPExhaustion and GetXPExhaustion()) or 0
    local maxRested = math.floor(maxXP * 1.5 + 0.5)
    NS.Tooltip:SetOwner(self, "ANCHOR_TOP")
    NS.Tooltip:AddLine("|cff60a5faRested XP|r")
    NS.Tooltip:AddLine(string.format("%d / %d (%.1f%%)", restedXP, maxRested, maxRested > 0 and math.min(100, (restedXP / maxRested) * 100) or 0), 1, 1, 1)
    NS.Tooltip:Show()
  end)
  holder:SetScript("OnLeave", function() NS.Tooltip:Hide() end)

  restedBarrelFrame = bar
  UpdateRestedBarrel()
end

local restedEventFrame = CreateFrame("Frame")
restedEventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
restedEventFrame:RegisterEvent("UPDATE_EXHAUSTION")
restedEventFrame:RegisterEvent("PLAYER_XP_UPDATE")
restedEventFrame:SetScript("OnEvent", function()
  EnsureRestedBarrel()
  UpdateRestedBarrel()
end)

if _G.PaperDollFrame and _G.PaperDollFrame.HookScript then
  _G.PaperDollFrame:HookScript("OnShow", function()
    EnsureRestedBarrel()
    UpdateRestedBarrel()
  end)
end

-- Suppress Blizzard MapUtil.lua:149 nil mapInfo error in WorldQuestDataProvider
if type(_G.MapUtil) == "table" and type(_G.MapUtil.MapShouldShowWorldQuestFilters) == "function" then
  local origMapShouldShowWorldQuestFilters = _G.MapUtil.MapShouldShowWorldQuestFilters
  _G.MapUtil.MapShouldShowWorldQuestFilters = function(...)
    local ok, res = pcall(origMapShouldShowWorldQuestFilters, ...)
    if ok then
      return res
    end
    return false
  end
end

-- ============================================================================
-- Item tooltips: "Quest item" line and other characters' holdings
-- ============================================================================

local questItemLoader = CreateFrame("Frame")
questItemLoader:RegisterEvent("PLAYER_ENTERING_WORLD")
questItemLoader:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_ENTERING_WORLD")
  -- Give the quest database time to load
  C_Timer.After(10, function() DB:StartQuestItemIndex() end)
end)

-- The game writes "Quest Item" itself only on items bound to a quest; others of the
-- quest class (Hops, for one) get no such line.
local function HasGameQuestLine(tooltip)
  local name = tooltip.GetName and tooltip:GetName()
  if not name or not ITEM_BIND_QUEST then return false end
  for i = 2, tooltip:NumLines() do
    local line = _G[name .. "TextLeft" .. i]
    local text = line and line:GetText()
    if text and not (issecretvalue and issecretvalue(text)) and text == ITEM_BIND_QUEST then return true end
  end
  return false
end

local function IsQuestItemToLabel(tooltip, itemID)
  -- Retry here in case the database wasn't ready at login
  DB:StartQuestItemIndex()
  return DB:IsQuestItem(itemID) and not HasGameQuestLine(tooltip)
end

-- Other characters of this faction holding the item, bank and bags together: { { charKey, count }, ... }
local function CountOnOtherCharacters(itemID)
  local currentCharKey = GetCurrentCharacterKey()
  local faction = GetCurrentCharacterFaction()
  local needle = "item:" .. itemID .. "%f[%D]"
  local totals = {}
  for _, snapshots in ipairs({ TheFlowDB.bankSnapshots or {}, TheFlowDB.inventorySnapshots or {} }) do
    for charKey, snapshot in pairs(snapshots) do
      if charKey ~= currentCharKey and type(snapshot) == "table" and snapshot.faction == faction then
        for _, item in ipairs(snapshot.items or {}) do
          if item.link and item.link:find(needle) then
            totals[charKey] = (totals[charKey] or 0) + (item.count or 1)
          end
        end
      end
    end
  end
  local list = {}
  for charKey, count in pairs(totals) do
    list[#list + 1] = { charKey = charKey, count = count }
  end
  table.sort(list, function(a, b) return a.charKey < b.charKey end)
  return list
end

local function AddHoldingLines(tooltip, title, list)
  if #list == 0 then return false end
  tooltip:AddLine(title, 0.38, 0.65, 0.98)
  for _, entry in ipairs(list) do
    tooltip:AddLine(string.format("  %s (%d)", entry.charKey, entry.count), 0.9, 0.9, 0.9)
  end
  return true
end

-- Where the hovered item of this character lies: "bags", "bank" or nil (elsewhere / unknown)
local function GetHoveredItemPlace(tooltip)
  local owner = tooltip.GetOwner and tooltip:GetOwner()
  if type(owner) ~= "table" or (owner.IsForbidden and owner:IsForbidden()) then return nil end
  if owner.theFlowPlace then return owner.theFlowPlace end

  -- Bagnon and Blizzard buttons report their bag; older Blizzard ones keep it on the parent
  local bag
  local getBag = owner.GetBagID or owner.GetBag
  if type(getBag) == "function" then
    local ok, id = pcall(getBag, owner)
    if ok then bag = id end
  end
  if type(bag) ~= "number" then
    local parent = owner.GetParent and owner:GetParent()
    local name = parent and parent.GetName and parent:GetName()
    if not name then return nil end
    if name:match("^ContainerFrame%d") then
      bag = parent:GetID()
    elseif name:match("^Bank") then
      return "bank"
    else
      return nil
    end
  end
  if IsBankStorageBag(bag) then return "bank" end
  if bag >= 0 and bag <= (NUM_BAG_SLOTS or 4) then return "bags" end
  if Enum and Enum.BagIndex and bag == Enum.BagIndex.ReagentBag then return "bags" end
  return nil
end

-- This character's own stock in the other place (both when the hovered place is unknown)
local function AddOwnHoldingLines(tooltip, itemID)
  local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not getCount then return false end
  local inBags = getCount(itemID) or 0
  local inBank = (getCount(itemID, true) or 0) - inBags
  local place = GetHoveredItemPlace(tooltip)
  local added = false
  if place ~= "bags" and inBags > 0 then
    tooltip:AddLine(string.format(L.OWN_IN_BAGS, inBags), 0.38, 0.65, 0.98)
    added = true
  end
  if place ~= "bank" and inBank > 0 then
    tooltip:AddLine(string.format(L.OWN_IN_BANK, inBank), 0.38, 0.65, 0.98)
    added = true
  end
  return added
end

local function BuildItemLines(tooltip, data)
  if not tooltip or tooltip:IsForbidden() then return end

  local itemID = type(data) == "table" and data.id or nil
  if not itemID and tooltip.GetItem then
    local _, link = tooltip:GetItem()
    itemID = link and tonumber(link:match("item:(%d+)"))
  end
  if not itemID or (issecretvalue and issecretvalue(itemID)) or not TheFlowDB then return end

  local changed = false
  if IsQuestItemToLabel(tooltip, itemID) then
    tooltip:AddLine(L.QUEST_ITEM, 1, 0.82, 0)
    changed = true
  end
  -- How many of the item fit into one stack; nothing for items that don't stack
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local stackSize = getInfo and select(8, getInfo(itemID))
  if stackSize and stackSize > 1 then
    tooltip:AddLine(string.format(L.STACK_SIZE, stackSize), 0.9, 0.9, 0.9)
    changed = true
  end
  if AddOwnHoldingLines(tooltip, itemID) then
    changed = true
  end
  if AddHoldingLines(tooltip, L.ALT_HOLDINGS, CountOnOtherCharacters(itemID)) then
    changed = true
  end
  if changed then tooltip:Show() end
end

local tooltipErrorShown = false
local function AddItemLines(tooltip, data)
  local ok, err = pcall(BuildItemLines, tooltip, data)
  if not ok and not tooltipErrorShown then
    tooltipErrorShown = true
    print("|cffff4444[The Flow Error]|r " .. tostring(err))
  end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddItemLines)
elseif GameTooltip and GameTooltip.HookScript then
  GameTooltip:HookScript("OnTooltipSetItem", function(tooltip) AddItemLines(tooltip) end)
  NS.Tooltip:HookScript("OnTooltipSetItem", function(tooltip) AddItemLines(tooltip) end)
end

-- ============================================================================
-- Timed quests window: every accepted quest with a timer, until it is turned in
-- ============================================================================
do
  local ROW_HEIGHT = 18
  local window
  local rows = {}
  local dismissed -- quest IDs that were listed when Esc closed the window

  -- Log position, title, completion state (1 done, -1 failed) of an accepted quest
  local function ReadLog()
    local log = {}
    local count = (GetNumQuestLogEntries and GetNumQuestLogEntries())
      or (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()) or 0
    for index = 1, count do
      if GetQuestLogTitle then
        local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(index)
        if not isHeader and questID and questID > 0 then
          log[index] = { questID = questID, title = title, done = isComplete == 1 or isComplete == true, failed = isComplete == -1 }
        end
      else
        local info = C_QuestLog.GetInfo(index)
        if info and not info.isHeader and info.questID > 0 then
          log[index] = { questID = info.questID, title = info.title,
            done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID),
            failed = C_QuestLog.IsFailed and C_QuestLog.IsFailed(info.questID) }
        end
      end
    end
    return log
  end

  -- questID -> seconds left, from whichever timer API the client has
  local function ReadTimers(log)
    local timers = {}
    if GetQuestTimers and GetQuestIndexForTimer then
      for i, seconds in ipairs({ GetQuestTimers() }) do
        local entry = log[GetQuestIndexForTimer(i) or 0]
        if entry then timers[entry.questID] = tonumber(seconds) end
      end
    end
    if C_QuestLog and C_QuestLog.GetTimeAllowed then
      for _, entry in pairs(log) do
        local total, elapsed = C_QuestLog.GetTimeAllowed(entry.questID)
        if total and elapsed and total > 0 and not timers[entry.questID] then
          timers[entry.questID] = math.max(0, total - elapsed)
        end
      end
    end
    return timers
  end

  local function IsStillAccepted(questID, inLog)
    if inLog then return true end
    -- also true for quests under a collapsed header of the quest log
    return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questID) or false
  end

  local function CreateWindow()
    local frame = CreateFrame("Frame", "TheFlowTimerFrame", UIParent, "BackdropTemplate")
    frame:SetWidth(280)
    NS.SetWindowStrata(frame, "MEDIUM", true)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop(NS.BACKDROP)
    frame:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
    frame:SetBackdropBorderColor(unpack(NS.BORDER))
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame.header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.header:SetPoint("TOPLEFT", 8, -8)
    frame.header:SetText(L.TIMED_QUESTS)
    frame:Hide()
    frame:SetScript("OnHide", function(self)
      if not self:IsShown() and IsKeyDown and IsKeyDown("ESCAPE") then
        dismissed = {}
        for questID in pairs(TheFlowDB.timedByChar[NS.GetCurrentCharacterKey()] or {}) do
          dismissed[questID] = true
        end
      end
    end)
    NS.CloseOnEscape("TheFlowTimerFrame")
    return frame
  end

  local function GetRow(index)
    local row = rows[index]
    if row then return row end
    row = {}
    local y = -8 - ROW_HEIGHT * index
    row.time = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.time:SetPoint("TOPRIGHT", -8, y)
    row.time:SetJustifyH("RIGHT")
    row.name = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", 8, y)
    row.name:SetWidth(190)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    rows[index] = row
    return row
  end

  local function FormatTime(seconds)
    seconds = math.floor(seconds)
    if seconds >= 3600 then
      return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
    end
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
  end

  local function Update()
    if not TheFlowDB then return end
    local log = ReadLog()
    local timers = ReadTimers(log)
    local byID = {}
    for _, entry in pairs(log) do byID[entry.questID] = entry end

    -- Remembered per character: a finished quest may lose its timer before turn-in
    TheFlowDB.timedByChar = TheFlowDB.timedByChar or {}
    local key = NS.GetCurrentCharacterKey()
    local tracked = TheFlowDB.timedByChar[key] or {}
    TheFlowDB.timedByChar[key] = tracked
    for questID in pairs(timers) do
      tracked[questID] = tracked[questID] or byID[questID].title
    end

    local list = {}
    for questID, title in pairs(tracked) do
      if IsStillAccepted(questID, byID[questID]) then
        local entry = byID[questID] or {}
        list[#list + 1] = { questID = questID, title = title, seconds = timers[questID], done = entry.done, failed = entry.failed }
      else
        tracked[questID] = nil
      end
    end

    if dismissed then
      for _, item in ipairs(list) do
        if not dismissed[item.questID] then dismissed = nil break end
      end
    end

    if #list == 0 or dismissed then
      if window then window:Hide() end
      return
    end
    table.sort(list, function(a, b)
      local x, y = a.seconds or math.huge, b.seconds or math.huge
      if x ~= y then return x < y end
      return a.title < b.title
    end)

    window = window or CreateWindow()
    for i, item in ipairs(list) do
      local row = GetRow(i)
      row.name:SetText(item.title)
      if item.failed then
        row.time:SetText("|cffff3333" .. NS.L_FAILED_LABEL .. "|r")
      elseif item.seconds then
        local color = item.seconds < 60 and "|cffff3333" or "|cffffffff"
        row.time:SetText(color .. FormatTime(item.seconds) .. "|r")
      else
        row.time:SetText(item.done and ("|cff34d399" .. L.TIMER_DONE .. "|r") or "-")
      end
      row.name:Show()
      row.time:Show()
    end
    for i = #list + 1, #rows do
      rows[i].name:Hide()
      rows[i].time:Hide()
    end
    window:SetHeight(16 + ROW_HEIGHT * (#list + 1))

    -- Each new appearance starts beside the quest window, wherever it was dragged before
    if not window:IsShown() then
      window:ClearAllPoints()
      window:SetPoint("TOPLEFT", Flow, "TOPRIGHT", 6, 0)
      window:Show()
    end
  end

  if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(0.5, Update)
  end
end
