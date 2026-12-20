-- Tests for Data/Entities.lua under plain Lua 5.1.
-- Usage: lua5.1 tools/test_entities.lua <repo>

local REPO = arg[1] or "."
local load = dofile(REPO .. "/tools/layers_load.lua")
local passed, failed = 0, 0

local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local QM = load(REPO)
local E = QM.Entities

local loc = { uiMapId = 1429, x = 0.42, y = 0.65, frame = "forever" }
ok(E.Check("Location", loc), "a Forever-frame Location fits")
local good, err = E.Check("Location", { uiMapId = 1429, x = 42, y = 0.65 })
ok(not good and err:match("x: bad value 42"), "0-100 coordinates are refused (" .. tostring(err) .. ")")
good, err = E.Check("Location", { uiMapId = 1429, x = 0.4 })
ok(not good and err:match("Location.y: missing"), "missing field named")
good, err = E.Check("Location", { uiMapId = 1429, x = 0.4, y = 0.4, colour = "red" })
ok(not good and err:match("colour: not in the shape"), "unknown field refused")

ok(E.Check("QuestRef", { questId = 783, requestId = "r1" }), "QuestRef with requestId fits")
ok(not E.Check("QuestRef", { questId = "783" }), "QuestRef with a string id is refused")
ok(not E.Check("QuestRef", { questId = 7.5 }), "QuestRef with a fractional id is refused")

local quest = {
    id = 783, name = "A Threat Within", level = 1, minLevel = 1, faction = "A",
    starters = { "npc:823" }, finishers = { "npc:197" },
    objectives = { { questId = 783, n = 1, type = "monster", targetIds = { "npc:6" }, locations = { loc } } },
    sources = { "outsidedb" },
}
ok(E.Check("Quest", quest), "Quest with nested Objective and Location fits")
quest.faction = "Alliance"
good, err = E.Check("Quest", quest)
ok(not good and err:match("faction"), "faction must be A, H or AH")
quest.faction = "AH"
quest.objectives[1].locations[1] = { uiMapId = 1429, x = 2, y = 0.5 }
good, err = E.Check("Quest", quest)
ok(not good and err:match("Quest.objectives%[1%].locations%[1%].x"), "nested error names the path (" .. tostring(err) .. ")")

ok(E.Check("Player", { key = "Knore-Forever", faction = "A", level = 27, pos = loc }), "Player fits")
ok(E.Check("RouteRequest", { questId = 418, candidate = 2 }), "RouteRequest fits")

local pp = E.PathPoint(loc, "start", "You")
ok(pp.uiMapId == 1429 and pp.type == "start", "PathPoint built from a Location")
ok(not pcall(E.PathPoint, loc, "teleport"), "unknown PathPoint type raises")
local route = { questId = 783, mode = "straight", points = { pp, E.PathPoint(loc, "end") }, aim = pp, yards = 10 }
ok(E.Check("Route", route), "Route fits")
ok(E.Check("CandidateList|Route", route), "either-shape check accepts a Route")
local list = { questId = 783, candidates = { { n = 1, label = "Giver", points = { pp }, location = loc, yards = 5 } },
               row = { questId = 783, title = "A Threat Within", lane = "pickup" } }
ok(E.Check("CandidateList", list), "CandidateList fits")

ok(E.Check("Route", E.Fail("hidden", { questId = 783 })), "a failed result needs only its error code")
good, err = E.Check("Route", { ok = false })
ok(not good and err:match("missing on a failed result"), "a failed result without an error is refused")
good, err = E.Check("Route", { ok = false, error = "oops" })
ok(not good and err:match("unknown code oops"), "unknown error codes are refused")
ok(not pcall(E.Fail, "oops"), "E.Fail refuses unknown codes")
ok(E.Check("Result", { ok = true, requestId = 4 }), "Result carries only ok, error and requestId")
ok(E.Check("View", { panel = "lanes", anything = 1 }), "stub shapes accept any fields for now")

-- Every payload the catalog names is a shape.
local missing = {}
for _, e in ipairs(QM.Events.list) do
    for name in (e.payload or ""):gmatch("[^|]+") do
        if not E.shapes[name] then missing[#missing + 1] = name end
    end
end
ok(#missing == 0, "every catalog payload has a shape" .. (#missing > 0 and (": " .. table.concat(missing, ", ")) or ""))

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
