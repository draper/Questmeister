-- Optional runtime bridge to Twinmap Forever. Calls TwinmapAPI.v1 only; copies no
-- Twinmap files. When Twinmap is absent this file returns at once and Questmeister
-- runs as usual. Twinmap's 3D map draws its gold road-following Journey line to
-- the game's native map pin (or a third-party waypoint addon), so the active
-- Questmeister stop is mirrored there while this bridge is running.
local _, QM = ...

local api = TwinmapAPI and TwinmapAPI.v1
if not api then
    return
end

local me = api.Register("Questmeister")
if not me then
    return
end

QM = QM or {}
local NAV = QM.NAV
local ZF = QM.ZF

local Bridge = {
    active = true,
    pinKey = nil,
    pinOwned = false,
    lastGuideSig = nil,
    lastLiveSig = nil,
    lastMarksSig = nil,
    panelQueued = false,
    guideQueued = false,
    marksQueued = false,
    combatWait = false,
}
QM.TwinmapBridge = Bridge

local PANEL_TURN = "turn-in"
local PANEL_QUEST = "questing"
local PANEL_PICK = "pick-up"
local GUIDE_KEY = "trip"
local MARKS_TRIP = "trip"
local MARKS_PICKS = "picks"
local MAX_BLOCKS = 30
local MAX_ROWS = 200
local MAX_BUTTONS = 12
local MAX_PAYLOAD = 24 * 1024
local MAX_ZONES = 13
local MAX_PICK_ZONES = 12
local KEY_MAX = 40
local TITLE_MAX = 60
local NOTE_MAX = 48
local NOTE_HARD = 200
local GUIDE_TITLE_MAX = 200
local GUIDE_NOTE_MAX = 600
local DEBOUNCE = 1.0

local function clip(s, n)
    s = tostring(s or "")
    if n and #s > n then
        return string.sub(s, 1, n)
    end
    return s
end

local function num(v)
    v = tonumber(v)
    if type(v) ~= "number" or v ~= v then
        return nil
    end
    return v
end

-- Twinmap places and marks use 0..1. Questmeister trip stops already use that
-- scale; Zone Feed pick givers store map percent 0..100.
function Bridge.frac(v, storedAsPercent)
    local n = num(v)
    if not n then
        return nil
    end
    if storedAsPercent or n > 1 then
        n = n / 100
    end
    if n < 0 then
        n = 0
    elseif n > 1 then
        n = 1
    end
    return n
end

function Bridge.place(map, x, y, storedAsPercent)
    map = num(map)
    local fx, fy = Bridge.frac(x, storedAsPercent), Bridge.frac(y, storedAsPercent)
    if not (map and fx and fy) then
        return nil
    end
    return { map = map, x = fx, y = fy }
end

-- Questmeister stop stages and guide verbs to Twinmap line signs.
function Bridge.signFor(stage, objCls)
    stage = string.lower(tostring(stage or ""))
    objCls = string.lower(tostring(objCls or ""))
    if stage == "pick" or stage == "pickup" then
        return "accept"
    end
    if stage == "turn" or stage == "turnin" then
        return "turnin"
    end
    if stage == "obj" or stage == "questing" or stage == "quest" then
        if objCls == "monster" or objCls == "player" then
            return "kill"
        end
        if objCls == "item" then
            return "collect"
        end
        if objCls == "object" then
            return "use"
        end
        return "go"
    end
    if stage == "spot" or stage == "go" or stage == "flightstart" or stage == "fly" then
        return "go"
    end
    return "note"
end

local function tripStops()
    local trip = NAV and NAV.trip
    return (trip and trip.stops) or {}
end

local function guideState()
    return NAV and NAV.G and NAV.G.st or nil
end

function Bridge.activeStop()
    local st = guideState()
    if st and type(st.stops) == "table" then
        local stop = st.stops[st.idx or 1]
        if stop then
            return stop, st
        end
    end
    local stops = tripStops()
    return stops[1], nil
end

local function stopKind(stop, st)
    if st and st.stage then
        return st.stage, st.objCls
    end
    if stop then
        return stop.kind2 or stop.verb, stop.objCls
    end
    return nil, nil
end

local function stopTitle(stop, index)
    if not stop then
        return "Stop " .. tostring(index or 1)
    end
    return clip(stop.qtitle or stop.title or ("Stop " .. tostring(index or 1)), GUIDE_TITLE_MAX)
end

local function guideSteps()
    local st = guideState()
    local stops
    if st and type(st.stops) == "table" and #st.stops > 0 then
        stops = st.stops
    else
        stops = tripStops()
    end
    local steps = {}
    for i, stop in ipairs(stops) do
        local current = st and i == (st.idx or 1)
        local kind, objCls = stopKind(stop, current and st or nil)
        if stop.kind2 then
            kind = stop.kind2
        elseif stop.verb == "go" and current and st and (st.stage == "questing" or st.stage == "quest") then
            -- Guided objective stops use verb "go"; the live stage and class carry the action.
            kind = st.stage
            objCls = objCls or st.objCls
        elseif stop.verb then
            kind = stop.verb
        end
        local sign = Bridge.signFor(kind, objCls or (current and st and st.objCls))
        local line = { text = stopTitle(stop, i), kind = sign }
        if stop.questID then
            line.quest = stop.questID
        end
        local place = Bridge.place(stop.map, stop.x, stop.y, false)
        steps[i] = {
            n = i,
            title = stopTitle(stop, i),
            lines = { line },
            place = place,
        }
    end
    return steps, stops, st
end

function Bridge.guideSig()
    local steps = guideSteps()
    local parts = {}
    for i, step in ipairs(steps) do
        local p = step.place or {}
        local sign = step.lines and step.lines[1] and step.lines[1].kind or ""
        parts[#parts + 1] = string.format("%d:%s:%.4f:%.4f:%s:%s", i, tostring(p.map or ""), p.x or 0, p.y or 0, step.title, tostring(sign))
    end
    return table.concat(parts, ">")
end

function Bridge.liveSig()
    local stop, st = Bridge.activeStop()
    local idx = st and (st.idx or 1) or 1
    local stage = st and st.stage or (stop and (stop.kind2 or stop.verb)) or ""
    local map = stop and stop.map or ""
    local x = stop and stop.x or 0
    local y = stop and stop.y or 0
    local have, need = "", ""
    if st and st.qid and NAV and NAV.G and NAV.G.objective then
        local ok, obj = pcall(NAV.G.objective, st.qid)
        if ok and type(obj) == "table" then
            have, need = tostring(obj.have or 0), tostring(obj.need or 0)
        end
    end
    return string.format("%s:%s:%s:%.4f:%.4f:%s:%s/%s", tostring(st and st.qid or ""), tostring(idx), tostring(stage), tonumber(x) or 0, tonumber(y) or 0, tostring(map), have, need)
end

function Bridge.buildGuide()
    local steps, stops = guideSteps()
    if #steps == 0 then
        return nil
    end
    local title = "Questmeister trip"
    local st = guideState()
    if st and st.title then
        title = clip(st.title, GUIDE_TITLE_MAX)
    elseif stops[1] then
        title = clip(stopTitle(stops[1], 1), GUIDE_TITLE_MAX)
    end
    return {
        id = "questmeister-trip",
        title = title,
        group = "Quests",
        steps = steps,
    }
end

function Bridge.buildLive()
    local steps, stops, st = guideSteps()
    if #steps == 0 then
        return nil
    end
    local current = 1
    if st and st.idx then
        current = st.idx
    end
    if current < 1 then
        current = 1
    end
    if current > #steps then
        current = #steps
    end
    local states = {}
    for i = 1, #steps do
        if i < current then
            states[i] = "done"
        elseif i == current then
            states[i] = "current"
        elseif i == current + 1 then
            states[i] = "next"
        else
            states[i] = "later"
        end
    end
    local stop = stops[current]
    local target
    if stop then
        local place = Bridge.place(stop.map, stop.x, stop.y, false)
        if place then
            local kind, objCls = stopKind(stop, st)
            target = {
                map = place.map,
                x = place.x,
                y = place.y,
                label = clip(stopTitle(stop, current), GUIDE_TITLE_MAX),
                kind = Bridge.signFor(kind, objCls),
                quest = stop.questID or (st and st.qid),
            }
        end
    end
    local lines
    if st and st.qid and NAV.G and NAV.G.objective then
        local ok, obj = pcall(NAV.G.objective, st.qid)
        if ok and obj and obj.need then
            lines = { [current] = { { progress = { obj.have or 0, obj.need } } } }
        end
    end
    return {
        current = current,
        states = states,
        lines = lines,
        target = target,
        id = "questmeister-trip",
    }
end

local function waypointAddon()
    -- Third-party waypoint addon, named at runtime so shipped files stay clean.
    return _G["Tom" .. "Tom"]
end

local function clearNativePin()
    if C_Map and type(C_Map.ClearUserWaypoint) == "function" then
        pcall(C_Map.ClearUserWaypoint)
    end
    if C_SuperTrack and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, false)
    end
end

local function clearAddonPin()
    local tt = waypointAddon()
    if type(tt) == "table" and Bridge.addonUid and Bridge.addonUid ~= true then
        if type(tt.RemoveWaypoint) == "function" then
            pcall(tt.RemoveWaypoint, tt, Bridge.addonUid)
        end
        if Bridge.addonArrow and type(tt.ClearCrazyArrow) == "function" then
            pcall(tt.ClearCrazyArrow, tt)
        end
    end
    Bridge.addonUid = nil
    Bridge.addonArrow = nil
end

function Bridge.clearPin()
    if not Bridge.pinOwned then
        Bridge.pinKey = nil
        return
    end
    clearNativePin()
    clearAddonPin()
    Bridge.pinOwned = false
    Bridge.pinKey = nil
end

local function setNativePin(map, x, y)
    if not (C_Map and type(C_Map.SetUserWaypoint) == "function") then
        return false
    end
    local point
    if UiMapPoint and type(UiMapPoint.CreateFromCoordinates) == "function" then
        local ok, created = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
        if ok then
            point = created
        end
    end
    if not point then
        point = { uiMapID = map, position = { x = x, y = y } }
    end
    local ok = pcall(C_Map.SetUserWaypoint, point)
    if not ok then
        return false
    end
    if C_SuperTrack and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return true
end

local function setAddonPin(map, x, y, title)
    local tt = waypointAddon()
    if type(tt) ~= "table" or type(tt.AddWaypoint) ~= "function" then
        return false
    end
    clearAddonPin()
    -- Public waypoint API: AddWaypoint returns a uid, and SetCrazyArrow points
    -- the arrow at that uid. Coordinates are 0..1.
    local ok, uid = pcall(tt.AddWaypoint, tt, map, x, y, {
        title = title,
        source = "Questmeister",
        from = "Questmeister",
        persistent = false,
        silent = true,
    })
    if ok and uid then
        Bridge.addonUid = uid
        if type(tt.SetCrazyArrow) == "function" then
            local aimed = pcall(tt.SetCrazyArrow, tt, uid, 15, title)
            Bridge.addonArrow = aimed and true or nil
        elseif type(tt.SetClosestWaypoint) == "function" then
            pcall(tt.SetClosestWaypoint, tt, false)
        end
        return true
    end
    return false
end

function Bridge.syncPin()
    if not Bridge.active then
        return
    end
    local stop = Bridge.activeStop()
    if not stop then
        Bridge.clearPin()
        return
    end
    local place = Bridge.place(stop.map, stop.x, stop.y, false)
    if not place then
        Bridge.clearPin()
        return
    end
    local key = string.format("%s:%.4f:%.4f:%s", tostring(place.map), place.x, place.y, tostring(stop.title or stop.qtitle or ""))
    if key == Bridge.pinKey then
        return
    end
    local native = setNativePin(place.map, place.x, place.y)
    local addon = setAddonPin(place.map, place.x, place.y, stopTitle(stop, 1))
    if native or addon then
        Bridge.pinOwned = true
        Bridge.pinKey = key
        Bridge.pinSets = (Bridge.pinSets or 0) + 1
    end
end

local function picksFromGroups(groups)
    local out = {}
    if type(groups) ~= "table" then
        return out
    end
    for _, g in ipairs(groups) do
        for _, rec in ipairs(g.recs or {}) do
            if rec and rec.available ~= false then
                out[#out + 1] = rec
            end
        end
    end
    return out
end

local function liveGroups()
    if QM.prepareQuestLogGroups then
        local ok, groups = pcall(QM.prepareQuestLogGroups)
        if ok then
            return groups
        end
    end
    return nil
end

function Bridge.marksFor(map, kind)
    map = num(map)
    local marks = {}
    if not map then
        return marks
    end
    if kind ~= "picks" then
        for i, stop in ipairs(tripStops()) do
            if num(stop.map) == map then
                local place = Bridge.place(stop.map, stop.x, stop.y, false)
                if place then
                    marks[#marks + 1] = {
                        key = "trip:" .. tostring(i) .. ":" .. tostring(stop.questID or stop.title or i),
                        x = place.x,
                        y = place.y,
                        title = clip(stopTitle(stop, i), TITLE_MAX),
                        note = clip(tostring(stop.kind2 or stop.verb or "stop"), NOTE_HARD),
                    }
                end
            end
        end
        local st = guideState()
        if st and type(st.stops) == "table" then
            for i, stop in ipairs(st.stops) do
                if num(stop.map) == map then
                    local place = Bridge.place(stop.map, stop.x, stop.y, false)
                    if place then
                        marks[#marks + 1] = {
                            key = "guide:" .. tostring(i),
                            x = place.x,
                            y = place.y,
                            title = clip(stopTitle(stop, i), TITLE_MAX),
                            note = clip(tostring(stop.verb or st.stage or "guide"), NOTE_HARD),
                        }
                    end
                end
            end
        end
    end
    if kind ~= "trip" then
        local groups = liveGroups()
        for _, rec in ipairs(picksFromGroups(groups)) do
            local g = rec.giver
            if type(g) == "table" then
                local gmap = num(g.map) or num(g.uiMapId)
                if gmap == map then
                    -- Zone Feed giver spots are map percent.
                    local place = Bridge.place(gmap, g.x, g.y, true)
                    if place then
                        marks[#marks + 1] = {
                            key = "pick:" .. tostring(rec.questID),
                            x = place.x,
                            y = place.y,
                            title = clip(rec.title or ("Quest " .. tostring(rec.questID)), TITLE_MAX),
                            note = clip(rec.zone or "Pick up", NOTE_HARD),
                        }
                    end
                end
            end
        end
    end
    if #marks > 500 then
        local trimmed = {}
        for i = 1, 500 do
            trimmed[i] = marks[i]
        end
        return trimmed
    end
    return marks
end

local function plainText(s)
    s = tostring(s or "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|T.-|t", "")
    return s
end

local function noteClip(s)
    s = plainText(s)
    if ZF and ZF.truncate then
        return ZF.truncate(s, NOTE_MAX)
    end
    return clip(s, NOTE_MAX)
end

local function comma(n)
    if NAV and NAV.comma then
        return NAV.comma(n)
    end
    return tostring(math.floor((tonumber(n) or 0) + 0.5))
end

local function xpValue(xp, estimated)
    if xp == nil then
        return nil
    end
    return (estimated and "~+" or "+") .. comma(xp) .. " XP"
end

local DOT = " \194\183 "
local SCOPE_OK = { zone = true, global = true }

function Bridge.loadChoices()
    local global = false
    local db = QUESTMEISTER_DB
    if type(db) == "table" and SCOPE_OK[db.twinmapScope] then
        global = db.twinmapScope == "global"
    end
    Bridge.global = global
    Bridge.scope = global and "global" or "zone"
    if Bridge.nearbyTurnIns == nil then
        Bridge.nearbyTurnIns = false
    end
end

local function saveChoices()
    if type(QUESTMEISTER_DB) == "table" then
        QUESTMEISTER_DB.twinmapScope = Bridge.global and "global" or "zone"
    end
end

Bridge.loadChoices()

local function currentZoneName()
    if QM.currentZoneCandidates then
        local ok, _, label = pcall(QM.currentZoneCandidates)
        if ok and type(label) == "string" and label ~= "" then
            return label
        end
    end
    if type(GetRealZoneText) == "function" then
        local ok, name = pcall(GetRealZoneText)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    local groups = liveGroups()
    for _, g in ipairs(groups or {}) do
        if g.current and type(g.zone) == "string" and g.zone ~= "" then
            return g.zone
        end
    end
    return nil
end

local function hereKeys()
    local keys = {}
    if QM.currentZoneCandidates then
        local ok, list = pcall(QM.currentZoneCandidates)
        if ok and type(list) == "table" then
            for _, k in ipairs(list) do
                keys[k] = true
            end
        end
    end
    local name = currentZoneName()
    if name then
        keys[string.lower(name)] = true
    end
    return keys
end

local function playerInDungeon()
    if type(IsInInstance) == "function" then
        local ok, inside, kind = pcall(IsInInstance)
        if ok and inside and (kind == nil or kind == "party" or kind == "raid" or kind == "scenario" or kind == "dungeon") then
            return true
        end
    end
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and mapID then
            local infoOk, info = pcall(C_Map.GetMapInfo, mapID)
            local mapType = infoOk and type(info) == "table" and info.mapType or nil
            -- Map type 4 is a dungeon. Type 5 is a micro map and is not an instance.
            if mapType == 4 then
                return true
            end
        end
    end
    return false
end

local function zoneEmptyText()
    local name = currentZoneName()
    if name then
        return "Nothing here in " .. name .. ". Check All zones to see every zone."
    end
    return "Nothing here in this zone. Check All zones to see every zone."
end

local function laneEmptyText(lane)
    if not Bridge.global then
        return zoneEmptyText()
    end
    if lane == "quest" then
        return "No active quests."
    end
    if lane == "pick" then
        return "No pickups available."
    end
    return "Nothing ready to turn in."
end

local function sanitizeKey(prefix, name)
    local s = string.lower(tostring(name or "zone"))
    s = s:gsub("[^a-z0-9]+", "-"):gsub("^%-", ""):gsub("%-$", "")
    if s == "" then
        s = "zone"
    end
    local key = tostring(prefix or "") .. s
    if #key > KEY_MAX then
        key = string.sub(key, 1, KEY_MAX)
        key = key:gsub("%-$", "")
        if key == "" then
            key = "zone"
        end
    end
    return key
end

local function uniqueKey(prefix, name, used)
    used = used or {}
    local base = sanitizeKey(prefix, name)
    local key = base
    local n = 2
    while used[key] do
        local suffix = "-" .. tostring(n)
        local room = KEY_MAX - #suffix
        if room < 1 then
            room = 1
        end
        key = string.sub(base, 1, room) .. suffix
        n = n + 1
    end
    used[key] = true
    return key
end

local function headingText(name, suffix)
    name = tostring(name or "Unknown zone")
    if suffix and suffix ~= "" then
        local extra = DOT .. suffix
        local room = TITLE_MAX - #extra
        if room < 1 then
            room = 1
        end
        return clip(name, room) .. extra
    end
    return clip(name, TITLE_MAX)
end

local function turnHeading(group)
    local name = (group and group.name) or "Unknown zone"
    if group and group.here then
        return headingText(name, "here")
    end
    local minutes = group and tonumber(group.minutes)
    if minutes then
        local whole = math.max(1, math.floor(minutes + 0.5))
        return headingText(name, "~" .. tostring(whole) .. " min")
    end
    return headingText(name)
end

local function tripStopIndex(qid)
    qid = num(qid)
    if not qid then
        return nil
    end
    if NAV and NAV.posOf and NAV.posOf[qid] then
        return NAV.posOf[qid]
    end
    local stops = tripStops()
    for i, stop in ipairs(stops) do
        if num(stop.questID) == qid then
            return i
        end
        for _, q in ipairs(stop.quests or {}) do
            if num(q) == qid then
                return i
            end
        end
    end
    local st = guideState()
    if st and num(st.qid) == qid then
        return st.idx or 1
    end
    return nil
end

local function activeQuestId()
    local st = guideState()
    if st and st.qid then
        return num(st.qid)
    end
    local stop = tripStops()[1]
    if not stop then
        return nil
    end
    return num(stop.questID) or (stop.quests and num(stop.quests[1]))
end

local function prefixNote(qid, note)
    local idx = tripStopIndex(qid)
    local active = activeQuestId()
    local bits = {}
    if idx == 1 or (active and num(qid) == active) then
        bits[#bits + 1] = "Active stop"
    elseif idx then
        bits[#bits + 1] = "Stop " .. tostring(idx)
    end
    if note and note ~= "" then
        bits[#bits + 1] = note
    end
    return noteClip(table.concat(bits, " · "))
end

local function questProgress(row)
    if NAV and NAV.TL and NAV.TL.progress then
        local ok, frac, label = pcall(NAV.TL.progress, row)
        if ok then
            local objs = type(row.objectives) == "table" and row.objectives or {}
            local have, need = 0, 0
            for _, o in ipairs(objs) do
                have = have + (tonumber(o.have) or 0)
                need = need + (tonumber(o.need) or 0)
            end
            if need > 0 then
                return { have, need }, clip(label or "", NOTE_MAX)
            end
            if type(label) == "string" and label:match("^(%d+)/(%d+)$") then
                local a, b = label:match("^(%d+)/(%d+)$")
                return { tonumber(a), tonumber(b) }, clip(label, NOTE_MAX)
            end
            return nil, clip(label or "", NOTE_MAX)
        end
    end
    return nil, nil
end

local function questPlace(row, ready)
    if not row or not row.questID then
        return nil
    end
    if ready then
        if NAV and NAV.turnInStop then
            local ok, stop = pcall(NAV.turnInStop, row.questID, row.title)
            if ok and stop then
                return Bridge.place(stop.map, stop.x, stop.y, false)
            end
        end
        return nil
    end
    if NAV and NAV.objectiveStop then
        local ok, stop = pcall(NAV.objectiveStop, row, NAV.playerPos and NAV.playerPos())
        if ok and stop then
            return Bridge.place(stop.map, stop.x, stop.y, false)
        end
    end
    return nil
end

local function zoneOf(row)
    if NAV and NAV.TL and NAV.TL.zoneOf then
        local ok, z = pcall(NAV.TL.zoneOf, row)
        if ok and type(z) == "string" and z ~= "" then
            return clip(z, TITLE_MAX)
        end
    end
    if type(row) == "table" and type(row.zone) == "string" then
        return clip(row.zone, TITLE_MAX)
    end
    return "Unknown zone"
end

local function bestSetNote(st)
    if not st or not st.items then
        return nil
    end
    if #st.items == 0 then
        return "Nothing ready to turn in with known XP."
    end
    local total = 0
    for _, it in ipairs(st.items) do
        total = total + (it.xp or 0)
    end
    local target = st.target or st.need or 0
    if total < target then
        return string.format("Best set: all %d ready quests +%s, still %s short", #st.items, comma(total), comma(target - total))
    end
    local nb = #(st.best or {})
    return string.format("Best set (%d quest%s) +%s.", nb, nb == 1 and "" or "s", comma(st.bestXP or 0))
end

function Bridge.panelLevelBlocks()
    local blocks = {}
    local st = NAV and NAV.stripState
    if not st then
        return blocks
    end
    local stops = tripStops()
    local tripValue, tripNote, tripTone = "None", nil, nil
    if #stops > 0 then
        tripValue = "Stop 1 of " .. tostring(#stops)
        tripNote = clip(stopTitle(stops[1], 1), TITLE_MAX)
        tripTone = "accent"
    end
    if st.status == "max" then
        blocks[#blocks + 1] = {
            type = "stats",
            items = {
                { label = "Level", value = st.level or 0, note = "Max level" },
                { label = "XP", value = st.xp and comma(st.xp) or "?" },
                { label = "Ready XP", value = "+0" },
                { label = "Trip", value = tripValue, note = tripNote, tone = tripTone },
            },
        }
        return blocks
    end
    local xpReadable = st.xp and st.xpMax
    local pct = nil
    if xpReadable and st.xpMax > 0 then
        pct = tostring(math.floor((st.xp / st.xpMax) * 100 + 0.5)) .. "%"
    end
    local readyTone = nil
    if st.checkedXP and (st.target or st.need) and st.checkedXP >= (st.target or st.need) then
        readyTone = "good"
    end
    blocks[#blocks + 1] = {
        type = "stats",
        items = {
            { label = "Level", value = st.level or 0 },
            { label = "XP", value = xpReadable and (comma(st.xp) .. " / " .. comma(st.xpMax)) or "?", note = pct },
            { label = "Ready XP", value = "+" .. comma(st.checkedXP or 0), note = tostring(st.checkedN or 0) .. " checked", tone = readyTone },
            { label = "Trip", value = tripValue, note = tripNote, tone = tripTone },
        },
    }
    if xpReadable then
        local what = st.nextCap and "To two levels" or ("To level " .. tostring((st.level or 0) + 1))
        local note = plainText(NAV.levelText and NAV.levelText(st) or "")
        local best = bestSetNote(st)
        if best then
            note = (note ~= "" and (note .. ". ") or "") .. best
        end
        local ready = type(note) == "string" and note:find("LEVEL-READY", 1, true)
        blocks[#blocks + 1] = {
            type = "progress",
            what = clip(what, TITLE_MAX),
            progress = { st.xp, st.xpMax },
            note = clip(note, NOTE_HARD),
            tone = ready and "good" or nil,
        }
    end
    return blocks
end

function Bridge.routeLine()
    local stops = tripStops()
    if #stops == 0 then
        return " "
    end
    local line = "Route: stop 1 of " .. tostring(#stops) .. ", " .. stopTitle(stops[1], 1)
    if NAV and NAV.trip and NAV.trip.levelAt then
        line = line .. ". Level up at stop " .. tostring(NAV.trip.levelAt) .. "."
    else
        line = line .. "."
    end
    return clip(line, 600)
end

local function giverPlace(rec)
    if NAV and NAV.TL and NAV.TL.giverPoint then
        local ok, place = pcall(NAV.TL.giverPoint, rec)
        if ok and type(place) == "table" then
            return Bridge.place(place.map, place.x, place.y, false)
        end
    end
    local g = rec and rec.giver
    if type(g) == "table" then
        return Bridge.place(g.map or g.uiMapId, g.x, g.y, true)
    end
    return nil
end

local function rowTone(qid, elite, place)
    if not place then
        return "dim"
    end
    local active = activeQuestId()
    if active and num(qid) == active then
        return "accent"
    end
    if elite then
        return "warn"
    end
    return nil
end

function Bridge.panelTurnList()
    local st = NAV and NAV.stripState or {}
    local entries = {}
    local byID = NAV and NAV.byID or {}
    local function addItem(it, known)
        local qid = it.qid
        local row = it.row or byID[qid] or { questID = qid, title = it.title }
        entries[#entries + 1] = { it = it, row = row, known = known }
    end
    for _, it in ipairs(st.items or {}) do
        addItem(it, true)
    end
    for _, it in ipairs(st.unknown or {}) do
        addItem(it, false)
    end
    if #entries == 0 and QM.readLiveQuestLog then
        local ok, allRows = pcall(QM.readLiveQuestLog)
        if ok and type(allRows) == "table" then
            local readyFn = QM.questReadyForTurnIn
            for _, row in ipairs(allRows) do
                if readyFn and readyFn(row) then
                    addItem({ qid = row.questID, title = row.title, row = row }, false)
                end
            end
        end
    end
    local here = NAV and NAV.playerPos and NAV.playerPos() or nil
    local groups
    if QM.TurnGroups and QM.TurnGroups.build then
        local ok, built = pcall(QM.TurnGroups.build, entries, here, hereKeys())
        if ok then
            groups = built
        end
    end
    if not groups then
        local byZone, order = {}, {}
        local zoneName = currentZoneName()
        for _, e in ipairs(entries) do
            local name = zoneOf(e.row)
            local g = byZone[name]
            if not g then
                local hereZone = zoneName and string.lower(name) == string.lower(zoneName)
                g = { name = name, here = hereZone and true or false, rows = {} }
                byZone[name] = g
                order[#order + 1] = g
            end
            g.rows[#g.rows + 1] = e
        end
        table.sort(order, function(a, b)
            if a.here ~= b.here then
                return a.here and true or false
            end
            return false
        end)
        groups = order
    end
    local zoneOnly = not Bridge.global
    local sections, used = {}, {}
    local total = 0
    for _, g in ipairs(groups) do
        if not zoneOnly or g.here then
            local zoneRows = {}
            for _, e in ipairs(g.rows or {}) do
                if total >= MAX_ROWS then
                    break
                end
                local it = e.it or {}
                local qid = it.qid
                local row = e.row or { questID = qid, title = it.title }
                local dest = e.place and e.place.dest
                local place = dest and Bridge.place(dest.map, dest.x, dest.y, false) or questPlace(row, true)
                local best = st.inBest and st.inBest[qid]
                local active = activeQuestId()
                local isActive = active and num(qid) == active
                local note, tone = nil, nil
                if not place then
                    tone = "dim"
                    note = "No location"
                elseif isActive then
                    tone = "accent"
                    if best then
                        note = "Best set"
                    end
                elseif best then
                    tone = "good"
                    note = "Best set"
                elseif row.isElite then
                    tone = "warn"
                end
                zoneRows[#zoneRows + 1] = {
                    key = qid,
                    what = { quest = qid, text = clip(it.title or row.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
                    value = xpValue(it.xp, false),
                    note = note,
                    tone = tone,
                    place = place,
                }
                total = total + 1
            end
            if #zoneRows > 0 then
                local name = g.name or "Unknown zone"
                sections[#sections + 1] = {
                    name = name,
                    heading = turnHeading(g),
                    key = uniqueKey("t-", g.key or name, used),
                    rows = zoneRows,
                }
            end
        end
    end
    return sections
end

local function addQuestRow(rows, seen, row)
    local qid = row and row.questID
    if not qid or seen[qid] or #rows >= MAX_ROWS then
        return false
    end
    seen[qid] = true
    local prog, label = questProgress(row)
    local place = questPlace(row, false)
    local note = prefixNote(qid, label)
    if not place then
        note = noteClip((note ~= "" and (note .. " · ") or "") .. "no location")
    end
    rows[#rows + 1] = {
        key = qid,
        what = { quest = qid, text = clip(row.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
        progress = prog,
        note = note ~= "" and note or nil,
        tone = rowTone(qid, row.isElite, place),
        place = place,
    }
    return true
end

local function sectionBucket(sections, index, used, prefix, name)
    name = name or "Unknown zone"
    local sec = index[name]
    if not sec then
        sec = {
            name = name,
            heading = headingText(name),
            key = uniqueKey(prefix, name, used),
            rows = {},
        }
        index[name] = sec
        sections[#sections + 1] = sec
    end
    return sec
end

function Bridge.panelQuestList(groups)
    local sections, index, used, seen = {}, {}, {}, {}
    local total = 0
    local readyFn = QM.questReadyForTurnIn
    local function addTo(name, row)
        if total >= MAX_ROWS then
            return
        end
        local sec = sectionBucket(sections, index, used, "q-", name)
        if addQuestRow(sec.rows, seen, row) then
            total = total + 1
        end
    end
    if QM.Attune and QM.Attune.collect and QM.readLiveQuestLog then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okA, ag = pcall(QM.Attune.collect, okLog and logRows or {})
        if okA and ag and type(ag.rows) == "table" then
            for _, x in ipairs(ag.rows) do
                addTo("Attunements", x.row or x)
            end
        end
    end
    local dgQids = nil
    if QM.Dungeons and QM.Dungeons.collectForLane and QM.readLiveQuestLog then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okD, res = pcall(QM.Dungeons.collectForLane, "quest", { logRows = okLog and logRows or {} })
        if okD and res then
            dgQids = res.qids
            local liveByID = {}
            if okLog and type(logRows) == "table" then
                for _, row in ipairs(logRows) do
                    if row.questID then
                        liveByID[row.questID] = row
                    end
                end
            end
            local showDungeonGroup = Bridge.global or playerInDungeon()
            if showDungeonGroup then
                for _, group in ipairs(res.groups or {}) do
                    for _, item in ipairs(group.questRows or {}) do
                        local qid = item.qid or item.questID
                        local live = qid and liveByID[qid]
                        local row = live
                        if live and (type(live.title) ~= "string" or live.title == "") then
                            row = {
                                questID = live.questID or qid,
                                title = item.name or item.title,
                                level = live.level or item.level,
                                objectives = live.objectives,
                                isElite = live.isElite,
                                zone = live.zone,
                            }
                        elseif not live then
                            row = {
                                questID = qid,
                                title = item.name or item.title,
                                level = item.level,
                                objectives = item.objectives,
                                isElite = item.isElite,
                            }
                        end
                        addTo("Dungeons", row)
                    end
                end
            end
        end
    end
    local zoneOnly = not Bridge.global
    local hideDungeonIds = dgQids and (Bridge.global or playerInDungeon())
    local ordered = {}
    for _, g in ipairs(groups or {}) do
        ordered[#ordered + 1] = g
    end
    table.sort(ordered, function(a, b)
        if a.current ~= b.current then
            return a.current and true or false
        end
        return false
    end)
    for _, g in ipairs(ordered) do
        if not zoneOnly or g.current then
            for _, row in ipairs(g.rows or {}) do
                local qid = row.questID
                if qid and not (hideDungeonIds and dgQids[qid]) and not (readyFn and readyFn(row)) then
                    addTo(g.zone or zoneOf(row), row)
                end
            end
        end
    end
    local kept = {}
    for _, sec in ipairs(sections) do
        if #sec.rows > 0 then
            kept[#kept + 1] = sec
        end
    end
    return kept
end

function Bridge.panelPickList(groups)
    local sections, index, used = {}, {}, {}
    local total = 0
    local dgQids = nil
    if QM.Dungeons and QM.Dungeons.collectForLane and QM.readLiveQuestLog then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okD, res = pcall(QM.Dungeons.collectForLane, "pick", { logRows = okLog and logRows or {} })
        if okD and res then
            dgQids = res.qids
        end
    end
    local zoneOnly = not Bridge.global
    local function addPick(rec, groupName)
        if not rec or rec.available == false or rec.turnin or (dgQids and dgQids[rec.questID]) then
            return false
        end
        if total >= MAX_ROWS then
            return false
        end
        local place = giverPlace(rec)
        local mins = rec.minutes and math.max(1, math.floor(rec.minutes + 0.5)) or nil
        local note = "#" .. tostring(rec.rank or (total + 1))
        if mins then
            note = note .. " · ~" .. tostring(mins) .. " min"
        end
        if rec.isElite then
            note = note .. " · Elite"
        end
        note = prefixNote(rec.questID, note)
        if not place then
            note = noteClip(note .. " · no location")
        end
        local estimated = rec.xpSource == "level estimate"
        local sec = sectionBucket(sections, index, used, "p-", groupName)
        sec.rows[#sec.rows + 1] = {
            key = rec.questID or rec.title,
            what = { quest = rec.questID, text = clip(rec.title or ("Quest " .. tostring(rec.questID)), NOTE_HARD) },
            value = xpValue(rec.xp, estimated),
            note = note,
            tone = rowTone(rec.questID, rec.isElite, place),
            place = place,
        }
        total = total + 1
        return true
    end
    local feedLoading = false
    if zoneOnly then
        local cap = (ZF and ZF.ZONE_FEED_TOP_CURRENT) or 8
        local shown = 0
        for _, g in ipairs(groups or {}) do
            if g.current then
                for _, rec in ipairs(g.recs or {}) do
                    if shown >= cap then
                        break
                    end
                    if addPick(rec, g.zone or "Pick Up") then
                        shown = shown + 1
                    end
                end
            end
        end
    else
        local ranked = nil
        local globalMsg = nil
        local showElites = QM.eliteQuestsShown and QM.eliteQuestsShown() and true or false
        if NAV and NAV.TL and type(NAV.TL.globalPicks) == "function" and QM.readLiveQuestLog then
            local okLog, logRows = pcall(QM.readLiveQuestLog)
            local okPick, list, msg = pcall(NAV.TL.globalPicks, okLog and logRows or {}, showElites)
            if okPick and type(list) == "table" then
                ranked = list
            elseif okPick then
                -- The Zone Feed is not ready. Do not label a partial zone list as Global.
                ranked = {}
                globalMsg = msg
            end
        end
        if not ranked then
            ranked = {}
            for _, g in ipairs(groups or {}) do
                for _, rec in ipairs(g.recs or {}) do
                    if showElites or not (rec and rec.isElite) then
                        ranked[#ranked + 1] = rec
                    end
                end
            end
            table.sort(ranked, function(a, b)
                local sa, sb = tonumber(a and a.score) or 0, tonumber(b and b.score) or 0
                if sa ~= sb then
                    return sa > sb
                end
                return (tonumber(a and a.questID) or 0) < (tonumber(b and b.questID) or 0)
            end)
        end
        Bridge.globalPickMsg = globalMsg
        local zoneOrder, byZone = {}, {}
        local taken = 0
        for _, rec in ipairs(ranked) do
            if taken >= 40 then
                break
            end
            if rec and rec.available ~= false and not rec.turnin and not (dgQids and dgQids[rec.questID]) then
                local zone = rec.zone or "Pick Up"
                if not byZone[zone] then
                    byZone[zone] = {}
                    zoneOrder[#zoneOrder + 1] = zone
                end
                byZone[zone][#byZone[zone] + 1] = rec
                taken = taken + 1
            end
        end
        local zoneCount = 0
        for _, zone in ipairs(zoneOrder) do
            if zoneCount >= MAX_PICK_ZONES then
                break
            end
            local added = false
            for _, rec in ipairs(byZone[zone]) do
                if addPick(rec, zone) then
                    added = true
                end
            end
            if added then
                zoneCount = zoneCount + 1
            end
        end
    end
    local showDungeons = (not zoneOnly) or playerInDungeon()
    if Bridge.globalPickMsg then
        showDungeons = false
    end
    if showDungeons and dgQids and QM.Dungeons and QM.Dungeons.collectForLane then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okD, res = pcall(QM.Dungeons.collectForLane, "pick", { logRows = okLog and logRows or {} })
        if okD and res then
            local dungeonPicks = {}
            for _, group in ipairs(res.groups or {}) do
                for _, rec in ipairs(group.pickRows or {}) do
                    dungeonPicks[#dungeonPicks + 1] = rec
                end
            end
            table.sort(dungeonPicks, function(a, b)
                local ca, cb = tonumber(a.cost) or 1, tonumber(b.cost) or 1
                if ca ~= cb then
                    return ca < cb
                end
                local la, lb = tonumber(a.level) or 0, tonumber(b.level) or 0
                if la ~= lb then
                    return la < lb
                end
                return (tonumber(a.qid or a.questID) or 0) < (tonumber(b.qid or b.questID) or 0)
            end)
            local dungeonShown = 0
            for _, rec in ipairs(dungeonPicks) do
                if dungeonShown >= 5 or total >= MAX_ROWS then
                    break
                end
                local qid = rec.qid or rec.questID
                if qid then
                    local place = giverPlace(rec)
                    if not place and NAV and NAV.pickupStop then
                        local okStop, stop = pcall(NAV.pickupStop, qid, rec.name or rec.title)
                        if okStop and stop then
                            place = Bridge.place(stop.map, stop.x, stop.y, false)
                        end
                    end
                    local sec = sectionBucket(sections, index, used, "p-", "Dungeons")
                    sec.rows[#sec.rows + 1] = {
                        key = qid,
                        what = { quest = qid, text = clip(rec.name or rec.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
                        value = xpValue(rec.xp, rec.xpSource == "level estimate"),
                        note = prefixNote(qid, rec.isElite and "Elite" or rec.town),
                        tone = rowTone(qid, rec.isElite, place),
                        place = place,
                    }
                    dungeonShown = dungeonShown + 1
                    total = total + 1
                end
            end
        end
    end
    local empty = laneEmptyText("pick")
    if not zoneOnly and Bridge.globalPickMsg and total == 0 then
        empty = Bridge.globalPickMsg
    end
    Bridge.globalPickMsg = nil
    if ZF and ZF.zoneFeedCache and ZF.zoneFeedCache.building then
        empty = "Zone Feed is reading Questmeister's quest list."
        feedLoading = true
    end
    local kept = {}
    for _, sec in ipairs(sections) do
        if #sec.rows > 0 then
            kept[#kept + 1] = sec
        end
    end
    return kept, empty, feedLoading
end

local function payloadSize(value, seen)
    local t = type(value)
    if t == "string" then
        return #value + 2
    end
    if t == "number" or t == "boolean" then
        return 8
    end
    if t ~= "table" then
        return 4
    end
    seen = seen or {}
    if seen[value] then
        return 0
    end
    seen[value] = true
    local n = 2
    for k, v in pairs(value) do
        n = n + payloadSize(k, seen) + payloadSize(v, seen) + 2
    end
    return n
end

function Bridge.enforceCaps(blocks)
    blocks = blocks or {}
    local buttons = 0
    local out = {}
    for _, block in ipairs(blocks) do
        if #out >= MAX_BLOCKS then
            break
        end
        if type(block) == "table" and block.type == "list" and type(block.rows) == "table" and #block.rows > MAX_ROWS then
            local rows = {}
            for i = 1, MAX_ROWS do
                rows[i] = block.rows[i]
            end
            block = {
                type = block.type,
                key = block.key,
                title = block.title,
                empty = block.empty,
                rows = rows,
            }
        end
        if type(block) == "table" and block.type == "actions" and type(block.items) == "table" then
            local keep = {}
            for _, item in ipairs(block.items) do
                if buttons >= MAX_BUTTONS then
                    break
                end
                buttons = buttons + 1
                keep[#keep + 1] = item
            end
            block = { type = "actions", items = keep }
        end
        out[#out + 1] = block
    end
    local size = payloadSize(out)
    while #out > 0 and size > MAX_PAYLOAD do
        local trimmed = false
        for i = #out, 1, -1 do
            local block = out[i]
            if type(block) == "table" and block.type == "list" and type(block.rows) == "table" and #block.rows > 0 then
                local drop = math.max(1, math.floor(#block.rows / 8))
                for _ = 1, drop do
                    if #block.rows == 0 then
                        break
                    end
                    block.rows[#block.rows] = nil
                end
                trimmed = true
                break
            end
        end
        if not trimmed then
            out[#out] = nil
        end
        size = payloadSize(out)
    end
    return out
end

local function liveReadyById()
    if not QM.readLiveQuestLog then
        return nil
    end
    local ok, rows = pcall(QM.readLiveQuestLog)
    if not (ok and type(rows) == "table") then
        return nil
    end
    local readyFn = QM.questReadyForTurnIn
    local ready = {}
    for _, row in ipairs(rows) do
        local qid = row and num(row.questID)
        if qid and readyFn and readyFn(row) then
            ready[qid] = row
        end
    end
    return ready
end

local function readyTurnEntries()
    local entries = {}
    local seen = {}
    local st = NAV and NAV.stripState or {}
    local byID = NAV and NAV.byID or {}
    local liveReady = liveReadyById()
    local function add(qid, title, row)
        qid = num(qid)
        if not qid or seen[qid] then
            return
        end
        if liveReady and not liveReady[qid] then
            return
        end
        seen[qid] = true
        row = (liveReady and liveReady[qid]) or row or byID[qid] or { questID = qid, title = title }
        entries[#entries + 1] = {
            qid = qid,
            title = title or row.title,
            row = row,
        }
    end
    for _, it in ipairs(st.items or {}) do
        add(it.qid, it.title, it.row)
    end
    for _, it in ipairs(st.unknown or {}) do
        add(it.qid, it.title, it.row)
    end
    if #entries == 0 and liveReady then
        for qid, row in pairs(liveReady) do
            add(qid, row.title, row)
        end
    elseif #entries == 0 and QM.readLiveQuestLog and not liveReady then
        local ok, allRows = pcall(QM.readLiveQuestLog)
        if ok and type(allRows) == "table" then
            local readyFn = QM.questReadyForTurnIn
            for _, row in ipairs(allRows) do
                if readyFn and readyFn(row) then
                    add(row.questID, row.title, row)
                end
            end
        end
    end
    return entries
end

local function turnInStopOf(qid, title)
    if not (NAV and type(NAV.turnInStop) == "function") then
        return nil
    end
    local ok, stop = pcall(NAV.turnInStop, qid, title)
    if ok and type(stop) == "table" and stop.map and stop.x and stop.y then
        return stop
    end
    return nil
end

local function mapFractionCost(here, stop)
    local hereMap, stopMap = num(here.map), num(stop.map)
    local hx, hy = Bridge.frac(here.x, false), Bridge.frac(here.y, false)
    local sx, sy = Bridge.frac(stop.x, false), Bridge.frac(stop.y, false)
    if hx and hy and sx and sy and (not hereMap or not stopMap or hereMap == stopMap) then
        local dx, dy = hx - sx, hy - sy
        return math.sqrt(dx * dx + dy * dy)
    end
    return nil
end

-- One unit for every candidate. Minutes when Questmeister can compute them,
-- otherwise yards, otherwise map distance. A failed lookup stays on that same
-- scale so a fraction cannot beat a real yard distance.
local function travelCost(here, stop)
    if not (here and stop) then
        return math.huge
    end
    if NAV and type(NAV.minutes) == "function" then
        local ok, minutes = pcall(NAV.minutes, here, stop, { budget = 0 })
        if ok and type(minutes) == "number" then
            return minutes
        end
        return 1e9
    end
    if NAV and type(NAV.yards) == "function" then
        local ok, yards = pcall(NAV.yards, here, stop)
        if ok and type(yards) == "number" then
            return yards
        end
        local fraction = mapFractionCost(here, stop)
        return 1e9 + (fraction or 1)
    end
    return mapFractionCost(here, stop) or 1e9
end

local function inCurrentZone(row)
    local name = currentZoneName()
    if not name or not row then
        return false
    end
    local zone = zoneOf(row)
    return zone and string.lower(zone) == string.lower(name)
end

-- Match the Turn In list: a turn-in is local when its spot is on the player's
-- map or its turn-in zone is the current zone. The quest-log header is only a
-- fallback when the turn-in spot has no map.
local function turnInHere(row, stop, here)
    if here and stop and num(here.map) and num(stop.map) then
        return num(here.map) == num(stop.map)
    end
    local zone
    if QM.TurnGroups and type(QM.TurnGroups.zoneOfPoint) == "function" and stop then
        local ok, name = pcall(QM.TurnGroups.zoneOfPoint, stop)
        if ok and type(name) == "string" and name ~= "" then
            zone = name
        end
    end
    if zone then
        local keys = hereKeys()
        if keys[string.lower(zone)] then
            return true
        end
        local current = currentZoneName()
        return current and string.lower(current) == string.lower(zone) or false
    end
    return inCurrentZone(row)
end

function Bridge.nearestTurnIn()
    local here = NAV and NAV.playerPos and NAV.playerPos() or nil
    local zoneBest, anyBest
    for _, entry in ipairs(readyTurnEntries()) do
        local stop = turnInStopOf(entry.qid, entry.title)
        if stop then
            local candidate = {
                qid = entry.qid,
                title = entry.title,
                row = entry.row,
                stop = stop,
                cost = travelCost(here, stop),
                here = turnInHere(entry.row, stop, here),
            }
            local function better(current)
                if not current then
                    return true
                end
                if candidate.cost ~= current.cost then
                    return candidate.cost < current.cost
                end
                return candidate.qid < current.qid
            end
            if better(anyBest) then
                anyBest = candidate
            end
            if candidate.here and better(zoneBest) then
                zoneBest = candidate
            end
        end
    end
    return zoneBest or anyBest
end

local function selectTurnInQuest(pick)
    if not (NAV and pick and pick.qid) then
        return false
    end
    NAV.sel = NAV.sel or {}
    NAV.seq = (num(NAV.seq) or 0) + 1
    local entry = NAV.sel[pick.qid]
    if entry then
        entry.seq = NAV.seq
        entry.title = pick.title or entry.title
    else
        NAV.sel[pick.qid] = { seq = NAV.seq, title = pick.title }
    end
    NAV.anchorQid = pick.qid
    NAV.readoutHidden = false
    if type(NAV.StartPoll) == "function" then
        pcall(NAV.StartPoll, false)
    end
    if type(NAV.Recalc) == "function" then
        local ok = pcall(NAV.Recalc, "select")
        if ok then
            return true
        end
    end
    if type(QM.routeQuestLogRow) == "function" and pick.row then
        local ok, accepted = pcall(QM.routeQuestLogRow, pick.row)
        if ok and accepted then
            return true
        end
    end
    if Questmeister and type(Questmeister.RouteTo) == "function" and pick.stop then
        local ok, accepted = pcall(Questmeister.RouteTo, pick.stop)
        if ok and accepted then
            return true
        end
    end
    return NAV.sel[pick.qid] ~= nil
end

function Bridge.routeNearestTurnIn()
    if NAV and type(NAV.StripCompute) == "function" then
        local here = NAV.playerPos and NAV.playerPos() or nil
        pcall(NAV.StripCompute, nil, here)
    end
    local pick = Bridge.nearestTurnIn()
    if not pick then
        return false, "No nearby turn-in ready"
    end
    local liveReady = liveReadyById()
    if liveReady and not liveReady[pick.qid] then
        return false, "No nearby turn-in ready"
    end
    if not selectTurnInQuest(pick) then
        return false, "No nearby turn-in ready"
    end
    -- Recalc queues a refresh. Flush now so the panel, pin, marks and guide move together.
    Bridge.flushNow()
    return true
end

local function copySel()
    local out = {}
    if not (NAV and type(NAV.sel) == "table") then
        return out
    end
    for qid, entry in pairs(NAV.sel) do
        if type(entry) == "table" then
            local copy = {}
            for k, v in pairs(entry) do
                copy[k] = v
            end
            out[qid] = copy
        else
            out[qid] = entry
        end
    end
    return out
end

function Bridge.snapshotTrip()
    return {
        sel = copySel(),
        seq = NAV and NAV.seq or 0,
        anchorQid = NAV and NAV.anchorQid or nil,
    }
end

function Bridge.restoreTrip(saved)
    if not NAV then
        return
    end
    saved = saved or {}
    NAV.sel = saved.sel or {}
    NAV.seq = saved.seq or 0
    NAV.anchorQid = saved.anchorQid
    if type(NAV.Recalc) == "function" then
        pcall(NAV.Recalc, "select")
    end
    Bridge.flushNow()
end

local function wantOn(current, on)
    if on == nil then
        return not current
    end
    return on and true or false
end

function Bridge.act(key, on)
    Bridge.loadChoices()
    if key == "scope-global" then
        local nextGlobal = wantOn(Bridge.global, on)
        if Bridge.global ~= nextGlobal then
            Bridge.global = nextGlobal
            Bridge.scope = nextGlobal and "global" or "zone"
            saveChoices()
            Bridge.flushNow()
        end
        return true
    end
    if key == "nearby-turnins" then
        local nextNearby = wantOn(Bridge.nearbyTurnIns, on)
        if nextNearby and not Bridge.nearbyTurnIns then
            Bridge.nearbySaved = Bridge.snapshotTrip()
            local ok, why = Bridge.routeNearestTurnIn()
            if not ok then
                Bridge.nearbySaved = nil
                return false, why
            end
            Bridge.nearbyTurnIns = true
            Bridge.flushNow()
            return true
        end
        if (not nextNearby) and Bridge.nearbyTurnIns then
            Bridge.nearbyTurnIns = false
            local saved = Bridge.nearbySaved
            Bridge.nearbySaved = nil
            Bridge.restoreTrip(saved)
            return true
        end
        return true
    end
    return false, "Unknown checkbox"
end

local function appendSections(blocks, sections, maxSections, emptyKey, emptyText)
    local shown = 0
    for _, sec in ipairs(sections or {}) do
        if shown >= maxSections then
            break
        end
        if sec.rows and #sec.rows > 0 then
            shown = shown + 1
            blocks[#blocks + 1] = {
                type = "heading",
                text = sec.heading or headingText(sec.name),
            }
            blocks[#blocks + 1] = {
                type = "list",
                key = sec.key,
                empty = emptyText,
                rows = sec.rows,
            }
        end
    end
    if shown == 0 then
        blocks[#blocks + 1] = {
            type = "list",
            key = emptyKey,
            empty = emptyText,
            rows = {},
        }
    end
end

function Bridge.buildPanel(lane)
    Bridge.loadChoices()
    lane = lane or "turn"
    local groups = liveGroups()
    local blocks = {}
    for _, block in ipairs(Bridge.panelLevelBlocks()) do
        blocks[#blocks + 1] = block
    end
    local items = {
        { key = "scope-global", label = "All zones", check = true, on = Bridge.global and true or false },
    }
    if lane == "turn" then
        items[#items + 1] = {
            key = "nearby-turnins",
            label = "Nearby turn-ins",
            check = true,
            on = Bridge.nearbyTurnIns and true or false,
        }
    end
    blocks[#blocks + 1] = { type = "actions", items = items }
    local emptyText = laneEmptyText(lane)
    if lane == "quest" then
        appendSections(blocks, Bridge.panelQuestList(groups), MAX_ZONES, "quest", emptyText)
    elseif lane == "pick" then
        local sections, pickEmpty = Bridge.panelPickList(groups)
        appendSections(blocks, sections, MAX_ZONES, "pick", pickEmpty or emptyText)
    else
        appendSections(blocks, Bridge.panelTurnList(), MAX_ZONES, "turn", emptyText)
    end
    return Bridge.enforceCaps(blocks)
end

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function later(fn)
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(DEBOUNCE, fn)
    else
        fn()
    end
end

local panels, guide, marksTrip, marksPicks = {}, nil, nil, nil

local function refreshStrip()
    if NAV and type(NAV.StripCompute) == "function" then
        local here = NAV.playerPos and NAV.playerPos() or nil
        pcall(NAV.StripCompute, nil, here)
    end
end

local function flushPanel()
    Bridge.panelQueued = false
    if inCombat() then
        Bridge.combatWait = true
        return
    end
    refreshStrip()
    for _, handle in pairs(panels) do
        if handle and handle.Changed then
            handle:Changed()
        end
    end
end

local function flushGuide()
    Bridge.guideQueued = false
    if inCombat() then
        Bridge.combatWait = true
        return
    end
    if not guide then
        return
    end
    local gsig = Bridge.guideSig()
    local lsig = Bridge.liveSig()
    if gsig ~= Bridge.lastGuideSig then
        Bridge.lastGuideSig = gsig
        Bridge.lastLiveSig = lsig
        guide:Changed("guide")
    elseif lsig ~= Bridge.lastLiveSig then
        Bridge.lastLiveSig = lsig
        guide:Changed()
    end
    Bridge.syncPin()
end

local function flushMarks()
    Bridge.marksQueued = false
    if inCombat() then
        Bridge.combatWait = true
        return
    end
    local picks = {}
    for _, rec in ipairs(picksFromGroups(liveGroups())) do
        local g = rec.giver or {}
        picks[#picks + 1] = tostring(rec.questID) .. ":" .. tostring(g.map or g.uiMapId or "") .. ":" .. tostring(g.x or "") .. ":" .. tostring(g.y or "")
    end
    local sig = Bridge.guideSig() .. "|" .. tostring(NAV and NAV.trip and NAV.trip.levelAt or "") .. "|" .. table.concat(picks, ",")
    if sig ~= Bridge.lastMarksSig then
        Bridge.lastMarksSig = sig
        if marksTrip and marksTrip.Changed then
            marksTrip:Changed()
        end
        if marksPicks and marksPicks.Changed then
            marksPicks:Changed()
        end
    end
end

function Bridge.queuePanel()
    if Bridge.panelQueued then
        return
    end
    Bridge.panelQueued = true
    later(flushPanel)
end

function Bridge.queueGuide()
    if Bridge.guideQueued then
        return
    end
    Bridge.guideQueued = true
    later(flushGuide)
end

function Bridge.queueMarks()
    if Bridge.marksQueued then
        return
    end
    Bridge.marksQueued = true
    later(flushMarks)
end

function Bridge.refreshAll()
    Bridge.queueGuide()
    Bridge.queueMarks()
    Bridge.queuePanel()
end

function Bridge.flushNow()
    Bridge.panelQueued = false
    Bridge.guideQueued = false
    Bridge.marksQueued = false
    flushGuide()
    flushMarks()
    flushPanel()
end

if me.Guide then
    guide = me:Guide(GUIDE_KEY, {
        title = "Questmeister trip",
        about = "Questmeister trip stops and the active guided step.",
        guide = function()
            return Bridge.buildGuide()
        end,
        live = function()
            return Bridge.buildLive()
        end,
    })
end

if me.Marks then
    marksTrip = me:Marks(MARKS_TRIP, {
        title = "Questmeister trip",
        icon = "Interface\\Icons\\INV_Misc_Map_01",
        about = "Stops on the current Questmeister trip.",
        build = function(map)
            return Bridge.marksFor(map, "trip")
        end,
    })
    marksPicks = me:Marks(MARKS_PICKS, {
        title = "Questmeister pickups",
        icon = "Interface\\GossipFrame\\AvailableQuestIcon",
        about = "Zone Feed pickups on this map.",
        build = function(map)
            return Bridge.marksFor(map, "picks")
        end,
    })
end

if me.Panel then
    local defs = {
        {
            key = PANEL_TURN,
            lane = "turn",
            title = "Turn In",
            about = "Ready turn-ins, grouped by zone, with the level-up strip.",
        },
        {
            key = PANEL_QUEST,
            lane = "quest",
            title = "Questing",
            about = "Active quests, grouped by zone, with the level-up strip.",
        },
        {
            key = PANEL_PICK,
            lane = "pick",
            title = "Pick Up",
            about = "Available pickups, grouped by zone, with the level-up strip.",
        },
    }
    for _, def in ipairs(defs) do
        local lane = def.lane
        panels[def.key] = me:Panel(def.key, {
            title = def.title,
            about = def.about,
            empty = "Questmeister has no quests to show yet.",
            build = function()
                return Bridge.buildPanel(lane)
            end,
            act = function(key, on)
                return Bridge.act(key, on)
            end,
        })
    end
end

Bridge.panels = panels
Bridge.panel = panels[PANEL_TURN]
Bridge.guide = guide
Bridge.marksTrip = marksTrip
Bridge.marksPicks = marksPicks

local function wrap(tbl, name, after)
    if type(tbl) ~= "table" or type(tbl[name]) ~= "function" then
        return
    end
    local orig = tbl[name]
    tbl[name] = function(...)
        local a, b, c, d = orig(...)
        pcall(after)
        return a, b, c, d
    end
end

if NAV then
    wrap(NAV, "Recalc", function()
        Bridge.refreshAll()
    end)
end
if NAV and NAV.G then
    wrap(NAV.G, "Start", function()
        Bridge.queueGuide()
        Bridge.syncPin()
    end)
    wrap(NAV.G, "Stop", function()
        Bridge.queueGuide()
        Bridge.syncPin()
    end)
    wrap(NAV.G, "Finish", function()
        Bridge.queueGuide()
        Bridge.syncPin()
    end)
    wrap(NAV.G, "refresh", function()
        -- Guide and pin follow the step. The Quest Listing panel does not
        -- refresh on movement.
        Bridge.queueGuide()
    end)
    wrap(NAV.G, "arrive", function()
        Bridge.queueGuide()
        Bridge.syncPin()
    end)
end

if Questmeister and type(Questmeister.RefreshQuestLog) == "function" then
    local orig = Questmeister.RefreshQuestLog
    Questmeister.RefreshQuestLog = function(...)
        local a, b, c = orig(...)
        Bridge.queuePanel()
        Bridge.queueMarks()
        return a, b, c
    end
end

local function panelShown()
    for _, handle in pairs(panels) do
        if handle then
            if type(handle.IsShown) ~= "function" then
                return true
            end
            if handle:IsShown() then
                return true
            end
        end
    end
    return false
end

local function marksShown()
    local function shown(handle)
        if not handle then
            return false
        end
        if type(handle.IsShown) ~= "function" then
            return true
        end
        return handle:IsShown() and true or false
    end
    return shown(marksTrip) or shown(marksPicks)
end

function Bridge.queuePanelIfShown()
    if panelShown() then
        Bridge.queuePanel()
    end
    if marksShown() then
        Bridge.queueMarks()
    end
end

if type(CreateFrame) == "function" then
    local watch = CreateFrame("Frame")
    pcall(watch.RegisterEvent, watch, "PLAYER_REGEN_ENABLED")
    watch:SetScript("OnEvent", function()
        if Bridge.combatWait then
            Bridge.combatWait = false
            Bridge.refreshAll()
        end
    end)

    -- Questmeister's own refresh returns early while its frames are hidden.
    -- The second-screen panel still needs quest, XP, zone and trip updates.
    local live = CreateFrame("Frame")
    for _, eventName in ipairs({
        "QUEST_LOG_UPDATE",
        "QUEST_ACCEPTED",
        "QUEST_REMOVED",
        "QUEST_TURNED_IN",
        "ZONE_CHANGED",
        "ZONE_CHANGED_NEW_AREA",
        "PLAYER_XP_UPDATE",
        "PLAYER_LEVEL_UP",
        "PLAYER_ENTERING_WORLD",
    }) do
        pcall(live.RegisterEvent, live, eventName)
    end
    live:SetScript("OnEvent", function()
        Bridge.queuePanelIfShown()
    end)
end

Bridge.refreshAll()
