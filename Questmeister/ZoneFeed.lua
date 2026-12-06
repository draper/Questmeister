-- Questmeister ZoneFeed.lua (moved from GrokbotConnect.lua 0.6.10 lines 6781-8472; names changed and split edits listed in README).
local _, QM = ...
local NAV, asNumber, db, dungeonQuestsIncluded, eliteGoesLast, firstId = QM.NAV, QM.asNumber, QM.db, QM.dungeonQuestsIncluded, QM.eliteGoesLast, QM.firstId
local gearSafeForElites, log, normalizePoint, pcallVal, playerLevelNow, public = QM.gearSafeForElites, QM.log, QM.normalizePoint, QM.pcallVal, QM.playerLevelNow, QM.public
local qfSeenGiverStop, questGiverStop, questReadyForTurnIn, questZoneKey, readLiveQuestLog, routeQuestLogRow = QM.qfSeenGiverStop, QM.questGiverStop, QM.questReadyForTurnIn, QM.questZoneKey, QM.readLiveQuestLog, QM.routeQuestLogRow
local settingOn, spfApi, turnInStopFor = QM.settingOn, QM.spfApi, QM.turnInStopFor

local ZF = {} -- Zone Feed namespace (one local: the main chunk is near the 200-local limit)

-- Zone Feed (0.4.0). Essential per Ed (Dec 2 2026). The zone list now also shows
-- quests the character can pick up but has not accepted, ranked by the optimizer,
-- for the current zone first and then the best other zones. Questie is read-only:
-- every Questie read for the feed goes through QuestieFeedAdapter below, so a later
-- move to LibQuestieDB contract 5 only touches that table. Results live in a
-- session-only memory cache (ZF.zoneFeedCache) and are never written to QUESTMEISTER_DB.
-- Questie's focus quest is never touched. Clicking a recommendation routes to the
-- quest giver through the existing Shortest Path Forever path (RouteTo).
ZF.ZONE_FEED_CONTRACT = 5
ZF.ZONE_FEED_TOP_CURRENT = 8      -- recommendations shown for the current zone
ZF.ZONE_FEED_TOP_OTHER = 3        -- recommendations per other zone
ZF.ZONE_FEED_OTHER_ZONES = 4      -- other zones shown
ZF.ZONE_FEED_BATCH = 400          -- quest IDs scanned per frame while building the catalog

local QuestieFeedAdapter = {}
do
    local A = QuestieFeedAdapter
    local mods = {}

    local function lib()
        local L = rawget(_G, "LibQuestieDB")
        if type(L) == "table" then
            return L
        end
        return nil
    end

    -- Questie module by name through QuestieLoader, cached for the session.
    local function mod(name)
        if mods[name] ~= nil then
            return mods[name] or nil
        end
        local loader = rawget(_G, "QuestieLoader")
        if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
            return nil
        end
        local ok, m = pcall(loader.ImportModule, loader, name)
        if ok and type(m) == "table" then
            mods[name] = m
            return m
        end
        return nil
    end

    -- "ok", "loading", "missing" or "outdated", plus a plain message.
    function A.Status()
        local L = lib()
        local QDB = mod("QuestieDB")
        local hasGet = (L and type(L.Quest) == "table" and type(L.Quest.Get) == "function")
            or (QDB and type(QDB.QueryQuestSingle) == "function")
        if not hasGet then
            return "missing", "Questie (and its QuestieDB data addon) is not loaded, so the Zone Feed is off. Your quest log still shows."
        end
        if L and type(L.RequireContract) == "function" then
            local ok, okContract, msg = pcall(L.RequireContract, ZF.ZONE_FEED_CONTRACT)
            if not ok or not okContract then
                return "outdated", "QuestieDB is too old or too new for the Zone Feed (needs contract " .. ZF.ZONE_FEED_CONTRACT .. "). " .. tostring(msg or "")
            end
        end
        local Q = rawget(_G, "Questie")
        if type(Q) == "table" and Q.started == false then
            return "loading", "Questie is still loading. The Zone Feed fills in when it is ready."
        end
        return "ok", nil
    end

    function A.Field(questID, key)
        local L = lib()
        if L and type(L.Quest) == "table" and type(L.Quest.Get) == "function" then
            return public(pcallVal(L.Quest.Get, questID, key))
        end
        local QDB = mod("QuestieDB")
        if QDB and type(QDB.QueryQuestSingle) == "function" then
            return public(pcallVal(QDB.QueryQuestSingle, questID, key))
        end
        return nil
    end

    function A.NpcField(npcID, key)
        local L = lib()
        if L and type(L.Npc) == "table" and type(L.Npc.Get) == "function" then
            return public(pcallVal(L.Npc.Get, npcID, key))
        end
        local QDB = mod("QuestieDB")
        if QDB and type(QDB.QueryNPCSingle) == "function" then
            return public(pcallVal(QDB.QueryNPCSingle, npcID, key))
        end
        return nil
    end

    function A.ObjectField(objectID, key)
        local L = lib()
        if L and type(L.Object) == "table" and type(L.Object.Get) == "function" then
            return public(pcallVal(L.Object.Get, objectID, key))
        end
        local QDB = mod("QuestieDB")
        if QDB and type(QDB.QueryObjectSingle) == "function" then
            return public(pcallVal(QDB.QueryObjectSingle, objectID, key))
        end
        return nil
    end

    -- Quest IDs to scan. Prefers Questie Journey's zone map (built at login and
    -- already filtered to this race and class); else every quest ID in the database.
    -- Returns an array of IDs and a short label of where they came from.
    function A.QuestIDs()
        local J = mod("QuestieJourney")
        if J and type(J.zoneMap) == "table" and next(J.zoneMap) ~= nil then
            local out, seen = {}, {}
            for _, set in pairs(J.zoneMap) do
                if type(set) == "table" then
                    for qid in pairs(set) do
                        if type(qid) == "number" and not seen[qid] then
                            seen[qid] = true
                            out[#out + 1] = qid
                        end
                    end
                end
            end
            return out, "Questie Journey zone map"
        end
        local L = lib()
        if L and type(L.Quest) == "table" and type(L.Quest.GetAllIds) == "function" then
            local ids = pcallVal(L.Quest.GetAllIds)
            if type(ids) == "table" then
                local out = {}
                for _, qid in ipairs(ids) do
                    out[#out + 1] = qid
                end
                return out, "LibQuestieDB quest IDs"
            end
        end
        local QDB = mod("QuestieDB")
        if QDB and type(QDB.QuestPointers) == "table" then
            local out = {}
            for qid in pairs(QDB.QuestPointers) do
                out[#out + 1] = qid
            end
            return out, "QuestieDB quest pointers"
        end
        return {}, "none"
    end

    -- Questie area ID for a game uiMapID, or nil.
    function A.AreaForUiMap(uiMapID)
        local Z = mod("ZoneDB")
        if not (Z and type(Z.GetAreaIdByUiMapId) == "function") or not uiMapID then
            return nil
        end
        return asNumber(pcallVal(Z.GetAreaIdByUiMapId, Z, uiMapID))
    end

    function A.UiMapForArea(areaID)
        local Z = mod("ZoneDB")
        if not (Z and type(Z.GetUiMapIdByAreaId) == "function") or not areaID then
            return nil
        end
        return asNumber(pcallVal(Z.GetUiMapIdByAreaId, Z, areaID))
    end

    -- Parent zone of a sub-area (a town inside a zone), or the area itself.
    function A.ZoneArea(areaID)
        areaID = asNumber(areaID)
        if not areaID or areaID <= 0 then
            return nil
        end
        local Z = mod("ZoneDB")
        if Z and type(Z.GetParentZoneId) == "function" then
            local parent = asNumber(pcallVal(Z.GetParentZoneId, Z, areaID))
            if parent and parent > 0 then
                return parent
            end
        end
        return areaID
    end

    -- true / false when Questie can tell, nil when it cannot.
    function A.RaceClassOk(questID)
        local P = mod("QuestiePlayer")
        local races = A.Field(questID, "requiredRaces")
        local classes = A.Field(questID, "requiredClasses")
        if P and type(P.HasRequiredRace) == "function" and type(P.HasRequiredClass) == "function" then
            local okR = pcallVal(P.HasRequiredRace, races)
            local okC = pcallVal(P.HasRequiredClass, classes)
            if okR == nil or okC == nil then
                return nil
            end
            return (okR and okC) and true or false
        end
        -- No QuestiePlayer: accept only "anyone" or exactly this faction's mask.
        local L = lib()
        local masks = L and L.Enum and L.Enum.factionRaceMasks
        local faction = public(pcallVal(UnitFactionGroup, "player"))
        local raceOk = (not races) or races == 0
            or (type(masks) == "table" and faction and masks[faction] == races)
        local classOk = (not classes) or classes == 0
        return (raceOk and classOk) and true or false
    end

    -- Questie's own eligibility check (prereqs, breadcrumbs, exclusives, rep,
    -- profession, class, race, hidden and blacklisted quests). nil if unavailable.
    function A.IsDoable(questID)
        local QDB = mod("QuestieDB")
        if not (QDB and type(QDB.IsDoable) == "function") then
            return nil
        end
        local ok, v = pcall(QDB.IsDoable, questID)
        if not ok then
            return nil
        end
        return v and true or false
    end

    -- true when Questie says this quest level is gray for the character.
    function A.IsTrivial(questLevel)
        local QDB = mod("QuestieDB")
        if QDB and type(QDB.IsTrivial) == "function" then
            local ok, v = pcall(QDB.IsTrivial, questLevel)
            if ok then
                return v and true or false
            end
        end
        return nil
    end

    -- XP the character gets now, and where the number came from.
    function A.RewardXP(questID)
        local X = mod("QuestXP")
        if X and type(X.GetQuestLogRewardXP) == "function" and type(X.db) == "table" then
            local ok, xp = pcall(X.GetQuestLogRewardXP, X, questID, false)
            xp = ok and asNumber(xp) or nil
            if xp and xp > 0 then
                return xp, "Questie XP"
            end
        end
        local L = lib()
        local sup = L and type(L.Support) == "table" and type(L.Support.Get) == "function" and pcallVal(L.Support.Get, "QuestXP")
        local row = type(sup) == "table" and type(sup.db) == "table" and sup.db[questID]
        if type(row) == "table" and asNumber(row[2]) and row[2] > 0 then
            return row[2], "Questie base XP"
        end
        return nil, nil
    end

    -- Game quest tag through Questie's corrected wrapper: "elite", "dungeon",
    -- "raid" or nil.
    function A.Tag(questID)
        local QDB = mod("QuestieDB")
        if not (QDB and type(QDB.GetQuestTagInfo) == "function") then
            return nil
        end
        local tagID = asNumber(pcallVal(QDB.GetQuestTagInfo, questID))
        if tagID == 1 then
            return "elite"
        elseif tagID == 81 then
            return "dungeon"
        elseif tagID == 62 or tagID == 88 or tagID == 89 then
            return "raid"
        end
        return nil
    end

    -- Quest giver: { npc or object ID, name, zone area ID, x, y (0-100) } or nil
    -- when the quest only starts from an item.
    function A.Giver(questID)
        local startedBy = A.Field(questID, "startedBy")
        if type(startedBy) ~= "table" then
            return nil
        end
        local function fromSpawns(spawns)
            if type(spawns) ~= "table" then
                return nil
            end
            for areaID, points in pairs(spawns) do
                areaID = asNumber(areaID)
                if areaID and type(points) == "table" and type(points[1]) == "table" then
                    return areaID, asNumber(points[1][1]), asNumber(points[1][2])
                end
            end
            return nil
        end
        local npcID = firstId(startedBy[1])
        if npcID then
            local areaID, x, y = fromSpawns(A.NpcField(npcID, "spawns"))
            local name = A.NpcField(npcID, "name")
            return { npc = npcID, name = type(name) == "string" and name or nil, area = areaID, x = x, y = y }
        end
        local objID = firstId(startedBy[2])
        if objID then
            local areaID, x, y = fromSpawns(A.ObjectField(objID, "spawns"))
            local name = A.ObjectField(objID, "name")
            return { object = objID, name = type(name) == "string" and name or nil, area = areaID, x = x, y = y }
        end
        return nil
    end

    -- Quest finisher: { npc or object ID, name, zone area ID } for the first NPC or
    -- object that turns the quest in, or nil.
    function A.Finisher(questID)
        local finishedBy = A.Field(questID, "finishedBy")
        if type(finishedBy) ~= "table" then
            return nil
        end
        local function firstArea(spawns)
            if type(spawns) == "table" then
                for areaID in pairs(spawns) do
                    return asNumber(areaID)
                end
            end
            return nil
        end
        local npcID = firstId(finishedBy[1])
        if npcID then
            local name = A.NpcField(npcID, "name")
            return { npc = npcID, name = type(name) == "string" and name or nil, area = firstArea(A.NpcField(npcID, "spawns")) }
        end
        local objID = firstId(finishedBy[2])
        if objID then
            local name = A.ObjectField(objID, "name")
            return { object = objID, name = type(name) == "string" and name or nil, area = firstArea(A.ObjectField(objID, "spawns")) }
        end
        return nil
    end

    function A.ItemField(itemID, key)
        local L = lib()
        if L and type(L.Item) == "table" and type(L.Item.Get) == "function" then
            return public(pcallVal(L.Item.Get, itemID, key))
        end
        local QDB = mod("QuestieDB")
        if QDB and type(QDB.QueryItemSingle) == "function" then
            return public(pcallVal(QDB.QueryItemSingle, itemID, key))
        end
        return nil
    end

    -- Map points ({ map = uiMapID, x, y } as 0-1) for objective n of a quest,
    -- read-only (0.5.0, NAV-Q). First Questie's own per-objective spawn list for
    -- a quest in the log, then the database objectives (creatures, objects, item
    -- drops, kill credit) matched to the objective text by name. A single-entry
    -- quest with a single objective needs no name match. Otherwise no match means
    -- no points: never guesses. Returns points (maybe empty) and a source label.
    function A.ObjectivePoints(questID, objNum, objText, objCount)
        local CAP, NPC_CAP = 300, 30
        local out = {}
        local function addSpawns(spawns)
            if type(spawns) ~= "table" then
                return
            end
            for areaID, pts in pairs(spawns) do
                local uiMap = A.UiMapForArea(asNumber(areaID))
                if uiMap and type(pts) == "table" then
                    for _, pt in ipairs(pts) do
                        if #out >= CAP then
                            return
                        end
                        local px = type(pt) == "table" and asNumber(pt[1])
                        local py = type(pt) == "table" and asNumber(pt[2])
                        if px and py and px >= 0 and py >= 0 then
                            local map, x, y = normalizePoint(uiMap, px / 100, py / 100)
                            if map then
                                out[#out + 1] = { map = map, x = x, y = y }
                            end
                        end
                    end
                end
            end
        end
        local P = mod("QuestiePlayer")
        local q = P and type(P.currentQuestlog) == "table" and P.currentQuestlog[questID]
        local obj = type(q) == "table" and type(q.Objectives) == "table" and q.Objectives[objNum]
        if type(obj) == "table" and type(obj.spawnList) == "table" then
            for _, sp in pairs(obj.spawnList) do
                if type(sp) == "table" then
                    addSpawns(sp.Spawns)
                end
                if #out >= CAP then
                    break
                end
            end
            if #out > 0 then
                return out, "Questie objective spawns"
            end
        end
        local objectives = A.Field(questID, "objectives")
        if type(objectives) ~= "table" then
            return out, nil
        end
        local entries = {}
        local function ids(v)
            local list = {}
            if type(v) == "table" then
                for _, id in pairs(v) do
                    id = asNumber(id)
                    if id then
                        list[#list + 1] = id
                    end
                end
            else
                local id = asNumber(v)
                if id then
                    list[1] = id
                end
            end
            return list
        end
        for _, e in pairs(type(objectives[1]) == "table" and objectives[1] or {}) do
            local id = type(e) == "table" and asNumber(e[1])
            if id then
                entries[#entries + 1] = { name = A.NpcField(id, "name"), alt = e[2], npcs = { id }, objs = {}, cls = "creature" }
            end
        end
        for _, e in pairs(type(objectives[2]) == "table" and objectives[2] or {}) do
            local id = type(e) == "table" and asNumber(e[1])
            if id then
                entries[#entries + 1] = { name = A.ObjectField(id, "name"), alt = e[2], npcs = {}, objs = { id }, cls = "object" }
            end
        end
        for _, e in pairs(type(objectives[3]) == "table" and objectives[3] or {}) do
            local id = type(e) == "table" and asNumber(e[1])
            if id then
                entries[#entries + 1] = { name = A.ItemField(id, "name"), alt = e[2],
                    npcs = ids(A.ItemField(id, "npcDrops")), objs = ids(A.ItemField(id, "objectDrops")), cls = "item" }
            end
        end
        for _, e in pairs(type(objectives[5]) == "table" and objectives[5] or {}) do
            if type(e) == "table" then
                local list = ids(e[1])
                local base = asNumber(e[2])
                if base then
                    table.insert(list, 1, base)
                end
                local nm = base and A.NpcField(base, "name") or nil
                entries[#entries + 1] = { name = nm, alt = e[3], npcs = list, objs = {}, cls = "creature" }
            end
        end
        local text = string.lower(tostring(objText or ""))
        local function matches(e)
            for _, nm in ipairs({ e.name, e.alt }) do
                if type(nm) == "string" and nm ~= "" and text ~= "" and string.find(text, string.lower(nm), 1, true) then
                    return true
                end
            end
            return false
        end
        local pick = {}
        for _, e in ipairs(entries) do
            if matches(e) then
                pick[#pick + 1] = e
            end
        end
        if #pick == 0 and #entries == 1 and (objCount or 1) == 1 then
            pick[1] = entries[1]
        end
        -- What the objective is and, for an item, the first mob or object it comes from.
        local info
        if pick[1] then
            info = { cls = pick[1].cls }
            if pick[1].cls == "item" then
                local first = pick[1].npcs[1] and A.NpcField(pick[1].npcs[1], "name") or (pick[1].objs[1] and A.ObjectField(pick[1].objs[1], "name"))
                info.from = type(first) == "string" and first or nil
            end
        end
        for _, e in ipairs(pick) do
            for k, id in ipairs(e.npcs) do
                if k > NPC_CAP or #out >= CAP then
                    break
                end
                addSpawns(A.NpcField(id, "spawns"))
            end
            for k, id in ipairs(e.objs) do
                if k > NPC_CAP or #out >= CAP then
                    break
                end
                addSpawns(A.ObjectField(id, "spawns"))
            end
        end
        if #out > 0 then
            return out, "QuestieDB objective spawns", info
        end
        return out, nil
    end

    -- Forget cached module handles (after a Questie reload or a failed lookup).
    function A.Reset()
        mods = {}
    end
end

-- Hunting goal for the optimizer: "xp" (default) or "rep" with a faction ID.
-- Stored in settings (Ed's preference, not Questie data).
function ZF.zoneFeedGoal()
    local s = db().settings
    local goal = s.zoneFeedGoal
    local faction = tonumber(s.zoneFeedGoalFaction)
    if goal == "rep" and faction then
        return "rep", faction
    end
    return "xp", nil
end

-- Faction IDs and names from Questie's own constants (QuestieDB corrections enum
-- factions.lua, Classic section). Used when GetFactionInfoByID gives nothing.
ZF.FACTION_NAMES = {
    [21] = "Booty Bay", [47] = "Ironforge", [54] = "Gnomeregan Exiles", [59] = "Thorium Brotherhood",
    [67] = "Horde", [68] = "Undercity", [69] = "Darnassus", [70] = "Syndicate", [72] = "Stormwind",
    [76] = "Orgrimmar", [81] = "Thunder Bluff", [87] = "Bloodsail Buccaneers",
    [92] = "Gelkis Clan Centaur", [93] = "Magram Clan Centaur", [169] = "Steamwheedle Cartel",
    [270] = "Zandalar Tribe", [349] = "Ravenholdt", [369] = "Gadgetzan", [469] = "Alliance",
    [470] = "Ratchet", [509] = "The League of Arathor", [510] = "The Defilers",
    [529] = "Argent Dawn", [530] = "Darkspear Trolls", [576] = "Timbermaw Hold", [577] = "Everlook",
    [589] = "Wintersaber Trainers", [609] = "Cenarion Circle", [729] = "Frostwolf Clan",
    [730] = "Stormpike Guard", [749] = "Hydraxian Waterlords", [809] = "Shen'dralar",
    [889] = "Warsong Outriders", [890] = "Silverwing Sentinels", [909] = "Darkmoon Faire",
    [910] = "Brood of Nozdormu",
}

function ZF.zoneFeedFactionName(factionID)
    if not factionID then
        return nil
    end
    if type(GetFactionInfoByID) == "function" then
        local name = public(pcallVal(GetFactionInfoByID, factionID))
        if type(name) == "string" and name ~= "" then
            return name
        end
    end
    return ZF.FACTION_NAMES[factionID] or ("faction " .. tostring(factionID))
end

-- Match a typed faction name against the character's reputation list.
function ZF.zoneFeedFactionByName(text)
    text = questZoneKey(text)
    if not text then
        return nil
    end
    local n = asNumber(tonumber(text))
    if n then
        return n
    end
    if type(GetNumFactions) ~= "function" or type(GetFactionInfo) ~= "function" then
        return nil
    end
    local count = public(pcallVal(GetNumFactions)) or 0
    for row = 1, count do
        local r = { pcall(GetFactionInfo, row) }
        if r[1] then
            local name = public(r[2])
            local isHeader = public(r[10])
            local factionID = public(r[15])
            if type(name) == "string" and not isHeader and factionID then
                local k = questZoneKey(name)
                if k == text or (k and string.sub(k, 1, #text) == text) then
                    return factionID, name
                end
            end
        end
    end
    return nil
end

function ZF.zoneFeedAreaName(areaID)
    if not areaID then
        return nil
    end
    if C_Map and type(C_Map.GetAreaInfo) == "function" then
        local name = public(pcallVal(C_Map.GetAreaInfo, areaID))
        if type(name) == "string" and name ~= "" then
            return name
        end
    end
    return nil
end

-- Level-based XP guess for quests with no Questie XP row. Shape of the classic
-- curve, scaled by the same level-gap rule Questie uses on Forever (100/80/60/50%).
function ZF.zoneFeedEstimateXP(questLevel, playerLevel)
    local q = tonumber(questLevel) or playerLevel
    local base = 40 + q * q * 2.6
    local mult = 2 * (q - playerLevel) + 20
    if mult < 5 then
        mult = 5
    elseif mult > 10 then
        mult = 10
    end
    return math.floor(base * mult / 10 / 5) * 5
end

function ZF.zoneFeedObjectiveCount(objectives)
    local n = 0
    if type(objectives) ~= "table" then
        return 0
    end
    for _, group in pairs(objectives) do
        if type(group) == "table" then
            for _, entry in pairs(group) do
                if type(entry) == "table" then
                    n = n + 1
                end
            end
        end
    end
    return n
end

function ZF.zoneFeedPlayerSpot()
    if not (C_Map and C_Map.GetBestMapForUnit) then
        return nil
    end
    local uiMap = public(pcallVal(C_Map.GetBestMapForUnit, "player"))
    if not uiMap then
        return nil
    end
    local x, y
    if C_Map.GetPlayerMapPosition then
        local pos = pcallVal(C_Map.GetPlayerMapPosition, uiMap, "player")
        if type(pos) == "table" and pos.GetXY then
            local ok, px, py = pcall(pos.GetXY, pos)
            if ok then
                x, y = public(px), public(py)
            end
        end
    end
    return uiMap, x, y
end

-- Session-only state. Never saved.
ZF.zoneFeedCache = {
    catalog = nil,      -- array of { id, zone, req, lvl, max }
    catalogSource = nil,
    building = false,
    buildPos = 0,
    buildIDs = nil,
    result = nil,       -- last ranked result
    signature = nil,
    status = nil,
    statusMsg = nil,
    pickup = {},        -- questID -> giver info (or false)
    finish = {},        -- questID -> { stop, who } turn-in spot (or false)
    cont = {},          -- uiMapID -> continent map ID (or false)
    spf = {},           -- "fromMap>toMap" -> minutes from Shortest Path Forever (session only)
}

ZF.RUN_YARDS_PER_MIN = 450       -- about 7.5 yards a second on foot
ZF.OTHER_CONTINENT_MIN = 22      -- boat or zeppelin wait plus the ride, then walking
ZF.TURN_IN_MIN = 1               -- talking to the finisher

function ZF.mapName(uiMap)
    if not (C_Map and C_Map.GetMapInfo) or not uiMap then
        return nil
    end
    local info = pcallVal(C_Map.GetMapInfo, uiMap)
    local name = type(info) == "table" and public(info.name) or nil
    return type(name) == "string" and name or nil
end

-- Continent map ID above a uiMapID (mapType 2), or nil.
function ZF.mapContinent(uiMap)
    local cache = ZF.zoneFeedCache.cont
    if not uiMap or not (C_Map and C_Map.GetMapInfo) then
        return nil
    end
    if cache[uiMap] ~= nil then
        return cache[uiMap] or nil
    end
    local id, hops, found = uiMap, 0, false
    while id and id ~= 0 and hops < 8 do
        local info = pcallVal(C_Map.GetMapInfo, id)
        if type(info) ~= "table" then
            break
        end
        if public(info.mapType) == 2 then
            found = id
            break
        end
        id = public(info.parentMapID)
        hops = hops + 1
    end
    cache[uiMap] = found
    return found or nil
end

-- World position in yards (plus the instance/continent ID) for a map point, or nil.
function ZF.worldPos(uiMap, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) or not (uiMap and x and y) then
        return nil
    end
    local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(x, y))
    if not ok or type(pos) ~= "table" then
        return nil
    end
    local wx, wy
    if type(pos.GetXY) == "function" then
        local okXY, a, b = pcall(pos.GetXY, pos)
        if okXY then
            wx, wy = a, b
        end
    else
        wx, wy = pos.x, pos.y
    end
    wx, wy = public(wx), public(wy)
    if type(wx) ~= "number" or type(wy) ~= "number" then
        return nil
    end
    return wx, wy, public(inst)
end

-- Minutes to get from the player to a map point (fractions 0-1). Order of trust:
-- same map (map distance), Shortest Path Forever's own Estimate (only with the
-- integration on, out of combat, a few asks per refresh, cached per map pair),
-- world-position distance on one continent, a flat charge for another continent.
-- Returns minutes and how it was worked out.
function ZF.travelMinutes(ctx, toMap, tx, ty)
    if not (toMap and tx and ty and ctx and ctx.uiMap and ctx.px and ctx.py) then
        return 8, "guess"
    end
    if toMap == ctx.uiMap then
        local dx, dy = tx - ctx.px, ty - ctx.py
        return 1 + math.sqrt(dx * dx + dy * dy) * 3, "here"
    end
    local cont1, cont2 = ZF.mapContinent(ctx.uiMap), ZF.mapContinent(toMap)
    local fx, fy, finst = ZF.worldPos(ctx.uiMap, ctx.px, ctx.py)
    local gx, gy, ginst = ZF.worldPos(toMap, tx, ty)
    local other = (finst ~= nil and ginst ~= nil and finst ~= ginst) or (cont1 ~= nil and cont2 ~= nil and cont1 ~= cont2)
    local key = tostring(ctx.uiMap) .. ">" .. tostring(toMap)
    local cache = ZF.zoneFeedCache.spf
    if cache[key] == nil and (ctx.spfBudget or 0) > 0 and not (InCombatLockdown and InCombatLockdown()) then
        local api = spfApi()
        if api and type(api.Estimate) == "function" then
            ctx.spfBudget = ctx.spfBudget - 1
            local ok, secs = pcall(api.Estimate, ctx.uiMap, ctx.px, ctx.py, toMap, tx, ty)
            secs = ok and public(secs) or nil
            if type(secs) == "number" and secs > 0 and secs < 86400 then
                cache[key] = secs / 60 + 0.5
            else
                cache[key] = false
            end
        end
    end
    if cache[key] then
        return cache[key], other and "other continent" or "Shortest Path Forever"
    end
    if other then
        return ZF.OTHER_CONTINENT_MIN, "other continent"
    end
    if fx and gx then
        local dx, dy = gx - fx, gy - fy
        return 0.5 + math.sqrt(dx * dx + dy * dy) / ZF.RUN_YARDS_PER_MIN, "same continent"
    end
    if cont1 and cont2 then
        return 8, "same continent (rough)"
    end
    return 10, "guess"
end

-- Repaints the quest log panel (only while it is showing) when the catalog is ready.
function ZF.zoneFeedRefreshQuestLog()
    if Questmeister and Questmeister.RefreshQuestLog then
        Questmeister.RefreshQuestLog()
    end
end

function ZF.zoneFeedBuildStep()
    local c = ZF.zoneFeedCache
    local ids = c.buildIDs
    if not ids then
        c.building = false
        return
    end
    local last = math.min(#ids, c.buildPos + ZF.ZONE_FEED_BATCH)
    for n = c.buildPos + 1, last do
        local qid = ids[n]
        local zos = asNumber(QuestieFeedAdapter.Field(qid, "zoneOrSort"))
        local lvl = asNumber(QuestieFeedAdapter.Field(qid, "questLevel"))
        local req = asNumber(QuestieFeedAdapter.Field(qid, "requiredLevel"))
        local maxL = asNumber(QuestieFeedAdapter.Field(qid, "requiredMaxLevel"))
        c.catalogDraft[#c.catalogDraft + 1] = {
            id = qid,
            zone = (zos and zos > 0) and QuestieFeedAdapter.ZoneArea(zos) or nil,
            sort = zos,
            req = req or 0,
            lvl = lvl or req or 0,
            max = maxL or 0,
        }
    end
    c.buildPos = last
    if last >= #ids then
        c.catalog = c.catalogDraft
        c.catalogDraft = nil
        c.buildIDs = nil
        c.building = false
        c.signature = nil
        log("Zone Feed catalog ready: " .. tostring(#c.catalog) .. " quests from " .. tostring(c.catalogSource))
        ZF.zoneFeedRefreshQuestLog()
        return
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, ZF.zoneFeedBuildStep)
    else
        ZF.zoneFeedBuildStep()
    end
end

-- Start the time-sliced catalog build once per session (or after Questie loads).
function ZF.zoneFeedEnsureCatalog()
    local c = ZF.zoneFeedCache
    if c.catalog or c.building then
        return c.catalog ~= nil
    end
    local ids, source = QuestieFeedAdapter.QuestIDs()
    if type(ids) ~= "table" or #ids == 0 then
        return false
    end
    c.building = true
    c.buildIDs = ids
    c.buildPos = 0
    c.catalogDraft = {}
    c.catalogSource = source
    if C_Timer and C_Timer.After then
        C_Timer.After(0, ZF.zoneFeedBuildStep)
    else
        ZF.zoneFeedBuildStep()
    end
    return c.catalog ~= nil
end

function ZF.zoneFeedCompletedSet()
    local set, count = {}, 0
    local ids = C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs and pcallVal(C_QuestLog.GetAllCompletedQuestIDs)
    if type(ids) == "table" then
        for _, id in ipairs(ids) do
            id = public(id)
            if id then
                set[id] = true
                count = count + 1
            end
        end
        return set, count, true
    end
    return set, 0, false
end

function ZF.zoneFeedIsCompleted(qid, completed, haveList)
    if completed[qid] then
        return true
    end
    if not haveList and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        return public(pcallVal(C_QuestLog.IsQuestFlaggedCompleted, qid)) and true or false
    end
    return false
end

function ZF.zoneFeedGrayLevel(playerLevel)
    if playerLevel <= 5 then
        return 0
    elseif playerLevel <= 39 then
        return playerLevel - math.floor(playerLevel / 10) - 5
    end
    return playerLevel - math.floor(playerLevel / 5) - 1
end

-- Prereq checks used only when Questie's IsDoable is unavailable.
function ZF.zoneFeedPrereqsOk(qid, completed, inLog)
    local F = QuestieFeedAdapter.Field
    local single = F(qid, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
        local any = false
        for _, p in ipairs(single) do
            if completed[p] then
                any = true
            end
        end
        if not any then
            return false, "earlier quest not done"
        end
    end
    local group = F(qid, "preQuestGroup")
    if type(group) == "table" then
        for _, p in ipairs(group) do
            if p > 0 and not completed[p] then
                return false, "earlier quests not done"
            end
        end
    end
    local excl = F(qid, "exclusiveTo")
    if type(excl) == "table" then
        for _, p in ipairs(excl) do
            if completed[p] or inLog[p] then
                return false, "an exclusive quest is done or in the log"
            end
        end
    end
    local nextQ = F(qid, "nextQuestInChain")
    if nextQ and nextQ > 0 and (completed[nextQ] or inLog[nextQ]) and F(qid, "breadcrumbForQuestId") == nextQ then
        return false, "breadcrumb no longer needed"
    end
    local parent = F(qid, "parentQuest")
    if parent and parent > 0 and not inLog[parent] then
        return false, "needs its parent quest in the log"
    end
    if F(qid, "requiredSkill") then
        return false, "needs a profession"
    end
    local minRep = F(qid, "requiredMinRep")
    if type(minRep) == "table" and (tonumber(minRep[2]) or 0) > 0 then
        return false, "needs reputation"
    end
    return true
end

-- Full eligibility for one quest. Returns ok, reason.
function ZF.zoneFeedEligible(entry, ctx)
    local qid = entry.id
    if ctx.inLog[qid] then
        return false, "already in your quest log"
    end
    if ZF.zoneFeedIsCompleted(qid, ctx.completed, ctx.haveCompletedList) then
        return false, "already completed"
    end
    local lvl = ctx.level
    local req = entry.req or 0
    if req > lvl then
        return false, "needs level " .. tostring(req)
    end
    if (entry.max or 0) > 0 and lvl > entry.max then
        return false, "you are above its level cap " .. tostring(entry.max)
    end
    local ql = entry.lvl or req
    if ql >= lvl + 5 then
        return false, "red (level " .. tostring(ql) .. "), too hard for now"
    end
    if ql > 0 then
        local trivial = QuestieFeedAdapter.IsTrivial(ql)
        if trivial == nil then
            trivial = ql < ctx.gray
        end
        if trivial then
            return false, "gray (too low for XP)"
        end
    end
    local rc = QuestieFeedAdapter.RaceClassOk(qid)
    if rc == false then
        return false, "wrong race or class"
    end
    if (entry.sort or 0) < 0 then
        -- 0.5.0: Pick Up is geographic zones only. Holiday, class and profession
        -- quests (negative zoneOrSort) never enter the zone tree, even when
        -- Questie's IsDoable says they are available.
        return false, "class, profession or holiday quest (kept out of Pick Up)"
    end
    local doable = QuestieFeedAdapter.IsDoable(qid)
    if doable == false then
        return false, "Questie says not available yet (earlier quest, reputation, profession or hidden)"
    elseif doable == nil then
        local ok, why = ZF.zoneFeedPrereqsOk(qid, ctx.completed, ctx.inLog)
        if not ok then
            return false, why
        end
    end
    return true
end

-- Optimizer score for one eligible quest. Reuses eliteGoesLast and the dungeon
-- setting from the pick list. XP per estimated minute, travel included; the
-- hunting goal (reputation for a faction) can lift quests that pay that faction.
function ZF.zoneFeedScore(entry, ctx)
    local qid = entry.id
    local xp, xpSource = QuestieFeedAdapter.RewardXP(qid)
    local estimated = false
    if not xp then
        xp = ZF.zoneFeedEstimateXP(entry.lvl, ctx.level)
        estimated = true
        xpSource = "level estimate"
    end
    local giver = ZF.zoneFeedCache.pickup[qid]
    if giver == nil then
        giver = QuestieFeedAdapter.Giver(qid) or false
        ZF.zoneFeedCache.pickup[qid] = giver
    end
    if not giver then
        return nil, "starts from an item drop (no giver to route to)"
    end
    local zone = (giver.area and QuestieFeedAdapter.ZoneArea(giver.area)) or entry.zone
    local tag = QuestieFeedAdapter.Tag(qid)
    if (tag == "dungeon" or tag == "raid") and not dungeonQuestsIncluded() then
        return nil, "dungeon or raid quest (Include dungeon and raid quests is off)"
    end
    local objectives = ZF.zoneFeedObjectiveCount(QuestieFeedAdapter.Field(qid, "objectives"))
    -- 0.6.3: the formula time is blended with what Ed's characters really took
    -- (NAV.QT), or scaled by the account-wide speed factor when this quest has no samples.
    local formulaMin = (objectives == 0) and 2 or (3 + objectives * 3)
    local minutes, timeSrc, timeRuns, timeFactor = formulaMin, "estimate", 0, nil
    if NAV.QT and NAV.QT.minutesFor then
        local okQ, qm, qs, qn, qf = pcall(NAV.QT.minutesFor, qid, formulaMin)
        if okQ and qm then
            minutes, timeSrc, timeRuns, timeFactor = qm, qs, qn, qf
        end
    end
    local here = zone and ctx.zoneArea and zone == ctx.zoneArea
    local giverMap = giver.area and QuestieFeedAdapter.UiMapForArea(giver.area)
    local travel, travelHow = ZF.travelMinutes(ctx, giverMap, giver.x and giver.x / 100, giver.y and giver.y / 100)
    if travelHow == "guess" and here then
        travel = 2
    end
    minutes = minutes + travel
    local xpPerMin = xp / minutes
    local score = xpPerMin
    local repText
    local reps = QuestieFeedAdapter.Field(qid, "reputationReward")
    local goalRep = 0
    if type(reps) == "table" then
        for _, pair in ipairs(reps) do
            if type(pair) == "table" and tonumber(pair[2]) and pair[2] > 0 then
                if ctx.goal == "rep" and pair[1] == ctx.goalFaction then
                    goalRep = goalRep + pair[2]
                end
                if not repText then
                    repText = string.format("+%d %s", pair[2], tostring(ZF.zoneFeedFactionName(pair[1])))
                end
            end
        end
    end
    if ctx.goal == "rep" then
        if goalRep > 0 then
            score = goalRep * 10 / minutes + xpPerMin * 0.1
            repText = string.format("+%d %s", goalRep, tostring(ZF.zoneFeedFactionName(ctx.goalFaction)))
        else
            score = xpPerMin * 0.1
        end
    end
    if estimated then
        score = score * 0.8 -- a guessed XP number counts for less than Questie's
    end
    local hard = (entry.lvl or 0) >= ctx.level + 3
    if hard then
        score = score * 0.6
    end
    local elite = (tag == "elite")
    if elite and eliteGoesLast(entry.lvl) then
        score = score * 0.3
    end
    local next1 = QuestieFeedAdapter.Field(qid, "nextQuestInChain")
    local opensChain = next1 and next1 > 0
    if opensChain then
        score = score * 1.1
    end
    local reasonParts = {}
    reasonParts[#reasonParts + 1] = string.format("%s%d XP", estimated and "~" or "", xp)
    reasonParts[#reasonParts + 1] = string.format("~%d min (%s)", math.floor(minutes + 0.5), NAV.QT.label(timeSrc, timeRuns, timeFactor))
    reasonParts[#reasonParts + 1] = string.format("%d XP/min", math.floor(xpPerMin + 0.5))
    if travelHow == "other continent" then
        reasonParts[#reasonParts + 1] = "other continent"
    end
    if repText then
        reasonParts[#reasonParts + 1] = repText
    end
    if hard then
        reasonParts[#reasonParts + 1] = "hard, level " .. tostring(entry.lvl)
    end
    if opensChain then
        reasonParts[#reasonParts + 1] = "opens a chain"
    end
    return {
        timeSrc = timeSrc,
        timeRuns = timeRuns,
        timeFactor = timeFactor,
        questID = qid,
        title = tostring(QuestieFeedAdapter.Field(qid, "name") or ("Quest " .. tostring(qid))),
        level = entry.lvl,
        reqLevel = entry.req,
        zoneArea = zone,
        zone = ZF.zoneFeedAreaName(zone),
        giver = giver,
        xp = xp,
        xpSource = xpSource,
        minutes = minutes,
        travel = travel,
        travelHow = travelHow,
        score = score,
        isElite = elite,
        tag = tag,
        reason = table.concat(reasonParts, ", "),
        available = true,
    }
end

-- A quest in the log that is ready to turn in (questReadyForTurnIn), scored in the
-- same units as the picks: reward XP over minutes. Minutes are the trip to the
-- finisher (turnInStopFor: Questie finishedBy, then ForeverDB) plus a minute to
-- hand in. No objective time. Returns the record, or nil.
function ZF.zoneFeedTurnInRec(row, ctx)
    local qid = asNumber(row and row.questID)
    if not qid then
        return nil
    end
    local F = QuestieFeedAdapter.Field
    local title = tostring(row.title or F(qid, "name") or ("Quest " .. tostring(qid)))
    local qlevel = asNumber(row.level)
    if not qlevel or qlevel <= 0 then
        qlevel = asNumber(F(qid, "questLevel")) or ctx.level
    end
    local xp, xpSource = QuestieFeedAdapter.RewardXP(qid)
    local estimated = false
    if not xp then
        xp = ZF.zoneFeedEstimateXP(qlevel, ctx.level)
        estimated = true
        xpSource = "level estimate"
    end
    local c = ZF.zoneFeedCache
    local fin = c.finish[qid]
    if fin == nil then
        local okS, stop = pcall(turnInStopFor, qid, title)
        fin = { stop = (okS and stop) or false, who = QuestieFeedAdapter.Finisher(qid) or false }
        c.finish[qid] = fin
    end
    local stop = fin.stop or nil
    local travel, how
    if stop then
        travel, how = ZF.travelMinutes(ctx, asNumber(stop.map), asNumber(stop.x), asNumber(stop.y))
    else
        travel, how = 3, "guess"
    end
    local minutes = travel + ZF.TURN_IN_MIN
    local xpPerMin = xp / minutes
    local score = xpPerMin
    local repText, goalRep = nil, 0
    local reps = F(qid, "reputationReward")
    if type(reps) == "table" then
        for _, pair in ipairs(reps) do
            if type(pair) == "table" and tonumber(pair[2]) and pair[2] > 0 then
                if ctx.goal == "rep" and pair[1] == ctx.goalFaction then
                    goalRep = goalRep + pair[2]
                end
                if not repText then
                    repText = string.format("+%d %s", pair[2], tostring(ZF.zoneFeedFactionName(pair[1])))
                end
            end
        end
    end
    if ctx.goal == "rep" then
        if goalRep > 0 then
            score = goalRep * 10 / minutes + xpPerMin * 0.1
            repText = string.format("+%d %s", goalRep, tostring(ZF.zoneFeedFactionName(ctx.goalFaction)))
        else
            score = xpPerMin * 0.1
        end
    end
    if estimated then
        score = score * 0.8
    end
    local who = fin.who and fin.who.name or nil
    local zoneName = (stop and ZF.mapName(asNumber(stop.map))) or (fin.who and ZF.zoneFeedAreaName(fin.who.area)) or nil
    local where
    if who and zoneName then
        where = string.format("turn in at %s, %s", who, zoneName)
    elseif who or zoneName then
        where = "turn in at " .. tostring(who or zoneName)
    else
        where = "turn in (spot not known, will route to the giver)"
    end
    local parts = { where, string.format("%s%d XP", estimated and "~" or "", xp), string.format("~%d min", math.floor(minutes + 0.5)),
        string.format("%d XP/min", math.floor(xpPerMin + 0.5)) }
    if how == "other continent" then
        parts[#parts + 1] = "other continent"
    end
    if repText then
        parts[#parts + 1] = repText
    end
    return {
        questID = qid,
        title = title,
        level = qlevel,
        xp = xp,
        xpSource = xpSource,
        minutes = minutes,
        travel = travel,
        travelHow = how,
        score = score,
        isElite = row.isElite and true or false,
        reason = table.concat(parts, ", "),
        turnin = true,
        row = row,
        finisher = who,
        finisherZone = zoneName,
    }
end

-- Builds (or returns the cached) ranked feed. Returns a result table:
-- { status, message, current = { rows }, others = { { zone, rows } }, zoneArea, considered }
function ZF.zoneFeedCompute(logRows)
    local c = ZF.zoneFeedCache
    local status, msg = QuestieFeedAdapter.Status()
    c.status, c.statusMsg = status, msg
    if status ~= "ok" then
        if status ~= "loading" then
            QuestieFeedAdapter.Reset()
        end
        return { status = status, message = msg, current = {}, others = {} }
    end
    if InCombatLockdown and InCombatLockdown() and c.result then
        return c.result -- no Questie reads in combat; show the last ranking
    end
    if not ZF.zoneFeedEnsureCatalog() then
        return { status = "building", message = "Zone Feed is reading Questie's quest list. It fills in within a few seconds.", current = {}, others = {} }
    end
    local level = playerLevelNow()
    local inLog = {}
    local logSig = {}
    for _, row in ipairs(logRows or {}) do
        if row.questID then
            inLog[row.questID] = true
            logSig[#logSig + 1] = tostring(row.questID) .. (questReadyForTurnIn(row) and "r" or "")
        end
    end
    table.sort(logSig)
    local completed, completedCount, haveList = ZF.zoneFeedCompletedSet()
    local uiMap, px, py = ZF.zoneFeedPlayerSpot()
    local zoneArea = QuestieFeedAdapter.ZoneArea(QuestieFeedAdapter.AreaForUiMap(uiMap))
    local goal, goalFaction = ZF.zoneFeedGoal()
    local spot = (px and py) and (tostring(math.floor(px * 10)) .. "," .. tostring(math.floor(py * 10))) or "?"
    local sig = table.concat({
        level, completedCount, table.concat(logSig, ","), tostring(zoneArea), tostring(uiMap), spot, goal, tostring(goalFaction),
        tostring(dungeonQuestsIncluded()), tostring(gearSafeForElites()), tostring(NAV.QT and NAV.QT.rev or 0),
    }, "|")
    if c.result and c.signature == sig then
        return c.result
    end
    local ctx = {
        level = level,
        gray = ZF.zoneFeedGrayLevel(level),
        inLog = inLog,
        completed = completed,
        haveCompletedList = haveList,
        zoneArea = zoneArea,
        uiMap = uiMap,
        px = px,
        py = py,
        goal = goal,
        goalFaction = goalFaction,
        spfBudget = 6,
    }
    local byZone = {}
    local considered = 0
    for _, entry in ipairs(c.catalog) do
        -- cheap level range first, so the full check only runs on real candidates
        if (entry.req or 0) <= level and (entry.lvl or 0) >= ctx.gray - 1 then
            local ok = ZF.zoneFeedEligible(entry, ctx)
            if ok then
                considered = considered + 1
                local rec = ZF.zoneFeedScore(entry, ctx)
                if rec and rec.zoneArea then
                    local list = byZone[rec.zoneArea]
                    if not list then
                        list = {}
                        byZone[rec.zoneArea] = list
                    end
                    list[#list + 1] = rec
                end
            end
        end
    end
    local function rankList(list)
        table.sort(list, function(a, b)
            if a.score ~= b.score then
                return a.score > b.score
            end
            return a.questID < b.questID
        end)
        for n, rec in ipairs(list) do
            rec.rank = n
        end
    end
    local current = {}
    local others = {}
    for area, list in pairs(byZone) do
        rankList(list)
        if area == zoneArea then
            current = list
        else
            others[#others + 1] = { zoneArea = area, zone = ZF.zoneFeedAreaName(area) or ("Zone " .. tostring(area)), rows = list, best = list[1].score }
        end
    end
    table.sort(others, function(a, b)
        if a.best ~= b.best then
            return a.best > b.best
        end
        return tostring(a.zone) < tostring(b.zone)
    end)
    -- Ready-to-turn-in log quests, grouped by the zone header they sit under.
    local turnins = {}
    for _, row in ipairs(logRows or {}) do
        local key = row.questID and questZoneKey(row.zone)
        if key and questReadyForTurnIn(row) then
            local okT, rec = pcall(ZF.zoneFeedTurnInRec, row, ctx)
            if okT and rec then
                local list = turnins[key]
                if not list then
                    list = {}
                    turnins[key] = list
                end
                list[#list + 1] = rec
            end
        end
    end
    for _, list in pairs(turnins) do
        table.sort(list, function(a, b)
            if a.score ~= b.score then
                return a.score > b.score
            end
            return a.questID < b.questID
        end)
    end
    local result = {
        status = "ok",
        turnins = turnins,
        current = current,
        others = others,
        zoneArea = zoneArea,
        zone = ZF.zoneFeedAreaName(zoneArea),
        considered = considered,
        goal = goal,
        goalFaction = goalFaction,
        source = c.catalogSource,
    }
    c.result = result
    c.signature = sig
    return result
end

function ZF.zoneFeedOn()
    return settingOn("zoneFeed", true)
end

-- Explains, for one quest ID, every Zone Feed check. Prints to chat.
function ZF.zoneFeedExplain(qid)
    local P = "|cff88ccffQuestmeister|r "
    qid = asNumber(qid)
    if not qid then
        print(P .. "usage: /questmeister feed why <questID>")
        return
    end
    local status, msg = QuestieFeedAdapter.Status()
    if status ~= "ok" then
        print(P .. "Zone Feed: " .. tostring(msg))
        return
    end
    local F = QuestieFeedAdapter.Field
    local name = F(qid, "name")
    if not name then
        print(P .. "quest " .. tostring(qid) .. " is not in Questie's database")
        return
    end
    local zos = asNumber(F(qid, "zoneOrSort"))
    local entry = {
        id = qid,
        zone = (zos and zos > 0) and QuestieFeedAdapter.ZoneArea(zos) or nil,
        sort = zos,
        req = asNumber(F(qid, "requiredLevel")) or 0,
        lvl = asNumber(F(qid, "questLevel")) or 0,
        max = asNumber(F(qid, "requiredMaxLevel")) or 0,
    }
    local inLog = {}
    local logRowsNow = readLiveQuestLog()
    for _, row in ipairs(logRowsNow) do
        inLog[row.questID] = true
    end
    local completed, _, haveList = ZF.zoneFeedCompletedSet()
    local level = playerLevelNow()
    local uiMap, px, py = ZF.zoneFeedPlayerSpot()
    local goal, goalFaction = ZF.zoneFeedGoal()
    local ctx = {
        level = level, gray = ZF.zoneFeedGrayLevel(level), inLog = inLog, completed = completed,
        haveCompletedList = haveList, zoneArea = QuestieFeedAdapter.ZoneArea(QuestieFeedAdapter.AreaForUiMap(uiMap)),
        uiMap = uiMap, px = px, py = py, goal = goal, goalFaction = goalFaction, spfBudget = 2,
    }
    print(string.format("%s%s (%d): level %d, needs %d, quest zone %s", P, tostring(name), qid, entry.lvl, entry.req, tostring(ZF.zoneFeedAreaName(entry.zone) or entry.zone or "none")))
    if inLog[qid] then
        local logRow
        for _, row in ipairs(logRowsNow) do
            if row.questID == qid then
                logRow = row
            end
        end
        if logRow and questReadyForTurnIn(logRow) then
            local rec = ZF.zoneFeedTurnInRec(logRow, ctx)
            if rec then
                print(string.format("%sin your log and ready to turn in. %s (XP from %s). Score %.1f, ranked ahead of pickups in its zone.", P, rec.reason, tostring(rec.xpSource), rec.score))
            end
        else
            print(P .. "in your quest log, not ready to turn in")
        end
        return
    end
    local ok, why = ZF.zoneFeedEligible(entry, ctx)
    if not ok then
        print(P .. "not recommended: " .. tostring(why))
        return
    end
    local rec, whyNot = ZF.zoneFeedScore(entry, ctx)
    if not rec then
        print(P .. "eligible but not listed: " .. tostring(whyNot))
        return
    end
    print(string.format("%seligible. Giver %s in %s. %s (XP from %s). Score %.1f.", P,
        tostring(rec.giver and rec.giver.name or "?"), tostring(rec.zone or "?"), rec.reason, tostring(rec.xpSource), rec.score))
end

-- Cuts a string to n bytes with "..." without splitting a UTF-8 character.
function ZF.truncate(str, n)
    str = tostring(str or "")
    if not n or #str <= n then
        return str
    end
    local cut = n - 3
    while cut > 1 do
        local b = string.byte(str, cut + 1)
        if b and b >= 128 and b < 192 then
            cut = cut - 1
        else
            break
        end
    end
    return string.sub(str, 1, cut) .. "..."
end

-- Two pieces for a recommendation: the title line (gold rank, cyan title, tags)
-- and the reason. rank is the position on the list as shown. maxTitle cuts a
-- long title (the panel rows); chat passes nil.
function ZF.zoneFeedRowParts(rec, rank, maxTitle)
    local tags
    if rec.turnin then
        tags = " |cffffd100[Turn in]|r"
    else
        tags = " |cff1eff00[Available]|r"
    end
    if rec.isElite then
        tags = tags .. " |cffff8000[ELITE]|r"
    end
    if rec.tag == "dungeon" then
        tags = tags .. " [Dungeon]"
    elseif rec.tag == "raid" then
        tags = tags .. " [Raid]"
    end
    local head = string.format("|cffffd100#%d|r  |cff88ccffL%s  %s (%s)|r%s",
        rank or 0, tostring(rec.level or "?"), ZF.truncate(rec.title, maxTitle), tostring(rec.questID), tags)
    return head, tostring(rec.reason or "")
end

function ZF.zoneFeedRowText(rec, rank)
    local head, reason = ZF.zoneFeedRowParts(rec, rank, nil)
    return head .. "  " .. reason
end

-- "3 in log, 1 to turn in, 5 to pick up" for a zone group.
function ZF.zoneFeedHeaderCounts(g)
    local turn, pick = 0, 0
    for _, rec in ipairs(g.recs or {}) do
        if rec.turnin then
            turn = turn + 1
        else
            pick = pick + 1
        end
    end
    local text = string.format("%d in log", g.logCount or #g.rows)
    if turn > 0 then
        text = text .. string.format(", %d to turn in", turn)
    end
    if pick > 0 then
        text = text .. string.format(", %d to pick up", pick)
    end
    return text
end

-- Route a recommendation to its quest giver (never to a turn-in: it is not in
-- the log). Same SPF gate as the quest log rows.
function ZF.routeZoneFeedRow(rec)
    if type(rec) ~= "table" then
        return nil
    end
    local title = tostring(rec.title or ("Quest " .. tostring(rec.questID or "?")))
    if not settingOn("shortestPathIntegration", false) then
        print("|cff88ccffQuestmeister|r turn on Shortest Path Forever integration on the settings panel to route.")
        return nil
    end
    if not spfApi() then
        print("|cff88ccffQuestmeister|r Shortest Path Forever is not loaded, or it has no Navigate API.")
        return nil
    end
    local giverTitle = title .. " (giver)"
    local stop = questGiverStop(rec.questID)
    local source = "QuestieDB quest giver"
    if not stop then
        stop = qfSeenGiverStop(rec.questID, giverTitle)
        source = "ForeverDB qfSeen quest giver"
    end
    if not stop then
        print(string.format("|cff88ccffQuestmeister|r no verified giver location for %s (%s). Not inventing a route.", title, tostring(rec.questID)))
        return nil
    end
    stop.title = giverTitle
    local accepted, whyNav = Questmeister.RouteTo(stop)
    if accepted then
        print(string.format("|cff88ccffQuestmeister|r routing to %s (%s) on map %s at %.1f, %.1f (%s)",
            giverTitle, tostring(rec.questID), tostring(stop.map), (tonumber(stop.x) or 0) * 100, (tonumber(stop.y) or 0) * 100, source))
    else
        print("|cff88ccffQuestmeister|r " .. tostring(whyNav or "Shortest Path Forever did not accept that route."))
    end
    return accepted
end

-- Adds the ranked Zone Feed list to each zone group from rankQuestZones: ready
-- turn-ins first (Ed's rule), then the best pickups. Elites follow the Show elite
-- quests box. Ranks are the position on the list as shown, so hidden elites leave
-- no gaps. A turn-in moved into the list is taken out of that group's plain log
-- rows. Returns pickups shown, elite pickups hidden, the result, turn-ins shown.
function ZF.zoneFeedMergeGroups(groups, logRows, showElites, candidates)
    for _, g in ipairs(groups) do
        g.logCount = #g.rows
    end
    if not ZF.zoneFeedOn() then
        return 0, 0, nil, 0
    end
    local result = ZF.zoneFeedCompute(logRows)
    if result.status ~= "ok" then
        return 0, 0, result, 0
    end
    local picksShown, hidden, turnShown = 0, 0, 0
    local byKey = {}
    local currentGroup
    for _, g in ipairs(groups) do
        if g.key and g.key ~= "" then
            byKey[g.key] = g
        end
        if g.current then
            currentGroup = g
        end
    end
    -- 0.2.6.1: suppressed quests drop out here, after the cache, so a new suppression
    -- shows at once and the cached ranking is never edited.
    local SUP = QM.SUPPRESS
    local function pickable(list)
        return SUP and SUP.filter(list) or list
    end
    local picksBy = {}
    if currentGroup then
        picksBy[currentGroup] = pickable(result.current)
    end
    local shownZones = 0
    for _, z in ipairs(result.others) do
        if shownZones >= (ZF.otherZonesOverride or ZF.ZONE_FEED_OTHER_ZONES) then
            break
        end
        local visible = false
        local zrows = pickable(z.rows)
        for _, rec in ipairs(zrows) do
            if showElites or not rec.isElite then
                visible = true
                break
            end
        end
        if visible then
            local k = questZoneKey(z.zone)
            local g = k and byKey[k]
            if not g then
                g = { zone = z.zone, key = k or "", rows = {}, feedOnly = true, logCount = 0 }
                groups[#groups + 1] = g
                if k then
                    byKey[k] = g
                end
            end
            if g ~= currentGroup then
                picksBy[g] = zrows
                shownZones = shownZones + 1
            end
        end
    end
    for _, g in ipairs(groups) do
        local cap = (g == currentGroup) and ZF.ZONE_FEED_TOP_CURRENT or ZF.ZONE_FEED_TOP_OTHER
        local list, moved = {}, {}
        local mine = {}
        for _, rec in ipairs(result.turnins[g.key] or {}) do
            mine[#mine + 1] = rec
        end
        if g == currentGroup then
            -- A ready turn-in whose finisher is in this zone also shows here, even
            -- when the quest log files it under another zone's header.
            for key, recs in pairs(result.turnins) do
                if key ~= g.key then
                    for _, rec in ipairs(recs) do
                        local here = g.key ~= "" and g.key or questZoneKey(g.zone)
                        if here and questZoneKey(rec.finisherZone) == here then
                            mine[#mine + 1] = rec
                        end
                    end
                end
            end
            table.sort(mine, function(a, b)
                if a.score ~= b.score then
                    return a.score > b.score
                end
                return a.questID < b.questID
            end)
        end
        for _, rec in ipairs(mine) do
            if (showElites or not rec.isElite) and #list < cap then
                list[#list + 1] = rec
                if questZoneKey(rec.row and rec.row.zone) == g.key then
                    moved[rec.questID] = true
                    turnShown = turnShown + 1
                end
            end
        end
        for _, rec in ipairs(picksBy[g] or {}) do
            if rec.isElite and not showElites then
                hidden = hidden + 1
            elseif #list < cap then
                list[#list + 1] = rec
                picksShown = picksShown + 1
            end
        end
        if #list > 0 then
            g.recs = list
        end
        if next(moved) ~= nil then
            local kept = {}
            for _, row in ipairs(g.rows) do
                if not moved[row.questID] then
                    kept[#kept + 1] = row
                end
            end
            g.rows = kept
        end
    end
    return picksShown, hidden, result, turnShown
end

function ZF.printZoneFeed()
    local P = "|cff88ccffQuestmeister|r "
    if not ZF.zoneFeedOn() then
        print(P .. "Zone Feed is off. /questmeister feed on turns it on.")
        return
    end
    local groups, _label, _shown, _hidden, _showElites, _pick, _all, picks, feedHidden, result, turnN = ZF.prepareGroups()
    if not result or result.status ~= "ok" then
        print(P .. "Zone Feed: " .. tostring(result and result.message or "not ready"))
        return
    end
    local goalText = "XP"
    if result.goal == "rep" then
        goalText = "reputation with " .. tostring(ZF.zoneFeedFactionName(result.goalFaction))
    end
    print(string.format("%sZone Feed, hunting %s. %d to turn in, %d to pick up (%d quests you can take now, from %s)%s.", P, goalText,
        turnN or 0, picks or 0, result.considered or 0, tostring(result.source),
        (feedHidden or 0) > 0 and string.format(", %d elite picks hidden", feedHidden) or ""))
    for _, g in ipairs(groups) do
        if g.recs and #g.recs > 0 then
            print("|cffffd100" .. tostring(g.zone) .. "  " .. ZF.zoneFeedHeaderCounts(g) .. (g.current and "  - current zone" or "") .. "|r")
            for i, rec in ipairs(g.recs) do
                print("    " .. ZF.zoneFeedRowText(rec, i))
            end
        elseif g.current then
            print("|cffffd100" .. tostring(g.zone) .. "  " .. ZF.zoneFeedHeaderCounts(g) .. "  - current zone|r")
            print("    nothing to turn in or pick up here at your level")
        end
    end
end

-- Forget the ranked result when something that changes it happens.
ZF.zoneFeedEvents = CreateFrame("Frame")
for _, eventName in ipairs({ "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA", "UPDATE_FACTION" }) do
    pcall(ZF.zoneFeedEvents.RegisterEvent, ZF.zoneFeedEvents, eventName)
end
ZF.zoneFeedEvents:SetScript("OnEvent", function()
    ZF.zoneFeedCache.signature = nil
end)

Questmeister = Questmeister or {}
Questmeister.ZoneFeed = function()
    return ZF.zoneFeedCompute(readLiveQuestLog())
end
Questmeister.ZoneFeedAdapter = QuestieFeedAdapter
-- Route to the Nth entry on the current zone's ranked list: the giver for a
-- pickup, the finisher for a ready turn-in (through the quest log route path).
Questmeister.RouteZoneFeedPick = function(n)
    local groups, _a, _b, _c, _d, _e, _f, _g, _h, result = ZF.prepareGroups()
    if not result or result.status ~= "ok" then
        print("|cff88ccffQuestmeister|r Zone Feed: " .. tostring(result and result.message or "not ready"))
        return nil
    end
    local cur
    for _, g in ipairs(groups) do
        if g.current then
            cur = g
        end
    end
    local rec = cur and cur.recs and cur.recs[tonumber(n) or 0]
    if not rec then
        print("|cff88ccffQuestmeister|r no Zone Feed entry #" .. tostring(n) .. " in this zone")
        return nil
    end
    if rec.turnin and rec.row then
        return routeQuestLogRow(rec.row)
    end
    return ZF.routeZoneFeedRow(rec)
end


-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.QuestieFeedAdapter = QuestieFeedAdapter
QM.ZF = ZF
