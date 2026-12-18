-- ============================================================================
-- TheFlow.lua (Merged: Engine + UI + Settings + Ignored View)
-- ============================================================================

local ADDON_NAME, NS = ...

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
  hideChainNext = false,
  showGreyQuests = true,
  showGreenQuests = true,
  showOrangeQuests = true,
  showRedQuests = true,
  showEliteQuests = true,
  showPvpQuests = true,
  showSeasonalQuests = true,
  showClassQuests = true,
  showProfessionQuests = true,
  showOtherQuests = true,
  showOtherObjectives = true,
  showBlizzardTracker = true,
  disableBlizzardAreaHighlights = false,
  showEliteMobMapMarkers = true,
  showKilledEliteMobs = true,
  showUnkilledEliteMobs = true,
  autoSellJunk = true,
  inactiveCards = {},
  customCardOrder = {},
  ignoredCards = {},
  bankSnapshots = {},
}

function Flow:InitDB()
  TheFlowDB = TheFlowDB or {}
  for k, v in pairs(DEFAULTS) do
    if TheFlowDB[k] == nil then
      TheFlowDB[k] = (type(v) == "table") and {} or v
    end
  end
  if type(TheFlowDB.inactiveCards) ~= "table" then
    TheFlowDB.inactiveCards = {}
  end
  if type(TheFlowDB.customCardOrder) ~= "table" then
    TheFlowDB.customCardOrder = {}
  end
  if type(TheFlowDB.ignoredCards) ~= "table" then
    TheFlowDB.ignoredCards = {}
  end
  if type(TheFlowDB.bankSnapshots) ~= "table" then
    TheFlowDB.bankSnapshots = {}
  end
  if type(TheFlowDB.eliteMobCatalog) ~= "table" then
    TheFlowDB.eliteMobCatalog = {}
  end
  -- Expand the quest list window by default on world entry
  TheFlowDB.collapsed = false
  TheFlowDB.autoCollapsed = false
  if TheFlowDB.shown == nil then
    TheFlowDB.shown = true
  end
end
Flow:InitDB()

local CLIENT_LOCALE = GetLocale and GetLocale() or "enUS"

local LOCALE_STRINGS = {
  enUS = {
    FROM = "From: %s",
    RETURN_TO = "Return to: %s",
    GIVER_LABEL = "Giver: %s",
    TAKER_LABEL = "Turn-in: %s",
    RETURN_QUEST = COMPLETE or "Turn In",
    STARTS_FROM = "Starts from: %s",
    COMPLETE_OBJ = "Complete objective",
    FAILED = "Failed",
    IN_PROGRESS = "In Progress",
    QUEST_ID_FMT = "Quest ID: |cff9ca3af#%d|r",
    OBJECTIVES_HDR = "|cffffd100Objectives:|r",
    DROPS_HDR = "|cffffd100Dropped by (in this zone):|r",
    DROPS_FROM = "Dropped by:",
    COLLECT_HDR = "|cffffd100Items to collect:|r",
    ACTIVE_PART = "Active",
    PASSIVE_PART = "Passive",
    IGNORED_PART = "Ignored Quests",
    IGNORED_BY_FMT = "Ignored by: |cff60a5fa%s|r",
    IGNORE_TIP = "Ignore quest (account-wide)",
    UNIGNORE_TIP = "Restore quest to active list",
    IGNORED_SHOW_TIP = "Show ignored quests",
    IGNORED_HIDE_TIP = "Hide ignored quests",
    NO_IGNORED = "|cff9ca3afNo ignored quests stored.|r",
    REFRESH_TIP = "Refresh",
    LOADING_DB = "Loading QuestieDB...",
    ZONE_LABEL = "Zone:",
    CLICK_MAP = "|cffffd100Click:|r Open World Map",
    SHIFT_DB = "|cff9ca3afShift-Click:|r Inspect raw QuestieDB record",
    DRAG_CARD = "|cff60a5faDrag left handle:|r Reorder card",
    RCLICK_INAC = "|cfff87171Right-Click:|r Move to passive",
    RCLICK_ACT = "|cff34d399Right-Click:|r Return to active",
    COLLAPSE_TIP = "Collapse",
    EXPAND_TIP = "Expand",
    FUTURE_SHOW_ALL = "Show all quests",
    FUTURE_NEARBY_ONLY = "Show only quests near me",
    NO_QUESTS = "|cff9ca3afNo quests matched in this or nearby zones (Candidates: %d / DB total: %d).\nCheck Settings or click Refresh.|r",
    SETTINGS_TITLE = "|cffffd100The Flow - %s|r",
    CURRENT_ZONE = "Current Zone",
    CHAIN_SHOW_TIP = "Show next quests in chain",
    CHAIN_HIDE_TIP = "Hide next quests in chain",
    OPT_GREY = "Show Grey Quests",
    OPT_GREEN = "Show Green Quests",
    OPT_ORANGE = "Show Orange Quests",
    OPT_RED = "Show Red Quests",
    OPT_ELITE = "Show Elite / Group",
    OPT_PVP = "Show PvP Quests",
    OPT_SEASONAL = "Show Seasonal Quests",
    OPT_CLASS = "Show Class Quests",
    OPT_PROFESSION = "Show Profession Quests",
    OPT_OTHER = "Show Other Quests",
    OPT_FUTURE_OBJ = "Show Passive Card Objectives",
    OPT_BLIZZ_TRACKER = "Show Blizzard Quest Panel",
    OPT_DISABLE_BLIZZ_AREA = "Disable Blizzard Area Highlights",
    OPT_AUTO_SELL_JUNK = "Auto-sell Junk to Vendors",
    OPT_GROUP_QUEST_TYPES = "Quest Types",
    AUTO_SELL_MSG = "|cffffd100[The Flow]|r Sold %d junk item(s) for %s.",
    OPT_NOTE = "Right-click a card to toggle passive. Drag the left grip handle on a card to reorder.",
    BANK_ITEMS = "Bank items",
    BANK_ITEMS_FACTION = "Bank items (%s)",
    BANK_NOT_SCANNED = "Visit a bank to save your characters' bank items.",
    BANK_SAVED_AT = "Last scanned: %s",
    BANK_SUMMARY = "%d character(s), %d item(s)",
    BANK_CHAR_TIP = "Bank: %s",
    ELITE_MOBS = "Elite Mob Tracker",
    ELITE_MOBS_TITLE = "Elite Mobs",
    ELITE_MOBS_EMPTY = "No elite mobs found in database yet.",
    ELITE_MOBS_KILLED = "Killed",
    ELITE_MOBS_LEVEL = "Lvl",
    ELITE_MOBS_NAME = "Name",
    ELITE_MOBS_NOT_KILLED = "Not killed",
    ELITE_MOBS_MARK_KILLED = "Mark killed",
    ELITE_MOBS_MARK_NOT_KILLED = "Mark not killed",
    ELITE_MOBS_HIDE_KILLED = "Hide Killed",
    ELITE_MOBS_SHOW_KILLED = "Show Killed",
    ELITE_MOBS_HIDE_UNKILLED = "Hide Unkilled",
    ELITE_MOBS_SHOW_UNKILLED = "Show Unkilled",
    ELITE_MOBS_PAGE = "Page %d / %d",
    OPT_ELITE_MOB_MAP = "Elite mob map markers",
    MINIMAP_LCLICK = "Left-Click: Settings",
    MINIMAP_RCLICK = "Right-Click: Toggle Window",
    DB_NOT_FOUND = "|cffffd100[The Flow]|r Quest ID %d not found in QuestieDB.",
    DB_RECORD_HDR = "|cffffd100QuestieDB Record|r",
    DB_RECORD_CHAT = "|cffffd100[The Flow — QuestieDB Record]|r\n",
  },
  ruRU = {
    FROM = "От: %s",
    RETURN_TO = "Сдать: %s",
    GIVER_LABEL = "Выдает: %s",
    TAKER_LABEL = "Принимает: %s",
    RETURN_QUEST = "Сдать",
    STARTS_FROM = "Начинает: %s",
    COMPLETE_OBJ = "Выполнить задание",
    FAILED = "Провалено",
    IN_PROGRESS = "В процессе",
    QUEST_ID_FMT = "ID задания: |cff9ca3af#%d|r",
    OBJECTIVES_HDR = "|cffffd100Цели:|r",
    DROPS_HDR = "|cffffd100Выпадает с (в этой зоне):|r",
    DROPS_FROM = "Выпадает с:",
    COLLECT_HDR = "|cffffd100Собрать предметы:|r",
    ACTIVE_PART = "Активные",
    PASSIVE_PART = "Пассивные",
    IGNORED_PART = "Скрытые задания",
    IGNORED_BY_FMT = "Скрыл: |cff60a5fa%s|r",
    IGNORE_TIP = "Скрыть задание (для всех персонажей)",
    UNIGNORE_TIP = "Вернуть задание в список",
    IGNORED_SHOW_TIP = "Показать скрытые квесты",
    IGNORED_HIDE_TIP = "Скрыть скрытые квесты",
    NO_IGNORED = "|cff9ca3afНет скрытых заданий.|r",
    REFRESH_TIP = "Обновить",
    LOADING_DB = "Загрузка QuestieDB...",
    ZONE_LABEL = "Зона:",
    CLICK_MAP = "|cffffd100Клик:|r Открыть карту",
    SHIFT_DB = "|cff9ca3afShift-клик:|r Запись QuestieDB",
    DRAG_CARD = "|cff60a5faПеретащить за левый блок:|r Изменить порядок",
    RCLICK_INAC = "|cfff87171ПКМ:|r В пассивные",
    RCLICK_ACT = "|cff34d399ПКМ:|r Вернуть в активные",
    COLLAPSE_TIP = "Свернуть",
    EXPAND_TIP = "Развернуть",
    FUTURE_SHOW_ALL = "Показать все",
    FUTURE_NEARBY_ONLY = "Показать только квесты возле меня",
    NO_QUESTS = "|cff9ca3afЗадания не найдены в текущей или соседних зонах (Кандидаты: %d / Всего в БД: %d).\nПроверьте настройки или нажмите Обновить.|r",
    SETTINGS_TITLE = "|cffffd100The Flow - %s|r",
    CURRENT_ZONE = "Текущая зона",
    CHAIN_SHOW_TIP = "Показать следующие квесты в цепочке",
    CHAIN_HIDE_TIP = "Скрыть следующие квесты в цепочке",
    OPT_GREY = "Серые задания",
    OPT_GREEN = "Зелёные задания",
    OPT_ORANGE = "Оранжевые задания",
    OPT_RED = "Красные задания",
    OPT_ELITE = "Элитные / Групповые",
    OPT_PVP = "PvP-задания",
    OPT_SEASONAL = "Сезонные задания",
    OPT_CLASS = "Классовые задания",
    OPT_PROFESSION = "Профессиональные задания",
    OPT_OTHER = "Другие задания",
    OPT_FUTURE_OBJ = "Цели пассивных карточек",
    OPT_BLIZZ_TRACKER = "Стандартный список заданий Blizzard",
    OPT_DISABLE_BLIZZ_AREA = "Отключить подсветку областей Blizzard",
    OPT_AUTO_SELL_JUNK = "Автопродажа хлама торговцам",
    OPT_GROUP_QUEST_TYPES = "Типы заданий",
    AUTO_SELL_MSG = "|cffffd100[The Flow]|r Продано %d ед. хлама за %s.",
    OPT_NOTE = "ПКМ по карточке — переключить активность. Перетащите за левый край для сортировки.",
    BANK_ITEMS = "Предметы в банке",
    BANK_ITEMS_FACTION = "Банки (%s)",
    BANK_NOT_SCANNED = "Посетите банк, чтобы сохранить содержимое банка.",
    BANK_SAVED_AT = "Последнее сканирование: %s",
    BANK_SUMMARY = "Персонажей: %d, предметов: %d",
    BANK_CHAR_TIP = "Банк: %s",
    ELITE_MOBS = "Элитные противники",
    ELITE_MOBS_TITLE = "Элитные противники",
    ELITE_MOBS_EMPTY = "Элитные противники в базе данных не найдены.",
    ELITE_MOBS_KILLED = "Убит",
    ELITE_MOBS_LEVEL = "Ур.",
    ELITE_MOBS_NAME = "Имя",
    ELITE_MOBS_NOT_KILLED = "Не убит",
    ELITE_MOBS_MARK_KILLED = "Отметить убитым",
    ELITE_MOBS_MARK_NOT_KILLED = "Отметить живым",
    ELITE_MOBS_HIDE_KILLED = "Скрыть убитых",
    ELITE_MOBS_SHOW_KILLED = "Показать убитых",
    ELITE_MOBS_HIDE_UNKILLED = "Скрыть живых",
    ELITE_MOBS_SHOW_UNKILLED = "Показать живых",
    ELITE_MOBS_PAGE = "Страница %d / %d",
    OPT_ELITE_MOB_MAP = "Метки элитных противников на карте",
    MINIMAP_LCLICK = "ЛКМ: Настройки",
    MINIMAP_RCLICK = "ПКМ: Показать / Скрыть окно",
    DB_NOT_FOUND = "|cffffd100[The Flow]|r Задание ID %d не найдено в QuestieDB.",
    DB_RECORD_HDR = "|cffffd100Запись QuestieDB|r",
    DB_RECORD_CHAT = "|cffffd100[The Flow — Запись QuestieDB]|r\n",
  },
}

local L = setmetatable(LOCALE_STRINGS[CLIENT_LOCALE] or LOCALE_STRINGS.enUS, {
  __index = LOCALE_STRINGS.enUS,
})

local function GetCurrentCharacterKey()
  local name = (UnitName and UnitName("player")) or "Unknown"
  local realm = (GetRealmName and GetRealmName()) or ""
  if realm ~= "" then
    return name .. "-" .. realm
  end
  return name
end

local function ToCamelCaseStatus(str)
  if not str or str == "" then return "" end
  local res = str:gsub("(%a)([%w_']*)", function(first, rest)
    return first:upper() .. rest:lower()
  end)
  return res
end

local L_FROM = L.FROM
local L_RETURN_TO = L.RETURN_TO
local L_GIVER_LABEL = L.GIVER_LABEL
local L_TAKER_LABEL = L.TAKER_LABEL
local L_RETURN_QUEST = ToCamelCaseStatus(L.RETURN_QUEST)
local L_COMPLETE_OBJ = L.COMPLETE_OBJ
local L_FAILED_LABEL = ToCamelCaseStatus(L.FAILED)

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
}

local DB = {}
NS.DB = DB

local npcNameCache = {}
local npcFactionCache = {}
local npcSpawnsCache = {}
local npcRankCache = {}
local npcInfoCache = {}
local allNpcIDsCache = nil
local objNameCache = {}
local objSpawnsCache = {}
local itemNameCache = {}
local itemDropNpcsCache = {}
local itemDropObjsCache = {}
local allQuestIDsCache = nil
local questIDsByStarterNpcCache = nil

local function HasAnyData(tbl)
  return type(tbl) == "table" and next(tbl) ~= nil
end

local function FindRawQuestTable()
  local candidates = {
    type(_G.QuestieDB) == "table" and _G.QuestieDB.questData or nil,
    type(_G.QuestieDB) == "table" and _G.QuestieDB.QuestPointers or nil,
    type(_G.QuestDB) == "table" and _G.QuestDB.questData or nil,
    _G.QuestieQuestData,
    _G.questData,
  }
  for _, tbl in ipairs(candidates) do
    if HasAnyData(tbl) then
      return tbl
    end
  end
  return nil
end

function DB:Init()
  local qdb = nil
  local zdb = _G.ZoneDB

  if _G.QuestieLoader then
    local ok, imported = pcall(function() return _G.QuestieLoader:ImportModule("QuestieDB") end)
    local okZ, importedZ = pcall(function() return _G.QuestieLoader:ImportModule("ZoneDB") end)
    if ok and type(imported) == "table" then qdb = imported end
    if okZ and type(importedZ) == "table" then zdb = importedZ end
  end

  if not qdb and type(_G.QuestieDB) == "table" then
    qdb = _G.QuestieDB
  end

  if qdb then
    if not HasAnyData(qdb.questData) and not HasAnyData(qdb.QuestPointers) and type(qdb.Initialize) == "function" then
      pcall(qdb.Initialize, qdb)
    end

    if HasAnyData(qdb.questData) or HasAnyData(qdb.QuestPointers) or FindRawQuestTable() then
      self.mode = "QUESTIEDB"
      self.qdb = qdb
      self.zdb = zdb or _G.ZoneDB
      self.rawQuestData = (HasAnyData(qdb.questData) and qdb.questData) or FindRawQuestTable()
      self.rawNpcData = (type(qdb.npcData) == "table" and qdb.npcData) or (type(_G.NpcDB) == "table" and _G.NpcDB.npcData) or _G.npcData
      self.rawObjectData = (type(qdb.objectData) == "table" and qdb.objectData) or (type(_G.ObjectDB) == "table" and _G.ObjectDB.objectData) or _G.objectData
      self.rawItemData = (type(qdb.itemData) == "table" and qdb.itemData) or (type(_G.ItemDB) == "table" and _G.ItemDB.itemData) or _G.itemData
      return true
    end
  end

  local rawQ = FindRawQuestTable()
  if rawQ then
    self.mode = "RAW_STATIC"
    self.qdb = _G.QuestieDB or {}
    self.zdb = zdb or _G.ZoneDB
    self.rawQuestData = rawQ
    self.rawNpcData = (type(_G.NpcDB) == "table" and _G.NpcDB.npcData) or _G.npcData
    self.rawObjectData = (type(_G.ObjectDB) == "table" and _G.ObjectDB.objectData) or _G.objectData
    self.rawItemData = (type(_G.ItemDB) == "table" and _G.ItemDB.itemData) or _G.itemData
    return true
  end

  if type(_G.QuestDB) == "table" then
    self.mode = "SPLIT"
    self.QuestDB = _G.QuestDB
    self.NpcDB = _G.NpcDB
    self.ItemDB = _G.ItemDB
    self.ZoneDB = _G.ZoneDB
    return true
  end

  return false
end

local UIMAP_TO_AREA_FALLBACK = {
  [1411] = 14, [1412] = 215, [1413] = 17, [1414] = 1414, [1415] = 1415,
  [1416] = 36, [1417] = 45, [1418] = 3, [1419] = 4, [1420] = 85,
  [1421] = 130, [1422] = 28, [1423] = 139, [1424] = 267, [1425] = 47,
  [1426] = 1, [1427] = 51, [1428] = 46, [1429] = 12, [1430] = 41,
  [1431] = 10, [1432] = 38, [1433] = 44, [1434] = 33, [1435] = 8,
  [1436] = 40, [1437] = 11, [1438] = 141, [1439] = 148, [1440] = 331,
  [1441] = 400, [1442] = 406, [1443] = 405, [1444] = 357, [1445] = 15,
  [1446] = 440, [1447] = 16, [1448] = 361, [1449] = 490, [1450] = 493,
  [1451] = 1377, [1452] = 618, [1453] = 1519, [1454] = 1637, [1455] = 1537,
  [1456] = 1638, [1457] = 1657, [1458] = 1497,
}

local AREA_TO_UIMAP_FALLBACK = {}
for mID, aID in pairs(UIMAP_TO_AREA_FALLBACK) do
  AREA_TO_UIMAP_FALLBACK[aID] = mID
end

local CAPITAL_PARENT_ZONE = {
  [1453] = 1429,
  [1455] = 1426,
  [1457] = 1438,
  [1454] = 1411,
  [1456] = 1412,
  [1458] = 1420,
}

local CAPITAL_PARENT_AREA = {
  [1519] = 12,
  [1537] = 1,
  [1657] = 141,
  [1637] = 14,
  [1638] = 215,
  [1497] = 85,
}

local ZONE_NEIGHBORS = {
  [12] = { 40, 10, 44, 1 },
  [40] = { 12, 10, 33 },
  [10] = { 12, 40, 44, 41, 33 },
  [44] = { 12, 10, 46, 8 },
  [33] = { 10, 40, 8 },
  [41] = { 10, 8 },
  [8] = { 41, 4, 44, 33 },
  [4] = { 8 },
  [46] = { 44, 51 },
  [51] = { 46, 3, 1 },
  [3] = { 51, 38 },
  [1] = { 38, 12, 51 },
  [38] = { 1, 11, 3 },
  [11] = { 38, 45 },
  [45] = { 11, 267, 47 },
  [267] = { 45, 36, 130 },
  [36] = { 267, 130, 85, 28 },
  [130] = { 85, 267, 36 },
  [85] = { 130, 28, 36 },
  [28] = { 85, 139, 36 },
  [139] = { 28, 47 },
  [47] = { 45, 139 },
  [14] = { 17, 16 },
  [215] = { 17 },
  [17] = { 14, 215, 331, 406, 400, 15 },
  [141] = { 148 },
  [148] = { 141, 331, 361 },
  [331] = { 148, 17, 406, 361, 16 },
  [406] = { 331, 17, 405 },
  [405] = { 406, 357 },
  [357] = { 405, 400 },
  [400] = { 17, 357, 440 },
  [15] = { 17, 440 },
  [440] = { 400, 490, 15 },
  [490] = { 440, 1377 },
  [1377] = { 490 },
  [16] = { 14, 331, 618 },
  [361] = { 148, 331, 493, 618 },
  [493] = { 361, 618 },
  [618] = { 361, 493, 16 },
}

function DB:GetAreaID(uiMapID)
  if not uiMapID then return 0 end
  local z = self.zdb or self.ZoneDB or _G.ZoneDB
  if type(z) == "table" then
    if type(z.GetAreaIdByUiMapId) == "function" then
      local ok, id = pcall(z.GetAreaIdByUiMapId, z, uiMapID)
      if ok and id and id > 0 then return id end
    end
    if type(z.uiMapIdToAreaId) == "table" and z.uiMapIdToAreaId[uiMapID] then
      return z.uiMapIdToAreaId[uiMapID]
    end
    if type(z.areaIdToUiMapId) == "table" then
      for aID, mID in pairs(z.areaIdToUiMapId) do
        if mID == uiMapID then
          return aID
        end
      end
    end
  end
  return UIMAP_TO_AREA_FALLBACK[uiMapID] or uiMapID
end

function DB:GetUiMapID(areaID)
  if not areaID or areaID <= 0 then return nil end
  local z = self.zdb or self.ZoneDB or _G.ZoneDB
  if type(z) == "table" then
    if type(z.GetUiMapIdByAreaId) == "function" then
      local ok, id = pcall(z.GetUiMapIdByAreaId, z, areaID)
      if ok and id and id > 0 then return id end
    end
    if type(z.areaIdToUiMapId) == "table" and z.areaIdToUiMapId[areaID] then
      return z.areaIdToUiMapId[areaID]
    end
    if type(z.uiMapIdToAreaId) == "table" then
      for mID, aID in pairs(z.uiMapIdToAreaId) do
        if aID == areaID then
          return mID
        end
      end
    end
  end
  return AREA_TO_UIMAP_FALLBACK[areaID]
end

function DB:ResolveZoneHierarchy(rawUiMapID)
  if not rawUiMapID then
    local fallbackName = GetRealZoneText() or "Current Zone"
    return {
      primaryAreaID = 0,
      primaryUiMapID = nil,
      primaryZoneName = fallbackName,
      parentAreaID = nil,
      parentUiMapID = nil,
      parentZoneName = nil,
      isSubzoneOrCapital = false,
      displayZoneName = fallbackName,
    }
  end

  local rawAreaID = self:GetAreaID(rawUiMapID)
  local rawInfo = (C_Map and C_Map.GetMapInfo) and C_Map.GetMapInfo(rawUiMapID)
  local rawName = (rawInfo and rawInfo.name) or GetRealZoneText() or "Current Zone"

  if CAPITAL_PARENT_ZONE[rawUiMapID] or CAPITAL_PARENT_AREA[rawAreaID] then
    local parentMapID = CAPITAL_PARENT_ZONE[rawUiMapID] or self:GetUiMapID(CAPITAL_PARENT_AREA[rawAreaID])
    local parentAreaID = CAPITAL_PARENT_AREA[rawAreaID] or (parentMapID and self:GetAreaID(parentMapID)) or 0
    local parentName = self:GetZoneDisplayName(parentAreaID, parentMapID)
    return {
      primaryAreaID = rawAreaID,
      primaryUiMapID = rawUiMapID,
      primaryZoneName = rawName,
      parentAreaID = parentAreaID,
      parentUiMapID = parentMapID,
      parentZoneName = parentName,
      isSubzoneOrCapital = true,
      displayZoneName = rawName,
    }
  end

  if rawInfo and (rawInfo.mapType == 4 or rawInfo.mapType == 5 or rawInfo.mapType == 6) and rawInfo.parentMapID and rawInfo.parentMapID > 0 then
    local parentMapID = rawInfo.parentMapID
    local guard = 0
    while parentMapID and guard < 6 do
      guard = guard + 1
      local pInfo = C_Map.GetMapInfo(parentMapID)
      if not pInfo then break end
      if pInfo.mapType == 3 or not pInfo.parentMapID or pInfo.parentMapID <= 0 then
        break
      end
      parentMapID = pInfo.parentMapID
    end
    local parentAreaID = self:GetAreaID(parentMapID)
    local parentName = self:GetZoneDisplayName(parentAreaID, parentMapID)
    local subZoneText = GetSubZoneText and GetSubZoneText()
    local subLabel = (subZoneText and subZoneText ~= "") and subZoneText or rawName
    return {
      primaryAreaID = rawAreaID,
      primaryUiMapID = rawUiMapID,
      primaryZoneName = subLabel,
      parentAreaID = parentAreaID,
      parentUiMapID = parentMapID,
      parentZoneName = parentName,
      isSubzoneOrCapital = true,
      displayZoneName = subLabel,
    }
  end

  local subZoneText = GetSubZoneText and GetSubZoneText()
  local subAreaID = nil
  if subZoneText and subZoneText ~= "" and subZoneText ~= rawName then
    local z = self.zdb or self.ZoneDB or _G.ZoneDB
    if type(z) == "table" and type(z.areaIdToName) == "table" then
      for aID, aName in pairs(z.areaIdToName) do
        if aName == subZoneText then
          subAreaID = aID
          break
        end
      end
    end
  end

  if subAreaID and subAreaID > 0 and subAreaID ~= rawAreaID then
    return {
      primaryAreaID = subAreaID,
      primaryUiMapID = rawUiMapID,
      primaryZoneName = subZoneText,
      parentAreaID = rawAreaID,
      parentUiMapID = rawUiMapID,
      parentZoneName = rawName,
      isSubzoneOrCapital = true,
      displayZoneName = rawName,
    }
  end

  return {
    primaryAreaID = rawAreaID,
    primaryUiMapID = rawUiMapID,
    primaryZoneName = rawName,
    parentAreaID = nil,
    parentUiMapID = nil,
    parentZoneName = nil,
    isSubzoneOrCapital = false,
    displayZoneName = rawName,
  }
end

function DB:GetZoneDisplayName(areaID, uiMapID)
  local mID = uiMapID or self:GetUiMapID(areaID)
  if mID and C_Map and C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(mID)
    if info and info.name and info.name ~= "" then
      return info.name
    end
  end
  if areaID and C_Map and C_Map.GetAreaInfo then
    local ok, name = pcall(C_Map.GetAreaInfo, areaID)
    if ok and name and name ~= "" then
      return name
    end
  end
  return "Zone #" .. tostring(areaID or mID or 0)
end

function DB:GetAvailableZones()
  local zonesByAreaID = {}
  local z = self.zdb or self.ZoneDB or _G.ZoneDB
  local function addZone(areaID, uiMapID, name)
    areaID = tonumber(areaID)
    uiMapID = tonumber(uiMapID)
    if not areaID or areaID <= 0 then return end
    name = (type(name) == "string" and name ~= "") and name or self:GetZoneDisplayName(areaID, uiMapID)
    if not name or name == "" or name:match("^Zone #") then return end
    local zone = zonesByAreaID[areaID] or { areaID = areaID }
    zone.uiMapID = zone.uiMapID or uiMapID or self:GetUiMapID(areaID)
    zone.name = name
    zonesByAreaID[areaID] = zone
  end

  if type(z) == "table" then
    for areaID, name in pairs(z.areaIdToName or {}) do
      addZone(areaID, (z.areaIdToUiMapId or {})[areaID], name)
    end
    for areaID, uiMapID in pairs(z.areaIdToUiMapId or {}) do
      addZone(areaID, uiMapID, (z.areaIdToName or {})[areaID])
    end
    for uiMapID, areaID in pairs(z.uiMapIdToAreaId or {}) do
      addZone(areaID, uiMapID)
    end
  end

  for areaID, uiMapID in pairs(AREA_TO_UIMAP_FALLBACK) do
    addZone(areaID, uiMapID)
  end

  local zones = {}
  for _, zone in pairs(zonesByAreaID) do
    zones[#zones + 1] = zone
  end
  table.sort(zones, function(a, b)
    local aName, bName = string.lower(a.name), string.lower(b.name)
    if aName == bName then return a.areaID < b.areaID end
    return aName < bName
  end)
  return zones
end

function DB:GetNearestZoneHops(startAreaID, maxHops)
  local ordered = {}
  if not startAreaID or startAreaID <= 0 then
    return ordered
  end
  local visited = { [startAreaID] = true }
  local queue = { { areaID = startAreaID, hop = 0 } }
  local head = 1

  while head <= #queue do
    local cur = queue[head]
    head = head + 1
    if cur.hop > 0 then
      ordered[#ordered + 1] = {
        areaID = cur.areaID,
        uiMapID = self:GetUiMapID(cur.areaID),
        hop = cur.hop,
      }
    end
    if cur.hop < (maxHops or 3) then
      local neighbors = ZONE_NEIGHBORS[cur.areaID]
      if type(neighbors) == "table" then
        for _, nAreaID in ipairs(neighbors) do
          if not visited[nAreaID] then
            visited[nAreaID] = true
            queue[#queue + 1] = { areaID = nAreaID, hop = cur.hop + 1 }
          end
        end
      end
    end
  end

  return ordered
end

function DB:GetAllQuestIDs()
  if allQuestIDsCache and #allQuestIDsCache > 0 then
    return allQuestIDsCache
  end
  if not self.mode then
    self:Init()
  end

  local ids = {}
  local seen = {}
  local function addFromTable(tbl)
    if type(tbl) ~= "table" then return end
    for id in pairs(tbl) do
      if type(id) == "number" and not seen[id] then
        seen[id] = true
        ids[#ids + 1] = id
      end
    end
  end

  if type(self.qdb) == "table" then
    addFromTable(self.qdb.QuestPointers)
    addFromTable(self.qdb.questData)
    addFromTable(self.qdb.questDataOverrides)
  end
  addFromTable(self.rawQuestData)

  if #ids == 0 and type(_G.QuestieDB) == "table" then
    addFromTable(_G.QuestieDB.QuestPointers)
    addFromTable(_G.QuestieDB.questData)
  end

  if #ids == 0 and type(self.QuestDB) == "table" then
    addFromTable(self.QuestDB.questData)
    if #ids == 0 and type(self.QuestDB.AllIds) == "function" then
      local ok, res = pcall(self.QuestDB.AllIds)
      if ok and type(res) == "table" then
        for k, v in pairs(res) do
          local qid = (type(v) == "number") and v or k
          if type(qid) == "number" and not seen[qid] then
            seen[qid] = true
            ids[#ids + 1] = qid
          end
        end
      end
    end
  end

  if #ids > 0 then
    allQuestIDsCache = ids
  end
  return ids
end

function DB:GetQuestIDsByStarterNpc()
  if questIDsByStarterNpcCache then return questIDsByStarterNpcCache end
  local questIDs = self:GetAllQuestIDs()
  if #questIDs == 0 then return {} end

  local questIDsByNpc = {}
  for _, questID in ipairs(questIDs) do
    local q = self:GetQuest(questID)
    if q and type(q.startedBy) == "table" and type(q.startedBy[1]) == "table" then
      for _, npcID in ipairs(q.startedBy[1]) do
        questIDsByNpc[npcID] = questIDsByNpc[npcID] or {}
        questIDsByNpc[npcID][#questIDsByNpc[npcID] + 1] = questID
      end
    end
  end
  questIDsByStarterNpcCache = questIDsByNpc
  return questIDsByNpc
end

function DB:IsQuestFlaggedUnavailableOrSeasonal(questID, q)
  local isSeasonalFlag = (type(q.specialFlags) == "number" and bit.band(q.specialFlags, 32) ~= 0)
  local zoneOrSort = q.zoneOrSort
  local isEventSort = type(zoneOrSort) == "number"
    and (EVENT_AND_SEASONAL_SORT_IDS[zoneOrSort] or zoneOrSort <= -364)
    and not PROFESSION_QUEST_SORT_IDS[zoneOrSort]
  if type(self.qdb) == "table" and type(self.qdb.autoBlacklist) == "table" and self.qdb.autoBlacklist[questID] then
    if not isSeasonalFlag and not isEventSort then
      return true
    end
  end
  if type(_G.Questie) == "table" and type(_G.Questie.db) == "table" then
    local charDB = _G.Questie.db.char
    local globalDB = _G.Questie.db.global
    if type(charDB) == "table" and type(charDB.hidden) == "table" and charDB.hidden[questID] then
      return true
    end
    if type(globalDB) == "table" and type(globalDB.hidden) == "table" and globalDB.hidden[questID] then
      return true
    end
  end
  return false
end

local function NormalizeRawQuestRecord(questID, raw)
  if type(raw) ~= "table" then return nil end
  local name = raw.name or raw[1]
  if not name or name == "" then return nil end
  return {
    id = questID,
    name = name,
    level = raw.questLevel or raw[5] or 0,
    reqLevel = raw.requiredLevel or raw[4] or 0,
    zoneOrSort = raw.zoneOrSort or raw[17],
    objectives = raw.objectives or raw[10],
    objectivesText = raw.objectivesText or raw[8],
    startedBy = raw.startedBy or raw[2],
    finishedBy = raw.finishedBy or raw[3],
    preQuestSingle = raw.preQuestSingle or raw[12],
    preQuestGroup = raw.preQuestGroup or raw[13],
    nextQuestInChain = raw.nextQuestInChain or raw[15],
    parentQuest = raw.parentQuest or raw[21],
    childQuests = raw.childQuests or raw[22],
    requiredRaces = raw.requiredRaces or raw[6],
    requiredClasses = raw.requiredClasses or raw[7],
    requiredSkill = raw.requiredSkill or raw[18],
    requiredMinRep = raw.requiredMinRep or raw[19],
    exclusiveTo = raw.exclusiveTo or raw[14],
    specialFlags = raw.specialFlags or raw[24] or 0,
    questFlags = raw.questFlags or raw[23] or 0,
    questType = raw.questType or raw.type or raw[25] or 0,
    sourceItemId = raw.sourceItemId or raw[11],
    requiredSourceItems = raw.requiredSourceItems or raw[16],
    extraObjectives = raw.extraObjectives or raw[26],
  }
end

local persistentQuestCache = {}

function DB:GetQuest(questID)
  if persistentQuestCache[questID] then
    return persistentQuestCache[questID]
  end
  if not self.mode then
    self:Init()
  end

  local result = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.GetQuest) == "function" then
      local ok, res = pcall(self.qdb.GetQuest, questID)
      if ok and type(res) == "table" and res.name then
        result = NormalizeRawQuestRecord(questID, res)
      else
        ok, res = pcall(self.qdb.GetQuest, self.qdb, questID)
        if ok and type(res) == "table" and res.name then
          result = NormalizeRawQuestRecord(questID, res)
        end
      end
    end

    if not result and type(self.qdb.QueryQuestSingle) == "function" then
      local okName, name = pcall(self.qdb.QueryQuestSingle, questID, "name")
      if okName and name then
        local function qf(field)
          local ok, val = pcall(self.qdb.QueryQuestSingle, questID, field)
          return ok and val or nil
        end
        result = {
          id = questID,
          name = name,
          level = qf("questLevel") or 0,
          reqLevel = qf("requiredLevel") or 0,
          zoneOrSort = qf("zoneOrSort"),
          objectives = qf("objectives"),
          objectivesText = qf("objectivesText"),
          startedBy = qf("startedBy"),
          finishedBy = qf("finishedBy"),
          preQuestSingle = qf("preQuestSingle"),
          preQuestGroup = qf("preQuestGroup"),
          nextQuestInChain = qf("nextQuestInChain"),
          parentQuest = qf("parentQuest"),
          childQuests = qf("childQuests"),
          requiredRaces = qf("requiredRaces"),
          requiredClasses = qf("requiredClasses"),
          requiredSkill = qf("requiredSkill"),
          requiredMinRep = qf("requiredMinRep"),
          exclusiveTo = qf("exclusiveTo"),
          specialFlags = qf("specialFlags") or 0,
          questFlags = qf("questFlags") or 0,
          questType = qf("questType") or qf("type") or 0,
          sourceItemId = qf("sourceItemId"),
          requiredSourceItems = qf("requiredSourceItems"),
          extraObjectives = qf("extraObjectives"),
        }
      end
    end

    if not result and type(self.qdb.questData) == "table" and type(self.qdb.questData[questID]) == "table" then
      result = NormalizeRawQuestRecord(questID, self.qdb.questData[questID])
    end
  end

  if not result and type(self.rawQuestData) == "table" and type(self.rawQuestData[questID]) == "table" then
    result = NormalizeRawQuestRecord(questID, self.rawQuestData[questID])
  end

  if not result and self.mode == "SPLIT" and type(self.QuestDB) == "table" then
    local name = self.QuestDB.name and self.QuestDB.name(questID)
    if name then
      result = {
        id = questID,
        name = name,
        level = (self.QuestDB.questLevel and self.QuestDB.questLevel(questID)) or 0,
        reqLevel = (self.QuestDB.requiredLevel and self.QuestDB.requiredLevel(questID)) or 0,
        zoneOrSort = self.QuestDB.zoneOrSort and self.QuestDB.zoneOrSort(questID),
        objectives = self.QuestDB.objectives and self.QuestDB.objectives(questID),
        objectivesText = self.QuestDB.objectivesText and self.QuestDB.objectivesText(questID),
        startedBy = self.QuestDB.startedBy and self.QuestDB.startedBy(questID),
        finishedBy = self.QuestDB.finishedBy and self.QuestDB.finishedBy(questID),
        preQuestSingle = self.QuestDB.preQuestSingle and self.QuestDB.preQuestSingle(questID),
        preQuestGroup = self.QuestDB.preQuestGroup and self.QuestDB.preQuestGroup(questID),
        nextQuestInChain = self.QuestDB.nextQuestInChain and self.QuestDB.nextQuestInChain(questID),
        parentQuest = self.QuestDB.parentQuest and self.QuestDB.parentQuest(questID),
        childQuests = self.QuestDB.childQuests and self.QuestDB.childQuests(questID),
        requiredRaces = self.QuestDB.requiredRaces and self.QuestDB.requiredRaces(questID),
        requiredClasses = self.QuestDB.requiredClasses and self.QuestDB.requiredClasses(questID),
        requiredSkill = self.QuestDB.requiredSkill and self.QuestDB.requiredSkill(questID),
        requiredMinRep = self.QuestDB.requiredMinRep and self.QuestDB.requiredMinRep(questID),
        exclusiveTo = self.QuestDB.exclusiveTo and self.QuestDB.exclusiveTo(questID),
        specialFlags = (self.QuestDB.specialFlags and self.QuestDB.specialFlags(questID)) or 0,
        questFlags = (self.QuestDB.questFlags and self.QuestDB.questFlags(questID)) or 0,
        questType = (self.QuestDB.type and self.QuestDB.type(questID)) or 0,
        sourceItemId = self.QuestDB.sourceItemId and self.QuestDB.sourceItemId(questID),
        requiredSourceItems = self.QuestDB.requiredSourceItems and self.QuestDB.requiredSourceItems(questID),
        extraObjectives = self.QuestDB.extraObjectives and self.QuestDB.extraObjectives(questID),
      }
    end
  end

  if result then
    persistentQuestCache[questID] = result
  end
  return result
end

function DB:GetNpcName(npcID)
  if npcNameCache[npcID] then return npcNameCache[npcID] end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryNPCSingle) == "function" then
      local ok, name = pcall(self.qdb.QueryNPCSingle, npcID, "name")
      if ok and name then res = name end
    elseif type(self.qdb.GetNPC) == "function" then
      local ok, npc = pcall(self.qdb.GetNPC, npcID)
      if ok and type(npc) == "table" and npc.name then res = npc.name end
    end
  end
  if not res and type(self.rawNpcData) == "table" and type(self.rawNpcData[npcID]) == "table" then
    local r = self.rawNpcData[npcID]
    res = r.name or r[1]
  end
  local npcDB = self.NpcDB or _G.NpcDB
  if not res and type(npcDB) == "table" then
    if type(npcDB.Get) == "function" then
      local ok, name = pcall(npcDB.Get, npcID, "name")
      if ok and type(name) == "string" and name ~= "" then res = name end
    elseif type(npcDB.name) == "function" then
      local ok, name = pcall(npcDB.name, npcID)
      if ok and type(name) == "string" and name ~= "" then res = name end
    end
  end
  res = res or ("NPC #" .. npcID)
  npcNameCache[npcID] = res
  return res
end

function DB:GetNpcFaction(npcID)
  local cached = npcFactionCache[npcID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryNPCSingle) == "function" then
      local ok, fac = pcall(self.qdb.QueryNPCSingle, npcID, "friendlyToFaction")
      if ok and type(fac) == "string" then res = fac end
    elseif type(self.qdb.GetNPC) == "function" then
      local ok, npc = pcall(self.qdb.GetNPC, npcID)
      if ok and type(npc) == "table" and type(npc.friendlyToFaction) == "string" then
        res = npc.friendlyToFaction
      end
    end
  end
  if not res and type(self.rawNpcData) == "table" and type(self.rawNpcData[npcID]) == "table" then
    local r = self.rawNpcData[npcID]
    local fac = r.friendlyToFaction or r[14] or r[10]
    if type(fac) == "string" then res = fac end
  end
  local npcDB = self.NpcDB or _G.NpcDB
  if not res and type(npcDB) == "table" then
    if type(npcDB.Get) == "function" then
      local ok, fac = pcall(npcDB.Get, npcID, "friendlyToFaction")
      if ok and type(fac) == "string" then res = fac end
    elseif type(npcDB.friendlyToFaction) == "function" then
      local ok, fac = pcall(npcDB.friendlyToFaction, npcID)
      if ok and type(fac) == "string" then res = fac end
    end
  end
  npcFactionCache[npcID] = res or false
  return res
end

function DB:GetNpcSpawns(npcID)
  local cached = npcSpawnsCache[npcID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryNPCSingle) == "function" then
      local ok, spawns = pcall(self.qdb.QueryNPCSingle, npcID, "spawns")
      if ok and type(spawns) == "table" then res = spawns end
    elseif type(self.qdb.GetNPC) == "function" then
      local ok, npc = pcall(self.qdb.GetNPC, npcID)
      if ok and type(npc) == "table" and npc.spawns then res = npc.spawns end
    end
  end
  if not res and type(self.rawNpcData) == "table" and type(self.rawNpcData[npcID]) == "table" then
    local r = self.rawNpcData[npcID]
    local sp = r.spawns or r[9] or r[7]
    if type(sp) == "table" then res = sp end
  end
  local npcDB = self.NpcDB or _G.NpcDB
  if not res and type(npcDB) == "table" then
    if type(npcDB.Get) == "function" then
      local ok, spawns = pcall(npcDB.Get, npcID, "spawns")
      if ok and type(spawns) == "table" then res = spawns end
    elseif type(npcDB.spawns) == "function" then
      local ok, spawns = pcall(npcDB.spawns, npcID)
      if ok and type(spawns) == "table" then res = spawns end
    end
  end
  npcSpawnsCache[npcID] = res or false
  return res
end

function DB:GetAllNpcIDs()
  if allNpcIDsCache and #allNpcIDsCache > 0 then
    return allNpcIDsCache
  end
  if not self.mode then
    self:Init()
  end

  local ids = {}
  local seen = {}
  local function addFromTable(tbl)
    if type(tbl) ~= "table" then return end
    for id in pairs(tbl) do
      if type(id) == "number" and not seen[id] then
        seen[id] = true
        ids[#ids + 1] = id
      end
    end
  end

  local npcDB = self.NpcDB or _G.NpcDB
  if type(npcDB) == "table" and type(npcDB.GetAllIds) == "function" then
    local ok, res = pcall(npcDB.GetAllIds)
    if ok and type(res) == "table" then
      for k, v in pairs(res) do
        local nid = (type(v) == "number") and v or k
        if type(nid) == "number" and not seen[nid] then
          seen[nid] = true
          ids[#ids + 1] = nid
        end
      end
    end
  end

  if #ids == 0 and type(self.qdb) == "table" then
    addFromTable(self.qdb.NpcPointers)
    addFromTable(self.qdb.npcData)
    addFromTable(self.qdb.npcDataOverrides)
  end
  if #ids == 0 then
    addFromTable(self.rawNpcData)
  end

  if #ids == 0 and type(_G.QuestieDB) == "table" then
    addFromTable(_G.QuestieDB.NpcPointers)
    addFromTable(_G.QuestieDB.npcData)
    addFromTable(_G.QuestieDB.npcDataOverrides)
  end

  if #ids == 0 and type(npcDB) == "table" then
    addFromTable(npcDB.npcData)
    if #ids == 0 and type(npcDB.AllIds) == "function" then
      local ok, res = pcall(npcDB.AllIds)
      if ok and type(res) == "table" then
        for k, v in pairs(res) do
          local nid = (type(v) == "number") and v or k
          if type(nid) == "number" and not seen[nid] then
            seen[nid] = true
            ids[#ids + 1] = nid
          end
        end
      end
    end
  end

  if #ids > 0 then
    allNpcIDsCache = ids
  end
  return ids
end

function DB:GetNpcRank(npcID)
  local cached = npcRankCache[npcID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local res = nil
  local npcDB = self.NpcDB or _G.NpcDB
  if type(npcDB) == "table" and type(npcDB.Get) == "function" then
    local ok, rank = pcall(npcDB.Get, npcID, "rank")
    if ok and type(rank) == "number" then res = rank end
  end
  if res == nil and type(self.qdb) == "table" then
    if type(self.qdb.QueryNPCSingle) == "function" then
      local ok, rank = pcall(self.qdb.QueryNPCSingle, npcID, "rank")
      if ok and type(rank) == "number" then res = rank end
    elseif type(self.qdb.GetNPC) == "function" then
      local ok, npc = pcall(self.qdb.GetNPC, npcID)
      if ok and type(npc) == "table" and type(npc.rank) == "number" then
        res = npc.rank
      end
    end
  end
  if res == nil and type(self.rawNpcData) == "table" and type(self.rawNpcData[npcID]) == "table" then
    local r = self.rawNpcData[npcID]
    local rank = r.rank
    if rank == nil then rank = r[6] end
    if type(rank) == "number" then res = rank end
  end
  if res == nil and type(npcDB) == "table" and type(npcDB.rank) == "function" then
    local ok, rank = pcall(npcDB.rank, npcID)
    if ok and type(rank) == "number" then res = rank end
  end
  npcRankCache[npcID] = (res ~= nil) and res or false
  return res
end

function DB:GetNpcInfo(npcID)
  if type(npcID) ~= "number" then return nil end
  local cached = npcInfoCache[npcID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end

  local info = {
    npcID = npcID,
    name = self:GetNpcName(npcID),
    rank = self:GetNpcRank(npcID),
    spawns = self:GetNpcSpawns(npcID),
    friendlyToFaction = self:GetNpcFaction(npcID),
  }

  local npcDB = self.NpcDB or _G.NpcDB
  local function readField(fieldName, rawIdx)
    if type(npcDB) == "table" and type(npcDB.Get) == "function" then
      local ok, val = pcall(npcDB.Get, npcID, fieldName)
      if ok and val ~= nil then return val end
    end
    if type(self.qdb) == "table" then
      if type(self.qdb.QueryNPCSingle) == "function" then
        local ok, val = pcall(self.qdb.QueryNPCSingle, npcID, fieldName)
        if ok and val ~= nil then return val end
      elseif type(self.qdb.GetNPC) == "function" then
        local ok, npc = pcall(self.qdb.GetNPC, npcID)
        if ok and type(npc) == "table" and npc[fieldName] ~= nil then return npc[fieldName] end
      end
    end
    if type(self.rawNpcData) == "table" and type(self.rawNpcData[npcID]) == "table" then
      local r = self.rawNpcData[npcID]
      if r[fieldName] ~= nil then return r[fieldName] end
      if rawIdx and r[rawIdx] ~= nil then return r[rawIdx] end
    end
    return nil
  end

  info.minLevel = readField("minLevel", 4)
  info.maxLevel = readField("maxLevel", 5)
  info.zoneID = readField("zoneID", 9)
  info.questStarts = readField("questStarts", 10)
  info.questEnds = readField("questEnds", 11)
  info.factionID = readField("factionID", 12)
  info.subName = readField("subName", 14)
  info.npcFlags = readField("npcFlags", 15)

  npcInfoCache[npcID] = info
  return info
end

function DB:GetObjectName(objID)
  if objNameCache[objID] then return objNameCache[objID] end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryObjectSingle) == "function" then
      local ok, name = pcall(self.qdb.QueryObjectSingle, objID, "name")
      if ok and name then res = name end
    elseif type(self.qdb.GetObject) == "function" then
      local ok, obj = pcall(self.qdb.GetObject, objID)
      if ok and type(obj) == "table" and obj.name then res = obj.name end
    end
  end
  if not res and type(self.rawObjectData) == "table" and type(self.rawObjectData[objID]) == "table" then
    local r = self.rawObjectData[objID]
    res = r.name or r[1]
  end
  if not res and self.mode == "SPLIT" and _G.ObjectDB and _G.ObjectDB.name then
    res = _G.ObjectDB.name(objID)
  end
  res = res or ("Object #" .. objID)
  objNameCache[objID] = res
  return res
end

function DB:GetObjectSpawns(objID)
  local cached = objSpawnsCache[objID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryObjectSingle) == "function" then
      local ok, spawns = pcall(self.qdb.QueryObjectSingle, objID, "spawns")
      if ok and type(spawns) == "table" then res = spawns end
    elseif type(self.qdb.GetObject) == "function" then
      local ok, obj = pcall(self.qdb.GetObject, objID)
      if ok and type(obj) == "table" and obj.spawns then res = obj.spawns end
    end
  end
  if not res and type(self.rawObjectData) == "table" and type(self.rawObjectData[objID]) == "table" then
    local r = self.rawObjectData[objID]
    local sp = r.spawns or r[4]
    if type(sp) == "table" then res = sp end
  end
  if not res and self.mode == "SPLIT" and _G.ObjectDB and _G.ObjectDB.spawns then
    res = _G.ObjectDB.spawns(objID)
  end
  objSpawnsCache[objID] = res or false
  return res
end

function DB:GetItemName(itemID)
  if itemNameCache[itemID] then return itemNameCache[itemID] end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryItemSingle) == "function" then
      local ok, name = pcall(self.qdb.QueryItemSingle, itemID, "name")
      if ok and name then res = name end
    elseif type(self.qdb.GetItem) == "function" then
      local ok, item = pcall(self.qdb.GetItem, itemID)
      if ok and type(item) == "table" and item.name then res = item.name end
    end
  end
  if not res and type(self.rawItemData) == "table" and type(self.rawItemData[itemID]) == "table" then
    local r = self.rawItemData[itemID]
    res = r.name or r[1]
  end
  if not res and self.mode == "SPLIT" and self.ItemDB and self.ItemDB.name then
    res = self.ItemDB.name(itemID)
  end
  res = res or ("Item #" .. itemID)
  itemNameCache[itemID] = res
  return res
end

function DB:GetItemDropNpcs(itemID)
  local cached = itemDropNpcsCache[itemID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryItemSingle) == "function" then
      local ok, drops = pcall(self.qdb.QueryItemSingle, itemID, "npcDrops")
      if ok and type(drops) == "table" then res = drops end
    elseif type(self.qdb.GetItem) == "function" then
      local ok, item = pcall(self.qdb.GetItem, itemID)
      if ok and type(item) == "table" and item.npcDrops then res = item.npcDrops end
    end
  end
  if not res and type(self.rawItemData) == "table" and type(self.rawItemData[itemID]) == "table" then
    local r = self.rawItemData[itemID]
    local d = r.npcDrops or r[3]
    if type(d) == "table" then res = d end
  end
  if not res and self.mode == "SPLIT" and self.ItemDB and self.ItemDB.npcDrops then
    res = self.ItemDB.npcDrops(itemID)
  end
  itemDropNpcsCache[itemID] = res or false
  return res
end

function DB:GetItemObjectDrops(itemID)
  local cached = itemDropObjsCache[itemID]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local res = nil
  if type(self.qdb) == "table" then
    if type(self.qdb.QueryItemSingle) == "function" then
      local ok, drops = pcall(self.qdb.QueryItemSingle, itemID, "objectDrops")
      if ok and type(drops) == "table" then res = drops end
    elseif type(self.qdb.GetItem) == "function" then
      local ok, item = pcall(self.qdb.GetItem, itemID)
      if ok and type(item) == "table" and item.objectDrops then res = item.objectDrops end
    end
  end
  if not res and type(self.rawItemData) == "table" and type(self.rawItemData[itemID]) == "table" then
    local r = self.rawItemData[itemID]
    local d = r.objectDrops or r[4]
    if type(d) == "table" then res = d end
  end
  itemDropObjsCache[itemID] = res or false
  return res
end

local _, playerClass = UnitClass("player")
local playerFaction = UnitFactionGroup("player")

local CLASS_BITS = {
  WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16,
  SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024,
}
local ALLIANCE_RACE_MASK = 77
local HORDE_RACE_MASK = 178

local PROFESSION_SKILL_NAMES = {
  [129] = { "First Aid", "Первая помощь" },
  [164] = { "Blacksmithing", "Кузнечное дело" },
  [165] = { "Leatherworking", "Кожевничество" },
  [171] = { "Alchemy", "Алхимия" },
  [182] = { "Herbalism", "Травничество" },
  [185] = { "Cooking", "Кулинария" },
  [186] = { "Mining", "Горное дело" },
  [197] = { "Tailoring", "Портняжное дело" },
  [202] = { "Engineering", "Инженерное дело" },
  [333] = { "Enchanting", "Наложение чар" },
  [356] = { "Fishing", "Рыбная ловля" },
  [393] = { "Skinning", "Снятие шкур" },
  [755] = { "Jewelcrafting", "Ювелирное дело" },
  [773] = { "Inscription", "Начертание" },
}

local function PlayerHasRequiredProfessionSkill(skillID, reqRank)
  if not skillID or skillID <= 0 then return true end
  local minRank = (type(reqRank) == "number" and reqRank > 0) and reqRank or 1
  local expectedNames = PROFESSION_SKILL_NAMES[skillID]

  if GetProfessions and GetProfessionInfo then
    local profs = { GetProfessions() }
    for _, pIdx in ipairs(profs) do
      if pIdx then
        local name, _, rank, _, _, _, profSkillID = GetProfessionInfo(pIdx)
        if profSkillID == skillID and (rank or 0) >= minRank then
          return true
        end
        if expectedNames and name then
          for _, expName in ipairs(expectedNames) do
            if name == expName and (rank or 0) >= minRank then
              return true
            end
          end
        end
      end
    end
  end

  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local skillName, isHeader, _, skillRank = GetSkillLineInfo(i)
      if not isHeader and skillName and (skillRank or 0) > 0 then
        if expectedNames then
          for _, expName in ipairs(expectedNames) do
            if skillName == expName and (skillRank or 0) >= minRank then
              return true
            end
          end
        elseif (skillRank or 0) >= minRank then
          return true
        end
      end
    end
  end

  return false
end

local function IsNpcFriendlyToPlayer(npcID)
  local fac = DB:GetNpcFaction(npcID)
  if not fac or fac == "" or fac == "AH" then
    return true
  end
  if playerFaction == "Alliance" then
    return fac:find("A") ~= nil
  elseif playerFaction == "Horde" then
    return fac:find("H") ~= nil
  end
  return true
end

local function GetEffectiveRequiredLevel(q)
  if type(q.reqLevel) == "number" and q.reqLevel > 0 then
    return q.reqLevel
  end
  if type(q.level) == "number" and q.level > 0 then
    return math.max(1, q.level - 4)
  end
  return 1
end

local ELITE_OR_GROUP_QUEST_TYPES = {
  [1] = true, [62] = true, [81] = true, [85] = true, [88] = true, [89] = true,
}

local function IsQuestEliteOrGroup(q)
  if type(q.questType) == "number" and ELITE_OR_GROUP_QUEST_TYPES[q.questType] then
    return true
  end
  if type(q.questFlags) == "number" and bit.band(q.questFlags, 4) ~= 0 then
    return true
  end
  local activeEntry = activeQuestMap[q.id]
  if activeEntry and type(activeEntry.questTag) == "string" then
    local tagLower = string.lower(activeEntry.questTag)
    if tagLower:find("group") or tagLower:find("elite") or tagLower:find("dungeon") or tagLower:find("raid")
      or tagLower:find("групп") or tagLower:find("элит") or tagLower:find("подземел") or tagLower:find("рейд") then
      return true
    end
  end
  return false
end

local function IsQuestPvP(q)
  if type(q.questType) == "number" and (q.questType == 2 or q.questType == 41) then
    return true
  end
  if type(q.questFlags) == "number" and bit.band(q.questFlags, 2048) ~= 0 then
    return true
  end
  if type(q.zoneOrSort) == "number" and PVP_SORT_OR_ZONE_IDS[q.zoneOrSort] then
    return true
  end
  local activeEntry = activeQuestMap[q.id]
  if activeEntry and type(activeEntry.questTag) == "string" then
    local tagLower = string.lower(activeEntry.questTag)
    if tagLower:find("pvp") or tagLower:find("пвп") or tagLower:find("jcj") then
      return true
    end
  end
  if type(DB.qdb) == "table" and type(DB.qdb.IsPvPQuest) == "function" then
    local ok, res = pcall(DB.qdb.IsPvPQuest, q.id)
    if ok and res then return true end
  end
  return false
end

local function IsQuestSeasonal(q)
  if type(q.specialFlags) == "number" and bit.band(q.specialFlags, 32) ~= 0 then return true end
  if type(q.zoneOrSort) == "number" and (q.zoneOrSort == -22 or q.zoneOrSort <= -364) then return true end
  return false
end

local function IsQuestClassSpecific(q)
  if type(q.requiredClasses) == "number" and q.requiredClasses > 0 then
    return true
  end
  if type(q.zoneOrSort) == "number" and CLASS_QUEST_SORT_IDS[q.zoneOrSort] then
    return true
  end
  return false
end

local function IsQuestProfession(q)
  if type(q.zoneOrSort) == "number" and PROFESSION_QUEST_SORT_IDS[q.zoneOrSort] then
    return true
  end
  local rs = q.requiredSkill
  local skillID = (type(rs) == "table") and rs[1] or rs
  if type(skillID) == "number" and skillID > 0 and PROFESSION_SKILL_NAMES[skillID] then
    return true
  end
  return false
end

local function MatchesQuestTypeSettings(q)
  local isPvp = IsQuestPvP(q)
  local isElite = IsQuestEliteOrGroup(q)
  local isGrey = IsQuestGrey(q.level)
  local isGreen = IsQuestGreen(q.level)
  local isOrange = IsQuestOrange(q.level)
  local isRed = IsQuestRed(q.level)
  local isClass = IsQuestClassSpecific(q)
  local isProfession = IsQuestProfession(q)
  local isSeasonal = IsQuestSeasonal(q)
  local isOther = not isGrey and not isGreen and not isOrange and not isRed
    and not isElite and not isPvp and not isSeasonal and not isClass and not isProfession

  if isPvp and TheFlowDB.showPvpQuests == false then return false end
  if isElite and TheFlowDB.showEliteQuests == false then return false end
  if isGrey and TheFlowDB.showGreyQuests == false then return false end
  if isGreen and TheFlowDB.showGreenQuests == false then return false end
  if isOrange and TheFlowDB.showOrangeQuests == false then return false end
  if isRed and TheFlowDB.showRedQuests == false then return false end
  if isSeasonal and TheFlowDB.showSeasonalQuests == false then return false end
  if isClass and TheFlowDB.showClassQuests == false then return false end
  if isProfession and TheFlowDB.showProfessionQuests == false then return false end
  if isOther and TheFlowDB.showOtherQuests == false then return false end
  return true
end

local function ArePrerequisitesSatisfied(q, allowReturningPreQuests)
  if type(q.parentQuest) == "number" and q.parentQuest > 0 then
    if not IsQuestCompleted(q.parentQuest) and not IsQuestActive(q.parentQuest) then
      return false
    end
  end

  if type(q.preQuestSingle) == "table" and #q.preQuestSingle > 0 then
    local anySatisfied = false
    for _, preID in ipairs(q.preQuestSingle) do
      if IsQuestCompleted(preID) then
        anySatisfied = true
      elseif IsQuestActive(preID) then
        if allowReturningPreQuests and IsQuestReadyToTurnIn(preID) then
          anySatisfied = true
        else
          return false
        end
      end
    end
    if not anySatisfied then
      return false
    end
  end

  if type(q.preQuestGroup) == "table" and #q.preQuestGroup > 0 then
    for _, preID in ipairs(q.preQuestGroup) do
      local done = IsQuestCompleted(preID) or (allowReturningPreQuests and IsQuestReadyToTurnIn(preID))
      if not done then
        return false
      end
    end
  end

  if type(q.nextQuestInChain) == "number" and q.nextQuestInChain > 0 then
    if IsQuestCompleted(q.nextQuestInChain) or IsQuestActive(q.nextQuestInChain) then
      return false
    end
  end

  return true
end

local function IsQuestEligible(q, allowReturningPreQuests)
  local isActive = IsQuestActive(q.id)
  local playerLevel = UnitLevel("player") or 1
  if not isActive then
    if IsQuestCompleted(q.id) then return false end
    if DB:IsQuestFlaggedUnavailableOrSeasonal(q.id, q) then return false end

    if type(q.requiredClasses) == "number" and q.requiredClasses > 0 then
      local bitMask = CLASS_BITS[playerClass] or 0
      if bit.band(q.requiredClasses, bitMask) == 0 then return false end
    end
    if type(q.requiredRaces) == "number" and q.requiredRaces > 0 then
      local factionMask = (playerFaction == "Alliance") and ALLIANCE_RACE_MASK or HORDE_RACE_MASK
      if bit.band(q.requiredRaces, factionMask) == 0 then return false end
    end
  end

  -- Apply settings toggles to quests in ALL states (active, untracked/available, chain)
  if not MatchesQuestTypeSettings(q) then return false end

  if not isActive then
    if not ArePrerequisitesSatisfied(q, allowReturningPreQuests) then
      return false
    end

    if type(q.startedBy) == "table" and type(q.startedBy[1]) == "table" and #q.startedBy[1] > 0 then
      local anyFriendly = false
      for _, npcID in ipairs(q.startedBy[1]) do
        if IsNpcFriendlyToPlayer(npcID) then
          anyFriendly = true
          break
        end
      end
      if not anyFriendly then
        return false
      end
    end

    local effReq = GetEffectiveRequiredLevel(q)
    if effReq > playerLevel then
      return false
    end
    if type(q.level) == "number" and q.level >= 60 and (type(q.reqLevel) ~= "number" or q.reqLevel <= 1) and playerLevel < 55 then
      return false
    end

    if q.requiredSkill then
      local reqSkillID = (type(q.requiredSkill) == "table") and q.requiredSkill[1] or q.requiredSkill
      local reqSkillVal = (type(q.requiredSkill) == "table" and tonumber(q.requiredSkill[2])) or 1
      if type(reqSkillID) == "number" and reqSkillID > 0 then
        if not PlayerHasRequiredProfessionSkill(reqSkillID, reqSkillVal) then
          return false
        end
      end
    end
  end

  if not isActive and type(q.exclusiveTo) == "table" then
    for _, exID in ipairs(q.exclusiveTo) do
      if IsQuestCompleted(exID) or IsQuestActive(exID) then
        return false
      end
    end
  end

  return true
end

local function GetQuestStatus(q, allowReturningPreQuests)
  if IsQuestActive(q.id) then
    if IsQuestFailed(q.id) then
      return "Failed"
    end
    if IsQuestReadyToTurnIn(q.id) then
      return "TurnIn"
    end
    return "InProgress"
  end
  if not ArePrerequisitesSatisfied(q, allowReturningPreQuests) then
    return "ChainLocked"
  end
  return "Available"
end

local function ResolveChainInfo(questID, visited)
  visited = visited or {}
  if visited[questID] then return 1, questID end
  visited[questID] = true

  local q = DB:GetQuest(questID)
  if not q then return 1, questID end

  local parentID = (type(q.preQuestSingle) == "table" and q.preQuestSingle[1])
    or (type(q.preQuestGroup) == "table" and q.preQuestGroup[1])

  if parentID and not IsQuestCompleted(parentID) then
    local depth, rootID = ResolveChainInfo(parentID, visited)
    return depth + 1, rootID
  end

  return 1, questID
end

local function HasSpawnInZone(spawns, areaID, uiMapID)
  if type(spawns) ~= "table" then return false end
  if areaID and areaID > 0 and type(spawns[areaID]) == "table" and #spawns[areaID] > 0 then
    return true
  end
  if uiMapID and uiMapID > 0 and type(spawns[uiMapID]) == "table" and #spawns[uiMapID] > 0 then
    return true
  end
  return false
end

local function GetBestZoneCoordList(spawns, areaID, uiMapID)
  if type(spawns) ~= "table" then return nil end
  if areaID and areaID > 0 and type(spawns[areaID]) == "table" and #spawns[areaID] > 0 then
    return spawns[areaID]
  end
  if uiMapID and uiMapID > 0 and type(spawns[uiMapID]) == "table" and #spawns[uiMapID] > 0 then
    return spawns[uiMapID]
  end
  return nil
end

local function CollectZoneCoords(spawns, areaID, uiMapID, outCoords, maxItems)
  local zoneCoords = GetBestZoneCoordList(spawns, areaID, uiMapID)
  if type(zoneCoords) ~= "table" then return end
  if maxItems and #zoneCoords > maxItems then return end
  for _, coord in ipairs(zoneCoords) do
    if type(coord) == "table" and coord[1] and coord[2] then
      local cx, cy = coord[1], coord[2]
      if cx <= 1.0 and cy <= 1.0 then
        cx = cx * 100
        cy = cy * 100
      end
      outCoords[#outCoords + 1] = { x = cx, y = cy }
    end
  end
end

local function CalcMinDistAndBestCoord(spawns, areaID, uiMapID, px, py, currentBest, currentCoord)
  local zoneCoords = GetBestZoneCoordList(spawns, areaID, uiMapID)
  if type(zoneCoords) ~= "table" then
    return currentBest, currentCoord
  end
  local best = currentBest
  local bestPt = currentCoord
  for _, coord in ipairs(zoneCoords) do
    if type(coord) == "table" and coord[1] and coord[2] then
      local cx, cy = coord[1], coord[2]
      if cx <= 1.0 and cy <= 1.0 then
        cx = cx * 100
        cy = cy * 100
      end
      if not bestPt then
        bestPt = { x = cx, y = cy }
      end
      if px and py then
        local dx = cx - px
        local dy = cy - py
        local d = math.sqrt(dx * dx + dy * dy)
        if d < best then
          best = d
          bestPt = { x = cx, y = cy }
        end
      end
    end
  end
  return best, bestPt
end

local function FormatBlizzardMonsterLine(name, count)
  if type(count) == "number" and count > 0 then
    if type(QUEST_MONSTERS_KILLED) == "string" then
      local ok, formatted = pcall(string.format, QUEST_MONSTERS_KILLED, name, 0, count)
      if ok and formatted then return formatted end
    end
    return string.format("%s: 0/%d", name, count)
  end
  return name
end

local function FormatBlizzardItemLine(name, count)
  if type(count) == "number" and count > 0 then
    if type(QUEST_OBJECTS_FOUND) == "string" then
      local ok, formatted = pcall(string.format, QUEST_OBJECTS_FOUND, name, 0, count)
      if ok and formatted then return formatted end
    end
    return string.format("%s: 0/%d", name, count)
  end
  return name
end

-- Returns up to the mobs that drop the item, preferring in-zone spawns,
-- preserving drop priority / frequency order when available.
local function GetPrimaryDropMobsForItem(itemID, areaID, uiMapID)
  if not itemID then return {} end
  local droppers = DB:GetItemDropNpcs(itemID)
  if type(droppers) ~= "table" or #droppers == 0 then
    return {}
  end

  local inZone, fallback = {}, {}
  local seenName = {}
  for idx, npcEntry in ipairs(droppers) do
    local idVal = type(npcEntry) == "table" and npcEntry[1] or npcEntry
    local dropWeight = (type(npcEntry) == "table" and tonumber(npcEntry[2])) or (1000 - idx)
    local name = DB:GetNpcName(idVal)
    if name and name ~= "" and not name:match("^NPC #%d+$") and not seenName[name] then
      seenName[name] = true
      local spawns = DB:GetNpcSpawns(idVal)
      local entry = { id = idVal, name = name, weight = dropWeight, order = idx }
      if HasSpawnInZone(spawns, areaID or 0, uiMapID) then
        inZone[#inZone + 1] = entry
      else
        fallback[#fallback + 1] = entry
      end
    end
  end

  local list = (#inZone > 0) and inZone or fallback
  table.sort(list, function(a, b)
    if a.weight ~= b.weight then
      return a.weight > b.weight
    end
    return (a.order or 0) < (b.order or 0)
  end)
  return list
end

local function BuildQuestDropSources(q, areaID, uiMapID)
  local out = {}
  local seenItemIDs = {}
  local obj = q and q.objectives
  if type(obj) == "table" and type(obj[3]) == "table" then
    for _, item in ipairs(obj[3]) do
      local itemID = type(item) == "table" and item[1]
      if itemID then
        seenItemIDs[itemID] = true
        local mobs = GetPrimaryDropMobsForItem(itemID, areaID, uiMapID)
        local names, sourceEntries = {}, {}
        for i = 1, math.min(#mobs, 3) do
          names[#names + 1] = mobs[i].name
          sourceEntries[#sourceEntries + 1] = { id = mobs[i].id, name = mobs[i].name }
        end
        if #names > 0 then
          local itemName = (item[2] and item[2] ~= "") and item[2] or DB:GetItemName(itemID)
          out[#out + 1] = {
            item = itemName,
            sources = table.concat(names, ", "),
            sourceEntries = sourceEntries,
          }
        end
      end
    end
  end

  -- Include collectible / transformable source items (e.g., quest 76160)
  local function addSourceItem(itemID)
    if type(itemID) ~= "number" or itemID <= 0 or seenItemIDs[itemID] then return end
    seenItemIDs[itemID] = true
    local itemName = DB:GetItemName(itemID)
    if not itemName or itemName == "" or itemName:match("^Item #%d+$") then return end

    local names, sourceEntries = {}, {}
    local mobs = GetPrimaryDropMobsForItem(itemID, areaID, uiMapID)
    for i = 1, math.min(#mobs, 3) do
      names[#names + 1] = mobs[i].name
      sourceEntries[#sourceEntries + 1] = { id = mobs[i].id, name = mobs[i].name }
    end

    if #names < 3 then
      local objDroppers = DB:GetItemObjectDrops(itemID)
      if type(objDroppers) == "table" then
        for _, objEntry in ipairs(objDroppers) do
          if #names >= 3 then break end
          local objID = type(objEntry) == "table" and objEntry[1] or objEntry
          if objID then
            local objName = DB:GetObjectName(objID)
            if objName and objName ~= "" and not objName:match("^Object #%d+$") then
              names[#names + 1] = objName
              sourceEntries[#sourceEntries + 1] = { id = objID, name = objName }
            end
          end
        end
      end
    end

    out[#out + 1] = {
      item = itemName,
      sources = table.concat(names, ", "),
      sourceEntries = sourceEntries,
      isSourceItem = true,
    }
  end

  if q and type(q.requiredSourceItems) == "table" then
    for _, itemEntry in ipairs(q.requiredSourceItems) do
      local srcID = type(itemEntry) == "table" and itemEntry[1] or itemEntry
      addSourceItem(srcID)
    end
  end

  if q and type(q.sourceItemId) == "number" and q.sourceItemId > 0 then
    addSourceItem(q.sourceItemId)
  end

  return out
end

local function ResolveQuestStarterLabel(q, areaID, uiMapID)
  if not q or type(q.startedBy) ~= "table" then return nil end

  local labels = {}
  local seen = {}
  local function addUnique(lbl)
    if lbl and lbl ~= "" and not seen[lbl] then
      seen[lbl] = true
      labels[#labels + 1] = lbl
    end
  end

  if type(q.startedBy[1]) == "table" and #q.startedBy[1] > 0 then
    local inZone, fallback = {}, {}
    for _, npcID in ipairs(q.startedBy[1]) do
      local name = DB:GetNpcName(npcID)
      if name and name ~= "" and not name:match("^NPC #%d+$") then
        local spawns = DB:GetNpcSpawns(npcID)
        if HasSpawnInZone(spawns, areaID or 0, uiMapID) then
          inZone[#inZone + 1] = name
        else
          fallback[#fallback + 1] = name
        end
      end
    end
    local chosen = (#inZone > 0) and inZone or fallback
    for _, n in ipairs(chosen) do
      addUnique(n)
    end
  end

  if type(q.startedBy[2]) == "table" and #q.startedBy[2] > 0 then
    local inZone, fallback = {}, {}
    for _, objID in ipairs(q.startedBy[2]) do
      local name = DB:GetObjectName(objID)
      if name and name ~= "" and not name:match("^Object #%d+$") then
        local spawns = DB:GetObjectSpawns(objID)
        if HasSpawnInZone(spawns, areaID or 0, uiMapID) then
          inZone[#inZone + 1] = name
        else
          fallback[#fallback + 1] = name
        end
      end
    end
    local chosen = (#inZone > 0) and inZone or fallback
    for _, n in ipairs(chosen) do
      addUnique(n)
    end
  end

  if type(q.startedBy[3]) == "table" and #q.startedBy[3] > 0 then
    for _, itemID in ipairs(q.startedBy[3]) do
      local itemName = DB:GetItemName(itemID)
      local mobs = GetPrimaryDropMobsForItem(itemID, areaID, uiMapID)
      local sourceNames = {}
      for i = 1, math.min(#mobs, 3) do
        sourceNames[#sourceNames + 1] = mobs[i].name
      end
      if #sourceNames > 0 then
        if itemName and itemName ~= "" and not itemName:match("^Item #%d+$") then
          addUnique(string.format("%s\n%s %s", itemName, L.DROPS_FROM, table.concat(sourceNames, ", ")))
        else
          addUnique(string.format("%s %s", L.DROPS_FROM, table.concat(sourceNames, ", ")))
        end
      elseif itemName and itemName ~= "" and not itemName:match("^Item #%d+$") then
        addUnique(itemName)
      end
    end
  end

  if #labels > 0 then
    return table.concat(labels, ", ")
  end
  return nil
end

local function ResolveQuestFinisherLabel(q, areaID, uiMapID)
  if not q or type(q.finishedBy) ~= "table" then return nil end

  local labels = {}
  local seen = {}
  local function addUnique(lbl)
    if lbl and lbl ~= "" and not seen[lbl] then
      seen[lbl] = true
      labels[#labels + 1] = lbl
    end
  end

  if type(q.finishedBy[1]) == "table" and #q.finishedBy[1] > 0 then
    local inZone, fallback = {}, {}
    for _, npcID in ipairs(q.finishedBy[1]) do
      local name = DB:GetNpcName(npcID)
      if name and name ~= "" and not name:match("^NPC #%d+$") then
        local spawns = DB:GetNpcSpawns(npcID)
        if HasSpawnInZone(spawns, areaID or 0, uiMapID) then
          inZone[#inZone + 1] = name
        else
          fallback[#fallback + 1] = name
        end
      end
    end
    local chosen = (#inZone > 0) and inZone or fallback
    for _, n in ipairs(chosen) do
      addUnique(n)
    end
  end

  if type(q.finishedBy[2]) == "table" and #q.finishedBy[2] > 0 then
    local inZone, fallback = {}, {}
    for _, objID in ipairs(q.finishedBy[2]) do
      local name = DB:GetObjectName(objID)
      if name and name ~= "" and not name:match("^Object #%d+$") then
        local spawns = DB:GetObjectSpawns(objID)
        if HasSpawnInZone(spawns, areaID or 0, uiMapID) then
          inZone[#inZone + 1] = name
        else
          fallback[#fallback + 1] = name
        end
      end
    end
    local chosen = (#inZone > 0) and inZone or fallback
    for _, n in ipairs(chosen) do
      addUnique(n)
    end
  end

  if #labels > 0 then
    return table.concat(labels, ", ")
  end
  return nil
end

local function BuildFullObjectivesLines(q)
  local activeEntry = activeQuestMap[q.id]
  if activeEntry and type(activeEntry.liveObjectives) == "table" and #activeEntry.liveObjectives > 0 then
    local lines = {}
    local existingLower = {}
    for _, item in ipairs(activeEntry.liveObjectives) do
      lines[#lines + 1] = {
        text = item.text,
        done = item.done,
      }
      if type(item.text) == "string" then
        existingLower[#existingLower + 1] = string.lower(item.text)
      end
    end
    -- Also include dropped/collected items from QuestieDB obj[3] that are not already listed in live objectives
    local obj = q and q.objectives
    if type(obj) == "table" and type(obj[3]) == "table" then
      for _, it in ipairs(obj[3]) do
        if type(it) == "table" and it[1] then
          local itemID = it[1]
          local label = (it[2] and it[2] ~= "") and it[2] or DB:GetItemName(itemID)
          if label and label ~= "" and not label:match("^Item #%d+$") then
            local labelLower = string.lower(label)
            local alreadyListed = false
            for _, ex in ipairs(existingLower) do
              if ex:find(labelLower, 1, true) then
                alreadyListed = true
                break
              end
            end
            if not alreadyListed then
              local count = tonumber(it[3]) or 0
              lines[#lines + 1] = {
                text = FormatBlizzardItemLine(label, count),
                done = false,
              }
              existingLower[#existingLower + 1] = labelLower
            end
          end
        end
      end
    end
    return lines
  end

  local lines = {}
  local obj = q.objectives
  if type(obj) == "table" then
    if type(obj[1]) == "table" then
      for _, creature in ipairs(obj[1]) do
        if type(creature) == "table" and creature[1] then
          local label = (creature[2] and creature[2] ~= "") and creature[2] or DB:GetNpcName(creature[1])
          local count = tonumber(creature[3]) or 0
          lines[#lines + 1] = { text = FormatBlizzardMonsterLine(label, count), done = false }
        end
      end
    end
    if type(obj[2]) == "table" then
      for _, gameObj in ipairs(obj[2]) do
        if type(gameObj) == "table" and gameObj[1] then
          local label = (gameObj[2] and gameObj[2] ~= "") and gameObj[2] or DB:GetObjectName(gameObj[1])
          local count = tonumber(gameObj[3]) or 0
          lines[#lines + 1] = { text = FormatBlizzardItemLine(label, count), done = false }
        end
      end
    end
    if type(obj[3]) == "table" then
      for _, item in ipairs(obj[3]) do
        if type(item) == "table" and item[1] then
          local label = (item[2] and item[2] ~= "") and item[2] or DB:GetItemName(item[1])
          local count = tonumber(item[3]) or 0
          lines[#lines + 1] = { text = FormatBlizzardItemLine(label, count), done = false }
        end
      end
    end
  end

  if #lines == 0 and type(q.objectivesText) == "table" then
    for _, txt in ipairs(q.objectivesText) do
      if type(txt) == "string" and txt ~= "" then
        lines[#lines + 1] = { text = txt, done = false }
      end
    end
  end

  if #lines == 0 then
    lines[#lines + 1] = { text = L_COMPLETE_OBJ, done = false }
  end

  return lines
end

local function BuildQuestObjectivesList(q, status)
  if status == "TurnIn" or status == "Available" or status == "ChainLocked" then
    return {}
  end
  return BuildFullObjectivesLines(q)
end

local zoneQuestCache = {}

local questMobSetCache = {}
-- Collect area coordinates for unavailable-yet (chain-locked) quests of a chain
local function CollectChainLockedCoords(q, areaID, uiMapID)
  local coords = {}
  if not q then return coords end
  if type(q.startedBy) == "table" then
    for _, npcID in ipairs(q.startedBy[1] or {}) do
      local sp = DB:GetNpcSpawns(npcID)
      if HasSpawnInZone(sp, areaID, uiMapID) then
        CollectZoneCoords(sp, areaID, uiMapID, coords)
      end
    end
  end
  if type(q.objectives) == "table" and type(q.objectives[1]) == "table" then
    for _, creature in ipairs(q.objectives[1]) do
      local npcID = type(creature) == "table" and creature[1]
      if npcID then
        local sp = DB:GetNpcSpawns(npcID)
        if HasSpawnInZone(sp, areaID, uiMapID) then CollectZoneCoords(sp, areaID, uiMapID, coords) end
      end
    end
  end
  return coords
end

local function GetQuestMobSet(q)
  local cached = questMobSetCache[q.id]
  if cached then return cached end
  local set = {}
  local obj = q.objectives
  if type(obj) == "table" then
    if type(obj[1]) == "table" then
      for _, creature in ipairs(obj[1]) do
        if type(creature) == "table" and creature[1] then set[creature[1]] = true end
      end
    end
    if type(obj[3]) == "table" then
      for _, item in ipairs(obj[3]) do
        local itemID = type(item) == "table" and item[1]
        if itemID then
          local droppers = DB:GetItemDropNpcs(itemID)
          if type(droppers) == "table" then
            for _, npcID in ipairs(droppers) do
              local idVal = type(npcID) == "table" and npcID[1] or npcID
              if idVal then set[idVal] = true end
            end
          end
        end
      end
    end
  end
  questMobSetCache[q.id] = set
  return set
end

local laterChainMobsCache = {}
local function GetLaterChainMobs(q)
  local cached = laterChainMobsCache[q.id]
  if cached then return cached end
  local out, seen, steps = {}, { [q.id] = true }, 0
  local nextID = q.nextQuestInChain
  while type(nextID) == "number" and nextID > 0 and not seen[nextID] and steps < 30 do
    seen[nextID] = true
    steps = steps + 1
    local nq = DB:GetQuest(nextID)
    if not nq then break end
    for mobID in pairs(GetQuestMobSet(nq)) do out[mobID] = true end
    nextID = nq.nextQuestInChain
  end
  laterChainMobsCache[q.id] = out
  return out
end

local function CollectUnmetPrereqIDs(q, visited, outIDs, depth)
  visited = visited or {}
  outIDs = outIDs or {}
  depth = depth or 1
  if not q or not q.id or visited[q.id] or depth > 12 then return outIDs end
  visited[q.id] = true

  local candidates = {}
  if type(q.parentQuest) == "number" and q.parentQuest > 0 then
    candidates[#candidates + 1] = q.parentQuest
  end
  if type(q.preQuestSingle) == "table" then
    for _, pid in ipairs(q.preQuestSingle) do
      if type(pid) == "number" and pid > 0 then candidates[#candidates + 1] = pid end
    end
  end
  if type(q.preQuestGroup) == "table" then
    for _, pid in ipairs(q.preQuestGroup) do
      if type(pid) == "number" and pid > 0 then candidates[#candidates + 1] = pid end
    end
  end

  for _, pid in ipairs(candidates) do
    if not IsQuestCompleted(pid) then
      local pq = DB:GetQuest(pid)
      if pq then
        CollectUnmetPrereqIDs(pq, visited, outIDs, depth + 1)
        outIDs[#outIDs + 1] = pid
      end
    end
  end
  return outIDs
end

function Flow:ClearZoneCache()
  wipe(zoneQuestCache)
end

local function BuildGroupKey(members)
  local ids = {}
  for _, qe in ipairs(members) do
    if qe.questID then
      ids[#ids + 1] = tonumber(qe.questID)
    end
  end
  table.sort(ids)
  return "G:" .. table.concat(ids, "_")
end

function Flow:IsCardPassive(cardKey)
  if not cardKey or type(TheFlowDB.inactiveCards) ~= "table" then return false end
  return TheFlowDB.inactiveCards[cardKey] and true or false
end

function Flow:ToggleCardPassive(cardKey)
  if not cardKey then return end
  TheFlowDB.inactiveCards = TheFlowDB.inactiveCards or {}
  if TheFlowDB.inactiveCards[cardKey] then
    TheFlowDB.inactiveCards[cardKey] = nil
  else
    TheFlowDB.inactiveCards[cardKey] = true
  end
  self:Refresh(false, false)
end

function Flow:RebuildIgnoredQuestIndex()
  local ignoredQuestIDs = {}
  for key, record in pairs(TheFlowDB.ignoredCards or {}) do
    local questID = type(key) == "string" and tonumber(key:match("^Q:(%d+)$"))
    if questID then
      ignoredQuestIDs[questID] = true
    end
    local quests = type(record) == "table" and record.orderedQuests
    if type(quests) == "table" then
      for _, q in ipairs(quests) do
        if type(q) == "table" and type(q.questID) == "number" then
          ignoredQuestIDs[q.questID] = true
        end
      end
    end
  end
  self.ignoredQuestIDs = ignoredQuestIDs
end

function Flow:IsQuestIgnored(questID)
  return self.ignoredQuestIDs and self.ignoredQuestIDs[questID] == true or false
end

function Flow:IgnoreQuest(q)
  if not q or not q.questID then return end
  TheFlowDB.ignoredCards = TheFlowDB.ignoredCards or {}
  local key = "Q:" .. tostring(q.questID)
  TheFlowDB.ignoredCards[key] = {
    cardKey = key,
    character = GetCurrentCharacterKey(),
    timestamp = time and time() or 0,
    zoneName = q.zoneName or "",
    orderedQuests = {{
      questID = q.questID,
      name = q.name,
      level = q.level,
      status = q.status,
      starterLabel = q.starterLabel,
      finisherLabel = q.finisherLabel,
      objectives = q.objectives,
      fullObjectives = q.fullObjectives,
      dropSources = q.dropSources,
      uiMapID = q.uiMapID,
      zoneName = q.zoneName,
      isNearbyZone = q.isNearbyZone,
    }},
  }
  self:Refresh(false, false)
end

function Flow:UnignoreQuest(questID)
  if not questID or type(TheFlowDB.ignoredCards) ~= "table" then return end
  for key, record in pairs(TheFlowDB.ignoredCards) do
    if key == "Q:" .. tostring(questID) then
      TheFlowDB.ignoredCards[key] = nil
    end
    if type(record) == "table" and type(record.orderedQuests) == "table" then
      for i = #record.orderedQuests, 1, -1 do
        local ignoredQuest = record.orderedQuests[i]
        if type(ignoredQuest) == "table" and ignoredQuest.questID == questID then
          table.remove(record.orderedQuests, i)
        end
      end
      if #record.orderedQuests == 0 then
        TheFlowDB.ignoredCards[key] = nil
      end
    end
  end
  self:Refresh(false, false)
end

local function FilterIgnoredQuests(card)
  local visibleQuests = {}
  for _, q in ipairs(card.orderedQuests or {}) do
    if not Flow:IsQuestIgnored(q.questID) then
      visibleQuests[#visibleQuests + 1] = q
    end
  end
  if #visibleQuests == 0 then return false end
  card.orderedQuests = visibleQuests
  card.members = visibleQuests
  card.primaryQuest = visibleQuests[1]
  return true
end

function Flow:PersistCustomOrderFromCards(cards)
  if type(cards) ~= "table" then return end
  TheFlowDB.customCardOrder = {}
  for idx, c in ipairs(cards) do
    if c.cardKey then
      TheFlowDB.customCardOrder[c.cardKey] = idx
    end
  end
end

local STATUS_SORT_ORDER = {
  TurnIn = 1,
  Failed = 2,
  InProgress = 3,
  Available = 4,
  ChainLocked = 5,
}

local function SharesAnyKey(setA, setB)
  if not setA or not setB then return false end
  for k in pairs(setA) do
    if setB[k] then
      return true
    end
  end
  return false
end

function Flow:BuildGroupsForTargetZone(targetAreaID, targetUiMapID, targetZoneName, px, py, allIDs, isNearbyZone, hopDistance, zoneTierPriority)
  local function AddItemSourceSpawns(itemID, status, killMobs, mapCoords, dist, bestCoord)
    local found = false
    if type(itemID) ~= "number" or itemID <= 0 then
      return found, dist, bestCoord
    end

    local droppers = DB:GetItemDropNpcs(itemID)
    if type(droppers) == "table" then
      for _, npcEntry in ipairs(droppers) do
        local idVal = type(npcEntry) == "table" and npcEntry[1] or npcEntry
        if idVal then
          killMobs[idVal] = true
          local spawns = DB:GetNpcSpawns(idVal)
          if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
            found = true
            if status == "InProgress" or dist >= 999 then
              dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
            end
            if status == "InProgress" then
              CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
            end
          end
        end
      end
    end

    local objDroppers = DB:GetItemObjectDrops(itemID)
    if type(objDroppers) == "table" then
      for _, objEntry in ipairs(objDroppers) do
        local objID = type(objEntry) == "table" and objEntry[1] or objEntry
        if objID then
          local spawns = DB:GetObjectSpawns(objID)
          if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
            found = true
            if status == "InProgress" or dist >= 999 then
              dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
            end
            if status == "InProgress" then
              CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
            end
          end
        end
      end
    end

    return found, dist, bestCoord
  end

  local function AnalyzeQuestForTargetZone(q, status)
    local killMobs = {}
    local giverAcceptorNpcs = {}
    local mapCoords = {}
    local dist = 999
    local bestCoord = nil
    local zoneMatchesSort = (targetAreaID > 0 and q.zoneOrSort == targetAreaID)
      or (targetUiMapID and q.zoneOrSort == targetUiMapID)
    local hasStarterInZone = false
    local hasObjectiveInZone = false
    local hasFinisherInZone = false
    local obj = q.objectives
    if type(q.startedBy) == "table" then
      if type(q.startedBy[1]) == "table" then
        for _, npcID in ipairs(q.startedBy[1]) do
          giverAcceptorNpcs["N:" .. npcID] = true
          local spawns = DB:GetNpcSpawns(npcID)
          if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
            hasStarterInZone = true
            if status == "Available" or status == "ChainLocked" or status == "Failed" then
              dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
            end
          end
        end
      end
      if type(q.startedBy[2]) == "table" then
        for _, objID in ipairs(q.startedBy[2]) do
          giverAcceptorNpcs["O:" .. objID] = true
          local spawns = DB:GetObjectSpawns(objID)
          if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
            hasStarterInZone = true
            if status == "Available" or status == "ChainLocked" or status == "Failed" then
              dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
            end
          end
        end
      end
      if type(q.startedBy[3]) == "table" then
        for _, itemID in ipairs(q.startedBy[3]) do
          local itemDropMobs = DB:GetItemDropNpcs(itemID)
          if type(itemDropMobs) == "table" then
            for _, npcID in ipairs(itemDropMobs) do
              local idVal = type(npcID) == "table" and npcID[1] or npcID
              killMobs[idVal] = true
              local spawns = DB:GetNpcSpawns(idVal)
              if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
                hasStarterInZone = true
                if status == "Available" or status == "ChainLocked" or status == "Failed" then
                  dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
                  CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
                end
              end
            end
          end
          local itemDropObjs = DB:GetItemObjectDrops(itemID)
          if type(itemDropObjs) == "table" then
            for _, objID in ipairs(itemDropObjs) do
              local spawns = DB:GetObjectSpawns(objID)
              if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
                hasStarterInZone = true
                if status == "Available" or status == "ChainLocked" or status == "Failed" then
                  dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
                  CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
                end
              end
            end
          end
        end
      end
    end

    if type(q.finishedBy) == "table" then
      if type(q.finishedBy[1]) == "table" then
        for _, npcID in ipairs(q.finishedBy[1]) do
          giverAcceptorNpcs["N:" .. npcID] = true
          local spawns = DB:GetNpcSpawns(npcID)
          if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
            hasFinisherInZone = true
            if status == "TurnIn" then
              dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
            end
          end
        end
      end
      if type(q.finishedBy[2]) == "table" then
        for _, objID in ipairs(q.finishedBy[2]) do
          giverAcceptorNpcs["O:" .. objID] = true
          local spawns = DB:GetObjectSpawns(objID)
          if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
            hasFinisherInZone = true
            if status == "TurnIn" then
              dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
            end
          end
        end
      end
    end

    if type(obj) == "table" then
      if type(obj[1]) == "table" then
        for _, creature in ipairs(obj[1]) do
          local npcID = type(creature) == "table" and creature[1]
          if npcID then
            killMobs[npcID] = true
            local spawns = DB:GetNpcSpawns(npcID)
            if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
              hasObjectiveInZone = true
              if status == "InProgress" or dist >= 999 then
                dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              end
              if status == "InProgress" then
                CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
              end
            end
          end
        end
      end

      if type(obj[2]) == "table" then
        for _, gameObj in ipairs(obj[2]) do
          local objID = type(gameObj) == "table" and gameObj[1]
          if objID then
            local spawns = DB:GetObjectSpawns(objID)
            if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
              hasObjectiveInZone = true
              if status == "InProgress" or dist >= 999 then
                dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              end
              if status == "InProgress" then
                CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
              end
            end
          end
        end
      end

      if type(obj[3]) == "table" then
        for _, item in ipairs(obj[3]) do
          local itemID = type(item) == "table" and item[1]
          if itemID then
            local droppers = DB:GetItemDropNpcs(itemID)
            if type(droppers) == "table" then
              for _, npcID in ipairs(droppers) do
                local idVal = type(npcID) == "table" and npcID[1] or npcID
                killMobs[idVal] = true
                local spawns = DB:GetNpcSpawns(idVal)
                if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
                  hasObjectiveInZone = true
                  if status == "InProgress" or dist >= 999 then
                    dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
                  end
                  if status == "InProgress" then
                    CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
                  end
                end
              end
            end
            local objDroppers = DB:GetItemObjectDrops(itemID)
            if type(objDroppers) == "table" then
              for _, objID in ipairs(objDroppers) do
                local spawns = DB:GetObjectSpawns(objID)
                if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
                  hasObjectiveInZone = true
                  if status == "InProgress" or dist >= 999 then
                    dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
                  end
                  if status == "InProgress" then
                    CollectZoneCoords(spawns, targetAreaID, targetUiMapID, mapCoords)
                  end
                end
              end
            end
          end
        end
      end
    end

    -- Collectible / transformable source items (e.g., quest 76160)
    if type(q.requiredSourceItems) == "table" then
      for _, itemEntry in ipairs(q.requiredSourceItems) do
        local srcID = type(itemEntry) == "table" and itemEntry[1] or itemEntry
        local found, nd, nb = AddItemSourceSpawns(srcID, status, killMobs, mapCoords, dist, bestCoord)
        if found then hasObjectiveInZone = true end
        dist, bestCoord = nd, nb
      end
    end

    if type(q.sourceItemId) == "number" and q.sourceItemId > 0 then
      local found, nd, nb = AddItemSourceSpawns(q.sourceItemId, status, killMobs, mapCoords, dist, bestCoord)
      if found then hasObjectiveInZone = true end
      dist, bestCoord = nd, nb
    end

    -- Extra objectives (explicit coordinates)
    if type(q.extraObjectives) == "table" then
      for _, extra in ipairs(q.extraObjectives) do
        if type(extra) == "table" and type(extra[1]) == "table" then
          for zoneID, coords in pairs(extra[1]) do
            if (zoneID == targetAreaID or zoneID == targetUiMapID) and type(coords) == "table" then
              hasObjectiveInZone = true
              local fakeSpawns = { [zoneID] = coords }
              if status == "InProgress" or dist >= 999 then
                dist, bestCoord = CalcMinDistAndBestCoord(fakeSpawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              end
              if status == "InProgress" then
                CollectZoneCoords(fakeSpawns, targetAreaID, targetUiMapID, mapCoords)
              end
            end
          end
        end
      end
    end

    local hasNoCoords = (#mapCoords == 0 and bestCoord == nil and dist >= 999)
    local isNoCoordZoneMatch = hasNoCoords and zoneMatchesSort

    local relevantHere = false
    if status == "Available" then
      relevantHere = hasStarterInZone or isNoCoordZoneMatch
    elseif status == "InProgress" or status == "Failed" then
      relevantHere = hasObjectiveInZone or hasStarterInZone or (zoneMatchesSort and dist < 999) or isNoCoordZoneMatch
    elseif status == "TurnIn" then
      relevantHere = hasFinisherInZone or hasObjectiveInZone or isNoCoordZoneMatch
    elseif status == "ChainLocked" then
      relevantHere = false
    end

    if not relevantHere then
      return false, killMobs, giverAcceptorNpcs, 999, mapCoords, nil
    end

    if dist >= 999 then dist = 100 end
    return true, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord
  end

  local function IsQuestRelevantForTargetZone(q)
    local status = GetQuestStatus(q, true)
    if status == "ChainLocked" then
      status = "Available"
    end
    return AnalyzeQuestForTargetZone(q, status)
  end

  local cacheKey = tostring(targetAreaID or 0) .. ":" .. tostring(targetUiMapID or 0)
  local cachedCandidateIDs = zoneQuestCache[cacheKey]

  if not cachedCandidateIDs or #cachedCandidateIDs == 0 then
    cachedCandidateIDs = {}
    for _, questID in ipairs(allIDs) do
      local q = DB:GetQuest(questID)
      if q then
        local zoneMatch = (targetAreaID > 0 and q.zoneOrSort == targetAreaID)
          or (targetUiMapID and q.zoneOrSort == targetUiMapID)
        if not zoneMatch then
          local okA = AnalyzeQuestForTargetZone(q, "Available")
          local okB = AnalyzeQuestForTargetZone(q, "InProgress")
          local okC = AnalyzeQuestForTargetZone(q, "TurnIn")
          zoneMatch = okA or okB or okC
        end
        if zoneMatch then
          cachedCandidateIDs[#cachedCandidateIDs + 1] = questID
        end
      end
    end
    if #allIDs > 0 and #cachedCandidateIDs > 0 then
      zoneQuestCache[cacheKey] = cachedCandidateIDs
    end
  end

  local candidateIDs, seenCandidateIDs = {}, {}
  for _, questID in ipairs(cachedCandidateIDs) do
    candidateIDs[#candidateIDs + 1] = questID
    seenCandidateIDs[questID] = true
  end
  for questID in pairs(activeQuestMap) do
    if not seenCandidateIDs[questID] then
      candidateIDs[#candidateIDs + 1] = questID
      seenCandidateIDs[questID] = true
    end
  end

  local eligibleList = {}
  local eligibleByID = {}
  local finisherNpcToReturnQuests = {}

  local function RegisterQuestEntry(q, status, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord)
    local chainStep, chainRootID = ResolveChainInfo(q.id)

    if status == "TurnIn" and type(q.finishedBy) == "table" and type(q.finishedBy[1]) == "table" then
      for _, npcID in ipairs(q.finishedBy[1]) do
        finisherNpcToReturnQuests[npcID] = finisherNpcToReturnQuests[npcID] or {}
        finisherNpcToReturnQuests[npcID][#finisherNpcToReturnQuests[npcID] + 1] = q.id
      end
    end

    local giverKeys, takerKeys = {}, {}
    if type(q.startedBy) == "table" then
      for _, id in ipairs(q.startedBy[1] or {}) do giverKeys["N:" .. id] = true end
      for _, id in ipairs(q.startedBy[2] or {}) do giverKeys["O:" .. id] = true end
    end
    if type(q.finishedBy) == "table" then
      for _, id in ipairs(q.finishedBy[1] or {}) do takerKeys["N:" .. id] = true end
      for _, id in ipairs(q.finishedBy[2] or {}) do takerKeys["O:" .. id] = true end
    end

    local entry = {
      giverKeys = giverKeys,
      takerKeys = takerKeys,
      questID = q.id,
      questData = q,
      name = q.name,
      level = q.level,
      status = status,
      killMobs = killMobs,
      laterChainMobs = GetLaterChainMobs(q),
      chainMobs = (function()
        local set = {}
        for id in pairs(killMobs) do set[id] = true end
        for id in pairs(GetLaterChainMobs(q)) do set[id] = true end
        return set
      end)(),
      giverAcceptorNpcs = giverAcceptorNpcs,
      starterLabel = ResolveQuestStarterLabel(q, targetAreaID, targetUiMapID),
      finisherLabel = ResolveQuestFinisherLabel(q, targetAreaID, targetUiMapID),
      objectives = BuildQuestObjectivesList(q, status),
      dropSources = BuildQuestDropSources(q, targetAreaID, targetUiMapID),
      fullObjectives = BuildFullObjectivesLines(q),
      dist = dist,
      bestCoord = bestCoord or (mapCoords and mapCoords[1]),
      chainStep = chainStep,
      chainRootID = chainRootID,
      uiMapID = targetUiMapID,
      zoneName = targetZoneName,
      isNearbyZone = isNearbyZone and true or false,
      hopDistance = hopDistance or 0,
      zoneTierPriority = zoneTierPriority or 1,
      mapCoords = mapCoords or {},
    }
    eligibleByID[q.id] = entry
    eligibleList[#eligibleList + 1] = entry
  end

  for _, questID in ipairs(candidateIDs) do
    local q = DB:GetQuest(questID)
    if q and IsQuestEligible(q, false) then
      local status = GetQuestStatus(q, false)
      if status ~= "ChainLocked" then
        local relevantHere, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord = AnalyzeQuestForTargetZone(q, status)
        if relevantHere then
          RegisterQuestEntry(q, status, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord)
        end
      end
    end
  end

  if next(finisherNpcToReturnQuests) ~= nil then
    local questsByStarterNpc = DB:GetQuestIDsByStarterNpc()
    local relatedQuestIDs, seenRelatedQuestIDs = {}, {}
    for npcID in pairs(finisherNpcToReturnQuests) do
      for _, questID in ipairs(questsByStarterNpc[npcID] or {}) do
        if not seenRelatedQuestIDs[questID] then
          seenRelatedQuestIDs[questID] = true
          relatedQuestIDs[#relatedQuestIDs + 1] = questID
        end
      end
    end
    for _, questID in ipairs(relatedQuestIDs) do
      if not eligibleByID[questID] then
        local q = DB:GetQuest(questID)
        if q and IsQuestEligible(q, true) then
          local status = GetQuestStatus(q, true)
          if status == "Available" then
            local relevantHere, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord = AnalyzeQuestForTargetZone(q, status)
            if relevantHere then
              RegisterQuestEntry(q, status, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord)
            end
          end
        end
      end
    end
  end

  local n = #eligibleList
  local groups = {}
  local assigned = {}

  local function CreateGroupFromIndices(indices, prio, categoryTag)
    local members = {}
    local minDist = 999
    local routePoint = nil
    for _, idx in ipairs(indices) do
      local qEntry = eligibleList[idx]
      members[#members + 1] = qEntry
      if qEntry.dist < minDist then
        minDist = qEntry.dist
        if qEntry.bestCoord then
          routePoint = qEntry.bestCoord
        end
      elseif not routePoint and qEntry.bestCoord then
        routePoint = qEntry.bestCoord
      end
    end

    if categoryTag == "M" then
      local addedQuestIDs = {}
      for _, m in ipairs(members) do
        addedQuestIDs[m.questID] = true
      end

      local function MakeStepEntry(sq, isPrereq, stepIdx, rootID)
        if not MatchesQuestTypeSettings(sq) or not IsQuestRelevantForTargetZone(sq) then return nil end
        local st = GetQuestStatus(sq, true)
        if not IsQuestActive(sq.id) and not ArePrerequisitesSatisfied(sq, true) then
          st = "ChainLocked"
        end
        local sKillMobs = GetQuestMobSet(sq)
        local lockedCoords = {}
        if st == "ChainLocked" then
          lockedCoords = CollectChainLockedCoords(sq, targetAreaID, targetUiMapID)
        end
        return {
          questID = sq.id,
          questData = sq,
          name = sq.name,
          level = sq.level,
          status = st,
          isChainPreview = (st == "ChainLocked"),
          isPrereqStep = isPrereq and true or false,
          killMobs = sKillMobs,
          giverKeys = {},
          takerKeys = {},
          chainMobs = sKillMobs,
          laterChainMobs = GetLaterChainMobs(sq),
          starterLabel = ResolveQuestStarterLabel(sq, targetAreaID, targetUiMapID),
          finisherLabel = ResolveQuestFinisherLabel(sq, targetAreaID, targetUiMapID),
          objectives = BuildQuestObjectivesList(sq, st),
          fullObjectives = BuildFullObjectivesLines(sq),
          dropSources = BuildQuestDropSources(sq, targetAreaID, targetUiMapID),
          dist = 999,
          chainStep = stepIdx or 1,
          chainRootID = rootID or sq.id,
          uiMapID = targetUiMapID,
          zoneName = targetZoneName,
          isNearbyZone = isNearbyZone and true or false,
          hopDistance = hopDistance or 0,
          zoneTierPriority = zoneTierPriority or 1,
          mapCoords = {},
          chainLockedCoords = lockedCoords,
        }
      end

      local expandedMembers = {}
      local groupSharedMobs = {}
      for i = 1, #members do
        for j = 1, #members do
          if i ~= j and SharesAnyKey(members[i].chainMobs, members[j].chainMobs) then
            for mobID in pairs(members[i].chainMobs) do
              if members[j].chainMobs[mobID] then
                groupSharedMobs[mobID] = true
              end
            end
          end
        end
      end

      for _, m in ipairs(members) do
        local qd = m.questData
        local hasChain = qd and (type(qd.nextQuestInChain) == "number" and qd.nextQuestInChain > 0)
        local prereqIDs = CollectUnmetPrereqIDs(qd, nil, nil, 1)

        if #prereqIDs > 0 then
          for pIdx, pid in ipairs(prereqIDs) do
            if not IsQuestCompleted(pid) and not addedQuestIDs[pid] then
              local pq = eligibleByID[pid]
              if not pq then
                local pqData = DB:GetQuest(pid)
                if pqData then
                  pq = MakeStepEntry(pqData, true, pIdx, prereqIDs[1])
                end
              else
                pq.isPrereqStep = true
              end
              if pq then
                addedQuestIDs[pid] = true
                pq.leadsToSharedMob = true
                expandedMembers[#expandedMembers + 1] = pq
              end
            end
          end
        end

        local chainSteps = {}
        if hasChain then
          local seenChain = { [m.questID] = true }
          local nextID = qd.nextQuestInChain
          local steps = 0
          while type(nextID) == "number" and nextID > 0 and not seenChain[nextID] and steps < 30 do
            seenChain[nextID] = true
            steps = steps + 1
            local nq = DB:GetQuest(nextID)
            if not nq then break end
            if not IsQuestCompleted(nq.id) then
              local canAdd = (eligibleByID[nq.id] ~= nil) or IsQuestEligible(nq, true) or (not ArePrerequisitesSatisfied(nq, true))
              if canAdd and MatchesQuestTypeSettings(nq) and IsQuestRelevantForTargetZone(nq) then
                chainSteps[#chainSteps + 1] = { quest = nq, step = (m.chainStep or 1) + steps }
              end
              local stepMobs = GetQuestMobSet(nq)
              local sharesHere = SharesAnyKey(stepMobs, groupSharedMobs)
              if not sharesHere then
                for _, otherM in ipairs(members) do
                  if otherM ~= m and SharesAnyKey(stepMobs, otherM.chainMobs) then
                    sharesHere = true
                    break
                  end
                end
              end
              if sharesHere then
                m.leadsToSharedMob = true
                for _, cs in ipairs(chainSteps) do
                  cs.leadsToSharedMob = true
                end
                break
              end
            end
            nextID = nq.nextQuestInChain
          end
        end

        local directShared = false
        for _, otherM in ipairs(members) do
          if otherM ~= m and SharesAnyKey(m.killMobs, otherM.killMobs) then
            directShared = true
            break
          end
        end
        m.viaChain = (not directShared) and next(m.laterChainMobs) ~= nil
        if directShared or #chainSteps > 0 or #prereqIDs > 0 then
          m.leadsToSharedMob = m.leadsToSharedMob or directShared or (#chainSteps > 0)
        end

        expandedMembers[#expandedMembers + 1] = m

        for _, cs in ipairs(chainSteps) do
          local cqid = cs.quest.id
          if not addedQuestIDs[cqid] then
            local entryToAdd = eligibleByID[cqid]
            if not entryToAdd then
              entryToAdd = MakeStepEntry(cs.quest, false, cs.step, m.chainRootID)
            end
            if entryToAdd then
              entryToAdd.leadsToSharedMob = cs.leadsToSharedMob or m.leadsToSharedMob
              addedQuestIDs[cqid] = true
              expandedMembers[#expandedMembers + 1] = entryToAdd
            end
          end
        end
      end

      members = expandedMembers

      table.sort(members, function(a, bq)
        local aLead = (a.leadsToSharedMob or a.isPrereqStep or a.viaChain) and true or false
        local bLead = (bq.leadsToSharedMob or bq.isPrereqStep or bq.viaChain) and true or false
        if aLead ~= bLead then
          return aLead
        end
        if (a.isPrereqStep and true or false) ~= (bq.isPrereqStep and true or false) then
          return a.isPrereqStep and true or false
        end
        if a.chainRootID == bq.chainRootID and (a.chainStep or 1) ~= (bq.chainStep or 1) then
          return (a.chainStep or 1) < (bq.chainStep or 1)
        end
        local oa = STATUS_SORT_ORDER[a.status] or 9
        local ob = STATUS_SORT_ORDER[bq.status] or 9
        if oa ~= ob then return oa < ob end
        if math.abs(a.dist - bq.dist) > 0.05 then
          return a.dist < bq.dist
        end
        return (a.level or 0) < (bq.level or 0)
      end)
    else
      table.sort(members, function(a, bq)
        local oa = STATUS_SORT_ORDER[a.status] or 9
        local ob = STATUS_SORT_ORDER[bq.status] or 9
        if oa ~= ob then return oa < ob end
        if math.abs(a.dist - bq.dist) > 0.05 then
          return a.dist < bq.dist
        end
        if a.chainRootID == bq.chainRootID then return a.chainStep < bq.chainStep end
        return a.level < bq.level
      end)
    end

    local mobCounts = {}
    for _, m in ipairs(members) do
      for mobID in pairs(m.killMobs or {}) do
        mobCounts[mobID] = (mobCounts[mobID] or 0) + 1
      end
    end
    local sharedMobIDs = {}
    for mobID, cnt in pairs(mobCounts) do
      if cnt >= 2 then
        sharedMobIDs[mobID] = true
      end
    end

    local primaryQuest = members[1]
    if not routePoint and primaryQuest and primaryQuest.bestCoord then
      routePoint = primaryQuest.bestCoord
    end
    local cardKey = categoryTag .. ":" .. BuildGroupKey(members)
    groups[#groups + 1] = {
      members = members,
      orderedQuests = members,
      primaryQuest = primaryQuest,
      minDist = minDist,
      routePoint = routePoint,
      uiMapID = targetUiMapID,
      zoneName = targetZoneName,
      isNearbyZone = isNearbyZone and true or false,
      hopDistance = hopDistance or 0,
      zoneTierPriority = zoneTierPriority or 1,
      groupPriority = prio,
      categoryTag = categoryTag,
      cardKey = cardKey,
      sharedMobIDs = (#members >= 2 and next(sharedMobIDs) ~= nil) and sharedMobIDs or nil,
      isUserPassive = self:IsCardPassive(cardKey),
    }
  end

  local function ExtractCaseComponents(edgeCheckFn, prio, tag)
    local p = {}
    for i = 1, n do p[i] = i end
    local function f(x)
      while p[x] ~= x do
        p[x] = p[p[x]]
        x = p[x]
      end
      return x
    end
    for i = 1, n do
      if not assigned[i] then
        for j = i + 1, n do
          if not assigned[j] and edgeCheckFn(eligibleList[i], eligibleList[j]) then
            local ra, rb = f(i), f(j)
            if ra ~= rb then p[rb] = ra end
          end
        end
      end
    end
    local compMap, compOrder = {}, {}
    for i = 1, n do
      if not assigned[i] then
        local r = f(i)
        if not compMap[r] then
          compMap[r] = {}
          compOrder[#compOrder + 1] = r
        end
        compMap[r][#compMap[r] + 1] = i
      end
    end
    for _, r in ipairs(compOrder) do
      local idxs = compMap[r]
      if #idxs >= 2 then
        CreateGroupFromIndices(idxs, prio, tag)
        for _, idx in ipairs(idxs) do
          assigned[idx] = true
        end
      end
    end
  end

  local function IsGiverSide(e)
    return e.status == "Available" or e.status == "TurnIn"
  end
  local function IsPrereqLink(t, aq)
    if t.status ~= "TurnIn" or aq.status ~= "Available" then return false end
    if not SharesAnyKey(t.takerKeys, aq.giverKeys) then return false end
    local d = aq.questData
    if d.parentQuest == t.questID then return true end
    for _, list in ipairs({ d.preQuestSingle, d.preQuestGroup }) do
      if type(list) == "table" then
        for _, id in ipairs(list) do
          if id == t.questID then return true end
        end
      end
    end
    return false
  end

  local function GetGiverTakerKeys(e)
    if e.status == "TurnIn" then
      return e.takerKeys
    elseif e.status == "Available" then
      return e.giverKeys
    end
    return nil
  end
  ExtractCaseComponents(function(qi, qj)
    if not (IsGiverSide(qi) and IsGiverSide(qj)) then return false end
    return SharesAnyKey(GetGiverTakerKeys(qi), GetGiverTakerKeys(qj)) or IsPrereqLink(qi, qj) or IsPrereqLink(qj, qi)
  end, 4, "G")

  ExtractCaseComponents(function(qi, qj)
    return SharesAnyKey(qi.chainMobs, qj.chainMobs)
  end, 3, "M")

  for i = 1, n do
    if not assigned[i] then
      CreateGroupFromIndices({ i }, 0, "S")
    end
  end

  return groups, #candidateIDs
end

local function MapPosToWorld(uiMapID, x, y)
  if not (uiMapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
    return nil
  end
  local ok, continentID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(x / 100, y / 100))
  if ok and continentID and worldPos and worldPos.GetXY then
    local wx, wy = worldPos:GetXY()
    return continentID, wx, wy
  end
  return nil
end

local PROXIMITY_MAP_RADIUS = 12.0
local PROXIMITY_WORLD_YARDS = 160.0

local function IsPointWithinProximity(uiMapID, tx, ty, px, py, pCont, pwx, pwy)
  if not tx or not ty then return false end
  if pCont and pwx and pwy and uiMapID then
    local gCont, gx, gy = MapPosToWorld(uiMapID, tx, ty)
    if pCont == gCont and gx and gy then
      local wDist = math.sqrt((gx - pwx) ^ 2 + (gy - pwy) ^ 2)
      return wDist <= PROXIMITY_WORLD_YARDS
    end
  end
  if px and py then
    local dx = tx - px
    local dy = ty - py
    if math.sqrt(dx * dx + dy * dy) <= PROXIMITY_MAP_RADIUS then
      return true
    end
  end
  return false
end

local function IsCardWithinProximity(card, px, py, pCont, pwx, pwy)
  if not card then return false end
  if card.routePoint and IsPointWithinProximity(card.uiMapID, card.routePoint.x, card.routePoint.y, px, py, pCont, pwx, pwy) then
    return true
  end
  if not (pCont and pwx and pwy) and px and py and type(card.minDist) == "number" and card.minDist <= PROXIMITY_MAP_RADIUS then
    return true
  end
  if type(card.orderedQuests) == "table" then
    for _, q in ipairs(card.orderedQuests) do
      local qMapID = q.uiMapID or card.uiMapID
      if q.bestCoord and IsPointWithinProximity(qMapID, q.bestCoord.x, q.bestCoord.y, px, py, pCont, pwx, pwy) then
        return true
      end
      if type(q.mapCoords) == "table" and #q.mapCoords > 0 then
        local sumX, sumY, cnt = 0, 0, 0
        for _, pt in ipairs(q.mapCoords) do
          if pt and pt.x and pt.y then
            if IsPointWithinProximity(qMapID, pt.x, pt.y, px, py, pCont, pwx, pwy) then
              return true
            end
            sumX = sumX + pt.x
            sumY = sumY + pt.y
            cnt = cnt + 1
          end
        end
        if cnt > 0 then
          local centerX = sumX / cnt
          local centerY = sumY / cnt
          if IsPointWithinProximity(qMapID, centerX, centerY, px, py, pCont, pwx, pwy) then
            return true
          end
        end
      end
    end
  end
  return false
end

function Flow:BuildQuestCards()
  if not DB.mode and not DB:Init() then
    return {}, "QuestieDB not loaded", 0, 0, false
  end

  self:RebuildIgnoredQuestIndex()
  RebuildActiveQuestMap()

  local rawUiMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local zHierarchy = DB:ResolveZoneHierarchy(rawUiMapID)
  local selectedAreaID = tonumber(TheFlowDB.selectedZoneAreaID)
  local selectedZone = selectedAreaID and selectedAreaID > 0
  if selectedZone then
    local selectedUiMapID = DB:GetUiMapID(selectedAreaID)
    local currentAreaID = zHierarchy.primaryAreaID
    if zHierarchy.parentAreaID and zHierarchy.parentAreaID == selectedAreaID then
      currentAreaID = zHierarchy.parentAreaID
      selectedUiMapID = zHierarchy.parentUiMapID or selectedUiMapID
    end
    zHierarchy = {
      primaryAreaID = selectedAreaID,
      primaryUiMapID = selectedUiMapID,
      primaryZoneName = DB:GetZoneDisplayName(selectedAreaID, selectedUiMapID),
      displayZoneName = DB:GetZoneDisplayName(selectedAreaID, selectedUiMapID),
      isSubzoneOrCapital = false,
    }
    if currentAreaID ~= selectedAreaID then
      rawUiMapID = nil
    end
  end

  local pos = (rawUiMapID and zHierarchy.primaryUiMapID and C_Map.GetPlayerMapPosition)
    and C_Map.GetPlayerMapPosition(zHierarchy.primaryUiMapID, "player")
  local px = pos and (pos.x * 100)
  local py = pos and (pos.y * 100)

  local allIDs = DB:GetAllQuestIDs()
  local cards = {}
  local candCount = 0

  local primaryGroups, pCand = self:BuildGroupsForTargetZone(
    zHierarchy.primaryAreaID,
    zHierarchy.primaryUiMapID,
    zHierarchy.primaryZoneName,
    px, py, allIDs, false, 0, 1
  )
  candCount = candCount + (pCand or 0)
  for _, g in ipairs(primaryGroups) do
    if FilterIgnoredQuests(g) then
      cards[#cards + 1] = g
    end
  end

  if zHierarchy.isSubzoneOrCapital and zHierarchy.parentAreaID and zHierarchy.parentAreaID > 0
    and zHierarchy.parentAreaID ~= zHierarchy.primaryAreaID then
    local parentPos = (zHierarchy.parentUiMapID and C_Map.GetPlayerMapPosition) and C_Map.GetPlayerMapPosition(zHierarchy.parentUiMapID, "player")
    local ppx = parentPos and (parentPos.x * 100)
    local ppy = parentPos and (parentPos.y * 100)
    local parentGroups, parCand = self:BuildGroupsForTargetZone(
      zHierarchy.parentAreaID,
      zHierarchy.parentUiMapID,
      zHierarchy.parentZoneName,
      ppx, ppy, allIDs, false, 0, 2
    )
    candCount = candCount + (parCand or 0)
    local seenQuestIDs = {}
    for _, existingGroup in ipairs(cards) do
      for _, qEntry in ipairs(existingGroup.orderedQuests) do
        seenQuestIDs[qEntry.questID] = true
      end
    end
    for _, g in ipairs(parentGroups) do
      local filtered = {}
      for _, qEntry in ipairs(g.orderedQuests) do
        if not self:IsQuestIgnored(qEntry.questID) and not seenQuestIDs[qEntry.questID] then
          seenQuestIDs[qEntry.questID] = true
          filtered[#filtered + 1] = qEntry
        end
      end
      if #filtered > 0 then
        g.orderedQuests = filtered
        g.members = filtered
        g.primaryQuest = filtered[1]
        g.cardKey = BuildGroupKey(filtered)
        g.isUserPassive = self:IsCardPassive(g.cardKey)
        cards[#cards + 1] = g
      end
    end
  end

  local showingNearbyFallback = false
  local headerZoneLabel = zHierarchy.displayZoneName
  local fallbackRootAreaID = zHierarchy.parentAreaID or zHierarchy.primaryAreaID

  if not selectedZone and #cards == 0 and fallbackRootAreaID and fallbackRootAreaID > 0 then
    local nearestZones = DB:GetNearestZoneHops(fallbackRootAreaID, 3)
    local nearbyCollected = {}
    local bestHop = nil
    local fallbackZoneNames = {}
    local seenFallbackName = {}

    for _, nz in ipairs(nearestZones) do
      if bestHop and nz.hop > bestHop and #nearbyCollected > 0 then
        break
      end
      local nName = DB:GetZoneDisplayName(nz.areaID, nz.uiMapID)
      local nCards, nCand = self:BuildGroupsForTargetZone(
        nz.areaID, nz.uiMapID, nName, nil, nil, allIDs, true, nz.hop, 3
      )
      candCount = candCount + (nCand or 0)
      if #nCards > 0 then
        bestHop = nz.hop
        if not seenFallbackName[nName] then
          seenFallbackName[nName] = true
          fallbackZoneNames[#fallbackZoneNames + 1] = nName
        end
        for _, c in ipairs(nCards) do
          if FilterIgnoredQuests(c) then
            nearbyCollected[#nearbyCollected + 1] = c
          end
        end
      end
    end

    if #nearbyCollected > 0 then
      cards = nearbyCollected
      showingNearbyFallback = true
      if #fallbackZoneNames == 1 then
        headerZoneLabel = string.format("%s -> %s", zHierarchy.displayZoneName, fallbackZoneNames[1])
      else
        headerZoneLabel = string.format("%s -> %s", zHierarchy.displayZoneName, table.concat(fallbackZoneNames, ", "))
      end
    end
  end

  local customOrder = type(TheFlowDB.customCardOrder) == "table" and TheFlowDB.customCardOrder or {}

  local pCont, pwx, pwy = MapPosToWorld(zHierarchy.primaryUiMapID, px, py)
  for _, c in ipairs(cards) do
    local rp = c.routePoint
    local gCont, gx, gy = MapPosToWorld(c.uiMapID, rp and rp.x, rp and rp.y)
    if pCont and gCont then
      if pCont == gCont then
        c.worldDist = math.sqrt((gx - pwx) ^ 2 + (gy - pwy) ^ 2)
      else
        c.worldDist = 1e8
      end
    end
    c.sortDist = c.worldDist or (1e9 + (c.zoneTierPriority or 1) * 1e6 + (c.minDist or 999))
    c.inProximity = IsCardWithinProximity(c, px, py, pCont, pwx, pwy)
  end

  table.sort(cards, function(a, b)
    if a.isUserPassive ~= b.isUserPassive then
      return not a.isUserPassive
    end
    if (a.hopDistance or 0) ~= (b.hopDistance or 0) then
      return (a.hopDistance or 0) < (b.hopDistance or 0)
    end
    local ca = customOrder[a.cardKey]
    local cb = customOrder[b.cardKey]
    if ca and cb and ca ~= cb then
      return ca < cb
    end
    if math.abs(a.sortDist - b.sortDist) > 0.05 then
      return a.sortDist < b.sortDist
    end
    if (a.groupPriority or 0) ~= (b.groupPriority or 0) then
      return (a.groupPriority or 0) > (b.groupPriority or 0)
    end
    return a.primaryQuest.name < b.primaryQuest.name
  end)

  local foundActive = false
  for _, card in ipairs(cards) do
    if not card.isUserPassive then
      if not foundActive or card.inProximity then
        foundActive = true
        card.isActive = true
        card.isPassive = false
      else
        card.isActive = false
        card.isPassive = true
      end
    else
      card.isActive = false
      card.isPassive = true
    end
  end

  local activeCards = {}
  local passiveCards = {}
  for _, card in ipairs(cards) do
    if card.isActive then
      activeCards[#activeCards + 1] = card
    else
      passiveCards[#passiveCards + 1] = card
    end
  end
  wipe(cards)
  for _, card in ipairs(activeCards) do
    cards[#cards + 1] = card
  end
  for _, card in ipairs(passiveCards) do
    cards[#cards + 1] = card
  end

  return cards, headerZoneLabel, #allIDs, candCount, showingNearbyFallback
end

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
  return type(rank) == "number" and rank >= 1 and rank <= 4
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
  return (rank == 2 or rank == 4) and "|cffcbd5e1" or "|cffffd100"
end

local function GetEliteRankColorRGB(rank)
  if rank == 2 or rank == 4 then
    return 0.80, 0.84, 0.90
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
  return badge
end

local function UpdatePortraitLevelBadge(badge, info, rank)
  if not badge then return end
  local r, g, b = GetEliteRankColorRGB(rank)
  local lvlText = FormatNpcLevelText(info, rank)
  badge.text:SetText(lvlText)
  badge.text:SetTextColor(r, g, b, 1)
  badge.border:SetColorTexture(r, g, b, 0.95)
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

  card:ClearAllPoints()
  card:SetPoint("TOPLEFT", marker, "TOPRIGHT", 8, 8)
  card:Show()
end

local function HideEliteMobPinTooltip()
  if eliteMobTooltipCard then
    eliteMobTooltipCard:Hide()
  end
end

function Flow:UpdateEliteMobMarkers()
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
                      marker.tex:SetVertexColor(0.5, 0.5, 0.5, 1)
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
      if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.SetMapID and q and q.uiMapID then
        pcall(WorldMapFrame.SetMapID, WorldMapFrame, q.uiMapID)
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

  local zoneLabel = self:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  zoneLabel:SetPoint("LEFT", self, "TOPLEFT", 10, -21)
  zoneLabel:SetText(L.ZONE_LABEL)

  local zoneDropdown = CreateFrame("Frame", "TheFlowZoneDropdown", self, "UIDropDownMenuTemplate")
  zoneDropdown:SetPoint("LEFT", zoneLabel, "RIGHT", 4, 0)
  UIDropDownMenu_SetWidth(zoneDropdown, 130)
  UIDropDownMenu_SetText(zoneDropdown, L_LOADING_DB)
  self.zoneDropdown = zoneDropdown
  UIDropDownMenu_Initialize(zoneDropdown, function(_, level)
    if level ~= 1 then return end
    local info = UIDropDownMenu_CreateInfo()
    info.text = L.CURRENT_ZONE
    info.checked = (tonumber(TheFlowDB.selectedZoneAreaID) or 0) <= 0
    info.func = function()
      TheFlowDB.selectedZoneAreaID = 0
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
  actionBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
    if not Flow.showingIgnoredView and not TheFlowDB.hideFutureSteps then
      GameTooltip:AddLine(L_DRAG_CARD)
    end
    if not Flow.showingIgnoredView then
      GameTooltip:AddLine(box.isUserPassive and L_RCLICK_ACT or L_RCLICK_INAC)
    end
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function()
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
  local isNotTaken = (q.status == "Available" or q.status == "ChainLocked")
  local titleColor = GetBlizzardQuestColorHex(q.level)

  local statusPrefix = ""
  if q.status == "Failed" then
    local failColor = isPassiveCard and "|cff7f3f3f" or "|cffff3333"
    statusPrefix = string.format("%s%s|r ", failColor, L_FAILED_LABEL)
  end

  local zoneBadge = ""
  if q.isNearbyZone and q.zoneName and q.zoneName ~= "" then
    local zBadgeColor = (isPassiveCard or isNotTaken) and "|cff5c8a75" or "|cff34d399"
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
  lines[#lines + 1] = string.format("%s%s%s[%d] %s%s|r%s", statusPrefix, statusIcon, titleColor, q.level or 0, q.name or "", chainSuffix, zoneBadge)

  if not isPassiveCard and not isNotTaken and q.status ~= "TurnIn" then
    local objList = q.objectives or {}
    for _, objEntry in ipairs(objList) do
      local objText = (type(objEntry) == "table") and objEntry.text or tostring(objEntry)
      local isDone = (type(objEntry) == "table") and objEntry.done
      local objColor = isDone and "|cff808080" or "|cffe6e6e6"
      lines[#lines + 1] = string.format("  %s- %s|r", objColor, objText)
    end
  end

  btn.text:SetText(table.concat(lines, "\n"))
  local h = math.max(20, btn.text:GetStringHeight() + 6)
  btn:SetHeight(h)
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
  if total == 0 then
    local emptyBox = self:GetOrCreateCardBox(1)
    emptyBox.cardIndex = 1
    emptyBox.cardKey = nil
    emptyBox.isPassive = false
    emptyBox.isUserPassive = false
    ApplyCardVisualStyle(emptyBox, true, showDragBar)

    local emptyBtn = self:GetOrCreateBoxQuestButton(emptyBox, 1)
    emptyBtn.actionBtn:Hide()
    emptyBtn:SetWidth(contentWidth)
    emptyBtn.text:SetWidth(contentWidth - 4)
    emptyBtn.text:SetText(string.format(L.NO_QUESTS, self.lastCandCount or 0, self.lastDbCount or 0))
    local eh = math.max(36, emptyBtn.text:GetStringHeight() + 8)
    emptyBtn:SetHeight(eh)
    emptyBtn:ClearAllPoints()
    emptyBtn:SetPoint("TOPLEFT", contentLeft, -10)
    emptyBtn:SetScript("OnClick", nil)
    emptyBtn:Show()

    emptyBox:SetHeight(eh + 20)
    emptyBox._baseTopOffset = 0
    emptyBox:ClearAllPoints()
    emptyBox:SetPoint("TOPLEFT", 0, 0)
    emptyBox:Show()
    self.contentFrame:SetHeight(eh + 24)
    self:AutoFitMainWindowHeight(eh + 24)
    return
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
    return
  end

  self.currentCards = cards
  self.lastDbCount = dbCount
  self.lastCandCount = candCount

  local selectedAreaID = tonumber(TheFlowDB.selectedZoneAreaID)
  if selectedAreaID and selectedAreaID > 0 then
    UIDropDownMenu_SetText(self.zoneDropdown, DB:GetZoneDisplayName(selectedAreaID))
  else
    local playerMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local currentZone = DB:ResolveZoneHierarchy(playerMapID).displayZoneName
    UIDropDownMenu_SetText(self.zoneDropdown, currentZone or zoneName)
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

-- ============================================================================
-- Settings, Minimap & Events
-- ============================================================================

local function GetEliteMobFilterZone(frame)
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
      local spawnMapID = (type(numericZoneID) == "number" and DB:GetUiMapID(numericZoneID)) or numericZoneID
      local spawnAreaID = (type(numericZoneID) == "number" and DB:GetAreaID(numericZoneID)) or numericZoneID
      if (targetAreaID and (numericZoneID == targetAreaID or spawnAreaID == targetAreaID))
        or (targetUiMapID and (numericZoneID == targetUiMapID or spawnMapID == targetUiMapID)) then
        return true
      end
    end
  end
  return false
end

function Flow:FocusEliteMobOnMap(npcID)
  if type(npcID) ~= "number" then return end
  self.focusedEliteMobNpcID = npcID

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
  self.focusedEliteMobMapID = targetMapID

  if ToggleWorldMap and not SafeIsShown(WorldMapFrame) then
    pcall(ToggleWorldMap)
  elseif WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.Show then
    pcall(WorldMapFrame.Show, WorldMapFrame)
  end
  if WorldMapFrame and not IsForbiddenFrame(WorldMapFrame) and WorldMapFrame.SetMapID and targetMapID then
    pcall(WorldMapFrame.SetMapID, WorldMapFrame, targetMapID)
  end
  self:UpdateEliteMobMarkers()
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
    if selectedAreaID > 0 then
      UIDropDownMenu_SetText(frame.zoneDropdown, zoneName or L.CURRENT_ZONE)
    else
      UIDropDownMenu_SetText(frame.zoneDropdown, L.CURRENT_ZONE)
    end
  end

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
      if IsDragonRank(rank) and IsNpcHostileToPlayer(npcID) and passesFilter and IsNpcInZone(npcID, targetAreaID, targetUiMapID) then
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
      row.level:SetText(mob.minLevel > 0 and tostring(mob.minLevel) or "")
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
    frame:SetSize(510, 554)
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
    levelHeader:SetPoint("TOPLEFT", 68, -60)
    levelHeader:SetText("|cff9ca3af" .. (L.ELITE_MOBS_LEVEL or "Lvl") .. "|r")

    local nameHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameHeader:SetPoint("TOPLEFT", 118, -60)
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
      info.checked = (tonumber(frame.selectedZoneAreaID) or 0) <= 0
      info.func = function()
        frame.selectedZoneAreaID = 0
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
          frame.page = 1
          Flow.focusedEliteMobNpcID = nil
          Flow:RenderEliteMobTable()
          Flow:UpdateEliteMobMarkers()
        end
        UIDropDownMenu_AddButton(info, level)
      end
    end)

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
      row:SetPoint("TOPLEFT", 14, -70 - (i - 1) * 44)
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
      selectBtn:SetScript("OnClick", function()
        if row.npcID then
          Flow:FocusEliteMobOnMap(row.npcID)
        end
      end)
      selectBtn:SetScript("OnEnter", function(btn)
        if row.npcID then
          ShowEliteMobDBTooltip(btn, row.npcID, TheFlowDB.eliteMobCatalog[row.npcID])
        end
      end)
      selectBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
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
  opts:SetFrameStrata("FULLSCREEN_DIALOG")
  opts:SetClampedToScreen(true)
  opts:SetMovable(true)
  opts:EnableMouse(true)
  opts:RegisterForDrag("LeftButton")
  opts:SetScript("OnDragStart", opts.StartMoving)
  opts:SetScript("OnDragStop", opts.StopMovingOrSizing)

  if opts.SetBackdrop then
    opts:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    opts:SetBackdropColor(0.06, 0.07, 0.09, 0.96)
    opts:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
  end
  opts:Hide()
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
  questTypesBox:SetSize(246, 286)
  questTypesBox:SetPoint("TOPLEFT", 12, -38)
  if questTypesBox.SetBackdrop then
    questTypesBox:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 12, edgeSize = 10,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    questTypesBox:SetBackdropColor(0.09, 0.11, 0.14, 0.85)
    questTypesBox:SetBackdropBorderColor(0.45, 0.50, 0.58, 0.85)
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
  MakeCheck(questTypesBox, L.OPT_OTHER, "showOtherQuests", 0, -258)

  MakeCheck(opts, L.OPT_BLIZZ_TRACKER, "showBlizzardTracker", 12, -344, function()
    Flow:ApplyBlizzardTrackerVisibility()
  end)
  MakeCheck(opts, L.OPT_DISABLE_BLIZZ_AREA, "disableBlizzardAreaHighlights", 12, -372, function()
    Flow:ApplyBlizzardAreaHighlightSetting()
  end)
  MakeCheck(opts, L.OPT_AUTO_SELL_JUNK, "autoSellJunk", 12, -400, function() end)
  MakeCheck(opts, L.OPT_ELITE_MOB_MAP, "showEliteMobMapMarkers", 12, -428, function()
    Flow:UpdateEliteMobMarkers()
  end)

  local refreshBtn = CreateFrame("Button", nil, opts, "UIPanelButtonTemplate")
  refreshBtn:SetSize(220, 22)
  refreshBtn:SetPoint("TOPLEFT", 12, -460)
  refreshBtn:SetText(L.REFRESH_TIP)
  refreshBtn:SetScript("OnClick", function()
    TheFlowDB.customCardOrder = {}
    TheFlowDB.inactiveCards = {}
    Flow:ClearZoneCache()
    Flow:StartInitialLoadSpin()
  end)
  Flow.refreshBtn = refreshBtn

  local note = opts:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  note:SetPoint("TOPLEFT", 12, -496)
  note:SetWidth(240)
  note:SetJustifyH("LEFT")
  note:SetText(L.OPT_NOTE)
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
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine("|cffffd100The Flow|r")
  GameTooltip:AddLine(L.MINIMAP_LCLICK, 1, 1, 1)
  GameTooltip:AddLine(L.MINIMAP_RCLICK, 1, 1, 1)
  GameTooltip:Show()
end)
minimapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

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

function Flow:RefreshBankSnapshot()
  if not bankSnapshotFrame then return end
  local snapshots = type(TheFlowDB.bankSnapshots) == "table" and TheFlowDB.bankSnapshots or {}
  local currentCharKey = GetCurrentCharacterKey()
  local playerFaction = GetCurrentCharacterFaction()

  -- Backfill faction on legacy snapshot for the current character
  if type(snapshots[currentCharKey]) == "table" and not snapshots[currentCharKey].faction then
    snapshots[currentCharKey].faction = playerFaction
  end

  local charKeys = {}
  for charKey, snapshot in pairs(snapshots) do
    if type(snapshot) == "table" and snapshot.faction == playerFaction then
      charKeys[#charKeys + 1] = charKey
    end
  end
  table.sort(charKeys)

  local sections = {}
  local totalItems = 0
  for _, charKey in ipairs(charKeys) do
    local snapshot = snapshots[charKey]
    local charItems = {}
    for _, item in ipairs(snapshot and snapshot.items or {}) do
      if type(item) == "table" and IsBankStorageBag(item.bag) then
        charItems[#charItems + 1] = {
          link = item.link,
          icon = item.icon,
          count = item.count or 1,
          bag = item.bag,
          slot = item.slot,
          charKey = charKey,
        }
        totalItems = totalItems + 1
      end
    end
    sections[#sections + 1] = {
      charKey = charKey,
      items = charItems,
    }
  end

  bankSnapshotFrame.title:SetText(string.format(L.BANK_ITEMS_FACTION, playerFaction))
  local infoText = #charKeys > 0
    and string.format(L.BANK_SUMMARY, #charKeys, totalItems)
    or L.BANK_NOT_SCANNED
  bankSnapshotFrame.info:SetText(infoText)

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

  local columns = 7
  local yOffset = 4
  local buttonIndex = 0
  for sectionIndex, section in ipairs(sections) do
    local header = bankSnapshotHeaders[sectionIndex]
    if not header then
      header = bankSnapshotFrame.content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      header:SetWidth(274)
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
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(button.itemLink)
            if button.ownerName and button.ownerName ~= "" then
              GameTooltip:AddLine(string.format(L.BANK_CHAR_TIP, button.ownerName), 0.65, 0.72, 0.82)
            end
            GameTooltip:Show()
          end
        end)
        itemButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bankSnapshotItems[buttonIndex] = itemButton
      end
      itemButton.itemLink = item.link
      itemButton.ownerName = item.charKey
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
  bankSnapshotFrame.scroll:SetVerticalScroll(0)
end

local function EnsureBankSnapshotFrame()
  if bankSnapshotFrame then return end
  local frame = CreateFrame("Frame", "TheFlowBankSnapshotFrame", UIParent, "BackdropTemplate")
  frame:SetSize(330, 260)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("DIALOG")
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
    frame:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
    frame:SetBackdropBorderColor(0.85, 0.65, 0.2, 0.95)
  end

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -3)

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", 10, -8)
  frame.info = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.info:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
  frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.empty:SetPoint("CENTER", 0, -12)
  frame.empty:SetText(L.BANK_NOT_SCANNED)
  frame.empty:Hide()

  frame.scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  frame.scroll:SetPoint("TOPLEFT", 8, -38)
  frame.scroll:SetPoint("BOTTOMRIGHT", -28, 8)
  local content = CreateFrame("Frame", nil, frame.scroll)
  content:SetSize(286, 40)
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
    bankSnapshotFrame:Show()
  end
end

local RECALC_INTERVAL = 4.0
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
      self:Refresh(false, false)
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
    self:SetSpinnerMode("FAST", 30)
    local okSeed = pcall(self.SeedEliteMobCatalogFromDB, self, false, function()
      self:UpdateEliteMobMarkers()
      self:StartInitialLoadSpin()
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
