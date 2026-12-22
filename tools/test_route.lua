-- Unit checks for the shared route object.
-- Usage: lua5.1 tools/test_route.lua <repo>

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

local NAV = {}
function NAV.fillWorld(s)
    if s and s.wx == nil and type(s.x) == "number" then
        s.wx, s.wy, s.wi = s.x * 1000, s.y * 1000, s.wi or 0
    end
    return s and s.wx
end
function NAV.yards(a, b)
    if not (a and b and type(a.wx) == "number" and type(b.wx) == "number") then
        return nil
    end
    if a.wi ~= nil and b.wi ~= nil and a.wi ~= b.wi then
        return nil
    end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end

local QM = { NAV = NAV }
local chunk, err = loadfile(REPO .. "/Questmeister/Route.lua")
if not chunk then
    error(err)
end
chunk("Questmeister", QM)
local Route = NAV.Route

local function P(x, y)
    return { map = 1429, x = x, y = y, wx = x, wy = y, wi = 0 }
end

-- Build: walk leg then a flight leg. Worst tier is the flight.
local from = P(0, 0)
local fm = { map = 1429, x = 100, y = 0, wx = 100, wy = 0, wi = 0, title = "Flight master", verb = "flightstart", stop = true }
local land = { map = 1431, x = 0, y = 0, wx = 0, wy = 500, wi = 0, title = "Landing", verb = "fly", stop = true, arrive = 12 }
local walkPts = { P(0, 0), P(50, 0), P(100, 0) }
walkPts[#walkPts].stop = true
walkPts[#walkPts].verb = "flightstart"
local route = Route.Build(from, { fm, land }, {
    idx = 1,
    path = walkPts,
    how = "roads",
    yards = 100,
    pt = 1,
    offPath = true,
})
ok(type(route) == "table" and route.rev == 1, "build starts at rev 1")
ok(#route.legs == 2, "one walk leg and one flight leg (" .. tostring(#route.legs) .. ")")
ok(route.legs[1].mode == "roads" and route.legs[1].why == "roads", "the walk keeps its road mode")
ok(route.legs[2].mode == "flight", "the flight leg is mode flight")
ok(#route.legs[2].pts == 2, "the flight leg stores the start and the landing")
ok(route.legs[2].pts[1].wx == 100 and route.legs[2].pts[2] == land, "flight geometry runs from the master to the landing")
ok(route.tier == "flight", "tier is the worst leg, the flight")
ok((route.legs[1].cum or 0) <= (route.legs[2].cum or 0), "cumulative yards grow along the route")
ok((route.legs[1].secs or 0) > 0 and (route.legs[2].secs or 0) > 0, "each leg has an estimated time")
ok(route.yards >= 100 and route.secs > 0, "the route total is yards and seconds")

-- Drawable.
ok(Route.Drawable(route.legs[1], false) == true, "a walk leg is drawn")
ok(Route.Drawable(route.legs[2], false) == false, "a flight leg is not drawn")
ok(Route.Drawable(route.legs[1], true) == false, "a taxi hides every leg")

-- Remaining points: walk-to-master does not include the landing.
local walkLeft = Route.RemainingPoints(route, false)
ok(#walkLeft == 3 and walkLeft[#walkLeft].verb == "flightstart", "walk points stop at the flight master")
local sawLand = false
for i = 1, #walkLeft do
    if walkLeft[i] == land or walkLeft[i].verb == "fly" then
        sawLand = true
    end
end
ok(not sawLand, "the landing is not part of the walk draw")
route.at.leg = 2
route.at.pt = 1
ok(#Route.RemainingPoints(route, false) == 0, "an active flight contributes no draw points")
ok(#Route.RemainingPoints(route, true) == 0, "a taxi contributes no draw points")
route.at.leg = 1

-- Monotonic advance, rev bump, then a repeat that does not bump.
local here = P(0, 0)
local y1, s1 = Route.Advance(route, here)
ok(route.at.leg == 1 and route.at.pt == 1 and route.rev == 1, "standing on the first point does not move")
ok(type(y1) == "number" and y1 > 0 and type(s1) == "number", "remaining yards and seconds are reported")
here = P(50, 0)
local y2 = Route.Advance(route, here)
ok(route.at.pt == 2 and route.rev == 2, "advance moves forward to the nearer point and bumps rev (" .. tostring(route.at.pt) .. ")")
ok(y2 < y1, "remaining yards shrink after the move")
local rev = route.rev
Route.Advance(route, here)
ok(route.at.pt == 2 and route.rev == rev, "a second look at the same place does not move backward or bump rev")

-- Off the road, nearer to a later point: do not skip ahead.
route.at.pt = 1
route.rev = 5
here = P(100, 80)
Route.Advance(route, here)
ok(route.at.pt == 1 and route.rev == 5, "off the road, a later point beyond the stray distance is not taken")

-- Leg completion when the player reaches the end and another leg remains.
route.offPath = false
route.at.pt = 1
route.rev = 1
here = P(100, 0)
Route.Advance(route, here)
ok(route.at.leg == 2 and route.at.pt == 1 and route.rev == 2, "reaching the end of a leg moves to the next leg (" .. tostring(route.at.leg) .. ")")

-- A plain walk with a later stop still lists that stop after the road points.
local town = { map = 1429, x = 0.2, y = 0.2, wx = 200, wy = 200, wi = 0, title = "Town", verb = "quest" }
local road = { P(0, 0), P(10, 0) }
road[2].stop = true
local plain = Route.Build(P(0, 0), { road[2], town }, { idx = 1, path = road, how = "direct", yards = 10, completeLegs = false })
-- road[2] is the first stop; town is the second. The active path is the road.
-- Rebuild with the first stop as the road goal and town after it.
plain = Route.Build(P(0, 0), {
    { map = 1429, x = 10, y = 0, wx = 10, wy = 0, wi = 0, title = "bend", verb = "quest", stop = true },
    town,
}, { idx = 1, path = road, how = "direct", yards = 10 })
local left = Route.RemainingPoints(plain, false)
ok(left[#left] == town, "a later walk stop is included when this leg is not a flight master")
ok(plain.tier == "walk", "a walk-only route keeps the walk tier")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
