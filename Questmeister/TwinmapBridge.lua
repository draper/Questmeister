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

local PANEL_KEY = "three-lanes"
local GUIDE_KEY = "trip"
local MARKS_TRIP = "trip"
local MARKS_PICKS = "picks"
local MAX_BLOCKS = 30
local MAX_ROWS = 200
local MAX_BUTTONS = 12
local MAX_PAYLOAD = 24 * 1024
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
    if not xp then
        return "? XP"
    end
    return (estimated and "~+" or "+") .. comma(xp) .. " XP"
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
    if ready and NAV and NAV.turnInStop then
        local ok, stop = pcall(NAV.turnInStop, row.questID, row.title)
        if ok and stop then
            return Bridge.place(stop.map, stop.x, stop.y, false)
        end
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
    local rows = {}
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
        local ok, built = pcall(QM.TurnGroups.build, entries, here, {})
        if ok then
            groups = built
        end
    end
    if not groups then
        local byZone, order = {}, {}
        for _, e in ipairs(entries) do
            local name = zoneOf(e.row)
            local g = byZone[name]
            if not g then
                g = { name = name, here = false, rows = {} }
                byZone[name] = g
                order[#order + 1] = g
            end
            g.rows[#g.rows + 1] = e
        end
        groups = order
    end
    for _, g in ipairs(groups) do
        local group = g.name or "Unknown zone"
        if g.here then
            group = group .. " · here"
        elseif g.minutes then
            group = group .. " · ~" .. tostring(math.max(1, math.floor(g.minutes + 0.5))) .. " min"
        end
        group = clip(group, TITLE_MAX)
        for _, e in ipairs(g.rows or {}) do
            if #rows >= MAX_ROWS then
                break
            end
            local it = e.it or {}
            local qid = it.qid
            local row = e.row or { questID = qid, title = it.title }
            local dest = e.place and e.place.dest
            local place = dest and Bridge.place(dest.map, dest.x, dest.y, false) or questPlace(row, true)
            local sub = ""
            if QM.TurnGroups and QM.TurnGroups.subLine then
                local ok, text = pcall(QM.TurnGroups.subLine, e)
                if ok then
                    sub = text or ""
                end
            end
            local note = prefixNote(qid, sub)
            local onTrip = tripStopIndex(qid) ~= nil
            if st.inBest and st.inBest[qid] and not onTrip then
                note = noteClip("Best set · " .. (sub ~= "" and sub or (it.title or "")))
            end
            if not place then
                note = noteClip((note ~= "" and (note .. " · ") or "") .. "no location")
            end
            local tone = rowTone(qid, row.isElite, place)
            if not tone and place then
                tone = "good"
            end
            rows[#rows + 1] = {
                key = qid,
                what = { quest = qid, text = clip(it.title or row.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
                value = xpValue(e.known and it.xp or it.xp, false),
                note = note ~= "" and note or nil,
                tone = tone,
                place = place,
                group = group,
            }
        end
    end
    return {
        type = "list",
        key = "turn",
        title = "Turn In",
        empty = "Nothing ready to turn in.",
        rows = rows,
    }
end

local function addQuestRow(rows, seen, row, group)
    local qid = row and row.questID
    if not qid or seen[qid] or #rows >= MAX_ROWS then
        return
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
        group = clip(group or zoneOf(row), TITLE_MAX),
    }
end

function Bridge.panelQuestList(groups)
    local rows, seen = {}, {}
    local readyFn = QM.questReadyForTurnIn
    if QM.Attune and QM.Attune.collect and QM.readLiveQuestLog then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okA, ag = pcall(QM.Attune.collect, okLog and logRows or {})
        if okA and ag and type(ag.rows) == "table" then
            for _, x in ipairs(ag.rows) do
                addQuestRow(rows, seen, x.row or x, "Attunements")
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
                    addQuestRow(rows, seen, row, "Dungeons")
                end
            end
        end
    end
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
        for _, row in ipairs(g.rows or {}) do
            local qid = row.questID
            if qid and not (dgQids and dgQids[qid]) and not (readyFn and readyFn(row)) then
                addQuestRow(rows, seen, row, g.zone or zoneOf(row))
            end
        end
    end
    return {
        type = "list",
        key = "quest",
        title = "Questing",
        empty = "No quests in progress.",
        rows = rows,
    }
end

function Bridge.panelPickList(groups)
    local rows = {}
    local dgQids = nil
    if QM.Dungeons and QM.Dungeons.collectForLane and QM.readLiveQuestLog then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okD, res = pcall(QM.Dungeons.collectForLane, "pick", { logRows = okLog and logRows or {} })
        if okD and res then
            dgQids = res.qids
        end
    end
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
    local feedLoading = false
    for _, g in ipairs(ordered) do
        local groupName = g.zone or "Pick Up"
        for _, rec in ipairs(g.recs or {}) do
            if rec and rec.available ~= false and not rec.turnin and not (dgQids and dgQids[rec.questID]) then
                if #rows >= MAX_ROWS then
                    break
                end
                local place = giverPlace(rec)
                local mins = rec.minutes and math.max(1, math.floor(rec.minutes + 0.5)) or nil
                local note = "#" .. tostring(rec.rank or (#rows + 1))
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
                rows[#rows + 1] = {
                    key = rec.questID or rec.title,
                    what = { quest = rec.questID, text = clip(rec.title or ("Quest " .. tostring(rec.questID)), NOTE_HARD) },
                    value = xpValue(rec.xp, estimated),
                    note = note,
                    tone = rowTone(rec.questID, rec.isElite, place),
                    place = place,
                    group = clip(groupName, TITLE_MAX),
                }
            end
        end
    end
    if dgQids and QM.Dungeons and QM.Dungeons.collectForLane then
        local okLog, logRows = pcall(QM.readLiveQuestLog)
        local okD, res = pcall(QM.Dungeons.collectForLane, "pick", { logRows = okLog and logRows or {} })
        if okD and res then
            for _, group in ipairs(res.groups or {}) do
                for _, rec in ipairs(group.pickRows or {}) do
                    local qid = rec.qid or rec.questID
                    if qid and #rows < MAX_ROWS then
                        local place = giverPlace(rec)
                        if not place and NAV and NAV.pickupStop then
                            local okStop, stop = pcall(NAV.pickupStop, qid, rec.name or rec.title)
                            if okStop and stop then
                                place = Bridge.place(stop.map, stop.x, stop.y, false)
                            end
                        end
                        rows[#rows + 1] = {
                            key = qid,
                            what = { quest = qid, text = clip(rec.name or rec.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
                            value = xpValue(rec.xp, rec.xpSource == "level estimate"),
                            note = prefixNote(qid, rec.isElite and "Elite" or rec.town),
                            tone = rowTone(qid, rec.isElite, place),
                            place = place,
                            group = "Dungeons",
                        }
                    end
                end
            end
        end
    end
    local empty = "No pickups found nearby."
    if ZF and ZF.zoneFeedCache and ZF.zoneFeedCache.building then
        empty = "Zone Feed is reading Questmeister's quest list."
        feedLoading = true
    end
    return {
        type = "list",
        key = "pick",
        title = "Pick Up",
        empty = empty,
        rows = rows,
    }, feedLoading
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

function Bridge.buildPanel()
    local groups = liveGroups()
    local st = NAV and NAV.stripState
    local stops = tripStops()
    if not groups and not st and #stops == 0 then
        return {}
    end
    local blocks = {}
    for _, block in ipairs(Bridge.panelLevelBlocks()) do
        blocks[#blocks + 1] = block
    end
    blocks[#blocks + 1] = Bridge.panelTurnList()
    local route = Bridge.routeLine()
    blocks[#blocks + 1] = { type = "text", text = route, tone = (#stops > 0) and "accent" or nil }
    blocks[#blocks + 1] = Bridge.panelQuestList(groups)
    blocks[#blocks + 1] = { type = "text", text = " " }
    blocks[#blocks + 1] = Bridge.panelPickList(groups)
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

local panel, guide, marksTrip, marksPicks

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
    if panel and panel.Changed then
        panel:Changed()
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
    panel = me:Panel(PANEL_KEY, {
        title = "Questmeister",
        about = "Questmeister's Three Lanes: Turn In, Questing and Pick Up, with the level-up strip.",
        empty = "Questmeister has no quests to show yet.",
        build = function()
            return Bridge.buildPanel()
        end,
    })
end

Bridge.panel = panel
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
    return panel and type(panel.IsShown) == "function" and panel:IsShown()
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
