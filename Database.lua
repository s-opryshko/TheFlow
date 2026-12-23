-- ============================================================================
-- Database.lua (QuestieDB / ZoneDB / Split DB adapter)
-- ============================================================================

local ADDON_NAME, NS = ...
local EVENT_AND_SEASONAL_SORT_IDS = NS.EVENT_AND_SEASONAL_SORT_IDS
local PVP_SORT_OR_ZONE_IDS = NS.PVP_SORT_OR_ZONE_IDS
local CLASS_QUEST_SORT_IDS = NS.CLASS_QUEST_SORT_IDS
local PROFESSION_QUEST_SORT_IDS = NS.PROFESSION_QUEST_SORT_IDS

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

function DB:EnsureForeverDB()
  if self.fdbChecked then
    return self.fdb
  end
  self.fdbChecked = true
  if type(_G.ForeverDBAPI) ~= "table" then
    local loader = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if type(loader) == "function" then
      pcall(loader, "ForeverDB")
    end
  end
  if type(_G.ForeverDBAPI) == "table" then
    self.fdb = _G.ForeverDBAPI
  end
  return self.fdb
end

function DB:Init()
  self:EnsureForeverDB()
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
      displayZoneName = fallbackName,
    }
  end

  local rawAreaID = self:GetAreaID(rawUiMapID)
  local rawInfo = (C_Map and C_Map.GetMapInfo) and C_Map.GetMapInfo(rawUiMapID)
  local rawName = (rawInfo and rawInfo.name) or GetRealZoneText() or "Current Zone"

  return {
    primaryAreaID = rawAreaID,
    primaryUiMapID = rawUiMapID,
    primaryZoneName = rawName,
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

local FALLBACK_DUNGEON_NAMES = {
  [209]  = "Shadowfang Keep",
  [491]  = "Razorfen Kraul",
  [717]  = "The Stockade",
  [718]  = "Wailing Caverns",
  [719]  = "Blackfathom Deeps",
  [721]  = "Gnomeregan",
  [722]  = "Razorfen Downs",
  [796]  = "Scarlet Monastery",
  [1176] = "Zul'Farrak",
  [1337] = "Uldaman",
  [1477] = "The Temple of Atal'Hakkar",
  [1581] = "The Deadmines",
  [1583] = "Blackrock Spire",
  [1584] = "Blackrock Depths",
  [2017] = "Stratholme",
  [2057] = "Scholomance",
  [2100] = "Maraudon",
  [2437] = "Ragefire Chasm",
  [2557] = "Dire Maul",
}

function DB:IsDungeonArea(areaID)
  areaID = tonumber(areaID)
  if not areaID or areaID <= 0 then return false end
  if FALLBACK_DUNGEON_NAMES[areaID] then return true end
  local z = self.zdb or self.ZoneDB or _G.ZoneDB
  if type(z) == "table" then
    if type(z.IsDungeonZone) == "function" then
      local ok, res = pcall(z.IsDungeonZone, z, areaID)
      if ok and res then return true end
    end
    if type(z.private) == "table" and type(z.private.dungeons) == "table" and z.private.dungeons[areaID] then
      return true
    end
  end
  return false
end

function DB:IsQuestDungeon(q)
  if not q then return false end
  if type(q.zoneOrSort) == "number" and q.zoneOrSort > 0 and self:IsDungeonArea(q.zoneOrSort) then
    return true
  end
  return false
end

function DB:GetAvailableDungeons()
  local dungeonsByAreaID = {}
  local z = self.zdb or self.ZoneDB or _G.ZoneDB
  local function addDungeon(areaID, name)
    areaID = tonumber(areaID)
    if not areaID or areaID <= 0 then return end
    if not name or name == "" then
      if type(z) == "table" and type(z.areaIdToName) == "table" and z.areaIdToName[areaID] then
        name = z.areaIdToName[areaID]
      else
        name = FALLBACK_DUNGEON_NAMES[areaID] or self:GetZoneDisplayName(areaID)
      end
    end
    if not name or name == "" or name:match("^Zone #") then return end
    dungeonsByAreaID[areaID] = {
      areaID = areaID,
      uiMapID = self:GetUiMapID(areaID),
      name = name,
    }
  end

  if type(z) == "table" and type(z.private) == "table" and type(z.private.dungeons) == "table" then
    for areaID, dData in pairs(z.private.dungeons) do
      local dName = (type(dData) == "table" and dData[1]) or nil
      addDungeon(areaID, dName)
    end
  end

  for areaID, dName in pairs(FALLBACK_DUNGEON_NAMES) do
    if not dungeonsByAreaID[areaID] then
      addDungeon(areaID, dName)
    end
  end

  local dungeons = {}
  for _, d in pairs(dungeonsByAreaID) do
    dungeons[#dungeons + 1] = d
  end
  table.sort(dungeons, function(a, b)
    local aName, bName = string.lower(a.name), string.lower(b.name)
    if aName == bName then return a.areaID < b.areaID end
    return aName < bName
  end)
  return dungeons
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
    triggerEnd = raw.triggerEnd or raw[9],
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
          triggerEnd = qf("triggerEnd"),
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
        triggerEnd = self.QuestDB.triggerEnd and self.QuestDB.triggerEnd(questID),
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
      if ok and type(name) == "string" and name ~= "" then res = name end
    elseif type(self.qdb.GetNPC) == "function" then
      local ok, npc = pcall(self.qdb.GetNPC, npcID)
      if ok and type(npc) == "table" and type(npc.name) == "string" and npc.name ~= "" then res = npc.name end
    end
  end
  if not res and type(self.rawNpcData) == "table" and type(self.rawNpcData[npcID]) == "table" then
    local r = self.rawNpcData[npcID]
    local rawName = r.name or r[1]
    if type(rawName) == "string" and rawName ~= "" then res = rawName end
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
  if not res then
    local fdb = self:EnsureForeverDB()
    if fdb and type(fdb.GetNPC) == "function" then
      local ok, npc = pcall(fdb.GetNPC, npcID)
      if ok and type(npc) == "table" and type(npc.name) == "string" and npc.name ~= "" then
        res = npc.name
      end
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
  local fdb = self:EnsureForeverDB()
  if fdb and type(fdb.GetNPC) == "function" then
    local ok, npc = pcall(fdb.GetNPC, npcID)
    if ok and type(npc) == "table" and type(npc.friendTo) == "string" then
      res = npc.friendTo
    end
  end
  if not res and type(self.qdb) == "table" then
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
  local fdb = self:EnsureForeverDB()
  if fdb and type(fdb.Spots) == "function" then
    local ok, spots = pcall(fdb.Spots, "c" .. tostring(npcID))
    if ok and type(spots) == "table" and type(spots.map) == "table" and next(spots.map) ~= nil then
      local converted = {}
      for uiMapID, flat in pairs(spots.map) do
        if type(flat) == "table" and #flat >= 2 then
          local pts = {}
          for i = 1, #flat - 1, 2 do
            local x, y = tonumber(flat[i]), tonumber(flat[i + 1])
            if x and y and x >= 0 and y >= 0 then
              pts[#pts + 1] = { x / 10, y / 10 }
            end
          end
          if #pts > 0 then
            converted[uiMapID] = pts
            local areaID = self:GetAreaID(uiMapID)
            if areaID and areaID > 0 and areaID ~= uiMapID and not converted[areaID] then
              converted[areaID] = pts
            end
          end
        end
      end
      if next(converted) ~= nil then
        res = converted
      end
    end
  end
  if not res and type(self.qdb) == "table" then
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
  if type(npcDB) == "table" then
    if type(npcDB.GetAllIds) == "function" then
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
    addFromTable(npcDB.npcData)
    if type(npcDB.AllIds) == "function" then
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

  if type(self.qdb) == "table" then
    addFromTable(self.qdb.NpcPointers)
    addFromTable(self.qdb.npcData)
    addFromTable(self.qdb.npcDataOverrides)
  end

  addFromTable(self.rawNpcData)

  if type(_G.QuestieDB) == "table" then
    addFromTable(_G.QuestieDB.NpcPointers)
    addFromTable(_G.QuestieDB.npcData)
    addFromTable(_G.QuestieDB.npcDataOverrides)
  end

  if type(_G.ForeverDB) == "table" then
    addFromTable(_G.ForeverDB.rarenpc)
    addFromTable(_G.ForeverDB.npc)
    addFromTable(_G.ForeverDB.npcs)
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
  local fdb = self:EnsureForeverDB()
  if fdb and type(fdb.GetNPC) == "function" then
    local ok, npc = pcall(fdb.GetNPC, npcID)
    if ok and type(npc) == "table" and type(npc.rank) == "number" and npc.rank > 0 then
      res = npc.rank
    end
  end
  local npcDB = self.NpcDB or _G.NpcDB
  if res == nil and type(npcDB) == "table" and type(npcDB.Get) == "function" then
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

  local fdb = self:EnsureForeverDB()
  if fdb and type(fdb.GetNPC) == "function" then
    local ok, fnpc = pcall(fdb.GetNPC, npcID)
    if ok and type(fnpc) == "table" then
      info.minLevel = info.minLevel or fnpc.minLevel
      info.maxLevel = info.maxLevel or fnpc.maxLevel
      info.subName = info.subName or fnpc.sub
      info.rare = fnpc.rare
    end
  end

  info.minLevel = info.minLevel or readField("minLevel", 4)
  info.maxLevel = info.maxLevel or readField("maxLevel", 5)
  info.zoneID = readField("zoneID", 9)
  if not info.zoneID and type(info.spawns) == "table" then
    local firstZoneID = next(info.spawns)
    if type(firstZoneID) == "number" then
      info.zoneID = self:GetAreaID(firstZoneID)
    end
  end
  info.questStarts = readField("questStarts", 10)
  info.questEnds = readField("questEnds", 11)
  info.factionID = readField("factionID", 12)
  info.subName = info.subName or readField("subName", 14)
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
  local objDB = self.ObjectDB or _G.ObjectDB
  if not res and type(objDB) == "table" then
    if type(objDB.Get) == "function" then
      local ok, name = pcall(objDB.Get, objID, "name")
      if ok and type(name) == "string" and name ~= "" then res = name end
    elseif type(objDB.name) == "function" then
      local ok, name = pcall(objDB.name, objID)
      if ok and type(name) == "string" and name ~= "" then res = name end
    end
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
  local itemDB = self.ItemDB or _G.ItemDB
  if not res and type(itemDB) == "table" then
    if type(itemDB.Get) == "function" then
      local ok, name = pcall(itemDB.Get, itemID, "name")
      if ok and type(name) == "string" and name ~= "" then res = name end
    elseif type(itemDB.name) == "function" then
      local ok, name = pcall(itemDB.name, itemID)
      if ok and type(name) == "string" and name ~= "" then res = name end
    end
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

local questsByItemCache = nil
local professionsByItemCache = nil

function DB:BuildQuestsByItemIndex()
  if questsByItemCache then return questsByItemCache end
  questsByItemCache = {}
  local questIDs = self:GetAllQuestIDs()
  if not questIDs or #questIDs == 0 then
    return questsByItemCache
  end

  local function addLink(itemID, q)
    if type(itemID) ~= "number" or itemID <= 0 or not q or not q.id then return end
    local bucket = questsByItemCache[itemID]
    if not bucket then
      bucket = {}
      questsByItemCache[itemID] = bucket
    end
    for _, existing in ipairs(bucket) do
      if existing.id == q.id then return end
    end
    bucket[#bucket + 1] = {
      id = q.id,
      name = q.name or ("Quest #" .. tostring(q.id)),
      level = tonumber(q.level) or tonumber(q.reqLevel) or 0,
    }
  end

  for _, questID in ipairs(questIDs) do
    local q = self:GetQuest(questID)
    if q then
      -- Standard item objectives: objectives[3]
      if type(q.objectives) == "table" and type(q.objectives[3]) == "table" then
        for _, item in ipairs(q.objectives[3]) do
          local itemID = type(item) == "table" and item[1] or item
          addLink(itemID, q)
        end
      end
      -- Required source items
      if type(q.requiredSourceItems) == "table" then
        for _, itemEntry in ipairs(q.requiredSourceItems) do
          local srcID = type(itemEntry) == "table" and itemEntry[1] or itemEntry
          addLink(srcID, q)
        end
      end
      -- Single source item
      if type(q.sourceItemId) == "number" and q.sourceItemId > 0 then
        addLink(q.sourceItemId, q)
      end
    end
  end

  for _, bucket in pairs(questsByItemCache) do
    table.sort(bucket, function(a, b)
      if a.level ~= b.level then return a.level < b.level end
      return (a.name or "") < (b.name or "")
    end)
  end

  return questsByItemCache
end

function DB:GetQuestsNeedingItem(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then return nil end
  local index = self:BuildQuestsByItemIndex()
  return index and index[itemID] or nil
end

function DB:ResetProfessionItemCache()
  professionsByItemCache = nil
end

function DB:GetProfessionsUsingItem(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then return nil end

  local merged = {}

  local function addProf(profName, minLevel)
    if type(profName) ~= "string" or profName == "" then return end
    local lvl = tonumber(minLevel) or 1
    local existing = merged[profName]
    if not existing or lvl < existing then
      merged[profName] = lvl
    end
  end

  -- 1) Read from ProfessionReagents public API (if installed)
  local pr = _G.ProfessionReagents
  if type(pr) == "table" then
    local ok, res = nil, nil
    if type(pr.GetProfessionsForItem) == "function" then
      ok, res = pcall(pr.GetProfessionsForItem, pr, itemID)
      if not ok or type(res) ~= "table" then
        ok, res = pcall(pr.GetProfessionsForItem, itemID)
      end
    elseif type(pr.GetItemProfessions) == "function" then
      ok, res = pcall(pr.GetItemProfessions, pr, itemID)
      if not ok or type(res) ~= "table" then
        ok, res = pcall(pr.GetItemProfessions, itemID)
      end
    elseif type(pr.GetReagentUsage) == "function" then
      ok, res = pcall(pr.GetReagentUsage, pr, itemID)
      if not ok or type(res) ~= "table" then
        ok, res = pcall(pr.GetReagentUsage, itemID)
      end
    end

    if ok and type(res) == "table" then
      for k, v in pairs(res) do
        if type(v) == "table" then
          local name = v.name or v.profession or v.profName or (type(k) == "string" and k)
          local lvl = v.minLevel or v.minSkill or v.skill or v.level or 1
          addProf(name, lvl)
        elseif type(k) == "string" then
          addProf(k, tonumber(v) or 1)
        elseif type(v) == "string" then
          addProf(v, 1)
        end
      end
    end
  end

  -- 2) Cached recipes scanned from TradeSkill windows in TheFlowDB.recipeCatalog
  --    + optional ForeverDBAPI.recipes
  if not professionsByItemCache then
    professionsByItemCache = {}

    local function addCachedProf(reagentID, profName, minLevel)
      if type(reagentID) ~= "number" or reagentID <= 0 or type(profName) ~= "string" or profName == "" then return end
      local lvl = tonumber(minLevel) or 1
      local bucket = professionsByItemCache[reagentID]
      if not bucket then
        bucket = {}
        professionsByItemCache[reagentID] = bucket
      end
      local existing = bucket[profName]
      if not existing or lvl < existing then
        bucket[profName] = lvl
      end
    end

    if TheFlowDB and type(TheFlowDB.recipeCatalog) == "table" then
      for profName, recipes in pairs(TheFlowDB.recipeCatalog) do
        if type(recipes) == "table" then
          for _, rec in pairs(recipes) do
            if type(rec) == "table" and type(rec.reagents) == "table" then
              local minLvl = tonumber(rec.minLevel) or 1
              for _, r in ipairs(rec.reagents) do
                local rID = (type(r) == "table") and r[1] or r
                addCachedProf(rID, profName, minLvl)
              end
            end
          end
        end
      end
    end

    local fdb = self:EnsureForeverDB()
    if fdb and type(fdb.recipes) == "table" then
      for _, rec in pairs(fdb.recipes) do
        if type(rec) == "table" and type(rec.profession) == "string" and type(rec.reagents) == "table" then
          local minLvl = tonumber(rec.minSkill or rec.skill or rec.level) or 1
          for _, r in ipairs(rec.reagents) do
            local rID = (type(r) == "table") and (r.id or r[1]) or r
            addCachedProf(rID, rec.profession, minLvl)
          end
        end
      end
    end
  end

  local raw = professionsByItemCache[itemID]
  if raw then
    for profName, minLvl in pairs(raw) do
      addProf(profName, minLvl)
    end
  end

  local list = {}
  for profName, minLvl in pairs(merged) do
    list[#list + 1] = { name = profName, minLevel = minLvl }
  end
  table.sort(list, function(a, b)
    if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
    return a.name < b.name
  end)
  return (#list > 0) and list or nil
end

local _, playerClass = UnitClass("player")
