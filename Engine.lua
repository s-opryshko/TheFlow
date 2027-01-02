-- ============================================================================
-- Engine.lua (Quest filtering, grouping, proximity & card builder)
-- ============================================================================

local ADDON_NAME, NS = ...
local Flow = NS.Flow
local DB = NS.DB
local L = NS.L
local GetCurrentCharacterKey = NS.GetCurrentCharacterKey
local L_GIVER_LABEL = NS.L_GIVER_LABEL
local L_TAKER_LABEL = NS.L_TAKER_LABEL
local L_COMPLETE_OBJ = NS.L_COMPLETE_OBJ
local L_FAILED_LABEL = NS.L_FAILED_LABEL
local activeQuestMap = NS.activeQuestMap
local RebuildActiveQuestMap = NS.RebuildActiveQuestMap
local IsQuestCompleted = NS.IsQuestCompleted
local IsQuestActive = NS.IsQuestActive
local IsQuestReadyToTurnIn = NS.IsQuestReadyToTurnIn
local IsQuestFailed = NS.IsQuestFailed
local IsQuestGrey = NS.IsQuestGrey
local IsQuestOrange = NS.IsQuestOrange
local IsQuestRed = NS.IsQuestRed
local IsQuestGreen = NS.IsQuestGreen
local EVENT_AND_SEASONAL_SORT_IDS = NS.EVENT_AND_SEASONAL_SORT_IDS
local PVP_SORT_OR_ZONE_IDS = NS.PVP_SORT_OR_ZONE_IDS
local CLASS_QUEST_SORT_IDS = NS.CLASS_QUEST_SORT_IDS
local PROFESSION_QUEST_SORT_IDS = NS.PROFESSION_QUEST_SORT_IDS

local playerFaction = UnitFactionGroup("player")
local _, playerClass = UnitClass("player")
local _, _, playerRaceID = UnitRace("player")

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

local function PlayerKnowsSpell(spellID)
  for _, check in ipairs({ IsPlayerSpell or false, IsSpellKnown or false, IsSpellKnownOrOverridesKnown or false }) do
    if check then
      local ok, known = pcall(check, spellID)
      if ok and known then return true end
    end
  end
  return false
end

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

-- Event quests filed under an ordinary zone (Darkmoon Faire, fishing tournament). Listed
-- here so they are recognised when ForeverDB is disabled for the character.
local EVENT_QUEST_IDS = {
  [7905] = true, [7926] = true, [8193] = true, [8194] = true, [8221] = true,
  [8224] = true, [8225] = true, [8228] = true, [8229] = true,
}

local function IsQuestSeasonal(q)
  if EVENT_QUEST_IDS[q.id] then return true end
  -- Profession categories have numbers in the event range (camping is -666)
  if type(q.zoneOrSort) == "number" and PROFESSION_QUEST_SORT_IDS[q.zoneOrSort] then return false end
  if type(q.specialFlags) == "number" and bit.band(q.specialFlags, 32) ~= 0 then return true end
  if type(q.zoneOrSort) == "number" and (q.zoneOrSort == -22 or q.zoneOrSort <= -364) then return true end
  -- ForeverDB, when enabled, marks further "event only" quests.
  local fdb = DB:EnsureForeverDB()
  if fdb and fdb.QuestFlags and q.id then
    local ok, flags = pcall(fdb.QuestFlags, q.id)
    if ok and type(flags) == "table" and flags.eventOnly then return true end
  end
  return false
end

local function IsQuestRepeatable(q)
  if q.isRepeatable == true then return true end
  if type(q.specialFlags) == "number" and bit.band(q.specialFlags, 1) ~= 0 then return true end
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

-- Library book returns (Owen Thadd / Garion Wendell), including the "hand in N books"
-- rewards. They count as "other" quests only, whatever their level colour.
local LIBRARY_BOOK_QUEST_IDS = {
  [78124] = true, [78127] = true, [78142] = true, [78143] = true, [78145] = true, [78146] = true,
  [78147] = true, [78148] = true, [78149] = true, [78150] = true, [79091] = true, [79092] = true,
  [79093] = true, [79094] = true, [79095] = true, [79096] = true, [79097] = true, [79535] = true,
  [79536] = true, [79947] = true, [79948] = true, [79949] = true, [79950] = true, [79951] = true,
  [79952] = true, [79953] = true, [81947] = true, [81949] = true, [81951] = true, [81952] = true,
  [81953] = true, [81954] = true, [81955] = true, [81956] = true, [82208] = true, [84394] = true,
  [84395] = true, [84396] = true, [84397] = true, [84398] = true, [84399] = true, [84400] = true,
  [84401] = true, [84402] = true,
}

local function MatchesQuestTypeSettings(q)
  if LIBRARY_BOOK_QUEST_IDS[q.id] and (TheFlowDB.viewMode == "dungeon" or not DB:IsQuestDungeon(q)) then
    return TheFlowDB.showOtherQuests ~= false
  end
  if TheFlowDB.viewMode ~= "dungeon" and DB:IsQuestDungeon(q) then return false end
  local isPvp = IsQuestPvP(q)
  local isElite = IsQuestEliteOrGroup(q)
  local isGrey = IsQuestGrey(q.level)
  local isGreen = IsQuestGreen(q.level)
  local isOrange = IsQuestOrange(q.level)
  local isRed = IsQuestRed(q.level)
  local isClass = IsQuestClassSpecific(q)
  local isProfession = IsQuestProfession(q)
  local isSeasonal = IsQuestSeasonal(q)
  local isRepeatable = IsQuestRepeatable(q)
  local isOther = not isGrey and not isGreen and not isOrange and not isRed
    and not isElite and not isPvp and not isSeasonal and not isRepeatable and not isClass and not isProfession

  if isPvp and TheFlowDB.showPvpQuests == false then return false end
  if isElite and TheFlowDB.showEliteQuests == false then return false end
  if isGrey and TheFlowDB.showGreyQuests == false then return false end
  if isGreen and TheFlowDB.showGreenQuests == false then return false end
  if isOrange and TheFlowDB.showOrangeQuests == false then return false end
  if isRed and TheFlowDB.showRedQuests == false then return false end
  if isSeasonal and TheFlowDB.showSeasonalQuests == false then return false end
  if isRepeatable and TheFlowDB.showRepeatableQuests == false then return false end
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
  local isCompleted = IsQuestCompleted(q.id)
  local isDungeonMode = (TheFlowDB.viewMode == "dungeon")
  local playerLevel = UnitLevel("player") or 1
  if not isActive then
    if isCompleted then
      if not (isDungeonMode or TheFlowDB.showCompletedQuests) then return false end
      if not MatchesQuestTypeSettings(q) then return false end
      return true
    end
    if DB:IsQuestFlaggedUnavailableOrSeasonal(q.id, q) then return false end

    if type(q.requiredClasses) == "number" and q.requiredClasses > 0 then
      local bitMask = CLASS_BITS[playerClass] or 0
      if bit.band(q.requiredClasses, bitMask) == 0 then return false end
    end
    if type(q.requiredRaces) == "number" and q.requiredRaces > 0 then
      -- Own race bit; unknown races fall back to the whole faction.
      local raceMask = (playerRaceID and playerRaceID >= 1 and playerRaceID <= 8) and bit.lshift(1, playerRaceID - 1)
        or ((playerFaction == "Alliance") and ALLIANCE_RACE_MASK or HORDE_RACE_MASK)
      if bit.band(q.requiredRaces, raceMask) == 0 then return false end
    end
  end

  -- Apply settings toggles to quests in ALL states (active, untracked/available, chain)
  if not MatchesQuestTypeSettings(q) then return false end

  if not isActive then
    if not (isDungeonMode and DB:IsQuestDungeon(q)) then
      if not ArePrerequisitesSatisfied(q, allowReturningPreQuests) then
        return false
      end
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

    -- requiredSpell: positive = the spell must be known, negative = must not be known
    local spell = tonumber(q.requiredSpell)
    if spell and spell ~= 0 and PlayerKnowsSpell(math.abs(spell)) ~= (spell > 0) then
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
  if (TheFlowDB.viewMode == "dungeon" or TheFlowDB.showCompletedQuests) and not IsQuestActive(q.id) and IsQuestCompleted(q.id) then
    return "Completed"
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

local function CollectZoneCoords(spawns, areaID, uiMapID, outCoords, maxItems, radius)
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
      local pt = { x = cx, y = cy }
      if type(radius) == "number" and radius > 0 then
        pt.radius = radius
      elseif type(coord[3]) == "number" and coord[3] > 0 then
        pt.radius = coord[3]
      end
      outCoords[#outCoords + 1] = pt
    end
  end
end

local function CalcMinDistAndBestCoord(spawns, areaID, uiMapID, px, py, currentBest, currentCoord, radius)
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
      local ptRadius = (type(radius) == "number" and radius > 0 and radius)
        or (type(coord[3]) == "number" and coord[3] > 0 and coord[3])
        or nil
      if not bestPt then
        bestPt = { x = cx, y = cy, radius = ptRadius }
      end
      if px and py then
        local dx = cx - px
        local dy = cy - py
        local d = math.sqrt(dx * dx + dy * dy)
        if d < best then
          best = d
          bestPt = { x = cx, y = cy, radius = ptRadius }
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

-- World objects that yield the item, filling up to three source names
local function AddObjectSources(itemID, names, sourceEntries)
  if #names >= 3 then return end
  local objDroppers = DB:GetItemObjectDrops(itemID)
  if type(objDroppers) ~= "table" then return end
  for _, objEntry in ipairs(objDroppers) do
    if #names >= 3 then break end
    local objID = type(objEntry) == "table" and objEntry[1] or objEntry
    if objID then
      local objName = DB:GetObjectName(objID)
      if objName and objName ~= "" and not objName:match("^Object #%d+$") then
        names[#names + 1] = objName
        sourceEntries[#sourceEntries + 1] = { id = objID, name = objName, isObject = true, itemID = itemID }
      end
    end
  end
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
        AddObjectSources(itemID, names, sourceEntries)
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

    AddObjectSources(itemID, names, sourceEntries)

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
local emptyZoneScans = {}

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

-- Hidden quests of the current character
function Flow:GetIgnoredCards()
  TheFlowDB.ignoredByChar = TheFlowDB.ignoredByChar or {}
  local current = GetCurrentCharacterKey()

  -- Move records saved account-wide by older versions to whoever hid them
  for key, record in pairs(TheFlowDB.ignoredCards or {}) do
    local owner = type(record) == "table" and record.character or current
    TheFlowDB.ignoredByChar[owner] = TheFlowDB.ignoredByChar[owner] or {}
    TheFlowDB.ignoredByChar[owner][key] = record
  end
  TheFlowDB.ignoredCards = nil

  TheFlowDB.ignoredByChar[current] = TheFlowDB.ignoredByChar[current] or {}
  return TheFlowDB.ignoredByChar[current]
end

function Flow:RebuildIgnoredQuestIndex()
  local ignoredQuestIDs = {}
  for key, record in pairs(self:GetIgnoredCards()) do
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
  local ignoredCards = self:GetIgnoredCards()
  local key = "Q:" .. tostring(q.questID)
  ignoredCards[key] = {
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
  if not questID then return end
  local ignoredCards = self:GetIgnoredCards()
  for key, record in pairs(ignoredCards) do
    if key == "Q:" .. tostring(questID) then
      ignoredCards[key] = nil
    end
    if type(record) == "table" and type(record.orderedQuests) == "table" then
      for i = #record.orderedQuests, 1, -1 do
        local ignoredQuest = record.orderedQuests[i]
        if type(ignoredQuest) == "table" and ignoredQuest.questID == questID then
          table.remove(record.orderedQuests, i)
        end
      end
      if #record.orderedQuests == 0 then
        ignoredCards[key] = nil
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

-- True when the database knows where at least one objective of the quest is
local function HasLocatedObjective(q)
  local function any(list)
    return type(list) == "table" and next(list) ~= nil
  end
  local obj = type(q.objectives) == "table" and q.objectives or {}
  for _, creature in ipairs(obj[1] or {}) do
    if type(creature) == "table" and any(DB:GetNpcSpawns(creature[1])) then return true end
  end
  for _, gameObj in ipairs(obj[2] or {}) do
    if type(gameObj) == "table" and any(DB:GetObjectSpawns(gameObj[1])) then return true end
  end
  for _, item in ipairs(obj[3] or {}) do
    local itemID = type(item) == "table" and item[1]
    if itemID and (any(DB:GetItemDropNpcs(itemID)) or any(DB:GetItemObjectDrops(itemID))) then
      return true
    end
  end
  for _, entry in ipairs(type(q.requiredSourceItems) == "table" and q.requiredSourceItems or {}) do
    local itemID = type(entry) == "table" and entry[1] or entry
    if any(DB:GetItemDropNpcs(itemID)) or any(DB:GetItemObjectDrops(itemID)) then return true end
  end
  return any(q.extraObjectives) or (type(q.triggerEnd) == "table" and any(q.triggerEnd[2]))
end

-- True when the database knows where a quest is taken or turned in
local function HasLocatedGiver(by)
  if type(by) ~= "table" then return false end
  for _, npcID in ipairs(by[1] or {}) do
    if next(DB:GetNpcSpawns(npcID) or {}) then return true end
  end
  for _, objID in ipairs(by[2] or {}) do
    if next(DB:GetObjectSpawns(objID) or {}) then return true end
  end
  for _, itemID in ipairs(by[3] or {}) do
    if next(DB:GetItemDropNpcs(itemID) or {}) or next(DB:GetItemObjectDrops(itemID) or {}) then return true end
  end
  return false
end

-- True when some objective of the quest can only be done inside this dungeon (a boss,
-- a dungeon-only item). Things that also exist outside, like wool cloth, don't count.
local function HasDungeonOnlyObjective(q, areaID, uiMapID)
  local function onlyHere(spawnTables)
    local found = false
    for _, spawns in ipairs(spawnTables) do
      for zoneKey in pairs(type(spawns) == "table" and spawns or {}) do
        local zone = tonumber(zoneKey)
        if zone ~= areaID and zone ~= uiMapID and (not zone or DB:GetUiMapID(zone) ~= uiMapID) then
          return false
        end
        found = true
      end
    end
    return found
  end

  local function sources(npcs, objects)
    local list = {}
    for _, npc in ipairs(type(npcs) == "table" and npcs or {}) do
      list[#list + 1] = DB:GetNpcSpawns(type(npc) == "table" and npc[1] or npc)
    end
    for _, object in ipairs(type(objects) == "table" and objects or {}) do
      list[#list + 1] = DB:GetObjectSpawns(type(object) == "table" and object[1] or object)
    end
    return list
  end

  local obj = type(q.objectives) == "table" and q.objectives or {}
  for _, creature in ipairs(obj[1] or {}) do
    if onlyHere(sources({ creature }, nil)) then return true end
  end
  for _, gameObj in ipairs(obj[2] or {}) do
    if onlyHere(sources(nil, { gameObj })) then return true end
  end
  for _, item in ipairs(obj[3] or {}) do
    local itemID = type(item) == "table" and item[1] or item
    if onlyHere(sources(DB:GetItemDropNpcs(itemID), DB:GetItemObjectDrops(itemID))) then return true end
  end
  return false
end

function Flow:BuildGroupsForTargetZone(targetAreaID, targetUiMapID, targetZoneName, px, py, allIDs, isNearbyZone, hopDistance, zoneTierPriority, coordsFor)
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

    local liveObjDoneByText = nil
    if status == "InProgress" and activeQuestMap[q.id] and type(activeQuestMap[q.id].liveObjectives) == "table" then
      liveObjDoneByText = activeQuestMap[q.id].liveObjectives
    end

    local function IsObjectiveDone(label)
      if not liveObjDoneByText or type(label) ~= "string" or label == "" then
        return false
      end
      local needle = label:lower()
      for _, live in ipairs(liveObjDoneByText) do
        if live.done and type(live.text) == "string" and live.text:lower():find(needle, 1, true) then
          return true
        end
      end
      return false
    end

    if type(obj) == "table" then
      if type(obj[1]) == "table" then
        for _, creature in ipairs(obj[1]) do
          local npcID = type(creature) == "table" and creature[1]
          if npcID then
            local cLabel = (type(creature) == "table" and type(creature[2]) == "string" and creature[2] ~= "" and creature[2])
              or DB:GetNpcName(npcID)
            local isObjDone = (status == "InProgress") and IsObjectiveDone(cLabel)
            killMobs[npcID] = true
            local spawns = DB:GetNpcSpawns(npcID)
            if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
              hasObjectiveInZone = hasObjectiveInZone or not isObjDone
              if (status == "InProgress" and not isObjDone) or dist >= 999 then
                dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              end
              if status == "InProgress" and not isObjDone then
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
            local oLabel = (type(gameObj) == "table" and type(gameObj[2]) == "string" and gameObj[2] ~= "" and gameObj[2])
              or DB:GetObjectName(objID)
            local isObjDone = (status == "InProgress") and IsObjectiveDone(oLabel)
            local spawns = DB:GetObjectSpawns(objID)
            if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
              hasObjectiveInZone = hasObjectiveInZone or not isObjDone
              if (status == "InProgress" and not isObjDone) or dist >= 999 then
                dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
              end
              if status == "InProgress" and not isObjDone then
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
            local iLabel = (type(item) == "table" and type(item[2]) == "string" and item[2] ~= "" and item[2])
              or DB:GetItemName(itemID)
            local isObjDone = (status == "InProgress") and IsObjectiveDone(iLabel)
            local droppers = DB:GetItemDropNpcs(itemID)
            if type(droppers) == "table" then
              for _, npcID in ipairs(droppers) do
                local idVal = type(npcID) == "table" and npcID[1] or npcID
                killMobs[idVal] = true
                local spawns = DB:GetNpcSpawns(idVal)
                if HasSpawnInZone(spawns, targetAreaID, targetUiMapID) then
                  hasObjectiveInZone = hasObjectiveInZone or not isObjDone
                  if (status == "InProgress" and not isObjDone) or dist >= 999 then
                    dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
                  end
                  if status == "InProgress" and not isObjDone then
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
                  hasObjectiveInZone = hasObjectiveInZone or not isObjDone
                  if (status == "InProgress" and not isObjDone) or dist >= 999 then
                    dist, bestCoord = CalcMinDistAndBestCoord(spawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
                  end
                  if status == "InProgress" and not isObjDone then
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
      if found and not HasLocatedObjective(q) then hasObjectiveInZone = true end
      dist, bestCoord = nd, nb
    end

    -- Extra objectives (explicit coordinates / area radius / move-to objectives)
    if type(q.extraObjectives) == "table" then
      for _, extra in ipairs(q.extraObjectives) do
        if type(extra) == "table" and type(extra[1]) == "table" then
          local eLabel = (type(extra[3]) == "string" and extra[3] ~= "") and extra[3] or nil
          local isObjDone = (status == "InProgress") and eLabel and IsObjectiveDone(eLabel)
          local eRadius = (type(extra[4]) == "number" and extra[4] > 0 and extra[4])
            or (type(extra.radius) == "number" and extra.radius > 0 and extra.radius)
            or nil
          for zoneID, coords in pairs(extra[1]) do
            local zMapID = (DB.GetUiMapID and DB:GetUiMapID(zoneID)) or nil
            if (zoneID == targetAreaID or zoneID == targetUiMapID or (targetUiMapID and zMapID == targetUiMapID)) and type(coords) == "table" then
              hasObjectiveInZone = hasObjectiveInZone or not isObjDone
              local fakeSpawns = { [targetAreaID > 0 and targetAreaID or zoneID] = coords }
              if (status == "InProgress" and not isObjDone) or dist >= 999 then
                dist, bestCoord = CalcMinDistAndBestCoord(fakeSpawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord, eRadius)
              end
              if status == "InProgress" and not isObjDone then
                CollectZoneCoords(fakeSpawns, targetAreaID, targetUiMapID, mapCoords, nil, eRadius)
              end
            end
          end
        end
      end
    end

    -- Trigger-end / exploration objectives (e.g., quest 870 "The Forgotten Pools")
    if type(q.triggerEnd) == "table" and type(q.triggerEnd[2]) == "table" then
      local tLabel = (type(q.triggerEnd[1]) == "string" and q.triggerEnd[1] ~= "") and q.triggerEnd[1] or nil
      local isObjDone = (status == "InProgress") and tLabel and IsObjectiveDone(tLabel)
      for zoneID, coords in pairs(q.triggerEnd[2]) do
        local zMapID = (DB.GetUiMapID and DB:GetUiMapID(zoneID)) or nil
        if (zoneID == targetAreaID or zoneID == targetUiMapID or (targetUiMapID and zMapID == targetUiMapID)) and type(coords) == "table" then
          hasObjectiveInZone = hasObjectiveInZone or not isObjDone
          local fakeSpawns = { [targetAreaID > 0 and targetAreaID or zoneID] = coords }
          if (status == "InProgress" and not isObjDone) or dist >= 999 then
            dist, bestCoord = CalcMinDistAndBestCoord(fakeSpawns, targetAreaID, targetUiMapID, px, py, dist, bestCoord)
          end
          if status == "InProgress" and not isObjDone then
            CollectZoneCoords(fakeSpawns, targetAreaID, targetUiMapID, mapCoords)
          end
        end
      end
    end

    -- Each status has its own location. The quest's zone category is only used
    -- when the database doesn't know that location.
    local relevantHere = false
    if TheFlowDB.viewMode == "dungeon" and status ~= "ChainLocked" then
      -- A dungeon's quests stay listed in every state, even when their next step is
      -- outside the instance (e.g. quest 168, collected from mobs at the entrance).
      relevantHere = zoneMatchesSort or hasStarterInZone or hasFinisherInZone
        or HasDungeonOnlyObjective(q, targetAreaID, targetUiMapID)
    elseif status == "Available" or status == "Failed" then
      -- Not taken (or to be retaken): where the quest is given
      relevantHere = hasStarterInZone or (zoneMatchesSort and not HasLocatedGiver(q.startedBy))
    elseif status == "InProgress" then
      -- Active: where the unfinished objectives are
      if HasLocatedObjective(q) then
        relevantHere = hasObjectiveInZone
      else
        relevantHere = hasObjectiveInZone or hasFinisherInZone or zoneMatchesSort
      end
    elseif status == "TurnIn" then
      -- Ready to turn in: where the reward is given
      relevantHere = hasFinisherInZone or (zoneMatchesSort and not HasLocatedGiver(q.finishedBy))
    elseif status == "Completed" then
      relevantHere = zoneMatchesSort or hasStarterInZone or hasObjectiveInZone or hasFinisherInZone
    elseif status == "ChainLocked" then
      relevantHere = false
    end

    if not relevantHere then
      return false, killMobs, giverAcceptorNpcs, 999, mapCoords, nil
    end

    if dist >= 999 then dist = 100 end
    return true, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord
  end

  -- Only the highlight points of one quest on this map were asked for.
  if coordsFor then
    local _, _, _, _, mapCoords = AnalyzeQuestForTargetZone(coordsFor.quest, coordsFor.status)
    return mapCoords or {}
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

  if not cachedCandidateIDs then
    cachedCandidateIDs = {}
    for _, questID in ipairs(allIDs) do
      NS.Breathe()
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
    -- A zone without quests (the Deeprun Tram) must be remembered too, or the whole
    -- database is scanned again on every refresh. The first empty result is not
    -- trusted, in case the data was still loading.
    if #allIDs > 0 then
      if #cachedCandidateIDs > 0 or emptyZoneScans[cacheKey] then
        zoneQuestCache[cacheKey] = cachedCandidateIDs
      else
        emptyZoneScans[cacheKey] = true
      end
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
      areaID = targetAreaID,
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
    NS.Breathe()
    local q = DB:GetQuest(questID)
    if q and IsQuestEligible(q, false) then
      local status = GetQuestStatus(q, false)
      if status ~= "ChainLocked" then
        local relevantHere, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord = AnalyzeQuestForTargetZone(q, status)
        if relevantHere then
          RegisterQuestEntry(q, status, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord)
        end
      elseif TheFlowDB.viewMode == "dungeon" and q.zoneOrSort == targetAreaID
        and not (q.nextQuestInChain and (IsQuestCompleted(q.nextQuestInChain) or IsQuestActive(q.nextQuestInChain))) then
        -- A locked quest of this dungeon: list it so its chain (taken outside) is offered.
        local _, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord = AnalyzeQuestForTargetZone(q, "Available")
        RegisterQuestEntry(q, status, killMobs, giverAcceptorNpcs, dist, mapCoords, bestCoord)
        eligibleByID[q.id].isChainPreview = true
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
      NS.Breathe()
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
          areaID = targetAreaID,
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
        NS.Breathe()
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
            NS.Breathe()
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
      NS.Breathe()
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

  -- A friendly "creature objective" is somebody to talk to, not a mob to kill
  local function IsFriendlyNpc(npcID)
    local friendlyTo = DB:GetNpcFaction(npcID)
    local side = (playerFaction == "Alliance" and "A") or (playerFaction == "Horde" and "H")
    return side and type(friendlyTo) == "string" and friendlyTo:find(side, 1, true) ~= nil
  end

  -- Mobs of a quest; one that is ready to turn in only has those of later chain steps
  -- (kept per quest, as every pair of quests is compared)
  local groupMobs, groupNpcKeys = {}, {}
  local function GroupMobs(e)
    if groupMobs[e] then return groupMobs[e] end
    local mobs = {}
    groupMobs[e] = mobs
    for npcID in pairs((e.status == "TurnIn" and e.laterChainMobs or e.chainMobs) or {}) do
      if not IsFriendlyNpc(npcID) then mobs[npcID] = true end
    end
    return mobs
  end

  -- NPCs (and objects) the player goes to for the quest: giver of an untaken one,
  -- receiver of a taken one, and friendly NPCs among its objectives
  local function GroupNpcKeys(e)
    if groupNpcKeys[e] then return groupNpcKeys[e] end
    local keys = {}
    groupNpcKeys[e] = keys
    for key in pairs((e.status == "Available" and e.giverKeys or e.takerKeys) or {}) do
      keys[key] = true
    end
    if e.status == "InProgress" then
      for npcID in pairs(e.killMobs or {}) do
        if IsFriendlyNpc(npcID) then keys["N:" .. npcID] = true end
      end
    end
    return keys
  end

  -- Shared mobs come first: a quest that fits both kinds of group joins the mob group
  ExtractCaseComponents(function(qi, qj)
    return SharesAnyKey(GroupMobs(qi), GroupMobs(qj))
  end, 3, "M")

  ExtractCaseComponents(function(qi, qj)
    return SharesAnyKey(GroupNpcKeys(qi), GroupNpcKeys(qj)) or IsPrereqLink(qi, qj) or IsPrereqLink(qj, qi)
  end, 4, "G")

  for i = 1, n do
    NS.Breathe()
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

local function IsPointWithinProximity(uiMapID, tx, ty, px, py, pCont, pwx, pwy, customRadius)
  if not tx or not ty then return false end
  local mapRadius = (type(customRadius) == "number" and customRadius > 0) and math.max(PROXIMITY_MAP_RADIUS, customRadius) or PROXIMITY_MAP_RADIUS
  local worldRadius = (type(customRadius) == "number" and customRadius > 0) and math.max(PROXIMITY_WORLD_YARDS, customRadius) or PROXIMITY_WORLD_YARDS
  if pCont and pwx and pwy and uiMapID then
    local gCont, gx, gy = MapPosToWorld(uiMapID, tx, ty)
    if pCont == gCont and gx and gy then
      local wDist = math.sqrt((gx - pwx) ^ 2 + (gy - pwy) ^ 2)
      return wDist <= worldRadius
    end
  end
  if px and py then
    local dx = tx - px
    local dy = ty - py
    if math.sqrt(dx * dx + dy * dy) <= mapRadius then
      return true
    end
  end
  return false
end

local function AreObjectiveSpawnsWithinProximity(qEntry, fallbackMapID, px, py, pCont, pwx, pwy)
  local qData = qEntry and qEntry.questData
  if not qData or qEntry.status ~= "InProgress" then
    return false
  end
  local qMapID = qEntry.uiMapID or fallbackMapID
  local qAreaID = qEntry.areaID or (qMapID and DB.GetAreaID and DB:GetAreaID(qMapID)) or 0
  local liveObj = activeQuestMap[qData.id] and activeQuestMap[qData.id].liveObjectives

  local function IsLiveDone(label)
    if type(liveObj) ~= "table" or type(label) ~= "string" or label == "" then
      return false
    end
    local needle = label:lower()
    for _, live in ipairs(liveObj) do
      if live.done and type(live.text) == "string" and live.text:lower():find(needle, 1, true) then
        return true
      end
    end
    return false
  end

  local obj = qData.objectives
  -- Check object interaction objectives (obj[2])
  if type(obj) == "table" and type(obj[2]) == "table" then
    for _, gameObj in ipairs(obj[2]) do
      local objID = type(gameObj) == "table" and gameObj[1]
      if objID then
        local oLabel = (type(gameObj) == "table" and type(gameObj[2]) == "string" and gameObj[2] ~= "" and gameObj[2])
          or DB:GetObjectName(objID)
        if not IsLiveDone(oLabel) then
          local spawns = DB:GetObjectSpawns(objID)
          local zoneCoords = GetBestZoneCoordList(spawns, qAreaID, qMapID)
          if type(zoneCoords) == "table" then
            for _, coord in ipairs(zoneCoords) do
              if type(coord) == "table" and coord[1] and coord[2] then
                local cx, cy = coord[1], coord[2]
                if cx <= 1.0 and cy <= 1.0 then
                  cx = cx * 100
                  cy = cy * 100
                end
                if IsPointWithinProximity(qMapID, cx, cy, px, py, pCont, pwx, pwy) then
                  return true
                end
              end
            end
          end
        end
      end
    end
  end

  -- Check coordinate-radius / move-to extraObjectives
  if type(qData.extraObjectives) == "table" then
    for _, extra in ipairs(qData.extraObjectives) do
      if type(extra) == "table" and type(extra[1]) == "table" then
        local eLabel = (type(extra[3]) == "string" and extra[3] ~= "") and extra[3] or nil
        if not (eLabel and IsLiveDone(eLabel)) then
          local eRadius = (type(extra[4]) == "number" and extra[4] > 0 and extra[4])
            or (type(extra.radius) == "number" and extra.radius > 0 and extra.radius)
            or nil
          for zoneID, coords in pairs(extra[1]) do
            local zMapID = (DB.GetUiMapID and DB:GetUiMapID(zoneID)) or nil
            if (zoneID == qAreaID or zoneID == qMapID or (qMapID and zMapID == qMapID)) and type(coords) == "table" then
              for _, coord in ipairs(coords) do
                if type(coord) == "table" and coord[1] and coord[2] then
                  local cx, cy = coord[1], coord[2]
                  if cx <= 1.0 and cy <= 1.0 then
                    cx = cx * 100
                    cy = cy * 100
                  end
                  local ptRadius = eRadius or (type(coord[3]) == "number" and coord[3] > 0 and coord[3]) or nil
                  if IsPointWithinProximity(qMapID, cx, cy, px, py, pCont, pwx, pwy, ptRadius) then
                    return true
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  -- Check trigger-end / exploration objectives (e.g., quest 870 "The Forgotten Pools")
  if type(qData.triggerEnd) == "table" and type(qData.triggerEnd[2]) == "table" then
    local tLabel = (type(qData.triggerEnd[1]) == "string" and qData.triggerEnd[1] ~= "") and qData.triggerEnd[1] or nil
    if not (tLabel and IsLiveDone(tLabel)) then
      for zoneID, coords in pairs(qData.triggerEnd[2]) do
        local zMapID = (DB.GetUiMapID and DB:GetUiMapID(zoneID)) or nil
        if (zoneID == qAreaID or zoneID == qMapID or (qMapID and zMapID == qMapID)) and type(coords) == "table" then
          for _, coord in ipairs(coords) do
            if type(coord) == "table" and coord[1] and coord[2] then
              local cx, cy = coord[1], coord[2]
              if cx <= 1.0 and cy <= 1.0 then
                cx = cx * 100
                cy = cy * 100
              end
              if IsPointWithinProximity(qMapID, cx, cy, px, py, pCont, pwx, pwy, coord[3]) then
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

local function IsCardWithinProximity(card, px, py, pCont, pwx, pwy)
  if not card then return false end
  if type(card.orderedQuests) == "table" and #card.orderedQuests > 0 then
    for _, q in ipairs(card.orderedQuests) do
      if q and q.status ~= "Completed" then
        local qMapID = q.uiMapID or card.uiMapID
        if q.bestCoord and IsPointWithinProximity(qMapID, q.bestCoord.x, q.bestCoord.y, px, py, pCont, pwx, pwy, q.bestCoord.radius) then
          return true
        end
        if type(q.mapCoords) == "table" and #q.mapCoords > 0 then
          for _, pt in ipairs(q.mapCoords) do
            if pt and pt.x and pt.y then
              if IsPointWithinProximity(qMapID, pt.x, pt.y, px, py, pCont, pwx, pwy, pt.radius) then
                return true
              end
            end
          end
        end
        if AreObjectiveSpawnsWithinProximity(q, card.uiMapID, px, py, pCont, pwx, pwy) then
          return true
        end
      end
    end
    return false
  end
  if card.routePoint and IsPointWithinProximity(card.uiMapID, card.routePoint.x, card.routePoint.y, px, py, pCont, pwx, pwy, card.routePoint.radius) then
    return true
  end
  if not (pCont and pwx and pwy) and px and py and type(card.minDist) == "number" and card.minDist <= PROXIMITY_MAP_RADIUS then
    return true
  end
  return false
end

local function IsPlayerInsideDungeon(dungeonAreaID, dungeonUiMapID, dungeonName)
  if not IsInInstance then
    return false
  end
  local inInstance, instanceType = IsInInstance()
  if not inInstance or (instanceType ~= "party" and instanceType ~= "raid") then
    return false
  end

  local rawUiMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local zHierarchy = rawUiMapID and DB:ResolveZoneHierarchy(rawUiMapID) or nil
  local playerAreaID = (zHierarchy and zHierarchy.primaryAreaID) or (rawUiMapID and DB:GetAreaID(rawUiMapID))
  local playerUiMapID = (zHierarchy and zHierarchy.primaryUiMapID) or rawUiMapID

  local matched = false
  if dungeonAreaID and dungeonAreaID > 0 and playerAreaID == dungeonAreaID then
    matched = true
  elseif dungeonUiMapID and playerUiMapID == dungeonUiMapID then
    matched = true
  elseif GetInstanceInfo and dungeonName and dungeonName ~= "" then
    local instName = GetInstanceInfo()
    if type(instName) == "string" and instName:lower() == dungeonName:lower() then
      matched = true
    end
  end

  if not matched then
    return false
  end

  local pMapID = rawUiMapID or dungeonUiMapID
  local px, py, pCont, pwx, pwy = nil, nil, nil, nil, nil
  if pMapID and C_Map and C_Map.GetPlayerMapPosition then
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, pMapID, "player")
    if ok and pos and pos.x and pos.y then
      px = pos.x * 100
      py = pos.y * 100
      pCont, pwx, pwy = MapPosToWorld(pMapID, px, py)
    end
  end
  return true, pMapID, px, py, pCont, pwx, pwy
end

local function IsQuestStartedInsideDungeon(q, dungeonAreaID, dungeonUiMapID)
  if not q or type(q.startedBy) ~= "table" then
    return false
  end
  if type(q.startedBy[1]) == "table" then
    for _, npcID in ipairs(q.startedBy[1]) do
      local spawns = DB:GetNpcSpawns(npcID)
      if HasSpawnInZone(spawns, dungeonAreaID, dungeonUiMapID) then
        return true
      end
    end
  end
  if type(q.startedBy[2]) == "table" then
    for _, objID in ipairs(q.startedBy[2]) do
      local spawns = DB:GetObjectSpawns(objID)
      if HasSpawnInZone(spawns, dungeonAreaID, dungeonUiMapID) then
        return true
      end
    end
  end
  if type(q.startedBy[3]) == "table" then
    for _, itemID in ipairs(q.startedBy[3]) do
      local droppers = DB:GetItemDropNpcs(itemID)
      if type(droppers) == "table" then
        for _, npcEntry in ipairs(droppers) do
          local npcID = type(npcEntry) == "table" and npcEntry[1] or npcEntry
          if npcID and HasSpawnInZone(DB:GetNpcSpawns(npcID), dungeonAreaID, dungeonUiMapID) then
            return true
          end
        end
      end
      local objDroppers = DB:GetItemObjectDrops(itemID)
      if type(objDroppers) == "table" then
        for _, objEntry in ipairs(objDroppers) do
          local objID = type(objEntry) == "table" and objEntry[1] or objEntry
          if objID and HasSpawnInZone(DB:GetObjectSpawns(objID), dungeonAreaID, dungeonUiMapID) then
            return true
          end
        end
      end
    end
  end
  return false
end

local function IsQuestEntryWithinProximity(qEntry, fallbackMapID, px, py, pCont, pwx, pwy)
  if not qEntry then return false end
  local qMapID = qEntry.uiMapID or fallbackMapID
  if qEntry.bestCoord and IsPointWithinProximity(qMapID, qEntry.bestCoord.x, qEntry.bestCoord.y, px, py, pCont, pwx, pwy, qEntry.bestCoord.radius) then
    return true
  end
  if type(qEntry.mapCoords) == "table" then
    for _, pt in ipairs(qEntry.mapCoords) do
      if pt and pt.x and pt.y and IsPointWithinProximity(qMapID, pt.x, pt.y, px, py, pCont, pwx, pwy, pt.radius) then
        return true
      end
    end
  end
  if AreObjectiveSpawnsWithinProximity(qEntry, fallbackMapID, px, py, pCont, pwx, pwy) then
    return true
  end
  return false
end

-- Where the quest's next step is on the given map, by the same rules as zone quests.
function Flow:GetQuestMapCoords(questID, status, uiMapID)
  local quest = DB:GetQuest(questID)
  if not quest or not uiMapID then return {} end
  return self:BuildGroupsForTargetZone(DB:GetAreaID(uiMapID), uiMapID, "", nil, nil, {}, false, 0, 1,
    { quest = quest, status = status })
end

-- Place of a quest in its whole chain, completed steps included: step and first quest
local function ResolveWholeChain(questID)
  local step, seen = 1, { [questID] = true }
  local q = DB:GetQuest(questID)
  while q do
    local parentID = (type(q.preQuestSingle) == "table" and q.preQuestSingle[1])
      or (type(q.preQuestGroup) == "table" and q.preQuestGroup[1])
    if type(parentID) ~= "number" or parentID <= 0 or seen[parentID] then break end
    seen[parentID] = true
    q = DB:GetQuest(parentID)
    if q then
      step, questID = step + 1, parentID
    end
  end
  return step, questID
end

-- With completed quests shown, a card lists its separate quests by level, then its
-- chains (the lowest one first), each in its own order.
local function SortCardQuests(card)
  local quests = card.orderedQuests
  local chainLevel = {}
  for _, q in ipairs(quests) do
    local nextID = q.questData and q.questData.nextQuestInChain
    q.wholeChainStep, q.wholeChainRoot = ResolveWholeChain(q.questID)
    q.inChain = q.wholeChainStep > 1 or (type(nextID) == "number" and nextID > 0)
    if q.inChain then
      local level = q.level or 0
      chainLevel[q.wholeChainRoot] = math.min(chainLevel[q.wholeChainRoot] or level, level)
    end
  end
  table.sort(quests, function(a, b)
    if a.inChain ~= b.inChain then return b.inChain end
    if a.inChain then
      if a.wholeChainRoot ~= b.wholeChainRoot then
        local la, lb = chainLevel[a.wholeChainRoot], chainLevel[b.wholeChainRoot]
        if la ~= lb then return la < lb end
        return a.wholeChainRoot < b.wholeChainRoot
      end
      if a.wholeChainStep ~= b.wholeChainStep then return a.wholeChainStep < b.wholeChainStep end
    end
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
    return a.questID < b.questID
  end)
end

function Flow:BuildQuestCards()
  local cards, zoneName, dbCount, candCount, isFallback = self:CollectQuestCards()
  if TheFlowDB.showCompletedQuests then
    for _, card in ipairs(cards) do
      NS.Breathe()
      SortCardQuests(card)
    end
  end
  return cards, zoneName, dbCount, candCount, isFallback
end

function Flow:CollectQuestCards()
  if not DB.mode and not DB:Init() then
    return {}, "QuestieDB not loaded", 0, 0, false
  end

  self:RebuildIgnoredQuestIndex()
  RebuildActiveQuestMap()

  local isDungeonMode = (TheFlowDB.viewMode == "dungeon")
  local allIDs = DB:GetAllQuestIDs()
  local cards = {}
  local candCount = 0

  if isDungeonMode then
    local selectedDungeonID = self:GetSelectedDungeonAreaID()
    if selectedDungeonID <= 0 then
      return {}, L.SELECT_DUNGEON, #allIDs, 0, false
    end
    local dungeonUiMapID = DB:GetUiMapID(selectedDungeonID)
    local dungeonName = DB:GetZoneDisplayName(selectedDungeonID, dungeonUiMapID)
    local playerInDungeon, _, dpx, dpy, dpCont, dpwx, dpwy = IsPlayerInsideDungeon(selectedDungeonID, dungeonUiMapID, dungeonName)
    local dungeonGroups, dCand = self:BuildGroupsForTargetZone(
      selectedDungeonID, dungeonUiMapID, dungeonName, dpx, dpy, allIDs, false, 0, 1
    )
    candCount = dCand or 0
    local function CollectPrereqChain(rootQuest, outList, seenIDs, depth)
      if not rootQuest or (depth or 0) > 10 then return end
      local prereqIDs = {}
      if type(rootQuest.parentQuest) == "number" and rootQuest.parentQuest > 0 then
        prereqIDs[#prereqIDs + 1] = rootQuest.parentQuest
      end
      if type(rootQuest.preQuestSingle) == "table" then
        for _, pid in ipairs(rootQuest.preQuestSingle) do
          if type(pid) == "number" and pid > 0 then
            prereqIDs[#prereqIDs + 1] = pid
          end
        end
      end
      if type(rootQuest.preQuestGroup) == "table" then
        for _, pid in ipairs(rootQuest.preQuestGroup) do
          if type(pid) == "number" and pid > 0 then
            prereqIDs[#prereqIDs + 1] = pid
          end
        end
      end
      for _, pid in ipairs(prereqIDs) do
        if not seenIDs[pid] and not IsQuestCompleted(pid) then
          local pq = DB:GetQuest(pid)
          if pq then
            seenIDs[pid] = true
            CollectPrereqChain(pq, outList, seenIDs, (depth or 0) + 1)
            local st = GetQuestStatus(pq, true)
            local pStep, pRoot = ResolveChainInfo(pq.id)
            outList[#outList + 1] = {
              questID = pq.id,
              questData = pq,
              name = pq.name,
              level = pq.level,
              status = st,
              isChainPreview = (st == "ChainLocked"),
              isPrereqStep = true,
              killMobs = {},
              giverKeys = {},
              takerKeys = {},
              chainMobs = {},
              laterChainMobs = {},
              starterLabel = ResolveQuestStarterLabel(pq, selectedDungeonID, dungeonUiMapID),
              finisherLabel = ResolveQuestFinisherLabel(pq, selectedDungeonID, dungeonUiMapID),
              objectives = BuildQuestObjectivesList(pq, st),
              fullObjectives = BuildFullObjectivesLines(pq),
              dropSources = BuildQuestDropSources(pq, selectedDungeonID, dungeonUiMapID),
              dist = 999,
              chainStep = pStep or 1,
              chainRootID = pRoot or pq.id,
              areaID = selectedDungeonID,
              uiMapID = dungeonUiMapID,
              zoneName = dungeonName,
              isNearbyZone = false,
              hopDistance = 0,
              zoneTierPriority = 1,
              mapCoords = {},
            }
          end
        end
      end
    end

    for _, g in ipairs(dungeonGroups) do
      NS.Breathe()
      if FilterIgnoredQuests(g) then
        local filteredQuests = {}
        local seenInCard = {}
        for _, qEntry in ipairs(g.orderedQuests or {}) do
          if qEntry.questID then
            seenInCard[qEntry.questID] = true
          end
        end
        local allCompleted = true
        for _, qEntry in ipairs(g.orderedQuests or {}) do
          local keep = true
          if (qEntry.status == "Available" or qEntry.status == "ChainLocked")
            and IsQuestStartedInsideDungeon(qEntry.questData, selectedDungeonID, dungeonUiMapID) then
            if not playerInDungeon then
              keep = false
            end
          end
          if keep then
            if qEntry.status ~= "Completed" and qEntry.questData then
              CollectPrereqChain(qEntry.questData, filteredQuests, seenInCard, 0)
            end
            filteredQuests[#filteredQuests + 1] = qEntry
            if qEntry.status ~= "Completed" then
              allCompleted = false
            end
          end
        end
        if #filteredQuests > 0 then
          g.orderedQuests = filteredQuests
          g.primaryQuest = filteredQuests[1]
          g.isCompleted = allCompleted
          g.inProximity = playerInDungeon and IsCardWithinProximity(g, dpx, dpy, dpCont, dpwx, dpwy) or false
          g.sortDist = g.minDist or 999
          g.isActive = not g.isCompleted
          g.isPassive = g.isCompleted and true or false
          cards[#cards + 1] = g
        end
      end
    end
    -- Dungeon quests can share a prerequisite chain (VanCleef and the Red Silk
    -- Bandanas): join such cards so every quest is listed only once.
    local merged = {}
    for _, card in ipairs(cards) do
      local ids = {}
      for _, q in ipairs(card.orderedQuests) do ids[q.questID] = true end
      local target
      local i = 1
      while i <= #merged do
        local other = merged[i]
        local shared = false
        for _, q in ipairs(other.orderedQuests) do
          if ids[q.questID] then shared = true break end
        end
        if not shared then
          i = i + 1
        else
          if not target then
            target = other
          end
          local from = (target == other) and card or other
          local have = {}
          for _, q in ipairs(target.orderedQuests) do have[q.questID] = true end
          for _, q in ipairs(from.orderedQuests) do
            if not have[q.questID] then
              have[q.questID] = true
              ids[q.questID] = true
              target.orderedQuests[#target.orderedQuests + 1] = q
            end
          end
          target.isCompleted = target.isCompleted and from.isCompleted
          target.isActive = not target.isCompleted
          target.isPassive = target.isCompleted and true or false
          target.inProximity = target.inProximity or from.inProximity
          target.sortDist = math.min(target.sortDist, from.sortDist)
          if target == other then
            i = i + 1
          else
            table.remove(merged, i)
          end
        end
      end
      if not target then
        merged[#merged + 1] = card
      end
    end
    cards = merged
    table.sort(cards, function(a, b)
      if a.isCompleted ~= b.isCompleted then
        return not a.isCompleted
      end
      return a.primaryQuest.name < b.primaryQuest.name
    end)
    return cards, dungeonName, #allIDs, candCount, false
  end

  local rawUiMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local zHierarchy = DB:ResolveZoneHierarchy(rawUiMapID)
  local selectedAreaID = tonumber(TheFlowDB.selectedZoneAreaID)
  local selectedZone = selectedAreaID and selectedAreaID > 0
  if selectedZone then
    local selectedUiMapID = DB:GetUiMapID(selectedAreaID)
    local currentAreaID = zHierarchy.primaryAreaID
    zHierarchy = {
      primaryAreaID = selectedAreaID,
      primaryUiMapID = selectedUiMapID,
      primaryZoneName = DB:GetZoneDisplayName(selectedAreaID, selectedUiMapID),
      displayZoneName = DB:GetZoneDisplayName(selectedAreaID, selectedUiMapID),
    }
    if currentAreaID ~= selectedAreaID then
      rawUiMapID = nil
    end
  end

  local pos = (rawUiMapID and zHierarchy.primaryUiMapID and C_Map.GetPlayerMapPosition)
    and C_Map.GetPlayerMapPosition(zHierarchy.primaryUiMapID, "player")
  local px = pos and (pos.x * 100)
  local py = pos and (pos.y * 100)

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

  local showingNearbyFallback = false
  local headerZoneLabel = zHierarchy.displayZoneName
  local fallbackRootAreaID = zHierarchy.primaryAreaID

  local function IsCardCompleted(card)
    for _, q in ipairs(card.orderedQuests) do
      if q.status ~= "Completed" then return false end
    end
    return true
  end

  -- Completed quests don't count: a zone with nothing left to do still offers its neighbours
  local completedCards, hasOpenCard = {}, false
  for _, c in ipairs(cards) do
    if IsCardCompleted(c) then
      completedCards[#completedCards + 1] = c
    else
      hasOpenCard = true
    end
  end

  if not selectedZone and not hasOpenCard and fallbackRootAreaID and fallbackRootAreaID > 0 then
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
          if FilterIgnoredQuests(c) and not IsCardCompleted(c) then
            nearbyCollected[#nearbyCollected + 1] = c
          end
        end
      end
    end

    if #nearbyCollected > 0 then
      cards = nearbyCollected
      for _, c in ipairs(completedCards) do
        cards[#cards + 1] = c
      end
      showingNearbyFallback = true
      if #fallbackZoneNames == 1 then
        headerZoneLabel = string.format("%s -> %s", zHierarchy.displayZoneName, fallbackZoneNames[1])
      else
        headerZoneLabel = string.format("%s -> %s", zHierarchy.displayZoneName, table.concat(fallbackZoneNames, ", "))
      end
    end
  end


  local pCont, pwx, pwy = MapPosToWorld(zHierarchy.primaryUiMapID, px, py)
  for _, c in ipairs(cards) do
    NS.Breathe()
    c.isCompleted = IsCardCompleted(c)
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
    if a.isCompleted ~= b.isCompleted then
      return not a.isCompleted
    end
    if (a.hopDistance or 0) ~= (b.hopDistance or 0) then
      return (a.hopDistance or 0) < (b.hopDistance or 0)
    end
    if math.abs(a.sortDist - b.sortDist) > 0.05 then
      return a.sortDist < b.sortDist
    end
    if (a.groupPriority or 0) ~= (b.groupPriority or 0) then
      return (a.groupPriority or 0) > (b.groupPriority or 0)
    end
    return a.primaryQuest.name < b.primaryQuest.name
  end)

  for _, card in ipairs(cards) do
    if card.inProximity then
      card.isActive = true
      card.isPassive = false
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


NS.playerFaction = playerFaction

-- /tfnear <questID>: what the addon sees when deciding whether a quest is nearby
SLASH_THEFLOWNEAR1 = "/tfnear"
SlashCmdList["THEFLOWNEAR"] = function(msg)
  local questID = tonumber((msg or ""):match("%d+"))
  if not questID then
    print("|cffffd100[The Flow]|r /tfnear 822")
    return
  end
  local function say(text) print("|cffffd100[The Flow]|r " .. text) end
  local mapID = C_Map.GetBestMapForUnit("player")
  local zone = DB:ResolveZoneHierarchy(mapID)
  local pos = zone.primaryUiMapID and C_Map.GetPlayerMapPosition(zone.primaryUiMapID, "player")
  local px, py
  if pos then px, py = pos.x * 100, pos.y * 100 end
  local pCont, pwx, pwy = MapPosToWorld(zone.primaryUiMapID, px, py)
  say(string.format("map %s, area %s, position %s, %s, world %s, selected zone %s",
    tostring(zone.primaryUiMapID), tostring(zone.primaryAreaID),
    px and string.format("%.1f", px) or "?", py and string.format("%.1f", py) or "?",
    tostring(pCont ~= nil), tostring(TheFlowDB.selectedZoneAreaID)))
  say("in quest log: " .. tostring(activeQuestMap[questID] ~= nil))

  local found = false
  for _, card in ipairs((Flow:BuildQuestCards()) or {}) do
    for _, q in ipairs(card.orderedQuests or {}) do
      if q.questID == questID then
        found = true
        local nearest
        for _, pt in ipairs(q.mapCoords or {}) do
          local cont, x, y = MapPosToWorld(q.uiMapID or card.uiMapID, pt.x, pt.y)
          if cont and cont == pCont then
            local d = math.sqrt((x - pwx) ^ 2 + (y - pwy) ^ 2)
            if not nearest or d < nearest then nearest = d end
          end
        end
        say(string.format("status %s, points %d, nearest %s yd, card active %s",
          tostring(q.status), #(q.mapCoords or {}),
          nearest and string.format("%.0f", nearest) or "?", tostring(card.isActive)))
      end
    end
  end
  if not found then say("quest is not in the list for this zone") end
end
