-- Questmeister Route.lua. One route object for the world map and the minimap.
-- World yards are the measure. Map fractions stay on each point so a map can project quickly.
local _, QM = ...
local NAV = QM.NAV

local Route = {}
NAV.Route = Route
QM.Route = Route

Route.WALK_YPS = 7
Route.FLIGHT_YPS = 30
Route.TIER_RANK = { walk = 1, far = 2, flight = 3 }

local function yards(a, b)
    if NAV.fillWorld then
        NAV.fillWorld(a)
        NAV.fillWorld(b)
    end
    if NAV.yards then
        return NAV.yards(a, b)
    end
    if not (a and b and type(a.wx) == "number" and type(b.wx) == "number" and a.wi == b.wi) then
        return nil
    end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end

local function warm(pts)
    if type(pts) ~= "table" or not NAV.fillWorld then
        return
    end
    for i = 1, #pts do
        NAV.fillWorld(pts[i])
    end
end

local function legMode(how, stop)
    if stop and stop.verb == "fly" then
        return "flight"
    end
    if how == "flight" then
        return "flight"
    end
    if how == "roads" then
        return "roads"
    end
    if how == "other continent" or how == "position unknown" then
        return "direct"
    end
    if how == "direct" or how == "straight line" or how == "direct: no road data here" then
        return "direct"
    end
    return "walk"
end

local function tierFor(mode, how)
    if mode == "flight" then
        return "flight"
    end
    if how == "other continent" then
        return "far"
    end
    return "walk"
end

local function worse(a, b)
    local ra = Route.TIER_RANK[a] or 1
    local rb = Route.TIER_RANK[b] or 1
    if rb > ra then
        return b
    end
    return a
end

local function speed(mode)
    if mode == "flight" then
        return Route.FLIGHT_YPS
    end
    return Route.WALK_YPS
end

local function pointOf(p)
    if type(p) ~= "table" then
        return nil
    end
    return {
        map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy, wi = p.wi,
        title = p.title, stop = p.stop, verb = p.verb, arrive = p.arrive,
    }
end

local function makeLeg(mode, fromPt, toPt, pts, yard, how, cum)
    local secs = 0
    if type(yard) == "number" then
        secs = yard / speed(mode)
    end
    local tier = tierFor(mode, how)
    return {
        mode = mode,
        from = fromPt,
        to = toPt,
        pts = pts or {},
        cum = cum,
        yards = yard,
        secs = secs,
        danger = Route.TIER_RANK[tier] or 1,
        tier = tier,
        why = how or mode,
    }
end

-- from: player or previous point. stops: the guide stops from the active one onward,
-- or the full list with opts.idx selecting the active stop.
-- opts.path / opts.how / opts.yards describe the leg already planned for the active stop.
function Route.Build(from, stops, opts)
    opts = opts or {}
    if type(stops) ~= "table" then
        stops = {}
    end
    local idx = opts.idx or 1
    if idx < 1 then
        idx = 1
    end
    local legs = {}
    local totalY, totalS = 0, 0
    local worst = "walk"
    local cursor = from
    local plan = opts.plan
    local function solvedLeg(fromPt, stop)
        if not (stop and fromPt and QM.Solver and QM.Solver.solve) then
            return nil
        end
        if stop.verb == "fly" then
            return nil
        end
        local data = QM.ROAD_DATA_V2
        local zones = data and data.zones
        local function loaded(map)
            local zone = zones and map and zones[map]
            return type(zone) == "table" and type(zone.nodes) == "table" and #zone.nodes > 0
        end
        if not (loaded(fromPt.map) or loaded(stop.map)) then
            return nil
        end
        local ok, res = pcall(QM.Solver.solve, fromPt, stop, { trailReached = opts.trailReached })
        if not ok or type(res) ~= "table" or type(res.pts) ~= "table" or #res.pts == 0 then
            return nil
        end
        return res
    end
    for i = idx, #stops do
        local stop = stops[i]
        local mode, pts, yard, how
        local solved = solvedLeg(cursor, stop)
        if solved then
            how = solved.how or "roads"
            mode = legMode(how, stop)
            pts = solved.pts
            warm(pts)
            yard = solved.yards
        elseif stop and stop.verb == "fly" then
            mode = "flight"
            how = "flight"
            local startPt = pointOf(cursor) or pointOf(stop)
            local goal = stop
            warm({ startPt, goal })
            pts = {}
            if startPt then
                pts[#pts + 1] = startPt
            end
            pts[#pts + 1] = goal
            yard = yards(startPt, goal)
        elseif i == idx and type(opts.path) == "table" then
            how = opts.how
            mode = legMode(how, stop)
            pts = opts.path
            warm(pts)
            yard = opts.yards
            if type(yard) ~= "number" and cursor and pts[#pts] then
                yard = yards(cursor, pts[#pts])
            end
        elseif type(plan) == "function" and cursor and stop then
            local ok, path, plannedHow, plannedY = pcall(plan, cursor, stop, { trailReached = opts.trailReached })
            if ok and type(path) == "table" then
                how = plannedHow
                mode = legMode(how, stop)
                pts = path
                warm(pts)
                yard = plannedY
            else
                how = "direct"
                mode = legMode(how, stop)
                pts = { stop }
                warm(pts)
                yard = yards(cursor, stop)
            end
        else
            how = "direct"
            mode = legMode(how, stop)
            pts = stop and { stop } or {}
            warm(pts)
            yard = yards(cursor, stop)
        end
        if type(yard) ~= "number" then
            yard = 0
        end
        totalY = totalY + yard
        local leg = makeLeg(mode, cursor, stop, pts, yard, how, totalY)
        totalS = totalS + (leg.secs or 0)
        worst = worse(worst, leg.tier)
        legs[#legs + 1] = leg
        cursor = stop or cursor
    end
    Route._seq = (Route._seq or 0) + 1
    local atPt = opts.pt or 1
    if atPt < 1 then
        atPt = 1
    end
    local built = {
        id = opts.id or Route._seq,
        rev = 1,
        from = from,
        stops = stops,
        legs = legs,
        at = { leg = 1, pt = atPt },
        yards = totalY,
        secs = totalS,
        tier = worst,
        blocked = opts.blocked,
        arriveNode = opts.arriveNode or 18,
        arriveStop = opts.arriveStop or 12,
        stray = opts.stray or 60,
        offPath = opts.offPath and true or false,
        completeLegs = opts.completeLegs ~= false,
    }
    -- Walking geometry from the embedded planner, when a cached polyline is ready.
    -- Pending, combat, and unreachable legs keep the points already stored above.
    local WP = QM.WalkPolyline
    if WP and WP.Apply then
        pcall(WP.Apply, built, { trailReached = opts.trailReached })
    end
    return built
end

function Route.Left(route, here)
    if not route then
        return 0, 0
    end
    local leg = route.legs and route.legs[route.at.leg]
    if not leg then
        return 0, 0
    end
    local pts = leg.pts or {}
    local d = 0
    local start = route.at.pt or 1
    if here and pts[start] then
        d = yards(here, pts[start]) or 0
    end
    for k = start + 1, #pts do
        d = d + (yards(pts[k - 1], pts[k]) or 0)
    end
    for i = route.at.leg + 1, #route.legs do
        d = d + (route.legs[i].yards or 0)
    end
    return d, d / Route.WALK_YPS
end

-- Move at.pt forward only. A point farther than the stray distance is ignored when
-- offPath is set, so standing off the road does not skip ahead. rev grows only when
-- the place on the route actually changes. Returns remaining yards and seconds,
-- or nil when the points cannot be measured.
function Route.Advance(route, here)
    if not (route and here and route.legs and route.at) then
        return nil
    end
    local leg = route.legs[route.at.leg]
    if not leg or type(leg.pts) ~= "table" or #leg.pts == 0 then
        return nil
    end
    local pts = leg.pts
    local pt = route.at.pt or 1
    if pt < 1 then
        pt = 1
    end
    if pt > #pts then
        pt = #pts
    end
    local measured = false
    local best, bestD = pt, nil
    for j = pt, #pts do
        local d = yards(here, pts[j])
        if d then
            measured = true
        end
        if d and j > pt and type(route.blocked) == "function" then
            local okb, blocked = pcall(route.blocked, here, pts[j])
            if okb and blocked then
                d = nil
            end
        end
        if d and route.offPath and j > pt and d > (route.stray or 60) then
            d = nil
        end
        if d and (not bestD or d < bestD) then
            best, bestD = j, d
        end
    end
    if not measured then
        return nil
    end
    local moved = false
    if best > pt then
        pt = best
        moved = true
    end
    local last = pts[#pts]
    local endD = yards(here, last)
    if route.completeLegs and pt >= #pts and endD and endD <= (last.arrive or route.arriveStop or 12) and route.at.leg < #route.legs then
        route.at.leg = route.at.leg + 1
        route.at.pt = 1
        moved = true
    else
        if route.at.pt ~= pt then
            moved = true
        end
        route.at.pt = pt
    end
    if moved then
        route.rev = (route.rev or 1) + 1
    end
    return Route.Left(route, here)
end

-- Shared by the world map and the minimap. A taxi ride and the flight itself draw nothing.
function Route.Drawable(leg, onTaxi)
    if onTaxi then
        return false
    end
    if not leg or leg.mode == "flight" then
        return false
    end
    return true
end

-- Points still ahead on the active leg. Later stops are included only when this leg
-- is not the walk up to a flight master. Same list for both maps.
function Route.RemainingPoints(route, onTaxi)
    if not route or not route.legs or not route.at then
        return {}
    end
    local leg = route.legs[route.at.leg]
    if not Route.Drawable(leg, onTaxi) then
        return {}
    end
    local out = {}
    local pts = leg.pts or {}
    local start = route.at.pt or 1
    if start < 1 then
        start = 1
    end
    for k = start, #pts do
        out[#out + 1] = pts[k]
    end
    local to = leg.to
    local toMaster = to and to.verb == "flightstart"
    if not toMaster then
        for i = route.at.leg + 1, #route.legs do
            local nxt = route.legs[i]
            if nxt and Route.Drawable(nxt, onTaxi) and type(nxt.pts) == "table" and #nxt.pts > 0 then
                local start = 1
                local last = out[#out]
                local first = nxt.pts[1]
                if last and first then
                    if last == first then
                        start = 2
                    elseif type(last.wx) == "number" and type(first.wx) == "number" and last.wi == first.wi then
                        local dx, dy = last.wx - first.wx, last.wy - first.wy
                        if dx * dx + dy * dy <= 4 then
                            start = 2
                        end
                    end
                end
                for k = start, #nxt.pts do
                    out[#out + 1] = nxt.pts[k]
                end
            elseif nxt and nxt.to then
                out[#out + 1] = nxt.to
            end
        end
    end
    return out
end
