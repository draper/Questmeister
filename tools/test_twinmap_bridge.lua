-- Offline Lua 5.1 tests for the optional Twinmap Forever runtime bridge.
-- Usage: lua5.1 tools/test_twinmap_bridge.lua <repo>
-- Uses a mock TwinmapAPI.v1 stub. No game client and no Twinmap files.

local REPO = arg[1] or "."
local failed, passed = 0, 0

local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local function readAll(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local s = f:read("*a")
    f:close()
    return s
end

local toc = readAll(REPO .. "/Questmeister/Questmeister.toc") or ""
ok(toc:find("## OptionalDeps: TwinmapForever", 1, true) ~= nil, "toc lists OptionalDeps TwinmapForever")
local last
for line in toc:gmatch("[^\r\n]+") do
    if line ~= "" and not line:match("^#") then
        last = line
    end
end
ok(last == "TwinmapBridge.lua", "toc loads TwinmapBridge.lua last")

local src = readAll(REPO .. "/Questmeister/TwinmapBridge.lua") or ""
ok(src:find("TwinmapAPI and TwinmapAPI.v1", 1, true) ~= nil, "bridge checks TwinmapAPI.v1")
ok(src:find("if not api then", 1, true) ~= nil, "bridge returns when TwinmapAPI.v1 is missing")

-- Graceful no-op when TwinmapAPI is missing.
TwinmapAPI = nil
local QM0 = { NAV = { trip = { stops = {} } } }
local chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
local ran, err = pcall(chunk, "Questmeister", QM0)
ok(ran, "missing TwinmapAPI does not raise (" .. tostring(err) .. ")")
ok(QM0.TwinmapBridge == nil, "missing TwinmapAPI leaves no bridge table")

local function newMock()
    local mock = {
        registered = nil,
        panels = {},
        guides = {},
        marks = {},
        changed = {},
    }
    local function handle(kind, key, def)
        local h = {
            kind = kind,
            key = key,
            def = def,
            Changed = function(self, what)
                mock.changed[#mock.changed + 1] = { kind = kind, key = key, what = what }
            end,
            IsShown = function()
                if kind == "panels" then
                    return mock.panelShown ~= false
                end
                if kind == "marks" then
                    return mock.marksShown ~= false
                end
                return true
            end,
        }
        mock[kind][key] = h
        return h
    end
    mock.api = {
        v1 = {
            Register = function(id)
                mock.registered = id
                return {
                    Panel = function(_, key, def) return handle("panels", key, def) end,
                    Guide = function(_, key, def) return handle("guides", key, def) end,
                    Marks = function(_, key, def) return handle("marks", key, def) end,
                }
            end,
        },
    }
    return mock
end

local pinCalls = {}
C_Map = {
    SetUserWaypoint = function(point)
        pinCalls[#pinCalls + 1] = { op = "set", point = point }
    end,
    ClearUserWaypoint = function()
        pinCalls[#pinCalls + 1] = { op = "clear" }
    end,
}
C_SuperTrack = {
    SetSuperTrackedUserWaypoint = function(on)
        pinCalls[#pinCalls + 1] = { op = "track", on = on }
    end,
}
UiMapPoint = {
    CreateFromCoordinates = function(map, x, y)
        return { uiMapID = map, x = x, y = y }
    end,
}

local eventFrames = {}
function CreateFrame()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(event) self.events[event] = true end
    function f:SetScript(which, fn) self.scripts[which] = fn end
    eventFrames[#eventFrames + 1] = f
    return f
end

local function fireEvent(event)
    for _, f in ipairs(eventFrames) do
        if f.events[event] and f.scripts.OnEvent then
            f.scripts.OnEvent(f, event)
        end
    end
end

local waypointAdds = {}
_G["Tom" .. "Tom"] = {
    AddWaypoint = function(_, map, x, y, opts)
        waypointAdds[#waypointAdds + 1] = { op = "add", map = map, x = x, y = y, title = opts and opts.title, source = opts and opts.source }
        return "wp1"
    end,
    SetCrazyArrow = function(_, uid, dist, title)
        waypointAdds[#waypointAdds + 1] = { op = "arrow", uid = uid, dist = dist, title = title }
    end,
    SetClosestWaypoint = function(_, verbose)
        waypointAdds[#waypointAdds + 1] = { op = "closest", verbose = verbose }
    end,
    RemoveWaypoint = function(_, uid)
        waypointAdds[#waypointAdds + 1] = { op = "remove", uid = uid }
    end,
    ClearCrazyArrow = function()
        waypointAdds[#waypointAdds + 1] = { op = "cleararrow" }
    end,
}

C_Timer = {
    After = function(_, fn) fn() end,
}

local groups = {
    {
        zone = "Elwynn Forest",
        key = "elwynn",
        current = true,
        recs = {
            {
                questID = 783,
                title = "A Threat Within",
                zone = "Elwynn Forest",
                available = true,
                xp = 170,
                minutes = 4,
                rank = 1,
                giver = { map = 1429, uiMapId = 1429, x = 48.2, y = 42.9, name = "Marshal McBride" },
            },
        },
        rows = {
            {
                questID = 7,
                title = "Kobold Camp Cleanup",
                zone = "Elwynn Forest",
                objectives = { { text = "Kobold Vermin slain: 3/10", have = 3, need = 10, finished = false, type = "monster" } },
            },
        },
    },
}

local stripCalls = 0
local stripState
local NAV = {
    trip = {
        stops = {
            { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", qtitle = "A Threat Within", questID = 783, kind2 = "pick" },
            { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup (objective 1)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "obj", objCls = "monster" },
            { map = 1429, x = 0.481, y = 0.416, title = "Kobold Camp Cleanup (turn-in)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "turn" },
        },
        levelAt = 3,
    },
    G = {
        st = {
            stops = {
                { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", verb = "pickup", questID = 783 },
                { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup", verb = "go", questID = 7 },
            },
            idx = 1,
            stage = "pickup",
            qid = 783,
            title = "A Threat Within",
            objCls = nil,
        },
        Start = function() return true end,
        Stop = function() return true end,
        Finish = function() end,
        refresh = function() end,
        arrive = function() end,
        objective = function()
            return { n = 1, cls = "monster", have = 3, need = 10 }
        end,
    },
    stripState = {
        xp = 1200,
        xpMax = 2800,
        need = 1600,
        level = 5,
        checkedXP = 400,
        checkedN = 1,
        target = 1600,
        items = { { qid = 18, title = "Brotherhood of Thieves", xp = 625 } },
        unknown = {},
        inBest = { [18] = true },
        best = { { qid = 18 } },
    },
    byID = {
        [18] = { questID = 18, title = "Brotherhood of Thieves", zone = "Elwynn Forest", isComplete = true },
        [7] = { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" },
    },
    comma = function(n)
        return tostring(math.floor((tonumber(n) or 0) + 0.5))
    end,
    levelText = function(st)
        local sum = st.checkedXP or 0
        local target = st.target or st.need or 0
        if sum >= target then
            return "LEVEL-READY (level): " .. tostring(sum - target) .. " to spare"
        end
        return tostring(target - sum) .. " short of the next level"
    end,
    posOf = { [783] = 1, [7] = 2 },
    TL = {
        giverPoint = function(rec)
            local g = rec and rec.giver
            if not g then return nil end
            return { map = g.map or g.uiMapId, x = g.x / 100, y = g.y / 100 }
        end,
        pickInfo = function(rec)
            return tostring(math.floor(rec.xp or 0)) .. " XP"
        end,
        progress = function(row)
            local o = row.objectives and row.objectives[1]
            if o then
                return (o.have or 0) / (o.need or 1), tostring(o.have) .. "/" .. tostring(o.need)
            end
            return 1, "ready"
        end,
        zoneOf = function(row)
            return row.zone or "Elwynn Forest"
        end,
    },
    Recalc = function()
        QM_NAV_RECALC = (QM_NAV_RECALC or 0) + 1
    end,
    StripCompute = function()
        stripCalls = stripCalls + 1
        return stripState
    end,
    turnInStop = function(qid)
        return { map = 1429, x = 0.481, y = 0.416, title = "turn-in " .. tostring(qid) }
    end,
    objectiveStop = function(row)
        return { map = 1429, x = 0.475, y = 0.352, title = row.title }
    end,
    playerPos = function()
        return { map = 1429, x = 0.42, y = 0.65 }
    end,
}

Questmeister = {
    RefreshQuestLog = function()
        Questmeister.refreshed = (Questmeister.refreshed or 0) + 1
    end,
}

local QM = {
    NAV = NAV,
    prepareQuestLogGroups = function()
        return groups
    end,
    questReadyForTurnIn = function(row)
        return row and (row.isComplete or row.questID == 18)
    end,
    readLiveQuestLog = function()
        return {
            groups[1].rows[1],
            NAV.byID[18],
        }
    end,
}

local mock = newMock()
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QM)
ok(ran, "bridge loads with TwinmapAPI.v1 (" .. tostring(err) .. ")")
ok(mock.registered == "Questmeister", "Register is called with Questmeister")
ok(QM.TwinmapBridge and QM.TwinmapBridge.active, "bridge marks itself active")

local B = QM.TwinmapBridge
ok(B.signFor("pick") == "accept", "pick maps to accept")
ok(B.signFor("pickup") == "accept", "pickup maps to accept")
ok(B.signFor("turn") == "turnin", "turn maps to turnin")
ok(B.signFor("turnin") == "turnin", "turnin maps to turnin")
ok(B.signFor("obj", "monster") == "kill", "obj monster maps to kill")
ok(B.signFor("obj", "item") == "collect", "obj item maps to collect")
ok(B.signFor("questing", "object") == "use", "questing object maps to use")

local gdef = mock.guides.trip and mock.guides.trip.def
ok(gdef and type(gdef.guide) == "function", "guide surface is registered")
local guide = gdef.guide()
ok(guide and guide.steps and #guide.steps == 2, "guide projects the active G.st stops")
ok(guide.steps[1].lines[1].kind == "accept", "first guide step uses the pickup sign")
local live = gdef.live()
ok(live and live.current == 1, "live current step follows G.st.idx")
ok(live.states[1] == "current" and live.states[2] == "next", "live states mark current and next")
ok(live.target and math.abs(live.target.x - 0.482) < 0.0001, "live target uses 0-1 trip coordinates")

-- Step move notifies live; stop-list change notifies the whole guide.
mock.changed = {}
NAV.G.st.idx = 2
NAV.G.st.stage = "questing"
NAV.G.refresh()
ok(#mock.changed > 0, "step move notifies Twinmap")
local sawLive = false
for _, c in ipairs(mock.changed) do
    if c.kind == "guides" and c.what == nil then
        sawLive = true
    end
end
ok(sawLive, "step move calls guide:Changed()")

mock.changed = {}
NAV.G.st = nil
NAV.trip.stops = {
    { map = 1429, x = 0.50, y = 0.40, title = "New stop", qtitle = "New stop", questID = 99, kind2 = "pick" },
}
NAV.Recalc("select")
local sawGuide = false
for _, c in ipairs(mock.changed) do
    if c.kind == "guides" and c.what == "guide" then
        sawGuide = true
    end
end
ok(sawGuide, "stop list change calls guide:Changed(\"guide\")")
guide = gdef.guide()
ok(guide and #guide.steps == 1 and guide.steps[1].lines[1].kind == "accept", "guide falls back to NAV.trip.stops")

-- Pin mirroring: set once, no spam, clear when the trip ends.
local setsBefore = 0
for _, c in ipairs(pinCalls) do
    if c.op == "set" then
        setsBefore = setsBefore + 1
    end
end
ok(setsBefore >= 1, "active stop is mirrored to the native map pin")
local addsBefore = #waypointAdds
B.syncPin()
local setsAfter = 0
for _, c in ipairs(pinCalls) do
    if c.op == "set" then
        setsAfter = setsAfter + 1
    end
end
ok(setsAfter == setsBefore, "unchanged active stop does not set the pin again")
ok(#waypointAdds == addsBefore, "unchanged active stop does not add another waypoint")
local pointed = false
for _, c in ipairs(waypointAdds) do
    if c.op == "arrow" and c.uid == "wp1" then
        pointed = true
    end
    if c.op == "closest" and c.verbose == nil then
        ok(false, "waypoint arrow is not aimed with an empty closest call")
    end
end
ok(pointed, "the active stop waypoint is aimed with its uid")

NAV.trip.stops = {}
B.syncPin()
local cleared = false
for _, c in ipairs(pinCalls) do
    if c.op == "clear" then
        cleared = true
    end
end
ok(cleared, "ending the trip clears the native map pin")
local removed, arrowCleared = false, false
for _, c in ipairs(waypointAdds) do
    if c.op == "remove" and c.uid == "wp1" then
        removed = true
    end
    if c.op == "cleararrow" then
        arrowCleared = true
    end
end
ok(removed and arrowCleared, "ending the trip removes the waypoint and clears the arrow")

-- Marks: Zone Feed percents become 0-1; trip stops stay 0-1.
NAV.trip.stops = {
    { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", questID = 783, kind2 = "pick" },
}
local tripMarks = B.marksFor(1429, "trip")
ok(#tripMarks >= 1 and math.abs(tripMarks[1].x - 0.482) < 0.0001, "trip marks keep 0-1 coordinates")
local pickMarks = B.marksFor(1429, "picks")
ok(#pickMarks == 1, "Zone Feed picks become marks on their map")
ok(math.abs(pickMarks[1].x - 0.482) < 0.0001 and math.abs(pickMarks[1].y - 0.429) < 0.0001,
    "Zone Feed pick percents 48.2, 42.9 become 0.482, 0.429")
ok(pickMarks[1].key == "pick:783", "pick marks keep a steady quest key")

-- Panel: spec layout for the Quest Listing panel.
NAV.trip.stops = {
    { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", qtitle = "A Threat Within", questID = 783, kind2 = "pick" },
    { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup (objective 1)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "obj", objCls = "monster" },
    { map = 1429, x = 0.481, y = 0.416, title = "Kobold Camp Cleanup (turn-in)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "turn" },
}
NAV.trip.levelAt = 3
NAV.posOf = { [783] = 1, [7] = 2 }
ok(mock.panels["three-lanes"] ~= nil, "panel key is three-lanes")
local pdef = mock.panels["three-lanes"] and mock.panels["three-lanes"].def
ok(pdef and type(pdef.build) == "function", "Questmeister panel is registered")
ok(pdef and pdef.title == "Questmeister", "panel title is Questmeister")
ok(pdef.act == nil, "panel has no act function")
ok(pdef.empty == "Questmeister has no quests to show yet.", "panel empty text matches the spec")
local blocks = pdef.build()
ok(type(blocks) == "table" and #blocks <= 30, "panel stays within 30 blocks")
ok(blocks[1] and blocks[1].type == "stats", "level-up stats sit on top")
ok(blocks[2] and blocks[2].type == "progress", "level-up progress follows the stats")
local labels = {}
for _, item in ipairs(blocks[1].items or {}) do
    labels[item.label] = item
end
ok(labels.Level and labels.XP and labels["Ready XP"] and labels.Trip, "stats are Level, XP, Ready XP and Trip")
ok(labels.Trip.value == "Stop 1 of 3" and labels.Trip.tone == "accent", "Trip stat names the active stop")
ok(blocks[2].what == "To level 6", "progress asks for the next level")
ok(blocks[2].progress and blocks[2].progress[1] == 1200 and blocks[2].progress[2] == 2800, "progress uses current and max XP")

local lists, texts = {}, {}
for i, block in ipairs(blocks) do
    if block.type == "list" then
        lists[#lists + 1] = block
    elseif block.type == "text" then
        texts[#texts + 1] = block
    elseif block.type == "actions" then
        ok(false, "panel has no action buttons")
    end
end
ok(#lists == 3 and lists[1].key == "turn" and lists[2].key == "quest" and lists[3].key == "pick",
    "lanes stack Turn In, Questing, then Pick Up")
ok(lists[1].title == "Turn In" and lists[2].title == "Questing" and lists[3].title == "Pick Up",
    "lane titles match the game")
ok(texts[1] and texts[1].text:find("Route: stop 1 of 3", 1, true), "route line sits between Turn In and Questing")
ok(texts[2] and texts[2].text == " ", "single-space separator sits between Questing and Pick Up")

local turnRow = lists[1].rows[1]
ok(turnRow and turnRow.what and turnRow.what.quest == 18 and turnRow.what.text == "Brotherhood of Thieves",
    "Turn In what is a quest value with text")
ok(turnRow.value == "+625 XP", "Turn In value stays compact")
ok(turnRow.tone == "good" and turnRow.note and turnRow.note:find("Best set", 1, true), "Best set Turn In rows use the good tone")
ok(turnRow.group and turnRow.group:find("Elwynn Forest", 1, true), "Turn In rows carry a zone group")

local questRow = lists[2].rows[1]
ok(questRow and questRow.progress and questRow.progress[1] == 3 and questRow.progress[2] == 10,
    "Questing rows carry objective progress")
ok(questRow.tone == nil, "in-progress Questing rows have no tone")
ok(questRow.note and questRow.note:find("Stop 2", 1, true), "later trip stops prefix the note")

local pickRow = lists[3].rows[1]
ok(pickRow and pickRow.group == "Elwynn Forest", "Pick Up rows carry a zone group")
ok(pickRow.place and math.abs(pickRow.place.x - 0.482) < 0.0001, "Pick Up place uses 0-1 coords from giver percent")
ok(pickRow.value == "+170 XP", "Pick Up value stays compact")
ok(pickRow.tone == "accent" and pickRow.note and pickRow.note:find("Active stop", 1, true),
    "the active pickup uses accent and the Active stop prefix")
ok(pickRow.what and pickRow.what.text == "A Threat Within", "Pick Up what includes the quest title")

mock.changed = {}
Questmeister.RefreshQuestLog()
local panelChanged = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        panelChanged = true
    end
end
ok(panelChanged, "RefreshQuestLog refreshes the Twinmap panel")

mock.changed = {}
NAV.G.refresh()
local panelOnMove = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        panelOnMove = true
    end
end
ok(not panelOnMove, "guide refresh does not rebuild the Quest Listing panel")

-- Closed Questmeister UI: Twinmap panel still refreshes when it is shown.
mock.panelShown = false
mock.marksShown = true
groups[1].recs[1].questID = 785
mock.changed = {}
fireEvent("QUEST_LOG_UPDATE")
fireEvent("PLAYER_XP_UPDATE")
local hiddenRefresh, hiddenMarks = false, false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        hiddenRefresh = true
    elseif c.kind == "marks" then
        hiddenMarks = true
    end
end
ok(not hiddenRefresh, "a hidden Twinmap panel does not refresh")
ok(hiddenMarks, "pickup marks still refresh while the Quest Listing panel is hidden")

mock.panelShown = true
mock.changed = {}
stripCalls = 0
fireEvent("QUEST_LOG_UPDATE")
fireEvent("ZONE_CHANGED_NEW_AREA")
fireEvent("PLAYER_XP_UPDATE")
local shownRefresh = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        shownRefresh = true
    end
end
ok(shownRefresh, "quest, zone and XP events refresh the shown Twinmap panel while Questmeister UI is closed")
ok(stripCalls > 0, "a closed-UI panel refresh recomputes the turn-in strip")

-- Review fixes: objective signs, live progress, pickup marks, dungeon rows.
NAV.G.st = {
    stops = {
        { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup", verb = "go", questID = 7 },
    },
    idx = 1,
    stage = "questing",
    qid = 7,
    title = "Kobold Camp Cleanup",
    objCls = "monster",
}
NAV.G.objective = function()
    return { n = 1, cls = "monster", have = 3, need = 10 }
end
local objGuide = gdef.guide()
ok(objGuide and objGuide.steps[1].lines[1].kind == "kill", "a guided objective keeps the kill sign")

-- A later objective stop is signed go until it becomes current. Advancing must
-- rebuild the guide so Twinmap rereads the kill, collect, or use sign.
NAV.G.st = {
    stops = {
        { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", verb = "pickup", questID = 783 },
        { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup", verb = "go", questID = 7 },
    },
    idx = 1,
    stage = "pickup",
    qid = 783,
    title = "A Threat Within",
    objCls = nil,
}
B.flushNow()
local laterGuide = gdef.guide()
ok(laterGuide and laterGuide.steps[2].lines[1].kind == "go", "a later objective stop stays signed go until it is current")
mock.changed = {}
NAV.G.st.idx = 2
NAV.G.st.stage = "questing"
NAV.G.st.qid = 7
NAV.G.st.objCls = "monster"
NAV.G.refresh()
local rebuiltGuide = false
for _, c in ipairs(mock.changed) do
    if c.kind == "guides" and c.what == "guide" then
        rebuiltGuide = true
    end
end
ok(rebuiltGuide, "advancing onto an objective rebuilds the guide")
local advancedGuide = gdef.guide()
ok(advancedGuide and advancedGuide.steps[2].lines[1].kind == "kill", "the current objective step uses the kill sign")

mock.changed = {}
B.flushNow()
mock.changed = {}
NAV.G.objective = function()
    return { n = 1, cls = "monster", have = 4, need = 10 }
end
NAV.G.refresh()
local liveProgress = false
for _, c in ipairs(mock.changed) do
    if c.kind == "guides" and c.what == nil then
        liveProgress = true
    end
end
ok(liveProgress, "objective progress notifies the live guide")

mock.changed = {}
groups[1].recs[1].questID = 784
groups[1].recs[1].title = "Kobold Candles"
Questmeister.RefreshQuestLog()
local picksChanged = false
for _, c in ipairs(mock.changed) do
    if c.kind == "marks" and c.key == "picks" then
        picksChanged = true
    end
end
ok(picksChanged, "Zone Feed pickup changes refresh pickup marks")

QM.readLiveQuestLog = function()
    return {
        groups[1].rows[1],
        NAV.byID[18],
        {
            questID = 2040,
            zone = "Stormwind City",
            objectives = { { text = "Sneed's Shredder slain: 0/1", have = 0, need = 1, finished = false, type = "monster" } },
        },
    }
end
NAV.pickupStop = function(qid)
    if qid == 2041 then
        return { map = 1436, x = 0.424, y = 0.717, title = "The Dead Fields" }
    end
    return nil
end
QM.Dungeons = {
    collectForLane = function(lane)
        if lane == "quest" then
            return {
                qids = { [2040] = true },
                groups = { { questRows = { { qid = 2040, name = "Underground Assault" } } } },
            }
        end
        if lane == "pick" then
            return {
                qids = { [2041] = true },
                groups = { { pickRows = { { qid = 2041, name = "The Dead Fields", giver = "Gryan Stoutmantle" } } } },
            }
        end
        return nil
    end,
}
local dungeonBlocks = pdef.build()
local dungeonQuest, dungeonPick = false, false
local dungeonProgress, dungeonPlace = false, false
for _, block in ipairs(dungeonBlocks) do
    if block.type == "list" and block.key == "quest" then
        for _, row in ipairs(block.rows) do
            if row.key == 2040 and row.group == "Dungeons" then
                dungeonQuest = row.what and row.what.text == "Underground Assault"
                dungeonProgress = row.progress and row.progress[1] == 0 and row.progress[2] == 1
            end
        end
    elseif block.type == "list" and block.key == "pick" then
        for _, row in ipairs(block.rows) do
            if row.key == 2041 and row.group == "Dungeons" then
                dungeonPick = true
                dungeonPlace = row.place and math.abs(row.place.x - 0.424) < 0.0001
            end
        end
    end
end
ok(dungeonQuest, "Questing lists dungeon quests under Dungeons")
ok(dungeonProgress, "dungeon Questing rows keep live objective progress")
ok(dungeonPick, "Pick Up lists dungeon quests under Dungeons")
ok(dungeonPlace, "dungeon Pick Up rows get a giver place")

-- Cap enforcement.
local fat = {}
for i = 1, 32 do
    local rows = {}
    for r = 1, 210 do
        rows[r] = { key = i .. ":" .. r, what = string.rep("Quest title ", 8) }
    end
    fat[i] = { type = "list", key = "k" .. i, title = "L" .. i, rows = rows }
end
fat[#fat + 1] = { type = "actions", items = {} }
for i = 1, 20 do
    fat[#fat].items[i] = { key = "b" .. i, label = "Button " .. i }
end
local capped = B.enforceCaps(fat)
ok(#capped <= 30, "enforceCaps keeps at most 30 blocks")
local maxRows, buttons = 0, 0
for _, block in ipairs(capped) do
    if block.type == "list" then
        maxRows = math.max(maxRows, #(block.rows or {}))
    elseif block.type == "actions" then
        buttons = buttons + #(block.items or {})
    end
end
ok(maxRows <= 200, "enforceCaps keeps at most 200 rows a list")
ok(buttons <= 12, "enforceCaps keeps at most 12 action buttons")
local size = 0
local function weigh(v, seen)
    local t = type(v)
    if t == "string" then return #v + 2 end
    if t ~= "table" then return 8 end
    seen = seen or {}
    if seen[v] then return 0 end
    seen[v] = true
    local n = 2
    for k, val in pairs(v) do
        n = n + weigh(k, seen) + weigh(val, seen) + 2
    end
    return n
end
size = weigh(capped)
ok(size <= 24 * 1024, "enforceCaps keeps the payload at or under 24 KB (" .. tostring(size) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
