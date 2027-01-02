-- ============================================================================
-- TheFlow.lua (Merged: Engine + UI + Settings + Ignored View)
-- ============================================================================

local ADDON_NAME, NS = ...

-- One border style for every TheFlow frame and tooltip
NS.BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 12,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
NS.BORDER = { 0.85, 0.65, 0.2, 0.95 }

-- Private tooltip, so the style does not leak into the game's own tooltips
local tooltip = CreateFrame("GameTooltip", "TheFlowTooltip", UIParent, "GameTooltipTemplate")
tooltip:SetFrameStrata("TOOLTIP")
if tooltip.NineSlice then
  tooltip.NineSlice:SetAlpha(0)
elseif tooltip.SetBackdrop then
  tooltip:SetBackdrop(nil)
end
local skin = CreateFrame("Frame", nil, tooltip, "BackdropTemplate")
skin:SetAllPoints()
skin:SetBackdrop(NS.BACKDROP)
skin:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
skin:SetBackdropBorderColor(unpack(NS.BORDER))
tooltip:HookScript("OnShow", function(self)
  skin:SetFrameLevel(math.max(0, self:GetFrameLevel() - 1))
end)
NS.Tooltip = tooltip

local Flow = CreateFrame("Frame", "TheFlowFrame", UIParent, "BackdropTemplate")
NS.Flow = Flow
local characterLayoutInitialized = false

local DEFAULTS = {
  point = "TOPLEFT",
  relPoint = "TOPLEFT",
  x = 0,
  y = 0,
  userMoved = false,
  shown = true,
  collapsed = false,
  autoCollapsed = false,
  hideFutureSteps = false,
  minimapAngle = 220,
  fontSize = 12,
  selectedZoneAreaID = 0,
  selectedDungeonAreaID = 0,
  selectedDungeonByChar = {},
  viewMode = "zone",
  hideChainNext = false,
  showGreyQuests = true,
  showGreenQuests = true,
  showOrangeQuests = true,
  showRedQuests = true,
  showEliteQuests = true,
  showPvpQuests = true,
  showSeasonalQuests = true,
  showRepeatableQuests = true,
  showClassQuests = true,
  showProfessionQuests = true,
  showCompletedQuests = false,
  showOtherQuests = true,
  showOtherObjectives = true,
  showBlizzardTracker = true,
  disableBlizzardAreaHighlights = false,
  showEliteMobMapMarkers = true,
  showKilledEliteMobs = true,
  showUnkilledEliteMobs = true,
  autoSellJunk = true,
  eliteAlert = true,
  ignoredByChar = {},
  bankSnapshots = {},
  inventorySnapshots = {},
  bankShowInventory = false,
}

function Flow:InitDB()
  TheFlowDB = TheFlowDB or {}
  for k, v in pairs(DEFAULTS) do
    if TheFlowDB[k] == nil then
      TheFlowDB[k] = (type(v) == "table") and {} or v
    end
  end
  if type(TheFlowDB.ignoredByChar) ~= "table" then
    TheFlowDB.ignoredByChar = {}
  end
  if type(TheFlowDB.inventorySnapshots) ~= "table" then
    TheFlowDB.inventorySnapshots = {}
  end
  if type(TheFlowDB.bankSnapshots) ~= "table" then
    TheFlowDB.bankSnapshots = {}
  end
  if type(TheFlowDB.eliteMobCatalog) ~= "table" then
    TheFlowDB.eliteMobCatalog = {}
  end
  if type(TheFlowDB.selectedDungeonByChar) ~= "table" then
    TheFlowDB.selectedDungeonByChar = {}
  end
  -- Expand the quest list window by default on world entry
  TheFlowDB.collapsed = false
  TheFlowDB.autoCollapsed = false
  -- windows still open after a loading screen count as newly opened
  self.overlappingBlockers = nil
  if TheFlowDB.shown == nil then
    TheFlowDB.shown = true
  end
end
Flow:InitDB()

local L = NS.L
local L_FROM = NS.L_FROM
local L_RETURN_TO = NS.L_RETURN_TO
local L_GIVER_LABEL = NS.L_GIVER_LABEL
local L_TAKER_LABEL = NS.L_TAKER_LABEL
local L_RETURN_QUEST = NS.L_RETURN_QUEST
local L_COMPLETE_OBJ = NS.L_COMPLETE_OBJ
local L_FAILED_LABEL = NS.L_FAILED_LABEL

local function GetCurrentCharacterKey()
  local name = (UnitName and UnitName("player")) or "Unknown"
  local realm = (GetRealmName and GetRealmName()) or ""
  if realm ~= "" then
    return name .. "-" .. realm
  end
  return name
end

function Flow:GetSelectedDungeonAreaID()
  if type(TheFlowDB.selectedDungeonByChar) == "table" then
    local val = tonumber(TheFlowDB.selectedDungeonByChar[GetCurrentCharacterKey()])
    if val and val > 0 then
      return val
    end
  end
  return 0
end

function Flow:SetSelectedDungeonAreaID(areaID)
  TheFlowDB.selectedDungeonByChar = TheFlowDB.selectedDungeonByChar or {}
  local id = tonumber(areaID) or 0
  TheFlowDB.selectedDungeonByChar[GetCurrentCharacterKey()] = (id > 0) and id or nil
end

local activeQuestMap = {}

local function CollectLiveQuestLogObjectives(logIndex, questID)
  local liveLines = {}
  if GetNumQuestLeaderBoards and GetQuestLogLeaderBoard and logIndex then
    local numObj = GetNumQuestLeaderBoards(logIndex) or 0
    for j = 1, numObj do
      local desc, _, isDone = GetQuestLogLeaderBoard(j, logIndex)
      if desc and desc ~= "" then
        liveLines[#liveLines + 1] = {
          text = desc,
          done = isDone and true or false,
        }
      end
    end
  elseif C_QuestLog and C_QuestLog.GetQuestObjectives and questID then
    local objs = C_QuestLog.GetQuestObjectives(questID)
    if type(objs) == "table" then
      for _, o in ipairs(objs) do
        if o.text and o.text ~= "" then
          liveLines[#liveLines + 1] = {
            text = o.text,
            done = o.finished and true or false,
          }
        end
      end
    end
  end
  return liveLines
end

local function RebuildActiveQuestMap()
  wipe(activeQuestMap)
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local numEntries = GetNumQuestLogEntries()
    for i = 1, numEntries do
      local _, _, questTag, isHeader, _, isComplete, frequency, questID = GetQuestLogTitle(i)
      if not isHeader and questID and questID > 0 then
        activeQuestMap[questID] = {
          isComplete = (isComplete == 1 or isComplete == true),
          isFailed = (isComplete == -1),
          questTag = questTag,
          frequency = frequency,
          logIndex = i,
          liveObjectives = CollectLiveQuestLogObjectives(i, questID),
        }
      end
    end
  elseif C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
    local numEntries = C_QuestLog.GetNumQuestLogEntries()
    for i = 1, numEntries do
      local info = C_QuestLog.GetInfo(i)
      if info and not info.isHeader and info.questID and info.questID > 0 then
        local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID)
        local failed = C_QuestLog.IsFailed and C_QuestLog.IsFailed(info.questID)
        activeQuestMap[info.questID] = {
          isComplete = done and true or false,
          isFailed = failed and true or false,
          questTag = info.questTag,
          frequency = info.frequency,
          logIndex = i,
          liveObjectives = CollectLiveQuestLogObjectives(i, info.questID),
        }
      end
    end
  end
end

local function IsQuestCompleted(questID)
  if not questID or questID <= 0 then return false end
  if IsQuestFlaggedCompleted then
    return IsQuestFlaggedCompleted(questID) and true or false
  end
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    return C_QuestLog.IsQuestFlaggedCompleted(questID) and true or false
  end
  return false
end

local function IsQuestActive(questID)
  return activeQuestMap[questID] ~= nil
end

local function IsQuestReadyToTurnIn(questID)
  return activeQuestMap[questID] and activeQuestMap[questID].isComplete == true
end

local function IsQuestFailed(questID)
  return activeQuestMap[questID] and activeQuestMap[questID].isFailed == true
end

local function IsQuestGrey(questLevel)
  if not questLevel or questLevel <= 0 then
    return false
  end
  local pLevel = UnitLevel("player") or 1
  local greenRange = (GetQuestGreenRange and GetQuestGreenRange()) or 5
  return questLevel <= (pLevel - greenRange)
end

local function IsQuestOrange(questLevel)
  if not questLevel or questLevel <= 0 then
    return false
  end
  local pLevel = UnitLevel("player") or 1
  local diff = questLevel - pLevel
  return diff >= 3 and diff <= 4
end

local function IsQuestRed(questLevel)
  if not questLevel or questLevel <= 0 then
    return false
  end
  local pLevel = UnitLevel("player") or 1
  local diff = questLevel - pLevel
  return diff >= 5
end

local function IsQuestGreen(questLevel)
  return questLevel and questLevel > 0
    and not IsQuestGrey(questLevel)
    and not IsQuestOrange(questLevel)
    and not IsQuestRed(questLevel)
end

local EVENT_AND_SEASONAL_SORT_IDS = {
  [-22] = true, [-364] = true, [-365] = true, [-366] = true,
  [-367] = true, [-368] = true, [-369] = true, [-370] = true,
  [-371] = true, [-372] = true, [-373] = true, [-374] = true,
  [-375] = true, [-376] = true, [-1001] = true, [-1002] = true,
  [-1003] = true, [-1004] = true,
}

local PVP_SORT_OR_ZONE_IDS = {
  [-25] = true, [30] = true, [443] = true, [461] = true,
  [2597] = true, [3277] = true, [3358] = true, [3820] = true,
  [4384] = true, [4710] = true,
}

local CLASS_QUEST_SORT_IDS = {
  [-61] = true, [-81] = true, [-82] = true, [-141] = true, [-161] = true,
  [-162] = true, [-261] = true, [-262] = true, [-263] = true, [-372] = true,
}
local PROFESSION_QUEST_SORT_IDS = {
  [-24] = true, [-101] = true, [-121] = true, [-181] = true, [-182] = true,
  [-201] = true, [-264] = true, [-304] = true, [-324] = true, [-371] = true,
  [-373] = true,
  [-666] = true, -- camping ("Camping 101")
}


NS.L = L
NS.GetCurrentCharacterKey = GetCurrentCharacterKey
NS.L_GIVER_LABEL = L_GIVER_LABEL
NS.L_TAKER_LABEL = L_TAKER_LABEL
NS.L_COMPLETE_OBJ = L_COMPLETE_OBJ
NS.L_FAILED_LABEL = L_FAILED_LABEL
NS.activeQuestMap = activeQuestMap

-- Long work runs in a coroutine, a few milliseconds per frame. Its loops call
-- NS.Breathe(), which pauses the work once the frame's share is used up (and does
-- nothing when the same code is called directly). Never call it inside pcall or a
-- sort callback: a coroutine cannot pause there.
local clock = debugprofilestop or function() return GetTime() * 1000 end
local sliceThread, sliceEnd

function NS.Breathe()
  if sliceThread and clock() >= sliceEnd and coroutine.running() == sliceThread then
    coroutine.yield()
  end
end

-- Continues the thread for about that many milliseconds; returns what coroutine.resume does
function NS.RunSlice(thread, milliseconds)
  sliceThread, sliceEnd = thread, clock() + milliseconds
  local ok, a, b, c, d = coroutine.resume(thread)
  sliceThread = nil
  return ok, a, b, c, d
end

NS.RebuildActiveQuestMap = RebuildActiveQuestMap
NS.IsQuestCompleted = IsQuestCompleted
NS.IsQuestActive = IsQuestActive
NS.IsQuestReadyToTurnIn = IsQuestReadyToTurnIn
NS.IsQuestFailed = IsQuestFailed
NS.IsQuestGrey = IsQuestGrey
NS.IsQuestOrange = IsQuestOrange
NS.IsQuestRed = IsQuestRed
NS.IsQuestGreen = IsQuestGreen
NS.EVENT_AND_SEASONAL_SORT_IDS = EVENT_AND_SEASONAL_SORT_IDS
NS.PVP_SORT_OR_ZONE_IDS = PVP_SORT_OR_ZONE_IDS
NS.CLASS_QUEST_SORT_IDS = CLASS_QUEST_SORT_IDS
NS.PROFESSION_QUEST_SORT_IDS = PROFESSION_QUEST_SORT_IDS
NS.characterLayoutInitialized = characterLayoutInitialized
