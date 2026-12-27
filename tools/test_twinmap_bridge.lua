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
ok(B.guide ~= nil, "me:Guide stays registered for the Twinmap HUD")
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


-- Panel: v3 three native Twinmap panels.
NAV.trip.stops = {
    { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", qtitle = "A Threat Within", questID = 783, kind2 = "pick" },
    { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup (objective 1)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "obj", objCls = "monster" },
    { map = 1429, x = 0.481, y = 0.416, title = "Kobold Camp Cleanup (turn-in)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "turn" },
}
NAV.trip.levelAt = 3
NAV.posOf = { [783] = 1, [7] = 2 }

ok(mock.panels["three-lanes"] == nil, "the old three-lanes panel is gone")
ok(mock.panels["turn-in"] ~= nil, "Turn In panel is registered")
ok(mock.panels["questing"] ~= nil, "Questing panel is registered")
ok(mock.panels["pick-up"] ~= nil, "Pick Up panel is registered")
ok(mock.guides.trip ~= nil and B.guide ~= nil, "me:Guide stays registered for the Twinmap HUD")

local turnDef = mock.panels["turn-in"].def
local questDef = mock.panels["questing"].def
local pickDef = mock.panels["pick-up"].def
ok(turnDef.title == "Turn In" and questDef.title == "Questing" and pickDef.title == "Pick Up",
    "panel titles are Turn In, Questing and Pick Up")
ok(type(turnDef.build) == "function" and type(turnDef.act) == "function", "Turn In panel has build and act")
ok(type(questDef.build) == "function" and type(pickDef.build) == "function", "Questing and Pick Up panels can build")

local function blocksOf(kind)
    if kind == "quest" then return questDef.build() end
    if kind == "pick" then return pickDef.build() end
    return turnDef.build()
end

local function findBlock(blocks, btype, nth)
    nth = nth or 1
    local seen = 0
    for _, block in ipairs(blocks or {}) do
        if block.type == btype then
            seen = seen + 1
            if seen == nth then
                return block
            end
        end
    end
    return nil
end

local function collectRows(blocks)
    local rows = {}
    for _, block in ipairs(blocks or {}) do
        if block.type == "list" then
            for _, row in ipairs(block.rows or {}) do
                rows[#rows + 1] = row
            end
        end
    end
    return rows
end

local function findRow(blocks, key)
    for _, row in ipairs(collectRows(blocks)) do
        if row.key == key then
            return row
        end
    end
    return nil
end

local function headingTexts(blocks)
    local out = {}
    for _, block in ipairs(blocks or {}) do
        if block.type == "heading" then
            out[#out + 1] = block.text
        end
    end
    return out
end

local function assertLayout(blocks, lane, name)
    ok(blocks[1] and blocks[1].type == "stats", name .. " starts with the level-up stats")
    ok(blocks[2] and blocks[2].type == "progress", name .. " puts progress under the stats")
    local actions = findBlock(blocks, "actions")
    ok(actions ~= nil, name .. " has a checkbox bar")
    local buttons, checks = 0, 0
    local sawGlobal, sawNearby = false, false
    for _, item in ipairs(actions and actions.items or {}) do
        if item.check then
            checks = checks + 1
        else
            buttons = buttons + 1
        end
        if item.key == "scope-global" then
            sawGlobal = item.check == true and item.label == "All zones"
        end
        if item.key == "nearby-turnins" then
            sawNearby = item.check == true and item.label == "Nearby turn-ins"
        end
        ok(item.key ~= "lane-turn" and item.key ~= "lane-quest" and item.key ~= "lane-pick"
            and item.key ~= "scope-zone" and item.key ~= "route_nearest_turnin",
            name .. " has no v2 action buttons")
    end
    ok(buttons == 0, name .. " actions contain zero buttons")
    ok(sawGlobal, name .. " has the All zones checkbox")
    if lane == "turn" then
        ok(sawNearby and checks == 2, "Turn In adds the Nearby turn-ins checkbox")
    else
        ok(not sawNearby and checks == 1, name .. " has only the All zones checkbox")
    end
    local actionCount = 0
    for _, block in ipairs(blocks) do
        if block.type == "actions" then
            actionCount = actionCount + 1
        end
        if block.type == "list" then
            ok(block.title == nil, name .. " lists stay untitled")
            ok(type(block.key) == "string" and #block.key <= 40, name .. " list keys stay within 40 characters")
            for _, row in ipairs(block.rows or {}) do
                ok(row.group == nil, name .. " rows omit the group field")
                ok(row.tone ~= "bad", name .. " rows never use the bad tone")
            end
        end
    end
    ok(actionCount == 1, name .. " uses a single actions block")
    ok(#blocks <= 30, name .. " stays within the 30-block ceiling")
    local i = 1
    while i <= #blocks do
        if blocks[i].type == "heading" then
            ok(blocks[i + 1] and blocks[i + 1].type == "list", name .. " heading is followed by an untitled list")
            i = i + 2
        else
            i = i + 1
        end
    end
end

GetRealZoneText = function() return "Elwynn Forest" end
QUESTMEISTER_DB = {}
B.loadChoices()
B.nearbyTurnIns = false
B.global = false

local turnBlocks = blocksOf("turn")
assertLayout(turnBlocks, "turn", "Turn In")
local labels = {}
for _, item in ipairs(turnBlocks[1].items or {}) do
    labels[item.label] = item
end
ok(labels.Level and labels.XP and labels["Ready XP"] and labels.Trip, "stats are Level, XP, Ready XP and Trip")
ok(labels.Trip.value == "Stop 1 of 3" and labels.Trip.tone == "accent", "Trip stat names the active stop")
ok(turnBlocks[2].what == "To level 6", "progress asks for the next level")
ok(turnBlocks[2].progress and turnBlocks[2].progress[1] == 1200 and turnBlocks[2].progress[2] == 2800,
    "progress uses current and max XP")

local turnHeads = headingTexts(turnBlocks)
ok(#turnHeads == 1 and turnHeads[1]:find("Elwynn Forest", 1, true), "Zone Turn In shows the current zone heading")
ok(turnHeads[1]:find("here", 1, true), "Turn In zone heading includes the here travel suffix")
local turnRow = findRow(turnBlocks, 18)
ok(turnRow and turnRow.what and turnRow.what.quest == 18 and turnRow.what.text == "Brotherhood of Thieves",
    "Turn In what is a quest value with text")
ok(turnRow.value == "+625 XP", "Turn In value stays compact")
ok(turnRow.tone == "good" and turnRow.note == "Best set", "Best set Turn In rows use the good tone")

local questBlocks = blocksOf("quest")
assertLayout(questBlocks, "quest", "Questing")
local questRow = findRow(questBlocks, 7)
ok(questRow and questRow.progress and questRow.progress[1] == 3 and questRow.progress[2] == 10,
    "Questing rows carry objective progress")
ok(questRow.tone == nil, "in-progress Questing rows have no tone")
ok(questRow.note and questRow.note:find("Stop 2", 1, true), "later trip stops prefix the note")

local pickBlocks = blocksOf("pick")
assertLayout(pickBlocks, "pick", "Pick Up")
local pickRow = findRow(pickBlocks, 783)
ok(pickRow and pickRow.place and math.abs(pickRow.place.x - 0.482) < 0.0001,
    "Pick Up place uses 0-1 coords from giver percent")
ok(pickRow.value == "+170 XP", "Pick Up value stays compact")
ok(pickRow.tone == "accent" and pickRow.note and pickRow.note:find("Active stop", 1, true),
    "the active pickup uses accent and the Active stop prefix")
ok(pickRow.what and pickRow.what.text == "A Threat Within", "Pick Up what includes the quest title")

local unknownOk, unknownWhy = turnDef.act("lane-other")
ok(unknownOk == false and unknownWhy == "Unknown checkbox", "an unknown checkbox is rejected")

-- Shared All zones checkbox.
mock.changed = {}
turnDef.act("scope-global")
ok(B.global == true and B.scope == "global" and QUESTMEISTER_DB.twinmapScope == "global",
    "All zones is stored as the shared global scope")
local changedTurn, changedQuest, changedPick = false, false, false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" and c.key == "turn-in" then changedTurn = true end
    if c.kind == "panels" and c.key == "questing" then changedQuest = true end
    if c.kind == "panels" and c.key == "pick-up" then changedPick = true end
end
ok(changedTurn and changedQuest and changedPick, "toggling All zones refreshes all three panels")
ok(findBlock(questDef.build(), "actions").items[1].on == true, "Questing reads the shared All zones state")
ok(findBlock(pickDef.build(), "actions").items[1].on == true, "Pick Up reads the shared All zones state")
QUESTMEISTER_DB.twinmapScope = "nope"
B.loadChoices()
ok(B.global == false and B.scope == "zone", "stored scope is validated and defaults to Zone")
turnDef.act("scope-global", false)

-- Nearby turn-ins routes the closest ready turn-in that has a location.
local savedStripItems = NAV.stripState.items
local savedStripUnknown = NAV.stripState.unknown
local savedTurnInStop = NAV.turnInStop
local savedPlayerPos = NAV.playerPos
local savedRecalc = NAV.Recalc
local savedTripStops = NAV.trip.stops
local savedGuideState = NAV.G.st
local savedBy21 = NAV.byID[21]
local savedBy22 = NAV.byID[22]
local savedBy23 = NAV.byID[23]
local savedReadNearest = QM.readLiveQuestLog
local savedYards = NAV.yards
local savedMinutes = NAV.minutes
NAV.sel = { [783] = { seq = 1, title = "A Threat Within" } }
NAV.seq = 1
NAV.anchorQid = 783
NAV.stripState.items = {
    { qid = 18, title = "Brotherhood of Thieves", xp = 625 },
    { qid = 21, title = "Far Elwynn Turn In", xp = 100 },
    { qid = 22, title = "Westfall Turn In", xp = 80 },
    { qid = 23, title = "Logged in Westfall", xp = 90 },
}
NAV.stripState.unknown = {}
NAV.byID[18] = { questID = 18, title = "Brotherhood of Thieves", zone = "Elwynn Forest", isComplete = true }
NAV.byID[21] = { questID = 21, title = "Far Elwynn Turn In", zone = "Elwynn Forest", isComplete = true }
NAV.byID[22] = { questID = 22, title = "Westfall Turn In", zone = "Westfall", isComplete = true }
NAV.byID[23] = { questID = 23, title = "Logged in Westfall", zone = "Westfall", isComplete = true }
QM.readLiveQuestLog = function()
    return {
        NAV.byID[18],
        NAV.byID[21],
        NAV.byID[22],
        NAV.byID[23],
    }
end
NAV.playerPos = function()
    return { map = 1429, x = 0.42, y = 0.65 }
end
NAV.turnInStop = function(qid)
    if qid == 18 then
        return { map = 1429, x = 0.50, y = 0.60, title = "near elwynn" }
    end
    if qid == 21 then
        return { map = 1429, x = 0.90, y = 0.10, title = "far elwynn" }
    end
    if qid == 22 then
        return { map = 1436, x = 0.421, y = 0.651, title = "westfall" }
    end
    if qid == 23 then
        return { map = 1429, x = 0.43, y = 0.64, title = "westfall log, elwynn turn-in" }
    end
    return nil
end
NAV.Recalc = function(reason)
    savedRecalc(reason)
    local bestQ, bestSeq
    for qid, entry in pairs(NAV.sel or {}) do
        if not bestSeq or (entry.seq or 0) > bestSeq then
            bestQ, bestSeq = qid, entry.seq or 0
        end
    end
    if bestQ then
        local stop = NAV.turnInStop(bestQ)
        local title = NAV.sel[bestQ] and NAV.sel[bestQ].title
        if stop then
            NAV.trip.stops = {
                { map = stop.map, x = stop.x, y = stop.y, title = title, qtitle = title, questID = bestQ, kind2 = "turn" },
            }
            NAV.G.st = {
                stops = NAV.trip.stops,
                idx = 1,
                stage = "turnin",
                qid = bestQ,
                title = title,
            }
            NAV.anchorQid = bestQ
        end
    else
        NAV.trip.stops = savedTripStops
        NAV.G.st = savedGuideState
        NAV.anchorQid = nil
    end
end
local nearest = B.nearestTurnIn()
ok(nearest and nearest.qid == 23, "Nearby turn-ins prefers a turn-in on the current map over the quest-log zone")
mock.changed = {}
local pinBeforeNearest = #pinCalls
local routed, routeWhy = turnDef.act("nearby-turnins", true)
ok(routed ~= false and routeWhy == nil, "turning Nearby turn-ins on returns cleanly")
ok(B.nearbyTurnIns == true, "Nearby turn-ins stays on after a successful route")
ok(NAV.sel[23] and NAV.anchorQid == 23, "Nearby turn-ins makes the closest current-zone turn-in the active route")
ok(NAV.G.st and NAV.G.st.qid == 23, "Nearby turn-ins updates Questmeister's guide state")
ok(findBlock(turnDef.build(), "actions").items[2].on == true, "the Nearby turn-ins checkbox reads on")
local panelAfterRoute, marksAfterRoute, guideAfterRoute = false, false, false
local panelsAfterRoute = {}
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        panelAfterRoute = true
        panelsAfterRoute[c.key] = true
    elseif c.kind == "marks" then
        marksAfterRoute = true
    elseif c.kind == "guides" then
        guideAfterRoute = true
    end
end
ok(panelAfterRoute, "Nearby turn-ins refreshes the Twinmap panels")
ok(panelsAfterRoute["turn-in"] and panelsAfterRoute["questing"] and panelsAfterRoute["pick-up"],
    "Nearby turn-ins refreshes all three panels")
ok(marksAfterRoute, "Nearby turn-ins refreshes Twinmap marks")
ok(guideAfterRoute, "Nearby turn-ins updates me:Guide immediately")
ok(mock.guides.trip ~= nil and B.guide ~= nil, "me:Guide stays registered when Nearby turn-ins is toggled")
local routedGuide = mock.guides.trip.def.guide()
ok(routedGuide and routedGuide.steps[1] and routedGuide.steps[1].lines[1].quest == 23,
    "Nearby turn-ins rebuilds the Twinmap guide for the chosen turn-in")
ok(routedGuide.steps[1].lines[1].kind == "turnin", "the routed turn-in uses the turnin guide sign")
local pinAfterRoute = false
for i = pinBeforeNearest + 1, #pinCalls do
    local call = pinCalls[i]
    if call.op == "set" and call.point and math.abs(call.point.x - 0.43) < 0.0001 and math.abs(call.point.y - 0.64) < 0.0001 then
        pinAfterRoute = true
    end
end
ok(pinAfterRoute, "Nearby turn-ins mirrors the chosen turn-in to the native map pin")

local turnedOff = turnDef.act("nearby-turnins", false)
ok(turnedOff ~= false and B.nearbyTurnIns == false, "turning Nearby turn-ins off restores normal trip mode")
ok(NAV.sel[783] and NAV.sel[23] == nil, "turning Nearby turn-ins off restores the previous selection")
ok(findBlock(turnDef.build(), "actions").items[2].on == false, "the Nearby turn-ins checkbox reads off")

NAV.sel = {}
NAV.seq = 0
NAV.anchorQid = nil
NAV.yards = function(_, stop)
    if stop and math.abs((stop.x or 0) - 0.90) < 0.001 then
        return 40
    end
    return nil
end
NAV.minutes = function(here, stop)
    local yards = NAV.yards(here, stop)
    if yards then
        return yards / 100
    end
    return 50
end
local unitPick = B.nearestTurnIn()
ok(unitPick and unitPick.qid == 21, "Nearby turn-ins compares travel cost in one unit")
NAV.yards = savedYards
NAV.minutes = savedMinutes

QM.readLiveQuestLog = function()
    return {
        { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" },
    }
end
NAV.sel = {}
NAV.anchorQid = nil
local staleOk, staleWhy = turnDef.act("nearby-turnins", true)
ok(staleOk == false and staleWhy == "No nearby turn-in ready",
    "a stale ready strip does not route a quest that is no longer ready")
ok(B.nearbyTurnIns == false, "a failed Nearby turn-ins toggle leaves the checkbox off")
ok(NAV.sel[18] == nil and NAV.sel[23] == nil, "a stale ready strip leaves the trip unchanged")
QM.readLiveQuestLog = function()
    return {
        NAV.byID[18],
        NAV.byID[21],
        NAV.byID[22],
        NAV.byID[23],
    }
end

NAV.turnInStop = function()
    return nil, "no turn-in location"
end
local noLocOk, noLocWhy = turnDef.act("nearby-turnins", true)
ok(noLocOk == false and noLocWhy == "No nearby turn-in ready",
    "a ready turn-in with no location returns a clear failure")

NAV.stripState.items = {}
NAV.stripState.unknown = {}
QM.readLiveQuestLog = function()
    return {}
end
local emptyOk, emptyWhy = turnDef.act("nearby-turnins", true)
ok(emptyOk == false and emptyWhy == "No nearby turn-in ready",
    "no ready turn-in returns a clear failure")

NAV.stripState.items = savedStripItems
NAV.stripState.unknown = savedStripUnknown
NAV.turnInStop = savedTurnInStop
NAV.playerPos = savedPlayerPos
NAV.Recalc = savedRecalc
NAV.trip.stops = savedTripStops
NAV.G.st = savedGuideState
NAV.byID[21] = savedBy21
NAV.byID[22] = savedBy22
NAV.byID[23] = savedBy23
NAV.yards = savedYards
NAV.minutes = savedMinutes
QM.readLiveQuestLog = savedReadNearest
NAV.sel = {}
NAV.anchorQid = nil
B.nearbyTurnIns = false
B.nearbySaved = nil

mock.changed = {}
Questmeister.RefreshQuestLog()
local refreshed = {}
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        refreshed[c.key] = true
    end
end
ok(refreshed["turn-in"] and refreshed["questing"] and refreshed["pick-up"],
    "RefreshQuestLog refreshes all three Twinmap panels")

mock.changed = {}
NAV.G.refresh()
local panelOnMove = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        panelOnMove = true
    end
end
ok(not panelOnMove, "guide refresh does not rebuild the Quest Listing panels")

-- Closed Questmeister UI: Twinmap panels still refresh when shown.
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
ok(not hiddenRefresh, "hidden Twinmap panels do not refresh")
ok(hiddenMarks, "pickup marks still refresh while the Quest Listing panels are hidden")

mock.panelShown = true
mock.changed = {}
stripCalls = 0
fireEvent("QUEST_LOG_UPDATE")
fireEvent("ZONE_CHANGED_NEW_AREA")
fireEvent("PLAYER_XP_UPDATE")
local shownRefresh = {}
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        shownRefresh[c.key] = true
    end
end
ok(shownRefresh["turn-in"] and shownRefresh["questing"] and shownRefresh["pick-up"],
    "quest, zone and XP events refresh the shown Twinmap panels while Questmeister UI is closed")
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
turnDef.act("scope-global", false)
local zoneQuest = blocksOf("quest")
ok(findRow(zoneQuest, 2040) == nil, "Zone Questing leaves dungeon quests out while the player is outdoors")
turnDef.act("scope-global", true)
local dungeonQuestBlocks = blocksOf("quest")
local dungeonQuest = findRow(dungeonQuestBlocks, 2040)
ok(dungeonQuest and dungeonQuest.what and dungeonQuest.what.text == "Underground Assault",
    "Questing lists dungeon quests under Dungeons")
ok(dungeonQuest and dungeonQuest.progress and dungeonQuest.progress[1] == 0 and dungeonQuest.progress[2] == 1,
    "dungeon Questing rows keep live objective progress")
local sawDungeonHead = false
for _, text in ipairs(headingTexts(dungeonQuestBlocks)) do
    if text == "Dungeons" then
        sawDungeonHead = true
    end
end
ok(sawDungeonHead, "Questing uses a Dungeons heading")

turnDef.act("scope-global", false)
local zonePick = blocksOf("pick")
ok(findRow(zonePick, 2041) == nil, "Zone Pick Up leaves the Dungeons group out while the player is outdoors")
turnDef.act("scope-global", true)
local pickDungeonBlocks = blocksOf("pick")
local dungeonPick = findRow(pickDungeonBlocks, 2041)
ok(dungeonPick ~= nil, "Pick Up lists dungeon quests under Dungeons")
ok(dungeonPick and dungeonPick.place and math.abs(dungeonPick.place.x - 0.424) < 0.0001,
    "dungeon Pick Up rows get a giver place")

-- Zone and Global filtering, empty Zone text, and the live-capture polish.
groups[2] = {
    zone = "Westfall",
    key = "westfall",
    current = false,
    recs = {
        {
            questID = 36,
            title = "Westfall Stew",
            zone = "Westfall",
            available = true,
            xp = 210,
            score = 9,
            giver = { map = 1436, uiMapId = 1436, x = 50.0, y = 40.0 },
        },
    },
    rows = {
        {
            questID = 12,
            title = "The People's Militia",
            zone = "Westfall",
            objectives = { { text = "Defias slain: 1/4", have = 1, need = 4, finished = false, type = "monster" } },
        },
    },
}
NAV.stripState.items = {
    { qid = 18, title = "Brotherhood of Thieves", xp = 625 },
    { qid = 22, title = "Goretusk Liver Pie", xp = nil },
}
NAV.stripState.inBest = { [18] = true }
NAV.byID[22] = { questID = 22, title = "Goretusk Liver Pie", zone = "Westfall", isComplete = true }
local savedTurnIn = NAV.turnInStop
NAV.turnInStop = function(qid)
    if qid == 22 then
        return nil
    end
    return { map = 1429, x = 0.481, y = 0.416, title = "turn-in " .. tostring(qid) }
end
turnDef.act("scope-global", false)
local zoneTurn = blocksOf("turn")
ok(findRow(zoneTurn, 22) == nil, "Zone Turn In keeps only the current turn-in zone")
turnDef.act("scope-global", true)
local globalTurn = blocksOf("turn")
local westfallTurn = findRow(globalTurn, 22)
ok(westfallTurn ~= nil, "Global Turn In includes every turn-in zone")
ok(westfallTurn and westfallTurn.value == nil, "unknown turn-in XP is omitted")
ok(westfallTurn and westfallTurn.tone == "dim" and westfallTurn.note == "No location",
    "a turn-in with no location is dim and says No location")
ok(headingTexts(globalTurn)[1] and headingTexts(globalTurn)[1]:find("Elwynn Forest", 1, true),
    "Global Turn In lists the current zone first")
ok(#headingTexts(globalTurn) >= 2, "Global Turn In emits a heading for each zone")

turnDef.act("scope-global", false)
ok(findRow(blocksOf("quest"), 12) == nil, "Zone Questing keeps only the current zone")
turnDef.act("scope-global", true)
ok(findRow(blocksOf("quest"), 12) ~= nil, "Global Questing includes other zones")

turnDef.act("scope-global", false)
ok(findRow(blocksOf("pick"), 36) == nil, "Zone Pick Up keeps only the current zone")
groups[1].recs[1].xp = nil
local unknownPick = findRow(blocksOf("pick"), 784)
ok(unknownPick and unknownPick.value == nil, "unknown pickup XP is omitted")
groups[1].recs[1].xp = 170
groups[1].recs = {}
local emptyZone = blocksOf("pick")
local emptyList = findBlock(emptyZone, "list")
ok(emptyList and #emptyList.rows == 0
    and emptyList.empty == "Nothing here in Elwynn Forest. Check All zones to see every zone.",
    "an empty Zone lane names the current zone")
ok(#headingTexts(emptyZone) == 0, "an empty Zone lane emits no zone heading")
GetRealZoneText = function() return "" end
QM.prepareQuestLogGroups = function()
    return { { zone = "", key = "", current = true, recs = {}, rows = {} } }
end
NAV.stripState.items = {}
NAV.stripState.unknown = {}
QM.readLiveQuestLog = function() return {} end
local emptyUnknown = findBlock(blocksOf("turn"), "list")
ok(emptyUnknown and emptyUnknown.empty == "Nothing here in this zone. Check All zones to see every zone.",
    "an empty Zone lane falls back when the zone name is unavailable")
turnDef.act("scope-global", true)
ok(findBlock(blocksOf("turn"), "list").empty == "Nothing ready to turn in.",
    "an empty Global Turn In lane uses the ready-turn-in copy")
ok(findBlock(blocksOf("quest"), "list").empty == "No active quests.",
    "an empty Global Questing lane uses the active-quest copy")
ok(findBlock(blocksOf("pick"), "list").empty == "No pickups available.",
    "an empty Global Pick Up lane uses the pickup copy")
QM.prepareQuestLogGroups = function()
    return groups
end
GetRealZoneText = function() return "Elwynn Forest" end
NAV.stripState.items = {
    { qid = 18, title = "Brotherhood of Thieves", xp = 625 },
    { qid = 22, title = "Goretusk Liver Pie", xp = nil },
}
QM.readLiveQuestLog = function()
    return {
        groups[1].rows[1],
        NAV.byID[18],
        NAV.byID[22],
        {
            questID = 2040,
            zone = "Stormwind City",
            objectives = { { text = "Sneed's Shredder slain: 0/1", have = 0, need = 1, finished = false, type = "monster" } },
        },
    }
end
groups[1].recs = {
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
}
turnDef.act("scope-global", true)
ok(findRow(blocksOf("pick"), 36) ~= nil, "Global Pick Up includes other zones")

QM.Dungeons.collectForLane = function(lane)
    if lane ~= "pick" then
        return nil
    end
    local pickRows = {}
    for i = 1, 6 do
        pickRows[i] = { qid = 3000 + i, name = "Dungeon " .. i, level = 20 - i, cost = (i == 6) and 0 or 1 }
    end
    return { qids = {}, groups = { { pickRows = pickRows } } }
end
local cappedDungeon = blocksOf("pick")
local dungeonCount, firstDungeon = 0, nil
for i, block in ipairs(cappedDungeon) do
    if block.type == "heading" and block.text == "Dungeons" and cappedDungeon[i + 1] then
        for _, row in ipairs(cappedDungeon[i + 1].rows or {}) do
            dungeonCount = dungeonCount + 1
            if not firstDungeon then
                firstDungeon = row.key
            end
        end
    end
end
ok(dungeonCount == 5, "dungeon pickups are capped at 5")
ok(firstDungeon == 3006, "dungeon pickups sort by travel cost, then level, then quest id")

IsInInstance = function() return false end
C_Map = C_Map or {}
C_Map.GetBestMapForUnit = function() return 1454 end
C_Map.GetMapInfo = function() return { mapType = 5, name = "Orgrimmar" } end
turnDef.act("scope-global", false)
ok(findRow(blocksOf("pick"), 3006) == nil, "a micro map does not count as being inside a dungeon")
C_Map.GetMapInfo = function() return { mapType = 4, name = "Ragefire Chasm" } end
ok(findRow(blocksOf("pick"), 3006) ~= nil, "Zone Pick Up shows Dungeons while the player is on a dungeon map")
C_Map.GetBestMapForUnit = nil
C_Map.GetMapInfo = nil

QM.eliteQuestsShown = function() return false end
NAV.TL.globalPicks = function(_, showElites)
    local list = {
        { questID = 36, title = "Westfall Stew", zone = "Westfall", available = true, xp = 210, score = 9 },
    }
    if showElites then
        list[#list + 1] = { questID = 99, title = "Elite Pick", zone = "Westfall", available = true, xp = 400, score = 20, isElite = true }
    end
    return list
end
turnDef.act("scope-global", true)
ok(findRow(blocksOf("pick"), 99) == nil, "Global Pick Up hides elite quests when elites are hidden")
QM.eliteQuestsShown = function() return true end
ok(findRow(blocksOf("pick"), 99) ~= nil, "Global Pick Up shows elite quests when elites are shown")
local panelSrc = readAll(REPO .. "/Questmeister/Panel.lua") or ""
ok(panelSrc:find("Questmeister.RefreshQuestLog()", 1, true) ~= nil,
    "changing the elite setting calls RefreshQuestLog so the Twinmap panel rebuilds")

NAV.TL.globalPicks = function()
    return nil, "Reading Questmeister's quest list. Global pickups fill in within a few seconds."
end
QM.Dungeons = nil
local unreadGlobal = blocksOf("pick")
local unreadList = findBlock(unreadGlobal, "list")
ok(unreadList and #unreadList.rows == 0
    and unreadList.empty == "Reading Questmeister's quest list. Global pickups fill in within a few seconds.",
    "Global Pick Up keeps the not-ready message instead of a partial zone list")
NAV.TL.globalPicks = nil
QM.eliteQuestsShown = nil
NAV.turnInStop = savedTurnIn

-- Travel-time suffix from TurnGroups, and the 13-zone / 12+Dungeons caps.
QM.TurnGroups = {
    build = function(entries)
        local byZone, order = {}, {}
        for _, e in ipairs(entries or {}) do
            local name = (e.row and e.row.zone) or "Unknown zone"
            local g = byZone[name]
            if not g then
                g = {
                    key = string.lower(name),
                    name = name,
                    here = name == "Elwynn Forest",
                    minutes = name == "Elwynn Forest" and 0 or 6,
                    rows = {},
                }
                byZone[name] = g
                order[#order + 1] = g
            end
            g.rows[#g.rows + 1] = e
        end
        table.sort(order, function(a, b)
            if a.here ~= b.here then return a.here end
            return a.name < b.name
        end)
        return order
    end,
}
NAV.stripState.items = {
    { qid = 18, title = "Brotherhood of Thieves", xp = 625 },
    { qid = 40, title = "Hillsbrad Turn In", xp = 100 },
}
NAV.byID[40] = { questID = 40, title = "Hillsbrad Turn In", zone = "Hillsbrad Foothills", isComplete = true }
NAV.turnInStop = function(qid)
    if qid == 40 then
        return { map = 1424, x = 0.50, y = 0.50, title = "hillsbrad" }
    end
    return { map = 1429, x = 0.481, y = 0.416, title = "turn-in " .. tostring(qid) }
end
turnDef.act("scope-global", true)
local travelHeads = headingTexts(blocksOf("turn"))
local sawHere, sawMins = false, false
for _, text in ipairs(travelHeads) do
    if text == "Elwynn Forest \194\183 here" then sawHere = true end
    if text == "Hillsbrad Foothills \194\183 ~6 min" then sawMins = true end
end
ok(sawHere, "Turn In headings use the here travel suffix")
ok(sawMins, "Turn In headings use the minute travel suffix")

local manyItems, manyBy = {}, {}
for i = 1, 16 do
    local qid = 5000 + i
    manyItems[i] = { qid = qid, title = "Ready " .. i, xp = 10 }
    manyBy[qid] = { questID = qid, title = "Ready " .. i, zone = "Zone " .. i, isComplete = true }
    NAV.byID[qid] = manyBy[qid]
end
NAV.stripState.items = manyItems
NAV.stripState.unknown = {}
NAV.stripState.inBest = {}
QM.readLiveQuestLog = function()
    local rows = {}
    for i = 1, 16 do
        rows[i] = NAV.byID[5000 + i]
    end
    return rows
end
NAV.turnInStop = function(qid)
    return { map = 1400 + (qid % 20), x = 0.4, y = 0.4, title = "turn " .. tostring(qid) }
end
local manyTurn = blocksOf("turn")
ok(#manyTurn <= 30, "Turn In stays within 30 blocks when many zones are ready")
ok(#headingTexts(manyTurn) <= 13, "Turn In caps zone sections at 13")
ok(#headingTexts(manyTurn) == 13, "Turn In shows 13 zone sections when more zones are ready")

local manyQuestGroups = {}
for i = 1, 16 do
    manyQuestGroups[i] = {
        zone = "Quest Zone " .. i,
        key = "qz" .. i,
        current = i == 1,
        recs = {},
        rows = {
            {
                questID = 6000 + i,
                title = "Active " .. i,
                zone = "Quest Zone " .. i,
                objectives = { { text = "Done: 0/1", have = 0, need = 1, finished = false, type = "monster" } },
            },
        },
    }
end
QM.prepareQuestLogGroups = function()
    return manyQuestGroups
end
QM.readLiveQuestLog = function()
    local rows = {}
    for i = 1, 16 do
        rows[i] = manyQuestGroups[i].rows[1]
    end
    return rows
end
QM.questReadyForTurnIn = function() return false end
local manyQuest = blocksOf("quest")
ok(#manyQuest <= 30, "Questing stays within 30 blocks when many zones are active")
ok(#headingTexts(manyQuest) == 13, "Questing caps zone sections at 13")

NAV.TL.globalPicks = function()
    local list = {}
    for i = 1, 16 do
        list[i] = {
            questID = 7000 + i,
            title = "Pick " .. i,
            zone = "Pick Zone " .. i,
            available = true,
            xp = 50,
            score = 20 - i,
        }
    end
    return list
end
QM.Dungeons = {
    collectForLane = function(lane)
        if lane ~= "pick" then return nil end
        return {
            qids = {},
            groups = { { pickRows = { { qid = 2041, name = "The Dead Fields", cost = 1, level = 10 } } } },
        }
    end,
}
local manyPick = blocksOf("pick")
local pickHeads = headingTexts(manyPick)
ok(#manyPick <= 30, "Global Pick Up stays within 30 blocks")
ok(#manyPick <= 29, "Global Pick Up uses at most 29 blocks")
ok(#pickHeads == 13, "Global Pick Up caps at 12 zones plus Dungeons")
ok(pickHeads[13] == "Dungeons", "Global Pick Up keeps Dungeons as the last section")
local zoneHeads = 0
for _, text in ipairs(pickHeads) do
    if text ~= "Dungeons" then
        zoneHeads = zoneHeads + 1
    end
end
ok(zoneHeads == 12, "Global Pick Up keeps the top 12 pickup zones")

QM.TurnGroups = nil
QM.prepareQuestLogGroups = function()
    return groups
end
QM.questReadyForTurnIn = function(row)
    return row and (row.isComplete or row.questID == 18)
end
NAV.TL.globalPicks = nil
QM.Dungeons = nil
turnDef.act("scope-global", false)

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
