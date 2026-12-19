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
  showRepeatableQuests = true,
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
    OPT_REPEATABLE = "Show Repeatable Quests",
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
    OPT_REPEATABLE = "Повторяемые задания",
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


NS.L = L
NS.GetCurrentCharacterKey = GetCurrentCharacterKey
NS.L_GIVER_LABEL = L_GIVER_LABEL
NS.L_TAKER_LABEL = L_TAKER_LABEL
NS.L_COMPLETE_OBJ = L_COMPLETE_OBJ
NS.L_FAILED_LABEL = L_FAILED_LABEL
NS.activeQuestMap = activeQuestMap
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
