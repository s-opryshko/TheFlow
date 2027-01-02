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
local QUEST_ACTION_WIDTH = HEADER_BTN_SIZE + 4
local CARD_WIDTH = 442
local SCROLLBAR_RESERVE = 21
local WINDOW_PAD = 8 -- same margin on all four sides of the window
local CONTENT_TOP = WINDOW_PAD + HEADER_BTN_SIZE + 4
local COLLAPSED_HEIGHT = WINDOW_PAD * 2 + HEADER_BTN_SIZE
local WINDOW_WIDTH = CARD_WIDTH + WINDOW_PAD * 2 + SCROLLBAR_RESERVE
local CARD_CONTENT_LEFT = 8
local TOOLTIP_GAP = 6
-- Card layout: rows (and their hover highlight) fill the card inside its border.
local CARD_INSET = 3      -- border of the card backdrop
local ROW_PAD = 4         -- least space above and below a row's text
local ROW_ICON_X = 5      -- column reserved for the ! / ? icon
local ROW_TEXT_X = 23     -- quest text starts here with or without an icon
local ICON_MARGIN = 1     -- above, right of and below the quest item icon
-- Frame spacing between cards. The window border is drawn inward, so this is smaller
-- than the window margin to look the same as the gap at the sides.
local CARD_GAP = 4
local function GetCurrentCardWidth()
  return Flow.contentFrame and Flow.contentFrame:GetWidth() or CARD_WIDTH
end

local L_LOADING_DB = L.LOADING_DB
local L_CLICK_MAP = L.CLICK_MAP
local L_SHIFT_DB = L.SHIFT_DB

local mapAreaFills = {}
local mapAreaOverlay = nil
local highlightedQuestID = nil
local prevSuperTrackedQuestID = nil
local mapHooksInstalled = false
local overlapHooksInstalled = false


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

-- Esc closes the named frame, the way it closes the game's own windows
local function CloseOnEscape(name)
  if UISpecialFrames then table.insert(UISpecialFrames, name) end
end
NS.CloseOnEscape = CloseOnEscape

local function SafeIsShown(f)
  if type(f) ~= "table" or type(f.IsShown) ~= "function" then return false end
  if IsForbiddenFrame(f) then return false end
  local ok, shown = pcall(f.IsShown, f)
  return ok and shown and true or false
end

-- IsShown stays true for children of a closed window (the mail inbox, for one)
local function IsOnScreen(f)
  if not SafeIsShown(f) or type(f.IsVisible) ~= "function" then return false end
  local ok, visible = pcall(f.IsVisible, f)
  return ok and visible and true or false
end

-- heightA replaces the height of frameA, measured down from its top
local function FramesOverlap(frameA, frameB, heightA)
  if not SafeIsShown(frameA) or not IsOnScreen(frameB) then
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
  if heightA then bA = tA - heightA end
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

-- The game's own map is never treated as a blocking window (Flow itself opens it).
-- Leatrix Maps turns it into a movable window with the quest log beside it, which
-- is watched like any other.
local function IsLeatrixMapsLoaded()
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  return isLoaded and isLoaded("Leatrix_Maps") and true or false
end

-- Leatrix windows (its map among them) must lie above Flow's, so with Leatrix
-- loaded every Flow window goes to a low strata. Secondary windows get a higher
-- level there, to stay above the quest window.
function NS.SetWindowStrata(frame, strata, secondary)
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if isLoaded and (isLoaded("Leatrix_Maps") or isLoaded("Leatrix_Plus")) then
    frame:SetFrameStrata("LOW")
    if secondary then frame:SetFrameLevel(100) end
  else
    frame:SetFrameStrata(strata)
  end
end

local function IsExcludedFromOverlap(name)
  if name == "TheFlowFrame" then return true end
  return name == "WorldMapFrame" and not IsLeatrixMapsLoaded()
end

-- Windows that cover the place of the expanded Flow window, whether or not it is
-- collapsed right now
-- Calls visit(name) for every window worth watching: the list above, Blizzard's
-- panels, the bags, and whatever closes on Esc, which is how other addons' windows
-- usually register themselves
local function ForEachWatchedName(visit)
  for _, name in ipairs(OVERLAP_WATCH_FRAMES) do visit(name) end
  for name in pairs(type(_G.UIPanelWindows) == "table" and _G.UIPanelWindows or {}) do visit(name) end
  if IsLeatrixMapsLoaded() then
    visit("WorldMapFrame")
    visit("QuestMapFrame")
  end
  for i = 1, 13 do visit("ContainerFrame" .. i) end
  visit("ContainerFrameCombinedBags")
  for _, name in ipairs(UISpecialFrames or {}) do
    -- not our own windows, and not drop-down menus (Flow's zone list opens over it)
    if type(name) == "string" and not name:find("^TheFlow") and not name:find("DropDown") then
      visit(name)
    end
  end
end

-- Some addons list an invisible full-screen frame only to catch Esc
local function CoversWholeScreen(frame)
  local ok, w, h, scale = pcall(function()
    return frame:GetWidth(), frame:GetHeight(), frame:GetEffectiveScale()
  end)
  if not ok or not w or not h then return false end
  local screenScale = UIParent:GetEffectiveScale()
  return w * scale >= UIParent:GetWidth() * screenScale * 0.9
    and h * scale >= UIParent:GetHeight() * screenScale * 0.9
end

local function GetOverlappingBlockingWindows()
  local overlapping, seen = {}, {}
  local height = TheFlowDB.collapsed and Flow.expandedHeight or nil
  local function addIfOverlapping(frame)
    if frame and not seen[frame] then
      seen[frame] = true
      if FramesOverlap(Flow, frame, height) and not CoversWholeScreen(frame) then
        overlapping[frame] = true
      end
    end
  end

  ForEachWatchedName(function(name)
    if type(name) == "string" and not IsExcludedFromOverlap(name) then
      addIfOverlapping(_G[name])
    end
  end)
  Flow.overlappingBlockers = overlapping
  return overlapping
end

-- Overlapping Blizzard panels collapse Flow without changing its anchor.
function Flow:CheckOverlapAndAutoCollapse()
  if not self:IsShown() or not TheFlowDB.shown then
    self.overlappingBlockers = nil
    return
  end

  -- Every newly opened window collapses Flow, also after it was expanded by hand
  -- while another window was already open.
  local previous = self.overlappingBlockers or {}
  if not TheFlowDB.collapsed then self.expandedHeight = self:GetHeight() end
  local overlapping = GetOverlappingBlockingWindows()
  local opened = false
  for frame in pairs(overlapping) do
    if not previous[frame] then opened = true end
  end

  if opened then
    if not TheFlowDB.collapsed then
      TheFlowDB.autoCollapsed = true
      TheFlowDB.collapsed = true
      self:ApplyCollapsedState()
    end
  elseif not next(overlapping) and TheFlowDB.autoCollapsed then
    TheFlowDB.autoCollapsed = false
    if TheFlowDB.collapsed then
      TheFlowDB.collapsed = false
      self:ApplyCollapsedState()
    end
  end
end

local overlapHooked = {}
local function EnsureOverlapHooks()
  local function hookByName(name)
    if overlapHooked[name] or IsExcludedFromOverlap(name) then return end
    local f = _G[name]
    if type(f) == "table" and not IsForbiddenFrame(f) and type(f.HookScript) == "function" then
      overlapHooked[name] = true
      pcall(function()
        f:HookScript("OnShow", function() Flow:CheckOverlapAndAutoCollapse() end)
        f:HookScript("OnHide", function() Flow:CheckOverlapAndAutoCollapse() end)
      end)
    end
  end
  ForEachWatchedName(function(name)
    if type(name) == "string" then hookByName(name) end
  end)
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
  -- Creature-0-server-instance-zoneUID-npcID-spawnUID
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

local function IsDragonRank(rank)
  return rank == 1 or rank == 2 or rank == 3 or rank == 4
end

-- One-time cleanup: sightings used to be saved under the zone number instead of the
-- NPC ID. Move their kills to the real records (matched by name) and drop them.
local function RepairEliteMobCatalog(npcIDs)
  if TheFlowDB.eliteGuidRepaired then return end
  local known = {}
  for _, id in ipairs(npcIDs) do known[id] = true end

  local killedNames, bad = {}, {}
  for id, record in pairs(TheFlowDB.eliteMobCatalog) do
    if not known[id] then
      bad[#bad + 1] = id
      if record.killed and record.name then killedNames[record.name] = true end
    end
  end
  for _, id in ipairs(bad) do
    TheFlowDB.eliteMobCatalog[id] = nil
  end
  for _, record in pairs(TheFlowDB.eliteMobCatalog) do
    if killedNames[record.name] then record.killed = true end
  end
  TheFlowDB.eliteGuidRepaired = true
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
    RepairEliteMobCatalog(npcIDs)
    updated = true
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

  if self.AlertEliteUnit then self:AlertEliteUnit(unit, npcID, name) end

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

-- Bumped after creature data has been requested, so that portraits are loaded again.
NS.portraitGeneration = 0

local function FramePortrait(model)
  model:SetPortraitZoom(1)
  model:SetPosition(0, 0, 0)
  model:SetFacing(0)
  if model.SetPaused then
    model:SetPaused(true)
  end
  if model.FreezeAnimation then
    model:FreezeAnimation(0, 0, 0)
  end
end

local function ApplyStaticMobPortrait(model, npcID)
  if not model or not npcID then return end
  if model._theFlowNpcID == npcID and model._theFlowLoaded
    and model._theFlowGeneration == NS.portraitGeneration then
    return
  end
  if not model._theFlowHooked then
    model._theFlowHooked = true
    -- The model arrives later, which resets the camera; hidden frames lose it.
    model:HookScript("OnModelLoaded", function(self)
      self._theFlowLoaded = true
      pcall(FramePortrait, self)
    end)
    model:HookScript("OnHide", function(self)
      self._theFlowLoaded = false
    end)
  end
  model._theFlowNpcID = npcID
  model._theFlowGeneration = NS.portraitGeneration
  model._theFlowLoaded = false
  pcall(function()
    -- Clearing first: an unknown creature must not keep the previous mob's model.
    model:ClearModel()
    model:SetCreature(npcID)
    FramePortrait(model)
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

  NS.Tooltip:SetOwner(owner, "ANCHOR_RIGHT")
  NS.Tooltip:AddLine(colorHex .. name .. "|r")
  if type(info.subName) == "string" and info.subName ~= "" then
    NS.Tooltip:AddLine("|cffd1d5db<" .. info.subName .. ">|r")
  end
  NS.Tooltip:AddDoubleLine("Rank:", colorHex .. rankLabel .. "|r", 0.75, 0.75, 0.75)
  NS.Tooltip:AddDoubleLine("Level:", colorHex .. FormatNpcLevelText(info, rank) .. "|r", 0.75, 0.75, 0.75)
  NS.Tooltip:AddDoubleLine(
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
  NS.Tooltip:AddDoubleLine("Reaction:", facText, 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
  if type(info.factionID) == "number" and info.factionID > 0 then
    NS.Tooltip:AddDoubleLine("Faction ID:", tostring(info.factionID), 0.75, 0.75, 0.75, 0.85, 0.85, 0.85)
  end

  if type(info.zoneID) == "number" and info.zoneID > 0 then
    local zName = DB:GetZoneDisplayName(info.zoneID, DB:GetUiMapID(info.zoneID))
    NS.Tooltip:AddDoubleLine("Primary Zone:", zName or tostring(info.zoneID), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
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
      NS.Tooltip:AddLine(" ")
      NS.Tooltip:AddLine(string.format("|cffffd100Spawns (%d):|r", totalSpawns))
      for i = 1, math.min(#zoneLines, 6) do
        NS.Tooltip:AddLine(zoneLines[i], 0.85, 0.85, 0.85)
      end
      if #zoneLines > 6 then
        NS.Tooltip:AddLine(string.format("  ... (+%d more zones)", #zoneLines - 6), 0.65, 0.65, 0.65)
      end
    end
  end

  local function addQuestList(label, questIDs)
    if type(questIDs) ~= "table" or #questIDs == 0 then return end
    NS.Tooltip:AddLine(" ")
    NS.Tooltip:AddLine("|cffffd100" .. label .. ":|r")
    for i = 1, math.min(#questIDs, 5) do
      local qid = questIDs[i]
      local q = DB:GetQuest(qid)
      local qName = (q and q.name) or ("Quest #" .. tostring(qid))
      NS.Tooltip:AddLine("  " .. qName, 0.9, 0.9, 0.9)
    end
    if #questIDs > 5 then
      NS.Tooltip:AddLine(string.format("  ... (+%d more)", #questIDs - 5), 0.65, 0.65, 0.65)
    end
  end
  addQuestList("Starts Quests", info.questStarts)
  addQuestList("Ends Quests", info.questEnds)

  if type(info.npcFlags) == "number" and info.npcFlags > 0 then
    NS.Tooltip:AddDoubleLine("NPC Flags:", tostring(info.npcFlags), 0.75, 0.75, 0.75, 0.75, 0.75, 0.75)
  end

  NS.Tooltip:Show()
end

local function ShowEliteMobPinTooltip(marker)
  if not marker or not marker.npcID then return end
  if not eliteMobTooltipCard then
    local card = CreateFrame("Frame", "TheFlowEliteMobTooltipCard", UIParent, "BackdropTemplate")
    card:SetSize(230, 74)
    card:SetFrameStrata("TOOLTIP")
    card:SetClampedToScreen(true)
    if card.SetBackdrop then
      card:SetBackdrop(NS.BACKDROP)
      card:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
      card:SetBackdropBorderColor(unpack(NS.BORDER))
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

-- Soft-edged area around map points (percent coordinates). colorFor(locked) -> r, g, b, a
local function DrawAreaHighlight(overlay, pool, canvas, cw, ch, points, colorFor)
    -- finer grid + soft (feathered) rim so the edges of the area are smooth instead of blocky
    local GRID_COLS = 200
    local GRID_ROWS = 134
    local RADIUS_X = 3.2
    local RADIUS_Y = 4.6
    local INNER = 0.78  -- fully opaque up to this fraction of the radius
    local OUTER = 1.12  -- fades to transparent at this fraction
    local filledCells = {}

    for _, pt in ipairs(points) do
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
      local tex = pool[cellIdx]
      if not tex then
        tex = overlay:CreateTexture(nil, "ARTWORK")
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        if tex.SetSnapToPixelGrid then
          tex:SetSnapToPixelGrid(true)
          tex:SetTexelSnappingBias(0)
        end
        pool[cellIdx] = tex
      end
      local xLeft = math.floor(((cell.gx - 1) / GRID_COLS) * cw + 0.5)
      local xRight = math.floor((cell.gx / GRID_COLS) * cw + 0.5)
      local yTop = math.floor(((cell.gy - 1) / GRID_ROWS) * ch + 0.5)
      local yBottom = math.floor((cell.gy / GRID_ROWS) * ch + 0.5)

      tex:SetParent(overlay)
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", xLeft, -yTop)
      tex:SetPoint("BOTTOMRIGHT", canvas, "TOPLEFT", xRight, -yBottom)
      local cr, cg, cb, ca = colorFor(cell.locked)
      tex:SetVertexColor(cr, cg, cb, ca * cell.f)
      tex:Show()
    end
    for i = cellIdx + 1, #pool do
      pool[i]:Hide()
    end
end

local AREA_RADIUS_X, AREA_RADIUS_Y = 3.2, 4.6 -- same radii as DrawAreaHighlight

-- Spawn data never changes, so points and centers are worked out once per mob and map.
local eliteAreaCache = {}

-- All spawn and patrol points of a mob on the given map, in percent coordinates.
local function GetEliteMobMapPoints(npcID, mapID, spawnsOnly)
  local points, seen = {}, {}
  if not mapID then return points end
  local cacheKey = npcID .. ":" .. mapID .. (spawnsOnly and ":s" or "")
  if eliteAreaCache[cacheKey] then return eliteAreaCache[cacheKey].points, eliteAreaCache[cacheKey] end

  local function add(x, y)
    local key = math.floor(x * 10 + 0.5) * 10000 + math.floor(y * 10 + 0.5)
    if not seen[key] then
      seen[key] = true
      points[#points + 1] = { x = x, y = y }
    end
  end

  local function read(coord)
    if type(coord) ~= "table" then return nil end
    local x, y = tonumber(coord[1]), tonumber(coord[2])
    if not x or not y or x <= 0 or y <= 0 or x > 100 or y > 100 then return nil end
    if x <= 1 and y <= 1 then
      x, y = x * 100, y * 100
    end
    return x, y
  end

  local function onThisMap(zoneID)
    local zone = tonumber(zoneID) or zoneID
    if type(zone) == "number" and DB:IsDungeonArea(zone) then return false end
    return zone == mapID or (type(zone) == "number" and DB:GetUiMapID(zone) == mapID)
  end

  for zoneID, coords in pairs(DB:GetNpcSpawns(npcID) or {}) do
    if onThisMap(zoneID) and type(coords) == "table" then
      for _, coord in ipairs(coords) do
        local x, y = read(coord)
        if x then add(x, y) end
      end
    end
  end

  for zoneID, paths in pairs((not spawnsOnly and DB:GetNpcWaypoints(npcID)) or {}) do
    if onThisMap(zoneID) and type(paths) == "table" then
      for _, path in ipairs(paths) do
        local px, py
        for _, coord in ipairs(type(path) == "table" and path or {}) do
          local x, y = read(coord)
          if x then
            -- fill long straight legs so the highlighted route has no gaps
            if px then
              local steps = math.floor(math.max(math.abs(x - px), math.abs(y - py)) / 2)
              for i = 1, steps do
                add(px + (x - px) * i / (steps + 1), py + (y - py) * i / (steps + 1))
              end
            end
            add(x, y)
            px, py = x, y
          end
        end
      end
    end
  end

  local cached = { points = points }
  eliteAreaCache[cacheKey] = cached
  return points, cached
end

-- Elite alert: only for a live mob whose nameplate the client is showing
local ALERT_REARM = 60 -- seconds without its nameplate before the same mob is announced again
local alertSeen = {}

-- Stays on screen until closed: unlike the quest window it does not collapse or fade
local alertWindow
local alertWanted = false

local function CreateEliteAlertWindow()
  local frame = CreateFrame("Frame", "TheFlowEliteAlertFrame", UIParent, "BackdropTemplate")
  frame:SetSize(280, 72)
  NS.SetWindowStrata(frame, "HIGH", true)
  frame:SetClampedToScreen(true)
  frame:SetBackdrop(NS.BACKDROP)
  frame:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
  frame:SetBackdropBorderColor(unpack(NS.BORDER))

  local saved = TheFlowDB.eliteAlertPoint
  if saved then
    frame:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
  else
    frame:SetPoint("TOP", UIParent, "TOP", 0, -160)
  end
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    TheFlowDB.eliteAlertPoint = { point, relPoint, x, y }
  end)

  frame.portrait = frame:CreateTexture(nil, "ARTWORK")
  frame.portrait:SetSize(56, 56)
  frame.portrait:SetPoint("LEFT", 8, 0)

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  frame.title:SetPoint("TOPLEFT", 72, -12)
  frame.title:SetJustifyH("LEFT")

  frame.name = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  frame.name:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -8)
  frame.name:SetWidth(198)
  frame.name:SetJustifyH("LEFT")

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function()
    alertWanted = false
    frame:Hide()
  end)

  -- The game also closes "Esc" windows when it opens some of its panels; come back then
  frame:SetScript("OnHide", function(self)
    if not alertWanted or self:IsShown() then return end
    if IsKeyDown and IsKeyDown("ESCAPE") then
      alertWanted = false
    elseif C_Timer and C_Timer.After then
      C_Timer.After(0, function()
        if alertWanted then self:Show() end
      end)
    end
  end)
  CloseOnEscape("TheFlowEliteAlertFrame")
  return frame
end

local function ShowEliteAlert(unit, name)
  alertWindow = alertWindow or CreateEliteAlertWindow()
  alertWindow.title:SetText(L.ELITE_ALERT_TITLE)
  alertWindow.name:SetText(name)
  -- taken now, while the nameplate still exists
  pcall(SetPortraitTexture, alertWindow.portrait, unit)
  alertWanted = true
  alertWindow:Show()
  if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master") end
  print("|cffffd100[The Flow]|r " .. string.format(L.ELITE_ALERT_SEEN, name))
end

function Flow:HideEliteAlert()
  alertWanted = false
  if alertWindow then alertWindow:Hide() end
end

function Flow:AlertEliteUnit(unit, npcID, name)
  if not TheFlowDB.eliteAlert or unit:sub(1, 9) ~= "nameplate" then return end
  local okDead, dead = pcall(UnitIsDead, unit)
  local okFoe, foe = pcall(UnitCanAttack, "player", unit)
  if not okDead or not okFoe or IsSecretValue(dead) or IsSecretValue(foe) or dead or not foe then return end
  local now = GetTime()
  local last = alertSeen[npcID]
  alertSeen[npcID] = now
  if not last or (now - last) > ALERT_REARM then
    ShowEliteAlert(unit, name or ("NPC " .. npcID))
  end
end


local function AreaDistance(a, x, y)
  local dx, dy = (a.x - x) / AREA_RADIUS_X, (a.y - y) / AREA_RADIUS_Y
  return math.sqrt(dx * dx + dy * dy)
end

-- Center of the mob's highlighted area. With several separate areas, the biggest one;
-- if its middle falls outside it (ring or curved route), the closest spot inside.
local function GetAreaCenter(points)
  local visited, best = {}, nil
  for start = 1, #points do
    if not visited[start] then
      visited[start] = true
      local cluster = { points[start] }
      local i = 1
      while i <= #cluster do
        local p = cluster[i]
        for j = 1, #points do
          if not visited[j] and AreaDistance(points[j], p.x, p.y) <= 2 then
            visited[j] = true
            cluster[#cluster + 1] = points[j]
          end
        end
        i = i + 1
      end
      if not best or #cluster > #best then best = cluster end
    end
  end
  if not best then return nil end

  local sumX, sumY = 0, 0
  for _, p in ipairs(best) do
    sumX, sumY = sumX + p.x, sumY + p.y
  end
  local x, y = sumX / #best, sumY / #best

  local nearest, distance
  for _, p in ipairs(best) do
    local d = AreaDistance(p, x, y)
    if not distance or d < distance then nearest, distance = p, d end
  end
  if distance > 0.8 then
    local t = 0.8 / distance
    x, y = nearest.x + (x - nearest.x) * t, nearest.y + (y - nearest.y) * t
  end
  return x, y
end

-- Closest free position to (px, py) in canvas units, searching outwards in rings.
local function FindFreeSpot(taken, px, py, width, height)
  local GAP = 13 -- marker is 12
  local function free(x, y)
    if x < 0 or y < 0 or x > width or y > height then return false end
    for _, t in ipairs(taken) do
      if (t.x - x) ^ 2 + (t.y - y) ^ 2 < GAP * GAP then return false end
    end
    return true
  end
  if free(px, py) then return px, py end
  for ring = 1, 12 do
    local count = ring * 8
    for i = 0, count - 1 do
      local angle = i / count * 2 * math.pi
      local x, y = px + math.cos(angle) * ring * GAP / 2, py + math.sin(angle) * ring * GAP / 2
      if free(x, y) then return x, y end
    end
  end
  return px, py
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

  local points = GetEliteMobMapPoints(marker.npcID, mapID, true)

  local isKilled = marker.isKilled
  -- same opaque colors as the mob's main dot
  local r, g, b = 1, 0, 0
  if isKilled then
    r, g, b = 0.2, 0.85, 0.35
  end

  -- a single spawn point is already under the mob's own dot
  for i, pt in ipairs(#points > 1 and points or {}) do
    local dot = eliteHoverDots[i]
    if not dot then
      dot = eliteMapOverlay:CreateTexture(nil, "ARTWORK")
      dot:SetSize(8, 8)
      dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
      eliteHoverDots[i] = dot
    end
    dot:ClearAllPoints()
    dot:SetPoint("CENTER", canvas, "TOPLEFT", (pt.x / 100) * canvasWidth, -(pt.y / 100) * canvasHeight)
    dot:SetVertexColor(r, g, b, 1)
    dot:Show()
  end

  -- lines only along known patrol routes
  if eliteMapOverlay.CreateLine then
    local used = 0
    for zoneID, paths in pairs(DB:GetNpcWaypoints(marker.npcID) or {}) do
      local zone = tonumber(zoneID) or zoneID
      local onMap = zone == mapID
        or (type(zone) == "number" and not DB:IsDungeonArea(zone) and DB:GetUiMapID(zone) == mapID)
      for _, path in ipairs(onMap and type(paths) == "table" and paths or {}) do
        local px, py
        for _, coord in ipairs(type(path) == "table" and path or {}) do
          local x = type(coord) == "table" and tonumber(coord[1])
          local y = type(coord) == "table" and tonumber(coord[2])
          if x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
            x, y = (x / 100) * canvasWidth, (y / 100) * canvasHeight
            if px then
              used = used + 1
              local line = eliteHoverLines[used]
              if not line then
                line = eliteMapOverlay:CreateLine(nil, "BACKGROUND")
                line:SetThickness(3)
                eliteHoverLines[used] = line
              end
              line:SetColorTexture(r, g, b, 1)
              line:SetStartPoint("TOPLEFT", canvas, px, -py)
              line:SetEndPoint("TOPLEFT", canvas, x, -y)
              line:Show()
            end
            px, py = x, y
          end
        end
      end
    end
  end
end

local function HideEliteMobPinTooltip()
  if eliteMobTooltipCard then
    eliteMobTooltipCard:Hide()
  end
  HideEliteMobHoverSpawns()
end

function Flow:UpdateEliteMobMarkers()
  if self.SyncEliteTableZone then self:SyncEliteTableZone() end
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

  local entries = {}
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
          local points, cached = GetEliteMobMapPoints(npcID, mapID)
          local x, y
          if #points == 1 then
            x, y = points[1].x, points[1].y
          elseif #points > 1 then
            if not cached.x then
              cached.x, cached.y = GetAreaCenter(points)
            end
            x, y = cached.x, cached.y
          end
          if x then
            entries[#entries + 1] = {
              npcID = npcID, record = record, rank = rank, killed = isKilled,
              x = x, y = y, single = (#points == 1),
            }
          end
        end
      end
    end
  end

  -- Single-spawn dots keep their exact position; center dots move aside to avoid overlap.
  table.sort(entries, function(a, b)
    if a.single ~= b.single then return a.single end
    return a.npcID < b.npcID
  end)

  local markerIndex = 0
  local taken = {}
  for _, entry in ipairs(entries) do
    local px, py = (entry.x / 100) * canvasWidth, (entry.y / 100) * canvasHeight
    if not entry.single then
      px, py = FindFreeSpot(taken, px, py, canvasWidth, canvasHeight)
    end
    taken[#taken + 1] = { x = px, y = py }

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
      marker:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      marker:SetScript("OnClick", function(pin, mouseButton)
        local npcID = pin.npcID
        HideEliteMobPinTooltip()
        if mouseButton == "RightButton" then
          Flow:SetEliteMobFilter(nil)
        else
          Flow:SetEliteMobFilter(npcID)
          Flow:ShowEliteMobTable()
        end
      end)
      eliteMapMarkers[markerIndex] = marker
    end
    marker.npcID = entry.npcID
    marker.mobName = entry.record.name or DB:GetNpcName(entry.npcID)
    marker.mobRank = entry.rank
    marker.isKilled = entry.killed
    marker.coordX = entry.x
    marker.coordY = entry.y
    marker:ClearAllPoints()
    marker:SetPoint("CENTER", canvas, "TOPLEFT", px, -py)
    if entry.killed then
      marker.tex:SetVertexColor(0.2, 0.85, 0.35, 1)
    else
      marker.tex:SetVertexColor(1, 0, 0, 1)
    end
    marker:Show()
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
      HideEliteMobPinTooltip()
      Flow.giverQuest = nil
      Flow:UpdateGiverHighlight()
    end)
    if WorldMapFrame.SetMapID then
      hooksecurefunc(WorldMapFrame, "SetMapID", function()
        Flow:ApplyBlizzardAreaHighlightSetting()
        Flow:UpdateEliteMobMarkers()
        Flow:UpdateGiverHighlight()
      end)
    end
    if WorldMapFrame.OnMapChanged then
      hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
        Flow:ApplyBlizzardAreaHighlightSetting()
        Flow:UpdateEliteMobMarkers()
        Flow:UpdateGiverHighlight()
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

-- Maps without art layers make Blizzard's map canvas throw when opened.
local function CanShowMap(uiMapID)
  if type(uiMapID) ~= "number" or uiMapID <= 0 then return false end
  if not (C_Map and C_Map.GetMapArtLayers) then return true end
  local ok, layers = pcall(C_Map.GetMapArtLayers, uiMapID)
  return ok and type(layers) == "table" and next(layers) ~= nil
end
NS.CanShowMap = CanShowMap

-- Instances have no world map of their own: dungeon area -> zone of its entrance.
local DUNGEON_ENTRANCE_ZONES = {
  [209] = 130, [491] = 17, [717] = 1519, [718] = 17, [719] = 331, [721] = 1,
  [722] = 17, [796] = 85, [1176] = 440, [1337] = 3, [1477] = 8, [1581] = 40,
  [1583] = 46, [1584] = 51, [2017] = 139, [2057] = 28, [2100] = 405,
  [2437] = 1637, [2557] = 357,
  [16544] = 36, [16550] = 33, [16554] = 16, [16611] = 1497, [16620] = 15,
  [16667] = 490, [16732] = 11, [16871] = 616, [16919] = 1537,
}

-- World map for a spawn zone key (area or map number). Instances give the zone of their entrance.
local function MapForZoneKey(zoneKey)
  local entrance = DUNGEON_ENTRANCE_ZONES[zoneKey]
  local id = DB:GetClassicUiMapID(entrance or zoneKey) or zoneKey
  return CanShowMap(id) and id or nil
end

local function AddSpawnMaps(maps, spawns)
  for zoneKey, coords in pairs(type(spawns) == "table" and spawns or {}) do
    zoneKey = tonumber(zoneKey)
    local located = DUNGEON_ENTRANCE_ZONES[zoneKey] ~= nil
    for _, point in ipairs(type(coords) == "table" and coords or {}) do
      if type(point) == "table" and (tonumber(point[1]) or 0) > 0 then located = true break end
    end
    local id = zoneKey and located and MapForZoneKey(zoneKey)
    if id then maps[id] = true end
  end
end

local function AddItemMaps(maps, itemID)
  if type(itemID) ~= "number" then return end
  for _, entry in ipairs(DB:GetItemDropNpcs(itemID) or {}) do
    AddSpawnMaps(maps, DB:GetNpcSpawns(type(entry) == "table" and entry[1] or entry))
  end
  for _, entry in ipairs(DB:GetItemObjectDrops(itemID) or {}) do
    AddSpawnMaps(maps, DB:GetObjectSpawns(type(entry) == "table" and entry[1] or entry))
  end
end

-- Maps where the next step of the quest happens: giver, objectives or turn-in.
local function GetQuestStepMaps(card)
  local maps = {}
  local quest = card.questID and DB:GetQuest(card.questID)
  if not quest then return maps end
  if card.status == "InProgress" or card.status == "Failed" then
    local obj = type(quest.objectives) == "table" and quest.objectives or {}
    for _, e in ipairs(obj[1] or {}) do
      if type(e) == "table" then AddSpawnMaps(maps, DB:GetNpcSpawns(e[1])) end
    end
    for _, e in ipairs(obj[2] or {}) do
      if type(e) == "table" then AddSpawnMaps(maps, DB:GetObjectSpawns(e[1])) end
    end
    for _, e in ipairs(obj[3] or {}) do
      if type(e) == "table" then AddItemMaps(maps, e[1]) end
    end
    local trigger = type(quest.triggerEnd) == "table" and quest.triggerEnd[2]
    AddSpawnMaps(maps, trigger)
  else
    local by = (card.status == "TurnIn") and quest.finishedBy or quest.startedBy
    by = type(by) == "table" and by or {}
    for _, npcID in ipairs(by[1] or {}) do AddSpawnMaps(maps, DB:GetNpcSpawns(npcID)) end
    for _, objID in ipairs(by[2] or {}) do AddSpawnMaps(maps, DB:GetObjectSpawns(objID)) end
    for _, itemID in ipairs(by[3] or {}) do AddItemMaps(maps, itemID) end
  end
  return maps
end

local function ResolveShowableMap(q)
  if not q then return nil end
  -- The zone data can give an area number (Undercity 1497) where the map number
  -- (1458) is needed.
  local viewed = CanShowMap(q.uiMapID) and q.uiMapID or MapForZoneKey(q.areaID) or MapForZoneKey(q.uiMapID)
  local maps = GetQuestStepMaps(q)
  if viewed and maps[viewed] then return viewed end
  local best
  for id in pairs(maps) do
    if not best or id < best then best = id end
  end
  return best or viewed
end

-- Dungeon mode: the quest's giver (or rewarder, when ready to turn in) stays marked
-- on the world map after clicking the quest, until the map is closed.
local giverOverlay
local giverCells, giverIcons = {}, {}

function Flow:UpdateGiverHighlight()
  for _, t in ipairs(giverCells) do t:Hide() end
  for _, t in ipairs(giverIcons) do t:Hide() end

  local q = self.giverQuest
  if not q or TheFlowDB.viewMode ~= "dungeon" then return end
  local canvas = GetWorldMapCanvas()
  if not canvas or IsForbiddenFrame(canvas) or not WorldMapFrame or not WorldMapFrame.GetMapID then return end
  local mapID = WorldMapFrame:GetMapID()
  local cw, ch = canvas:GetWidth(), canvas:GetHeight()
  if not mapID or not cw or cw <= 0 or not ch or ch <= 0 then return end

  local quest = DB:GetQuest(q.questID)
  if not quest then return end
  local by = (q.status == "TurnIn") and quest.finishedBy or quest.startedBy
  if type(by) ~= "table" then return end

  local points = {}
  local function addSpawns(spawns)
    for zoneKey, coords in pairs(type(spawns) == "table" and spawns or {}) do
      local zone = tonumber(zoneKey)
      if zone and (zone == mapID or DB:GetUiMapID(zone) == mapID or DB:GetClassicUiMapID(zone) == mapID) then
        for _, coord in ipairs(type(coords) == "table" and coords or {}) do
          local x = type(coord) == "table" and tonumber(coord[1])
          local y = type(coord) == "table" and tonumber(coord[2])
          if x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
            points[#points + 1] = { x = x, y = y }
          end
        end
        if #points > 0 then return end -- the same zone can be listed under two keys
      end
    end
  end
  for _, npcID in ipairs(by[1] or {}) do addSpawns(DB:GetNpcSpawns(npcID)) end
  for _, objID in ipairs(by[2] or {}) do addSpawns(DB:GetObjectSpawns(objID)) end
  if #points == 0 then return end

  if not giverOverlay then
    giverOverlay = CreateFrame("Frame", nil, canvas)
    giverOverlay:SetFrameStrata("FULLSCREEN")
    giverOverlay:SetFrameLevel(980)
  end
  giverOverlay:SetParent(canvas)
  giverOverlay:SetAllPoints(canvas)
  giverOverlay:Show()

  DrawAreaHighlight(giverOverlay, giverCells, canvas, cw, ch, points, function()
    return 1.0, 0.82, 0.0, 0.55
  end)

  local texture = (q.status == "TurnIn") and "Interface\\GossipFrame\\ActiveQuestIcon"
    or "Interface\\GossipFrame\\AvailableQuestIcon"
  for i, pt in ipairs(points) do
    local icon = giverIcons[i]
    if not icon then
      icon = giverOverlay:CreateTexture(nil, "OVERLAY")
      icon:SetSize(24, 24)
      giverIcons[i] = icon
    end
    icon:SetTexture(texture)
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", canvas, "TOPLEFT", (pt.x / 100) * cw, -(pt.y / 100) * ch)
    icon:Show()
  end
end

function Flow:HighlightQuestOnMap(q, forceOpenMap)
  if forceOpenMap then
    local marked = q and TheFlowDB.viewMode == "dungeon"
      and (q.status == "Available" or q.status == "ChainLocked" or q.status == "TurnIn")
    self.giverQuest = marked and q or nil
    local mapID = ResolveShowableMap(q)
    if C_Map and C_Map.OpenWorldMap and mapID then
      pcall(C_Map.OpenWorldMap, mapID)
    else
      if ToggleWorldMap and not SafeIsShown(WorldMapFrame) then
        pcall(ToggleWorldMap)
      elseif WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.Show then
        pcall(WorldMapFrame.Show, WorldMapFrame)
      end
      if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.SetMapID and mapID then
        pcall(WorldMapFrame.SetMapID, WorldMapFrame, mapID)
      end
    end
    self:ApplyBlizzardAreaHighlightSetting()
    self:UpdateGiverHighlight()
    if C_Timer and C_Timer.After then
      C_Timer.After(0.1, function() Flow:UpdateGiverHighlight() end)
    end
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

  -- Dungeon quests belong to the instance, but their steps can be on any map,
  -- so their points are looked up for the map being viewed.
  local shownMapID = WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  local isDungeonMode = (TheFlowDB.viewMode == "dungeon")
  if not isDungeonMode and shownMapID and q.uiMapID and shownMapID ~= q.uiMapID then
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
  local questCoords, chainCoords = q.mapCoords, q.chainLockedCoords
  if isDungeonMode then
    questCoords, chainCoords = Flow:GetQuestMapCoords(q.questID, q.status, shownMapID), nil
  end
  for _, pt in ipairs(questCoords or {}) do
    areaCoords[#areaCoords + 1] = { x = pt.x, y = pt.y, locked = lockedOnly }
  end
  for _, pt in ipairs(chainCoords or {}) do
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

    DrawAreaHighlight(mapAreaOverlay, mapAreaFills, canvas, cw, ch, areaCoords, function(locked)
      if locked then return 1.0, 0.65, 0.0, 0.42 end
      return r, g, b, a
    end)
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
    btn:SetBackdrop(NS.BACKDROP)
    btn:SetBackdropColor(0.12, 0.14, 0.19, 0.90)
    btn:SetBackdropBorderColor(unpack(NS.BORDER))
  end
  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", 4, -4)
  icon:SetPoint("BOTTOMRIGHT", -4, 4)
  icon:SetTexture(iconTexture)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  btn.icon = icon

  local hl = btn:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.82, 0, 0.22)
  return btn
end

NS.CreateHeaderIconButton = CreateHeaderIconButton

local function ShowHeaderButtonTooltip(button, text)
  NS.Tooltip:SetOwner(button, "ANCHOR_TOP")
  NS.Tooltip:SetText(text)
  NS.Tooltip:Show()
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
  if self.completedToggleBtn then
    local shown = TheFlowDB.showCompletedQuests and true or false
    local tint = shown and 1 or 0.45
    self.completedToggleBtn.icon:SetVertexColor(tint, tint, tint, 1)
    UpdateHeaderButtonTooltip(self.completedToggleBtn, shown and L.COMPLETED_HIDE_TIP or L.COMPLETED_SHOW_TIP)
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
    if self.ignoredViewBtn.SetBackdropColor then
      if self.showingIgnoredView then
        self.ignoredViewBtn:SetBackdropColor(0.40, 0.32, 0.08, 0.95)
      else
        self.ignoredViewBtn:SetBackdropColor(0.12, 0.14, 0.19, 0.90)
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
      self:SetHeight(COLLAPSED_HEIGHT)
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
  NS.SetWindowStrata(self, "DIALOG", false)
  self:SetClampedToScreen(true)
  self:ClearAllPoints()
  if TheFlowDB.userMoved then
    self:SetPoint(TheFlowDB.point or "TOPLEFT", UIParent, TheFlowDB.relPoint or "TOPLEFT", TheFlowDB.x or 16, TheFlowDB.y or -116)
  else
    self:ApplyDefaultAnchor()
  end

  if self.SetBackdrop then
    self:SetBackdrop(NS.BACKDROP)
    self:SetBackdropColor(0.06, 0.07, 0.09, 0.0)
    self:SetBackdropBorderColor(unpack(NS.BORDER))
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
    -- the mode button and the zone list split the room left of the icon buttons evenly
    local buttonsWidth = 7 * HEADER_BTN_SIZE + 6 * 4
    local half = math.floor((WINDOW_WIDTH - WINDOW_PAD * 2 - buttonsWidth - 5 - 4) / 2)
    btn:SetWidth(half)
    if Flow.zoneDropdown then
      -- the list's art is 18 wider than the width it is given
      UIDropDownMenu_SetWidth(Flow.zoneDropdown, half - 18)
    end
  end

  local modeBtn = CreateFrame("Button", "TheFlowModeButton", self, "UIPanelButtonTemplate")
  modeBtn:SetSize(74, 24) -- as tall as the zone list
  modeBtn:SetPoint("LEFT", self, "TOPLEFT", WINDOW_PAD, -(WINDOW_PAD + HEADER_BTN_SIZE / 2))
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
    NS.Tooltip:SetOwner(btn, "ANCHOR_BOTTOMRIGHT")
    NS.Tooltip:SetText(TheFlowDB.viewMode == "dungeon" and L.MODE_SWITCH_TO_ZONE or L.MODE_SWITCH_TO_DUNGEON)
    NS.Tooltip:Show()
  end)
  modeBtn:SetScript("OnLeave", function()
    NS.Tooltip:Hide()
  end)

  local dungeonDropdownPage = 1
  local DUNGEONS_PER_PAGE = 15

  local zoneDropdown = CreateFrame("Frame", "TheFlowZoneDropdown", self, "UIDropDownMenuTemplate")
  zoneDropdown:SetPoint("LEFT", modeBtn, "RIGHT", -12, -1.5) -- the box art sits 1.5 above the frame center
  UIDropDownMenu_SetText(zoneDropdown, L_LOADING_DB)
  self.zoneDropdown = zoneDropdown
  UpdateModeButtonSize(modeBtn)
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
    NS.Tooltip:SetOwner(sf, "ANCHOR_TOP")
    NS.Tooltip:AddLine("|cffffd100" .. L_LOADING_DB .. "|r")
    NS.Tooltip:Show()
  end)
  spinnerFrame:SetScript("OnLeave", function()
    NS.Tooltip:Hide()
  end)

  local collapseBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Buttons\\UI-MinusButton-Up")
  collapseBtn:SetPoint("TOPRIGHT", -WINDOW_PAD, -WINDOW_PAD)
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
  collapseBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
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
  ignoredViewBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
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
  futureStepsToggleBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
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
  chainNextToggleBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
  self.chainNextToggleBtn = chainNextToggleBtn

  local eliteMobBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Head_Dragon_01")
  eliteMobBtn:SetPoint("RIGHT", chainNextToggleBtn, "LEFT", -4, 0)
  eliteMobBtn:SetScript("OnClick", function()
    Flow:ToggleEliteMobTable()
  end)
  eliteMobBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, L.ELITE_MOBS)
  end)
  eliteMobBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
  self.eliteMobBtn = eliteMobBtn

  local bankToggleBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Misc_Bag_10")
  bankToggleBtn:SetPoint("RIGHT", eliteMobBtn, "LEFT", -4, 0)
  bankToggleBtn:SetScript("OnClick", function()
    Flow:ToggleBankSnapshot()
  end)
  bankToggleBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, L.BANK_ITEMS)
  end)
  bankToggleBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
  self.bankToggleBtn = bankToggleBtn

  local completedToggleBtn = CreateHeaderIconButton(self, HEADER_BTN_SIZE, "Interface\\Icons\\INV_Scroll_03")
  completedToggleBtn:SetPoint("RIGHT", bankToggleBtn, "LEFT", -4, 0)
  completedToggleBtn:SetScript("OnClick", function()
    TheFlowDB.showCompletedQuests = not TheFlowDB.showCompletedQuests
    self:UpdateHeaderToggleButtons()
    self:Refresh(true, false)
  end)
  completedToggleBtn:SetScript("OnEnter", function(btn)
    ShowHeaderButtonTooltip(btn, TheFlowDB.showCompletedQuests and L.COMPLETED_HIDE_TIP or L.COMPLETED_SHOW_TIP)
  end)
  completedToggleBtn:SetScript("OnLeave", function() NS.Tooltip:Hide() end)
  self.completedToggleBtn = completedToggleBtn
  -- inside the zone list, so the list can reach the buttons
  spinnerFrame:SetPoint("LEFT", self.zoneDropdown, "LEFT", 24, 1.5)
  spinnerFrame:SetFrameLevel(self.zoneDropdown:GetFrameLevel() + 3)

  self:UpdateHeaderToggleButtons()

  local scrollFrame = CreateFrame("ScrollFrame", "TheFlowScrollFrame", self, "UIPanelScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", WINDOW_PAD, -CONTENT_TOP)
  scrollFrame:SetPoint("BOTTOMRIGHT", -(WINDOW_PAD + SCROLLBAR_RESERVE), WINDOW_PAD)

  local scrollBar = scrollFrame.ScrollBar or _G["TheFlowScrollFrameScrollBar"]
  if scrollBar then
    scrollBar:ClearAllPoints()
    -- The classic template hangs its arrow buttons outside the bar: leave room for them
    local arrow = (scrollBar.ScrollUpButton or _G["TheFlowScrollFrameScrollBarScrollUpButton"]) and 16 or 0
    -- Centered between the cards and the window border, whatever the bar's own width
    local center = (WINDOW_PAD + SCROLLBAR_RESERVE + 3) / 2 -- 3: the border's inward art
    scrollBar:SetPoint("TOP", self, "TOPRIGHT", -center, -(CONTENT_TOP + arrow))
    scrollBar:SetPoint("BOTTOM", self, "BOTTOMRIGHT", -center, WINDOW_PAD + arrow)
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
    self.scrollFrame:SetPoint("TOPLEFT", WINDOW_PAD, -CONTENT_TOP)
    self.scrollFrame:SetPoint("BOTTOMRIGHT", -WINDOW_PAD, WINDOW_PAD)
    if self.scrollBar then self.scrollBar:Hide() end
    return
  end
  local viewH = self.scrollFrame:GetHeight() or 0
  local needsScroll = (contentHeight or 0) > (viewH + 1)
  local oldCardWidth = self.contentFrame and self.contentFrame:GetWidth()
  self.scrollFrame:ClearAllPoints()
  self.scrollFrame:SetPoint("TOPLEFT", WINDOW_PAD, -CONTENT_TOP)
  self.scrollFrame:SetPoint("BOTTOMRIGHT", needsScroll and -(WINDOW_PAD + SCROLLBAR_RESERVE) or -WINDOW_PAD, WINDOW_PAD)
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

local function ApplyCardVisualStyle(box, isActiveCard)
  if not box or not box.SetBackdropColor then return end
  if isActiveCard then
    box:SetBackdropColor(0.12, 0.14, 0.19, 0.95)
    box:SetBackdropBorderColor(unpack(NS.BORDER))
  else
    box:SetBackdropColor(0.08, 0.09, 0.11, 0.72)
    box:SetBackdropBorderColor(unpack(NS.BORDER))
  end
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
    box:SetBackdrop(NS.BACKDROP)
  end

  box.questButtons = {}
  self.cardBoxes[cardIndex] = box
  return box
end

-- Beside the window, level with the hovered row; left of it when the right has no room
local function PlaceQuestTooltip(row, hasCards)
  local tip = NS.Tooltip
  local tipScale, flowScale = tip:GetEffectiveScale(), Flow:GetEffectiveScale()
  local needed = (tip:GetWidth() + TOOLTIP_GAP + (hasCards and (230 + TOOLTIP_GAP) or 0)) * tipScale
  local screenRight = UIParent:GetRight() * UIParent:GetEffectiveScale()
  local roomRight = screenRight - Flow:GetRight() * flowScale
  local openLeft = roomRight < needed and Flow:GetLeft() * flowScale > roomRight
  local y = (row:GetTop() * row:GetEffectiveScale() - Flow:GetTop() * flowScale) / tipScale

  tip.openLeft = openLeft
  tip:ClearAllPoints()
  if openLeft then
    tip:SetPoint("TOPRIGHT", Flow, "TOPLEFT", -TOOLTIP_GAP, y)
  else
    tip:SetPoint("TOPLEFT", Flow, "TOPRIGHT", TOOLTIP_GAP, y)
  end
end

-- Using an item takes a secure button, and frames tied to one cannot be moved or hidden
-- in combat. So there is a single one apart from the window, put over the quest item
-- icon while the mouse is on it.
do
  local useButton, coveredRow
  local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount

  local function CreateUseButton()
    useButton = CreateFrame("Button", "TheFlowQuestItemButton", UIParent,
      "SecureActionButtonTemplate,SecureHandlerEnterLeaveTemplate")
    useButton:Hide()
    useButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    useButton:SetAttribute("useOnKeyDown", false)
    useButton:SetAttribute("type", "item") -- any mouse button
    useButton:SetAttribute("_onleave", "self:Hide()") -- works in combat too

    useButton.icon = useButton:CreateTexture(nil, "ARTWORK")
    useButton.icon:SetPoint("TOPLEFT", 4, -4)
    useButton.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    useButton.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hl = useButton:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0, 0.22)

    useButton:HookScript("OnEnter", function(self)
      NS.Tooltip:SetOwner(self, "ANCHOR_RIGHT")
      NS.Tooltip:SetHyperlink("item:" .. self.itemID)
      NS.Tooltip:AddLine(L.ITEM_USE_TIP)
      NS.Tooltip:Show()
    end)
    useButton:HookScript("OnHide", function(self)
      coveredRow = nil
      if NS.Tooltip:GetOwner() == self then NS.Tooltip:Hide() end
    end)
    -- The list may scroll or change under the button
    useButton:SetScript("OnUpdate", function(self)
      if InCombatLockdown() then return end
      local icon = coveredRow and coveredRow.itemIcon
      if not icon or not icon:IsVisible() or not icon:IsMouseOver() or coveredRow.itemID ~= self.itemID
        or getCount(self.itemID) == 0 then
        self:Hide()
      end
    end)
  end

  local function CoverIcon(row)
    if not useButton then CreateUseButton() end
    local icon = row.itemIcon
    local scale = icon:GetEffectiveScale() / UIParent:GetEffectiveScale()
    coveredRow = row
    useButton.itemID = row.itemID
    useButton.icon:SetTexture(icon.icon:GetTexture())
    useButton:SetAttribute("item", "item:" .. row.itemID)
    useButton:SetFrameStrata(icon:GetFrameStrata())
    useButton:SetFrameLevel(icon:GetFrameLevel() + 5)
    useButton:SetSize(icon:GetWidth() * scale, icon:GetHeight() * scale)
    useButton:ClearAllPoints()
    useButton:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", icon:GetLeft() * scale, icon:GetBottom() * scale)
    useButton:Show()
  end

  local function IsOnItemIcon(row)
    return row.itemID and row.itemIcon:IsVisible() and row.itemIcon:IsMouseOver()
  end

  -- Runs while the mouse is on a quest row
  function NS.WatchItemIcon(row)
    if IsOnItemIcon(row) and not InCombatLockdown() and getCount(row.itemID) > 0 then
      CoverIcon(row)
    end
  end

  -- A click on the icon that could not use the item must not open the map or hide the quest
  function NS.HandleItemIconClick(row)
    if not IsOnItemIcon(row) then return false end
    local message = getCount(row.itemID) > 0 and L.ITEM_IN_COMBAT or L.ITEM_NOT_IN_BAGS
    UIErrorsFrame:AddMessage(message, 1, 0.1, 0.1)
    return true
  end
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

  btn.statusIcon = btn:CreateTexture(nil, "ARTWORK")
  btn.statusIcon:SetSize(14, 14)
  btn.statusIcon:Hide()

  -- Quest item icon: framed like the header buttons. Mouse off: the row watches it and
  -- puts the item button over it.
  local itemIcon = CreateHeaderIconButton(btn, HEADER_BTN_SIZE)
  itemIcon:EnableMouse(false)
  itemIcon:Hide()
  btn.itemIcon = itemIcon

  btn:SetScript("OnEnter", function(selfBtn)
    local qData = selfBtn.questData
    if qData then
      Flow:HighlightQuestOnMap(qData, false)
    end
    NS.Tooltip:SetOwner(selfBtn, "ANCHOR_NONE")
    if qData then
      if qData.status == "Failed" then
        NS.Tooltip:AddLine("|cffff3333" .. L_FAILED_LABEL .. "|r")
      end

      local isNotStarted = (qData.status == "Available" or qData.status == "ChainLocked")
      if isNotStarted then
        if qData.starterLabel and qData.starterLabel ~= "" then
          NS.Tooltip:AddLine(string.format("|cff60a5fa" .. L_GIVER_LABEL .. "|r", qData.starterLabel))
        end
      else
        if qData.finisherLabel and qData.finisherLabel ~= "" then
          NS.Tooltip:AddLine(string.format("|cff34d399" .. L_TAKER_LABEL .. "|r", qData.finisherLabel))
        end
        if qData.starterLabel and qData.starterLabel ~= "" then
          NS.Tooltip:AddLine(string.format("|cff60a5fa" .. L_GIVER_LABEL .. "|r", qData.starterLabel))
        end
      end

      NS.Tooltip:AddLine(string.format(L.QUEST_ID_FMT, qData.questID))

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
        NS.Tooltip:AddLine(prefix .. topThreeNames[1], 0.90, 0.90, 0.90)
        for i = 2, #topThreeNames do
          NS.Tooltip:AddLine(indentSpaces .. topThreeNames[i], 0.90, 0.90, 0.90)
        end
      end

      local tipObjectives = qData.fullObjectives or qData.objectives or {}
      if #tipObjectives > 0 then
        NS.Tooltip:AddLine(" ")
        NS.Tooltip:AddLine(L.OBJECTIVES_HDR)
        for _, objEntry in ipairs(tipObjectives) do
          local objText = (type(objEntry) == "table") and objEntry.text or tostring(objEntry)
          local isDone = (type(objEntry) == "table") and objEntry.done
          if isDone then
            NS.Tooltip:AddLine(" - " .. objText, 0.50, 0.50, 0.50)
          else
            NS.Tooltip:AddLine(" - " .. objText, 0.90, 0.90, 0.90)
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
                NS.Tooltip:AddLine(" - " .. tostring(ds.item), 0.95, 0.95, 0.95)
              end
              AddDropMobLines(topThreeNames)
            end
          end
        end
      end

      if #sourceItems > 0 then
        NS.Tooltip:AddLine(" ")
        NS.Tooltip:AddLine(L.COLLECT_HDR)
        for _, ds in ipairs(sourceItems) do
          NS.Tooltip:AddLine(" - " .. tostring(ds.item), 0.95, 0.95, 0.95)
          local topThreeNames = GetTopThreeMobNames(ds)
          if #topThreeNames > 0 then
            AddDropMobLines(topThreeNames)
          end
        end
      end

      NS.Tooltip:AddLine(" ")
    end
    if qData then
      NS.Tooltip:AddLine(Flow.showingIgnoredView and L.UNIGNORE_TIP or L.IGNORE_TIP)
    end
    NS.Tooltip:AddLine(L_CLICK_MAP)
    NS.Tooltip:AddLine(L_SHIFT_DB)
    NS.Tooltip:Show()

    local mobIDs = qData and Flow:CollectQuestObjectiveMobIDs(qData) or {}
    PlaceQuestTooltip(selfBtn, #mobIDs > 0)
    Flow:ShowQuestMobInfoCard(mobIDs, NS.Tooltip)
    Flow.hoveredQuestBtn = selfBtn
    selfBtn:SetScript("OnUpdate", NS.WatchItemIcon)
  end)
  btn:SetScript("OnLeave", function(selfBtn)
    selfBtn:SetScript("OnUpdate", nil)
    Flow.hoveredQuestBtn = nil
    Flow:HideQuestMobInfoCard()
    Flow:ClearMapHighlight()
    NS.Tooltip:Hide()
  end)

  box.questButtons[btnIndex] = btn
  return btn
end

function Flow:RenderQuestEntryInBox(box, btnIndex, q, isPassiveCard)
  local btn = self:GetOrCreateBoxQuestButton(box, btnIndex)
  btn.questData = q
  local rowWidth = GetCurrentCardWidth() - CARD_INSET * 2
  local textWidth = rowWidth - ROW_TEXT_X - HEADER_BTN_SIZE - ICON_MARGIN * 2
  btn.statusIcon:Hide()
  btn:SetWidth(rowWidth)
  btn.text:SetWidth(textWidth)
  local itemID = DB:GetQuestItemID(q.questID)
  local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  local texture = itemID and getInfo and select(5, getInfo(itemID))
  btn.itemID = texture and itemID or nil
  if texture then
    btn.itemIcon.icon:SetTexture(texture)
    btn.itemIcon:ClearAllPoints()
    btn.itemIcon:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -ICON_MARGIN, -ICON_MARGIN)
    btn.itemIcon:Show()
  else
    btn.itemIcon:Hide()
  end

  local lines = {}
  local isCompleted = (q.status == "Completed")
  local isNotTaken = (q.status == "Available" or q.status == "ChainLocked")
  local titleColor = isCompleted and "|cff808080" or GetBlizzardQuestColorHex(q.level)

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
  -- With completed quests shown, steps are counted from the start of the chain
  local chainStep = TheFlowDB.showCompletedQuests and q.wholeChainStep or q.chainStep or 1
  local isPartOfChain = chainStep > 1
    or (q.questData and type(q.questData.nextQuestInChain) == "number" and q.questData.nextQuestInChain > 0)
  if isPartOfChain then
    chainSuffix = string.format(" (%d)", chainStep)
  end

  local statusTexture
  if q.status == "Available" or q.status == "ChainLocked" then
    statusTexture = "Interface\\GossipFrame\\AvailableQuestIcon"
  elseif q.status == "TurnIn" then
    statusTexture = "Interface\\GossipFrame\\ActiveQuestIcon"
  end
  if statusTexture then
    btn.statusIcon:SetTexture(statusTexture)
    btn.statusIcon:Show()
  end
  local isDungeonQuest = (q.questData and DB:IsQuestDungeon(q.questData)) or false
  local levelTag = isDungeonQuest and string.format("%dD", q.level or 0) or tostring(q.level or 0)
  lines[#lines + 1] = string.format("%s%s[%s] %s%s|r%s", statusPrefix, titleColor, levelTag, q.name or "", chainSuffix, zoneBadge)

  if not isCompleted and not isPassiveCard and not isNotTaken and q.status ~= "TurnIn" then
    local objList = q.objectives or {}
    for _, objEntry in ipairs(objList) do
      local objText = (type(objEntry) == "table") and objEntry.text or tostring(objEntry)
      local isDone = (type(objEntry) == "table") and objEntry.done
      local objColor = isDone and "|cff808080" or "|cffe6e6e6"
      lines[#lines + 1] = string.format("  %s- %s|r", objColor, objText)
    end
  end

  btn.text:SetText(table.concat(lines, "\n"))
  btn.hasIcon = texture and true or false
  btn:SetScript("OnClick", function(selfBtn, mouseButton)
    if NS.HandleItemIconClick(selfBtn) then return end
    if mouseButton == "RightButton" then
      Flow.hoveredQuestBtn = nil
      Flow:HideQuestMobInfoCard()
      NS.Tooltip:Hide()
      if box.isIgnoredCard then
        Flow:UnignoreQuest(q.questID)
      else
        Flow:IgnoreQuest(q)
      end
      return
    end
    if IsShiftKeyDown() then
      Flow:ShowQuestRecord(q.questID)
    else
      Flow:HighlightQuestOnMap(q, true)
    end
  end)
  btn:Show()
end

-- Stacks the card's rows edge to edge and returns the card height.
local function LayoutCardRows(box, count)
  local y = CARD_INSET
  for i = 1, count do
    local btn = box.questButtons[i]
    -- Every quest is as low as the item icon allows; only longer text makes it taller
    local textHeight = btn.text:GetStringHeight()
    local height = math.max(textHeight + ROW_PAD * 2, HEADER_BTN_SIZE + ICON_MARGIN * 2)
    local padTop = (height - textHeight) / 2 -- text stays vertically centered
    btn:SetHeight(height)
    btn.text:ClearAllPoints()
    btn.text:SetPoint("TOPLEFT", ROW_TEXT_X, -padTop)
    -- centered on the title line
    btn.statusIcon:ClearAllPoints()
    btn.statusIcon:SetPoint("CENTER", btn, "TOPLEFT", ROW_ICON_X + 7, -(padTop + (TheFlowDB.fontSize or 12) / 2))
    btn:ClearAllPoints()
    btn:SetPoint("TOPLEFT", CARD_INSET, -y)
    y = y + height
  end
  return y + CARD_INSET
end

function Flow:AutoFitMainWindowHeight(contentHeight)
  if TheFlowDB.collapsed then
    self:SetWidth(WINDOW_WIDTH)
    self:SetHeight(COLLAPSED_HEIGHT)
    if self.scrollBar then self.scrollBar:Hide() end
    self:CheckOverlapAndAutoCollapse()
    return
  end
  local maxH = GetStandardChatClearanceHeight()
  local targetH = math.min(maxH, math.ceil(contentHeight + CONTENT_TOP + WINDOW_PAD))
  self:SetHeight(targetH)
  self:UpdateScrollbarVisibility(contentHeight)
  self:CheckOverlapAndAutoCollapse()
end

-- The "nothing here" card, the same in the quest list and in the hidden list
function Flow:ShowEmptyCard(message, offsetY)
  local box = self:GetOrCreateCardBox(1)
  box.cardIndex = 1
  box.cardKey = nil
  box.isPassive = false
  ApplyCardVisualStyle(box, true)

  if not box.emptyText then
    local et = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    et:SetJustifyH("LEFT")
    et:SetWordWrap(true)
    box.emptyText = et
  end
  box.emptyText:ClearAllPoints()
  box.emptyText:SetPoint("TOPLEFT", CARD_CONTENT_LEFT, -10)
  box.emptyText:SetWidth(GetCurrentCardWidth() - CARD_CONTENT_LEFT - 7)
  box.emptyText:SetText(message)
  box.emptyText:Show()

  local height = math.max(36, box.emptyText:GetStringHeight() + 8) + 20
  box:SetHeight(height)
  box:ClearAllPoints()
  box:SetPoint("TOPLEFT", 0, -offsetY)
  box:Show()
  return height
end

function Flow:RenderAllCards()
  self:ClearMapHighlight()
  for _, box in ipairs(self.cardBoxes) do
    for _, b in ipairs(box.questButtons) do
      b.questData = nil
      b:Hide()
    end
    if box.emptyText then box.emptyText:Hide() end
    box.isIgnoredCard = false
    box.cardDataRef = nil
    box:Hide()
  end
  for _, hdr in ipairs(self.sectionHeaders) do
    hdr:Hide()
  end

  if TheFlowDB.collapsed then
    self:SetWidth(WINDOW_WIDTH)
    self:SetHeight(COLLAPSED_HEIGHT)
    if self.scrollBar then self.scrollBar:Hide() end
    return
  end

  if self.showingIgnoredView then
    local list = {}
    for _, rec in pairs(self:GetIgnoredCards()) do
      list[#list + 1] = rec
    end
    table.sort(list, function(a, b) return (a.timestamp or 0) > (b.timestamp or 0) end)

    local hdr = self:GetOrCreateSectionHeader(1)
    hdr.label:SetText("|cffffd100" .. L.IGNORED_PART .. " (" .. #list .. ")|r")
    hdr:ClearAllPoints()
    hdr:SetPoint("TOPLEFT", 0, 0)
    hdr:Show()

    local totalY = 18
    if #list == 0 then
      totalY = totalY + self:ShowEmptyCard(L.NO_IGNORED, totalY) + CARD_GAP
    else
      for idx, rec in ipairs(list) do
        local box = self:GetOrCreateCardBox(idx)
        box.cardIndex = idx
        box.cardKey = rec.cardKey
        box.isPassive = false
        box.isIgnoredCard = true
        box.cardDataRef = rec
        ApplyCardVisualStyle(box, true)

        local btnIndex = 0
        for _, q in ipairs(rec.orderedQuests or {}) do
          btnIndex = btnIndex + 1
          self:RenderQuestEntryInBox(box, btnIndex, q, false)
        end

        local boxHeight = math.max(28, LayoutCardRows(box, btnIndex))
        box:SetHeight(boxHeight)
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", 0, -totalY)
        box:Show()
        totalY = totalY + boxHeight + CARD_GAP
      end
    end

    local finalHeight = math.max(20, totalY - CARD_GAP)
    self.contentFrame:SetHeight(finalHeight)
    self:AutoFitMainWindowHeight(finalHeight)
    return
  end

  local hidePassiveSteps = (TheFlowDB.hideFutureSteps == true)
  local total = #self.currentCards
  local hasVisibleActive = false
  if total > 0 and hidePassiveSteps then
    for _, c in ipairs(self.currentCards) do
      if c.isActive or (c.isCompleted and TheFlowDB.showCompletedQuests) then
        hasVisibleActive = true
        break
      end
    end
  end
  if total == 0 or (hidePassiveSteps and not hasVisibleActive) then
    local height = self:ShowEmptyCard(L.NO_QUESTS, 0)
    self.contentFrame:SetHeight(height)
    self:AutoFitMainWindowHeight(height)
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
    if not (hidePassiveSteps and isPassiveCard)
      or (cardData.isCompleted and TheFlowDB.showCompletedQuests) then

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
    box.isIgnoredCard = false
    box.cardDataRef = cardData

    ApplyCardVisualStyle(box, not isPassiveCard)

    local btnIndex = 0
    local hideChainNext = (TheFlowDB.hideChainNext == true)
    for _, q in ipairs(cardData.orderedQuests or {}) do
      if not (hideChainNext and q.status == "ChainLocked") then
        btnIndex = btnIndex + 1
        self:RenderQuestEntryInBox(box, btnIndex, q, isPassiveCard)
      end
    end

    local boxHeight = math.max(28, LayoutCardRows(box, btnIndex))
    box:SetHeight(boxHeight)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, -totalY)
    box:Show()

    totalY = totalY + boxHeight + CARD_GAP
    end
  end

  local finalHeight = math.max(20, totalY - CARD_GAP)
  self.contentFrame:SetHeight(finalHeight)
  self:AutoFitMainWindowHeight(finalHeight)
end

-- The quest list is built a few milliseconds per frame, see NS.RunSlice in Core.lua
do
  local CLICK_MS, BACKGROUND_MS = 10, 3
  local current, queued -- the build in progress and the one to follow it
  local driver = CreateFrame("Frame")
  driver:Hide()

  local function Begin(request)
    Flow:CreateUI()
    EnsureMapHooks()
    EnsureOverlapHooks()
    request.thread = coroutine.create(function() return Flow:BuildQuestCards() end)
    current = request
    driver:Show()
  end

  -- What the list shows, leaving out distances
  local function CardsSignature(cards, zoneName)
    local parts = { tostring(zoneName), tostring(TheFlowDB.viewMode) }
    for _, card in ipairs(cards) do
      parts[#parts + 1] = string.format("%s/%s/%s", tostring(card.cardKey), tostring(card.isActive), tostring(card.isCompleted))
      for _, q in ipairs(card.orderedQuests or {}) do
        parts[#parts + 1] = tostring(q.questID) .. ":" .. tostring(q.status)
      end
    end
    return table.concat(parts, ";")
  end

  -- Same list as on screen: take over the new distances without drawing it again
  local function UpdateDistances(shown, built)
    for i, card in ipairs(shown) do
      local newCard = built[i]
      card.sortDist, card.worldDist, card.minDist, card.routePoint =
        newCard.sortDist, newCard.worldDist, newCard.minDist, newCard.routePoint
      for k, q in ipairs(card.orderedQuests or {}) do
        local newQuest = newCard.orderedQuests[k]
        q.dist, q.bestCoord, q.mapCoords = newQuest.dist, newQuest.bestCoord, newQuest.mapCoords
      end
    end
  end

  local function Apply(request)
    local signature = CardsSignature(request.cards, request.zoneName)
    if request.onlyIfChanged and signature == Flow.shownSignature then
      UpdateDistances(Flow.currentCards, request.cards)
    else
      Flow.shownSignature = signature
      Flow.currentCards = request.cards
      Flow.lastDbCount = request.dbCount
      Flow.lastCandCount = request.candCount
      Flow:ShowBuiltCards(request.zoneName)
    end
    if not request.keepSpinner then
      Flow:SetSpinnerMode("COUNTDOWN", 4.0)
    end
  end

  local function Step()
    local request = current
    if not request then
      driver:Hide()
      return
    end

    if not request.cards then
      local ok, cards, zoneName, dbCount, candCount = NS.RunSlice(request.thread, request.budget)
      if not ok then
        current = nil
        Flow.shownSignature = nil
        Flow:SetSpinnerMode("COUNTDOWN", 4.0)
        UIDropDownMenu_SetText(Flow.zoneDropdown, "|cffff4444Error:|r " .. tostring(cards))
        print("|cffff4444[The Flow Error]|r " .. tostring(cards))
        return
      end
      if coroutine.status(request.thread) ~= "dead" then return end
      request.cards, request.zoneName, request.dbCount, request.candCount = cards, zoneName, dbCount, candCount
      if request.background then return end -- drawn in a frame of its own
    end

    -- Drawing would reload the hovered quest's tooltip and portraits, so wait
    local hovered = Flow.hoveredQuestBtn
    if request.background and hovered and hovered:IsVisible() and hovered:IsMouseOver() then return end

    current = nil
    Apply(request)
    if queued and not current then
      local nextRequest = queued
      queued = nil
      Begin(nextRequest)
    end
  end
  driver:SetScript("OnUpdate", Step)

  -- For the player's own actions: drops a build in progress, its settings are outdated
  function Flow:Refresh(_, keepSpinnerMode)
    queued = nil
    Begin({ keepSpinner = keepSpinnerMode, budget = CLICK_MS })
    Step()
    if current and not keepSpinnerMode then
      self:SetSpinnerMode("FAST", 30)
    end
  end

  -- For events and the timer: follows a build in progress instead of restarting it
  function Flow:RefreshInBackground(keepSpinnerMode, onlyIfChanged)
    local request = {
      keepSpinner = keepSpinnerMode, onlyIfChanged = onlyIfChanged, background = true, budget = BACKGROUND_MS,
    }
    if not current then
      Begin(request)
    elseif not onlyIfChanged then
      request.keepSpinner = keepSpinnerMode and (not queued or queued.keepSpinner)
      queued = request
    end
  end
end

function Flow:ShowBuiltCards(zoneName)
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
    NS.SetWindowStrata(inf, "FULLSCREEN_DIALOG", true)
    inf:SetClampedToScreen(true)
    inf:SetMovable(true)
    inf:EnableMouse(true)
    inf:RegisterForDrag("LeftButton")
    inf:SetScript("OnDragStart", inf.StartMoving)
    inf:SetScript("OnDragStop", inf.StopMovingOrSizing)
    if inf.SetBackdrop then
      inf:SetBackdrop(NS.BACKDROP)
      inf:SetBackdropColor(0.05, 0.06, 0.08, 0.97)
      inf:SetBackdropBorderColor(unpack(NS.BORDER))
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
    CloseOnEscape("TheFlowInspectFrame")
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
      -- An ID without a creature name is not a creature: show no card
      if not DB:GetNpcName(id):match("^NPC #%d+$") then
        ids[#ids + 1] = id
      end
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
          -- Object IDs are a separate number space from creature IDs
          if not se.isObject then
            add(se.id or se.npcID)
          elseif not seen["o" .. se.id] then
            seen["o" .. se.id] = true
            ids[#ids + 1] = { objectID = se.id, name = se.name, itemID = se.itemID }
          end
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

  local anchor = anchorFrame or NS.Tooltip
  local uniqueIDs = {}
  local seen = {}
  for _, id in ipairs(npcIDs) do
    if type(id) == "table" then
      uniqueIDs[#uniqueIDs + 1] = id
    elseif type(id) == "number" and id > 0 and not seen[id] then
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
    local id = uniqueIDs[i]
    keyParts[i] = type(id) == "table" and ("o" .. id.objectID) or tostring(id)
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
        card:SetBackdrop(NS.BACKDROP)
        card:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
        card:SetBackdropBorderColor(unpack(NS.BORDER))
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

      -- Objects have no model to show: use the icon of the item they give
      card.icon = card:CreateTexture(nil, "ARTWORK")
      card.icon:SetAllPoints(portraitBg)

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

    local isObject = type(npcID) == "table"
    card.portrait:SetShown(not isObject)
    card.icon:SetShown(isObject)
    if isObject then
      local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
      local texture = npcID.itemID and getInfo and select(5, getInfo(npcID.itemID))
      card.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
      card.name:SetText("|cffe6e6e6" .. npcID.name .. "|r")
      card.rank:SetText("|cff9ca3af" .. L.OBJECT .. "|r")
      card.status:SetText("")
      card.levelBadge:Hide()
    else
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
    end

    card:ClearAllPoints()
    if idx == 1 then
      -- Cards continue away from the window, on the same side as the tooltip
      if anchor.openLeft then
        card:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -TOOLTIP_GAP, 0)
      else
        card:SetPoint("TOPLEFT", anchor, "TOPRIGHT", TOOLTIP_GAP, 0)
      end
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
    CloseOnEscape("TheFlowDungeonSearchFrame")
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
