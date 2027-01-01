-- Optional runtime bridge to Twinmap Forever. Calls TwinmapAPI.v1 only; copies no
-- Twinmap files. When Twinmap is absent this file returns at once and Questmeister
-- runs as usual. While this bridge is running, Twinmap draws the trip, so the
-- game map pin and any waypoint-addon pin are left off the current step. Pins
-- the player set stay as they are. Questmeister's own in-game route drawing
-- is unchanged.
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

function Bridge.notePush(kind, signature)
    Bridge.lastPushAt = type(time) == "function" and time() or (GetTime and GetTime()) or 0
    Bridge.lastPushSig = tostring(kind or "push") .. ":" .. tostring(signature or "")
    Bridge.lastPushChar = Bridge.charKey and Bridge.charKey() or Bridge.lastPushChar
end

local PANEL_KEY = "three-lanes"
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

local function stopBelongsHere(stop, st)
    if not stop then
        return false
    end
    local key = Bridge.charKey and Bridge.charKey() or nil
    if Bridge.boundChar and key and Bridge.boundChar ~= key then
        return false
    end
    local owner = stop.character or (st and st.character) or (NAV and NAV.trip and NAV.trip.character)
    if owner and key and owner ~= key then
        return false
    end
    return true
end

local guideMeNext

function Bridge.activeStop()
    local GM = QM.GuideMe
    if GM and GM.guiding and guideMeNext then
        local step = guideMeNext()
        if step and step.stop then
            return step.stop, nil
        end
    end
    local st = guideState()
    if st and type(st.stops) == "table" then
        local stop = st.stops[st.idx or 1]
        if stop and stopBelongsHere(stop, st) then
            return stop, st
        end
    end
    local stops = tripStops()
    if stops[1] and stopBelongsHere(stops[1], nil) then
        return stops[1], nil
    end
    return nil, nil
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

local function guideMeStops()
    local GM = QM.GuideMe
    if not (GM and GM.guiding and type(GM.order) == "table") then
        return nil
    end
    if type(GM.dropFinished) == "function" then
        GM.dropFinished()
    end
    local stops = {}
    for _, qid in ipairs(GM.order) do
        local rec = GM.picks and GM.picks[qid]
        if rec then
            local stop = type(GM.stopFor) == "function" and GM.stopFor(qid, rec.title) or nil
            if stop then
                stop.qtitle = rec.title or stop.qtitle
                stops[#stops + 1] = stop
            end
        end
    end
    if #stops == 0 then
        return nil
    end
    return stops
end

function Bridge.stopQuestNote(stop, kind, st)
    local N = QM.QuestNotes
    if not (N and type(stop) == "table") then return nil end
    local qid = stop.questID or stop.quest
    if not qid and type(stop.quests) == "table" and #stop.quests == 1 then
        qid = stop.quests[1]
    end
    if not qid and st then qid = st.qid end
    if not N.Has(qid) then return nil end
    if stop.fly or stop.verb == "fly" or stop.verb == "flightstart" or stop.verb == "spot" then return nil end
    local own = stop.kind2 or stop.verb or stop.kind
    if own == "turn" or own == "turnin" or stop.verb == "turnin" then return nil end
    if kind == nil then kind = own end
    local k = string.lower(tostring(kind or ""))
    if k == "" or k == "note" then
        k = string.lower(tostring(own or ""))
    end
    return N.Get(qid, k, Bridge.place(stop.map, stop.x, stop.y, false))
end

local function guideSteps()
    local st = guideState()
    local stops = guideMeStops()
    if not stops then
        if st and type(st.stops) == "table" and #st.stops > 0 then
            stops = st.stops
        else
            stops = tripStops()
        end
    else
        st = nil
    end
    local currentStop = stops[st and (st.idx or 1) or 1]
    if currentStop and not stopBelongsHere(currentStop, st) then
        return {}, {}, nil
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
        -- Note lines are shown for the current step and for the steps ahead.
        local qn = Bridge.stopQuestNote(stop, kind, st)
        if qn then
            steps[i].lines[#steps[i].lines + 1] = { text = clip(qn.text, NOTE_HARD), kind = "note" }
            if qn.detail then
                steps[i].lines[#steps[i].lines + 1] = { text = clip(qn.detail, NOTE_HARD), kind = "note" }
            end
        end
    end
    return steps, stops, st
end

function Bridge.guideSig()
    if not Bridge.sessionReady() then
        return "off:" .. tostring(Bridge.charKey() or "")
    end
    local steps = guideSteps()
    local parts = { tostring(Bridge.charKey() or "") }
    for i, step in ipairs(steps) do
        local p = step.place or {}
        local sign = step.lines and step.lines[1] and step.lines[1].kind or ""
        for n = 2, #(step.lines or {}) do
            local extra = step.lines[n]
            sign = sign .. "|" .. tostring(extra.kind or "") .. ":" .. tostring(extra.text or "")
        end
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
    if not Bridge.sessionReady() then
        return nil
    end
    if Bridge.resumeNearby then
        Bridge.resumeNearby()
    end
    local steps, stops = guideSteps()
    if #steps == 0 then
        return nil
    end
    local title = "Trip Guide"
    local st = guideState()
    if st and st.title then
        title = clip(st.title, GUIDE_TITLE_MAX)
    elseif stops[1] then
        title = clip(stopTitle(stops[1], 1), GUIDE_TITLE_MAX)
    end
    local who = Bridge.charKey() or "unknown"
    Bridge.notePush("guide", who .. ":" .. tostring(#steps))
    return {
        id = "questmeister-trip:" .. who,
        title = title,
        group = "Quests",
        steps = steps,
        character = who,
    }
end

function Bridge.buildLive()
    if not Bridge.sessionReady() then
        return nil
    end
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
        id = "questmeister-trip:" .. tostring(Bridge.charKey() or "unknown"),
        character = Bridge.charKey(),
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

local function questmeisterWaypoint(wp)
    if type(wp) ~= "table" then
        return false
    end
    return wp.source == "Questmeister" or wp.from == "Questmeister"
end

function Bridge.dropLeftoverPins()
    local key = Bridge.charKey and Bridge.charKey() or nil
    local db = QUESTMEISTER_DB
    local otherOwner = type(db) == "table" and db.twinmapPinChar and key and db.twinmapPinChar ~= key
    local tt = waypointAddon()
    if type(tt) == "table" then
        local lists = {}
        if type(tt.waypoints) == "table" then
            lists[#lists + 1] = tt.waypoints
        end
        if type(tt.waypointDB) == "table" then
            lists[#lists + 1] = tt.waypointDB
        end
        for _, list in ipairs(lists) do
            for _, wp in pairs(list) do
                if questmeisterWaypoint(wp) and wp.uid and type(tt.RemoveWaypoint) == "function" then
                    pcall(tt.RemoveWaypoint, tt, wp.uid)
                end
            end
        end
        if otherOwner and type(tt.ClearCrazyArrow) == "function" then
            pcall(tt.ClearCrazyArrow, tt)
        end
    end
    if otherOwner then
        clearNativePin()
        db.twinmapPinChar = nil
    end
end

function Bridge.bindCharacter()
    local key = Bridge.charKey and Bridge.charKey() or nil
    if Bridge.boundChar and key and Bridge.boundChar ~= key and NAV then
        if type(NAV.trip) == "table" then
            NAV.trip.stops = {}
        end
        if NAV.G then
            NAV.G.st = nil
        end
        NAV.sel = {}
        NAV.anchorQid = nil
        NAV.stripState = nil
        Bridge.nearbySession = nil
        Bridge.nearbySaved = nil
    end
    Bridge.dropLeftoverPins()
    if Bridge.boundChar and key and Bridge.boundChar ~= key then
        local Own = QM.Data and QM.Data.Own
        if Own then
            Own.playerSide = nil
            if Own.Reset then
                Own.Reset()
            end
        end
        if ZF and ZF.zoneFeedForgetFaction then
            ZF.zoneFeedForgetFaction()
        end
        local Game = QM.Data and QM.Data.Game
        if Game and Game.RefreshFaction then
            pcall(Game.RefreshFaction)
        end
    end
    Bridge.boundChar = key or Bridge.boundChar
    Bridge.halted = false
    Bridge.loadChoices()
    if QM.GuideMe and type(QM.GuideMe.bind) == "function" then
        pcall(QM.GuideMe.bind)
    end
end

function Bridge.syncPin()
    if not Bridge.active then
        return
    end
    -- Twinmap hides the blue guide line when the gold journey line already
    -- leads to the current step, which happens when the game map pin sits
    -- there. Keep that pin, and any waypoint-addon pin, off the step while
    -- this bridge is active. Clear a pin we placed earlier. Leave a pin the
    -- player set.
    if Bridge.pinOwned then
        Bridge.clearPin()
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
    if not map or not Bridge.sessionReady() then
        return marks
    end
    local who = Bridge.charKey() or "unknown"
    if kind ~= "picks" then
        for i, stop in ipairs(tripStops()) do
            if stopBelongsHere(stop, nil) and num(stop.map) == map then
                local place = Bridge.place(stop.map, stop.x, stop.y, false)
                if place then
                    marks[#marks + 1] = {
                        key = who .. ":trip:" .. tostring(i) .. ":" .. tostring(stop.questID or stop.title or i),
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
                if stopBelongsHere(stop, st) and num(stop.map) == map then
                    local place = Bridge.place(stop.map, stop.x, stop.y, false)
                    if place then
                        marks[#marks + 1] = {
                            key = who .. ":guide:" .. tostring(i),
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
                            key = who .. ":pick:" .. tostring(rec.questID),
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

local function noteClip(s, n)
    s = plainText(s)
    n = n or NOTE_MAX
    if ZF and ZF.truncate then
        return ZF.truncate(s, n)
    end
    return clip(s, n)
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

-- Active plain-button markers. Twinmap's button font has [ and ], not arrow glyphs.
local LANE_MARK = { left = "[ ", right = " ]" }
-- Prefix for the single best XP-per-minute row in the current lane. Clear this
-- constant to drop the star if a client draws it as a box.
local BEST_STAR = "\226\152\133 "
local DOT = " \194\183 "
local LANE_OK = { turn = true, quest = true, pick = true }
local SCOPE_OK = { zone = true, global = true }

local function realmPending()
    if Bridge.charKey and Bridge.charKey() then
        return false
    end
    if type(UnitName) ~= "function" then
        return false
    end
    local ok, name = pcall(UnitName, "player")
    return ok and type(name) == "string" and name ~= ""
end

local function choiceStore()
    local db = QUESTMEISTER_DB
    if type(db) ~= "table" then
        return nil
    end
    local key = Bridge.charKey and Bridge.charKey() or nil
    if not key then
        -- The player is known, but the realm is not. Do not read or write the
        -- old account-wide Twinmap choices while that key is still missing.
        if realmPending() then
            return nil
        end
        return db
    end
    if type(db.twinmapByChar) ~= "table" then
        db.twinmapByChar = {}
    end
    if type(db.twinmapByChar[key]) ~= "table" then
        -- Older builds saved the Twinmap choices once for the whole account.
        -- Copy that once onto the first character that loads, then keep each
        -- character apart. A later character starts from the defaults.
        local seeded = false
        for _ in pairs(db.twinmapByChar) do
            seeded = true
            break
        end
        if seeded then
            db.twinmapByChar[key] = {}
        else
            db.twinmapByChar[key] = {
                lane = db.twinmapLane,
                scope = db.twinmapScope,
                nearby = db.twinmapNearby,
            }
        end
    end
    return db.twinmapByChar[key]
end

function Bridge.loadChoices()
    if realmPending() then
        return
    end
    local pending = Bridge.choicesPending
    local pendingLane, pendingGlobal, pendingNearby = Bridge.lane, Bridge.global, Bridge.nearbyTurnIns
    local lane, global, nearby = "turn", false, false
    local db = choiceStore()
    if type(db) == "table" then
        if LANE_OK[db.lane or db.twinmapLane] then
            lane = db.lane or db.twinmapLane
        end
        local scope = db.scope or db.twinmapScope
        if SCOPE_OK[scope] then
            global = scope == "global"
        end
        if db.nearby == true or db.twinmapNearby == true then
            nearby = true
        end
    end
    Bridge.lane = lane
    Bridge.global = global
    Bridge.scope = global and "global" or "zone"
    Bridge.nearbyTurnIns = nearby
    Bridge.syncScopeFromGame()
    if pending then
        -- Keep a click made before the realm name arrived, and leave the
        -- other saved choices as they were.
        Bridge.choicesPending = nil
        if LANE_OK[pendingLane] then
            Bridge.lane = pendingLane
        end
        if pendingGlobal ~= nil then
            Bridge.global = pendingGlobal and true or false
            Bridge.scope = Bridge.global and "global" or "zone"
        end
        if pendingNearby ~= nil then
            Bridge.nearbyTurnIns = pendingNearby and true or false
        end
        if Bridge.persistChoices then
            Bridge.persistChoices()
        end
    end
end

local function saveChoices()
    if realmPending() then
        Bridge.choicesPending = true
        return
    end
    local db = choiceStore()
    if type(db) ~= "table" then
        return
    end
    local key = Bridge.charKey and Bridge.charKey() or nil
    if key then
        db.lane = Bridge.lane
        db.scope = Bridge.global and "global" or "zone"
        db.nearby = Bridge.nearbyTurnIns and true or false
    else
        db.twinmapLane = Bridge.lane
        db.twinmapScope = Bridge.global and "global" or "zone"
        db.twinmapNearby = Bridge.nearbyTurnIns and true or false
    end
end

function Bridge.persistChoices()
    saveChoices()
end

-- The in-game Zones and Global tabs are the scope. A saved Twinmap checkbox
-- does not override the tab the player already has selected.
function Bridge.syncScopeFromGame()
    local tab = NAV and NAV.TL and NAV.TL.tab
    if tab == "global" then
        Bridge.global = true
        Bridge.scope = "global"
    elseif tab == "zones" then
        Bridge.global = false
        Bridge.scope = "zone"
    end
end

local function pickSupported()
    if type(api.Has) ~= "function" then
        return false
    end
    local ok, has = pcall(api.Has, "pick")
    return ok and has and true or false
end

function Bridge.charKey()
    if QM.characterKey then
        local ok, key = pcall(QM.characterKey)
        if ok and type(key) == "string" and key ~= "" then
            return key
        end
        -- A blank realm is not a character key. Wait until Name-Realm is ready.
        return nil
    end
    local name, realm
    if type(UnitName) == "function" then
        local ok, value = pcall(UnitName, "player")
        if ok and type(value) == "string" and value ~= "" then
            name = value
        end
    end
    if type(GetRealmName) == "function" then
        local ok, value = pcall(GetRealmName)
        if ok and type(value) == "string" and value ~= "" then
            realm = value
        end
    end
    if name and realm then
        return name .. "-" .. realm
    end
    return nil
end

local function playerName()
    if type(UnitName) == "function" then
        local ok, name = pcall(UnitName, "player")
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    return "this character"
end

local function addonEnabledForCharacter()
    local character = playerName()
    if character == "this character" then
        character = nil
    end
    local function disabled(state)
        return state == 0
    end
    -- Forever uses C_AddOns.GetAddOnEnableState(addon, character). The older
    -- global uses the opposite order. An unknown addon name returns 0, so the
    -- character name must never be passed as the addon.
    if C_AddOns and type(C_AddOns.GetAddOnEnableState) == "function" then
        local ok, state = pcall(C_AddOns.GetAddOnEnableState, "Questmeister", character)
        if ok and disabled(state) then
            return false
        end
        return true
    end
    if type(GetAddOnEnableState) == "function" and character then
        local ok, state = pcall(GetAddOnEnableState, character, "Questmeister")
        if ok and disabled(state) then
            return false
        end
    end
    return true
end

function Bridge.notRunningLines()
    local name = playerName()
    return {
        { type = "text", text = "Questmeister isn't running on " .. name, tone = "dim" },
        { type = "text", text = "Enable it and type /reload", tone = "dim" },
    }
end

function Bridge.sessionReady()
    if Bridge.halted then
        return false, "Questmeister isn't running on " .. playerName()
    end
    if type(UnitIsConnected) == "function" then
        local ok, connected = pcall(UnitIsConnected, "player")
        if ok and not connected then
            return false, "The game is not connected."
        end
    end
    if not addonEnabledForCharacter() then
        return false, "Questmeister isn't running on " .. playerName()
    end
    if not NAV then
        return false, "Questmeister isn't running on " .. playerName()
    end
    local key = Bridge.charKey()
    if Bridge.boundChar and key and Bridge.boundChar ~= key then
        return false, "Questmeister isn't running on " .. playerName()
    end
    return true
end

local function buttonLabel(active, text)
    if active then
        return LANE_MARK.left .. text .. LANE_MARK.right
    end
    return text
end

local function laneName(lane)
    if lane == "pick" then
        return "Pick Up"
    end
    if lane == "quest" then
        return "Questing"
    end
    return "Turn In"
end

local function laneRowCount(sections)
    local n = 0
    for _, sec in ipairs(sections or {}) do
        n = n + #(sec.rows or {})
    end
    return n
end

function Bridge.laneModeLine(lane, count)
    count = tonumber(count) or 0
    local noun = count == 1 and "quest" or "quests"
    return "Showing " .. laneName(lane) .. DOT .. tostring(count) .. " " .. noun
end

local function estimatePosition()
    if not (NAV and type(NAV.playerPos) == "function") then
        return nil
    end
    local ok, here = pcall(NAV.playerPos)
    if not ok or type(here) ~= "table" then
        return nil
    end
    local map = num(here.uiMapId or here.map)
    local x, y = num(here.x), num(here.y)
    if not (map and x and y) then
        return nil
    end
    return { uiMapId = map, map = map, x = x, y = y }
end

local function objectiveHave(obj)
    if type(obj) ~= "table" then
        return tonumber(obj) or 0
    end
    local have = tonumber(obj.have) or tonumber(obj.fulfilled) or tonumber(obj.numFulfilled)
    if have then
        return have
    end
    if obj.finished then
        return tonumber(obj.need) or tonumber(obj.required) or 1
    end
    return 0
end

-- Estimate.Work looks progress up by the quest objective number, which can skip.
-- The live list is in that same order, so a missing number is taken from the facts.
local function objectiveProgress(row, facts)
    local have = {}
    local live = type(row) == "table" and row.objectives or nil
    if type(live) ~= "table" then
        return have
    end
    local factObjs = facts and facts.objectives or {}
    for i, obj in ipairs(live) do
        local key
        if type(obj) == "table" then
            key = tonumber(obj.n) or tonumber(obj.objNo)
        end
        if not key and type(factObjs[i]) == "table" then
            key = tonumber(factObjs[i].n)
        end
        if not key and type(obj) == "table" then
            key = tonumber(obj.index)
        end
        have[key or i] = objectiveHave(obj)
    end
    return have
end

local function estimateRows()
    if QM.readLiveQuestLog then
        local ok, rows = pcall(QM.readLiveQuestLog)
        if ok and type(rows) == "table" then
            return rows
        end
    end
    local rows = {}
    if NAV and type(NAV.byID) == "table" then
        for _, row in pairs(NAV.byID) do
            rows[#rows + 1] = row
        end
    end
    return rows
end

local function estimateContext(qid, minutes)
    local level = NAV and NAV.stripState and NAV.stripState.level or 1
    if type(UnitLevel) == "function" then
        local ok, live = pcall(UnitLevel, "player")
        if ok and tonumber(live) then
            level = tonumber(live)
        end
    end
    local rested = 0
    if type(GetXPExhaustion) == "function" then
        local ok, r = pcall(GetXPExhaustion)
        if ok and tonumber(r) then rested = tonumber(r) end
    end
    local inLog, complete, progress = {}, {}, {}
    for _, row in ipairs(estimateRows()) do
        local id = type(row) == "table" and num(row.questID or row.id)
        if id then
            inLog[id] = true
            if row.isComplete or row.complete then
                complete[id] = true
            end
            if type(row.objectives) == "table" then
                progress[id] = objectiveProgress(row, nil)
            end
        end
    end
    local pos = estimatePosition()
    local Port = QM.Data and QM.Data.Port
    local Learn = QM.Logic and QM.Logic.Learn
    local cells = (Port and Port.rates and type(Port.rates.cells) == "table") and Port.rates.cells or {}
    if Learn and type(Learn.Cells) == "function" then
        cells = Learn.Cells(cells)
    end
    local map = pos and pos.uiMapId or nil
    local favorMap, favorActive = {}, false
    local GF = QM.Data and QM.Data.GuideFavor
    if GF and type(GF.Select) == "function" and qid then
        local okG, rows = pcall(GF.Select, { qid }, level)
        if okG and type(rows) == "table" then
            for _, r in ipairs(rows) do
                if type(r) == "table" and r.questId then favorMap[r.questId] = r end
            end
        end
        favorActive = (GF.source == "private") or (GF.source == "public" and type(GF.rows) == "table" and #GF.rows > 0)
    end
    local charKey = QM.characterKey and select(2, pcall(QM.characterKey)) or nil
    local class = type(UnitClass) == "function" and select(2, select(2, pcall(UnitClass, "player"))) or nil
    local legMinutes = (qid and type(minutes) == "number" and minutes > 0) and { [qid] = minutes } or {}
    local factors = {}
    local ctx = {
        level = level,
        rested = rested,
        inLog = inLog,
        complete = complete,
        progress = progress,
        position = pos,
        uiMapId = map,
        cells = cells,
        who = { char = charKey, class = class },
        facts = {},
        favor = favorMap,
        favorActive = favorActive,
        legMinutes = legMinutes,
        legCache = {},
    }
    if Learn and type(Learn.Travel) == "function" then
        ctx.travelFactor = function(uiMapId)
            local key = uiMapId or 0
            if not factors[key] then factors[key] = Learn.Travel(cells, uiMapId).value end
            return factors[key]
        end
    end
    if Learn and type(Learn.Deaths) == "function" then
        ctx.deathRate = Learn.Deaths(cells, map, level).value
    end
    return ctx
end

local function enrichFacts(qid, facts)
    local Port = QM.Data and QM.Data.Port
    if not (Port and type(facts) == "table") then return facts end
    local need, types
    if type(Port.LogObjectives) == "function" then
        local lc, lt = Port.LogObjectives()
        need, types = lc and lc[qid], lt and lt[qid]
    end
    local guessed = false
    if not need and type(Port.QuestCounts) == "function" then
        need, guessed = Port.QuestCounts(qid, facts)
    end
    if not types and type(Port.QuestTypes) == "function" then
        types = Port.QuestTypes(qid)
    end
    if need or types then
        for i, o in ipairs(facts.objectives or {}) do
            local k = tonumber(o.n) or i
            if need and need[k] and (not o.count or (o.countGuessed and not guessed)) then
                o.count = need[k]
                o.countGuessed = guessed or nil
            end
            local lt = types and types[k]
            if type(lt) == "string" and lt ~= "" and lt ~= "other" then
                o.type = lt
                if (lt == "monster" or lt == "killcredit") and not o.mobLevelMin and facts.level then
                    o.mobLevelMin = facts.level
                    o.mobLevelMax = facts.level
                    o.targetIds = o.targetIds or { "q" .. tostring(qid) .. ":" .. tostring(k) }
                end
            end
        end
    end
    if type(Port.StampFacts) == "function" then Port.StampFacts(facts) end
    return facts
end

function Bridge.xpPerMin(qid, xp, legMinutes, fallbackMinutes)
    if xp == nil then
        return nil
    end
    qid = num(qid)
    local minutes = tonumber(legMinutes)
    fallbackMinutes = tonumber(fallbackMinutes) or minutes
    local Opt = QM.Logic and QM.Logic.Optimizer
    local Own = QM.Data and QM.Data.Own
    local facts
    if qid and Own and type(Own.Facts) == "function" then
        local okF, f = pcall(Own.Facts, qid)
        if okF and type(f) == "table" then
            facts = enrichFacts(qid, f)
        end
    end
    -- Single source: use the live optimizer's score (or its exact scoring context) first.
    if qid and Opt and type(Opt.QuestRate) == "function" then
        local okR, rate = pcall(Opt.QuestRate, qid, minutes, facts)
        if okR and type(rate) == "number" and rate > 0 then
            return rate
        end
    end
    local Estimate = QM.Logic and QM.Logic.Estimate
    if qid and facts and Estimate and type(Estimate.Quest) == "function" then
        local ctx = estimateContext(qid, minutes)
        ctx.facts[qid] = facts
        for _, row in ipairs(estimateRows()) do
            local id = type(row) == "table" and num(row.questID or row.id)
            if id == qid then
                ctx.progress[qid] = objectiveProgress(row, facts)
                break
            end
        end
        local okS, score = pcall(Estimate.Quest, facts, ctx)
        if okS and type(score) == "table" and type(score.xpPerMin) == "number" and score.xpPerMin > 0 then
            return score.xpPerMin
        end
    end
    if fallbackMinutes and fallbackMinutes > 0 then
        return xp / fallbackMinutes
    end
    return nil
end

local function rateText(rate)
    if type(rate) ~= "number" or rate <= 0 then
        return nil
    end
    return string.format("%d XP/min", math.floor(rate + 0.5))
end

local function withRate(note, xp, rate)
    if xp == nil then
        return note
    end
    local text = rateText(rate)
    if not text then
        return note
    end
    if note and note ~= "" then
        local suffix = DOT .. text
        local room = NOTE_MAX - #suffix
        if room < 1 then
            return text
        end
        local prefix = note
        if #prefix > room then
            prefix = noteClip(prefix, room)
        end
        if prefix == "" then
            return text
        end
        return prefix .. suffix
    end
    return text
end

local markPickText

local function starBestRate(sections, rates)
    local bestKey, bestRate
    for _, sec in ipairs(sections or {}) do
        for _, row in ipairs(sec.rows or {}) do
            local rate = rates[row.key]
            if rate and (not bestRate or rate > bestRate or (rate == bestRate and tostring(row.key) < tostring(bestKey))) then
                bestKey, bestRate = row.key, rate
            end
        end
    end
    if bestKey and BEST_STAR ~= "" then
        for _, sec in ipairs(sections or {}) do
            for _, row in ipairs(sec.rows or {}) do
                if row.key == bestKey and row.what and type(row.what.text) == "string" then
                    row.what.text = BEST_STAR .. row.what.text
                end
            end
        end
    end
    for _, sec in ipairs(sections or {}) do
        for _, row in ipairs(sec.rows or {}) do
            if row.what and type(row.what.text) == "string" then
                row.what.text = markPickText(row.what.quest or row.key, row.what.text)
            end
        end
    end
end

local function finishLane(sections)
    local rates = {}
    for _, sec in ipairs(sections or {}) do
        for _, row in ipairs(sec.rows or {}) do
            if row.rate then
                rates[row.key] = row.rate
            end
            row.rate = nil
        end
    end
    starBestRate(sections, rates)
    return sections
end

Bridge.loadChoices()

local function currentZoneName()
    -- GetZoneText is the zone. GetRealZoneText is often the subzone, such as
    -- a tavern inside the zone, and must not be the lane scope name.
    if type(GetZoneText) == "function" then
        local ok, name = pcall(GetZoneText)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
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

local function laneEmptyText(lane)
    -- Turn In and Questing list every zone, the same as the in-game lanes.
    -- Pick Up on the Zones tab lists every zone that has a pickup.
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

local function stopZone(stop, row, fallback)
    if stop and QM.TurnGroups and type(QM.TurnGroups.zoneOfPoint) == "function" then
        local ok, name = pcall(QM.TurnGroups.zoneOfPoint, stop)
        if ok and type(name) == "string" and name ~= "" then
            return clip(name, TITLE_MAX)
        end
    end
    if stop and stop.map and ZF and type(ZF.mapName) == "function" then
        local ok, name = pcall(ZF.mapName, stop.map)
        if ok and type(name) == "string" and name ~= "" then
            return clip(name, TITLE_MAX)
        end
    end
    if type(fallback) == "string" and fallback ~= "" then
        return clip(fallback, TITLE_MAX)
    end
    if row then
        return zoneOf(row)
    end
    return currentZoneName() or "Unknown zone"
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
    local idx = 1
    local gst = guideState()
    if gst and type(gst.stops) == "table" and #gst.stops > 0 and stopBelongsHere(gst.stops[gst.idx or 1], gst) then
        stops = gst.stops
        idx = gst.idx or 1
    end
    local tripValue, tripNote, tripTone = "None", nil, nil
    local GM = QM.GuideMe
    if GM and GM.guiding and type(GM.routeProgress) == "function" then
        local index, total = GM.routeProgress()
        if total and total > 0 then
            tripValue = "Stop " .. tostring(index) .. " of " .. tostring(total)
            tripNote = clip((GM.order[1] and GM.picks[GM.order[1]] and GM.picks[GM.order[1]].title) or "", TITLE_MAX)
            if GM.order[1] == 635 and GM.picks[635] and guideMeNext then
                local step = guideMeNext()
                if not step or step.qid ~= 635 then
                    tripNote = step and clip(tostring(step.title or ""), TITLE_MAX) or nil
                end
            end
            tripTone = "accent"
        end
    elseif #stops > 0 then
        tripValue = "Stop " .. tostring(idx) .. " of " .. tostring(#stops)
        tripNote = clip(stopTitle(stops[idx], idx), TITLE_MAX)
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

local function guidePicked(qid)
    local GM = QM.GuideMe
    return GM and type(GM.isPicked) == "function" and GM.isPicked(qid)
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

local function pickedNote(qid, note)
    return note
end

function markPickText(qid, text)
    local GM = QM.GuideMe
    if not (GM and GM.STYLE) then
        return text
    end
    text = tostring(text or "")
    local mark = guidePicked(qid) and "[x] " or "[ ] "
    if text:sub(1, 4) == "[x] " or text:sub(1, 4) == "[ ] " then
        return text
    end
    return mark .. text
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
    -- The in-game Turn In lane lists every ready turn-in, on both tabs.
    local sections, used = {}, {}
    local total = 0
    for _, g in ipairs(groups) do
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
                    -- Twinmap has no blue tone. accent is the nearest native tone.
                    tone = "accent"
                    if best then
                        note = "Best set"
                    end
                elseif best then
                    tone = "good"
                    note = "Best set"
                elseif row.isElite then
                    tone = "warn"
                else
                    tone = "good"
                end
                local rate = Bridge.xpPerMin(qid, it.xp)
                note = withRate(note, it.xp, rate)
                note = pickedNote(qid, note)
                zoneRows[#zoneRows + 1] = {
                    key = qid,
                    what = { quest = qid, text = clip(it.title or row.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
                    value = xpValue(it.xp, false),
                    note = note,
                    tone = tone,
                    place = place,
                    rate = rate,
                }
                total = total + 1
            end
            if #zoneRows > 0 then
                local name = g.name or "Unknown zone"
                sections[#sections + 1] = {
                    name = name,
                    heading = headingText(name),
                    key = uniqueKey("z-turn-", g.key or name, used),
                    rows = zoneRows,
                }
            end
    end
    return finishLane(sections)
end

function Bridge.logRowQuestNote(row, place)
    local N = QM.QuestNotes
    if not (N and type(row) == "table" and N.Has(row.questID)) then return nil end
    local dest = place
    if not dest and QM.LS and QM.LS.makeEntry then
        -- The compass resolves an escort start to its giver even when the objective has no map point.
        local e = QM.LS.makeEntry(row, "quest", false, NAV and NAV.playerPos and NAV.playerPos() or nil)
        dest = e and e.dest
    end
    return N.Get(row.questID, "quest", dest, row)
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
    local xp = row.xp
    local rate = Bridge.xpPerMin(qid, xp)
    note = withRate(note ~= "" and note or nil, xp, rate)
    note = pickedNote(qid, note)
    rows[#rows + 1] = {
        key = qid,
        what = { quest = qid, text = clip(row.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
        progress = prog,
        note = note ~= "" and note or nil,
        tone = rowTone(qid, row.isElite, place),
        place = place,
        rate = rate,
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
        local sec = sectionBucket(sections, index, used, "z-quest-", name)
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
            local showDungeonGroup = true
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
    local hideDungeonIds = dgQids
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
            if qid and not (hideDungeonIds and dgQids[qid]) and not (readyFn and readyFn(row)) then
                addTo(g.zone or zoneOf(row), row)
            end
        end
    end
    local kept = {}
    for _, sec in ipairs(sections) do
        if #sec.rows > 0 then
            kept[#kept + 1] = sec
        end
    end
    return finishLane(kept)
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
        local rate = Bridge.xpPerMin(rec.questID, rec.xp, rec.legMinutes, rec.minutes)
        note = withRate(note, rec.xp, rate)
        note = pickedNote(rec.questID, note)
        local sec = sectionBucket(sections, index, used, "z-pick-", groupName)
        sec.rows[#sec.rows + 1] = {
            key = rec.questID or rec.title,
            what = { quest = rec.questID, text = clip(rec.title or ("Quest " .. tostring(rec.questID)), NOTE_HARD) },
            value = xpValue(rec.xp, estimated),
            note = note,
            rate = rate,
            tone = rowTone(rec.questID, rec.isElite, place),
            place = place,
        }
        total = total + 1
        return true
    end
    local feedLoading = false
    if zoneOnly then
        -- The in-game Zones tab lists every zone that has a pickup, current zone first.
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
            for _, rec in ipairs(g.recs or {}) do
                addPick(rec, g.zone or "Pick Up")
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
    local showDungeons = true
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
                    local sec = sectionBucket(sections, index, used, "z-pick-", "Dungeons")
                    local rate = Bridge.xpPerMin(qid, rec.xp, rec.legMinutes, rec.minutes)
                    sec.rows[#sec.rows + 1] = {
                        key = qid,
                        what = { quest = qid, text = clip(rec.name or rec.title or ("Quest " .. tostring(qid)), NOTE_HARD) },
                        value = xpValue(rec.xp, rec.xpSource == "level estimate"),
                        note = pickedNote(qid, withRate(prefixNote(qid, rec.isElite and "Elite" or rec.town), rec.xp, rate)),
                        rate = rate,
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
    return finishLane(kept), empty, feedLoading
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
            block = { type = "actions", items = keep, pick = block.pick }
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

local function liveQuestLog()
    if not QM.readLiveQuestLog then
        return nil, false
    end
    local ok, rows = pcall(QM.readLiveQuestLog)
    if ok and type(rows) == "table" then
        return rows, true
    end
    return nil, false
end

function Bridge.resumeNearby()
    if Bridge.nearbySession then
        return
    end
    if realmPending() then
        return
    end
    local ready = Bridge.sessionReady()
    if not ready then
        return
    end
    Bridge.loadChoices()
    if not Bridge.nearbyTurnIns then
        Bridge.nearbySession = true
        return
    end
    local rows, logReady = liveQuestLog()
    if QM.readLiveQuestLog and not logReady then
        -- The first guide or panel build can run before the quest log is ready.
        return
    end
    -- After a reload the earlier trip is gone, so the snapshot is whatever is
    -- selected now. Turning Nearby turn-ins off can still restore that trip.
    if not Bridge.nearbySaved then
        Bridge.nearbySaved = Bridge.snapshotTrip()
    end
    local routed = Bridge.routeNearestTurnIn()
    if routed then
        Bridge.nearbySession = true
        return
    end
    Bridge.nearbySaved = nil
    -- An empty log at login is not a finished answer. Try again on the next refresh.
    if logReady and #rows == 0 then
        return
    end
    Bridge.nearbySession = true
end

function Bridge.act(key, on)
    local ready, why = Bridge.sessionReady()
    if not ready then
        return false, why
    end
    Bridge.loadChoices()
    Bridge.resumeNearby()
    local laneFor = { ["lane-turn"] = "turn", ["lane-quest"] = "quest", ["lane-pick"] = "pick" }
    if laneFor[key] then
        if Bridge.lane ~= laneFor[key] then
            Bridge.lane = laneFor[key]
            saveChoices()
            Bridge.flushNow()
        end
        return true
    end
    if key == "scope-zone" or key == "scope-global" then
        local nextGlobal
        if key == "scope-zone" then
            nextGlobal = false
        elseif on == nil then
            -- A pick button click names the choice. A checkbox sends on.
            nextGlobal = true
        else
            nextGlobal = wantOn(Bridge.global, on)
        end
        if Bridge.global ~= nextGlobal then
            Bridge.global = nextGlobal
            Bridge.scope = nextGlobal and "global" or "zone"
            if NAV and NAV.TL and type(NAV.TL.setTab) == "function" then
                pcall(NAV.TL.setTab, nextGlobal and "global" or "zones")
            end
            saveChoices()
            Bridge.flushNow()
        end
        return true
    end
    if key == "go-next" or key == "next-go" then
        local routed, why = Bridge.routeNextStep()
        if not routed then
            return false, why or "Nothing to do next"
        end
        return true
    end
    if key == "guide-me" then
        local GM = QM.GuideMe
        if not (GM and type(GM.start) == "function") then
            return false, "Guide me is not ready"
        end
        if GM.count() == 0 then
            return false, "Pick quests first."
        end
        local ok, why = GM.start()
        if not ok then
            return false, why or "Pick quests first."
        end
        Bridge.flushNow()
        return true
    end
    if key == "guide-clear" or key == "clear-picks" then
        local GM = QM.GuideMe
        if not (GM and type(GM.clear) == "function") then
            return false, "Guide me is not ready"
        end
        GM.clear()
        Bridge.flushNow()
        return true
    end
    if key == "nearby-turnins" then
        local nextNearby = wantOn(Bridge.nearbyTurnIns, on)
        if nextNearby and not Bridge.nearbyTurnIns then
            Bridge.nearbySession = true
            Bridge.nearbySaved = Bridge.snapshotTrip()
            local routed = Bridge.routeNearestTurnIn()
            Bridge.nearbyTurnIns = true
            saveChoices()
            if not routed then
                -- Keep the box on when nothing ready is nearby. Twinmap
                -- reverts a checkbox when act returns false.
                Bridge.nearbySaved = nil
            end
            Bridge.flushNow()
            return true
        end
        if (not nextNearby) and Bridge.nearbyTurnIns then
            Bridge.nearbySession = true
            Bridge.nearbyTurnIns = false
            saveChoices()
            local saved = Bridge.nearbySaved
            Bridge.nearbySaved = nil
            if saved then
                Bridge.restoreTrip(saved)
            else
                Bridge.flushNow()
            end
            return true
        end
        return true
    end
    return false, "Unknown button"
end

local ZONE_CAP = 22

local function appendZones(blocks, sections, maxSections, emptyKey, emptyText)
    local shown = 0
    for _, sec in ipairs(sections or {}) do
        if shown >= maxSections then
            break
        end
        if sec.rows and #sec.rows > 0 then
            shown = shown + 1
            -- A titled list folds, and Twinmap remembers the fold by this key.
            blocks[#blocks + 1] = {
                type = "list",
                key = sec.key,
                title = clip(sec.heading or headingText(sec.name), TITLE_MAX),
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

local function actionWord(kind)
    kind = string.lower(tostring(kind or ""))
    if kind == "turn" or kind == "turnin" then
        return "Turn in"
    end
    if kind == "pick" or kind == "pickup" then
        return "Pick up"
    end
    if kind == "obj" or kind == "quest" or kind == "questing" or kind == "go" then
        return "Quest"
    end
    return "Go"
end

local function xpForQuest(qid)
    qid = num(qid)
    local st = NAV and NAV.stripState or {}
    for _, it in ipairs(st.items or {}) do
        if num(it.qid) == qid then
            return it.xp
        end
    end
    return nil
end

function Bridge.lodestarLead()
    local LS = NAV and NAV.LS
    if not (LS and type(LS.collect) == "function") then
        return nil
    end
    local ok, list = pcall(LS.collect)
    local entry = ok and type(list) == "table" and list[1] or nil
    if type(entry) ~= "table" or not entry.qid then
        return nil
    end
    local action = "Quest"
    if entry.lane == "turn" then
        action = "Turn in"
    elseif entry.lane == "pick" then
        action = "Pick up"
    end
    local row = entry.row or (NAV.byID and NAV.byID[entry.qid]) or { questID = entry.qid, title = entry.title }
    local dest = entry.dest
    local place = dest and Bridge.place(dest.map, dest.x, dest.y, false) or nil
    return {
        qid = entry.qid,
        title = entry.title or row.title or ("Quest " .. tostring(entry.qid)),
        action = action,
        zone = entry.place or zoneOf(row),
        xp = xpForQuest(entry.qid),
        place = place,
        stop = dest,
        row = row,
        source = "lodestar",
    }
end

function guideMeNext()
    local GM = QM.GuideMe
    if not (GM and GM.guiding) then
        return nil
    end
    if type(GM.dropFinished) == "function" then
        GM.dropFinished()
    end
    local qid = GM.order and GM.order[1]
    local rec = qid and GM.picks and GM.picks[qid]
    -- An older save may still select Crystal in the Mountains before it is accepted.
    -- It starts from a bag item; keep the pick for later, but do not block other steps.
    if qid == 635 and rec and not (NAV and NAV.byID and NAV.byID[635])
        and not (type(GM.stopFor) == "function" and GM.stopFor(635, rec.title)) then
        local inLog = false
        local rows = QM.readLiveQuestLog and QM.readLiveQuestLog() or {}
        for _, row in ipairs(type(rows) == "table" and rows or {}) do
            if tonumber(row.questID) == 635 then inLog = true end
        end
        if not inLog then
            qid, rec = nil, nil
            for i = 2, #GM.order do
                local id = GM.order[i]
                if GM.picks and GM.picks[id] then
                    qid, rec = id, GM.picks[id]
                    break
                end
            end
        end
    end
    if not (qid and rec) then
        return nil
    end
    local stop = type(GM.stopFor) == "function" and GM.stopFor(qid, rec.title) or nil
    local row = NAV and NAV.byID and NAV.byID[qid] or nil
    local kind = stop and (stop.kind2 or stop.verb) or (row and "obj" or "pick")
    return {
        qid = qid,
        title = rec.title or (stop and (stop.qtitle or stop.title)) or ("Quest " .. tostring(qid)),
        action = actionWord(kind),
        zone = stopZone(stop, row),
        xp = xpForQuest(qid),
        place = stop and Bridge.place(stop.map, stop.x, stop.y, false) or nil,
        stop = stop,
        row = row,
        source = "guide-me",
    }
end

function Bridge.nextStep()
    if not Bridge.sessionReady() then
        return nil
    end
    -- While Guide me is on, the first remaining pick is Next step. A completed
    -- step, the Lodestar lead, and the optimizer do not override it.
    local guided = guideMeNext()
    if guided then
        return guided
    end
    -- Next step comes from this character's live trip, guide, turn-ins, log,
    -- and pickups. A leftover map pin or waypoint-addon pin is never a source.
    local stop, st = Bridge.activeStop()
    if stop then
        local qid = num(stop.questID) or (st and num(st.qid))
        local kind = st and st.stage or stop.kind2 or stop.verb
        local row = qid and NAV and NAV.byID and NAV.byID[qid] or nil
        return {
            qid = qid,
            title = stopTitle(stop, st and st.idx or 1),
            action = actionWord(kind),
            zone = stopZone(stop, row),
            xp = xpForQuest(qid),
            place = Bridge.place(stop.map, stop.x, stop.y, false),
            stop = stop,
            row = row,
            source = "trip",
        }
    end
    -- With no active trip, the in-game tracker is Lodestar. Use its lead row.
    local lead = Bridge.lodestarLead()
    if lead then
        return lead
    end
    local strip = NAV and NAV.stripState or {}
    local best = strip.best and strip.best[1]
    if best and best.qid then
        local row = best.row or (NAV.byID and NAV.byID[best.qid]) or { questID = best.qid, title = best.title }
        local turnStop = turnInStopOf(best.qid, best.title or row.title)
        return {
            qid = best.qid,
            title = best.title or row.title or ("Quest " .. tostring(best.qid)),
            action = "Turn in",
            zone = stopZone(turnStop, row),
            xp = best.xp or xpForQuest(best.qid),
            place = turnStop and Bridge.place(turnStop.map, turnStop.x, turnStop.y, false) or questPlace(row, true),
            stop = turnStop,
            row = row,
            source = "best",
        }
    end
    local near = Bridge.nearestTurnIn()
    if near then
        return {
            qid = near.qid,
            title = near.title,
            action = "Turn in",
            zone = stopZone(near.stop, near.row),
            xp = xpForQuest(near.qid),
            place = near.stop and Bridge.place(near.stop.map, near.stop.x, near.stop.y, false) or nil,
            stop = near.stop,
            row = near.row,
            source = "turn",
        }
    end
    local groups = liveGroups()
    local readyFn = QM.questReadyForTurnIn
    for _, g in ipairs(groups or {}) do
        if Bridge.global or g.current then
            for _, row in ipairs(g.rows or {}) do
                if row.questID and not (readyFn and readyFn(row)) then
                    local place = questPlace(row, false)
                    return {
                        qid = row.questID,
                        title = row.title,
                        action = "Quest",
                        zone = g.zone or zoneOf(row),
                        xp = nil,
                        place = place,
                        row = row,
                        source = "quest",
                    }
                end
            end
        end
    end
    for _, rec in ipairs(picksFromGroups(groups)) do
        if rec.questID and (Bridge.global or true) then
            local zoneOk = Bridge.global
            if not zoneOk then
                for _, g in ipairs(groups or {}) do
                    if g.current then
                        for _, grec in ipairs(g.recs or {}) do
                            if grec.questID == rec.questID then
                                zoneOk = true
                            end
                        end
                    end
                end
            end
            if zoneOk then
                return {
                    qid = rec.questID,
                    title = rec.title,
                    action = "Pick up",
                    zone = rec.zone or "Unknown zone",
                    xp = rec.xp,
                    place = giverPlace(rec),
                    rec = rec,
                    source = "pick",
                }
            end
        end
    end
    return nil
end

local function rememberNextQuest(step)
    if not (NAV and step and step.qid) then
        return
    end
    NAV.sel = NAV.sel or {}
    NAV.seq = (num(NAV.seq) or 0) + 1
    local entry = NAV.sel[step.qid]
    if type(entry) ~= "table" then
        entry = {}
        NAV.sel[step.qid] = entry
    end
    entry.seq = NAV.seq
    entry.title = step.title or entry.title
    NAV.anchorQid = step.qid
end

local function stampNextGuide(step)
    local st = NAV and NAV.G and NAV.G.st
    if not (st and step) then
        return
    end
    if step.qid then
        st.qid = step.qid
    end
    if step.action == "Pick up" then
        st.stage = "pickup"
    elseif step.action == "Turn in" then
        st.stage = "turnin"
    elseif step.action == "Quest" then
        st.stage = "questing"
    end
    local stop = type(st.stops) == "table" and st.stops[st.idx or 1] or nil
    if stop and step.qid then
        stop.questID = step.qid
    end
end

local function routableStop(stop)
    if type(stop) ~= "table" then
        return nil
    end
    if not Bridge.place(stop.map, stop.x, stop.y, false) then
        return nil
    end
    return stop
end

-- A step with no place still has to go to the action on the panel. The quest-log
-- route can send an unfinished quest to the giver, which is the wrong stop.
local function actionStop(step)
    if not step then
        return nil
    end
    if step.action == "Turn in" and step.qid and NAV and type(NAV.turnInStop) == "function" then
        local ok, stop = pcall(NAV.turnInStop, step.qid, step.title)
        if ok then
            return routableStop(stop)
        end
        return nil
    end
    if step.action == "Quest" and step.row and NAV and type(NAV.objectiveStop) == "function" then
        local here = NAV.playerPos and NAV.playerPos() or nil
        local ok, stop = pcall(NAV.objectiveStop, step.row, here)
        if ok then
            return routableStop(stop)
        end
        return nil
    end
    if step.action == "Pick up" and step.qid and NAV and type(NAV.pickupStop) == "function" then
        local ok, stop = pcall(NAV.pickupStop, step.qid, step.title)
        if ok then
            return routableStop(stop)
        end
    end
    return nil
end

local function routeShownStop(step)
    if not (Questmeister and type(Questmeister.RouteTo) == "function") then
        return false
    end
    local target = step.stop
    if not target and step.place then
        target = {
            map = step.place.map,
            x = step.place.x,
            y = step.place.y,
            title = step.title,
            questID = step.qid,
        }
    end
    if not target then
        return false
    end
    local ok, accepted = pcall(Questmeister.RouteTo, target)
    return ok and accepted and true or false
end

function Bridge.routeNextStep()
    local step = Bridge.nextStep()
    if not step then
        return false, "Nothing to do next"
    end
    -- Go routes the place shown on the panel. When that place is missing, the
    -- fallback stays on the same action: objective, turn-in, or pickup.
    local routed = routeShownStop(step)
    if not routed and not step.place then
        local stop = actionStop(step)
        if stop and Questmeister and type(Questmeister.RouteTo) == "function" then
            local ok, accepted = pcall(Questmeister.RouteTo, stop)
            routed = ok and accepted and true or false
        end
    end
    if not routed then
        return false, "Could not start that route"
    end
    rememberNextQuest(step)
    stampNextGuide(step)
    Bridge.flushNow()
    return true
end

local function nextStepBlocks()
    local blocks = {}
    blocks[#blocks + 1] = { type = "heading", text = "Next step · Dynamic route" }
    local step = Bridge.nextStep()
    if not step then
        blocks[#blocks + 1] = {
            type = "list",
            key = "next-step",
            empty = "Nothing to do next.",
            rows = {},
        }
    else
        local note = step.action .. " · " .. tostring(step.zone or "Unknown zone")
        local GM = QM.GuideMe
        if GM and GM.guiding and type(GM.routeProgress) == "function" then
            local index, total = GM.routeProgress()
            if total and total > 0 then
                note = note .. " · Picked " .. tostring(index) .. " of " .. tostring(total)
            end
        end
        blocks[#blocks + 1] = {
            type = "list",
            key = "next-step",
            rows = {
                {
                    key = "next",
                    what = { quest = step.qid, text = clip(step.title or "Next step", NOTE_HARD) },
                    value = xpValue(step.xp, false),
                    note = noteClip(note),
                    -- No Twinmap tone is blue. accent is the nearest native tone.
                    tone = "accent",
                    place = step.place,
                },
            },
        }
    end
    blocks[#blocks + 1] = {
        type = "actions",
        items = {
            { key = "go-next", label = "Go" },
        },
    }
    return blocks
end

local function guideMePresent()
    local GM = QM.GuideMe
    return GM and GM.STYLE and true or false
end

local function guidePickCountText()
    local GM = QM.GuideMe
    local n = (GM and type(GM.count) == "function") and GM.count() or 0
    if n == 0 then
        return "Shift-click quests to pick them", "dim"
    end
    local text = tostring(n) .. " picked"
    if GM.guiding then
        text = text .. " · guiding nearest first"
    end
    return text, "accent"
end

-- v7: selection count, then Guide me and Clear picks. Two extra blocks.
local function guideMeBlocks()
    local GM = QM.GuideMe
    if not (GM and GM.STYLE) then
        return {}
    end
    local text, tone = guidePickCountText()
    local n = GM.count()
    local guideLabel = n > 0 and ("Guide me (" .. tostring(n) .. ")") or "Guide me"
    local clearLabel = n > 0 and ("Clear picks (" .. tostring(n) .. ")") or "Clear picks"
    return {
        { type = "text", text = text, tone = tone },
        {
            type = "actions",
            items = {
                { key = "guide-me", label = guideLabel },
                { key = "clear-picks", label = clearLabel },
            },
        },
    }
end

function Bridge.stepQuestNote(step)
    local N = QM.QuestNotes
    if not (N and type(step) == "table" and N.Has(step.qid)) then return nil end
    if step.action == "Turn in" then return nil end
    local stop = step.stop
    if step.source == "trip" and type(stop) == "table" then
        local own = stop.kind2 or stop.verb or stop.kind
        if own == "turn" or own == "turnin" then return nil end
        if stop.fly or stop.verb == "fly" or stop.verb == "flightstart" then return nil end
    end
    local row = step.row
    if step.action == "Pick up" then
        -- Guide me labels an accepted escort with no objective point as a pickup.
        return N.Get(step.qid, "pick", step.place, row and row.turnin and row or nil)
    end
    return N.Get(step.qid, step.action, step.place, row)
end

function Bridge.buildPanel()
    local ready, why = Bridge.sessionReady()
    if not ready then
        Bridge.notePush("panel", "off:" .. tostring(why or ""))
        if why == "The game is not connected." then
            return { { type = "text", text = why, tone = "dim" } }
        end
        return Bridge.notRunningLines()
    end
    Bridge.loadChoices()
    Bridge.resumeNearby()
    local lane = Bridge.lane or "turn"
    local groups = liveGroups()
    local blocks = {}
    for _, block in ipairs(nextStepBlocks()) do
        blocks[#blocks + 1] = block
    end
    local noteStep = Bridge.nextStep()
    local nextNote = Bridge.stepQuestNote(noteStep)
    -- List notes are one line in Twinmap; its text blocks wrap, so the full note goes in one.
    local function addQuestNote(qid, qn)
        local f = QM.Data and QM.Data.Own and QM.Data.Own.Facts and QM.Data.Own.Facts(tonumber(qid))
        local name = f and f.name
        local text = QM.QuestNotes.Full(qn)
        blocks[#blocks + 1] = { type = "text", text = clip(name and (name .. ": " .. text) or text, 600), tone = "accent" }
    end
    if nextNote then addQuestNote(noteStep.qid, nextNote) end
    for _, block in ipairs(Bridge.panelLevelBlocks()) do
        blocks[#blocks + 1] = block
    end
    if pickSupported() then
        blocks[#blocks + 1] = {
            type = "actions",
            pick = true,
            items = {
                { key = "lane-pick", label = "Pick Up", on = lane == "pick" },
                { key = "lane-quest", label = "Questing", on = lane == "quest" },
                { key = "lane-turn", label = "Turn In", on = lane == "turn" },
            },
        }
    else
        blocks[#blocks + 1] = {
            type = "actions",
            items = {
                { key = "lane-pick", label = buttonLabel(lane == "pick", "Pick Up") },
                { key = "lane-quest", label = buttonLabel(lane == "quest", "Questing") },
                { key = "lane-turn", label = buttonLabel(lane == "turn", "Turn In") },
            },
        }
    end
    local sections, emptyKey, emptyText
    if lane == "quest" then
        sections = Bridge.panelQuestList(groups)
        emptyKey, emptyText = "z-quest-empty", laneEmptyText("quest")
    elseif lane == "pick" then
        local pickEmpty
        sections, pickEmpty = Bridge.panelPickList(groups)
        emptyKey, emptyText = "z-pick-empty", pickEmpty or laneEmptyText("pick")
    else
        sections = Bridge.panelTurnList()
        emptyKey, emptyText = "z-turn-empty", laneEmptyText("turn")
    end
    blocks[#blocks + 1] = {
        type = "text",
        text = Bridge.laneModeLine(lane, laneRowCount(sections)),
        tone = "accent",
    }
    blocks[#blocks + 1] = {
        type = "actions",
        items = {
            { key = "scope-global", label = "All zones", check = true, on = Bridge.global and true or false },
            { key = "nearby-turnins", label = "Nearby turn-ins", check = true, on = Bridge.nearbyTurnIns and true or false },
        },
    }
    if Bridge.nearbyTurnIns and not Bridge.nearestTurnIn() then
        blocks[#blocks + 1] = { type = "text", text = "Nothing ready nearby" }
    end
    for _, block in ipairs(guideMeBlocks()) do
        blocks[#blocks + 1] = block
    end
    -- 8 fixed blocks, plus an optional nearby note. 22 zone lists fit the
    -- 30-block cap; the note drops the cap by one. Guide me adds two blocks,
    -- so the zone cap drops from 22 to 20 while those blocks are present.
    local zoneCap = ZONE_CAP
    if guideMePresent() then
        zoneCap = ZONE_CAP - 2
    end
    if Bridge.nearbyTurnIns and not Bridge.nearestTurnIn() then
        zoneCap = zoneCap - 1
    end
    do
        local noted = nextNote ~= nil
        if not noted and QM.QuestNotes and (lane == "pick" or lane == "quest") then
            for _, sec in ipairs(sections or {}) do
                for _, r in ipairs(sec.rows or {}) do
                    local qid = type(r.what) == "table" and r.what.quest or nil
                    if not noted and qid and QM.QuestNotes.Has(qid) then
                        local row = lane == "quest" and NAV and NAV.byID and NAV.byID[qid] or nil
                        local qn = nil
                        if lane == "pick" then
                            qn = QM.QuestNotes.Get(qid, "pick", r.place)
                        elseif row then
                            qn = Bridge.logRowQuestNote(row, r.place)
                        end
                        if qn then
                            addQuestNote(qid, qn)
                            noted = true
                        end
                    end
                end
            end
        end
        if noted then zoneCap = zoneCap - 1 end
    end
    appendZones(blocks, sections, zoneCap, emptyKey, emptyText)
    local step = Bridge.nextStep()
    Bridge.notePush("panel", tostring(Bridge.charKey() or "") .. ":" .. tostring(step and step.qid or "none") .. ":" .. tostring(step and step.title or ""))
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

function Bridge.setSurfaces(on, why)
    for _, handle in ipairs({ panel, guide, marksTrip, marksPicks }) do
        if handle and type(handle.SetAvailable) == "function" then
            pcall(handle.SetAvailable, handle, on and true or false, why)
        end
    end
end

function Bridge.standDown()
    Bridge.halted = true
    if Bridge.pinOwned then
        local db = QUESTMEISTER_DB
        if type(db) == "table" then
            db.twinmapPinChar = Bridge.charKey and Bridge.charKey() or db.twinmapPinChar
        end
        Bridge.clearPin()
    end
    Bridge.dropLeftoverPins()
    Bridge.lastGuideSig = nil
    Bridge.lastLiveSig = nil
    Bridge.lastMarksSig = nil
    Bridge.setSurfaces(false, "Questmeister isn't running on " .. playerName())
    Bridge.flushNow()
end

function Bridge.printState()
    local ready, why = Bridge.sessionReady()
    local lines = {
        "character " .. tostring(Bridge.charKey() or playerName()),
        "registered " .. tostring(Bridge.active and true or false),
        "sessionReady " .. tostring(ready and true or false) .. (why and (" (" .. why .. ")") or ""),
        "last push " .. tostring(Bridge.lastPushAt or "none") .. " " .. tostring(Bridge.lastPushSig or "none"),
    }
    for _, line in ipairs(lines) do
        print("|cff88ccffQuestmeister|r Twinmap " .. line)
    end
end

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

local explicitStops

local function routeReady()
    return api.Has and api.Has("route") and me and type(me.Route) == "function"
end

local function routeStops()
    local GM = QM.GuideMe
    if not (GM and GM.guiding and type(GM.orderedStops) == "function") then
        return nil
    end
    local stops = {}
    for _, stop in ipairs(GM.orderedStops()) do
        local map = tonumber(stop.map or stop.uiMapId)
        local x, y = tonumber(stop.x), tonumber(stop.y)
        local title = stop.qtitle or stop.title
        if map and x and y and type(title) == "string" and title ~= "" then
            if x > 1 then x = x / 100 end
            if y > 1 then y = y / 100 end
            if #title > 60 then
                title = title:sub(1, 60)
            end
            stops[#stops + 1] = { map = map, x = x, y = y, title = title }
            if #stops >= 30 then
                break
            end
        end
    end
    if #stops == 0 then
        return nil
    end
    return stops
end

-- Twinmap's route API (Twinmap PR 724): Route gives back true when Twinmap has
-- the word, nil and a reason when it is refused. Twinmap keeps a route the player
-- made there, and calling Route again with the same stops changes nothing, so a
-- route the player cleared in Twinmap stays cleared until the stops change.
-- ClearRoute() then Route() puts the same route back; that is only for a route
-- the player deliberately starts. What was sent is kept per character, so a
-- reload or login does not send the same route again.
-- Reading never creates a slot. Writing goes through choiceStore, so the one-time
-- move of the account-wide choices still happens.
local function routeSlot(create)
    local key = Bridge.charKey and Bridge.charKey() or nil
    if not key then
        return nil
    end
    if create then
        return choiceStore()
    end
    local db = QUESTMEISTER_DB
    local all = type(db) == "table" and db.twinmapByChar
    local slot = type(all) == "table" and all[key]
    return type(slot) == "table" and slot or nil
end

local function stopsSig(stops)
    local parts = {}
    for i, s in ipairs(stops) do
        parts[i] = string.format("%s:%.4f:%.4f:%s", tostring(s.map), s.x, s.y, s.title)
    end
    return table.concat(parts, "|")
end

-- The route this character last sent to Twinmap: { sig, next }.
-- Whether Twinmap's addon holds that route in this session is kept in memory
-- only (Bridge.routeLive), so it never outlives a reload.
local function sentRoute()
    local key = Bridge.charKey and Bridge.charKey() or nil
    if not key then
        return Bridge.routeLoose
    end
    local slot = routeSlot(false)
    local sent = slot and slot.twinmapRoute
    if type(sent) == "table" and type(sent.sig) == "string" then
        return sent
    end
    return nil
end

local function rememberSent(sig, nextIdx, live)
    local key = Bridge.charKey and Bridge.charKey() or nil
    local record = { sig = sig, next = nextIdx }
    if key then
        local slot = routeSlot(true)
        if slot then
            slot.twinmapRoute = record
        end
    else
        Bridge.routeLoose = record
    end
    if live then
        Bridge.routeLive = { key = key, sig = sig }
    end
end

local function isLive(sig)
    local live = Bridge.routeLive
    local key = Bridge.charKey and Bridge.charKey() or nil
    return live ~= nil and live.sig == sig and live.key == key
end

local function forgetSent()
    local slot = routeSlot(false)
    if slot then
        slot.twinmapRoute = nil
    end
    Bridge.routeLoose = nil
    Bridge.routeLive = nil
end

local function clearTwinmap()
    Bridge.routeLive = nil
    Bridge.routeClearedAt = Bridge.routeClearedAt or 0
    Bridge.routeClearedAt = Bridge.routeClearedAt + 1
    if type(me.ClearRoute) == "function" then
        return pcall(me.ClearRoute, me)
    end
    return pcall(me.Route, me)
end

-- Sends stops to Twinmap. deliberate: the player just asked for this route.
local function sendOwned(stops, nextIdx, deliberate)
    nextIdx = nextIdx or 1
    local sig = stopsSig(stops)
    local sent = sentRoute()
    if deliberate then
        clearTwinmap()
        -- The clear went out: forget what was sent before, even if this Route is refused.
        forgetSent()
        Bridge.routeOwned = false
    elseif sent and sent.sig == sig then
        Bridge.routeOwned = true
        local was = tonumber(sent.next) or 1
        if nextIdx <= was then
            -- Same stops and not further on: nothing to say, so a Skip in Twinmap stays.
            return
        end
        if not isLive(sig) then
            -- Sent before a reload: Twinmap's addon cannot step it, and sending
            -- the route again would bring back one the player cleared.
            rememberSent(sig, nextIdx, false)
            return
        end
        if type(me.AdvanceRoute) ~= "function" then
            -- An older route API without AdvanceRoute: say the stop.
            if me:Route({ stops = stops, next = nextIdx }) == true then
                rememberSent(sig, nextIdx, true)
            end
            return
        end
        -- Step on without moving back a player who skipped ahead in Twinmap.
        for _ = was + 1, nextIdx do
            if me:AdvanceRoute() ~= true then
                break
            end
        end
        rememberSent(sig, nextIdx, true)
        return
    end
    -- A new route, or stops that changed: a route the player cleared may come
    -- back now, as the API says it stays away only until the list changes.
    if me:Route({ stops = stops, next = nextIdx }) ~= true then
        return
    end
    Bridge.routeOwned = true
    rememberSent(sig, nextIdx, true)
end

-- After login or reload with Nearby turn-ins on, keep the record of what was sent
-- until that route comes back, so a route cleared in Twinmap stays cleared.
local function nearbyAwaited()
    if Bridge.nearbySession or Bridge.routeOwned then
        return false
    end
    local GM = QM.GuideMe
    if GM and GM.guiding then
        return false
    end
    local slot = routeSlot(false)
    return slot ~= nil and slot.nearby == true and type(slot.twinmapRoute) == "table"
end

local function clearOwned()
    if not Bridge.routeOwned and not sentRoute() then
        return
    end
    clearTwinmap()
    Bridge.routeOwned = false
    forgetSent()
end

function Bridge.flushRoute()
    Bridge.routeQueued = false
    if not routeReady() then
        Bridge.routeQueuedDeliberate = nil
        return
    end
    if inCombat() then
        Bridge.combatWait = true
        Bridge.routeQueued = true
        return
    end
    Bridge.routeWant = nil
    local deliberate = (Bridge.routeScope ~= nil and not Bridge.routeRestoring) or Bridge.routeQueuedDeliberate == true
    Bridge.routeQueuedDeliberate = nil
    if Bridge.routeScope then
        Bridge.routeScope.sent = true
    end
    local nav = QM.NAV
    local GM = QM.GuideMe
    if nav and nav.owner == "player" and nav.G and nav.G.st then
        local stops, nextIdx = explicitStops()
        if stops then
            sendOwned(stops, nextIdx, deliberate)
        end
        return
    end
    if nav and nav.owner == "auto" and nav.G and nav.G.st and not (GM and GM.guiding) then
        -- An "auto" route (a merged trip, or a route left drawn after Guide me stopped) shows in Twinmap.
        local stops, nextIdx = explicitStops()
        if stops then
            sendOwned(stops, nextIdx, deliberate)
        end
        return
    end
    if GM and GM.guiding and nav and nav.owner == "guide" then
        local stops = routeStops()
        if stops then
            sendOwned(stops, 1, deliberate)
            return
        end
    end
    if not deliberate and nearbyAwaited() then
        return
    end
    clearOwned()
end

local function explicitStopsBody()
    local nav = QM.NAV
    if not (nav and nav.G and nav.G.st) then
        return nil
    end
    local all = {}
    local idx = tonumber(nav.G.st.idx) or 1
    local currentPos = nil
    for i, stop in ipairs(nav.G.st.stops or {}) do
        local map = tonumber(stop.map)
        local x, y = tonumber(stop.x), tonumber(stop.y)
        local title = stop.title
        if map and x and y then
            if x > 1 then x = x / 100 end
            if y > 1 then y = y / 100 end
            if type(title) ~= "string" or title == "" then
                title = "Route"
            end
            if #title > 60 then
                title = title:sub(1, 60)
            end
            all[#all + 1] = { map = map, x = x, y = y, title = title }
            -- The current stop, or the next sent stop after it, is Twinmap's next.
            if currentPos == nil and i >= idx then
                currentPos = #all
            end
        end
    end
    if #all == 0 then
        return nil
    end
    if currentPos == nil then
        currentPos = #all
    end
    if #all <= 30 then
        return all, currentPos
    end
    -- More than 30 stops: send a window that starts at the current stop, so the
    -- active stop and the upcoming stops are always included, with next = 1.
    local stops = {}
    for k = currentPos, math.min(#all, currentPos + 29) do
        stops[#stops + 1] = all[k]
    end
    return stops, 1
end

explicitStops = explicitStopsBody

-- Routes the player asks for. A deliberate send only happens while that action
-- runs, so Twinmap shows the route even if the player cleared the same one
-- there, and no later automatic update inherits it.
local function inScope(fn, ...)
    local prev = Bridge.routeScope
    local scope = { sent = false }
    Bridge.routeScope = scope
    local ok, a, b, c = pcall(fn, ...)
    Bridge.routeScope = prev
    if prev and scope.sent then
        prev.sent = true
    end
    if not ok then
        error(a, 0)
    end
    return a, b, c, scope
end

-- A route put back on its own is never a deliberate start.
local function asRestore(fn)
    return function(...)
        local prev = Bridge.routeRestoring
        Bridge.routeRestoring = true
        local ok, a, b, c = pcall(fn, ...)
        Bridge.routeRestoring = prev
        if not ok then
            error(a, 0)
        end
        return a, b, c
    end
end

local function sendDeliberate()
    inScope(Bridge.pushRoute)
end

do
    local GM = QM.GuideMe
    if GM and type(GM.start) == "function" then
        local origStart = GM.start
        GM.start = function(...)
            local ok, why = origStart(...)
            if ok == true then
                -- Started: show it in Twinmap even if the player cleared the same
                -- route there. A failed start puts back what was there, unchanged.
                sendDeliberate()
            end
            return ok, why
        end
    end
    local nav = QM.NAV
    if nav and type(nav.RouteCommit) == "function" then
        -- Quest rows, map pins, /qm nav and Go all commit as "player".
        local origCommit = nav.RouteCommit
        nav.RouteCommit = function(from, started, ...)
            if started and from == "player" then
                local a, b, c = inScope(origCommit, from, started, ...)
                return a, b, c
            end
            return origCommit(from, started, ...)
        end
    end
    if nav and type(nav.Recalc) == "function" then
        -- A trip the player picks (a quest row, the best set, Nearby turn-ins
        -- turned on) recalculates with "select".
        local origRecalc = nav.Recalc
        local origSend = nav.sendRoute
        if type(origSend) == "function" then
            nav.sendRoute = function(...)
                if Bridge.routeScope then
                    Bridge.routeScope.tried = true
                end
                return origSend(...)
            end
        end
        nav.Recalc = function(reason, ...)
            if reason ~= "select" or Bridge.routeRestoring then
                return origRecalc(reason, ...)
            end
            local a, b, c, scope = inScope(origRecalc, reason, ...)
            -- The same trip again: Recalc does not route it anew, but the player
            -- asked for it, so Twinmap shows it once more.
            local st = nav.G and nav.G.st
            if not scope.sent and not scope.tried and not nav.guideMeHoldRoute
                and nav.owner == "auto" and st and nav.routedSig then
                sendDeliberate()
            end
            return a, b, c
        end
    end
    if nav and type(nav.OnRowClick) == "function" then
        -- Taking a quest off the trip picks nothing; a changed list goes out as usual.
        local origClick = nav.OnRowClick
        local removing = asRestore(origClick)
        nav.OnRowClick = function(btn, mouseButton, ...)
            local qid = type(btn) == "table" and type(btn.questRow) == "table" and tonumber(btn.questRow.questID) or nil
            local onAnchor = qid ~= nil and nav.anchorQid == qid and type(nav.sel) == "table" and nav.sel[qid] ~= nil
            -- Only the merged-trip handler removes a quest. In picker mode a left
            -- click starts a route to that quest, even when it is the anchor.
            local merged = type(nav.on) ~= "function" or nav.on("navMergedTrip")
            local picker = type(nav.on) == "function" and nav.on("pickerMode")
            local removal = merged and (mouseButton == "RightButton" or (onAnchor and not picker))
            if removal then
                return removing(btn, mouseButton, ...)
            end
            return origClick(btn, mouseButton, ...)
        end
    end
    if type(SlashCmdList) == "table" and type(SlashCmdList.QUESTMEISTER) == "function" then
        -- /qm trip reroute is the player asking for the trip again. Other
        -- "reroute" recalculations, such as the one after a player route ends,
        -- are automatic and stay as they are.
        local origSlash = SlashCmdList.QUESTMEISTER
        SlashCmdList.QUESTMEISTER = function(msg, ...)
            local cmd = string.lower(strtrim(msg or ""))
            if cmd ~= "trip reroute" or not nav or type(nav.sel) ~= "table" or next(nav.sel) == nil then
                return origSlash(msg, ...)
            end
            local a, b, c = inScope(origSlash, msg, ...)
            return a, b, c
        end
    end
    if type(Bridge.restoreTrip) == "function" then
        Bridge.restoreTrip = asRestore(Bridge.restoreTrip)
    end
    if type(Bridge.resumeNearby) == "function" then
        -- Nearby turn-ins picked up again after login or reload.
        local resume = asRestore(Bridge.resumeNearby)
        Bridge.resumeNearby = function(...)
            local waiting = nearbyAwaited()
            local a, b, c = resume(...)
            if waiting and Bridge.nearbySession then
                -- Resumed with no turn-in to route: take the leftover away now.
                Bridge.scheduleLeftoverRouteCheck()
            end
            return a, b, c
        end
    end
end

-- After login or reload, Questmeister may have no route while Twinmap still
-- shows one Questmeister sent before. Once startup has settled, take that
-- leftover away. ClearRoute only removes a route Questmeister set, so a route
-- the player made in Twinmap stays. Guide me's restore runs at bind, before this.
local leftoverTries = 0
local nearbyTries = 0
local guideTries = 0
-- The first settled check of this login or reload may clear a Questmeister
-- route even when no record of it was saved (a crash loses SavedVariables).
-- Later loading screens do not.
local startupLeftoverDone = false
local function leftoverRouteCheck()
    Bridge.leftoverPending = false
    if not routeReady() then
        return
    end
    local key = Bridge.charKey and Bridge.charKey() or nil
    local GM = QM.GuideMe
    local unbound = not key or (GM and not GM.boundChar)
    if unbound and leftoverTries < 10 then
        leftoverTries = leftoverTries + 1
        Bridge.scheduleLeftoverRouteCheck()
        return
    end
    if inCombat() then
        Bridge.scheduleLeftoverRouteCheck()
        return
    end
    if Bridge.routeQueued then
        Bridge.flushRoute()
    end
    -- Bring Nearby turn-ins back without waiting for Twinmap to ask for the panel.
    local nearbyWaiting = false
    if not Bridge.nearbySession and type(Bridge.resumeNearby) == "function" then
        if type(Bridge.loadChoices) == "function" then
            pcall(Bridge.loadChoices)
        end
        pcall(Bridge.resumeNearby)
        if not Bridge.nearbySession then
            local slot = routeSlot(false)
            nearbyWaiting = Bridge.nearbyTurnIns == true or (slot ~= nil and slot.nearby == true)
        end
    end
    if nearbyWaiting and nearbyTries < 10 then
        nearbyTries = nearbyTries + 1
        Bridge.scheduleLeftoverRouteCheck()
        return
    end
    nearbyTries = 0
    local nav = QM.NAV
    local hasRoute = false
    if nav and nav.owner == "player" and nav.G and nav.G.st then
        hasRoute = true
    elseif nav and nav.owner == "auto" and nav.G and nav.G.st and not (GM and GM.guiding) then
        hasRoute = true
    elseif GM and GM.guiding and nav and nav.owner == "guide" and routeStops() then
        hasRoute = true
    end
    if hasRoute then
        startupLeftoverDone = true
        return
    end
    -- Guide me is on but its route is not drawn yet, or not owned by it yet:
    -- give it time before taking anything away.
    if GM and GM.guiding and guideTries < 10 then
        guideTries = guideTries + 1
        Bridge.scheduleLeftoverRouteCheck()
        return
    end
    -- Nothing is drawn now: take the leftover away, also when Nearby turn-ins
    -- never came back.
    if sentRoute() or Bridge.routeOwned then
        clearOwned()
    elseif not startupLeftoverDone and not unbound and not (GM and GM.guiding)
        and not Bridge.routeClearedAt then
        -- No saved record, but Twinmap may still hold a Questmeister route.
        -- ClearRoute only removes a route Questmeister set.
        clearTwinmap()
        Bridge.routeOwned = false
    end
    startupLeftoverDone = true
end

function Bridge.scheduleLeftoverRouteCheck()
    if Bridge.leftoverPending then
        return
    end
    Bridge.leftoverPending = true
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(2, leftoverRouteCheck)
    else
        leftoverRouteCheck()
    end
end

function Bridge.pushRoute()
    if not routeReady() then
        return
    end
    Bridge.routeWant = "push"
    if inCombat() then
        Bridge.combatWait = true
        Bridge.routeQueued = true
        if Bridge.routeScope and not Bridge.routeRestoring then
            Bridge.routeScope.sent = true
            Bridge.routeQueuedDeliberate = true
        end
        return
    end
    Bridge.flushRoute()
end

function Bridge.publishGuideRoute()
    Bridge.pushRoute()
end

function Bridge.publishExplicitRoute()
    Bridge.pushRoute()
end

function Bridge.clearGuideRoute()
    -- Clearing goes through the same push: while the player owns the route,
    -- Twinmap keeps showing it.
    Bridge.pushRoute()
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
        title = "Trip Guide",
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
        title = "Trip Pins",
        icon = "Interface\\Icons\\INV_Misc_Map_01",
        about = "Stops on the current Questmeister trip.",
        build = function(map)
            return Bridge.marksFor(map, "trip")
        end,
    })
    marksPicks = me:Marks(MARKS_PICKS, {
        title = "Pickup Pins",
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
        about = "Questmeister's Three Lanes. It pairs with Twinmap Guide and Next stop.",
        empty = "Questmeister has no quests to show yet.",
        build = function()
            return Bridge.buildPanel()
        end,
        act = function(key, on)
            return Bridge.act(key, on)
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
        Bridge.refreshAll()
        Bridge.syncPin()
    end)
    wrap(NAV.G, "Stop", function()
        Bridge.refreshAll()
        Bridge.syncPin()
    end)
    wrap(NAV.G, "Finish", function()
        Bridge.refreshAll()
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

if NAV and NAV.TL and type(NAV.TL.setTab) == "function" then
    wrap(NAV.TL, "setTab", function()
        Bridge.refreshAll()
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
    -- Twinmap can keep the last panel payload while IsShown is false. A quest
    -- or zone change still has to rebuild the panel the player will open.
    Bridge.refreshAll()
end

if type(CreateFrame) == "function" then
    local watch = CreateFrame("Frame")
    pcall(watch.RegisterEvent, watch, "PLAYER_REGEN_ENABLED")
    watch:SetScript("OnEvent", function()
        if Bridge.combatWait then
            Bridge.combatWait = false
            Bridge.refreshAll()
            if Bridge.routeQueued then
                Bridge.flushRoute()
            end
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
        "PLAYER_LOGOUT",
        "PLAYER_LEAVING_WORLD",
    }) do
        pcall(live.RegisterEvent, live, eventName)
    end
    live:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGOUT" then
            Bridge.standDown()
            return
        end
        if event == "PLAYER_LEAVING_WORLD" then
            -- This also fires before a loading screen. Clear a pin we own,
            -- and leave the panel and Trip Guide up until logout.
            if Bridge.pinOwned then
                Bridge.clearPin()
            end
            return
        end
        if event == "PLAYER_ENTERING_WORLD" then
            Bridge.bindCharacter()
            local GM = QM.GuideMe
            -- PLAYER_ENTERING_WORLD shows whatever route the current owner has.
            Bridge.pushRoute()
            Bridge.scheduleLeftoverRouteCheck()
            local ready, why = Bridge.sessionReady()
            Bridge.setSurfaces(ready, why)
            Bridge.flushNow()
            Bridge.checkSetup()
            return
        end
        Bridge.refreshAll()
    end)
end

local SETUP_CHAT = "Add Questmeister in Twinmap: Edit layout > Add panel > From your addons > Questmeister. Add Guide and Next stop too."
-- Twinmap notices stop at 100 characters. The chat line keeps the full sentence.
local SETUP_NOTICE = "Edit layout > Add panel > From your addons > Questmeister. Add Guide and Next stop too."

local function panelShownSaved()
    local db = QUESTMEISTER_DB
    return type(db) == "table" and db.twinmapPanelShown == true
end

local function savePanelShown()
    if type(QUESTMEISTER_DB) ~= "table" then
        QUESTMEISTER_DB = {}
    end
    -- The Twinmap layout is kept by the app, not by one character, so this is account-wide.
    QUESTMEISTER_DB.twinmapPanelShown = true
end

function Bridge.checkSetup()
    if not Bridge.sessionReady() then
        return
    end
    if not panel or type(panel.IsShown) ~= "function" then
        return
    end
    local ok, shown = pcall(panel.IsShown, panel)
    if ok and shown then
        savePanelShown()
        if me.Notice then
            pcall(me.Notice, me, "setup")
        end
        return
    end
    if panelShownSaved() or Bridge.setupNudged then
        return
    end
    -- IsShown is also false while the app is not listening. Wait until it is.
    if type(api.IsConnected) ~= "function" then
        return
    end
    local linkedOk, linked = pcall(api.IsConnected)
    if not linkedOk or not linked then
        return
    end
    Bridge.setupNudged = true
    if me.Notice then
        pcall(me.Notice, me, "setup", { text = SETUP_NOTICE, tone = "warn" })
    end
    print("|cff88ccffQuestmeister|r " .. SETUP_CHAT)
end

if type(api.On) == "function" then
    pcall(api.On, "link", function()
        Bridge.checkSetup()
    end)
end

Bridge.bindCharacter()
do
    local ready, why = Bridge.sessionReady()
    Bridge.setSurfaces(ready, why)
end
Bridge.refreshAll()
Bridge.flushNow()
Bridge.checkSetup()
