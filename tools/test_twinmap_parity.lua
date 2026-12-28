-- Twinmap panel payload against the in-game next step, trip, scope and counts.
-- Usage: lua5.1 tools/test_twinmap_parity.lua <repo>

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

local function newMock()
    local mock = { panels = {}, guides = {}, marks = {} }
    local function handle(kind, key, def)
        local h = {
            kind = kind,
            key = key,
            def = def,
            Changed = function() end,
            IsShown = function() return false end,
            SetAvailable = function() end,
        }
        mock[kind][key] = h
        return h
    end
    mock.api = {
        v1 = {
            Has = function() return true end,
            Register = function()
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

C_Timer = { After = function(_, fn) fn() end }
UnitName = function() return "Smelly" end
GetRealmName = function() return "Forever" end
GetZoneText = function() return "Stranglethorn Vale" end
GetRealZoneText = function() return "Scarlet Raven Tavern" end
UnitIsConnected = function() return true end
QUESTMEISTER_DB = {}

local turnIns = {
    { qid = 5762, title = "Hemet Nesingwary", xp = 1250, zone = "Stranglethorn Vale" },
    { qid = 568, title = "The Defense of Grom'gol", xp = 1400, zone = "Stranglethorn Vale" },
    { qid = 570, title = "Mok'thardin's Enchantment", xp = 1350, zone = "Stranglethorn Vale" },
    { qid = 605, title = "Singing Blue Shards", xp = 1300, zone = "Stranglethorn Vale" },
    { qid = 638, title = "Trollbane", xp = 1450, zone = "Arathi Highlands" },
    { qid = 639, title = "Sigil of Strom", xp = 1500, zone = "Arathi Highlands" },
    { qid = 4740, title = "WANTED: Murkdeep!", xp = 1300, zone = "Darkshore" },
    { qid = 2098, title = "Reclaimers' Business in Desolace", xp = 1300, zone = "Desolace" },
}

local rows = {}
local items = {}
local byID = {}
for _, it in ipairs(turnIns) do
    rows[#rows + 1] = { questID = it.qid, title = it.title, zone = it.zone, isComplete = true }
    items[#items + 1] = { qid = it.qid, title = it.title, xp = it.xp }
    byID[it.qid] = rows[#rows]
end

local tripStops = {
    { map = 1434, x = 0.30, y = 0.40, title = "Kill Kurzen Jungle Fighters", qtitle = "Kurzen's Mystery", questID = 202, kind2 = "obj" },
    { map = 1434, x = 0.356, y = 0.108, title = "Turn in Hemet Nesingwary", qtitle = "Hemet Nesingwary", questID = 5762, kind2 = "turn" },
    { map = 1434, x = 0.42, y = 0.50, title = "Collect Fuel Regulator", qtitle = "Fuel for the Zapping", questID = 414, kind2 = "obj" },
}

local NAV = {
    trip = { stops = {} },
    G = { st = nil },
    stripState = {
        xp = 42000,
        xpMax = 48000,
        need = 6000,
        level = 32,
        checkedXP = 10850,
        checkedN = 8,
        target = 6000,
        items = items,
        unknown = {},
        inBest = { [2098] = true },
        best = { { qid = 2098, title = "Reclaimers' Business in Desolace", xp = 1300 } },
    },
    byID = byID,
    sel = {},
    TL = {
        tab = "zones",
    },
    LS = {
        collect = function()
            return {
                { qid = 5762, title = "Hemet Nesingwary", lane = "turn", place = "Stranglethorn Vale", dest = { map = 1434, x = 0.356, y = 0.108 }, row = byID[5762] },
            }
        end,
    },
    turnInStop = function(qid)
        return { map = 1434, x = 0.356, y = 0.108, title = "turn-in " .. tostring(qid) }
    end,
    playerPos = function()
        return { map = 1434, x = 0.32, y = 0.20 }
    end,
    StripCompute = function()
        return NAV.stripState
    end,
    comma = function(n) return tostring(math.floor((tonumber(n) or 0) + 0.5)) end,
    levelText = function() return "6000 short of the next level" end,
}
NAV.TL.setTab = function(tab)
    NAV.TL.tab = tab
end

local QM = {
    NAV = NAV,
    characterKey = function() return "Smelly-Forever" end,
    questReadyForTurnIn = function(row) return row and row.isComplete end,
    readLiveQuestLog = function() return rows end,
    prepareQuestLogGroups = function()
        return {
            { zone = "Stranglethorn Vale", key = "stv", current = true, rows = {}, recs = {} },
            { zone = "Arathi Highlands", key = "arathi", current = false, rows = {}, recs = {} },
            { zone = "Darkshore", key = "darkshore", current = false, rows = {}, recs = {} },
            { zone = "Desolace", key = "desolace", current = false, rows = {}, recs = {} },
        }
    end,
    TurnGroups = {
        build = function(entries)
            local order, byZone = {}, {}
            for _, e in ipairs(entries) do
                local zone = e.row and e.row.zone or "Unknown zone"
                local g = byZone[zone]
                if not g then
                    g = { key = zone, name = zone, here = zone == "Stranglethorn Vale", rows = {} }
                    byZone[zone] = g
                    order[#order + 1] = g
                end
                g.rows[#g.rows + 1] = e
            end
            return order
        end,
        zoneOfPoint = function() return "Stranglethorn Vale" end,
    },
}

TwinmapAPI = newMock().api
-- newMock above was discarded; rebuild so the panel handle is reachable.
local mock = newMock()
TwinmapAPI = mock.api
local chunk = assert(loadfile(REPO .. "/Questmeister/TwinmapBridge.lua"))
local ran, err = pcall(chunk, "Questmeister", QM)
ok(ran, "bridge loads for the parity state (" .. tostring(err) .. ")")
local B = QM.TwinmapBridge
local panel = mock.panels["three-lanes"].def

local function blocks()
    return panel.build()
end

local function findRow(list, qid)
    for _, block in ipairs(list) do
        if block.type == "list" then
            for _, row in ipairs(block.rows or {}) do
                if row.key == qid or (row.what and row.what.quest == qid) then
                    return row, block
                end
            end
        end
    end
    return nil
end

local function tripStat(list)
    for _, block in ipairs(list) do
        if block.type == "stats" then
            for _, item in ipairs(block.items or {}) do
                if item.label == "Trip" then
                    return item
                end
            end
        end
    end
    return nil
end

local function modeLine(list)
    for _, block in ipairs(list) do
        if block.type == "text" and type(block.text) == "string" and block.text:find("^Showing ", 1) then
            return block.text
        end
    end
    return nil
end

local function scopeOn(list)
    for _, block in ipairs(list) do
        if block.type == "actions" then
            for _, item in ipairs(block.items or {}) do
                if item.key == "scope-global" then
                    return item.on
                end
            end
        end
    end
    return nil
end

-- No trip: Next step is the tracker lead, not the optimizer best set.
local lead = NAV.LS.collect()[1]
local step = B.nextStep()
ok(step and step.qid == lead.qid and step.title == lead.title,
    "Next step matches the in-game tracker lead")
ok(step and step.qid ~= 2098, "Next step does not use the optimizer best set when the tracker leads elsewhere")
local built = blocks()
ok(built[2] and built[2].rows and built[2].rows[1] and built[2].rows[1].what.quest == lead.qid,
    "the panel Next step row is the tracker lead")

-- Zones tab, player in a subzone: Turn In still lists every ready turn-in.
ok(scopeOn(built) == false, "the Zones tab leaves All zones unchecked")
local turnCount = 0
for _, it in ipairs(turnIns) do
    if findRow(built, it.qid) then
        turnCount = turnCount + 1
    end
end
ok(turnCount == #turnIns, "Turn In lists the same ready quests the game counts")
ok(modeLine(built) == "Showing Turn In \194\183 8 quests", "the Turn In count matches the 8 ready turn-ins")
ok(findRow(built, 638) ~= nil and findRow(built, 4740) ~= nil,
    "Turn In includes Arathi Highlands and Darkshore while the player is in a subzone")
local emptyNamed = false
for _, block in ipairs(built) do
    if type(block.empty) == "string" and block.empty:find("Scarlet Raven Tavern", 1, true) then
        emptyNamed = true
    end
end
ok(not emptyNamed, "the panel does not scope Turn In to the current subzone")

-- Global tab checks All zones and keeps the same Turn In list.
NAV.TL.setTab("global")
B.loadChoices()
local globalBuilt = blocks()
ok(scopeOn(globalBuilt) == true, "the Global tab checks All zones")
ok(findRow(globalBuilt, 2098) ~= nil, "Global Turn In still lists the Desolace turn-in")

-- An active trip is the Trip figure and the Next step.
NAV.TL.setTab("zones")
NAV.trip.stops = tripStops
NAV.G.st = {
    stops = tripStops,
    idx = 1,
    stage = "questing",
    qid = 202,
    title = "Kurzen's Mystery",
}
local tripStep = B.nextStep()
ok(tripStep and tripStep.qid == 202 and tripStep.source == "trip",
    "an active trip makes Next step the current trip stop")
local tripBuilt = blocks()
local trip = tripStat(tripBuilt)
ok(trip and trip.value == "Stop 1 of 3", "the panel Trip figure names the active trip")
ok(trip and trip.note and trip.note:find("Kurzen", 1, true), "the Trip figure names the current stop")
ok(tripBuilt[2].rows[1].what.quest == 202, "the Next step row follows the active trip")

-- Clearing the trip returns Next step to the tracker lead.
NAV.trip.stops = {}
NAV.G.st = nil
local cleared = B.nextStep()
ok(cleared and cleared.qid == lead.qid, "clearing the trip returns Next step to the tracker lead")
ok(tripStat(blocks()).value == "None", "clearing the trip shows Trip None")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
