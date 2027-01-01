-- Questmeister ZoneFeed.lua.
local _, QM = ...
local NAV, asNumber, db, dungeonQuestsIncluded, eliteGoesLast, firstId = QM.NAV, QM.asNumber, QM.db, QM.dungeonQuestsIncluded, QM.eliteGoesLast, QM.firstId
local gearSafeForElites, log, normalizePoint, pcallVal, playerLevelNow, public = QM.gearSafeForElites, QM.log, QM.normalizePoint, QM.pcallVal, QM.playerLevelNow, QM.public
local questReadyForTurnIn, questZoneKey, readLiveQuestLog, routeQuestLogRow = QM.questReadyForTurnIn, QM.questZoneKey, QM.readLiveQuestLog, QM.routeQuestLogRow
local settingOn, turnInStopFor = QM.settingOn, QM.turnInStopFor

local ZF = {} -- Zone Feed namespace (one local: the main chunk is near the 200-local limit)

-- Zone Feed (0.4.0). Essential (Dec 2 2026). The zone list now also shows
-- quests the character can pick up but has not accepted, ranked by the optimizer,
-- for the current zone first and then the best other zones. Quest facts come
-- from our own compiled tables (QM.Data.Own). Results live in a
-- session-only memory cache (ZF.zoneFeedCache) and are never written to QUESTMEISTER_DB.
-- Quest facts come from our own compiled tables. Clicking a recommendation routes to the
-- quest giver through Questmeister.RouteTo.
ZF.ZONE_FEED_CONTRACT = 5
ZF.ZONE_FEED_TOP_CURRENT = 8      -- recommendations shown for the current zone
ZF.ZONE_FEED_TOP_OTHER = 3        -- recommendations per other zone
ZF.ZONE_FEED_OTHER_ZONES = 4      -- other zones shown
ZF.ZONE_FEED_BATCH = 400          -- quest IDs scanned per frame while building the catalog


-- Hunting goal for the optimizer: "xp" (default) or "rep" with a faction ID.
-- Stored in settings (a preference).
function ZF.zoneFeedGoal()
    local s = db().settings
    local goal = s.zoneFeedGoal
    local faction = tonumber(s.zoneFeedGoalFaction)
    if goal == "rep" and faction then
        return "rep", faction
    end
    return "xp", nil
end

-- Faction IDs and names (game faction enum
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

-- Level-based XP guess for quests with no compiled XP row. Shape of the classic
-- curve, scaled by the level-gap rule used on Forever (100/80/60/50%).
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
-- same map (map distance), world-position distance on one continent, a flat charge
-- for another continent. Returns minutes and how it was worked out.
function ZF.travelMinutes(ctx, toMap, tx, ty)
    if not (toMap and tx and ty and ctx and ctx.uiMap and ctx.px and ctx.py) then
        return 8, "guess"
    end
    local cont1, cont2 = ZF.mapContinent(ctx.uiMap), ZF.mapContinent(toMap)
    local fx, fy, finst = ZF.worldPos(ctx.uiMap, ctx.px, ctx.py)
    local gx, gy, ginst = ZF.worldPos(toMap, tx, ty)
    local other = (finst ~= nil and ginst ~= nil and finst ~= ginst) or (cont1 ~= nil and cont2 ~= nil and cont1 ~= cont2)
    if other then
        return ZF.OTHER_CONTINENT_MIN, "other continent"
    end
    -- Real walk time when the cache already holds it. Pending, combat, or no path
    -- keeps the previous same-map or straight-line estimate.
    local TT = QM.TravelTime
    if TT and TT.Minutes then
        local walked = TT.Minutes(
            { map = ctx.uiMap, x = ctx.px, y = ctx.py },
            { map = toMap, x = tx, y = ty })
        if type(walked) == "number" then
            return walked, "walk"
        end
    end
    if toMap == ctx.uiMap then
        local dx, dy = tx - ctx.px, ty - ctx.py
        return 1 + math.sqrt(dx * dx + dy * dy) * 3, "here"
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
    local Own = QM.Data and QM.Data.Own
    if not ids or not (Own and Own.HasData()) then
        c.building = false
        return
    end
    local last = math.min(#ids, c.buildPos + ZF.ZONE_FEED_BATCH)
    for n = c.buildPos + 1, last do
        local qid = ids[n]
        local f = Own.Facts(qid)
        if f then
            local giverMap = f.giver and f.giver.uiMapId or nil
            local map = giverMap or f.questZone or (f.turnIn and f.turnIn.uiMapId) or nil
            c.catalogDraft[#c.catalogDraft + 1] = {
                id = qid,
                zone = map,
                uiMapId = map,
                req = f.requiredLevel or 0,
                lvl = f.level or f.requiredLevel or 0,
                max = 0,
                available = f.available,
            }
        end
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

-- Build the catalog from our Tier 1 compiled tables (QM.Data.Own).
function ZF.zoneFeedEnsureCatalog()
    local c = ZF.zoneFeedCache
    if c.catalog or c.building then
        return c.catalog ~= nil
    end
    local Own = QM.Data and QM.Data.Own
    if not (Own and Own.HasData()) then
        return false
    end
    local ids = Own.AllQuestIds()
    if type(ids) ~= "table" or #ids == 0 then
        return false
    end
    c.building = true
    c.buildIDs = ids
    c.buildPos = 0
    c.catalogDraft = {}
    c.catalogSource = "Questmeister"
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

-- Same gray rule as Logic/Rules.lua: a quest is gray when level - quest level > grayCutoff.
-- Returns the lowest quest level that is not gray (callers compare quest level < this).
function ZF.zoneFeedGrayLevel(playerLevel)
    local Rules = QM.Logic and QM.Logic.Rules
    local cut = Rules and Rules.defaults and Rules.defaults.grayCutoff or 5
    return playerLevel - cut
end

-- Race-to-faction mapping lives in Data/Races.lua (QM.Data.Races).

-- Rebuild the catalog now. A catalog built while faction was unknown stored the
-- compiled Undercity zone on both-faction books, and the next compute must not reuse it.
function ZF.zoneFeedRebuildCatalog()
    local c = ZF.zoneFeedCache
    local Own = QM.Data and QM.Data.Own
    if not c or not (Own and Own.HasData and Own.HasData()) then
        return
    end
    local ids = Own.AllQuestIds and Own.AllQuestIds() or nil
    if type(ids) ~= "table" then
        return
    end
    local draft = {}
    for _, qid in ipairs(ids) do
        local f = Own.Facts(qid)
        if f then
            local giverMap = f.giver and f.giver.uiMapId or nil
            local map = giverMap or f.questZone or (f.turnIn and f.turnIn.uiMapId) or nil
            draft[#draft + 1] = {
                id = qid,
                zone = map,
                uiMapId = map,
                req = f.requiredLevel or 0,
                lvl = f.level or f.requiredLevel or 0,
                max = 0,
                available = f.available,
            }
        end
    end
    c.catalog = draft
    c.catalogDraft = nil
    c.buildIDs = nil
    c.building = false
    c.signature = nil
    c.result = nil
    c.finish = {}
end

-- Drop ranked pickups, turn-in stops, and class picks when the player side changes.
function ZF.zoneFeedForgetFaction()
    if ZF.zoneFeedCache then
        ZF.zoneFeedCache.signature = nil
        ZF.zoneFeedCache.result = nil
        ZF.zoneFeedCache.finish = {}
    end
    -- Rebuild only a catalog that is already built. A catalog still loading
    -- picks up the current faction when its own build finishes.
    if ZF.zoneFeedCache and ZF.zoneFeedCache.catalog and ZF.zoneFeedRebuildCatalog then
        ZF.zoneFeedRebuildCatalog()
    end
    local NAV = QM.NAV
    if NAV then
        NAV.finCache = {}
        NAV.whoCache = {}
        if NAV.TL then
            NAV.TL.classCache = nil
        end
    end
end

-- The player's faction ("A"/"H"), race token and class token, for eligibility.
-- Faction comes from UnitFactionGroup, then from the race token. Unknown stays unknown.
function ZF.zoneFeedPlayerIdentity()
    local fac = UnitFactionGroup and public(pcallVal(UnitFactionGroup, "player")) or nil
    local race = UnitRace and public(select(2, pcallVal(UnitRace, "player"))) or nil
    local class = UnitClass and public(select(2, pcallVal(UnitClass, "player"))) or nil
    local faction = fac == "Horde" and "H" or (fac == "Alliance" and "A" or nil)
    if not faction and QM.Data and QM.Data.Races and QM.Data.Races.sideOf then
        faction = QM.Data.Races.sideOf(race)
    end
    local Own = QM.Data and QM.Data.Own
    if Own and faction and Own.playerSide ~= faction then
        Own.playerSide = faction
        if Own.Reset then
            Own.Reset()
        end
        ZF.zoneFeedForgetFaction()
    end
    return faction, race, class
end

-- How many of a starter item the player holds. ctx.bags wins in tests; otherwise GetItemCount.
function ZF.starterItemCount(itemId, ctx)
    itemId = tonumber(itemId)
    if not itemId or itemId <= 0 then
        return 0
    end
    if ctx and type(ctx.bags) == "table" then
        return tonumber(ctx.bags[itemId]) or 0
    end
    if type(GetItemCount) == "function" then
        local n = public(pcallVal(GetItemCount, itemId))
        return tonumber(n) or 0
    end
    if C_Item and type(C_Item.GetItemCount) == "function" then
        local n = public(pcallVal(C_Item.GetItemCount, itemId))
        return tonumber(n) or 0
    end
    return 0
end

-- Compact signature of starter items currently in the bags. Used to skip Pick Up
-- refreshes when an ordinary bag move did not change any item-started quest.
function ZF.starterItemSignature()
    local starts = QM.Data and QM.Data.ItemStarts
    if type(starts) ~= "table" then
        return ""
    end
    local parts = {}
    for _, itemId in pairs(starts) do
        if type(itemId) == "number" and itemId > 0 then
            local n = ZF.starterItemCount(itemId)
            if n > 0 then
                parts[#parts + 1] = tostring(itemId) .. ":" .. tostring(n)
            end
        end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

-- Full eligibility for one quest using our Tier 1 tables and Logic/Eligible.lua.
-- Returns ok, reason.
function ZF.zoneFeedEligible(entry, ctx)
    local qid = entry.id
    if ctx.inLog[qid] then
        return false, "already in your quest log"
    end
    if ZF.zoneFeedIsCompleted(qid, ctx.completed, ctx.haveCompletedList) then
        return false, "already completed"
    end
    local Own = QM.Data and QM.Data.Own
    local f = Own and Own.Facts(qid) or nil
    local avail = (entry.available ~= nil) and entry.available or (f and f.available)
    if avail == "no" then
        return false, "not available"
    end
    -- Item-started / mob-drop quests have no stationary giver. Keep them out of Pick Up
    -- until the starter item is in the bags; once accepted they follow Questing / Turn In.
    if f and f.itemStarted then
        local itemId = f.sourceItemId
        if not itemId or ZF.starterItemCount(itemId, ctx) <= 0 then
            return false, "item-started"
        end
    end
    local lvl = ctx.level or 1
    local req = entry.req or (f and f.requiredLevel) or 0
    local Eligible = QM.Logic and QM.Logic.Eligible
    local faction, race, class = ctx.faction, ctx.race, ctx.class
    if faction == nil or race == nil or class == nil then
        local liveFaction, liveRace, liveClass = ZF.zoneFeedPlayerIdentity()
        faction = faction or liveFaction
        race = race or liveRace
        class = class or liveClass
    end
    if Eligible and Eligible.Check then
        local okE, whyE = Eligible.Check(
            { id = qid, minLevel = req, faction = f and f.faction, races = f and f.races, classes = f and f.classes },
            { level = lvl, completed = ctx.completed, faction = faction, race = race, class = class },
            { inLog = false }
        )
        if not okE then
            if whyE == "level" then return false, "needs level " .. tostring(req) end
            return false, tostring(whyE)
        end
    elseif req > lvl then
        return false, "needs level " .. tostring(req)
    end
    if (entry.max or 0) > 0 and lvl > entry.max then
        return false, "you are above its level cap " .. tostring(entry.max)
    end
    -- Prerequisites and exclusive quests, same rules as Logic/Rules.lua Rules.Check.
    if f then
        local done = ctx.completed or {}
        local function anyDone(list, set)
            for _, id in ipairs(list or {}) do
                if set[id] then return true end
            end
            return false
        end
        if f.prereqsAll then
            for _, id in ipairs(f.prereqsAll) do
                if not done[id] then return false, "prereq" end
            end
        end
        if f.prereqsAny and #f.prereqsAny > 0 and not anyDone(f.prereqsAny, done) then
            return false, "prereq"
        end
        if f.exclusive and (anyDone(f.exclusive, done) or anyDone(f.exclusive, ctx.inLog or {})) then
            return false, "exclusive"
        end
    end
    local ql = entry.lvl or (f and f.level) or req
    if ql >= lvl + 5 then
        return false, "red (level " .. tostring(ql) .. "), too hard for now"
    end
    if ql > 0 and ql < ctx.gray then
        return false, "gray (too low for XP)"
    end
    return true
end

-- Optimizer score for one eligible quest. Reuses eliteGoesLast and the dungeon
-- setting from the pick list. XP per estimated minute, travel included; the
-- hunting goal (reputation for a faction) can lift quests that pay that faction.
function ZF.zoneFeedScore(entry, ctx)
    local qid = entry.id
    local Own = QM.Data and QM.Data.Own
    local f = Own and Own.Facts(qid) or nil
    if not f then
        return nil, "not in Questmeister data"
    end
    local xp = f.xp
    local xpSource = "Questmeister data"
    local estimated = false
    if not xp or xp <= 0 then
        local Estimate = QM.Logic and QM.Logic.Estimate
        if Estimate and Estimate.CurrencyQuest and Estimate.CurrencyQuest(f) then
            -- Currency, repeatable and event turn-ins carry no XP in the data.
            xp = Estimate.CURRENCY_XP or 0
            xpSource = "no XP in Questmeister data"
        elseif Estimate and Estimate.EmptyShell and Estimate.EmptyShell(f) then
            xp = 0
            xpSource = "no XP and no objectives"
        else
            xp = ZF.zoneFeedEstimateXP(entry.lvl or f.level or ctx.level, ctx.level)
            estimated = true
            xpSource = "level estimate"
        end
    end
    local g = f.giver
    -- The Pendant of Myzrael has no single drop spot. List it in the current zone
    -- while the player holds it, without creating a pickup location.
    local heldWithoutSpot = qid == 635 and f.itemStarted and f.sourceItemId
        and (ctx.zoneArea or ctx.uiMap) and ZF.starterItemCount(f.sourceItemId, ctx) > 0
    if not heldWithoutSpot and not (g and g.uiMapId and g.x and g.y) then
        return nil, "no giver location in Questmeister data"
    end
    local giver, zone
    if heldWithoutSpot then
        zone = ctx.zoneArea or ctx.uiMap
    else
        giver = {
            uiMapId = g.uiMapId,
            map = g.uiMapId,
            x = g.x * 100,
            y = g.y * 100,
            name = g.name or g.actor,
        }
        zone = g.uiMapId or f.questZone or entry.zone
    end
    local tag = f.tag
    if (tag == "dungeon" or tag == "raid") and not dungeonQuestsIncluded() then
        return nil, "dungeon or raid quest (Include dungeon and raid quests is off)"
    end
    if tag == "pvp" then
        return nil, "PvP quest"
    end
    local objectives = type(f.objectives) == "table" and #f.objectives or 0
    local formulaMin = (objectives == 0) and 2 or (3 + objectives * 3)
    local minutes, timeSrc, timeRuns, timeFactor = formulaMin, "estimate", 0, nil
    if NAV.QT and NAV.QT.minutesFor then
        local okQ, qm, qs, qn, qf = pcall(NAV.QT.minutesFor, qid, formulaMin)
        if okQ and qm then
            minutes, timeSrc, timeRuns, timeFactor = qm, qs, qn, qf
        end
    end
    local here = zone and ctx.uiMap and zone == ctx.uiMap
    local travel, travelHow = 0, "here"
    if not heldWithoutSpot then
        travel, travelHow = ZF.travelMinutes(ctx, g.uiMapId, g.x, g.y)
    end
    if travelHow == "guess" and here then
        travel = 2
    end
    minutes = minutes + travel
    local xpPerMin = xp / minutes
    local score = xpPerMin
    if estimated then
        score = score * 0.8
    end
    local hard = (entry.lvl or 0) >= ctx.level + 3
    if hard then
        score = score * 0.6
    end
    -- Red quests (6 or more levels above the player) keep a small share, as in the optimizer.
    local EstimateR = QM.Logic and QM.Logic.Estimate
    if EstimateR and EstimateR.RedQuest and EstimateR.RedQuest({ level = entry.lvl or f.level }, ctx.level, false) then
        score = score * (EstimateR.RED_FACTOR or 0.1)
    end
    local elite = (tag == "elite")
    if elite and eliteGoesLast(entry.lvl) then
        score = score * 0.3
    end
    -- Guide favor: the same faded multiplier the optimizer applies to work time (Estimate.Favor).
    -- A populated table is active, so a quest with no row counts as absent from both guides.
    local favor, favorMul
    do
        local F = QM.Data and QM.Data.GuideFavor
        local Estimate = QM.Logic and QM.Logic.Estimate
        if F and Estimate and Estimate.Favor and type(F.rows) == "table" and F.Select then
            local active = #F.rows > 0
            -- No level filter: the row's own band drives the level fade in Estimate.Favor.
            local row = F.Select({ qid })[1]
            favor, _, favorMul = Estimate.Favor(row, ctx.level or 1, active, f.level)
            if type(favorMul) == "number" and favorMul > 0 then score = score * favorMul end
        end
    end
    local reasonParts = {}
    reasonParts[#reasonParts + 1] = string.format("%s%d XP", estimated and "~" or "", xp)
    reasonParts[#reasonParts + 1] = string.format("~%d min (%s)", math.floor(minutes + 0.5),
        (NAV.QT and NAV.QT.label) and NAV.QT.label(timeSrc, timeRuns, timeFactor) or tostring(timeSrc))
    reasonParts[#reasonParts + 1] = string.format("%d XP/min", math.floor(xpPerMin + 0.5))
    if travelHow == "other continent" then
        reasonParts[#reasonParts + 1] = "other continent"
    end
    if hard then
        reasonParts[#reasonParts + 1] = "hard, level " .. tostring(entry.lvl)
    end
    local zoneName = ZF.mapName(zone) or ("Zone " .. tostring(zone))
    return {
        timeSrc = timeSrc,
        timeRuns = timeRuns,
        timeFactor = timeFactor,
        questID = qid,
        title = tostring(f.name or ("Quest " .. tostring(qid))),
        level = entry.lvl or f.level,
        reqLevel = entry.req or f.requiredLevel,
        zoneArea = zone,
        uiMapId = zone,
        zone = zoneName,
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
-- finisher (turnInStopFor: our compiled turn-in spot) plus a minute to
-- hand in. No objective time. Returns the record, or nil.
function ZF.zoneFeedTurnInRec(row, ctx)
    local qid = asNumber(row and row.questID)
    if not qid then
        return nil
    end
    local Own = QM.Data and QM.Data.Own
    local f = Own and Own.Facts(qid) or nil
    local title = tostring(row.title or (f and f.name) or ("Quest " .. tostring(qid)))
    local qlevel = asNumber(row.level)
    if not qlevel or qlevel <= 0 then
        qlevel = (f and f.level) or ctx.level
    end
    local xp = f and f.xp or nil
    local xpSource = "Questmeister data"
    local estimated = false
    if not xp or xp <= 0 then
        xp = ZF.zoneFeedEstimateXP(qlevel, ctx.level)
        estimated = true
        xpSource = "level estimate"
    end
    local c = ZF.zoneFeedCache
    local fin = c.finish[qid]
    if fin == nil then
        local okS, stop = pcall(turnInStopFor, qid, title)
        fin = { stop = (okS and stop) or false, who = (f and f.turnIn) or false }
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
    if estimated then
        score = score * 0.8
    end
    local who = fin.who and (fin.who.name or fin.who.actor) or nil
    local zoneName = (stop and ZF.mapName(asNumber(stop.map))) or nil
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
    local Own = QM.Data and QM.Data.Own
    if not (Own and Own.HasData()) then
        c.status, c.statusMsg = "loading", "Questmeister data is still loading."
        return { status = "loading", message = c.statusMsg, current = {}, others = {} }
    end
    c.status, c.statusMsg = "ok", nil
    if InCombatLockdown and InCombatLockdown() and c.result then
        return c.result
    end
    if not ZF.zoneFeedEnsureCatalog() then
        return { status = "building", message = "Zone Feed is reading Questmeister's quest list. It fills in within a few seconds.", current = {}, others = {} }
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
    local zoneArea = uiMap
    local goal, goalFaction = ZF.zoneFeedGoal()
    local spot = (px and py) and (tostring(math.floor(px * 10)) .. "," .. tostring(math.floor(py * 10))) or "?"
    local sig = table.concat({
        level, completedCount, table.concat(logSig, ","), tostring(zoneArea), tostring(uiMap), spot, goal, tostring(goalFaction),
        tostring(dungeonQuestsIncluded()), tostring(gearSafeForElites()), tostring(NAV.QT and NAV.QT.rev or 0),
        ZF.starterItemSignature(), tostring(QM.TravelTime and QM.TravelTime.rev or 0),
        tostring(select(1, ZF.zoneFeedPlayerIdentity())), tostring(select(2, ZF.zoneFeedPlayerIdentity())),
        tostring(select(3, ZF.zoneFeedPlayerIdentity())),
    }, "|")
    if c.result and c.signature == sig then
        ZF.heldStarterSig = ZF.starterItemSignature()
        return c.result
    end
    local pFaction, pRace, pClass = ZF.zoneFeedPlayerIdentity()
    local ctx = {
        level = level,
        gray = ZF.zoneFeedGrayLevel(level),
        faction = pFaction, race = pRace, class = pClass,
        inLog = inLog,
        completed = completed,
        haveCompletedList = haveList,
        zoneArea = zoneArea,
        uiMap = uiMap,
        px = px,
        py = py,
        goal = goal,
        goalFaction = goalFaction,
    }
    local byZone = {}
    local considered = 0
    for _, entry in ipairs(c.catalog) do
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
            others[#others + 1] = { zoneArea = area, uiMapId = area, zone = ZF.mapName(area) or ("Zone " .. tostring(area)), rows = list, best = list[1].score }
        end
    end
    table.sort(others, function(a, b)
        if a.best ~= b.best then
            return a.best > b.best
        end
        return tostring(a.zone) < tostring(b.zone)
    end)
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
        uiMapId = uiMap,
        zone = ZF.mapName(uiMap),
        considered = considered,
        goal = goal,
        goalFaction = goalFaction,
        source = c.catalogSource,
    }
    c.result = result
    c.signature = sig
    ZF.heldStarterSig = ZF.starterItemSignature()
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
    local Own = QM.Data and QM.Data.Own
    if not (Own and Own.HasData()) then
        print(P .. "Zone Feed: Questmeister data is still loading.")
        return
    end
    local f = Own.Facts(qid)
    if not f then
        print(P .. "quest " .. tostring(qid) .. " is not in Questmeister's database")
        return
    end
    local name = f.name or ("Quest " .. tostring(qid))
    local entry = {
        id = qid,
        zone = (f.giver and f.giver.uiMapId) or f.questZone,
        req = f.requiredLevel or 0,
        lvl = f.level or 0,
        max = 0,
        available = f.available,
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
    local pFaction, pRace, pClass = ZF.zoneFeedPlayerIdentity()
    local ctx = {
        level = level, gray = ZF.zoneFeedGrayLevel(level), inLog = inLog, completed = completed,
        faction = pFaction, race = pRace, class = pClass,
        haveCompletedList = haveList, zoneArea = uiMap,
        uiMap = uiMap, px = px, py = py, goal = goal, goalFaction = goalFaction,
    }
    print(string.format("%s%s (%d): level %d, needs %d, quest zone %s", P, tostring(name), qid, entry.lvl, entry.req, tostring(ZF.mapName(entry.zone) or entry.zone or "none")))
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
-- the log). Same gate as the quest log rows.
function ZF.routeZoneFeedRow(rec)
    if type(rec) ~= "table" then
        return nil
    end
    local title = tostring(rec.title or ("Quest " .. tostring(rec.questID or "?")))
    local giverTitle = title .. " (giver)"
    local Own = QM.Data and QM.Data.Own
    local stop = Own and Own.GiverStop and Own.GiverStop(rec.questID, giverTitle) or nil
    local source = "Questmeister data"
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
        print("|cff88ccffQuestmeister|r " .. tostring(whyNav or "could not route to that quest."))
    end
    return accepted
end

-- Adds the ranked Zone Feed list to each zone group from rankQuestZones: ready
-- turn-ins first, then the best pickups. Elites follow the Show elite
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
for _, eventName in ipairs({ "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA", "UPDATE_FACTION", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGIN" }) do
    pcall(ZF.zoneFeedEvents.RegisterEvent, ZF.zoneFeedEvents, eventName)
end
-- ItemStarts.lua loads after this file, so the held-starter snapshot is taken
-- on the first bag event rather than at load.
ZF.heldStarterSig = nil
ZF.zoneFeedEvents:SetScript("OnEvent", function(_, event)
    if event == "BAG_UPDATE_DELAYED" then
        -- Ordinary bag moves do not change Pick Up. Refresh only when a starter
        -- item is gained or lost, so an open Three Lanes panel updates at once.
        local sig = ZF.starterItemSignature()
        if ZF.heldStarterSig ~= nil and sig == ZF.heldStarterSig then
            return
        end
        ZF.heldStarterSig = sig
        ZF.zoneFeedCache.signature = nil
        ZF.zoneFeedRefreshQuestLog()
        return
    end
    ZF.zoneFeedCache.signature = nil
end)

Questmeister = Questmeister or {}
Questmeister.ZoneFeed = function()
    return ZF.zoneFeedCompute(readLiveQuestLog())
end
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
QM.ZF = ZF

-- Optimizer candidates: drop quests the rules or eligibility reject, before the nearest-N cutoff.
function ZF.filterCandidates(list)
    local Own = QM.Data and QM.Data.Own
    local Logic = QM.Logic or {}
    local Rules, Eligible = Logic.Rules, Logic.Eligible
    if not (Own and Own.Facts) or type(list) ~= "table" then return list end
    local level = playerLevelNow()
    local completed = {}
    if ZF.zoneFeedCompletedSet then
        local ok, set = pcall(ZF.zoneFeedCompletedSet)
        if ok and type(set) == "table" then completed = set end
    end
    local inLog = {}
    local rows = QM.readLiveQuestLog and QM.readLiveQuestLog() or {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        if row.questID then inLog[row.questID] = true end
    end
    local faction, race, class = ZF.zoneFeedPlayerIdentity()
    local bags = {}
    local starts = QM.Data and QM.Data.ItemStarts
    if type(starts) == "table" then
        for _, itemId in pairs(starts) do
            if type(itemId) == "number" and itemId > 0 then
                bags[itemId] = ZF.starterItemCount(itemId)
            end
        end
    end
    local state = { level = level, completed = completed, inLog = inLog, bags = bags }
    local player = { level = level, completed = completed, faction = faction, race = race, class = class }
    local kept = {}
    for _, c in ipairs(list) do
        local f = Own.Facts(c.questId)
        local keep = f ~= nil
        if keep and Rules and Rules.Check then
            local rules = Rules.defaults
            if Rules.Merge then
                -- The player's "Show elite quests" setting decides whether elite quests stay candidates.
                local showElites = QM.eliteQuestsShown and QM.eliteQuestsShown() and true or false
                rules = Rules.Merge({ dungeons = dungeonQuestsIncluded and dungeonQuestsIncluded() or false,
                    groupElites = showElites })
            end
            keep = Rules.Check(f, state, rules) and true or false
        end
        if keep and Eligible and Eligible.Check and not inLog[c.questId] then
            keep = Eligible.Check({ id = c.questId, minLevel = f.requiredLevel, faction = f.faction,
                races = f.races, classes = f.classes, available = f.available }, player, { inLog = false }) and true or false
        end
        if keep then kept[#kept + 1] = c end
    end
    return kept
end
