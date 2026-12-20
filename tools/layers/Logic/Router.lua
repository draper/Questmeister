-- Logic/Router.lua: route geometry. This slice plans straight lines only; roads and flights
-- move here in Phase 7.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Router = { RUN_YARDS_PER_SEC = 7 }   -- normal run speed
Logic.Router = Router

-- Yards between two Locations, when both carry world coordinates in the same instance.
function Router.Yards(a, b)
    local wa, wb = a.world, b.world
    if not (wa and wb) or wa.instance ~= wb.instance then return nil end
    local dx, dy = wb.wx - wa.wx, wb.wy - wa.wy
    return math.sqrt(dx * dx + dy * dy)
end

-- Arrow heading in radians from a to b on one map, the same convention as Guide.lua's compass.
function Router.Heading(a, b)
    if a.uiMapId ~= b.uiMapId then return nil end
    return math.atan2(-(b.x - a.x), a.y - b.y)
end

-- Distance on the map, as a fraction, for ordering when yards are not known.
function Router.MapDistance(a, b)
    if a.uiMapId ~= b.uiMapId then return math.huge end
    local dx, dy = b.x - a.x, b.y - a.y
    return math.sqrt(dx * dx + dy * dy)
end

-- A straight route from Location from to Location to, or nil when the two cannot be joined
-- (different maps without world coordinates in one instance).
function Router.Straight(from, to, label)
    local yards = Router.Yards(from, to)
    if from.uiMapId ~= to.uiMapId and not yards then return nil end
    local E = QM.Entities
    local start = E.PathPoint(from, "start", "You", Router.Heading(from, to))
    local finish = E.PathPoint(to, "end", label)
    return {
        mode = "straight",
        points = { start, finish },
        aim = finish,
        yards = yards,
        minutes = yards and yards / Router.RUN_YARDS_PER_SEC / 60,
        mapDistance = Router.MapDistance(from, to),
        step = { text = label, type = "straight" },
    }
end
