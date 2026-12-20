local ADDON_NAME, NS = ...
local Flow = NS.Flow
local DB = NS.DB
local L = NS.L
local L_GIVER_LABEL = NS.L_GIVER_LABEL
local L_TAKER_LABEL = NS.L_TAKER_LABEL
local L_COMPLETE_OBJ = NS.L_COMPLETE_OBJ
local L_FAILED_LABEL = NS.L_FAILED_LABEL
local GetCurrentCharacterKey = NS.GetCurrentCharacterKey
local activeQuestMap = NS.activeQuestMap
local IsQuestGrey = NS.IsQuestGrey
local IsQuestOrange = NS.IsQuestOrange
local IsQuestRed = NS.IsQuestRed
local playerFaction = NS.playerFaction

-- ============================================================================
-- UI
-- ============================================================================

Flow.currentCards = {}
Flow.showingIgnoredView = false
Flow.autoCollapsedByOverlap = false

local MIN_FONT_SIZE = 8
local MAX_FONT_SIZE = 20
local HEADER_BTN_SIZE = 28
local DRAG_HANDLE_WIDTH = 28
local QUEST_ACTION_WIDTH = 24
local CARD_WIDTH = 442
local SCROLLBAR_RESERVE = 24
local WINDOW_WIDTH = CARD_WIDTH + 22 + SCROLLBAR_RESERVE
local CARD_CONTENT_LEFT_WITH_DRAG = DRAG_HANDLE_WIDTH + 6
local CARD_CONTENT_LEFT_NO_DRAG = 8
local function GetCurrentCardWidth()
  return Flow.contentFrame and Flow.contentFrame:GetWidth() or CARD_WIDTH
end

local L_LOADING_DB = L.LOADING_DB
local L_CLICK_MAP = L.CLICK_MAP
local L_SHIFT_DB = L.SHIFT_DB
local L_DRAG_CARD = L.DRAG_CARD
local L_RCLICK_INAC = L.RCLICK_INAC
local L_RCLICK_ACT = L.RCLICK_ACT

local mapAreaFills = {}
local mapAreaOverlay = nil
local highlightedQuestID = nil
local prevSuperTrackedQuestID = nil
local mapHooksInstalled = false
local overlapHooksInstalled = false

local draggingCardIdx = nil
local dropTargetSlot = nil

local function IsForbiddenFrame(f)
  if type(f) ~= "table" then return true end
  if type(f.IsForbidden) == "function" then
    local ok, isF = pcall(f.IsForbidden, f)
    if ok and isF then
      return true
    end
  end
  return false
end

local function SafeIsShown(f)
  if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
  if IsForbiddenFrame(f) then return false end
  local ok, shown = pcall(f.IsShown, f)
  return ok and shown and true or false
end

local function FramesOverlap(frameA, frameB)
  if not SafeIsShown(frameA) or not SafeIsShown(frameB) then
    return false
  end
  local okA, lA, rA, tA, bA = pcall(function()
    return frameA:GetLeft(), frameA:GetRight(), frameA:GetTop(), frameA:GetBottom()
  end)
  local okB, lB, rB, tB, bB = pcall(function()
    return frameB:GetLeft(), frameB:GetRight(), frameB:GetTop(), frameB:GetBottom()
  end)
  if not (okA and okB and lA and rA and tA and bA and lB and rB and tB and bB) then
    return false
  end
  local scaleA = (type(frameA.GetEffectiveScale) == "function" and pcall(frameA.GetEffectiveScale, frameA) and frameA:GetEffectiveScale()) or 1
  local scaleB = (type(frameB.GetEffectiveScale) == "function" and pcall(frameB.GetEffectiveScale, frameB) and frameB:GetEffectiveScale()) or 1
  lA, rA, tA, bA = lA * scaleA, rA * scaleA, tA * scaleA, bA * scaleA
  lB, rB, tB, bB = lB * scaleB, rB * scaleB, tB * scaleB, bB * scaleB

  if rA < lB or rB < lA then
    return false
  end
  if tA < bB or tB < bA then
    return false
  end
  return true
end

-- Blizzard windows that make the Flow window collapse while they are open.
-- In addition to this list, every panel registered in UIPanelWindows is watched.
local OVERLAP_WATCH_FRAMES = {
  "CharacterFrame", "PaperDollFrame", "ReputationFrame", "SkillFrame", "HonorFrame",
  "SpellBookFrame", "PlayerTalentFrame", "TalentFrame", "GlyphFrame",
  "QuestLogFrame", "QuestLogDetailFrame", "QuestFrame", "GossipFrame", "ItemTextFrame",
  "MerchantFrame", "TradeFrame", "MailFrame", "InboxFrame", "SendMailFrame", "BankFrame", "GuildBankFrame",
  "AuctionFrame", "TaxiFrame", "ClassTrainerFrame", "TrainerFrame", "TradeSkillFrame", "CraftFrame",
  "FriendsFrame", "LFGParentFrame", "LFDParentFrame", "LFGFrame", "PVPFrame", "PVPParentFrame",
  "ArenaFrame", "BattlefieldFrame", "GuildFrame", "GuildRegistrarFrame", "PetitionFrame", "TabardFrame",
  "PetStableFrame", "BarberShopFrame", "ItemSocketingFrame", "AchievementFrame", "CalendarFrame",
  "MacroFrame", "KeyBindingFrame", "InterfaceOptionsFrame", "VideoOptionsFrame", "AudioOptionsFrame",
  "HelpFrame", "InspectFrame", "ChannelFrame", "ReforgingFrame", "WardrobeFrame",
}

-- never treated as a blocking window (Flow itself opens the world map)
local OVERLAP_WATCH_EXCLUDE = {
  WorldMapFrame = true,
  TheFlowFrame = true,
}

local function GetOverlappingBlockingWindows()
  local overlapping, seen = {}, {}
  local function addIfOverlapping(frame)
    if frame and not seen[frame] then
      seen[frame] = true
      if FramesOverlap(Flow, frame) then
        overlapping[frame] = true
      end
    end
  end

  for _, name in ipairs(OVERLAP_WATCH_FRAMES) do
    if not OVERLAP_WATCH_EXCLUDE[name] then
      addIfOverlapping(_G[name])
    end
  end
  if type(_G.UIPanelWindows) == "table" then
    for name in pairs(_G.UIPanelWindows) do
      if type(name) == "string" and not OVERLAP_WATCH_EXCLUDE[name] then
        addIfOverlapping(_G[name])
      end
    end
  end
  for frame in pairs(Flow.overlappingBlockers or {}) do
    if SafeIsShown(frame) then
      overlapping[frame] = true
    end
  end
  Flow.overlappingBlockers = overlapping
  return overlapping
end

-- Overlapping Blizzard panels collapse Flow without changing its anchor.
function Flow:CheckOverlapAndAutoCollapse()
  if not self:IsShown() or not TheFlowDB.shown then
    self.blockerActive = false
    return
  end

  local blockingWindowOverlaps = next(GetOverlappingBlockingWindows()) ~= nil
  if blockingWindowOverlaps then
    if not self.blockerActive then
      self.blockerActive = true
      if not TheFlowDB.collapsed then
        TheFlowDB.autoCollapsed = true
        TheFlowDB.collapsed = true
        self:ApplyCollapsedState()
      end
    end
  else
    self.blockerActive = false
    if TheFlowDB.autoCollapsed then
      TheFlowDB.autoCollapsed = false
      if TheFlowDB.collapsed then
        TheFlowDB.collapsed = false
        self:ApplyCollapsedState()
      end
    end
  end
end

local overlapHooked = {}
local function EnsureOverlapHooks()
  local function hookByName(name)
    if overlapHooked[name] or OVERLAP_WATCH_EXCLUDE[name] then return end
    local f = _G[name]
    if type(f) == "table" and not IsForbiddenFrame(f) and type(f.HookScript) == "function" then
      overlapHooked[name] = true
      pcall(function()
        f:HookScript("OnShow", function() Flow:CheckOverlapAndAutoCollapse() end)
        f:HookScript("OnHide", function() Flow:CheckOverlapAndAutoCollapse() end)
      end)
    end
  end
  for _, name in ipairs(OVERLAP_WATCH_FRAMES) do hookByName(name) end
  if type(_G.UIPanelWindows) == "table" then
    for name in pairs(_G.UIPanelWindows) do
      if type(name) == "string" then hookByName(name) end
    end
  end
end

local function GetWorldMapCanvas()
  if WorldMapFrame then
    if WorldMapFrame.GetCanvas then
      local c = WorldMapFrame:GetCanvas()
      if c then return c end
    end
    if WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child then
      return WorldMapFrame.ScrollContainer.Child
    end
  end
  if _G.WorldMapDetailFrame then
    return _G.WorldMapDetailFrame
  end
  return nil
end

local eliteMapMarkers = {}
local eliteMapOverlay
local playerTaggedEliteMobs = {}
local ELITE_CLASSIFICATION_RANKS = {
  elite = 1,
  rareelite = 2,
  worldboss = 3,
  rare = 4,
}

local function IsSecretValue(val)
  if type(_G.issecretvalue) == "function" then
    local ok, secret = pcall(_G.issecretvalue, val)
    if ok and secret then return true end
  end
  return false
end

local function GetCreatureIDFromGUID(guid)
  if IsSecretValue(guid) or type(guid) ~= "string" then return nil end
  local id = guid:match("^Creature%-%d+%-%d+%-%d+%-(%d+)%-")
  return id and tonumber(id)
end

local function IsDragonRank(rank)
  return rank == 2 or rank == 4
end

function Flow:SeedEliteMobCatalogFromDB(force, onDone)
  local function runDone()
    if type(onDone) == "function" then
      pcall(onDone)
    end
  end

  if (self.eliteMobCatalogSeeded or self.eliteMobCatalogSeeding) and not force then
    runDone()
    return 0
  end
  if not DB.mode and not DB:Init() then
    runDone()
    return 0
  end

  local npcIDs = DB:GetAllNpcIDs()
  if type(npcIDs) ~= "table" or #npcIDs == 0 then
    runDone()
    return 0
  end

  TheFlowDB.eliteMobCatalog = TheFlowDB.eliteMobCatalog or {}
  local index = 1
  local total = #npcIDs
  local added = 0
  local updated = false
  local BATCH = 400
  self.eliteMobCatalogSeeding = true

  local function finish()
    self.eliteMobCatalogSeeding = false
    self.eliteMobCatalogSeeded = true
    if updated and self.eliteMobFrame and self.eliteMobFrame:IsShown() then
      self:RenderEliteMobTable()
    end
    if updated then
      self:UpdateEliteMobMarkers()
    end
    runDone()
  end

  local function step()
    local stop = math.min(index + BATCH - 1, total)
    for i = index, stop do
      local npcID = npcIDs[i]
      local rank = DB:GetNpcRank(npcID)
      if IsDragonRank(rank) then
        local record = TheFlowDB.eliteMobCatalog[npcID]
        if type(record) ~= "table" then
          TheFlowDB.eliteMobCatalog[npcID] = {
            name = DB:GetNpcName(npcID),
            killed = false,
            rank = rank,
          }
          added = added + 1
          updated = true
        else
          if record.killed == nil then
            record.killed = false
            updated = true
          end
          if record.rank ~= rank then
            record.rank = rank
            updated = true
          end
          if not record.name or record.name == "" then
            local name = DB:GetNpcName(npcID)
            if name and name ~= "" then
              record.name = name
              updated = true
            end
          end
        end
      elseif TheFlowDB.eliteMobCatalog[npcID] ~= nil then
        TheFlowDB.eliteMobCatalog[npcID] = nil
        updated = true
      end
    end
    index = stop + 1
    if index <= total then
      if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
          local ok = pcall(step)
          if not ok then
            self.eliteMobCatalogSeeding = false
            runDone()
          end
        end)
      else
        step()
      end
    else
      finish()
    end
  end

  step()
  return added
end

function Flow:RecordEliteMobUnit(unit)
  if not unit or type(unit) ~= "string" then return end
  local okExists, exists = pcall(UnitExists, unit)
  if not okExists or not exists then return end

  local okClass, classification = pcall(UnitClassification, unit)
  if not okClass or IsSecretValue(classification) then return end
  local rank = ELITE_CLASSIFICATION_RANKS[classification]
  if not rank then return end

  local okGUID, guid = pcall(UnitGUID, unit)
  if not okGUID then return end
  local npcID = GetCreatureIDFromGUID(guid)
  if not npcID then return end

  TheFlowDB.eliteMobCatalog = TheFlowDB.eliteMobCatalog or {}
  local okName, unitName = pcall(UnitName, unit)
  if not okName or IsSecretValue(unitName) then unitName = nil end
  local name = (unitName and unitName ~= "" and unitName) or DB:GetNpcName(npcID)

  local record = TheFlowDB.eliteMobCatalog[npcID]
  local changed = false
  if type(record) ~= "table" then
    record = { name = name, killed = false, rank = rank }
    TheFlowDB.eliteMobCatalog[npcID] = record
    changed = true
  else
    if name and name ~= "" and record.name ~= name then
      record.name = name
      changed = true
    end
    if record.rank ~= rank then
      record.rank = rank
      changed = true
    end
  end

  local okDead, isDead = pcall(UnitIsDead, unit)
  if not okDead or IsSecretValue(isDead) then isDead = false end
  local okTap, isTapDenied = pcall(UnitIsTapDenied, unit)
  if not okTap or IsSecretValue(isTapDenied) then isTapDenied = false end

  if isDead then
    if (playerTaggedEliteMobs[guid] or not isTapDenied) and not record.killed then
      record.killed = true
      changed = true
    end
    playerTaggedEliteMobs[guid] = nil
  elseif not isTapDenied then
    local okCombat, inCombat = pcall(UnitAffectingCombat, unit)
    if okCombat and not IsSecretValue(inCombat) and inCombat then
      playerTaggedEliteMobs[guid] = true
    elseif unit == "target" then
      playerTaggedEliteMobs[guid] = true
    end
  end

  if changed and self.eliteMobFrame and self.eliteMobFrame:IsShown() then
    self:RenderEliteMobTable()
  end
  if changed then self:UpdateEliteMobMarkers() end
end

function Flow:RecordEliteMobKill(guid, name)
  local npcID = GetCreatureIDFromGUID(guid)
  local record = npcID and TheFlowDB.eliteMobCatalog and TheFlowDB.eliteMobCatalog[npcID]
  if type(record) ~= "table" then return end
  local changed = (record.killed ~= true)
  record.killed = true
  if name and not IsSecretValue(name) and name ~= "" and record.name ~= name then
    record.name = name
    changed = true
  end
  if changed and self.eliteMobFrame and self.eliteMobFrame:IsShown() then
    self:RenderEliteMobTable()
  end
  if changed then self:UpdateEliteMobMarkers() end
end

function Flow:CheckEliteMobLootSources()
  if type(GetNumLootItems) ~= "function" or type(GetLootSourceInfo) ~= "function" then
    self:RecordEliteMobUnit("target")
    return
  end
  local okNum, numItems = pcall(GetNumLootItems)
  if not okNum or IsSecretValue(numItems) or type(numItems) ~= "number" then return end
  for slot = 1, numItems do
    local okSrc, srcInfo = pcall(function() return { GetLootSourceInfo(slot) } end)
    if okSrc and type(srcInfo) == "table" then
      for i = 1, #srcInfo, 2 do
        local guid = srcInfo[i]
        if guid then
          self:RecordEliteMobKill(guid)
          playerTaggedEliteMobs[guid] = nil
        end
      end
    end
  end
  self:RecordEliteMobUnit("target")
end

function Flow:SetEliteMobKilled(npcID, killed)
  local record = TheFlowDB.eliteMobCatalog and TheFlowDB.eliteMobCatalog[npcID]
  if type(record) ~= "table" then return end
  record.killed = killed and true or false
  if self.eliteMobFrame and self.eliteMobFrame:IsShown() then
    self:RenderEliteMobTable()
  end
  self:UpdateEliteMobMarkers()
end

local function IsNpcHostileToPlayer(npcID)
  local fac = DB:GetNpcFaction(npcID)
  if not fac or fac == "" then
    return true
  end
  if fac == "AH" then
    return false
  end
  local pFac = (UnitFactionGroup and UnitFactionGroup("player")) or playerFaction
  if pFac == "Alliance" then
    return fac:find("A") == nil
  elseif pFac == "Horde" then
    return fac:find("H") == nil
  end
  return false
end

local ELITE_PORTRAIT_SIZE = 40
local eliteMobTooltipCard
local ELITE_RANK_LABELS = {
  [1] = "Elite",
  [2] = "Rare Elite",
  [3] = "Boss",
  [4] = "Rare",
}

local function GetEliteRankColorHex(rank)
  return (rank == 2 or rank == 4) and "|cffffffff" or "|cffffd100"
end

local function GetEliteRankColorRGB(rank)
  if rank == 2 or rank == 4 then
    return 1.0, 1.0, 1.0
  end
  return 1.0, 0.82, 0.0
end

local function FormatNpcLevelText(info, rank)
  local minL = info and tonumber(info.minLevel)
  local maxL = info and tonumber(info.maxLevel)
  if minL and minL > 0 and maxL and maxL > 0 then
    if minL == maxL then
      return tostring(minL)
    end
    return string.format("%d-%d", minL, maxL)
  elseif minL and minL > 0 then
    return tostring(minL)
  elseif maxL and maxL > 0 then
    return tostring(maxL)
  elseif rank == 3 then
    return "??"
  end
  return "?"
end

local function ApplyStaticMobPortrait(model, npcID)
  if not model or not npcID then return end
  if model._theFlowNpcID == npcID then return end
  model._theFlowNpcID = npcID
  pcall(function()
    model:ClearModel()
    model:SetCreature(npcID)
    model:SetPortraitZoom(1)
    model:SetPosition(0, 0, 0)
    model:SetFacing(0)
    if model.SetPaused then
      model:SetPaused(true)
    end
    if model.FreezeAnimation then
      model:FreezeAnimation(0, 0, 0)
    end
  end)
end

local function CreatePortraitLevelBadge(parentFrame, portraitFrame)
  local badge = CreateFrame("Frame", nil, parentFrame)
  badge:SetSize(28, 13)
  badge:SetPoint("BOTTOMRIGHT", portraitFrame, "BOTTOMRIGHT", 2, -2)
  badge:SetFrameLevel(portraitFrame:GetFrameLevel() + 3)
  badge.bg = badge:CreateTexture(nil, "BACKGROUND")
  badge.bg:SetAllPoints()
  badge.bg:SetColorTexture(0.05, 0.06, 0.08, 0.92)
  badge.border = badge:CreateTexture(nil, "BORDER")
  badge.border:SetPoint("TOPLEFT", -1, 1)
  badge.border:SetPoint("BOTTOMRIGHT", 1, -1)
  badge.border:SetColorTexture(1.0, 0.82, 0.0, 0.9)
  badge.bg:SetDrawLayer("BACKGROUND", 2)
  badge.border:SetDrawLayer("BACKGROUND", 1)
  badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  badge.text:SetPoint("CENTER", 0, 0)
  badge.text:SetShadowOffset(0, 0)
  badge.text:SetShadowColor(0, 0, 0, 0)
  return badge
end

local function UpdatePortraitLevelBadge(badge, info, rank)
  if not badge then return end
  local r, g, b, isFilled
  if rank == 2 or rank == 4 then
    -- Rare / Rare Elite (silver): solid white fill/border, tooltip bg text
    r, g, b, isFilled = 1.0, 1.0, 1.0, true
  elseif rank == 1 or rank == 3 then
    -- Elite / Boss (gold): solid gold fill/border, tooltip bg text
    r, g, b, isFilled = 1.0, 0.82, 0.0, true
  else
    -- Normal: grey border only (no color fill), grey text
    r, g, b, isFilled = 0.65, 0.65, 0.65, false
  end
  local lvlText = FormatNpcLevelText(info, rank)
  if isFilled then
    badge.bg:SetColorTexture(r, g, b, 0.95)
    badge.text:SetTextColor(0.06, 0.07, 0.09, 1)
  else
    badge.bg:SetColorTexture(0.06, 0.07, 0.09, 0.97)
    badge.text:SetTextColor(r, g, b, 1)
  end
  badge.border:ClearAllPoints()
  badge.border:SetPoint("TOPLEFT", -1, 1)
  badge.border:SetPoint("BOTTOMRIGHT", 1, -1)
  badge.border:SetColorTexture(r, g, b, 0.95)
  badge.text:SetText(lvlText)
  local w = math.max(18, (badge.text:GetStringWidth() or 14) + 6)
  badge:SetWidth(w)
  badge:Show()
end

local function ShowEliteMobDBTooltip(owner, npcID, record)
  if not owner or not npcID then return end
  local info = DB:GetNpcInfo(npcID) or {}
  local rank = (record and IsDragonRank(record.rank) and record.rank) or info.rank
  local colorHex = GetEliteRankColorHex(rank)
  local name = (record and record.name) or info.name or DB:GetNpcName(npcID)
  local rankLabel = ELITE_RANK_LABELS[rank] or "Elite"
  local isKilled = record and record.killed == true

  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(colorHex .. name .. "|r")
  if type(info.subName) == "string" and info.subName ~= "" then
    GameTooltip:AddLine("|cffd1d5db<" .. info.subName .. ">|r")
  end
  GameTooltip:AddDoubleLine("Rank:", colorHex .. rankLabel .. "|r", 0.75, 0.75, 0.75)
  GameTooltip:AddDoubleLine("Level:", colorHex .. FormatNpcLevelText(info, rank) .. "|r", 0.75, 0.75, 0.75)
  GameTooltip:AddDoubleLine(
    "Status:",
    isKilled and ("|cff9ca3af" .. L.ELITE_MOBS_KILLED .. "|r") or ("|cffff5555" .. L.ELITE_MOBS_NOT_KILLED .. "|r"),
    0.75, 0.75, 0.75
  )

  local fac = info.friendlyToFaction
  local facText = "Hostile (A/H)"
  if fac == "AH" then
    facText = "Friendly (A/H)"
  elseif fac == "A" then
    facText = "Friendly to Alliance"
  elseif fac == "H" then
    facText = "Friendly to Horde"
  end
  GameTooltip:AddDoubleLine("Reaction:", facText, 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
  if type(info.factionID) == "number" and info.factionID > 0 then
    GameTooltip:AddDoubleLine("Faction ID:", tostring(info.factionID), 0.75, 0.75, 0.75, 0.85, 0.85, 0.85)
  end

  if type(info.zoneID) == "number" and info.zoneID > 0 then
    local zName = DB:GetZoneDisplayName(info.zoneID, DB:GetUiMapID(info.zoneID))
    GameTooltip:AddDoubleLine("Primary Zone:", zName or tostring(info.zoneID), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
  end

  if type(info.spawns) == "table" then
    local totalSpawns = 0
    local zoneLines = {}
    for zoneID, coords in pairs(info.spawns) do
      if type(coords) == "table" and #coords > 0 then
        totalSpawns = totalSpawns + #coords
        local numericZoneID = tonumber(zoneID) or zoneID
        local zName = (type(numericZoneID) == "number" and DB:GetZoneDisplayName(numericZoneID, DB:GetUiMapID(numericZoneID))) or tostring(zoneID)
        local cList = {}
        for i = 1, math.min(#coords, 4) do
          local c = coords[i]
          if type(c) == "table" and tonumber(c[1]) and tonumber(c[2]) then
            local x, y = tonumber(c[1]), tonumber(c[2])
            if x <= 1 and y <= 1 then x, y = x * 100, y * 100 end
            cList[#cList + 1] = string.format("%.1f, %.1f", x, y)
          end
        end
        local suffix = (#coords > 4) and string.format(" (+%d)", #coords - 4) or ""
        zoneLines[#zoneLines + 1] = string.format("  %s: %s%s", zName, table.concat(cList, "; "), suffix)
      end
    end
    if totalSpawns > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(string.format("|cffffd100Spawns (%d):|r", totalSpawns))
      for i = 1, math.min(#zoneLines, 6) do
        GameTooltip:AddLine(zoneLines[i], 0.85, 0.85, 0.85)
      end
      if #zoneLines > 6 then
        GameTooltip:AddLine(string.format("  ... (+%d more zones)", #zoneLines - 6), 0.65, 0.65, 0.65)
      end
    end
  end

  local function addQuestList(label, questIDs)
    if type(questIDs) ~= "table" or #questIDs == 0 then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cffffd100" .. label .. ":|r")
    for i = 1, math.min(#questIDs, 5) do
      local qid = questIDs[i]
      local q = DB:GetQuest(qid)
      local qName = (q and q.name) or ("Quest #" .. tostring(qid))
      GameTooltip:AddLine("  " .. qName, 0.9, 0.9, 0.9)
    end
    if #questIDs > 5 then
      GameTooltip:AddLine(string.format("  ... (+%d more)", #questIDs - 5), 0.65, 0.65, 0.65)
    end
  end
  addQuestList("Starts Quests", info.questStarts)
  addQuestList("Ends Quests", info.questEnds)

  if type(info.npcFlags) == "number" and info.npcFlags > 0 then
    GameTooltip:AddDoubleLine("NPC Flags:", tostring(info.npcFlags), 0.75, 0.75, 0.75, 0.75, 0.75, 0.75)
  end

  GameTooltip:Show()
end

local function ShowEliteMobPinTooltip(marker)
  if not marker or not marker.npcID then return end
  if not eliteMobTooltipCard then
    local card = CreateFrame("Frame", "TheFlowEliteMobTooltipCard", UIParent, "BackdropTemplate")
    card:SetSize(230, 74)
    card:SetFrameStrata("TOOLTIP")
    card:SetClampedToScreen(true)
    if card.SetBackdrop then
      card:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
      })
      card:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
      card:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
    end

    local portraitBg = card:CreateTexture(nil, "BACKGROUND")
    portraitBg:SetSize(ELITE_PORTRAIT_SIZE, ELITE_PORTRAIT_SIZE)
    portraitBg:SetPoint("LEFT", 10, 0)
    portraitBg:SetColorTexture(0.12, 0.14, 0.18, 0.9)

    local portrait = CreateFrame("PlayerModel", nil, card)
    portrait:SetSize(ELITE_PORTRAIT_SIZE, ELITE_PORTRAIT_SIZE)
    portrait:SetPoint("LEFT", 10, 0)
    card.portrait = portrait
    card.levelBadge = CreatePortraitLevelBadge(card, portrait)

    card.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    card.name:SetPoint("TOPLEFT", portrait, "TOPRIGHT", 10, 6)
    card.name:SetWidth(158)
    card.name:SetJustifyH("LEFT")

    card.rank = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.rank:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
    card.rank:SetWidth(158)
    card.rank:SetJustifyH("LEFT")

    card.status = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.status:SetPoint("TOPLEFT", card.rank, "BOTTOMLEFT", 0, -3)
    card.status:SetWidth(158)
    card.status:SetJustifyH("LEFT")

    card.coords = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.coords:SetPoint("TOPLEFT", card.status, "BOTTOMLEFT", 0, -3)
    card.coords:SetWidth(158)
    card.coords:SetJustifyH("LEFT")

    eliteMobTooltipCard = card
  end

  local card = eliteMobTooltipCard
  local info = DB:GetNpcInfo(marker.npcID)
  local colorHex = GetEliteRankColorHex(marker.mobRank)
  local rankText = ELITE_RANK_LABELS[marker.mobRank] or "Elite"

  card.name:SetText(colorHex .. (marker.mobName or "") .. "|r")
  card.rank:SetText(colorHex .. rankText .. "|r")
  card.status:SetText(marker.isKilled and ("|cff9ca3af" .. L.ELITE_MOBS_KILLED .. "|r")
    or ("|cffff5555" .. L.ELITE_MOBS_NOT_KILLED .. "|r"))
  if marker.coordX and marker.coordY then
    card.coords:SetText(string.format("%.1f, %.1f", marker.coordX, marker.coordY))
  else
    card.coords:SetText("")
  end

  ApplyStaticMobPortrait(card.portrait, marker.npcID)
  UpdatePortraitLevelBadge(card.levelBadge, info, marker.mobRank)

  card:Show()

  ShowEliteMobHoverSpawns(marker)
  card:ClearAllPoints()
  local screenHeight = (UIParent and UIParent:GetHeight()) or (GetScreenHeight and GetScreenHeight()) or 768
  local offset = math.floor(screenHeight * 0.07 + 0.5)
  local mcx, mcy = marker:GetCenter()
  local mScale = (marker.GetEffectiveScale and marker:GetEffectiveScale()) or 1
  local pcx, pcy = UIParent and UIParent:GetCenter()
  local pScale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
  local ax, ay
  if mcx and mcy then
    ax, ay = mcx * mScale, mcy * mScale
  elseif GetCursorPosition then
    ax, ay = GetCursorPosition()
  end
  if ax and ay and pcx and pcy then
    local dx = ax - (pcx * pScale)
    local dy = ay - (pcy * pScale)
    if math.abs(dx) >= math.abs(dy) then
      if dx < 0 then
        -- Dot is on the left side: place tooltip to the right (toward center)
        card:SetPoint("LEFT", marker, "RIGHT", offset, 0)
      else
        -- Dot is on the right side: place tooltip to the left (toward center)
        card:SetPoint("RIGHT", marker, "LEFT", -offset, 0)
      end
    else
      if dy > 0 then
        -- Dot is in the top half: place tooltip below (toward center)
        card:SetPoint("TOP", marker, "BOTTOM", 0, -offset)
      else
        -- Dot is in the bottom half: place tooltip above (toward center)
        card:SetPoint("BOTTOM", marker, "TOP", 0, offset)
      end
    end
  else
    card:SetPoint("LEFT", marker, "RIGHT", offset, 0)
  end
end

local eliteHoverDots = {}
local eliteHoverLines = {}
local eliteMapMarkerCount = 0

local function HideEliteMobHoverSpawns()
  for i = 1, #eliteHoverDots do
    eliteHoverDots[i]:Hide()
  end
  for i = 1, #eliteHoverLines do
    eliteHoverLines[i]:Hide()
  end
  for i = 1, eliteMapMarkerCount do
    if eliteMapMarkers[i] then
      eliteMapMarkers[i]:Show()
    end
  end
end

function ShowEliteMobHoverSpawns(marker)
  HideEliteMobHoverSpawns()
  if not marker or not marker.npcID or not eliteMapOverlay then return end
  for i = 1, eliteMapMarkerCount do
    local other = eliteMapMarkers[i]
    if other and other ~= marker then
      other:Hide()
    end
  end
  local canvas = GetWorldMapCanvas()
  if not canvas or IsForbiddenFrame(canvas) or not canvas.GetWidth then return end
  local okW, canvasWidth = pcall(canvas.GetWidth, canvas)
  local okH, canvasHeight = pcall(canvas.GetHeight, canvas)
  if not okW or not okH or not canvasWidth or not canvasHeight or canvasWidth <= 0 or canvasHeight <= 0 then return end

  local mapID = nil
  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.GetMapID then
    local okMap, resMapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
    if okMap then mapID = resMapID end
  end
  if not mapID then return end

  local spawns = DB:GetNpcSpawns(marker.npcID)
  if type(spawns) ~= "table" then return end

  local points = {}
  for zoneID, coords in pairs(spawns) do
    local numericZoneID = tonumber(zoneID) or zoneID
    if not (type(numericZoneID) == "number" and DB:IsDungeonArea(numericZoneID)) then
      local spawnMapID = (type(numericZoneID) == "number" and DB:GetUiMapID(numericZoneID)) or numericZoneID
      if (numericZoneID == mapID or spawnMapID == mapID) and type(coords) == "table" then
        for _, coord in ipairs(coords) do
          if type(coord) == "table" then
            local x, y = tonumber(coord[1]), tonumber(coord[2])
            if x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
              if x <= 1 and y <= 1 then
                x, y = x * 100, y * 100
              end
              points[#points + 1] = { x = x, y = y }
            end
          end
        end
      end
    end
  end

  if #points <= 1 then return end

  local isKilled = marker.isKilled
  local dotR, dotG, dotB, dotA = 1, 0.35, 0.2, 0.85
  local lineR, lineG, lineB, lineA = 1, 0.45, 0.2, 0.45
  if isKilled then
    dotR, dotG, dotB, dotA = 0.2, 0.85, 0.35, 0.85
    lineR, lineG, lineB, lineA = 0.2, 0.85, 0.35, 0.45
  end

  local minX, minY, maxX, maxY
  for i, pt in ipairs(points) do
    local px = (pt.x / 100) * canvasWidth
    local py = (pt.y / 100) * canvasHeight
    if not minX or px < minX then minX = px end
    if not maxX or px > maxX then maxX = px end
    if not minY or py < minY then minY = py end
    if not maxY or py > maxY then maxY = py end

    local dot = eliteHoverDots[i]
    if not dot then
      dot = eliteMapOverlay:CreateTexture(nil, "ARTWORK")
      dot:SetSize(8, 8)
      dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
      eliteHoverDots[i] = dot
    end
    dot:ClearAllPoints()
    dot:SetPoint("CENTER", canvas, "TOPLEFT", px, -py)
    dot:SetVertexColor(dotR, dotG, dotB, dotA)
    dot:Show()
  end

  if eliteMapOverlay.CreateLine then
    for i = 1, #points - 1 do
      local a, b = points[i], points[i + 1]
      local line = eliteHoverLines[i]
      if not line then
        line = eliteMapOverlay:CreateLine(nil, "BACKGROUND")
        line:SetThickness(1.5)
        eliteHoverLines[i] = line
      end
      line:SetColorTexture(lineR, lineG, lineB, lineA)
      line:SetStartPoint("TOPLEFT", canvas, (a.x / 100) * canvasWidth, -(a.y / 100) * canvasHeight)
      line:SetEndPoint("TOPLEFT", canvas, (b.x / 100) * canvasWidth, -(b.y / 100) * canvasHeight)
      line:Show()
    end
  end

  return minX, minY, maxX, maxY, canvas, canvasWidth, canvasHeight
end

local function HideEliteMobPinTooltip()
  if eliteMobTooltipCard then
    eliteMobTooltipCard:Hide()
  end
  HideEliteMobHoverSpawns()
end

function Flow:UpdateEliteMobMarkers()
  HideEliteMobHoverSpawns()
  local canvas = GetWorldMapCanvas()
  if not canvas or IsForbiddenFrame(canvas) or not canvas.GetWidth then
    if eliteMapOverlay then eliteMapOverlay:Hide() end
    return
  end
  local okW, canvasWidth = pcall(canvas.GetWidth, canvas)
  local okH, canvasHeight = pcall(canvas.GetHeight, canvas)
  if not okW or not okH or not canvasWidth or not canvasHeight or canvasWidth <= 0 or canvasHeight <= 0 then
    if eliteMapOverlay then eliteMapOverlay:Hide() end
    return
  end

  if not eliteMapOverlay then
    eliteMapOverlay = CreateFrame("Frame", nil, canvas)
    eliteMapOverlay:SetFrameStrata("FULLSCREEN")
    eliteMapOverlay:SetFrameLevel(970)
  end
  eliteMapOverlay:SetParent(canvas)
  eliteMapOverlay:SetAllPoints(canvas)
  if not canvas._theFlowEliteMobSizeHooked and canvas.HookScript then
    canvas._theFlowEliteMobSizeHooked = true
    canvas:HookScript("OnSizeChanged", function()
      Flow:UpdateEliteMobMarkers()
    end)
  end
  if not TheFlowDB.showEliteMobMapMarkers then
    eliteMapOverlay:Hide()
    return
  end
  eliteMapOverlay:Show()

  local mapID = nil
  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.GetMapID then
    local okMap, resMapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
    if okMap then mapID = resMapID end
  end
  local showKilled = (TheFlowDB.showKilledEliteMobs ~= false)
  local showUnkilled = (TheFlowDB.showUnkilledEliteMobs ~= false)
  local focusedNpcID = self.focusedEliteMobNpcID

  local markerIndex = 0
  for npcID, record in pairs(TheFlowDB.eliteMobCatalog or {}) do
    if type(npcID) == "number" and type(record) == "table" then
      local isFocused = (focusedNpcID ~= nil and npcID == focusedNpcID)
      local shouldCheck = (focusedNpcID == nil) or isFocused
      if shouldCheck then
        local rank = record.rank
        if not IsDragonRank(rank) then
          rank = DB:GetNpcRank(npcID)
          if IsDragonRank(rank) then
            record.rank = rank
          end
        end
        local isKilled = (record.killed == true)
        local passesFilter = isFocused or (isKilled and showKilled) or ((not isKilled) and showUnkilled)
        if IsDragonRank(rank) and IsNpcHostileToPlayer(npcID) and passesFilter then
          local spawns = DB:GetNpcSpawns(npcID)
          if type(spawns) == "table" then
            local drawn = false
            for zoneID, coords in pairs(spawns) do
              if drawn and not isFocused then break end
              local numericZoneID = tonumber(zoneID) or zoneID
              local spawnMapID = (type(numericZoneID) == "number" and DB:GetUiMapID(numericZoneID)) or numericZoneID
              if mapID and (numericZoneID == mapID or spawnMapID == mapID) and type(coords) == "table" then
                for _, coord in ipairs(coords) do
                  if type(coord) == "table" and tonumber(coord[1]) and tonumber(coord[2]) then
                    local x, y = tonumber(coord[1]), tonumber(coord[2])
                    if x <= 1 and y <= 1 then
                      x, y = x * 100, y * 100
                    end
                    markerIndex = markerIndex + 1
                    local marker = eliteMapMarkers[markerIndex]
                    if not marker then
                      marker = CreateFrame("Button", nil, eliteMapOverlay)
                      marker:SetSize(12, 12)
                      marker:EnableMouse(true)
                      local tex = marker:CreateTexture(nil, "OVERLAY")
                      tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                      tex:SetAllPoints(marker)
                      marker.tex = tex
                      marker:SetScript("OnEnter", ShowEliteMobPinTooltip)
                      marker:SetScript("OnLeave", HideEliteMobPinTooltip)
                      eliteMapMarkers[markerIndex] = marker
                    end
                    marker.npcID = npcID
                    marker.mobName = record.name or DB:GetNpcName(npcID)
                    marker.mobRank = rank
                    marker.isKilled = isKilled
                    marker.coordX = x
                    marker.coordY = y
                    marker:ClearAllPoints()
                    marker:SetPoint("CENTER", canvas, "TOPLEFT", (x / 100) * canvasWidth, -(y / 100) * canvasHeight)
                    if isKilled then
                      marker.tex:SetVertexColor(0.2, 0.85, 0.35, 1)
                    else
                      marker.tex:SetVertexColor(1, 0, 0, 1)
                    end
                    marker:Show()
                    drawn = true
                    if not isFocused then
                      break
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  eliteMapMarkerCount = markerIndex
  for i = markerIndex + 1, #eliteMapMarkers do
    eliteMapMarkers[i]:Hide()
  end
end

local function SetBlobFrameState(frame, disableArea)
  if type(frame) ~= "table" or IsForbiddenFrame(frame) then return end
  if not frame._theFlowBlobHooked and type(frame.Show) == "function" then
    frame._theFlowBlobHooked = true
    hooksecurefunc(frame, "Show", function(f)
      if IsForbiddenFrame(f) then return end
      if TheFlowDB and TheFlowDB.disableBlizzardAreaHighlights then
        pcall(f.SetAlpha, f, 0)
        pcall(f.Hide, f)
      end
    end)
  end
  if disableArea then
    if frame.SetAlpha then pcall(frame.SetAlpha, frame, 0) end
    if frame.Hide then pcall(frame.Hide, frame) end
  else
    if frame.SetAlpha then pcall(frame.SetAlpha, frame, 1) end
  end
end

function Flow:ApplyBlizzardAreaHighlightSetting()
  local disableArea = TheFlowDB and TheFlowDB.disableBlizzardAreaHighlights and true or false

  if SetCVar then
    pcall(SetCVar, "questPOI", disableArea and "0" or "1")
  end

  local blobFrames = {
    _G.QuestBlobOverlay,
    _G.WorldMapBlobFrame,
    _G.QuestPOIFrame,
    _G.WorldMapFrame and _G.WorldMapFrame.QuestBlobFrame,
  }
  for _, bf in ipairs(blobFrames) do
    SetBlobFrameState(bf, disableArea)
  end

  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) then
    if WorldMapFrame.dataProviders then
      for provider in pairs(WorldMapFrame.dataProviders) do
        if type(provider) == "table" then
          local okTpl, tpl = pcall(function()
            return provider.pinTemplate or (type(provider.GetPinTemplate) == "function" and provider:GetPinTemplate() or nil)
          end)
          local isBlobProvider = (okTpl and tpl == "QuestBlobPinTemplate")
            or (provider.QuestBlobPin ~= nil)
          if isBlobProvider then
            if provider.SetActive then
              pcall(provider.SetActive, provider, not disableArea)
            end
            if disableArea and provider.RemoveAllData then
              pcall(provider.RemoveAllData, provider)
            elseif not disableArea and provider.RefreshAllData then
              pcall(provider.RefreshAllData, provider)
            end
          end
        end
      end
    end

    if WorldMapFrame.pinPools and WorldMapFrame.pinPools["QuestBlobPinTemplate"] then
      for pin in WorldMapFrame.pinPools["QuestBlobPinTemplate"]:EnumerateActive() do
        SetBlobFrameState(pin, disableArea)
      end
    end

    if WorldMapFrame.EnumeratePinsByTemplate then
      local ok, iter, state, init = pcall(WorldMapFrame.EnumeratePinsByTemplate, WorldMapFrame, "QuestBlobPinTemplate")
      if ok and iter then
        for pin in iter, state, init do
          SetBlobFrameState(pin, disableArea)
        end
      end
    end
  end
end

function Flow:ApplyBlizzardTrackerVisibility()
  local show = (TheFlowDB.showBlizzardTracker ~= false)
  local trackers = {
    _G.ObjectiveTrackerFrame,
    _G.QuestWatchFrame,
  }
  for _, frame in ipairs(trackers) do
    if type(frame) == "table" and not IsForbiddenFrame(frame) then
      if not frame._theFlowHooked and type(frame.Show) == "function" then
        frame._theFlowHooked = true
        hooksecurefunc(frame, "Show", function(f)
          if IsForbiddenFrame(f) then return end
          if TheFlowDB and TheFlowDB.showBlizzardTracker == false then
            pcall(f.Hide, f)
          end
        end)
      end
      if show then
        if frame.Show then pcall(frame.Show, frame) end
      else
        if frame.Hide then pcall(frame.Hide, frame) end
      end
    end
  end
end

local function EnsureMapHooks()
  if mapHooksInstalled then return end
  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) then
    mapHooksInstalled = true
    WorldMapFrame:HookScript("OnShow", function()
      Flow:ApplyBlizzardAreaHighlightSetting()
      Flow:UpdateEliteMobMarkers()
    end)
    WorldMapFrame:HookScript("OnHide", function()
      Flow.focusedEliteMobNpcID = nil
      Flow.focusedEliteMobMapID = nil
      HideEliteMobPinTooltip()
    end)
    if WorldMapFrame.SetMapID then
      hooksecurefunc(WorldMapFrame, "SetMapID", function(_, newMapID)
        if Flow.focusedEliteMobNpcID and Flow.focusedEliteMobMapID and newMapID and newMapID ~= Flow.focusedEliteMobMapID then
          Flow.focusedEliteMobNpcID = nil
          Flow.focusedEliteMobMapID = nil
        end
        Flow:ApplyBlizzardAreaHighlightSetting()
        Flow:UpdateEliteMobMarkers()
      end)
    end
    if WorldMapFrame.OnMapChanged then
      hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
        if Flow.focusedEliteMobNpcID and Flow.focusedEliteMobMapID and WorldMapFrame.GetMapID then
          local okMap, curMapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
          if okMap and curMapID and curMapID ~= Flow.focusedEliteMobMapID then
            Flow.focusedEliteMobNpcID = nil
            Flow.focusedEliteMobMapID = nil
          end
        end
        Flow:ApplyBlizzardAreaHighlightSetting()
        Flow:UpdateEliteMobMarkers()
      end)
    end
  end
end

function Flow:ApplyDefaultAnchor()
  TheFlowDB.point = "TOPLEFT"
  TheFlowDB.relPoint = "TOPLEFT"
  TheFlowDB.x = 0
  TheFlowDB.y = 0
  self:ClearAllPoints()
  self:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
end

function Flow:ClearMapHighlight()
  for _, cell in ipairs(mapAreaFills) do
    cell:Hide()
  end
  if mapAreaOverlay then
    mapAreaOverlay:Hide()
  end
  if highlightedQuestID and type(_G.QuestieMap) == "table" and type(_G.QuestieMap.questIdFrames) == "table" then
    local frames = _G.QuestieMap.questIdFrames[highlightedQuestID]
    if type(frames) == "table" then
      for _, frameName in pairs(frames) do
        local f = (type(frameName) == "string") and _G[frameName] or frameName
        if type(f) == "table" and not IsForbiddenFrame(f) and f.SetScale then
          pcall(f.SetScale, f, 1.0)
          if f.texture and f.texture.SetVertexColor then
            pcall(f.texture.SetVertexColor, f.texture, 1, 1, 1, 1)
          end
        end
      end
    end
  end

  if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID and highlightedQuestID then
    pcall(C_SuperTrack.SetSuperTrackedQuestID, prevSuperTrackedQuestID or 0)
  end

  highlightedQuestID = nil
  prevSuperTrackedQuestID = nil
end

function Flow:HighlightQuestOnMap(q, forceOpenMap)
  if forceOpenMap then
    if C_Map and C_Map.OpenWorldMap and q and q.uiMapID then
      pcall(C_Map.OpenWorldMap, q.uiMapID)
    else
      if ToggleWorldMap and not SafeIsShown(WorldMapFrame) then
        pcall(ToggleWorldMap)
      elseif WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.Show then
        pcall(WorldMapFrame.Show, WorldMapFrame)
      end
      if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.SetMapID and q and type(q.uiMapID) == "number" then
        local mapInfo = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(q.uiMapID)
        if mapInfo then
          pcall(WorldMapFrame.SetMapID, WorldMapFrame, q.uiMapID)
        end
      end
    end
    self:ApplyBlizzardAreaHighlightSetting()
  end

  self:ClearMapHighlight()
  if not q then
    return
  end

  highlightedQuestID = q.questID

  if (q.status == "InProgress" or q.status == "TurnIn" or q.status == "Failed") and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
    if C_SuperTrack.GetSuperTrackedQuestID then
      prevSuperTrackedQuestID = C_SuperTrack.GetSuperTrackedQuestID()
    end
    pcall(C_SuperTrack.SetSuperTrackedQuestID, q.questID)
  end

  if type(_G.QuestieMap) == "table" and type(_G.QuestieMap.questIdFrames) == "table" then
    local frames = _G.QuestieMap.questIdFrames[q.questID]
    if type(frames) == "table" then
      for _, frameName in pairs(frames) do
        local f = (type(frameName) == "string") and _G[frameName] or frameName
        if type(f) == "table" and not IsForbiddenFrame(f) and f.SetScale then
          pcall(f.SetScale, f, 1.45)
          if f.texture and f.texture.SetVertexColor then
            pcall(f.texture.SetVertexColor, f.texture, 0.2, 1.0, 0.35, 1.0)
          end
        end
      end
    end
  end

  local canvas = GetWorldMapCanvas()
  if not canvas or IsForbiddenFrame(canvas) then
    return
  end

  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.GetMapID and q.uiMapID and WorldMapFrame:GetMapID() ~= q.uiMapID then
    return
  end

  local cw = canvas:GetWidth()
  local ch = canvas:GetHeight()
  if not cw or cw <= 0 or not ch or ch <= 0 then
    return
  end

  -- Merge the quest's own area coords + chain-locked quest area coords (amber tint for chain-locked)
  local areaCoords = {}
  local lockedOnly = (q.status == "ChainLocked")
  for _, pt in ipairs(q.mapCoords or {}) do
    areaCoords[#areaCoords + 1] = { x = pt.x, y = pt.y, locked = lockedOnly }
  end
  for _, pt in ipairs(q.chainLockedCoords or {}) do
    areaCoords[#areaCoords + 1] = { x = pt.x, y = pt.y, locked = true }
  end

  if #areaCoords > 0 then
    if not mapAreaOverlay then
      mapAreaOverlay = CreateFrame("Frame", nil, canvas)
      mapAreaOverlay:SetAllPoints(canvas)
      mapAreaOverlay:SetFrameStrata("FULLSCREEN")
      mapAreaOverlay:SetFrameLevel(960)
    end
    mapAreaOverlay:SetParent(canvas)
    mapAreaOverlay:SetAllPoints(canvas)
    mapAreaOverlay:Show()

    -- blue area highlight (50% transparent)
    local r, g, b, a = 0.00, 0.35, 1.00, 0.50

    -- finer grid + soft (feathered) rim so the edges of the area are smooth instead of blocky
    local GRID_COLS = 200
    local GRID_ROWS = 134
    local RADIUS_X = 3.2
    local RADIUS_Y = 4.6
    local INNER = 0.78  -- fully opaque up to this fraction of the radius
    local OUTER = 1.12  -- fades to transparent at this fraction
    local filledCells = {}

    for _, pt in ipairs(areaCoords) do
      local cMin = math.max(1, math.floor(((pt.x - RADIUS_X * OUTER) / 100) * GRID_COLS))
      local cMax = math.min(GRID_COLS, math.ceil(((pt.x + RADIUS_X * OUTER) / 100) * GRID_COLS))
      local rMin = math.max(1, math.floor(((pt.y - RADIUS_Y * OUTER) / 100) * GRID_ROWS))
      local rMax = math.min(GRID_ROWS, math.ceil(((pt.y + RADIUS_Y * OUTER) / 100) * GRID_ROWS))
      for gy = rMin, rMax do
        local cyPct = ((gy - 0.5) / GRID_ROWS) * 100
        local dyNorm = (cyPct - pt.y) / RADIUS_Y
        for gx = cMin, cMax do
          local cxPct = ((gx - 0.5) / GRID_COLS) * 100
          local dxNorm = (cxPct - pt.x) / RADIUS_X
          local d = math.sqrt(dxNorm * dxNorm + dyNorm * dyNorm)
          if d < OUTER then
            local t = (d - INNER) / (OUTER - INNER)
            if t < 0 then t = 0 end
            local f = 1 - t * t * (3 - 2 * t) -- smoothstep falloff
            if f > 0.03 then
              local key = gy * 1000 + gx
              local existing = filledCells[key]
              if existing then
                if f > existing.f then existing.f = f end -- overlapping points merge without darker seams
                if not pt.locked then existing.locked = false end
              else
                filledCells[key] = { gx = gx, gy = gy, f = f, locked = pt.locked and true or false }
              end
            end
          end
        end
      end
    end

    local cellIdx = 0
    for _, cell in pairs(filledCells) do
      cellIdx = cellIdx + 1
      local tex = mapAreaFills[cellIdx]
      if not tex then
        tex = mapAreaOverlay:CreateTexture(nil, "ARTWORK")
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        if tex.SetSnapToPixelGrid then
          tex:SetSnapToPixelGrid(true)
          tex:SetTexelSnappingBias(0)
        end
        mapAreaFills[cellIdx] = tex
      end
      local xLeft = math.floor(((cell.gx - 1) / GRID_COLS) * cw + 0.5)
      local xRight = math.floor((cell.gx / GRID_COLS) * cw + 0.5)
      local yTop = math.floor(((cell.gy - 1) / GRID_ROWS) * ch + 0.5)
      local yBottom = math.floor((cell.gy / GRID_ROWS) * ch + 0.5)

      tex:SetParent(mapAreaOverlay)
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", xLeft, -yTop)
      tex:SetPoint("BOTTOMRIGHT", canvas, "TOPLEFT", xRight, -yBottom)
      if cell.locked then
        tex:SetVertexColor(1.0, 0.65, 0.0, 0.42 * cell.f)
      else
        tex:SetVertexColor(r, g, b, a * cell.f)
      end
      tex:Show()
    end
  end

end

function Flow:SetSpinnerMode(mode, duration)
  self.spinnerMode = mode
  self.spinnerDuration = duration or 4.0
  self.spinnerElapsed = 0
  if mode == "FAST" then
    self.spinnerAngle = 0
    if self.spinnerFrame then
      self.spinnerFrame:Show()
    end
  else
    if self.spinnerFrame then
      self.spinnerFrame:Hide()
    end
  end
end

function Flow:UpdateSpinnerVisual(elapsed)
  if not self.spinnerTex or self.spinnerMode ~= "FAST" then return end
  self.spinnerAngle = ((self.spinnerAngle or 0) - elapsed * 720) % 360
  self.spinnerTex:SetVertexColor(1.0, 0.82, 0.15, 1.0)
  self.spinnerTex:SetRotation(math.rad(self.spinnerAngle))
end

local function CreateHeaderIconButton(parent, size, iconTexture)
  local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
  btn:SetSize(size, size)
  if btn.SetBackdrop then
    btn:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 8, edgeSize = 8,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    btn:SetBackdropColor(0.12, 0.14, 0.19, 0.90)
    btn:SetBackdropBorderColor(0.55, 0.62, 0.75, 0.80)
  end
  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 3, -3)
  icon:SetPoint("BOTTOMRIGHT", -3, 3)
  icon:SetTexture(iconTexture)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  btn.icon = icon

  local hl = btn:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.82, 0, 0.22)
  return btn
end

local function ShowHeaderButtonTooltip(button, text)
  GameTooltip:SetOwner(button, "ANCHOR_TOP")
  GameTooltip:SetText(text)
  GameTooltip:Show()
end

local function UpdateHeaderButtonTooltip(button, text)
  if button and button.IsMouseOver and button:IsMouseOver() then
    ShowHeaderButtonTooltip(button, text)
  end
end

function Flow:UpdateHeaderToggleButtons()
  if self.futureStepsToggleBtn then
    local hideFuture = TheFlowDB.hideFutureSteps and true or false
    if self.futureStepsToggleBtn.icon then
      local tint = hideFuture and 0.45 or 1.0
      self.futureStepsToggleBtn.icon:SetVertexColor(tint, tint, tint, 1)
    end
    UpdateHeaderButtonTooltip(self.futureStepsToggleBtn, hideFuture and L.FUTURE_SHOW_ALL or L.FUTURE_NEARBY_ONLY)
  end
  if self.chainNextToggleBtn then
    local hideChain = TheFlowDB.hideChainNext and true or false
    if self.chainNextToggleBtn.icon then
      local tint = hideChain and 0.45 or 1.0
      self.chainNextToggleBtn.icon:SetVertexColor(tint, tint, tint, 1)
    end
    UpdateHeaderButtonTooltip(self.chainNextToggleBtn, hideChain and L.CHAIN_SHOW_TIP or L.CHAIN_HIDE_TIP)
  end
  if self.collapseBtn then
    local collapsed = TheFlowDB.collapsed and true or false
    self.collapseBtn.icon:SetTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
    self.collapseBtn.icon:SetTexCoord(0, 1, 0, 1)
    UpdateHeaderButtonTooltip(self.collapseBtn, collapsed and L.EXPAND_TIP or L.COLLAPSE_TIP)
  end
  if self.ignoredViewBtn then
    if self.ignoredViewBtn.SetBackdropBorderColor then
      if self.showingIgnoredView then
        self.ignoredViewBtn:SetBackdropBorderColor(1.0, 0.82, 0.15, 1.0)
      else
        self.ignoredViewBtn:SetBackdropBorderColor(0.55, 0.62, 0.75, 0.80)
      end
    end
    UpdateHeaderButtonTooltip(self.ignoredViewBtn, self.showingIgnoredView and L.IGNORED_HIDE_TIP or L.IGNORED_SHOW_TIP)
  end
end

function Flow:ApplyCollapsedState()
  local collapsed = TheFlowDB.collapsed and true or false
  local left, top = self:GetLeft(), self:GetTop()
  self:UpdateHeaderToggleButtons()
  if self.scrollFrame then
    if collapsed then
      self.scrollFrame:Hide()
      if self.scrollBar then self.scrollBar:Hide() end
      self:SetWidth(WINDOW_WIDTH)
      self:SetHeight(38)
    else
      self.scrollFrame:Show()
      self:RenderAllCards()
    end
  end
  if left and top then
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top - (UIParent:GetTop() or 0))
  end
end

function Flow:ApplyFontSize()
  local size = TheFlowDB.fontSize or 12
  if size < MIN_FONT_SIZE then size = MIN_FONT_SIZE end
  if size > MAX_FONT_SIZE then size = MAX_FONT_SIZE end
  TheFlowDB.fontSize = size

  local fontPath, _, flags = GameFontHighlightSmall:GetFont()
  if self.cardBoxes then
    for _, box in ipairs(self.cardBoxes) do
      if box.questButtons then
        for _, btn in ipairs(box.questButtons) do
          if btn.text then
            btn.text:SetFont(fontPath, size, flags)
          end
        end
      end
    end
  end
end

local function EnsureDropIndicator(parent)
  if Flow.dropIndicator then
    Flow.dropIndicator:SetParent(parent)
    Flow.dropIndicator:SetWidth(GetCurrentCardWidth() - 6)
    return Flow.dropIndicator
  end
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetSize(GetCurrentCardWidth() - 6, 4)
  bar:SetFrameLevel(200)
  local tex = bar:CreateTexture(nil, "OVERLAY")
  tex:SetAllPoints()
  tex:SetTexture("Interface\\Buttons\\WHITE8x8")
  tex:SetVertexColor(0.25, 0.88, 0.55, 0.95)
  bar.tex = tex
  bar:Hide()
  Flow.dropIndicator = bar
  return bar
end

local function HideDropIndicator()
  if Flow.dropIndicator then
    Flow.dropIndicator:Hide()
  end
end

local function ComputeDropSlotFromCursor()
  local cards = Flow.currentCards or {}
  local count = #cards
  if count == 0 or not Flow.contentFrame then return 1 end
  local _, cy = GetCursorPosition()
  local scale = Flow.contentFrame:GetEffectiveScale() or 1
  local mouseY = cy / scale

  for i = 1, count do
    local box = Flow.cardBoxes[i]
    if box and box:IsShown() then
      local top = box:GetTop()
      local bottom = box:GetBottom()
      if top and bottom then
        local mid = (top + bottom) * 0.5
        if mouseY >= mid then
          return i
        end
      end
    end
  end
  return count + 1
end

local function UpdateDropIndicatorVisual(slot)
  local bar = EnsureDropIndicator(Flow.contentFrame)
  local cards = Flow.currentCards or {}
  if #cards == 0 or not slot then
    bar:Hide()
    return
  end
  local targetBox = Flow.cardBoxes[math.min(slot, #cards)]
  if not targetBox or not targetBox:IsShown() then
    bar:Hide()
    return
  end
  bar:ClearAllPoints()
  if slot <= #cards then
    bar:SetPoint("BOTTOMLEFT", targetBox, "TOPLEFT", 0, 2)
  else
    bar:SetPoint("TOPLEFT", targetBox, "BOTTOMLEFT", 0, -2)
  end
  bar:Show()
end

local function GetStandardChatClearanceHeight()
  local screenH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 768
  local defaultChatTop = 215
  local chatFrame = _G.ChatFrame1
  if SafeIsShown(chatFrame) and chatFrame.GetTop then
    local ok, top = pcall(chatFrame.GetTop, chatFrame)
    if ok and type(top) == "number" and top > 0 then
      defaultChatTop = math.max(defaultChatTop, math.ceil(top + 16))
    end
  end
  local safeMaxH = screenH - defaultChatTop - 24
  return math.max(150, math.min(math.floor(screenH * 0.62), safeMaxH))
end

function Flow:CreateUI()
  if self.uiCreated then return end
  self.uiCreated = true

  self:SetSize(WINDOW_WIDTH, 280)
  self:SetFrameStrata("DIALOG")
  self:SetClampedToScreen(true)
  self:ClearAllPoints()
  if TheFlowDB.userMoved then
    self:SetPoint(TheFlowDB.point or "TOPLEFT", UIParent, TheFlowDB.relPoint or "TOPLEFT", TheFlowDB.x or 16, TheFlowDB.y or -116)
  else
    self:ApplyDefaultAnchor()
  end

  if self.SetBackdrop then
    self:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    self:SetBackdropColor(0.06, 0.07, 0.09, 0.0)
    self:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
  end

  self:SetMovable(true)
  self:EnableMouse(true)
  self:RegisterForDrag("LeftButton")
  self:SetScript("OnDragStart", self.StartMoving)
  self:SetScript("OnDragStop", function(frame)
    frame:StopMovingOrSizing()
    local left = frame:GetLeft() or 16
    local top = frame:GetTop()
    local screenTop = (UIParent and UIParent.GetTop and UIParent:GetTop()) or 768
    local yOff = top and (top - screenTop) or -116
    TheFlowDB.userMoved = true
    TheFlowDB.point = "TOPLEFT"
    TheFlowDB.relPoint = "TOPLEFT"
    TheFlowDB.x = left
    TheFlowDB.y = yOff
    Flow:CheckOverlapAndAutoCollapse()
  end)

  local function UpdateModeButtonSize(btn)
    btn:SetText(TheFlowDB.viewMode == "dungeon" and L.DUNGEON_LABEL or L.ZONE_LABEL)
    local fs = btn:GetFontString()
    local tw = (fs and fs:GetStringWidth()) or 50
    btn:SetWidth(math.max(54, tw + 22))
  end

  local modeBtn = CreateFrame("Button", "TheFlowModeButton", self, "UIPanelButtonTemplate")
  modeBtn:SetSize(74, 22)
  modeBtn:SetPoint("LEFT", self, "TOPLEFT", 10, -21)
  UpdateModeButtonSize(modeBtn)
  self.modeBtn = modeBtn
  self.UpdateModeButtonSize = function() UpdateModeButtonSize(modeBtn) end
  modeBtn:SetScript("OnClick", function()
    if TheFlowDB.viewMode == "dungeon" then
      TheFlowDB.viewMode = "zone"
    else
      TheFlowDB.viewMode = "dungeon"
    end
    UpdateModeButtonSize(modeBtn)
    Flow:Refresh(true, false)
  end)
  modeBtn:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText(TheFlowDB.viewMode == "dungeon" and L.MODE_SWITCH_TO_ZONE or L.MODE_SWITCH_TO_DUNGEON)
    GameTooltip:Show()
  end)
  modeBtn:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  local dungeonDropdownPage = 1
  local DUNGEONS_PER_PAGE = 15

  local zoneDropdown = CreateFrame("Frame", "TheFlowZoneDropdown", self, "UIDropDownMenuTemplate")
  zoneDropdown:SetPoint("LEFT", modeBtn, "RIGHT", -10, -2)
  UIDropDownMenu_SetWidth(zoneDropdown, 130)
  UIDropDownMenu_SetText(zoneDropdown, L_LOADING_DB)
  self.zoneDropdown = zoneDropdown
  UIDropDownMenu_Initialize(zoneDropdown, function(_, level)
    if level ~= 1 then return end
    if TheFlowDB.viewMode == "dungeon" then
      local dungeons = DB:GetAvailableDungeons()
      local totalDungeons = #dungeons
      local totalPages = math.max(1, math.ceil(totalDungeons / DUNGEONS_PER_PAGE))
      if dungeonDropdownPage > totalPages then dungeonDropdownPage = totalPages end
      if dungeonDropdownPage < 1 then dungeonDropdownPage = 1 end
      local startIdx = (dungeonDropdownPage - 1) * DUNGEONS_PER_PAGE + 1
      local endIdx = math.min(totalDungeons, startIdx + DUNGEONS_PER_PAGE - 1)

      if totalPages > 1 then
        local hdr = UIDropDownMenu_CreateInfo()
        hdr.text = string.format(L.ELITE_MOBS_PAGE or "Page %d / %d", dungeonDropdownPage, totalPages)
        hdr.isTitle = true
        hdr.notCheckable = true
        UIDropDownMenu_AddButton(hdr, level)
      end

      local searchInfo = UIDropDownMenu_CreateInfo()
      searchInfo.text = "|cffffd100" .. (SEARCH or "Search") .. "...|r"
      searchInfo.notCheckable = true
      searchInfo.func = function()
        Flow:ToggleDungeonSearchFrame()
      end
      UIDropDownMenu_AddButton(searchInfo, level)

      for i = startIdx, endIdx do
        local dungeon = dungeons[i]
        local areaID = dungeon.areaID
        local info = UIDropDownMenu_CreateInfo()
        info.text = dungeon.name
        info.checked = Flow:GetSelectedDungeonAreaID() == areaID
        info.func = function()
          Flow:SetSelectedDungeonAreaID(areaID)
          Flow:Refresh(false, false)
        end
        UIDropDownMenu_AddButton(info, level)
      end

      if totalPages > 1 then
        if dungeonDropdownPage > 1 then
          local prevInfo = UIDropDownMenu_CreateInfo()
          prevInfo.text = "< " .. (PREV or "Previous")
          prevInfo.notCheckable = true
          prevInfo.keepShownOnClick = true
          prevInfo.func = function()
            dungeonDropdownPage = dungeonDropdownPage - 1
            ToggleDropDownMenu(1, nil, zoneDropdown, zoneDropdown, 0, 0)
            ToggleDropDownMenu(1, nil, zoneDropdown, zoneDropdown, 0, 0)
          end
          UIDropDownMenu_AddButton(prevInfo, level)
        end
        if dungeonDropdownPage < totalPages then
          local nextInfo = UIDropDownMenu_CreateInfo()
          nextInfo.text = (NEXT or "Next") .. " >"
          nextInfo.notCheckable = true
          nextInfo.keepShownOnClick = true
          nextInfo.func = function()
            dungeonDropdownPage = dungeonDropdownPage + 1
            ToggleDropDownMenu(1, nil, zoneDropdown, zoneDropdown, 0, 0)
            ToggleDropDownMenu(1, nil, zoneDropdown, zoneDropdown, 0, 0)
          end
          UIDropDownMenu_AddButton(nextInfo, level)
        end
      end
      return
    end
    local info = UIDropDownMenu_CreateInfo()
    info.text = L.CURRENT_ZONE
    info.checked = (tonumber(TheFlowDB.selectedZoneAreaID) or 0) <= 0
    info.func = function()
      TheFlowDB.selectedZoneAreaID = 0
      TheFlowDB.hideFutureSteps = true
      Flow:UpdateHeaderToggleButtons()
      Flow:Refresh(false, false)
    end
    UIDropDownMenu_AddButton(info, level)

    for _, zone in ipairs(DB:GetAvailableZones()) do
      local areaID = zone.areaID
      info = UIDropDownMenu_CreateInfo()
      info.text = zone.name
      info.checked = tonumber(TheFlowDB.selectedZoneAreaID) == areaID
      info.func = function()
        TheFlowDB.selectedZoneAreaID = areaID
        TheFlowDB.hideFutureSteps = false
        Flow:UpdateHeaderToggleButtons()
        Flow:Refresh(false, false)
      end
      UIDropDownMenu_AddButton(info, level)
    end
  end)

  local spinnerFrame = CreateFrame("Frame", nil, self)
  spinnerFrame:SetSize(16, 16)
  spinnerFrame:EnableMouse(true)

  local spinnerBg = spinnerFrame:CreateTexture(nil, "BACKGROUND")
  spinnerBg:SetAllPoints()
  spinnerBg:SetTexture("Interface\\COMMON\\StreamBackground")
  spinnerBg:SetVertexColor(0.25, 0.30, 0.38, 0.65)

  local spinnerTex = spinnerFrame:CreateTexture(nil, "ARTWORK")
  spinnerTex:SetAllPoints()
  spinnerTex:SetTexture("Interface\\COMMON\\StreamCircle")
  spinnerTex:SetVertexColor(1.0, 0.82, 0.15, 1.0)
  self.spinnerTex = spinnerTex
  self.spinnerFrame = spinnerFrame

  spinnerFrame:SetScript("OnEnter", function(sf)
    GameTooltip:SetOwner(sf, "ANCHOR_TOP")
    GameTooltip:AddLine("|cffffd100" .. L_LOADING_DB .. "|r")
    GameTooltip:Show()
  end)
  spinnerFrame:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  local collapseBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Buttons\\UI-MinusButton-Up")
  collapseBtn:SetPoint("TOPRIGHT", -6, -7)
  collapseBtn:SetScript("OnClick", function()
    -- manual toggle: cancels any pending auto-expand and never repositions the window
    Flow.autoCollapsedByOverlap = false
    TheFlowDB.autoCollapsed = false
    TheFlowDB.collapsed = not (TheFlowDB.collapsed and true or false)
    self:ApplyCollapsedState()
  end)
  collapseBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, TheFlowDB.collapsed and L.EXPAND_TIP or L.COLLAPSE_TIP)
  end)
  collapseBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.collapseBtn = collapseBtn

  local ignoredViewBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Note_06")
  ignoredViewBtn:SetPoint("RIGHT", collapseBtn, "LEFT", -4, 0)
  ignoredViewBtn:SetScript("OnClick", function()
    self.showingIgnoredView = not self.showingIgnoredView
    self:UpdateHeaderToggleButtons()
    self:RenderAllCards()
  end)
  ignoredViewBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, self.showingIgnoredView and L.IGNORED_HIDE_TIP or L.IGNORED_SHOW_TIP)
  end)
  ignoredViewBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.ignoredViewBtn = ignoredViewBtn

  local futureStepsToggleBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Eye_01")
  futureStepsToggleBtn:SetPoint("RIGHT", ignoredViewBtn, "LEFT", -4, 0)
  futureStepsToggleBtn:SetScript("OnClick", function()
    TheFlowDB.hideFutureSteps = not (TheFlowDB.hideFutureSteps and true or false)
    self:UpdateHeaderToggleButtons()
    self:RenderAllCards()
  end)
  futureStepsToggleBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, TheFlowDB.hideFutureSteps and L.FUTURE_SHOW_ALL or L.FUTURE_NEARBY_ONLY)
  end)
  futureStepsToggleBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.futureStepsToggleBtn = futureStepsToggleBtn

  local chainNextToggleBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Book_09")
  chainNextToggleBtn:SetPoint("RIGHT", futureStepsToggleBtn, "LEFT", -4, 0)
  chainNextToggleBtn:SetScript("OnClick", function()
    TheFlowDB.hideChainNext = not (TheFlowDB.hideChainNext and true or false)
    self:UpdateHeaderToggleButtons()
    self:RenderAllCards()
  end)
  chainNextToggleBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, TheFlowDB.hideChainNext and L.CHAIN_SHOW_TIP or L.CHAIN_HIDE_TIP)
  end)
  chainNextToggleBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.chainNextToggleBtn = chainNextToggleBtn

  local eliteMobBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Head_Dragon_01")
  eliteMobBtn:SetPoint("RIGHT", chainNextToggleBtn, "LEFT", -4, 0)
  eliteMobBtn:SetScript("OnClick", function()
    Flow:ToggleEliteMobTable()
  end)
  eliteMobBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, L.ELITE_MOBS)
  end)
  eliteMobBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.eliteMobBtn = eliteMobBtn

  local bankToggleBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Bag_10")
  bankToggleBtn:SetPoint("RIGHT", eliteMobBtn, "LEFT", -4, 0)
  bankToggleBtn:SetScript("OnClick", function()
    Flow:ToggleBankSnapshot()
  end)
  bankToggleBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, L.BANK_ITEMS)
  end)
  bankToggleBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.bankToggleBtn = bankToggleBtn
  spinnerFrame:SetPoint("RIGHT", bankToggleBtn, "LEFT", -5, 0)

  self:UpdateHeaderToggleButtons()

  local scrollFrame = CreateFrame("ScrollFrame", "TheFlowScrollFrame", self, "UIPanelScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", 10, -38)
  scrollFrame:SetPoint("BOTTOMRIGHT", -(10 + SCROLLBAR_RESERVE), 10)

  local scrollBar = scrollFrame.ScrollBar or _G["TheFlowScrollFrameScrollBar"]
  if scrollBar then
    scrollBar:ClearAllPoints()
    scrollBar:SetPoint("TOPRIGHT", self, "TOPRIGHT", -8, -54)
    scrollBar:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -8, 24)
    scrollBar:Hide()
  end
  self.scrollBar = scrollBar

  local contentFrame = CreateFrame("Frame", "TheFlowContentFrame", scrollFrame)
  contentFrame:SetWidth(CARD_WIDTH)
  contentFrame:SetHeight(200)
  scrollFrame:SetScrollChild(contentFrame)

  scrollFrame:EnableMouseWheel(true)
  scrollFrame:SetScript("OnMouseWheel", function(sf, delta)
    if not self.scrollBar or not self.scrollBar:IsShown() then
      sf:SetVerticalScroll(0)
      return
    end
    local cur = sf:GetVerticalScroll() or 0
    local maxScroll = math.max(0, (contentFrame:GetHeight() or 0) - (sf:GetHeight() or 0))
    local nextVal = math.max(0, math.min(maxScroll, cur - (delta * 36)))
    sf:SetVerticalScroll(nextVal)
  end)

  self.scrollFrame = scrollFrame
  self.scrollChild = contentFrame
  self.contentFrame = contentFrame
  self.cardBoxes = {}
  self.sectionHeaders = {}
  self:ApplyFontSize()
  self:ApplyBlizzardTrackerVisibility()
  self:ApplyBlizzardAreaHighlightSetting()
  self:SetSpinnerMode("FAST", 1.5)
  EnsureMapHooks()
  EnsureOverlapHooks()
end

function Flow:UpdateScrollbarVisibility(contentHeight)
  if not self.scrollFrame then return end
  self:SetWidth(WINDOW_WIDTH)
  if TheFlowDB.collapsed then
    self.scrollFrame:ClearAllPoints()
    self.scrollFrame:SetPoint("TOPLEFT", 10, -38)
    self.scrollFrame:SetPoint("BOTTOMRIGHT", -10, 10)
    if self.scrollBar then self.scrollBar:Hide() end
    return
  end
  local viewH = self.scrollFrame:GetHeight() or 0
  local needsScroll = (contentHeight or 0) > (viewH + 1)
  local oldCardWidth = self.contentFrame and self.contentFrame:GetWidth()
  self.scrollFrame:ClearAllPoints()
  self.scrollFrame:SetPoint("TOPLEFT", 10, -38)
  self.scrollFrame:SetPoint("BOTTOMRIGHT", needsScroll and -(10 + SCROLLBAR_RESERVE) or -10, 10)
  if needsScroll then
    if self.scrollBar then
      self.scrollBar:Show()
    end
  else
    self.scrollFrame:SetVerticalScroll(0)
    if self.scrollBar then
      self.scrollBar:Hide()
    end
  end
  local cardWidth = CARD_WIDTH + (needsScroll and 0 or SCROLLBAR_RESERVE)
  if self.contentFrame and oldCardWidth and math.abs(oldCardWidth - cardWidth) > 0.5 then
    self.contentFrame:SetWidth(cardWidth)
    if not self.cardWidthRefreshPending and C_Timer and C_Timer.After then
      self.cardWidthRefreshPending = true
      C_Timer.After(0, function()
        self.cardWidthRefreshPending = false
        if self.scrollFrame and not TheFlowDB.collapsed then
          self:RenderAllCards()
        end
      end)
    end
  end
end

local function GetBlizzardQuestColorHex(questLevel)
  if type(GetQuestDifficultyColor) == "function" and questLevel and questLevel > 0 then
    local c = GetQuestDifficultyColor(questLevel)
    if c and c.r and c.g and c.b then
      return string.format("|cff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
    end
  end
  return "|cffffd100"
end

local function ApplyCardVisualStyle(box, isActiveCard, showDragBar)
  if not box or not box.SetBackdropColor then return end
  if isActiveCard then
    box:SetBackdropColor(0.12, 0.14, 0.19, 0.95)
    box:SetBackdropBorderColor(0.55, 0.62, 0.75, 0.90)
  else
    box:SetBackdropColor(0.08, 0.09, 0.11, 0.72)
    box:SetBackdropBorderColor(0.24, 0.27, 0.33, 0.65)
  end

  if box.dragHandle then
    if showDragBar then
      box.dragHandle:Show()
      if isActiveCard then
        box.dragHandle.bg:SetVertexColor(0.22, 0.26, 0.35, 0.85)
        box.dragHandle.sep:SetVertexColor(0.55, 0.62, 0.75, 0.75)
        for _, dot in ipairs(box.dragHandle.gripDots) do
          dot:SetVertexColor(0.85, 0.88, 0.95, 0.90)
        end
      else
        box.dragHandle.bg:SetVertexColor(0.16, 0.19, 0.25, 0.70)
        box.dragHandle.sep:SetVertexColor(0.30, 0.34, 0.42, 0.60)
        for _, dot in ipairs(box.dragHandle.gripDots) do
          dot:SetVertexColor(0.65, 0.70, 0.78, 0.75)
        end
      end
    else
      box.dragHandle:Hide()
    end
  end
end

local function BeginCardDrag(box, cardIndex)
  if Flow.showingIgnoredView then return end
  if TheFlowDB and TheFlowDB.hideFutureSteps then return end
  if not box or not Flow.currentCards or not Flow.currentCards[cardIndex] then return end
  draggingCardIdx = cardIndex
  dropTargetSlot = cardIndex
  box:SetFrameStrata("TOOLTIP")
  box:SetFrameLevel(500)
  if box.SetBackdropColor then
    box:SetBackdropColor(0.18, 0.22, 0.30, 0.98)
    box:SetBackdropBorderColor(1.0, 0.82, 0.15, 1.0)
  end
  if box.dragHandle and box.dragHandle:IsShown() then
    box.dragHandle.bg:SetVertexColor(0.35, 0.30, 0.12, 0.95)
    for _, dot in ipairs(box.dragHandle.gripDots) do
      dot:SetVertexColor(1.0, 0.82, 0.15, 1.0)
    end
  end
  box:SetScript("OnUpdate", function(dragBox)
    local _, cy = GetCursorPosition()
    local scale = dragBox:GetEffectiveScale() or 1
    local targetY = cy / scale
    if dragBox._dragStartCursorY and dragBox._dragStartTop then
      local deltaY = targetY - dragBox._dragStartCursorY
      dragBox:ClearAllPoints()
      dragBox:SetPoint("TOPLEFT", Flow.contentFrame, "TOPLEFT", 0, dragBox._dragStartTop + deltaY)
    end
    dropTargetSlot = ComputeDropSlotFromCursor()
    UpdateDropIndicatorVisual(dropTargetSlot)
  end)
end

local function EndCardDrag(box)
  if not box then return end
  box:SetScript("OnUpdate", nil)
  box:SetFrameStrata("DIALOG")
  HideDropIndicator()

  local srcIdx = draggingCardIdx
  local dstSlot = dropTargetSlot
  draggingCardIdx = nil
  dropTargetSlot = nil

  if srcIdx and dstSlot and Flow.currentCards and #Flow.currentCards > 1 then
    local movedCard = table.remove(Flow.currentCards, srcIdx)
    if movedCard then
      local insertIdx = dstSlot
      if srcIdx < dstSlot then
        insertIdx = dstSlot - 1
      end
      insertIdx = math.max(1, math.min(#Flow.currentCards + 1, insertIdx))
      table.insert(Flow.currentCards, insertIdx, movedCard)
      local foundActive = false
      for _, c in ipairs(Flow.currentCards) do
        if not c.isUserPassive and (not foundActive or c.inProximity) then
          foundActive = true
          c.isActive = true
          c.isPassive = false
        else
          c.isActive = false
          c.isPassive = true
        end
      end
      Flow:PersistCustomOrderFromCards(Flow.currentCards)
      Flow:RenderAllCards()
      return
    end
  end
  Flow:RenderAllCards()
end

function Flow:GetOrCreateSectionHeader(idx)
  if self.sectionHeaders[idx] then
    self.sectionHeaders[idx]:SetSize(GetCurrentCardWidth(), 16)
    return self.sectionHeaders[idx]
  end
  local hdr = CreateFrame("Frame", nil, self.contentFrame)
  hdr:SetSize(GetCurrentCardWidth(), 16)
  local lbl = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lbl:SetPoint("LEFT", 4, 0)
  lbl:SetJustifyH("LEFT")
  hdr.label = lbl

  local line = hdr:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
  line:SetPoint("RIGHT", hdr, "RIGHT", -4, 0)
  line:SetTexture("Interface\\Buttons\\WHITE8x8")
  line:SetVertexColor(0.35, 0.40, 0.48, 0.55)
  hdr.line = line

  self.sectionHeaders[idx] = hdr
  return hdr
end

function Flow:GetOrCreateCardBox(cardIndex)
  if self.cardBoxes[cardIndex] then
    self.cardBoxes[cardIndex]:SetWidth(GetCurrentCardWidth())
    return self.cardBoxes[cardIndex]
  end
  local box = CreateFrame("Frame", nil, self.contentFrame, "BackdropTemplate")
  box:SetWidth(GetCurrentCardWidth())
  box:EnableMouse(true)
  if box.SetBackdrop then
    box:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 8, edgeSize = 10,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
  end

  local dragHandle = CreateFrame("Frame", nil, box)
  dragHandle:SetWidth(DRAG_HANDLE_WIDTH)
  dragHandle:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
  dragHandle:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 3, 3)
  dragHandle:EnableMouse(true)
  dragHandle:RegisterForDrag("LeftButton")

  local handleBg = dragHandle:CreateTexture(nil, "BACKGROUND")
  handleBg:SetAllPoints()
  handleBg:SetTexture("Interface\\Buttons\\WHITE8x8")
  handleBg:SetVertexColor(0.16, 0.19, 0.25, 0.70)
  dragHandle.bg = handleBg

  local handleHl = dragHandle:CreateTexture(nil, "HIGHLIGHT")
  handleHl:SetAllPoints()
  handleHl:SetTexture("Interface\\Buttons\\WHITE8x8")
  handleHl:SetVertexColor(1.0, 0.82, 0.15, 0.22)
  dragHandle.hl = handleHl

  local handleSep = dragHandle:CreateTexture(nil, "ARTWORK")
  handleSep:SetWidth(1)
  handleSep:SetPoint("TOPRIGHT", dragHandle, "TOPRIGHT", 0, 0)
  handleSep:SetPoint("BOTTOMRIGHT", dragHandle, "BOTTOMRIGHT", 0, 0)
  handleSep:SetTexture("Interface\\Buttons\\WHITE8x8")
  handleSep:SetVertexColor(0.30, 0.34, 0.42, 0.60)
  dragHandle.sep = handleSep

  dragHandle.gripDots = {}
  local dotOffsets = {
    { -3, 5 }, { 3, 5 },
    { -3, 0 }, { 3, 0 },
    { -3, -5 }, { 3, -5 },
  }
  for i, off in ipairs(dotOffsets) do
    local dot = dragHandle:CreateTexture(nil, "OVERLAY")
    dot:SetSize(2, 2)
    dot:SetPoint("CENTER", dragHandle, "CENTER", off[1], off[2])
    dot:SetTexture("Interface\\Buttons\\WHITE8x8")
    dot:SetVertexColor(0.65, 0.70, 0.78, 0.75)
    dragHandle.gripDots[i] = dot
  end

  dragHandle:SetScript("OnEnter", function(selfHandle)
    GameTooltip:SetOwner(selfHandle, "ANCHOR_LEFT")
    GameTooltip:AddLine(L_DRAG_CARD)
    GameTooltip:Show()
  end)
  dragHandle:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
  dragHandle:SetScript("OnDragStart", function()
    local _, cy = GetCursorPosition()
    local scale = box:GetEffectiveScale() or 1
    box._dragStartCursorY = cy / scale
    box._dragStartTop = box._baseTopOffset and (-box._baseTopOffset) or 0
    BeginCardDrag(box, box.cardIndex)
  end)
  dragHandle:SetScript("OnDragStop", function()
    box._dragStartCursorY = nil
    box._dragStartTop = nil
    EndCardDrag(box)
  end)
  dragHandle:SetScript("OnMouseDown", function(_, button)
    if button == "RightButton" and box.cardKey and not Flow.showingIgnoredView then
      Flow:ToggleCardPassive(box.cardKey)
      return
    end
    if button == "LeftButton" and draggingCardIdx == nil then
      local _, cy = GetCursorPosition()
      local scale = box:GetEffectiveScale() or 1
      box._dragStartCursorY = cy / scale
      box._dragStartTop = box._baseTopOffset and (-box._baseTopOffset) or 0
      BeginCardDrag(box, box.cardIndex)
    end
  end)
  dragHandle:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" and draggingCardIdx == box.cardIndex then
      box._dragStartCursorY = nil
      box._dragStartTop = nil
      EndCardDrag(box)
    end
  end)

  box.dragHandle = dragHandle

  local charLabel = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  charLabel:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 10, 6)
  charLabel:SetJustifyH("LEFT")
  charLabel:Hide()
  box.charLabel = charLabel

  box:SetScript("OnMouseDown", function(selfBox, button)
    if button == "RightButton" and selfBox.cardKey and not Flow.showingIgnoredView then
      Flow:ToggleCardPassive(selfBox.cardKey)
    end
  end)

  box.questButtons = {}
  self.cardBoxes[cardIndex] = box
  return box
end

function Flow:GetOrCreateBoxQuestButton(box, btnIndex)
  if box.questButtons[btnIndex] then
    return box.questButtons[btnIndex]
  end
  local btn = CreateFrame("Button", nil, box)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

  btn.hl = btn:CreateTexture(nil, "HIGHLIGHT")
  btn.hl:SetAllPoints()
  btn.hl:SetColorTexture(1, 0.82, 0, 0.10)

  btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  btn.text:SetPoint("TOPLEFT", 2, -2)
  btn.text:SetJustifyH("LEFT")
  btn.text:SetSpacing(3)

  local fontPath, _, flags = GameFontHighlightSmall:GetFont()
  btn.text:SetFont(fontPath, TheFlowDB.fontSize or 12, flags)
  btn.strikeLines = {}

  local actionBtn = CreateFrame("Button", nil, btn)
  actionBtn:SetSize(18, 18)
  actionBtn:SetPoint("TOPRIGHT", 0, -2)
  actionBtn:RegisterForClicks("LeftButtonUp")
  local actionIcon = actionBtn:CreateTexture(nil, "ARTWORK")
  actionIcon:SetAllPoints()
  actionBtn.icon = actionIcon
  local actionHighlight = actionBtn:CreateTexture(nil, "HIGHLIGHT")
  actionHighlight:SetAllPoints()
  actionHighlight:SetColorTexture(1, 0.3, 0.3, 0.25)
  actionBtn:SetScript("OnEnter", function(selfBtn)
    GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
    GameTooltip:AddLine(box.isIgnoredCard and L.UNIGNORE_TIP or L.IGNORE_TIP)
    GameTooltip:Show()
  end)
  actionBtn:SetScript("OnLeave", function()
    if Flow.questTooltipPinned and IsShiftKeyDown() then return end
    GameTooltip:Hide()
  end)
  btn.actionBtn = actionBtn

  btn:SetScript("OnEnter", function(selfBtn)
    local qData = selfBtn.questData
    if qData then
      Flow:HighlightQuestOnMap(qData, false)
    end
    GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
    if qData then
      if qData.status == "Failed" then
        GameTooltip:AddLine("|cffff3333" .. L_FAILED_LABEL .. "|r")
      end

      local isNotStarted = (qData.status == "Available" or qData.status == "ChainLocked")
      if isNotStarted then
        if qData.starterLabel and qData.starterLabel ~= "" then
          GameTooltip:AddLine(string.format("|cff60a5fa" .. L_GIVER_LABEL .. "|r", qData.starterLabel))
        end
      else
        if qData.finisherLabel and qData.finisherLabel ~= "" then
          GameTooltip:AddLine(string.format("|cff34d399" .. L_TAKER_LABEL .. "|r", qData.finisherLabel))
        end
        if qData.starterLabel and qData.starterLabel ~= "" then
          GameTooltip:AddLine(string.format("|cff60a5fa" .. L_GIVER_LABEL .. "|r", qData.starterLabel))
        end
      end

      GameTooltip:AddLine(string.format(L.QUEST_ID_FMT, qData.questID))

      local dropSources = (type(qData.dropSources) == "table") and qData.dropSources or {}
      local matchedDropIdx = {}

      local function GetTopThreeMobNames(ds)
        local names = {}
        if type(ds.sourceEntries) == "table" and #ds.sourceEntries > 0 then
          for i = 1, math.min(#ds.sourceEntries, 3) do
            local mName = ds.sourceEntries[i].name
            if mName and mName ~= "" then
              names[#names + 1] = mName
            end
          end
        elseif ds.sources and ds.sources ~= "" then
          for part in tostring(ds.sources):gmatch("[^,]+") do
            local trimmed = part:match("^%s*(.-)%s*$")
            if trimmed and trimmed ~= "" then
              names[#names + 1] = trimmed
              if #names >= 3 then break end
            end
          end
        end
        return names
      end

      local function AddDropMobLines(topThreeNames)
        if not topThreeNames or #topThreeNames == 0 then return end
        local prefix = "    |cffffd100" .. L.DROPS_FROM .. "|r "
        local plainPrefix = "    " .. tostring(L.DROPS_FROM):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " "
        local indentSpaces = string.rep(" ", #plainPrefix)
        GameTooltip:AddLine(prefix .. topThreeNames[1], 0.90, 0.90, 0.90)
        for i = 2, #topThreeNames do
          GameTooltip:AddLine(indentSpaces .. topThreeNames[i], 0.90, 0.90, 0.90)
        end
      end

      local tipObjectives = qData.fullObjectives or qData.objectives or {}
      if #tipObjectives > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.OBJECTIVES_HDR)
        for _, objEntry in ipairs(tipObjectives) do
          local objText = (type(objEntry) == "table") and objEntry.text or tostring(objEntry)
          local isDone = (type(objEntry) == "table") and objEntry.done
          if isDone then
            GameTooltip:AddLine(" - " .. objText, 0.50, 0.50, 0.50)
          else
            GameTooltip:AddLine(" - " .. objText, 0.90, 0.90, 0.90)
          end
          if #dropSources > 0 then
            local objLower = string.lower(objText)
            for dsIdx, ds in ipairs(dropSources) do
              if ds.item and ds.item ~= "" and objLower:find(string.lower(ds.item), 1, true) then
                matchedDropIdx[dsIdx] = true
                if not isDone then
                  AddDropMobLines(GetTopThreeMobNames(ds))
                end
                break
              end
            end
          end
        end
      end

      local sourceItems = {}
      if #dropSources > 0 then
        for dsIdx, ds in ipairs(dropSources) do
          if ds.isSourceItem then
            sourceItems[#sourceItems + 1] = ds
          elseif not matchedDropIdx[dsIdx] then
            local topThreeNames = GetTopThreeMobNames(ds)
            if #topThreeNames > 0 then
              if #dropSources > 1 or #tipObjectives == 0 then
                GameTooltip:AddLine(" - " .. tostring(ds.item), 0.95, 0.95, 0.95)
              end
              AddDropMobLines(topThreeNames)
            end
          end
        end
      end

      if #sourceItems > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.COLLECT_HDR)
        for _, ds in ipairs(sourceItems) do
          GameTooltip:AddLine(" - " .. tostring(ds.item), 0.95, 0.95, 0.95)
          local topThreeNames = GetTopThreeMobNames(ds)
          if #topThreeNames > 0 then
            AddDropMobLines(topThreeNames)
          end
        end
      end

      GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine(L_CLICK_MAP)
    GameTooltip:AddLine(L_SHIFT_DB)
    GameTooltip:AddLine(L.SHIFT_MORE_TIP)
    if not Flow.showingIgnoredView and not TheFlowDB.hideFutureSteps then
      GameTooltip:AddLine(L_DRAG_CARD)
    end
    if not Flow.showingIgnoredView then
      GameTooltip:AddLine(box.isUserPassive and L_RCLICK_ACT or L_RCLICK_INAC)
    end
    GameTooltip:Show()

    Flow.hoveredQuestBtn = selfBtn
    Flow.questTooltipPinned = IsShiftKeyDown() and true or false
    if IsShiftKeyDown() and qData and Flow.CollectQuestObjectiveMobIDs then
      local mobIDs = Flow:CollectQuestObjectiveMobIDs(qData)
      if #mobIDs > 0 and Flow.ShowQuestMobInfoCard then
        Flow:ShowQuestMobInfoCard(mobIDs, GameTooltip)
      end
    end
  end)
  btn:SetScript("OnLeave", function(selfBtn)
    if Flow.hoveredQuestBtn == selfBtn then
      Flow.hoveredQuestBtn = nil
    end
    if IsShiftKeyDown() or Flow.questTooltipPinned then
      if IsShiftKeyDown() then
        Flow.questTooltipPinned = true
        return
      end
    end
    Flow.questTooltipPinned = false
    if Flow.HideQuestMobInfoCard then
      Flow:HideQuestMobInfoCard()
    end
    Flow:ClearMapHighlight()
    GameTooltip:Hide()
  end)

  box.questButtons[btnIndex] = btn
  return btn
end

function Flow:RenderQuestEntryInBox(box, btnIndex, q, yOffset, isPassiveCard, contentLeft, contentWidth)
  local btn = self:GetOrCreateBoxQuestButton(box, btnIndex)
  btn.questData = q
  btn:SetWidth(contentWidth)
  btn.text:SetWidth(contentWidth - QUEST_ACTION_WIDTH - 4)
  btn.actionBtn.icon:SetTexture(box.isIgnoredCard and "Interface\\Buttons\\UI-RefreshButton" or "Interface\\Buttons\\UI-GroupLoot-Pass-Up")
  btn.actionBtn:SetScript("OnClick", function()
    if box.isIgnoredCard then
      Flow:UnignoreQuest(q.questID)
    else
      Flow:IgnoreQuest(q)
    end
  end)
  btn.actionBtn:Show()

  local lines = {}
  local isCompleted = (q.status == "Completed")
  local isNotTaken = (q.status == "Available" or q.status == "ChainLocked")
  local titleColor = isCompleted and "|cff808080" or GetBlizzardQuestColorHex(q.level)

  if btn.strikeLines then
    for _, lineTex in ipairs(btn.strikeLines) do
      lineTex:Hide()
    end
  end

  local statusPrefix = ""
  if q.status == "Failed" then
    local failColor = isPassiveCard and "|cff7f3f3f" or "|cffff3333"
    statusPrefix = string.format("%s%s|r ", failColor, L_FAILED_LABEL)
  end

  local zoneBadge = ""
  if q.isNearbyZone and q.zoneName and q.zoneName ~= "" then
    local zBadgeColor = (isPassiveCard or isNotTaken or isCompleted) and "|cff5c8a75" or "|cff34d399"
    zoneBadge = string.format(" %s[%s]|r", zBadgeColor, q.zoneName)
  end

  local chainSuffix = ""
  local isPartOfChain = (q.chainStep and q.chainStep > 1)
    or (q.questData and type(q.questData.nextQuestInChain) == "number" and q.questData.nextQuestInChain > 0)
  if isPartOfChain then
    chainSuffix = string.format(" (%d)", q.chainStep or 1)
  end

  local statusIcon = ""
  if q.status == "Available" or q.status == "ChainLocked" then
    statusIcon = "|TInterface\\GossipFrame\\AvailableQuestIcon:14:14|t "
  elseif q.status == "TurnIn" then
    statusIcon = "|TInterface\\GossipFrame\\ActiveQuestIcon:14:14|t "
  end
  local isDungeonQuest = (q.questData and DB:IsQuestDungeon(q.questData)) or false
  local levelTag = isDungeonQuest and string.format("%dD", q.level or 0) or tostring(q.level or 0)
  lines[#lines + 1] = string.format("%s%s%s[%s] %s%s|r%s", statusPrefix, statusIcon, titleColor, levelTag, q.name or "", chainSuffix, zoneBadge)

  if isCompleted or (not isPassiveCard and not isNotTaken and q.status ~= "TurnIn") then
    local objList = q.objectives or {}
    for _, objEntry in ipairs(objList) do
      local objText = (type(objEntry) == "table") and objEntry.text or tostring(objEntry)
      local isDone = isCompleted or ((type(objEntry) == "table") and objEntry.done)
      local objColor = isDone and "|cff808080" or "|cffe6e6e6"
      lines[#lines + 1] = string.format("  %s- %s|r", objColor, objText)
    end
  end

  btn.text:SetText(table.concat(lines, "\n"))
  local h = math.max(20, btn.text:GetStringHeight() + 6)
  btn:SetHeight(h)

  if isCompleted then
    btn.strikeLines = btn.strikeLines or {}
    local fontSize = TheFlowDB.fontSize or 12
    local lineStep = fontSize + 3
    local maxW = contentWidth - QUEST_ACTION_WIDTH - 8
    local textW = math.min(maxW, math.max(20, btn.text:GetStringWidth() or maxW))
    local lineCount = math.max(1, math.floor((btn.text:GetStringHeight() + 2) / lineStep))
    for i = 1, lineCount do
      local lineTex = btn.strikeLines[i]
      if not lineTex then
        lineTex = btn:CreateTexture(nil, "OVERLAY")
        lineTex:SetHeight(1)
        lineTex:SetColorTexture(0.50, 0.50, 0.50, 0.90)
        btn.strikeLines[i] = lineTex
      end
      lineTex:ClearAllPoints()
      local yLine = -(2 + (i - 1) * lineStep + fontSize * 0.52)
      local xStart = (i == 1) and 2 or 8
      lineTex:SetPoint("TOPLEFT", btn, "TOPLEFT", xStart, yLine)
      lineTex:SetWidth(math.max(12, textW - (xStart - 2)))
      lineTex:Show()
    end
  end
  btn:ClearAllPoints()
  btn:SetPoint("TOPLEFT", contentLeft, -yOffset)

  btn:SetScript("OnClick", function(_, mouseButton)
    if mouseButton == "RightButton" and box.cardKey and not Flow.showingIgnoredView then
      Flow:ToggleCardPassive(box.cardKey)
      return
    end
    if IsShiftKeyDown() then
      Flow:ShowQuestRecord(q.questID)
    else
      Flow:HighlightQuestOnMap(q, true)
    end
  end)
  btn:Show()

  return yOffset + h + 4
end

function Flow:AutoFitMainWindowHeight(contentHeight)
  if TheFlowDB.collapsed then
    self:SetWidth(WINDOW_WIDTH)
    self:SetHeight(38)
    if self.scrollBar then self.scrollBar:Hide() end
    self:CheckOverlapAndAutoCollapse()
    return
  end
  local maxH = GetStandardChatClearanceHeight()
  local targetH = math.min(maxH, math.max(100, math.ceil(contentHeight + 50)))
  self:SetHeight(targetH)
  self:UpdateScrollbarVisibility(contentHeight)
  self:CheckOverlapAndAutoCollapse()
end

function Flow:RenderAllCards()
  self:ClearMapHighlight()
  HideDropIndicator()
  for _, box in ipairs(self.cardBoxes) do
    for _, b in ipairs(box.questButtons) do
      b.questData = nil
      b:Hide()
    end
    if box.charLabel then box.charLabel:Hide() end
    box.isIgnoredCard = false
    box.cardDataRef = nil
    box:Hide()
  end
  for _, hdr in ipairs(self.sectionHeaders) do
    hdr:Hide()
  end

  if TheFlowDB.collapsed then
    self:SetWidth(WINDOW_WIDTH)
    self:SetHeight(38)
    if self.scrollBar then self.scrollBar:Hide() end
    return
  end

  if self.showingIgnoredView then
    local contentLeft = CARD_CONTENT_LEFT_NO_DRAG
    local cardWidth = GetCurrentCardWidth()
    local contentWidth = cardWidth - contentLeft - 3
    local list = {}
    if type(TheFlowDB.ignoredCards) == "table" then
      for _, rec in pairs(TheFlowDB.ignoredCards) do
        list[#list + 1] = rec
      end
    end
    table.sort(list, function(a, b) return (a.timestamp or 0) > (b.timestamp or 0) end)

    local hdr = self:GetOrCreateSectionHeader(1)
    hdr.label:SetText("|cffffd100" .. L.IGNORED_PART .. " (" .. #list .. ")|r")
    hdr:ClearAllPoints()
    hdr:SetPoint("TOPLEFT", 0, 0)
    hdr:Show()

    local totalY = 18
    if #list == 0 then
      local emptyBox = self:GetOrCreateCardBox(1)
      emptyBox.cardIndex = 1
      emptyBox.cardKey = nil
      emptyBox.isPassive = false
      emptyBox.isUserPassive = false
      ApplyCardVisualStyle(emptyBox, false, false)
      local emptyBtn = self:GetOrCreateBoxQuestButton(emptyBox, 1)
      emptyBtn.actionBtn:Hide()
      emptyBtn:SetWidth(cardWidth - 11)
      emptyBtn.text:SetWidth(cardWidth - 15)
      emptyBtn.text:SetText(L.NO_IGNORED)
      local eh = math.max(30, emptyBtn.text:GetStringHeight() + 8)
      emptyBtn:SetHeight(eh)
      emptyBtn:ClearAllPoints()
      emptyBtn:SetPoint("TOPLEFT", 8, -10)
      emptyBtn:SetScript("OnClick", nil)
      emptyBtn:Show()
      emptyBox:SetHeight(eh + 20)
      emptyBox:ClearAllPoints()
      emptyBox:SetPoint("TOPLEFT", 0, -totalY)
      emptyBox:Show()
      totalY = totalY + eh + 24
    else
      for idx, rec in ipairs(list) do
        local box = self:GetOrCreateCardBox(idx)
        box.cardIndex = idx
        box.cardKey = rec.cardKey
        box.isPassive = false
        box.isUserPassive = false
        box.isIgnoredCard = true
        box.cardDataRef = rec
        ApplyCardVisualStyle(box, true, false)

        local innerY = 10
        local btnIndex = 0
        for _, q in ipairs(rec.orderedQuests or {}) do
          btnIndex = btnIndex + 1
          innerY = self:RenderQuestEntryInBox(box, btnIndex, q, innerY, false, contentLeft, contentWidth)
        end

        if box.charLabel then
          box.charLabel:SetText(string.format(L.IGNORED_BY_FMT, rec.character or "?"))
          box.charLabel:Show()
        end

        local boxHeight = math.max(38, innerY + 22)
        box:SetHeight(boxHeight)
        box._baseTopOffset = totalY
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", 0, -totalY)
        box:Show()
        totalY = totalY + boxHeight + 8
      end
    end

    local finalHeight = math.max(20, totalY)
    self.contentFrame:SetHeight(finalHeight)
    self:AutoFitMainWindowHeight(finalHeight)
    return
  end

  local hidePassiveSteps = (TheFlowDB.hideFutureSteps == true)
  local showDragBar = not hidePassiveSteps
  local contentLeft = showDragBar and CARD_CONTENT_LEFT_WITH_DRAG or CARD_CONTENT_LEFT_NO_DRAG
  local cardWidth = GetCurrentCardWidth()
  local contentWidth = cardWidth - contentLeft - 3

  local total = #self.currentCards
  local hasVisibleActive = false
  if total > 0 and hidePassiveSteps then
    for _, c in ipairs(self.currentCards) do
      if c.isActive then
        hasVisibleActive = true
        break
      end
    end
  end
  if total == 0 or (hidePassiveSteps and not hasVisibleActive) then
    local emptyBox = self:GetOrCreateCardBox(1)
    emptyBox.cardIndex = 1
    emptyBox.cardKey = nil
    emptyBox.isPassive = false
    emptyBox.isUserPassive = false
    ApplyCardVisualStyle(emptyBox, true, showDragBar)

    if not emptyBox.emptyText then
      local et = emptyBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      et:SetJustifyH("LEFT")
      et:SetWordWrap(true)
      emptyBox.emptyText = et
    end
    emptyBox.emptyText:ClearAllPoints()
    emptyBox.emptyText:SetPoint("TOPLEFT", contentLeft, -10)
    emptyBox.emptyText:SetWidth(contentWidth - 4)
    emptyBox.emptyText:SetText(L.NO_QUESTS)
    emptyBox.emptyText:Show()
    local eh = math.max(36, emptyBox.emptyText:GetStringHeight() + 8)

    emptyBox:SetHeight(eh + 20)
    emptyBox._baseTopOffset = 0
    emptyBox:ClearAllPoints()
    emptyBox:SetPoint("TOPLEFT", 0, 0)
    emptyBox:Show()
    self.contentFrame:SetHeight(eh + 24)
    self:AutoFitMainWindowHeight(eh + 24)
    return
  end

  if self.cardBoxes and self.cardBoxes[1] and self.cardBoxes[1].emptyText then
    self.cardBoxes[1].emptyText:Hide()
  end

  local totalY = 0
  local headerIdx = 0
  local placedActiveHeader = false
  local placedPassiveHeader = false

  for cardIdx, cardData in ipairs(self.currentCards) do
    local isPassiveCard = cardData.isPassive and true or false
    if not (hidePassiveSteps and isPassiveCard) then

    if not isPassiveCard and not placedActiveHeader then
      placedActiveHeader = true
      headerIdx = headerIdx + 1
      local hdr = self:GetOrCreateSectionHeader(headerIdx)
      hdr.label:SetText("|cff34d399" .. L.ACTIVE_PART .. "|r")
      hdr:ClearAllPoints()
      hdr:SetPoint("TOPLEFT", 0, -totalY)
      hdr:Show()
      totalY = totalY + 18
    elseif isPassiveCard and not placedPassiveHeader then
      placedPassiveHeader = true
      headerIdx = headerIdx + 1
      local hdr = self:GetOrCreateSectionHeader(headerIdx)
      hdr.label:SetText("|cff9ca3af" .. L.PASSIVE_PART .. "|r")
      hdr:ClearAllPoints()
      hdr:SetPoint("TOPLEFT", 0, -totalY)
      hdr:Show()
      totalY = totalY + 18
    end

    local box = self:GetOrCreateCardBox(cardIdx)
    box.cardIndex = cardIdx
    box.cardKey = cardData.cardKey
    box.isPassive = isPassiveCard
    box.isUserPassive = cardData.isUserPassive and true or false
    box.isIgnoredCard = false
    box.cardDataRef = cardData

    ApplyCardVisualStyle(box, not isPassiveCard, showDragBar)

    local innerY = 10
    local btnIndex = 0
    local hideChainNext = (TheFlowDB.hideChainNext == true)
    for _, q in ipairs(cardData.orderedQuests or {}) do
      if not (hideChainNext and q.status == "ChainLocked") then
        btnIndex = btnIndex + 1
        innerY = self:RenderQuestEntryInBox(box, btnIndex, q, innerY, isPassiveCard, contentLeft, contentWidth)
      end
    end

    local boxHeight = math.max(28, innerY + 6)
    box:SetHeight(boxHeight)
    box._baseTopOffset = totalY
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, -totalY)
    box:Show()

    totalY = totalY + boxHeight + 8
    end
  end

  local finalHeight = math.max(20, totalY)
  self.contentFrame:SetHeight(finalHeight)
  self:AutoFitMainWindowHeight(finalHeight)
end

function Flow:Refresh(resetIndex, keepSpinnerMode)
  self:CreateUI()
  EnsureMapHooks()
  EnsureOverlapHooks()

  local ok, cards, zoneName, dbCount, candCount = pcall(function() return self:BuildQuestCards() end)
  if not ok then
    UIDropDownMenu_SetText(self.zoneDropdown, "|cffff4444Error:|r " .. tostring(cards))
    print("|cffff4444[The Flow Error]|r " .. tostring(cards))
    return
  end

  self.currentCards = cards
  self.lastDbCount = dbCount
  self.lastCandCount = candCount

  if self.UpdateModeButtonSize then
    self.UpdateModeButtonSize()
  elseif self.modeBtn then
    self.modeBtn:SetText(TheFlowDB.viewMode == "dungeon" and L.DUNGEON_LABEL or L.ZONE_LABEL)
  end
  if TheFlowDB.viewMode == "dungeon" then
    local selectedDungeonID = self:GetSelectedDungeonAreaID()
    if selectedDungeonID > 0 then
      UIDropDownMenu_SetText(self.zoneDropdown, DB:GetZoneDisplayName(selectedDungeonID))
    else
      UIDropDownMenu_SetText(self.zoneDropdown, L.SELECT_DUNGEON)
    end
  else
    local selectedAreaID = tonumber(TheFlowDB.selectedZoneAreaID)
    if selectedAreaID and selectedAreaID > 0 then
      UIDropDownMenu_SetText(self.zoneDropdown, DB:GetZoneDisplayName(selectedAreaID))
    else
      local playerMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
      local currentZone = DB:ResolveZoneHierarchy(playerMapID).displayZoneName
      UIDropDownMenu_SetText(self.zoneDropdown, currentZone or zoneName)
    end
  end
  self:ApplyCollapsedState()
  self:ApplyBlizzardTrackerVisibility()
  self:ApplyBlizzardAreaHighlightSetting()
  self:CheckOverlapAndAutoCollapse()

  if not keepSpinnerMode then
    self:SetSpinnerMode("COUNTDOWN", 4.0)
  end
end

function Flow:ShowQuestRecord(questID)
  local q = DB:GetQuest(questID)
  if not q then
    print(string.format(L.DB_NOT_FOUND, questID))
    return
  end

  local out = {}
  out[#out + 1] = string.format("QuestID: %d | Name: %s", q.id, tostring(q.name))
  out[#out + 1] = string.format("questLevel: %s | requiredLevel: %s | zoneOrSort: %s",
    tostring(q.level), tostring(q.reqLevel), tostring(q.zoneOrSort))
  out[#out + 1] = string.format("requiredRaces: %s | requiredClasses: %s | specialFlags: %s | questFlags: %s | type: %s",
    tostring(q.requiredRaces), tostring(q.requiredClasses), tostring(q.specialFlags), tostring(q.questFlags), tostring(q.questType))

  if type(q.preQuestSingle) == "table" and #q.preQuestSingle > 0 then
    out[#out + 1] = "preQuestSingle: " .. table.concat(q.preQuestSingle, ", ")
  end
  if type(q.preQuestGroup) == "table" and #q.preQuestGroup > 0 then
    out[#out + 1] = "preQuestGroup: " .. table.concat(q.preQuestGroup, ", ")
  end

  if type(q.startedBy) == "table" then
    if type(q.startedBy[1]) == "table" then
      for _, npcID in ipairs(q.startedBy[1]) do
        local spawns = DB:GetNpcSpawns(npcID)
        local zoneKeys = {}
        if type(spawns) == "table" then
          for zID in pairs(spawns) do zoneKeys[#zoneKeys + 1] = tostring(zID) end
        end
        out[#out + 1] = string.format("startedBy NPC: %d (%s) | friendlyToFaction: %s | spawnZones: [%s]",
          npcID, DB:GetNpcName(npcID), tostring(DB:GetNpcFaction(npcID)), table.concat(zoneKeys, ", "))
      end
    end
    if type(q.startedBy[3]) == "table" then
      for _, itemID in ipairs(q.startedBy[3]) do
        local drops = DB:GetItemDropNpcs(itemID)
        local dStr = (type(drops) == "table") and table.concat(drops, ", ") or "none"
        out[#out + 1] = string.format("startedBy Item: %d (%s) | npcDrops: [%s]", itemID, DB:GetItemName(itemID), dStr)
      end
    end
  end

  if type(q.finishedBy) == "table" and type(q.finishedBy[1]) == "table" then
    for _, npcID in ipairs(q.finishedBy[1]) do
      local spawns = DB:GetNpcSpawns(npcID)
      local zoneKeys = {}
      if type(spawns) == "table" then
        for zID in pairs(spawns) do zoneKeys[#zoneKeys + 1] = tostring(zID) end
      end
      out[#out + 1] = string.format("finishedBy NPC: %d (%s) | spawnZones: [%s]",
        npcID, DB:GetNpcName(npcID), table.concat(zoneKeys, ", "))
    end
  end

  if type(q.objectives) == "table" then
    if type(q.objectives[1]) == "table" then
      for _, c in ipairs(q.objectives[1]) do
        if type(c) == "table" and c[1] then
          out[#out + 1] = string.format("obj[1] Kill NPC: %d (%s)", c[1], DB:GetNpcName(c[1]))
        end
      end
    end
    if type(q.objectives[2]) == "table" then
      for _, o in ipairs(q.objectives[2]) do
        if type(o) == "table" and o[1] then
          out[#out + 1] = string.format("obj[2] Object: %d (%s)", o[1], DB:GetObjectName(o[1]))
        end
      end
    end
    if type(q.objectives[3]) == "table" then
      for _, it in ipairs(q.objectives[3]) do
        if type(it) == "table" and it[1] then
          local drops = DB:GetItemDropNpcs(it[1])
          local dStr = (type(drops) == "table") and table.concat(drops, ", ") or "none"
          out[#out + 1] = string.format("obj[3] Item: %d (%s) | npcDrops: [%s]", it[1], DB:GetItemName(it[1]), dStr)
        end
      end
    end
  end

  local dumpText = table.concat(out, "\n")
  print(L.DB_RECORD_CHAT .. dumpText)

  if not self.inspectFrame then
    local inf = CreateFrame("Frame", "TheFlowInspectFrame", UIParent, "BackdropTemplate")
    inf:SetSize(410, 230)
    inf:SetPoint("CENTER", UIParent, "CENTER", 0, -40)
    inf:SetFrameStrata("FULLSCREEN_DIALOG")
    inf:SetClampedToScreen(true)
    inf:SetMovable(true)
    inf:EnableMouse(true)
    inf:RegisterForDrag("LeftButton")
    inf:SetScript("OnDragStart", inf.StartMoving)
    inf:SetScript("OnDragStop", inf.StopMovingOrSizing)
    if inf.SetBackdrop then
      inf:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
      })
      inf:SetBackdropColor(0.05, 0.06, 0.08, 0.97)
      inf:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
    end
    local hdr = inf:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", 12, -10)
    hdr:SetText(L.DB_RECORD_HDR)

    local cls = CreateFrame("Button", nil, inf, "UIPanelCloseButton")
    cls:SetPoint("TOPRIGHT", -3, -3)

    local eb = CreateFrame("EditBox", "TheFlowInspectEditBox", inf)
    eb:SetMultiLine(true)
    eb:SetFontObject("GameFontHighlightSmall")
    eb:SetPoint("TOPLEFT", 12, -32)
    eb:SetPoint("BOTTOMRIGHT", -12, 12)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() inf:Hide() end)
    inf.editBox = eb
    self.inspectFrame = inf
  end

  self.inspectFrame.editBox:SetText(dumpText)
  self.inspectFrame:Show()
end


NS.IsForbiddenFrame = IsForbiddenFrame
NS.SafeIsShown = SafeIsShown
NS.EnsureOverlapHooks = EnsureOverlapHooks
NS.IsDragonRank = IsDragonRank
NS.IsNpcHostileToPlayer = IsNpcHostileToPlayer
NS.ELITE_PORTRAIT_SIZE = ELITE_PORTRAIT_SIZE
NS.GetEliteRankColorHex = GetEliteRankColorHex
NS.ApplyStaticMobPortrait = ApplyStaticMobPortrait
NS.CreatePortraitLevelBadge = CreatePortraitLevelBadge
NS.UpdatePortraitLevelBadge = UpdatePortraitLevelBadge
NS.ShowEliteMobDBTooltip = ShowEliteMobDBTooltip

function Flow:CollectQuestObjectiveMobIDs(qData)
  local ids = {}
  local seen = {}
  local function add(id)
    if type(id) == "number" and id > 0 and not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  if not qData then
    return ids
  end

  local doneTexts = {}
  local objList = qData.fullObjectives or qData.objectives or {}
  for _, objEntry in ipairs(objList) do
    if type(objEntry) == "table" and objEntry.done and type(objEntry.text) == "string" and objEntry.text ~= "" then
      doneTexts[#doneTexts + 1] = objEntry.text:lower()
    end
  end
  local function isLabelDone(label)
    if type(label) ~= "string" or label == "" then return false end
    local needle = label:lower()
    for _, dt in ipairs(doneTexts) do
      if dt:find(needle, 1, true) then
        return true
      end
    end
    return false
  end

  if qData.questData and type(qData.questData.objectives) == "table" and type(qData.questData.objectives[1]) == "table" then
    for _, creature in ipairs(qData.questData.objectives[1]) do
      local npcID = type(creature) == "table" and creature[1]
      if type(npcID) == "number" and npcID > 0 then
        local cLabel = (type(creature) == "table" and type(creature[2]) == "string" and creature[2] ~= "" and creature[2])
          or DB:GetNpcName(npcID)
        if not isLabelDone(cLabel) then
          add(npcID)
        end
      end
    end
  end

  if type(qData.dropSources) == "table" then
    for _, ds in ipairs(qData.dropSources) do
      if not isLabelDone(ds.item) and type(ds.sourceEntries) == "table" then
        for _, se in ipairs(ds.sourceEntries) do
          add(se.id or se.npcID)
        end
      end
    end
  end

  return ids
end

local questMobInfoCards = {}
local questMobInfoCardsKey = nil
function Flow:HideQuestMobInfoCard()
  questMobInfoCardsKey = nil
  for i = 1, #questMobInfoCards do
    questMobInfoCards[i]:Hide()
  end
end

function Flow:ShowQuestMobInfoCard(npcIDs, anchorFrame)
  if type(npcIDs) == "number" then
    npcIDs = { npcIDs }
  end
  if type(npcIDs) ~= "table" or #npcIDs == 0 then
    self:HideQuestMobInfoCard()
    return
  end

  local anchor = anchorFrame or GameTooltip
  local uniqueIDs = {}
  local seen = {}
  for _, id in ipairs(npcIDs) do
    if type(id) == "number" and id > 0 and not seen[id] then
      seen[id] = true
      uniqueIDs[#uniqueIDs + 1] = id
    end
  end
  if #uniqueIDs == 0 then
    self:HideQuestMobInfoCard()
    return
  end

  local keyParts = {}
  for i = 1, #uniqueIDs do
    keyParts[i] = tostring(uniqueIDs[i])
  end
  local newKey = tostring(anchor) .. ":" .. table.concat(keyParts, ",")
  if questMobInfoCardsKey == newKey then
    return
  end

  self:HideQuestMobInfoCard()
  questMobInfoCardsKey = newKey
  for idx, npcID in ipairs(uniqueIDs) do
    local card = questMobInfoCards[idx]
    if not card then
      card = CreateFrame("Frame", "TheFlowQuestMobInfoCard" .. idx, UIParent, "BackdropTemplate")
      card:SetSize(230, 70)
      card:SetFrameStrata("TOOLTIP")
      card:SetClampedToScreen(true)
      if card.SetBackdrop then
        card:SetBackdrop({
          bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
          edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
          tile = true, tileSize = 16, edgeSize = 14,
          insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        card:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
        card:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
      end

      local portraitBg = card:CreateTexture(nil, "BACKGROUND")
      portraitBg:SetSize(ELITE_PORTRAIT_SIZE, ELITE_PORTRAIT_SIZE)
      portraitBg:SetPoint("LEFT", 10, 0)
      portraitBg:SetColorTexture(0.12, 0.14, 0.18, 0.9)

      local portrait = CreateFrame("PlayerModel", nil, card)
      portrait:SetSize(ELITE_PORTRAIT_SIZE, ELITE_PORTRAIT_SIZE)
      portrait:SetPoint("LEFT", 10, 0)
      card.portrait = portrait
      card.levelBadge = CreatePortraitLevelBadge(card, portrait)

      card.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      card.name:SetPoint("TOPLEFT", portrait, "TOPRIGHT", 10, 6)
      card.name:SetWidth(158)
      card.name:SetJustifyH("LEFT")

      card.rank = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      card.rank:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
      card.rank:SetWidth(158)
      card.rank:SetJustifyH("LEFT")

      card.status = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      card.status:SetPoint("TOPLEFT", card.rank, "BOTTOMLEFT", 0, -3)
      card.status:SetWidth(158)
      card.status:SetJustifyH("LEFT")

      questMobInfoCards[idx] = card
    end

    local info = DB:GetNpcInfo(npcID) or {}
    local rank = info.rank or 0
    local colorHex = (rank >= 1 and rank <= 4) and GetEliteRankColorHex(rank) or "|cffe6e6e6"
    local rankText = ELITE_RANK_LABELS[rank] or "Normal"
    local mobName = info.name or DB:GetNpcName(npcID)
    local record = TheFlowDB and TheFlowDB.eliteMobCatalog and TheFlowDB.eliteMobCatalog[npcID]

    card.name:SetText(colorHex .. mobName .. "|r")
    card.rank:SetText(colorHex .. rankText .. "|r")
    if type(record) == "table" then
      card.status:SetText(record.killed and ("|cff9ca3af" .. L.ELITE_MOBS_KILLED .. "|r")
        or ("|cffff5555" .. L.ELITE_MOBS_NOT_KILLED .. "|r"))
    else
      card.status:SetText("")
    end

    ApplyStaticMobPortrait(card.portrait, npcID)
    UpdatePortraitLevelBadge(card.levelBadge, info, rank)

    card:ClearAllPoints()
    if idx == 1 then
      card:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
    else
      card:SetPoint("TOPLEFT", questMobInfoCards[idx - 1], "BOTTOMLEFT", 0, -4)
    end
    card:Show()
  end
end

function Flow:ToggleDungeonSearchFrame()
  if not self.dungeonSearchFrame then
    local frame = CreateFrame("Frame", "TheFlowDungeonSearchFrame", UIParent, "BackdropTemplate")
    frame:SetSize(280, 320)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then
      frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
      })
      frame:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
      frame:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
    end
    frame:Hide()

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("|cffffd100" .. (L.DUNGEON_LABEL or "Dungeon") .. " - " .. (SEARCH or "Search") .. "|r")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)

    local searchBox = CreateFrame("EditBox", "TheFlowDungeonSearchBox", frame, "InputBoxTemplate")
    searchBox:SetSize(244, 22)
    searchBox:SetPoint("TOPLEFT", 18, -36)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnEscapePressed", function(eb)
      eb:ClearFocus()
      frame:Hide()
    end)
    frame.searchBox = searchBox

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -66)
    scroll:SetPoint("BOTTOMRIGHT", -30, 12)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(232, 20)
    scroll:SetScrollChild(content)
    frame.scroll = scroll
    frame.content = content
    frame.rows = {}

    local function renderResults()
      local query = string.lower(searchBox:GetText() or "")
      query = query:match("^%s*(.-)%s*$") or ""
      local dungeons = DB:GetAvailableDungeons()
      local matches = {}
      for _, d in ipairs(dungeons) do
        if query == "" or (type(d.name) == "string" and string.lower(d.name):find(query, 1, true)) then
          matches[#matches + 1] = d
        end
      end

      for _, row in ipairs(frame.rows) do
        row:Hide()
      end

      local currentID = Flow:GetSelectedDungeonAreaID()
      for i, d in ipairs(matches) do
        local row = frame.rows[i]
        if not row then
          row = CreateFrame("Button", nil, content)
          row:SetSize(230, 20)
          row.hl = row:CreateTexture(nil, "HIGHLIGHT")
          row.hl:SetAllPoints()
          row.hl:SetColorTexture(1, 0.82, 0.15, 0.18)
          row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
          row.text:SetPoint("LEFT", 4, 0)
          row.text:SetWidth(222)
          row.text:SetJustifyH("LEFT")
          row:SetScript("OnClick", function(btn)
            if btn.areaID then
              Flow:SetSelectedDungeonAreaID(btn.areaID)
              Flow:Refresh(false, false)
              frame:Hide()
            end
          end)
          frame.rows[i] = row
        end
        row.areaID = d.areaID
        row.text:SetText((d.areaID == currentID and "|cffffd100" or "|cffe6e6e6") .. d.name .. "|r")
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 21)
        row:Show()
      end
      content:SetHeight(math.max(20, #matches * 21))
      scroll:SetVerticalScroll(0)
    end

    searchBox:SetScript("OnTextChanged", renderResults)
    frame:SetScript("OnShow", function()
      searchBox:SetText("")
      renderResults()
      searchBox:SetFocus()
    end)
    self.dungeonSearchFrame = frame
  end

  if self.dungeonSearchFrame:IsShown() then
    self.dungeonSearchFrame:Hide()
  else
    self.dungeonSearchFrame:Show()
  end
end

local questTooltipModFrame = CreateFrame("Frame")
questTooltipModFrame:RegisterEvent("MODIFIER_STATE_CHANGED")
questTooltipModFrame:SetScript("OnEvent", function(_, _, key)
  if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
  if IsShiftKeyDown() then
    local btn = Flow.hoveredQuestBtn
    if btn and btn.questData then
      Flow.questTooltipPinned = true
      local mobIDs = Flow:CollectQuestObjectiveMobIDs(btn.questData)
      if #mobIDs > 0 then
        Flow:ShowQuestMobInfoCard(mobIDs, GameTooltip)
      end
    end
  else
    Flow:HideQuestMobInfoCard()
    if Flow.questTooltipPinned and not Flow.hoveredQuestBtn then
      Flow.questTooltipPinned = false
      Flow:ClearMapHighlight()
      GameTooltip:Hide()
    end
  end
end)
