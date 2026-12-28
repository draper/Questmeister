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
ok(toc:find("## Version: 0.3.5.1", 1, true) ~= nil, "toc version stays 0.3.5.1")
ok(toc:find("## IconTexture: Interface\\AddOns\\Questmeister\\qm-crest-64", 1, true) ~= nil,
    "toc IconTexture stays on the Questmeister crest")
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
ok(src:find('title = "Questmeister"', 1, true) ~= nil, "panel registration title is Questmeister")
ok(src:find('title = "Trip Guide"', 1, true) ~= nil, "guide registration title is Trip Guide")
ok(src:find('title = "Trip Pins"', 1, true) ~= nil, "trip marks registration title is Trip Pins")
ok(src:find('title = "Pickup Pins"', 1, true) ~= nil, "pickup marks registration title is Pickup Pins")
ok(src:find('title = "Questmeister trip"', 1, true) == nil, "old Questmeister trip registration title is gone")
ok(src:find('title = "Questmeister pickups"', 1, true) == nil, "old Questmeister pickups registration title is gone")
ok(src:find('local title = "Trip Guide"', 1, true) ~= nil, "buildGuide fallback title is Trip Guide")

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
            Has = function(name)
                if name == "pick" then
                    return mock.pick and true or false
                end
                return true
            end,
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

-- Single route: while the bridge is active, do not pin the current step.
local function pinOps(op)
    local n = 0
    for _, c in ipairs(pinCalls) do
        if c.op == op then
            n = n + 1
        end
    end
    return n
end
local function waypointOps(op)
    local n = 0
    for _, c in ipairs(waypointAdds) do
        if c.op == op then
            n = n + 1
        end
    end
    return n
end
ok(pinOps("set") == 0, "an active Twinmap bridge does not set the native map pin")
ok(waypointOps("add") == 0, "an active Twinmap bridge does not set a waypoint-addon pin")
B.syncPin()
ok(pinOps("set") == 0, "syncing the current step still leaves the native map pin unset")
ok(waypointOps("add") == 0, "syncing the current step still leaves the waypoint-addon pin unset")

-- A pin the player set is left alone.
pinCalls = {}
waypointAdds = {}
B.pinOwned = false
B.syncPin()
ok(pinOps("clear") == 0, "a player-set native map pin is not cleared")
ok(waypointOps("remove") == 0, "a player-set waypoint-addon pin is not cleared")

-- A pin we owned from before is cleared.
pinCalls = {}
waypointAdds = {}
B.pinOwned = true
B.pinKey = "owned"
B.addonUid = "wp1"
B.addonArrow = true
B.syncPin()
ok(pinOps("clear") >= 1, "a native map pin we owned from before is cleared")
ok(waypointOps("remove") >= 1 and waypointOps("cleararrow") >= 1,
    "a waypoint-addon pin we owned from before is cleared")
ok(B.pinOwned == false, "clearing an owned pin drops ownership")

NAV.trip.stops = {}
pinCalls = {}
B.syncPin()
ok(pinOps("set") == 0, "ending the trip still does not set the native map pin")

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
ok(pickMarks[1].key == "unknown:pick:783" or pickMarks[1].key == "pick:783", "pick marks keep a steady quest key")


-- Panel: v5 single Questmeister Twinmap panel.
NAV.trip.stops = {
    { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", qtitle = "A Threat Within", questID = 783, kind2 = "pick" },
    { map = 1429, x = 0.475, y = 0.352, title = "Kobold Camp Cleanup (objective 1)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "obj", objCls = "monster" },
    { map = 1429, x = 0.481, y = 0.416, title = "Kobold Camp Cleanup (turn-in)", qtitle = "Kobold Camp Cleanup", questID = 7, kind2 = "turn" },
}
NAV.trip.levelAt = 3
NAV.posOf = { [783] = 1, [7] = 2 }

ok(mock.panels["three-lanes"] ~= nil, "panel key is three-lanes")
ok(mock.panels["turn-in"] == nil, "the Turn In panel is gone")
ok(mock.panels["questing"] == nil, "the Questing panel is gone")
ok(mock.panels["pick-up"] == nil, "the Pick Up panel is gone")
ok(mock.guides.trip ~= nil and B.guide ~= nil, "me:Guide stays registered for the Twinmap HUD")

local pdef = mock.panels["three-lanes"] and mock.panels["three-lanes"].def
ok(pdef and pdef.title == "Questmeister", "panel title is Questmeister")
ok(pdef and type(pdef.build) == "function" and type(pdef.act) == "function", "Questmeister panel has build and act")

local tripMarksDef = mock.marks.trip and mock.marks.trip.def
local pickMarksDef = mock.marks.picks and mock.marks.picks.def
ok(gdef and gdef.title == "Trip Guide", "guide title is Trip Guide")
ok(tripMarksDef and tripMarksDef.title == "Trip Pins", "trip marks title is Trip Pins")
ok(pickMarksDef and pickMarksDef.title == "Pickup Pins", "pickup marks title is Pickup Pins")
local regTitles = {
    pdef and pdef.title,
    gdef and gdef.title,
    tripMarksDef and tripMarksDef.title,
    pickMarksDef and pickMarksDef.title,
}
local seenTitle = {}
local titlesUnique = true
for _, title in ipairs(regTitles) do
    if type(title) ~= "string" or seenTitle[title] then
        titlesUnique = false
    else
        seenTitle[title] = true
    end
end
ok(titlesUnique, "Twinmap registration titles Questmeister, Trip Guide, Trip Pins and Pickup Pins are unique")
ok(seenTitle["Questmeister"] and seenTitle["Trip Guide"] and seenTitle["Trip Pins"] and seenTitle["Pickup Pins"],
    "Twinmap registration titles are Questmeister, Trip Guide, Trip Pins and Pickup Pins")

local function blocksOf(kind)
    if kind == "quest" then
        pdef.act("lane-quest")
    elseif kind == "pick" then
        pdef.act("lane-pick")
    else
        pdef.act("lane-turn")
    end
    return pdef.build()
end

local function findList(blocks, pred)
    for _, block in ipairs(blocks or {}) do
        if block.type == "list" and pred(block) then
            return block
        end
    end
    return nil
end

local function listTitles(blocks)
    local out = {}
    for _, block in ipairs(blocks or {}) do
        if block.type == "list" and block.title then
            out[#out + 1] = block.title
        end
    end
    return out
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

local function checkboxBar(blocks)
    for _, block in ipairs(blocks or {}) do
        if block.type == "actions" then
            for _, item in ipairs(block.items or {}) do
                if item.key == "nearby-turnins" or item.key == "scope-global" then
                    return block
                end
            end
        end
    end
    return findBlock(blocks, "actions", 2)
end

local function nearbyItem(blocks)
    local bar = checkboxBar(blocks)
    for _, item in ipairs(bar and bar.items or {}) do
        if item.key == "nearby-turnins" then
            return item
        end
    end
    return nil
end

local function scopeItem(blocks)
    local bar = checkboxBar(blocks)
    for _, item in ipairs(bar and bar.items or {}) do
        if item.key == "scope-global" then
            return item
        end
    end
    return nil
end

local function assertLayout(blocks, lane, name)
    ok(blocks[1] and blocks[1].type == "heading" and blocks[1].text == "Next step · Dynamic route",
        name .. " starts with the Next step heading")
    ok(blocks[2] and blocks[2].type == "list" and blocks[2].key == "next-step",
        name .. " puts the Next step row under the heading")
    ok(blocks[3] and blocks[3].type == "actions" and blocks[3].items[1] and blocks[3].items[1].key == "go-next",
        name .. " puts Go under Next step")
    ok(blocks[4] and blocks[4].type == "stats", name .. " keeps the level-up stats under Next step")
    ok(blocks[5] and blocks[5].type == "progress", name .. " puts progress under the stats")
    ok(blocks[6] and blocks[6].type == "actions", name .. " puts lane buttons under progress")
    ok(blocks[7] and blocks[7].type == "text" and blocks[7].tone == "accent"
        and type(blocks[7].text) == "string" and blocks[7].text:find("^Showing ", 1) == 1,
        name .. " puts the showing line under the lane buttons")
    ok(blocks[8] and blocks[8].type == "actions", name .. " puts checkboxes under the showing line")
    local lanes = blocks[6] and blocks[6].items or {}
    ok(lanes[1] and lanes[1].key == "lane-pick" and lanes[2] and lanes[2].key == "lane-quest"
        and lanes[3] and lanes[3].key == "lane-turn",
        name .. " orders lane buttons Pick Up, Questing, Turn In")
    local pickLabel = lane == "pick" and "[ Pick Up ]" or "Pick Up"
    local questLabel = lane == "quest" and "[ Questing ]" or "Questing"
    local turnLabel = lane == "turn" and "[ Turn In ]" or "Turn In"
    ok(lanes[1] and lanes[1].label == pickLabel and lanes[2] and lanes[2].label == questLabel
        and lanes[3] and lanes[3].label == turnLabel,
        name .. " marks the active lane with bracket markers")
    local laneTitle = lane == "pick" and "Pick Up" or lane == "quest" and "Questing" or "Turn In"
    ok(blocks[7].text:find("Showing " .. laneTitle .. " \194\183 ", 1, true) == 1,
        name .. " names the active lane on the showing line")
    ok(scopeItem(blocks) and scopeItem(blocks).check == true and scopeItem(blocks).label == "All zones",
        name .. " has the All zones checkbox")
    ok(nearbyItem(blocks) and nearbyItem(blocks).check == true and nearbyItem(blocks).label == "Nearby turn-ins",
        name .. " has the Nearby turn-ins checkbox")
    for _, block in ipairs(blocks) do
        if block.type == "list" and block.key ~= "next-step" then
            ok(type(block.key) == "string" and #block.key <= 40, name .. " list keys stay within 40 characters")
            ok(type(block.key) == "string" and (block.key:sub(1, 2) == "z-" or block.key:find("empty", 1, true)),
                name .. " zone lists use the z- prefix")
            if block.rows and #block.rows > 0 then
                ok(type(block.title) == "string" and block.title ~= "", name .. " zone lists use a foldable title")
            end
            for _, row in ipairs(block.rows or {}) do
                ok(row.tone ~= "bad", name .. " rows never use the bad tone")
            end
        end
        if block.type == "heading" then
            ok(block.text ~= "Turn In" and block.text ~= "Questing" and block.text ~= "Pick Up",
                name .. " does not build collapsible lane headings")
        end
        if block.type == "actions" then
            for _, item in ipairs(block.items or {}) do
                ok(item.key ~= "route_nearest_turnin", name .. " has no leftover v2 action keys")
            end
        end
        ok(block.type ~= "text" or block.text == "Nothing ready nearby"
            or (type(block.text) == "string" and block.text:find("^Showing ", 1) == 1),
            name .. " sends no spacer text block")
    end
    ok(#blocks <= 30, name .. " stays within the 30-block ceiling")
end

GetRealZoneText = function() return "Elwynn Forest" end
QUESTMEISTER_DB = {}
B.loadChoices()
B.nearbyTurnIns = false
B.global = false

local turnBlocks = blocksOf("turn")
assertLayout(turnBlocks, "turn", "Turn In")
local statsBlock = findBlock(turnBlocks, "stats")
local progressBlock = findBlock(turnBlocks, "progress")
local labels = {}
for _, item in ipairs(statsBlock and statsBlock.items or {}) do
    labels[item.label] = item
end
ok(labels.Level and labels.XP and labels["Ready XP"] and labels.Trip, "stats are Level, XP, Ready XP and Trip")
ok(labels.Trip.value == "Stop 1 of 3" and labels.Trip.tone == "accent", "Trip stat names the active stop")
ok(labels["Ready XP"] and labels["Ready XP"].value == "+400" and labels["Ready XP"].note == "1 checked",
    "Ready XP shows the checked total")
ok(labels.XP and labels.XP.note and labels.XP.note:find("%", 1, true), "XP carries a percent note")
ok(progressBlock and progressBlock.what == "To level 6", "progress asks for the next level")
ok(progressBlock and progressBlock.progress and progressBlock.progress[1] == 1200 and progressBlock.progress[2] == 2800,
    "progress uses current and max XP")

local sawTurnZone = false
for _, title in ipairs(listTitles(turnBlocks)) do
    if title == "Elwynn Forest" then
        sawTurnZone = true
    end
end
ok(sawTurnZone, "Zone Turn In shows the current zone as a foldable list title")
ok(turnBlocks[2].rows[1] and turnBlocks[2].rows[1].tone == "accent",
    "the Next step row uses the accent tone")
local turnList
for _, block in ipairs(turnBlocks) do
    if block.type == "list" and block.key and block.key:find("z-turn-", 1, true) == 1 then
        turnList = block
        break
    end
end
ok(turnList ~= nil, "Turn In lists use the z-turn- key prefix")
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
ok(pickRow.what and (pickRow.what.text == "A Threat Within" or pickRow.what.text == "\226\152\133 A Threat Within"),
    "Pick Up what includes the quest title")

local unknownOk, unknownWhy = pdef.act("lane-other")
ok(unknownOk == false and unknownWhy == "Unknown button", "an unknown button is rejected")

-- Lane buttons switch the active lane and refresh the single panel.
pdef.act("lane-turn")
mock.changed = {}
pdef.act("lane-pick")
ok(B.lane == "pick" and QUESTMEISTER_DB.twinmapLane == "pick", "Pick Up is stored as the active lane")
local pickLaneBlocks = pdef.build()
ok(pickLaneBlocks[6].items[1].label == "[ Pick Up ]", "the active Pick Up button is marked")
ok(findRow(pickLaneBlocks, 783) ~= nil, "switching to Pick Up shows pickup rows")
ok(findRow(pickLaneBlocks, 18) == nil, "switching to Pick Up hides Turn In rows")
local changedPanel = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" and c.key == "three-lanes" then
        changedPanel = true
    end
end
ok(changedPanel, "switching lanes refreshes the Questmeister panel")
pdef.act("lane-quest")
ok(B.lane == "quest" and findRow(pdef.build(), 7) ~= nil, "Questing shows in-progress quest rows")
pdef.act("lane-turn")
ok(B.lane == "turn" and findRow(pdef.build(), 18) ~= nil, "Turn In shows ready turn-in rows")
pdef.act("lane-turn")
ok(B.lane == "turn", "clicking the active lane is a no-op")

-- All zones checkbox.
mock.changed = {}
pdef.act("scope-global", true)
ok(B.global == true and B.scope == "global" and QUESTMEISTER_DB.twinmapScope == "global",
    "All zones is stored as the shared global scope")
changedPanel = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" and c.key == "three-lanes" then
        changedPanel = true
    end
end
ok(changedPanel, "toggling All zones refreshes the Questmeister panel")
ok(scopeItem(pdef.build()) and scopeItem(pdef.build()).on == true, "the All zones checkbox reads on")
pdef.act("scope-global", false)
ok(B.global == false and B.scope == "zone" and scopeItem(pdef.build()) and scopeItem(pdef.build()).on == false,
    "turning All zones off returns to Zone scope")
QUESTMEISTER_DB.twinmapLane = "nope"
QUESTMEISTER_DB.twinmapScope = "nope"
QUESTMEISTER_DB.twinmapNearby = "nope"
B.loadChoices()
ok(B.lane == "turn" and B.global == false and B.scope == "zone" and B.nearbyTurnIns == false,
    "stored choices are validated and default to Turn In and Zone")
pdef.act("scope-global", false)

-- Saved settings round-trip for lane, scope and nearby turn-ins.
pdef.act("lane-quest")
pdef.act("scope-global", true)
QUESTMEISTER_DB.twinmapNearby = false
B.loadChoices()
ok(QUESTMEISTER_DB.twinmapLane == "quest" and QUESTMEISTER_DB.twinmapScope == "global",
    "lane and scope are written to QUESTMEISTER_DB")
B.lane, B.global, B.scope, B.nearbyTurnIns = nil, nil, nil, nil
B.loadChoices()
ok(B.lane == "quest" and B.global == true and B.scope == "global" and B.nearbyTurnIns == false,
    "lane and scope survive a loadChoices round-trip")
pdef.act("lane-turn")
pdef.act("scope-global", false)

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
local routed, routeWhy = pdef.act("nearby-turnins", true)
ok(routed ~= false and routeWhy == nil, "turning Nearby turn-ins on returns cleanly")
ok(B.nearbyTurnIns == true, "Nearby turn-ins stays on after a successful route")
ok(QUESTMEISTER_DB.twinmapNearby == true, "Nearby turn-ins is stored in QUESTMEISTER_DB")
ok(NAV.sel[23] and NAV.anchorQid == 23, "Nearby turn-ins makes the closest current-zone turn-in the active route")
ok(NAV.G.st and NAV.G.st.qid == 23, "Nearby turn-ins updates Questmeister's guide state")
ok(nearbyItem(pdef.build()) and nearbyItem(pdef.build()).on == true, "the Nearby turn-ins checkbox reads on")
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
ok(panelAfterRoute and panelsAfterRoute["three-lanes"], "Nearby turn-ins refreshes the Questmeister panel")
ok(marksAfterRoute, "Nearby turn-ins refreshes Twinmap marks")
ok(guideAfterRoute, "Nearby turn-ins updates me:Guide immediately")
ok(mock.guides.trip ~= nil and B.guide ~= nil, "me:Guide stays registered when Nearby turn-ins is toggled")
local routedGuide = mock.guides.trip.def.guide()
ok(routedGuide and routedGuide.steps[1] and routedGuide.steps[1].lines[1].quest == 23,
    "Nearby turn-ins rebuilds the Twinmap guide for the chosen turn-in")
ok(routedGuide.steps[1].lines[1].kind == "turnin", "the routed turn-in uses the turnin guide sign")
local pinAfterRoute = false
for i = pinBeforeNearest + 1, #pinCalls do
    if pinCalls[i].op == "set" then
        pinAfterRoute = true
    end
end
ok(not pinAfterRoute, "Nearby turn-ins does not place the native map pin on the chosen turn-in")

local turnedOff = pdef.act("nearby-turnins", false)
ok(turnedOff ~= false and B.nearbyTurnIns == false, "turning Nearby turn-ins off restores normal trip mode")
ok(QUESTMEISTER_DB.twinmapNearby == false, "turning Nearby turn-ins off is stored")
ok(NAV.sel[783] and NAV.sel[23] == nil, "turning Nearby turn-ins off restores the previous selection")
ok(nearbyItem(pdef.build()) and nearbyItem(pdef.build()).on == false, "the Nearby turn-ins checkbox reads off")

-- Nearby turn-ins survives a saved-settings reload.
pdef.act("nearby-turnins", true)
ok(QUESTMEISTER_DB.twinmapNearby == true, "Nearby turn-ins is saved before a simulated reload")
B.nearbyTurnIns = nil
B.loadChoices()
ok(B.nearbyTurnIns == true and nearbyItem(pdef.build()) and nearbyItem(pdef.build()).on == true,
    "Nearby turn-ins stays on after loadChoices")
pdef.act("nearby-turnins", false)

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
local staleOk, staleWhy = pdef.act("nearby-turnins", true)
ok(staleOk ~= false and staleWhy == nil,
    "a stale ready strip does not fail the Nearby turn-ins click")
ok(B.nearbyTurnIns == true, "Nearby turn-ins stays on when nothing ready is nearby")
ok(QUESTMEISTER_DB.twinmapNearby == true, "Nearby turn-ins stays saved when nothing ready is nearby")
ok(NAV.sel[18] == nil and NAV.sel[23] == nil, "a stale ready strip leaves the trip unchanged")
local staleNote = false
for _, block in ipairs(pdef.build()) do
    if block.type == "text" and block.text == "Nothing ready nearby" then
        staleNote = true
    end
end
ok(staleNote, "the panel notes Nothing ready nearby when the ready strip is stale")
pdef.act("nearby-turnins", false)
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
local noLocOk, noLocWhy = pdef.act("nearby-turnins", true)
ok(noLocOk ~= false and noLocWhy == nil,
    "a ready turn-in with no location does not fail the Nearby turn-ins click")
ok(B.nearbyTurnIns == true, "Nearby turn-ins stays on when the ready turn-in has no location")
pdef.act("nearby-turnins", false)

NAV.stripState.items = {}
NAV.stripState.unknown = {}
QM.readLiveQuestLog = function()
    return {}
end
local emptyOk, emptyWhy = pdef.act("nearby-turnins", true)
ok(emptyOk ~= false and emptyWhy == nil,
    "no ready turn-in does not fail the Nearby turn-ins click")
ok(B.nearbyTurnIns == true and nearbyItem(pdef.build()) and nearbyItem(pdef.build()).on == true,
    "Nearby turn-ins stays on when nothing is ready")
local emptyNote = false
for _, block in ipairs(pdef.build()) do
    if block.type == "text" and block.text == "Nothing ready nearby" then
        emptyNote = true
    end
end
ok(emptyNote, "the panel notes Nothing ready nearby when nothing is ready")
pdef.act("nearby-turnins", false)

-- A /reload keeps Nearby turn-ins on and routes the nearby turn-in again.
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
NAV.playerPos = function()
    return { map = 1429, x = 0.42, y = 0.65 }
end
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
QM.readLiveQuestLog = function()
    return {
        NAV.byID[18],
        NAV.byID[21],
        NAV.byID[22],
        NAV.byID[23],
    }
end
pdef.act("nearby-turnins", true)
ok(NAV.anchorQid == 23, "Nearby turn-ins is routing before the simulated reload")
NAV.sel = {}
NAV.seq = 0
NAV.anchorQid = nil
NAV.trip.stops = {}
NAV.G.st = nil
B.nearbySaved = nil
B.nearbySession = nil
B.nearbyTurnIns = nil
QUESTMEISTER_DB.twinmapNearby = true
pdef.build()
ok(B.nearbyTurnIns == true and nearbyItem(pdef.build()) and nearbyItem(pdef.build()).on == true,
    "Nearby turn-ins stays on after a reload")
ok(NAV.anchorQid == 23 and NAV.sel[23] ~= nil,
    "a saved Nearby turn-ins mode routes the nearby turn-in again after a reload")
pdef.act("nearby-turnins", false)
ok(B.nearbyTurnIns == false and NAV.sel[23] == nil,
    "turning Nearby turn-ins off after a reload restores the trip from before that mode")

NAV.sel = {}
NAV.seq = 0
NAV.anchorQid = nil
NAV.trip.stops = {}
NAV.G.st = nil
B.nearbySaved = nil
B.nearbySession = nil
B.nearbyTurnIns = nil
QUESTMEISTER_DB.twinmapNearby = true
QM.readLiveQuestLog = function()
    return {}
end
pdef.build()
ok(B.nearbySession ~= true and NAV.sel[23] == nil,
    "Nearby turn-ins waits when the quest log is still empty after a reload")
QM.readLiveQuestLog = function()
    return {
        NAV.byID[18],
        NAV.byID[21],
        NAV.byID[22],
        NAV.byID[23],
    }
end
pdef.build()
ok(NAV.anchorQid == 23 and NAV.sel[23] ~= nil,
    "Nearby turn-ins routes once the quest log is ready")
pdef.act("nearby-turnins", false)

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
B.nearbySession = true
if type(QUESTMEISTER_DB) == "table" then
    QUESTMEISTER_DB.twinmapNearby = false
end
B.loadChoices()

mock.changed = {}
Questmeister.RefreshQuestLog()
local refreshed = {}
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        refreshed[c.key] = true
    end
end
ok(refreshed["three-lanes"], "RefreshQuestLog refreshes the Questmeister panel")

mock.changed = {}
NAV.G.refresh()
local panelOnMove = false
for _, c in ipairs(mock.changed) do
    if c.kind == "panels" then
        panelOnMove = true
    end
end
ok(not panelOnMove, "guide refresh does not rebuild the Quest Listing panel")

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
ok(hiddenRefresh, "a quest update refreshes the Twinmap panel even when Twinmap reports it hidden")
ok(hiddenMarks, "pickup marks still refresh while the Quest Listing panel is hidden")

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
ok(shownRefresh["three-lanes"],
    "quest, zone and XP events refresh the shown Twinmap panel while Questmeister UI is closed")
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
pdef.act("scope-global", false)
local zoneQuest = blocksOf("quest")
ok(findRow(zoneQuest, 2040) ~= nil, "Zones Questing lists dungeon quests, the same as the in-game lane")
pdef.act("scope-global", true)
local dungeonQuestBlocks = blocksOf("quest")
local dungeonQuest = findRow(dungeonQuestBlocks, 2040)
ok(dungeonQuest and dungeonQuest.what and dungeonQuest.what.text == "Underground Assault",
    "Questing lists dungeon quests under Dungeons")
ok(dungeonQuest and dungeonQuest.progress and dungeonQuest.progress[1] == 0 and dungeonQuest.progress[2] == 1,
    "dungeon Questing rows keep live objective progress")
local sawDungeonHead = false
for _, title in ipairs(listTitles(dungeonQuestBlocks)) do
    if title == "Dungeons" then
        sawDungeonHead = true
    end
end
ok(sawDungeonHead, "Questing uses a Dungeons list title")

pdef.act("scope-global", false)
local zonePick = blocksOf("pick")
ok(findRow(zonePick, 2041) ~= nil, "Zones Pick Up lists dungeon pickups, the same as the in-game lane")
pdef.act("scope-global", true)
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
pdef.act("scope-global", false)
local zoneTurn = blocksOf("turn")
ok(findRow(zoneTurn, 22) ~= nil, "Zones Turn In lists every ready turn-in zone, the same as the in-game lane")
pdef.act("scope-global", true)
local globalTurn = blocksOf("turn")
local westfallTurn = findRow(globalTurn, 22)
ok(westfallTurn ~= nil, "Global Turn In includes every turn-in zone")
ok(westfallTurn and westfallTurn.value == nil, "unknown turn-in XP is omitted")
ok(westfallTurn and westfallTurn.tone == "dim" and westfallTurn.note == "No location",
    "a turn-in with no location is dim and says No location")
local globalTurnTitles = listTitles(globalTurn)
ok(globalTurnTitles[1] == "Elwynn Forest", "Global Turn In lists the current zone first")
ok(#globalTurnTitles >= 2, "Global Turn In emits a foldable list for each zone")

pdef.act("scope-global", false)
ok(findRow(blocksOf("quest"), 12) ~= nil, "Zones Questing lists quests from every zone, the same as the in-game lane")
pdef.act("scope-global", true)
ok(findRow(blocksOf("quest"), 12) ~= nil, "Global Questing includes other zones")

pdef.act("scope-global", false)
ok(findRow(blocksOf("pick"), 36) ~= nil, "Zones Pick Up lists pickups from every zone, the same as the in-game Zones tab")
groups[1].recs[1].xp = nil
local unknownPick = findRow(blocksOf("pick"), 784)
ok(unknownPick and unknownPick.value == nil, "unknown pickup XP is omitted")
groups[1].recs[1].xp = 170
groups[1].recs = {}
if groups[2] then
    groups[2].recs = {}
end
local savedDungeons = QM.Dungeons
QM.Dungeons = nil
local emptyZone = blocksOf("pick")
local emptyList = findList(emptyZone, function(block)
    return block.key == "z-pick-empty"
end)
ok(emptyList and #emptyList.rows == 0
    and emptyList.empty == "No pickups available.",
    "an empty Zones Pick Up lane says no pickups are available")
ok(emptyList and emptyList.title == nil, "an empty zone lane stays an untitled empty list")
QM.Dungeons = savedDungeons
GetRealZoneText = function() return "" end
QM.prepareQuestLogGroups = function()
    return { { zone = "", key = "", current = true, recs = {}, rows = {} } }
end
NAV.stripState.items = {}
NAV.stripState.unknown = {}
QM.Dungeons = nil
QM.Attune = nil
QM.readLiveQuestLog = function() return {} end
local emptyUnknown = findList(blocksOf("turn"), function(block)
    return block.key == "z-turn-empty" or block.key == "z-quest-empty" or block.key == "z-pick-empty"
end)
ok(emptyUnknown and emptyUnknown.empty == "Nothing ready to turn in.",
    "an empty Zones Turn In lane uses the ready-turn-in copy")
pdef.act("scope-global", true)
ok(findList(blocksOf("turn"), function(block) return block.key == "z-turn-empty" end).empty == "Nothing ready to turn in.",
    "an empty Global Turn In lane uses the ready-turn-in copy")
ok(findList(blocksOf("quest"), function(block) return block.key == "z-quest-empty" end).empty == "No active quests.",
    "an empty Global Questing lane uses the active-quest copy")
ok(findList(blocksOf("pick"), function(block) return block.key == "z-pick-empty" end).empty == "No pickups available.",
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
groups[2].recs = {
    {
        questID = 36,
        title = "Westfall Stew",
        zone = "Westfall",
        available = true,
        xp = 210,
        score = 9,
        giver = { map = 1436, uiMapId = 1436, x = 50.0, y = 40.0 },
    },
}
pdef.act("scope-global", true)
ok(findRow(blocksOf("pick"), 36) ~= nil, "Global Pick Up includes other zones")

QM.Dungeons = {
    collectForLane = function()
        return nil
    end,
}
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
for _, block in ipairs(cappedDungeon) do
    if block.type == "list" and block.title == "Dungeons" then
        for _, row in ipairs(block.rows or {}) do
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
pdef.act("scope-global", false)
ok(findRow(blocksOf("pick"), 3006) ~= nil, "Zones Pick Up lists dungeon pickups on a micro map, the same as the in-game lane")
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
pdef.act("scope-global", true)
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
local unreadList = findList(unreadGlobal, function(block)
    return block.key == "z-pick-empty"
end)
ok(unreadList and #unreadList.rows == 0
    and unreadList.empty == "Reading Questmeister's quest list. Global pickups fill in within a few seconds.",
    "Global Pick Up keeps the not-ready message instead of a partial zone list")
NAV.TL.globalPicks = nil
QM.eliteQuestsShown = nil
NAV.turnInStop = savedTurnIn

-- Zone headings and the 13-zone / 12+Dungeons caps.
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
pdef.act("scope-global", true)
local travelTitles = listTitles(blocksOf("turn"))
local sawElwynn, sawHillsbrad = false, false
for _, text in ipairs(travelTitles) do
    if text == "Elwynn Forest" then sawElwynn = true end
    if text == "Hillsbrad Foothills" then sawHillsbrad = true end
end
ok(sawElwynn, "Turn In list titles use the zone name")
ok(sawHillsbrad, "Turn In list titles name every listed zone")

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
local manyTurnZones = 0
for _, block in ipairs(manyTurn) do
    if block.type == "list" and block.key and block.key:find("z-turn-", 1, true) == 1 then
        manyTurnZones = manyTurnZones + 1
    end
end
ok(manyTurnZones <= 22, "Turn In caps zone sections at 22")
ok(manyTurnZones < 16, "Turn In folds later zones into More zones once spacers fill the panel")
local turnMore = false
for _, block in ipairs(manyTurn) do
    if block.key == "z-turn-more" then turnMore = true end
end
ok(turnMore, "Turn In adds More zones when 16 zones do not fit with spacers")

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
local manyQuestZones = 0
for _, block in ipairs(manyQuest) do
    if block.type == "list" and block.key and block.key:find("z-quest-", 1, true) == 1 then
        manyQuestZones = manyQuestZones + 1
    end
end
ok(manyQuestZones < 16, "Questing folds later zones into More zones once spacers fill the panel")
local questMore = false
for _, block in ipairs(manyQuest) do
    if block.key == "z-quest-more" then questMore = true end
end
ok(questMore, "Questing adds More zones when 16 zones do not fit with spacers")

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
ok(#manyPick <= 30, "Global Pick Up stays within 30 blocks")
local pickZoneLists, sawDungeonTitle = 0, false
for _, block in ipairs(manyPick) do
    if block.type == "list" and block.key and block.key:find("z-pick-", 1, true) == 1 then
        pickZoneLists = pickZoneLists + 1
        if block.title == "Dungeons" then
            sawDungeonTitle = true
        end
    end
end
ok(pickZoneLists <= 22, "Global Pick Up caps zone sections at 22")
ok(pickZoneLists >= 1, "Global Pick Up still lists pickup zones")
ok(sawDungeonTitle or pickZoneLists >= 1, "Global Pick Up keeps Dungeons as its own list or inside More zones")

QM.TurnGroups = nil
QM.prepareQuestLogGroups = function()
    return groups
end
QM.questReadyForTurnIn = function(row)
    return row and (row.isComplete or row.questID == 18)
end
NAV.TL.globalPicks = nil
QM.Dungeons = nil
pdef.act("scope-global", false)

-- Single-column quest list: spacers, More zones, nearest-first order.
do
    local function listed(block)
        return block and (block.type == "list" or block.type == "table")
    end

    local function zoneLists(blocks)
        local lists = {}
        for _, block in ipairs(blocks) do
            if block.type == "list" and block.key and block.key ~= "next-step" then
                lists[#lists + 1] = block
            end
        end
        return lists
    end

    local function checkPanel(blocks, label, expectMore)
        ok(#blocks <= 30, label .. " stays within 30 blocks")
        local consecutive = false
        for i = 2, #blocks do
            if listed(blocks[i]) and listed(blocks[i - 1]) then
                consecutive = true
            end
        end
        ok(not consecutive, label .. " never puts two lists or tables next to each other")
        local keys, badKey = {}, false
        for _, block in ipairs(blocks) do
            if block.key ~= nil then
                local k = tostring(block.key)
                if keys[k] or #k > 40 or k == "" then
                    badKey = true
                end
                keys[k] = true
            end
        end
        ok(not badKey, label .. " keeps block keys unique and within 40 characters")
        local more = nil
        local rowDup = false
        for _, block in ipairs(zoneLists(blocks)) do
            if block.title == "More zones" then
                more = block
            end
            local rowKeys = {}
            for _, row in ipairs(block.rows or {}) do
                if row.key ~= nil then
                    if rowKeys[tostring(row.key)] then
                        rowDup = true
                    end
                    rowKeys[tostring(row.key)] = true
                end
            end
        end
        ok(not rowDup, label .. " keeps row keys unique inside each list")
        if expectMore then
            ok(more ~= nil, label .. " adds More zones when zones overflow")
        else
            ok(more == nil, label .. " shows no More zones when every zone fits")
        end
        if more then
            local labels = {}
            for _, row in ipairs(more.rows or {}) do
                ok(type(row.group) == "string" and #row.group <= 60, label .. " More zones group stays within 60 characters")
                if row.group then
                    labels[row.group] = true
                end
            end
            ok(next(labels) ~= nil, label .. " More zones labels its rows by zone")
        end
        return more
    end

    local function rowIds(blocks)
        local ids = {}
        for _, block in ipairs(zoneLists(blocks)) do
            for _, row in ipairs(block.rows or {}) do
                local qid = row.what and row.what.quest or row.key
                ids[tostring(qid)] = true
            end
        end
        return ids
    end

    local function titles(blocks)
        local out = {}
        for _, block in ipairs(zoneLists(blocks)) do
            out[#out + 1] = tostring(block.title)
        end
        return out
    end

    local savedGroups = QM.prepareQuestLogGroups
    local savedReady = QM.questReadyForTurnIn
    local savedRead = QM.readLiveQuestLog
    local savedGM = QM.GuideMe
    local savedMinutes = NAV.minutes
    local savedTurnStop = NAV.turnInStop
    local savedObjStop = NAV.objectiveStop
    local savedGlobalPicks = NAV.TL.globalPicks
    local savedDungeons = QM.Dungeons
    local savedNearby = B.nearbyTurnIns
    local savedNearest = B.nearestTurnIn
    local savedZoneText = GetZoneText

    local function questGroups(n, currentIndex)
        local gs = {}
        for i = 1, n do
            gs[i] = {
                zone = "Quest Zone " .. i,
                key = "qz" .. i,
                current = i == currentIndex,
                recs = {},
                rows = {
                    {
                        questID = 9000 + i,
                        title = "Active " .. i,
                        zone = "Quest Zone " .. i,
                        objectives = { { text = "Done: 0/1", have = 0, need = 1, finished = false, type = "monster" } },
                    },
                },
            }
        end
        return gs
    end

    local function setTurnZones(n)
        local items = {}
        for i = 1, n do
            local qid = 9100 + i
            items[i] = { qid = qid, title = "Ready " .. i, xp = 10 }
            NAV.byID[qid] = { questID = qid, title = "Ready " .. i, zone = "Turn Zone " .. i, isComplete = true }
        end
        NAV.stripState.items = items
        NAV.stripState.unknown = {}
        NAV.stripState.inBest = {}
        QM.readLiveQuestLog = function()
            local rows = {}
            for i = 1, n do
                rows[i] = NAV.byID[9100 + i]
            end
            return rows
        end
        NAV.turnInStop = function(qid)
            return { map = 1429, x = 0.40 + (qid % 17) * 0.01, y = 0.40, title = "turn " .. tostring(qid) }
        end
    end

    local function setPickZones(n)
        NAV.TL.globalPicks = function()
            local list = {}
            for i = 1, n do
                list[i] = {
                    questID = 9200 + i,
                    title = "Pick " .. i,
                    zone = "Pick Zone " .. i,
                    available = true,
                    xp = 50,
                    score = 40 - i,
                    giver = { map = 1429, x = 40 + i, y = 40 },
                }
            end
            return list
        end
        QM.Dungeons = nil
    end

    GetZoneText = function() return "Quest Zone 1" end

    local cases = {
        { lane = "quest", few = 3, many = 16 },
        { lane = "turn", few = 3, many = 16 },
        { lane = "pick", few = 3, many = 12 },
    }

    for _, guide in ipairs({ false, true }) do
        for _, nearby in ipairs({ false, true }) do
            if guide then
                QM.GuideMe = { STYLE = { buttonLabel = "Guide me" }, count = function() return 0 end }
            else
                QM.GuideMe = nil
            end
            B.nearbyTurnIns = nearby
            if nearby then
                B.nearestTurnIn = function() return nil end
            else
                B.nearestTurnIn = savedNearest
            end
            for _, case in ipairs(cases) do
                local tag = case.lane .. (guide and " guide" or " no-guide") .. (nearby and " nearby" or " no-nearby")
                if case.lane == "quest" then
                    QM.prepareQuestLogGroups = function() return questGroups(case.few, 1) end
                    QM.questReadyForTurnIn = function() return false end
                    QM.readLiveQuestLog = function()
                        local rows = {}
                        for i = 1, case.few do
                            rows[i] = { questID = 9000 + i, title = "Active " .. i, zone = "Quest Zone " .. i }
                        end
                        return rows
                    end
                elseif case.lane == "turn" then
                    setTurnZones(case.few)
                else
                    setPickZones(case.few)
                    pdef.act("scope-global", true)
                end
                local fewBlocks = blocksOf(case.lane)
                checkPanel(fewBlocks, tag .. " few", false)
                local ids = rowIds(fewBlocks)
                local missing = false
                local base = case.lane == "quest" and 9000 or case.lane == "turn" and 9100 or 9200
                for i = 1, case.few do
                    if not ids[tostring(base + i)] then missing = true end
                end
                ok(not missing, tag .. " few keeps every zone's rows")

                if case.lane == "quest" then
                    QM.prepareQuestLogGroups = function() return questGroups(case.many, 1) end
                    QM.readLiveQuestLog = function()
                        local rows = {}
                        for i = 1, case.many do
                            rows[i] = { questID = 9000 + i, title = "Active " .. i, zone = "Quest Zone " .. i }
                        end
                        return rows
                    end
                elseif case.lane == "turn" then
                    setTurnZones(case.many)
                else
                    setPickZones(case.many)
                end
                local manyBlocks = blocksOf(case.lane)
                local more = checkPanel(manyBlocks, tag .. " many", true)
                ids = rowIds(manyBlocks)
                missing = false
                for i = 1, case.many do
                    if not ids[tostring(base + i)] then missing = true end
                end
                ok(not missing, tag .. " many keeps every zone's rows, including More zones")
                if more then
                    ok(more.key == "z-" .. case.lane .. "-more", tag .. " More zones uses the stable lane key")
                end
            end
        end
    end

    QM.GuideMe = nil
    B.nearbyTurnIns = false
    B.nearestTurnIn = savedNearest
    GetZoneText = function() return "Quest Zone 2" end
    QM.prepareQuestLogGroups = function() return questGroups(4, 2) end
    QM.questReadyForTurnIn = function() return false end
    QM.readLiveQuestLog = function()
        return {
            { questID = 9001, title = "Active 1", zone = "Quest Zone 1" },
            { questID = 9002, title = "Active 2", zone = "Quest Zone 2" },
            { questID = 9003, title = "Active 3", zone = "Quest Zone 3" },
            { questID = 9004, title = "Active 4", zone = "Quest Zone 4" },
        }
    end
    NAV.objectiveStop = function(row)
        local qid = row and row.questID
        if qid == 9004 then
            return nil
        end
        local x = ({ [9001] = 0.80, [9002] = 0.50, [9003] = 0.55 })[qid] or 0.5
        return { map = 1429, x = x, y = 0.50, title = row.title }
    end
    NAV.minutes = function(_, stop)
        if not stop or stop.x == nil then
            return nil
        end
        return math.abs((stop.x or 0) - 0.50) * 100
    end
    local ordered = titles(blocksOf("quest"))
    local joined = table.concat(ordered, " | ")
    ok(ordered[1] and ordered[1]:lower():find("quest zone 2", 1, true),
        "Questing keeps the current zone first (" .. joined .. ")")
    local i3 = joined:lower():find("quest zone 3", 1, true)
    local i1 = joined:lower():find("quest zone 1", 1, true)
    local i4 = joined:lower():find("quest zone 4", 1, true)
    ok(i3 and i1 and i3 < i1, "Questing orders other zones nearest first (" .. joined .. ")")
    ok(i4 and i1 and i1 < i4, "Questing puts a zone with unknown travel cost last (" .. joined .. ")")

    QM.prepareQuestLogGroups = savedGroups
    QM.questReadyForTurnIn = savedReady
    QM.readLiveQuestLog = savedRead
    QM.GuideMe = savedGM
    NAV.minutes = savedMinutes
    NAV.turnInStop = savedTurnStop
    NAV.objectiveStop = savedObjStop
    NAV.TL.globalPicks = savedGlobalPicks
    QM.Dungeons = savedDungeons
    B.nearbyTurnIns = savedNearby
    B.nearestTurnIn = savedNearest
    GetZoneText = savedZoneText
    pdef.act("scope-global", false)
end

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

local pickCap = B.enforceCaps({
    { type = "actions", pick = true, items = { { key = "scope-zone", label = "Zone", on = true } } },
})
ok(pickCap[1] and pickCap[1].pick == true, "enforceCaps keeps pick on a joined actions block")

-- Fallback rendering stays on the current plain buttons when pick is missing.
mock.pick = false
pdef.act("lane-turn")
pdef.act("scope-global", false)
local fallbackBlocks = pdef.build()
ok(scopeItem(fallbackBlocks) and scopeItem(fallbackBlocks).check == true
    and scopeItem(fallbackBlocks).label == "All zones",
    "fallback scope stays the All zones checkbox")

-- Pick rendering: joined lane buttons with the current choice lit.
mock.pick = true
pdef.act("lane-quest")
local pickBlocks = pdef.build()
local lanePick = pickBlocks[6]
ok(lanePick and lanePick.type == "actions" and lanePick.pick == true, "lane choice is a joined pick block")
ok(lanePick.items[1].key == "lane-pick" and lanePick.items[1].label == "Pick Up"
    and lanePick.items[2].key == "lane-quest" and lanePick.items[2].label == "Questing"
    and lanePick.items[3].key == "lane-turn" and lanePick.items[3].label == "Turn In",
    "pick lane labels stay short")
ok(lanePick.items[2].on == true and not lanePick.items[1].on and not lanePick.items[3].on,
    "the current lane is lit")
ok(lanePick.items[1].label == "Pick Up" and lanePick.items[2].label == "Questing"
    and lanePick.items[3].label == "Turn In",
    "the pick path uses plain labels with no arrow markers")
ok(scopeItem(pickBlocks) and scopeItem(pickBlocks).check == true, "All zones stays a checkbox beside the joined lanes")
pdef.act("lane-pick")
ok(B.lane == "pick" and pdef.build()[6].items[1].on == true, "a Pick Up pick click lights Pick Up")
ok(pdef.build()[7].text:find("Showing Pick Up", 1, true) == 1, "the showing line follows the lit Pick Up lane")
pdef.act("lane-turn")
mock.pick = false

-- Saved settings round-trip through a fresh bridge load.
QUESTMEISTER_DB = {
    twinmapLane = "pick",
    twinmapScope = "global",
    twinmapNearby = true,
}
local QMReload = {
    NAV = NAV,
    prepareQuestLogGroups = QM.prepareQuestLogGroups,
    questReadyForTurnIn = QM.questReadyForTurnIn,
    readLiveQuestLog = QM.readLiveQuestLog,
}
TwinmapAPI = mock.api
chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
ran, err = pcall(chunk, "Questmeister", QMReload)
ok(ran, "bridge reloads with saved Twinmap choices (" .. tostring(err) .. ")")
ok(QMReload.TwinmapBridge and QMReload.TwinmapBridge.lane == "pick"
    and QMReload.TwinmapBridge.global == true
    and QMReload.TwinmapBridge.nearbyTurnIns == true,
    "lane, scope and nearby turn-ins survive a bridge reload")

-- Disabled-character and disconnected guards.
local function loadGuard(qm, setup)
    if setup then
        setup()
    end
    TwinmapAPI = mock.api
    local guardChunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
    local guardRan, guardErr = pcall(guardChunk, "Questmeister", qm)
    return guardRan, guardErr, qm.TwinmapBridge
end

UnitName = function() return "Tester" end
UnitIsConnected = function() return false end
local connectedRan, connectedErr, connectedBridge = loadGuard({ NAV = NAV })
ok(connectedRan, "a disconnected game does not raise while loading the bridge (" .. tostring(connectedErr) .. ")")
local connectedBuildOk, connectedBlocks = pcall(function()
    return connectedBridge.buildPanel()
end)
ok(connectedBuildOk, "building the panel while disconnected does not raise")
ok(connectedBlocks and connectedBlocks[1] and connectedBlocks[1].type == "text",
    "a disconnected panel shows a short note")
local connectedActOk, connectedAct, connectedWhy = pcall(connectedBridge.act, "lane-turn")
ok(connectedActOk and connectedAct == false and type(connectedWhy) == "string",
    "a click while disconnected fails cleanly")
ok(pcall(connectedBridge.syncPin), "pin sync while disconnected does not raise")
ok(pcall(connectedBridge.buildGuide), "guide build while disconnected does not raise")
ok(pcall(connectedBridge.marksFor, 1429, "trip"), "marks while disconnected do not raise")

UnitIsConnected = function() return true end
C_AddOns = {
    GetAddOnEnableState = function()
        return 0
    end,
}
local disabledRan, disabledErr, disabledBridge = loadGuard({ NAV = NAV })
ok(disabledRan, "a disabled character does not raise while loading the bridge (" .. tostring(disabledErr) .. ")")
local disabledBuildOk, disabledBlocks = pcall(function()
    return disabledBridge.buildPanel()
end)
ok(disabledBuildOk and disabledBlocks and disabledBlocks[1] and disabledBlocks[1].type == "text",
    "a disabled character sees a short panel note")
local disabledActOk, disabledAct = pcall(disabledBridge.act, "nearby-turnins", true)
ok(disabledActOk and disabledAct == false, "a click while Questmeister is disabled fails cleanly")

C_AddOns = nil
GetAddOnEnableState = nil
local missingRan, missingErr, missingBridge = loadGuard({})
ok(missingRan, "a missing Questmeister NAV table does not raise while loading (" .. tostring(missingErr) .. ")")
local missingBuildOk, missingBlocks = pcall(function()
    return missingBridge.buildPanel()
end)
ok(missingBuildOk and missingBlocks and missingBlocks[1] and missingBlocks[1].type == "text",
    "Questmeister that is not active for the character shows a short panel note")
ok(pcall(missingBridge.act, "scope-global", true), "a click with no NAV table does not raise")
ok(pcall(missingBridge.refreshAll), "refresh with no NAV table does not raise")

UnitIsConnected = nil
UnitName = nil

-- New grouping, tones, and Next Step selection.
NAV.G.st = {
    stops = {
        { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", verb = "pickup", questID = 783 },
    },
    idx = 1,
    stage = "pickup",
    qid = 783,
    title = "A Threat Within",
}
NAV.trip.stops = {
    { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", qtitle = "A Threat Within", questID = 783, kind2 = "pick" },
}
NAV.stripState.items = { { qid = 18, title = "Brotherhood of Thieves", xp = 625 } }
NAV.stripState.unknown = {}
NAV.stripState.inBest = { [18] = true }
NAV.stripState.best = { { qid = 18, title = "Brotherhood of Thieves", xp = 625 } }
NAV.byID[18] = { questID = 18, title = "Brotherhood of Thieves", zone = "Elwynn Forest", isComplete = true }
NAV.byID[7] = { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" }
QM.questReadyForTurnIn = function(row)
    return row and (row.isComplete or row.questID == 18)
end
QM.readLiveQuestLog = function()
    return { groups[1].rows[1], NAV.byID[18] }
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
groups[1].rows = {
    {
        questID = 7,
        title = "Kobold Camp Cleanup",
        zone = "Elwynn Forest",
        objectives = { { text = "Kobold Vermin slain: 3/10", have = 3, need = 10, finished = false, type = "monster" } },
    },
}
QM.prepareQuestLogGroups = function()
    return groups
end
GetRealZoneText = function() return "Elwynn Forest" end
pdef.act("scope-global", false)
pdef.act("lane-turn")
local grouped = pdef.build()
ok(findRow(grouped, 18) ~= nil, "Turn In lists the ready turn-in under its zone")
ok(findRow(grouped, 7) == nil and findRow(grouped, 783) == nil,
    "Turn In does not list Questing or Pick Up rows")
ok(findRow(grouped, 18).tone == "good" and findRow(grouped, 18).note == "Best set",
    "a best-set ready turn-in uses the good tone")
ok(findRow(grouped, 18).place ~= nil, "a turn-in row keeps place so a click can pan Twinmap's map")
local zoneList = findList(grouped, function(block)
    return block.key and block.key:find("z-turn-", 1, true) == 1
end)
ok(zoneList and zoneList.title == "Elwynn Forest", "a zone list keeps a stable fold key and title")
NAV.byID[18].isElite = true
NAV.stripState.inBest = {}
ok(findRow(pdef.build(), 18).tone == "warn", "an elite ready turn-in uses the warn tone")
NAV.byID[18].isElite = nil
NAV.stripState.inBest = { [18] = true }

local tripNext = B.nextStep()
ok(tripNext and tripNext.source == "trip" and tripNext.qid == 783 and tripNext.action == "Pick up",
    "Next Step prefers the active trip stop")
ok(grouped[2].rows[1] and grouped[2].rows[1].what.quest == 783, "the Next Step row mirrors the active trip stop")
ok(grouped[2].rows[1].tone == "accent", "the Next Step row uses the accent tone")
ok(grouped[2].rows[1].note == "Pick up · Elwynn Forest", "the Next Step row names the action and zone")

NAV.G.st = nil
NAV.trip.stops = {}
local bestNext = B.nextStep()
ok(bestNext and bestNext.source == "best" and bestNext.qid == 18 and bestNext.action == "Turn in",
    "Next Step falls back to the optimizer best set")
NAV.stripState.best = {}
NAV.stripState.inBest = {}
local turnNext = B.nextStep()
ok(turnNext and (turnNext.source == "turn" or turnNext.qid == 18),
    "Next Step falls back to a ready turn-in")
NAV.stripState.items = {}
NAV.turnInStop = function() return nil end
QM.readLiveQuestLog = function()
    return { groups[1].rows[1] }
end
local questNext = B.nextStep()
ok(questNext and questNext.source == "quest" and questNext.qid == 7 and questNext.action == "Quest",
    "Next Step falls back to an in-progress quest")
groups[1].rows = {}
local pickNext = B.nextStep()
ok(pickNext and pickNext.source == "pick" and pickNext.qid == 783 and pickNext.action == "Pick up",
    "Next Step falls back to a pickup")

NAV.G.Start = function() return true end
NAV.Recalc = function()
    QM_NAV_RECALC = (QM_NAV_RECALC or 0) + 1
end
local rowRouteCalls = 0
Questmeister.RouteTo = function()
    return false, "no route"
end
QM.routeQuestLogRow = function()
    rowRouteCalls = rowRouteCalls + 1
    return true
end
local goFail, goWhy = pdef.act("next-go")
ok(goFail == false and goWhy == "Could not start that route",
    "Go fails when selecting the quest does not start a route")
ok(rowRouteCalls == 0, "Go does not follow a different quest-log stop when the shown place cannot be routed")
Questmeister.RouteTo = function(stop)
    Questmeister.routed = (Questmeister.routed or 0) + 1
    Questmeister.lastGo = stop
    NAV.G.st = { stops = { stop }, idx = 1, stage = "quest", title = stop and stop.title }
    return true
end
local goOk = pdef.act("next-go")
ok(goOk ~= false, "Go starts a route to the Next Step")
ok(Questmeister.lastGo and (Questmeister.lastGo.questID == 783 or Questmeister.lastGo.title == "A Threat Within"
    or (Questmeister.lastGo.map == 1429 and math.abs((Questmeister.lastGo.x or 0) - 0.482) < 0.001)),
    "Go routes to the step shown on the panel")
ok(NAV.G.st and NAV.G.st.qid == 783 and NAV.anchorQid == 783,
    "Go keeps the shown quest on the route")

NAV.G.st = {
    stops = { { title = "Kobold Camp Cleanup", questID = 7, kind2 = "obj" } },
    idx = 1,
    stage = "questing",
    qid = 7,
    title = "Kobold Camp Cleanup",
}
NAV.trip.stops = NAV.G.st.stops
NAV.byID[7] = { questID = 7, title = "Kobold Camp Cleanup", zone = "Elwynn Forest" }
tripNext = B.nextStep()
ok(tripNext and tripNext.stop and tripNext.place == nil,
    "a trip stop without coordinates has no place on Next Step")
NAV.objectiveStop = function(row)
    return { map = 1429, x = 0.475, y = 0.352, title = row and row.title }
end
Questmeister.RouteTo = function(stop)
    Questmeister.lastGo = stop
    if stop and math.abs((stop.x or 0) - 0.475) < 0.001 then
        NAV.G.st = { stops = { stop }, idx = 1, stage = "quest", title = stop.title }
        return true
    end
    return false, "no stop to route"
end
rowRouteCalls = 0
QM.routeQuestLogRow = function()
    rowRouteCalls = rowRouteCalls + 1
    return true
end
goOk = pdef.act("go-next")
ok(goOk ~= false and Questmeister.lastGo and math.abs((Questmeister.lastGo.x or 0) - 0.475) < 0.001,
    "Go routes a no-place Quest step to the objective")
ok(rowRouteCalls == 0, "Go does not send an unfinished quest to the giver")
NAV.G.st = {
    stops = { { title = "Kobold Camp Cleanup", questID = 7, kind2 = "obj" } },
    idx = 1,
    stage = "questing",
    qid = 7,
    title = "Kobold Camp Cleanup",
}
NAV.trip.stops = NAV.G.st.stops
NAV.objectiveStop = function()
    return nil
end
Questmeister.RouteTo = function()
    return false, "no stop to route"
end
goFail, goWhy = pdef.act("go-next")
ok(goFail == false and goWhy == "Could not start that route" and rowRouteCalls == 0,
    "Go fails a Quest step that has no objective location")
NAV.objectiveStop = function(row)
    return { map = 1429, x = 0.475, y = 0.352, title = row.title }
end
NAV.G.st = nil
NAV.trip.stops = {}
NAV.stripState.best = {}
NAV.stripState.items = {}
groups[1].rows = {}
groups[1].recs[1].giver = nil
NAV.TL.giverPoint = function()
    return nil
end
NAV.pickupStop = function(qid, title)
    return { map = 1429, x = 0.482, y = 0.429, title = title or ("Quest " .. tostring(qid)) }
end
tripNext = B.nextStep()
ok(tripNext and tripNext.action == "Pick up" and tripNext.place == nil,
    "a pickup with no giver place has no place on Next Step")
Questmeister.RouteTo = function(stop)
    Questmeister.lastGo = stop
    if stop and math.abs((stop.x or 0) - 0.482) < 0.001 then
        NAV.G.st = { stops = { stop }, idx = 1, stage = "pickup", title = stop.title }
        return true
    end
    return false, "no stop to route"
end
goOk = pdef.act("go-next")
ok(goOk ~= false and Questmeister.lastGo and math.abs((Questmeister.lastGo.x or 0) - 0.482) < 0.001,
    "Go routes a no-place pickup to the giver")
groups[1].recs[1].giver = { map = 1429, uiMapId = 1429, x = 48.2, y = 42.9, name = "Marshal McBride" }
NAV.TL.giverPoint = function(rec)
    local g = rec and rec.giver
    if not g then return nil end
    return { map = g.map or g.uiMapId, x = g.x / 100, y = g.y / 100 }
end
NAV.pickupStop = nil
NAV.G.st = nil
NAV.trip.stops = {}

local savedTurnGroups = QM.TurnGroups
QM.TurnGroups = {
    zoneOfPoint = function(stop)
        if stop and math.abs((stop.x or 0) - 0.482) < 0.001 then
            return "Stormwind City"
        end
        return "Elwynn Forest"
    end,
}
NAV.G.st = {
    stops = {
        { map = 1429, x = 0.482, y = 0.429, title = "A Threat Within (giver)", verb = "pickup", questID = 783 },
    },
    idx = 1,
    stage = "pickup",
    qid = 783,
    title = "A Threat Within",
}
NAV.trip.stops = NAV.G.st.stops
NAV.byID[783] = { questID = 783, title = "A Threat Within", zone = "Elwynn Forest" }
local zoned = B.nextStep()
ok(zoned and zoned.zone == "Stormwind City", "Next Step names the zone of the current stop")
QM.TurnGroups = savedTurnGroups
NAV.G.st = nil
NAV.trip.stops = {}

ok(B.laneModeLine("turn", 7) == "Showing Turn In \194\183 7 quests", "the mode line uses the plural quest count")
ok(B.laneModeLine("quest", 1) == "Showing Questing \194\183 1 quest", "the mode line uses quest for a count of 1")
ok(B.laneModeLine("pick", 0) == "Showing Pick Up \194\183 0 quests", "the mode line keeps quests for an empty lane")
mock.pick = false
pdef.act("lane-turn")
local marked = pdef.build()
ok(marked[6].items[3].label == "[ Turn In ]", "the plain Turn In button uses the bracket markers")
ok(marked[6].items[1].label == "Pick Up" and marked[6].items[2].label == "Questing",
    "the inactive plain lane buttons stay unmarked")
ok(marked[7].type == "text" and marked[7].tone == "accent"
    and marked[7].text:find("^Showing Turn In \194\183 %d+ quests?$") ~= nil,
    "the showing line sits under the lane buttons in the accent tone")

NAV.stripState.items = { { qid = 18, title = "Brotherhood of Thieves", xp = 625 } }
NAV.stripState.inBest = { [18] = true }
NAV.byID[18] = { questID = 18, title = "Brotherhood of Thieves", zone = "Elwynn Forest", isComplete = true }
NAV.turnInStop = function(qid)
    return { map = 1429, x = 0.481, y = 0.416, title = "turn-in " .. tostring(qid) }
end
QM.questReadyForTurnIn = function(row)
    return row and (row.isComplete or row.questID == 18)
end
local savedRate = B.xpPerMin
B.xpPerMin = function(qid, xp)
    if xp == nil then
        return nil
    end
    if qid == 18 then
        return 96.4
    end
    return 40
end
pdef.act("lane-turn")
pdef.act("scope-global", false)
local rated = findRow(pdef.build(), 18)
ok(rated and rated.value == "+625 XP", "XP stays in the row value")
ok(rated and rated.note == "Best set \194\183 96 XP/min", "a best-set row puts XP per minute after Best set")
ok(rated and rated.what.text == "\226\152\133 Brotherhood of Thieves", "the best XP-per-minute row is starred")
NAV.stripState.items = {
    { qid = 18, title = "Brotherhood of Thieves", xp = 625 },
    { qid = 22, title = "Goretusk Liver Pie", xp = nil },
}
NAV.byID[22] = { questID = 22, title = "Goretusk Liver Pie", zone = "Elwynn Forest", isComplete = true }
NAV.stripState.inBest = {}
pdef.act("scope-global", false)
local noXp = findRow(pdef.build(), 22)
ok(noXp and noXp.value == nil and (noXp.note == nil or not tostring(noXp.note):find("XP/min", 1, true)),
    "a row with no XP shows neither XP nor XP per minute")
B.xpPerMin = savedRate

local savedProgress = NAV.TL.progress
groups[1].rows = {
    {
        questID = 7,
        title = "Kobold Camp Cleanup",
        zone = "Elwynn Forest",
        xp = 170,
        objectives = { { text = "Kobold Vermin slain: 3/10", have = 3, need = 10, finished = false, type = "monster" } },
    },
}
NAV.TL.progress = function()
    return 0.3, "Kobold Vermin slain across the whole of Elwynn Forest and the hills beyond"
end
B.xpPerMin = function(qid, xp)
    if xp == nil then
        return nil
    end
    return 42
end
pdef.act("lane-quest")
local longNote = findRow(pdef.build(), 7)
ok(longNote and longNote.note and longNote.note:find("42 XP/min", 1, true),
    "a long quest note still shows XP per minute")
ok(longNote and longNote.note and #longNote.note <= 48, "the rated note stays within the note limit")
NAV.TL.progress = savedProgress
B.xpPerMin = savedRate

local seenCtx
QM.Data = {
    Own = {
        Facts = function(qid)
            return { questId = qid, xp = 625, level = 5 }
        end,
    },
}
QM.Logic = {
    Estimate = {
        Quest = function(_, ctx)
            seenCtx = ctx
            return { xpPerMin = 18 }
        end,
    },
}
NAV.byID[18] = {
    questID = 18,
    title = "Brotherhood of Thieves",
    zone = "Elwynn Forest",
    isComplete = true,
    objectives = { { index = 1, have = 8, need = 8 } },
}
QM.readLiveQuestLog = function()
    return { NAV.byID[18] }
end
local liveRate = B.xpPerMin(18, 625, 20)
ok(liveRate == 18, "XP per minute uses the live estimator when it can")
ok(seenCtx and seenCtx.inLog and seenCtx.inLog[18] and seenCtx.complete and seenCtx.complete[18],
    "the estimator sees that the quest is in the log and ready to turn in")
ok(seenCtx and seenCtx.progress and seenCtx.progress[18] and seenCtx.progress[18][1] == 8,
    "the estimator sees the live objective progress")
ok(seenCtx and seenCtx.position and seenCtx.position.uiMapId == 1429,
    "the estimator sees the player position")
QM.Data.Own.Facts = function(qid)
    return {
        questId = qid,
        xp = 625,
        level = 5,
        objectives = {
            { n = 1, count = 4 },
            { n = 3, count = 6 },
        },
    }
end
NAV.byID[18].isComplete = false
NAV.byID[18].objectives = {
    { have = 4, need = 4, index = 1 },
    { have = 2, need = 6, index = 2 },
}
seenCtx = nil
B.xpPerMin(18, 625, 20)
ok(seenCtx and seenCtx.progress and seenCtx.progress[18] and seenCtx.progress[18][3] == 2
    and seenCtx.progress[18][2] == nil,
    "objective progress uses the quest objective number")
QM.Data = nil
QM.Logic = nil
QM.readLiveQuestLog = savedReadNearest

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
