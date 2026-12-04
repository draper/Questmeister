-- Questmeister TurnIns.lua (moved from GrokbotConnect.lua 0.6.10 lines 5374-5670; names changed and split edits listed in README).
local _, QM = ...
local QF_SEEN, asNumber, captureQuestLog, firstId, log, normalizePoint = QM.QF_SEEN, QM.asNumber, QM.captureQuestLog, QM.firstId, QM.log, QM.normalizePoint
local pcallVal, public, questGiverStop, settingOn, spawnStop, spfApi = QM.pcallVal, QM.public, QM.questGiverStop, QM.settingOn, QM.spawnStop, QM.spfApi

local function qfUnpoint(tok)
    if type(tok) ~= "string" or tok == "" then
        return nil
    end
    tok = tok:match("%S+")
    if not tok then
        return nil
    end
    local v = tonumber(tok, 36)
    if not v then
        return nil
    end
    local m = math.floor(v / 1000000)
    local r = v - m * 1000000
    return normalizePoint(m, math.floor(r / 1000) / 10, (r % 1000) / 10)
end

local function stopFromPoint(map, x, y, title)
    map, x, y = normalizePoint(map, x, y)
    if not map then
        return nil
    end
    return { map = map, x = x, y = y, title = title, kind = "quest" }
end

local function playerMapID()
    return asNumber(public(pcallVal(C_Map.GetBestMapForUnit, "player")))
end

local function firstIncompleteObjectiveIndex(row)
    if type(row) == "table" and type(row.objectives) == "table" then
        for idx, o in ipairs(row.objectives) do
            if not o.finished then
                return idx
            end
        end
    end
    return 1
end

local function qfSeenGiverStop(questID, title)
    local rec = QF_SEEN[questID]
    if type(rec) ~= "table" or type(rec.s) ~= "string" then
        return nil
    end
    local map, x, y = qfUnpoint(rec.s)
    return stopFromPoint(map, x, y, title)
end

local function qfSeenStop(questID, complete, objIndex, title)
    local rec = QF_SEEN[questID]
    if type(rec) ~= "table" then
        return nil
    end
    local tok
    if complete then
        tok = rec.e
    elseif type(rec.o) == "table" then
        tok = rec.o[objIndex or 1] or rec.o[1]
    end
    if type(tok) ~= "string" then
        return nil
    end
    local map, x, y = qfUnpoint(tok)
    return stopFromPoint(map, x, y, title)
end

local function questMapPoiStop(questID, title)
    if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then
        return nil
    end
    local mapID = playerMapID()
    if not mapID then
        return nil
    end
    local list = pcallVal(C_QuestLog.GetQuestsOnMap, mapID)
    if type(list) ~= "table" then
        return nil
    end
    for _, e in ipairs(list) do
        if type(e) == "table" and public(e.questID) == questID then
            return stopFromPoint(mapID, public(e.x), public(e.y), title)
        end
    end
    return nil
end

local function companionTurnInStop(questID, title)
    local comp = rawget(_G, "ForeverDB_Companion")
    if type(comp) ~= "table" or type(comp.questTurnIn) ~= "function" then
        return nil
    end
    local info = pcallVal(comp.questTurnIn, questID)
    if type(info) ~= "table" then
        return nil
    end
    return stopFromPoint(info.m or info.map or info.uiMapID, info.x, info.y, title)
end

local function questFinishStop(questID, title)
    questID = asNumber(questID)
    if not questID then
        return nil
    end
    local loader = rawget(_G, "QuestieLoader")
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local okDB, QuestieDB = pcall(loader.ImportModule, loader, "QuestieDB")
    if not okDB or type(QuestieDB) ~= "table" then
        return nil
    end
    local finishedBy = pcallVal(QuestieDB.QueryQuestSingle, questID, "finishedBy")
    if type(finishedBy) ~= "table" then
        return nil
    end
    local npcId = firstId(finishedBy[1])
    if npcId and type(QuestieDB.QueryNPCSingle) == "function" then
        local stop = spawnStop(pcallVal(QuestieDB.QueryNPCSingle, npcId, "spawns"), title)
        if stop then
            return stop
        end
    end
    local objId = firstId(finishedBy[2])
    if objId and type(QuestieDB.QueryObjectSingle) == "function" then
        local stop = spawnStop(pcallVal(QuestieDB.QueryObjectSingle, objId, "spawns"), title)
        if stop then
            return stop
        end
    end
    return nil
end

-- Turn-in routing (0.3.4). A quest that is in the log and is complete, or has no
-- objectives (a talk-to or delivery quest whose only step is reaching the ender),
-- routes to its finisher instead of its giver. Questie finishedBy is tried first,
-- then ForeverDB Companion and qfSeen. Every lookup is wrapped in pcall.
local function questReadyForTurnIn(row)
    if type(row) ~= "table" then
        return false
    end
    if row.isComplete then
        return true
    end
    if type(row.objectives) ~= "table" or #row.objectives == 0 then
        return true
    end
    return false
end

local function turnInStopFor(qid, title)
    qid = asNumber(qid)
    if not qid then
        return nil
    end
    local turnTitle = tostring(title or ("Quest " .. tostring(qid))) .. " (turn-in)"
    local ok, stop = pcall(questFinishStop, qid, turnTitle)
    if ok and stop then
        stop.source = "QuestieDB turn-in"
        return stop
    end
    ok, stop = pcall(companionTurnInStop, qid, turnTitle)
    if ok and stop then
        stop.source = "ForeverDB Companion turn-in"
        return stop
    end
    ok, stop = pcall(qfSeenStop, qid, true, nil, turnTitle)
    if ok and stop then
        stop.source = "ForeverDB qfSeen turn-in"
        return stop
    end
    return nil
end

-- Live quest log row for one quest ID, or nil when the quest is not in the log.
local function liveQuestRow(qid)
    qid = asNumber(qid)
    if not qid then
        return nil
    end
    local ok, rows = pcall(captureQuestLog)
    if not ok or type(rows) ~= "table" then
        return nil
    end
    for _, r in ipairs(rows) do
        if type(r) == "table" and r.questID == qid then
            return r
        end
    end
    return nil
end

-- Quest giver first (Questie startedBy, then ForeverDB qfSeen s=), except a quest that
-- is ready to turn in (see questReadyForTurnIn), which goes to the turn-in first.
-- Objective or turn-in only if no verified giver. Never invents a coordinate.
local function resolveQuestLogStop(row)
    if type(row) ~= "table" then
        return nil, "no quest"
    end
    local qid = asNumber(row.questID)
    if not qid then
        return nil, "no quest id"
    end
    local title = row.title or ("Quest " .. tostring(qid))
    local giverTitle = title .. " (giver)"
    if questReadyForTurnIn(row) then
        local ender = turnInStopFor(qid, title)
        if ender then
            return ender
        end
        log("no turn-in location for quest " .. tostring(qid) .. ", falling back to the quest giver")
    end
    local stop = questGiverStop(qid)
    if stop then
        stop.title = giverTitle
        stop.source = "QuestieDB quest giver"
        return stop
    end
    stop = qfSeenGiverStop(qid, giverTitle)
    if stop then
        stop.source = "ForeverDB qfSeen quest giver"
        return stop
    end
    if row.isComplete then
        local turnTitle = title .. " (turn-in)"
        local stop = companionTurnInStop(qid, turnTitle)
        if stop then
            stop.source = "ForeverDB Companion turn-in"
            return stop
        end
        stop = questFinishStop(qid, turnTitle)
        if stop then
            stop.source = "QuestieDB turn-in"
            return stop
        end
        stop = qfSeenStop(qid, true, nil, turnTitle)
        if stop then
            stop.source = "ForeverDB qfSeen turn-in"
            return stop
        end
        return nil, "no turn-in location in ForeverDB"
    end
    local objIndex = firstIncompleteObjectiveIndex(row)
    local stop = questMapPoiStop(qid, title)
    if stop then
        stop.source = "game quest map"
        return stop
    end
    stop = qfSeenStop(qid, false, objIndex, title)
    if stop then
        stop.source = "ForeverDB qfSeen objective"
        return stop
    end
    return nil, "no objective location in ForeverDB"
end

local function routeQuestLogRow(row)
    if type(row) ~= "table" then
        return nil
    end
    local title = row.title or ("Quest " .. tostring(row.questID or "?"))
    if not settingOn("shortestPathIntegration", false) then
        print("|cff88ccffQuestmeister|r turn on Shortest Path Forever integration on the settings panel to route.")
        return nil
    end
    if not spfApi() then
        print("|cff88ccffQuestmeister|r Shortest Path Forever is not loaded, or it has no Navigate API.")
        return nil
    end
    local stop, why = resolveQuestLogStop(row)
    if not stop then
        print(string.format(
            "|cff88ccffQuestmeister|r no verified location for %s (%s) (%s). Not inventing a route.",
            title,
            tostring(row.questID or "?"),
            tostring(why or "unknown")
        ))
        return nil
    end
    local accepted, whyNav = Questmeister.RouteTo(stop)
    if accepted then
        print(string.format(
            "|cff88ccffQuestmeister|r routing to %s (%s) on map %s at %.1f, %.1f (%s)",
            title,
            tostring(row.questID or "?"),
            tostring(stop.map),
            (tonumber(stop.x) or 0) * 100,
            (tonumber(stop.y) or 0) * 100,
            tostring(stop.source or "verified")
        ))
    else
        print("|cff88ccffQuestmeister|r " .. tostring(whyNav or "Shortest Path Forever did not accept that route."))
    end
    return accepted
end



-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.liveQuestRow = liveQuestRow
QM.qfSeenGiverStop = qfSeenGiverStop
QM.qfSeenStop = qfSeenStop
QM.questMapPoiStop = questMapPoiStop
QM.questReadyForTurnIn = questReadyForTurnIn
QM.routeQuestLogRow = routeQuestLogRow
QM.turnInStopFor = turnInStopFor
