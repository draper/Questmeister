-- Questmeister TurnIns.lua.
local _, QM = ...
local asNumber, captureQuestLog, firstId, log, normalizePoint = QM.asNumber, QM.captureQuestLog, QM.firstId, QM.log, QM.normalizePoint
local pcallVal, public, settingOn = QM.pcallVal, QM.public, QM.settingOn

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

local function ownTurnInStop(questID, title)
    local Own = QM.Data and QM.Data.Own
    local stop = Own and Own.TurnInStop and Own.TurnInStop(questID, title) or nil
    if stop then return stopFromPoint(stop.map, stop.x, stop.y, stop.title) end
    return nil
end

local function ownGiverStop(questID, title)
    local Own = QM.Data and QM.Data.Own
    local stop = Own and Own.GiverStop and Own.GiverStop(questID, title) or nil
    if stop then return stopFromPoint(stop.map, stop.x, stop.y, stop.title) end
    return nil
end

local function ownObjectiveStop(questID, objNum, title)
    local Own = QM.Data and QM.Data.Own
    local pts = Own and Own.ObjectivePoints and Own.ObjectivePoints(questID, objNum) or nil
    local pt = type(pts) == "table" and pts[1] or nil
    if pt then return stopFromPoint(pt.map, pt.x, pt.y, title) end
    return nil
end

-- Turn-in routing (0.3.4). A quest that is in the log and is complete, or has no
-- objectives (a talk-to or delivery quest whose only step is reaching the ender),
-- routes to its finisher instead of its giver. Our compiled tables are tried first. Every lookup is wrapped in pcall.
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
    local ok, stop = pcall(ownTurnInStop, qid, turnTitle)
    if ok and stop then
        stop.source = "Questmeister data"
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

-- Resolves a quest log row to a verified spot from our own tables or the live quest map.
-- Never invents a coordinate.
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
    local stop = ownGiverStop(qid, giverTitle)
    if stop then
        stop.source = "Questmeister data"
        return stop
    end
    if row.isComplete then
        local turnTitle = title .. " (turn-in)"
        local endStop = ownTurnInStop(qid, turnTitle)
        if endStop then
            endStop.source = "Questmeister data"
            return endStop
        end
        return nil, "no turn-in location in Questmeister data"
    end
    local objNum = firstIncompleteObjectiveIndex(row)
    local poi = questMapPoiStop(qid, title)
    if poi then
        poi.source = "game quest map"
        return poi
    end
    local objStop = ownObjectiveStop(qid, objNum, title)
    if objStop then
        objStop.source = "Questmeister data"
        return objStop
    end
    return nil, "no objective location in Questmeister data"
end

local function routeQuestLogRow(row)
    if type(row) ~= "table" then
        return nil
    end
    local title = row.title or ("Quest " .. tostring(row.questID or "?"))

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
        print("|cff88ccffQuestmeister|r " .. tostring(whyNav or "could not route to that quest."))
    end
    return accepted
end



-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.liveQuestRow = liveQuestRow
QM.questMapPoiStop = questMapPoiStop
QM.questReadyForTurnIn = questReadyForTurnIn
QM.routeQuestLogRow = routeQuestLogRow
QM.turnInStopFor = turnInStopFor

-- 0.2.7.16: ready turn-ins grouped by where they are turned in.
-- Each ready quest is placed at its turn-in spot from our own compiled tables. Only when
-- our tables have no turn-in spot does the quest fall back to its quest log header zone,
-- marked guessed.
-- Groups: the player's zone first, then by travel minutes (flight plan, else walking, else
-- a cached route estimate), groups with no known route last. Rows inside a group are
-- sorted by yards to the turn-in spot. Pure data; Lanes.lua draws it.
local TG = {
    COLLAPSE_OVER = 3,          -- a group away from the player's zone with more rows starts closed
    PLACE_YARDS = 350,          -- a named place this close to the ender names the town
    FLY_YARDS_PER_MIN = 1500,   -- gryphon and wyvern legs, with the bends of the flight path
    UNKNOWN = "Unknown zone",
}
QM.TurnGroups = TG

local function plainName(v)
    v = public(v)
    if type(v) ~= "string" then
        return nil
    end
    v = v:gsub("^%s+", ""):gsub("%s+$", "")
    if v == "" then
        return nil
    end
    return v
end

-- Zone name of a spawn point: its area name first, then the game map name.
function TG.zoneOfPoint(pt)
    local ZF = QM.ZF
    if type(pt) ~= "table" then
        return nil
    end
    local n
    if pt.area and ZF and ZF.zoneFeedAreaName then
        n = plainName(pcallVal(ZF.zoneFeedAreaName, pt.area))
    end
    if not n and pt.map and ZF and ZF.mapName then
        n = plainName(pcallVal(ZF.mapName, pt.map))
    end
    return n
end

-- Zone from the quest log header (the guess).
function TG.logZone(row)
    local NAV = QM.NAV
    if NAV and NAV.TL and NAV.TL.zoneOf then
        local ok, z = pcall(NAV.TL.zoneOf, row)
        if ok and plainName(z) then
            return plainName(z)
        end
    end
    return plainName(type(row) == "table" and row.zone) or QM.QUESTLOG_UNKNOWN_ZONE or TG.UNKNOWN
end

-- Town or subzone near a spot, from the named places of our own road graph.
TG.townCache = {}
function TG.townAt(pt)
    local NAV, roads = QM.NAV, QM.NAV_ROADS
    if type(pt) ~= "table" or not (pt.map and pt.x and pt.y) then
        return nil
    end
    local key = tostring(pt.map) .. ":" .. string.format("%.3f:%.3f", pt.x, pt.y)
    local hit = TG.townCache[key]
    if hit ~= nil then
        return hit or nil
    end
    local best, bestD
    if roads and type(roads.nodes) == "table" and NAV and NAV.yards then
        TG.places = TG.places or {}
        for k, n in pairs(roads.nodes) do
            if type(n) == "table" and n[1] == pt.map and type(n[4]) == "string" and not string.match(string.lower(n[4]), "road") then
                local p = TG.places[k]
                if not p then
                    p = { map = n[1], x = (tonumber(n[2]) or 0) / 100, y = (tonumber(n[3]) or 0) / 100, label = n[4] }
                    TG.places[k] = p
                end
                local d = NAV.yards(p, pt)
                if d and d <= TG.PLACE_YARDS and (not bestD or d < bestD) then
                    best, bestD = p.label, d
                end
            end
        end
    end
    TG.townCache[key] = best or false
    return best
end

-- Where one ready quest is turned in. Returns
-- { dest, zone, who, town, yards, guessed }.
function TG.place(row, here)
    local NAV = QM.NAV
    local qid = asNumber(type(row) == "table" and row.questID)
    local pts, who = {}, nil
    local Own = QM.Data and QM.Data.Own
    if qid and Own and Own.TurnInStop then
        local ok, s = pcall(Own.TurnInStop, qid)
        if ok and type(s) == "table" and s.map and s.x and s.y then
            pts = { { map = s.map, x = s.x, y = s.y } }
        end
    end
    if #pts == 0 then
        local z = TG.logZone(row)
        return { zone = z, guessed = true }
    end
    local best, bestD = pts[1], nil
    if here and NAV and NAV.yards then
        for _, p in ipairs(pts) do
            local d = NAV.yards(here, p)
            if d and (not bestD or d < bestD) then
                best, bestD = p, d
            end
        end
        if not bestD then
            best = pts[1]
        end
    end
    local zone = TG.zoneOfPoint(best) or TG.logZone(row)
    return {
        dest = best, zone = zone, who = plainName(who), town = TG.townAt(best) or zone,
        yards = bestD, guessed = false,
    }
end

local function wholeMin(m)
    return math.max(1, math.floor(m + 0.5))
end

local function shortLabel(s)
    s = plainName(s)
    if not s then
        return nil
    end
    return (s:match("^([^,]+)")) or s
end

-- Travel minutes and the header note from the player to a turn-in spot.
-- Returns minutes (nil when unknown) and note.
function TG.travel(here, dest, isHere)
    local NAV, ZF = QM.NAV, QM.ZF
    local run = (ZF and ZF.RUN_YARDS_PER_MIN) or 450
    if not (here and dest and NAV and NAV.yards) then
        return nil, "route unknown"
    end
    local yd = NAV.yards(here, dest)
    if isHere then
        return (yd or 0) / run, "here"
    end
    local F = NAV.Fly
    if F and F.plan then
        local ok, plan = pcall(F.plan, here, dest)
        if ok and type(plan) == "table" and plan.a and plan.b then
            local w1 = NAV.yards(here, plan.a) or 0
            local air = NAV.yards(plan.a, plan.b) or 0
            local w2 = NAV.yards(plan.b, dest) or 0
            local m = (w1 + w2) / run + air / TG.FLY_YARDS_PER_MIN
            local from = shortLabel(F.knownName and pcallVal(F.knownName, plan.a)) or shortLabel(plan.a.label) or "a flight master"
            return m, "fly from " .. from .. " \194\183 ~" .. wholeMin(m) .. " min"
        end
    end
    if yd then
        local m = yd / run
        return m, "walk \194\183 ~" .. wholeMin(m) .. " min"
    end
    return nil, "route unknown"
end

-- entries: list of { row = quest log row, it = { qid, title, ... } }.
-- hereKeys: set of zone keys for the player's zone. Returns ordered groups:
-- { key, name, here, rows, minutes, note, closed } with rows sorted by yards.
function TG.build(entries, here, hereKeys)
    local zoneKey = QM.questZoneKey or function(n) return n and string.lower(n) or nil end
    hereKeys = hereKeys or {}
    local buckets, order = {}, {}
    for _, e in ipairs(entries or {}) do
        local p = TG.place(e.row, here)
        e.place = p
        e.zname = p.zone or TG.UNKNOWN
        e.zkey = zoneKey(e.zname) or "unknown"
        e.yards = p.yards
        e.guessed = p.guessed
        local isHere = hereKeys[e.zkey] and true or false
        if not isHere and here and p.dest and here.map and p.dest.map == here.map then
            isHere = true
        end
        local g = buckets[e.zkey]
        if not g then
            g = { key = e.zkey, name = e.zname, here = false, rows = {} }
            buckets[e.zkey] = g
            order[#order + 1] = g
        end
        if isHere then
            g.here = true
        end
        g.rows[#g.rows + 1] = e
    end
    for _, g in ipairs(order) do
        table.sort(g.rows, function(a, b)
            local ya, yb = a.yards or 1e9, b.yards or 1e9
            if ya ~= yb then
                return ya < yb
            end
            return (asNumber(a.it and a.it.qid) or 0) < (asNumber(b.it and b.it.qid) or 0)
        end)
        local lead
        for _, e in ipairs(g.rows) do
            if e.place and e.place.dest then
                lead = e
                break
            end
        end
        if lead then
            g.minutes, g.note = TG.travel(here, lead.place.dest, g.here)
        elseif g.here then
            g.minutes, g.note = 0, "here"
        else
            g.minutes, g.note = nil, "route unknown"
        end
        g.closed = (not g.here) and #g.rows > TG.COLLAPSE_OVER
    end
    table.sort(order, function(a, b)
        if a.here ~= b.here then
            return a.here
        end
        local ka, kb = a.minutes ~= nil, b.minutes ~= nil
        if ka ~= kb then
            return ka
        end
        if ka and a.minutes ~= b.minutes then
            return a.minutes < b.minutes
        end
        return string.lower(a.name or "") < string.lower(b.name or "")
    end)
    return order
end

-- Header text: zone in caps, then the count.
function TG.headText(g)
    local n = #g.rows
    return string.upper(tostring(g.name or TG.UNKNOWN)), n .. (n == 1 and " turn-in" or " turn-ins")
end

-- Second line of a row: "<NPC> · <town>", plus "zone guessed" when the zone is a guess.
function TG.subLine(e)
    local p = e.place or {}
    local parts = {}
    if p.who then
        parts[#parts + 1] = p.who
    end
    if p.town then
        parts[#parts + 1] = p.town
    elseif not p.guessed and p.zone then
        parts[#parts + 1] = p.zone
    end
    return table.concat(parts, " \194\183 ")
end
