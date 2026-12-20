-- The first vertical slice under plain Lua 5.1: this test acts as Presentation and publishes
-- QuestSelect; Logic asks a fake Data layer, which answers from fixtures; the test checks what
-- comes back. Every payload on the bus is checked against Data/Entities.lua.
-- Usage: lua5.1 tools/test_quest_select.lua <repo>

local REPO = arg[1] or "."
local load = dofile(REPO .. "/tools/layers_load.lua")
local passed, failed = 0, 0

local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) < (eps or 1e-6) end

local QM = load(REPO)
local Bus, E = QM.Bus, QM.Entities

-- Fixtures: Northshire Valley, Elwynn Forest (UiMapID 1429). World coordinates in yards.
local function at(x, y, wx, wy, map)
    return { uiMapId = map or 1429, x = x, y = y, frame = "forever",
             world = wx and { instance = 0, wx = wx, wy = wy } or nil, source = "outsidedb" }
end
local HERE = at(0.48, 0.42, -8900, -150)
local WILLEM = at(0.48, 0.41, -8905, -150)
local MCBRIDE = at(0.49, 0.43, -8930, -110)
local CAMP_NEAR = at(0.47, 0.36, -8940, -150)
local CAMP_FAR = at(0.53, 0.31, -9000, -210)

local QUESTS = {
    [783] = { id = 783, name = "A Threat Within", level = 1, minLevel = 1, faction = "A",
              starters = { "npc:823" }, finishers = { "npc:197" } },
    [7] = { id = 7, name = "Kobold Camp Cleanup", level = 2, minLevel = 1, faction = "A",
            starters = { "npc:197" }, finishers = { "npc:197" },
            objectives = { { questId = 7, n = 1, logNo = 1, type = "monster", text = "Kobold Vermin slain",
                             count = 10, targetIds = { "npc:6" }, locations = { CAMP_FAR, CAMP_NEAR } } } },
    [18] = { id = 18, name = "Brotherhood of Thieves", level = 4, faction = "A",
             starters = { "npc:823" }, finishers = { "npc:197" } },
    [33] = { id = 33, name = "Wolves Across the Border", level = 2, faction = "AH",
             starters = { "npc:823" }, finishers = { "npc:823" } },
    [9001] = { id = 9001, name = "Horde Errand", level = 1, faction = "H", starters = { "npc:823" } },
    [9002] = { id = 9002, name = "Later Errand", level = 20, minLevel = 18, faction = "A", starters = { "npc:823" } },
    [9003] = { id = 9003, name = "Nowhere Errand", level = 1, faction = "A", starters = { "npc:9999" } },
    [9004] = { id = 9004, name = "Shaman Errand", level = 1, faction = "AH", classes = { "SHAMAN" },
               races = { "Dwarf" }, starters = { "npc:823" } },
}
local ACTORS = {
    { id = "npc:823", type = "npc", num = 823, name = "Deputy Willem", friendlyTo = "A", spawns = { WILLEM } },
    { id = "npc:197", type = "npc", num = 197, name = "Marshal McBride", friendlyTo = "A", spawns = { MCBRIDE } },
}
local PLAYER = { key = "Knore-Forever", faction = "A", race = "Dwarf", class = "SHAMAN", level = 5, pos = HERE,
                 completed = {} }
local LOG = { states = {
    { id = 7, title = "Kobold Camp Cleanup", level = 2, inLog = true, complete = false,
      progress = { { logNo = 1, text = "Kobold Vermin slain", type = "monster", have = 3, need = 10, done = false } } },
    { id = 18, title = "Brotherhood of Thieves", level = 4, inLog = true, complete = true, progress = {} },
} }

-- Fake Data layer: answers reads from the fixtures and counts them. Each answer is a fresh
-- table, as the plan requires: the bus writes requestId and ok onto result payloads.
local reads, loading = {}, false
local function fresh(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end
local function startData()
    local D = Bus.Port("Data")
    local function count(name) reads[name] = (reads[name] or 0) + 1 end
    D.Subscribe("QuestRead", function(ref)
        count("QuestRead")
        if loading then D.Publish("QuestLoaded", E.Fail("source-loading")) return end
        local q = QUESTS[ref.questId]
        D.Publish("QuestLoaded", { quests = { q }, actors = ACTORS })
    end)
    D.Subscribe("PlayerRead", function() count("PlayerRead") D.Publish("PlayerLoaded", fresh(PLAYER)) end)
    D.Subscribe("QuestLogRead", function() count("QuestLogRead") D.Publish("QuestLogLoaded", fresh(LOG)) end)
end

-- Presentation: publishes requests and keeps the last payload of each result.
local P = Bus.Port("Presentation")
local got = {}
local function start()
    Bus.Reset()
    Bus.validate = function(e, payload)
        if not e.payload then return true end
        return E.Check(e.payload, payload)
    end
    QM.Logic.Settings.Reset()
    QM.Logic.Hidden.ids = {}
    QM.Logic.Selection.last = nil
    QM.Logic.Start(Bus)
    for _, name in ipairs({ "QuestSelected", "RoutePlanned", "RouteCandidatesPlanned", "QuestHidden", "SettingChanged" }) do
        P.Subscribe(name, function(p) got[name] = p end)
    end
end

local function selectQuest(questId, requestId)
    got.QuestSelected = nil
    P.Publish("QuestSelect", { questId = questId, requestId = requestId })
    return got.QuestSelected
end

start()
startData()

-- Picker on (default): a CandidateList
do
    local res = selectQuest(783, "p1")
    ok(res and res.ok == true and res.requestId == "p1", "QuestSelected is ok and echoes requestId p1")
    ok(E.Check("CandidateList", res), "picker on: QuestSelected carries a CandidateList")
    local c = res.candidates[1]
    ok(#res.candidates == 1 and c.n == 1 and c.label == "Pick up from Deputy Willem", "one candidate: the quest giver")
    ok(#c.points == 2 and c.points[1].type == "start" and c.points[2].type == "end", "candidate is a start and an end PathPoint")
    ok(c.points[2].x == WILLEM.x and c.points[2].y == WILLEM.y and c.points[2].uiMapId == 1429, "end PathPoint is the giver's spawn")
    ok(near(c.yards, 5), "candidate yards from world coordinates (" .. tostring(c.yards) .. ")")
    ok(res.row.title == "A Threat Within" and res.row.lane == "pickup", "row: title and pickup lane")
    ok(reads.QuestRead == 1 and reads.PlayerRead == 1 and reads.QuestLogRead == 1, "Logic read quest, player and log once each through Data events")
end

do
    local res = selectQuest(7, "p2")
    ok(res.ok and #res.candidates == 2, "objective with two spots gives two candidates")
    ok(res.candidates[1].location == CAMP_NEAR and res.candidates[2].location == CAMP_FAR, "candidates ordered nearest first")
    ok(res.candidates[1].label == "Kobold Vermin slain" and res.row.lane == "questing", "objective label and questing lane")
    got.RoutePlanned = nil
    P.Publish("RoutePlan", { questId = 7, candidate = 2, requestId = "p3" })
    local route = got.RoutePlanned
    ok(route and route.ok and route.requestId == "p3", "RoutePlan answers RoutePlanned with requestId p3")
    ok(E.Check("Route", route) and route.aim.x == CAMP_FAR.x, "RoutePlanned follows the picked candidate 2")
    P.Publish("RoutePlan", { questId = 7, candidate = 9 })
    ok(got.RoutePlanned.ok == false and got.RoutePlanned.error == "bad-request", "unknown candidate number is bad-request")
    P.Publish("RoutePlan", { questId = 783 })
    ok(got.RoutePlanned.ok and got.RoutePlanned.aim.x == WILLEM.x, "RoutePlan with no candidate plans the best route")
    P.Publish("RouteCandidatesPlan", { questId = 7 })
    ok(got.RouteCandidatesPlanned.ok and #got.RouteCandidatesPlanned.candidates == 2, "RouteCandidatesPlan refreshes the candidates")
end

-- Picker off: a Route
do
    P.Publish("SettingChange", { key = "pickerMode", value = false })
    ok(got.SettingChanged.ok and got.SettingChanged.value == false, "SettingChange turns the picker off")
    local res = selectQuest(783, "p4")
    ok(res.ok and res.requestId == "p4" and E.Check("Route", res), "picker off: QuestSelected carries a Route")
    ok(res.mode == "straight" and #res.points == 2, "straight route with two PathPoints")
    ok(res.points[1].label == "You" and res.points[1].x == HERE.x and near(res.points[1].arrow, 0), "start at the player, arrow due north")
    ok(res.aim == res.points[2] and res.points[2].label == "Pick up from Deputy Willem", "aim is the end point")
    ok(near(res.yards, 5) and near(res.minutes, 5 / 7 / 60), "yards and minutes at run speed")
    ok(res.row.text == "5 yd  \194\183  0.0 min", "row text formatted (" .. tostring(res.row.text) .. ")")
    local turnIn = selectQuest(18)
    ok(turnIn.ok and turnIn.step.text == "Turn in to Marshal McBride" and turnIn.row.lane == "turnin", "complete quest routes to the turn-in")
    ok(turnIn.points[1].arrow and turnIn.points[1].arrow < 0, "arrow turns toward an east-south target")
    local camp = selectQuest(7)
    ok(camp.aim.x == CAMP_NEAR.x, "picker off picks the nearest objective spot")
    ok(selectQuest(9004).ok, "race and class lists that match the player are eligible")
    P.Publish("SettingChange", { key = "pickerMode", value = "no" })
    ok(got.SettingChanged.ok == false and got.SettingChanged.error == "bad-request", "SettingChange with a wrong type is bad-request")
    P.Publish("SettingChange", { key = "pickerMode", value = true })
end

-- Error paths
local function fails(questId, code, label, requestId)
    local res = selectQuest(questId, requestId)
    ok(res and res.ok == false and res.error == code and res.requestId == requestId, label .. " -> " .. code)
    return res
end

do
    P.Publish("QuestHide", { questId = 33 })
    ok(got.QuestHidden.ok and got.QuestHidden.questIds[1] == 33, "QuestHide answers the hidden list")
    local before = reads.QuestRead
    fails(33, "hidden", "hidden quest", "e1")
    ok(reads.QuestRead == before, "a hidden quest is refused before any Data read")
    P.Publish("QuestUnhideAll")
    ok(#got.QuestHidden.questIds == 0, "QuestUnhideAll clears the hidden list")
    ok(selectQuest(33).ok, "unhidden quest selects again")

    fails(424242, "not-found", "unknown quest", "e2")
    loading = true
    fails(783, "source-loading", "quest source still loading", "e3")
    loading = false
    local r1 = fails(9001, "not-eligible", "Horde quest for an Alliance character", "e4")
    ok(r1.reason == "faction", "not-eligible says why: faction")
    local r2 = fails(9002, "not-eligible", "quest above the player's level")
    ok(r2.reason == "level", "not-eligible says why: level")
    PLAYER.completed[783] = true
    ok(fails(783, "not-eligible", "completed quest").reason == "completed", "not-eligible says why: completed")
    PLAYER.completed[783] = nil
    fails(9003, "no-route", "quest giver with no known spawn")

    ok(not pcall(P.Publish, "QuestSelect", { questId = "783" }), "with shape checks on, a bad request raises at publish")
    local checks = Bus.validate
    Bus.validate = nil                -- as in the game: Logic itself must refuse bad requests
    got.QuestSelected = nil
    P.Publish("QuestSelect", { questId = "783", requestId = "e5" })
    ok(got.QuestSelected.ok == false and got.QuestSelected.error == "bad-request" and got.QuestSelected.requestId == "e5", "string questId -> bad-request")
    P.Publish("QuestSelect", { questId = -1 })
    ok(got.QuestSelected.error == "bad-request", "negative questId -> bad-request")
    P.Publish("QuestSelect", nil)
    ok(got.QuestSelected.error == "bad-request", "no payload -> bad-request")
    Bus.validate = checks
end

-- No Data layer listening: the result says the source is not ready.
do
    start()
    local res = selectQuest(783, "e6")
    ok(res.ok == false and res.error == "source-loading" and res.requestId == "e6", "no Data answer -> source-loading")
end

ok(Bus.errors == 0, "no handler errors or payload shape errors on the bus (" .. tostring(Bus.lastError) .. ")")
ok(Bus.depth == 0 and Bus.dropped == 0, "bus depth back at zero, nothing dropped")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
