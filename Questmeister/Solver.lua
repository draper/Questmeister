-- Questmeister Solver.lua. One road search in world yards for an instance.
-- Roads come from QM.ROAD_DATA_V2. A zone missing there can use QM.ROAD_NODES.
-- The walker snaps to the nearest point on an edge, not only to a vertex.
-- A straight walk is kept for a short clear hop. Past that, a road is preferred
-- unless the ground is clear and the road is a long detour. Blocked ground never
-- cuts straight across. Unknown ground stays on a road that is not wildly longer.
local _, QM = ...

local Solver = {
    SNAP_YDS = 160,
    JOIN_YDS = 650,
    BORDER_YDS = 65,
    MAX_EXPAND = 20000,
    OFFROAD = 1.35,
    DIRECT_YARDS = 60,
    DETOUR_SHORT = 150,
    DETOUR_RATIO = 3.2,
    DETOUR_MIN = 400,
    UNKNOWN_RATIO = 4.0,
    SURF = { [1] = 1.0, [2] = 1.05, [3] = 1.08 },
}
QM.Solver = Solver

local function dist(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function surfCost(surf)
    return Solver.SURF[surf] or Solver.SURF[2]
end

local function segState(wi, x1, y1, x2, y2)
    local T = QM.Terrain
    if T and T.segmentState then
        return T.segmentState(wi, x1, y1, x2, y2)
    end
    return "unknown"
end

local function penOf(state)
    if state == "blocked" then
        return 2
    end
    if state == "unknown" then
        return 1
    end
    return 0
end

function Solver.reset()
    Solver._built = {}
end

local function worldOf(map, mx, my)
    local zf = QM.ZF
    if zf and zf.worldPos and map and mx and my then
        return zf.worldPos(map, mx, my)
    end
    return nil
end

local function normPoint(p)
    if type(p) ~= "table" then
        return nil
    end
    local mx, my = p.mx or p.x, p.my or p.y
    if type(mx) == "number" and mx > 1 then
        mx = mx / 100
    end
    if type(my) == "number" and my > 1 then
        my = my / 100
    end
    local wx, wy, wi = p.wx, p.wy, p.wi
    if wi == nil then
        wi = p.inst
    end
    if (type(wx) ~= "number" or type(wy) ~= "number") and mx and my then
        local a, b, c = worldOf(p.map, mx, my)
        if type(a) == "number" then
            wx, wy, wi = a, b, c or wi
        end
    end
    local data = QM.ROAD_DATA_V2
    local zone = data and data.zones and p.map and data.zones[p.map]
    if wi == nil and zone and zone.inst ~= nil then
        wi = zone.inst
    end
    if type(wx) ~= "number" or type(wy) ~= "number" then
        return nil
    end
    return {
        map = p.map, x = mx, y = my, wx = wx, wy = wy, wi = wi or 0,
        title = p.title, stop = p.stop, verb = p.verb, arrive = p.arrive,
    }
end

local function addLink(g, a, b, yds, surf)
    if not a or not b or a == b or type(yds) ~= "number" or yds < 0 then
        return
    end
    local lo, hi = a, b
    if lo > hi then
        lo, hi = hi, lo
    end
    local mark = tostring(lo) .. ":" .. tostring(hi) .. ":" .. tostring(yds)
    if g.seen[mark] then
        return
    end
    g.seen[mark] = true
    local na, nb = g.nodes[a], g.nodes[b]
    if not na or not nb then
        return
    end
    local edge = {
        a = a, b = b, yds = yds, surf = surf or 1,
        ax = na.wx, ay = na.wy, bx = nb.wx, by = nb.wy,
        amx = na.x, amy = na.y, bmx = nb.x, bmy = nb.y,
        amap = na.map, bmap = nb.map,
    }
    g.edges[#g.edges + 1] = edge
    g.adj[a] = g.adj[a] or {}
    g.adj[b] = g.adj[b] or {}
    g.adj[a][#g.adj[a] + 1] = { to = b, yds = yds, surf = edge.surf }
    g.adj[b][#g.adj[b] + 1] = { to = a, yds = yds, surf = edge.surf }
end

local function bucketAdd(buckets, edge)
    local cell = Solver.SNAP_YDS
    local minx = math.min(edge.ax, edge.bx) - cell
    local maxx = math.max(edge.ax, edge.bx) + cell
    local miny = math.min(edge.ay, edge.by) - cell
    local maxy = math.max(edge.ay, edge.by) + cell
    local x0, x1 = math.floor(minx / cell), math.floor(maxx / cell)
    local y0, y1 = math.floor(miny / cell), math.floor(maxy / cell)
    for x = x0, x1 do
        for y = y0, y1 do
            local k = x .. ":" .. y
            local list = buckets[k]
            if not list then
                list = {}
                buckets[k] = list
            end
            list[#list + 1] = edge
        end
    end
end

local function finishGraph(g)
    for _, list in pairs(g.adj) do
        table.sort(list, function(p, q)
            if p.to == q.to then
                return p.yds < q.yds
            end
            return p.to < q.to
        end)
    end
    g.buckets = {}
    for i = 1, #g.edges do
        bucketAdd(g.buckets, g.edges[i])
    end
end

local function legacyNodes()
    if type(QM.ROAD_NODES) == "table" and type(QM.ROAD_EDGES) == "table" then
        return QM.ROAD_NODES, QM.ROAD_EDGES
    end
    if type(QM_ROAD_NODES) == "table" and type(QM_ROAD_EDGES) == "table" then
        return QM_ROAD_NODES, QM_ROAD_EDGES
    end
    return nil, nil
end

local function fraction(v)
    if type(v) ~= "number" then
        return nil
    end
    if v > 1 then
        return v / 100
    end
    return v
end

local function build(wi)
    local g = { nodes = {}, adj = {}, edges = {}, seen = {}, maps = {} }
    local data = QM.ROAD_DATA_V2
    local zones = data and data.zones or {}
    local function nodeParts(n)
        if type(n) ~= "table" then
            return nil
        end
        if type(n.wx) == "number" then
            return n.wx, n.wy, n.mx, n.my
        end
        return n[1], n[2], n[3], n[4]
    end
    local function edgeParts(e)
        if type(e) ~= "table" then
            return nil
        end
        if type(e.a) == "number" or type(e.yds) == "number" then
            return e.a, e.b, e.yds, e.surf
        end
        return e[1], e[2], e[3], e[4]
    end
    for map, zone in pairs(zones) do
        if type(zone) == "table" and zone.inst == wi and type(zone.nodes) == "table" and #zone.nodes > 0 then
            g.maps[map] = true
            for i, n in ipairs(zone.nodes) do
                local wx, wy, mx, my = nodeParts(n)
                local id = map * 1000000 + i
                g.nodes[id] = {
                    id = id, map = map, wx = wx, wy = wy, x = mx, y = my, wi = wi,
                }
            end
            if type(zone.edges) == "table" then
                for _, e in ipairs(zone.edges) do
                    local a, b, yds, surf = edgeParts(e)
                    addLink(g, map * 1000000 + (a or 0), map * 1000000 + (b or 0), yds, surf or 1)
                end
            end
        end
    end
    local links = data and data.links
    if type(links) == "table" then
        local function linkParts(L)
            if type(L) ~= "table" then
                return nil
            end
            if type(L.z1) == "number" or type(L.yds) == "number" then
                return L.z1, L.n1, L.z2, L.n2, L.yds
            end
            return L[1], L[2], L[3], L[4], L[5]
        end
        for _, L in ipairs(links) do
            local z1, n1, z2, n2, yds = linkParts(L)
            local id1 = (z1 or 0) * 1000000 + (n1 or 0)
            local id2 = (z2 or 0) * 1000000 + (n2 or 0)
            local na, nb = g.nodes[id1], g.nodes[id2]
            if na and nb then
                if type(yds) ~= "number" then
                    yds = dist(na.wx, na.wy, nb.wx, nb.wy)
                end
                addLink(g, id1, id2, yds, 1)
            end
        end
    end
    local nodes, edges = legacyNodes()
    if nodes and edges then
        local idOf = {}
        local nextId = 900000000
        for name, n in pairs(nodes) do
            local map = n.map
            if map and not g.maps[map] then
                local mx, my = fraction(n.x), fraction(n.y)
                local wx, wy, inst = n.wx, n.wy, n.wi
                if type(wx) ~= "number" or type(wy) ~= "number" then
                    wx, wy, inst = worldOf(map, mx, my)
                end
                if type(wx) == "number" and type(wy) == "number" and (inst or 0) == wi then
                    nextId = nextId + 1
                    idOf[name] = nextId
                    g.nodes[nextId] = {
                        id = nextId, map = map, wx = wx, wy = wy, x = mx, y = my, wi = wi,
                    }
                end
            end
        end
        for _, e in ipairs(edges) do
            if e.mode ~= "flight" then
                local a, b = idOf[e.a], idOf[e.b]
                local yds = e.yd or e.yds
                if a and b and type(yds) ~= "number" then
                    local na, nb = g.nodes[a], g.nodes[b]
                    yds = dist(na.wx, na.wy, nb.wx, nb.wy)
                end
                addLink(g, a, b, yds, 1)
            end
        end
    end
    g.zbox = {}
    for _, n in pairs(g.nodes) do
        local map = n.map
        if map and type(n.wx) == "number" and type(n.wy) == "number" then
            local box = g.zbox[map]
            if not box then
                g.zbox[map] = { minX = n.wx, maxX = n.wx, minY = n.wy, maxY = n.wy }
            else
                if n.wx < box.minX then
                    box.minX = n.wx
                elseif n.wx > box.maxX then
                    box.maxX = n.wx
                end
                if n.wy < box.minY then
                    box.minY = n.wy
                elseif n.wy > box.maxY then
                    box.maxY = n.wy
                end
            end
        end
    end
    -- Join road ends that meet across a zone border in this instance.
    local cell = Solver.BORDER_YDS
    local boxes = {}
    for id, n in pairs(g.nodes) do
        local k = math.floor(n.wx / cell) .. ":" .. math.floor(n.wy / cell)
        local box = boxes[k]
        if not box then
            box = {}
            boxes[k] = box
        end
        box[#box + 1] = id
    end
    for id, n in pairs(g.nodes) do
        local cx = math.floor(n.wx / cell)
        local cy = math.floor(n.wy / cell)
        for ox = -1, 1 do
            for oy = -1, 1 do
                local box = boxes[(cx + ox) .. ":" .. (cy + oy)]
                if box then
                    for i = 1, #box do
                        local other = box[i]
                        local m = g.nodes[other]
                        if other > id and m.map ~= n.map then
                            local gap = dist(n.wx, n.wy, m.wx, m.wy)
                            if gap <= Solver.BORDER_YDS then
                                addLink(g, id, other, gap, 1)
                            end
                        end
                    end
                end
            end
        end
    end
    finishGraph(g)
    return g
end

local function graph(wi)
    Solver._built = Solver._built or {}
    local g = Solver._built[wi]
    if not g then
        g = build(wi)
        Solver._built[wi] = g
    end
    return g
end

local function project(px, py, edge)
    local dx, dy = edge.bx - edge.ax, edge.by - edge.ay
    local len2 = dx * dx + dy * dy
    local t = 0
    if len2 > 1e-8 then
        t = ((px - edge.ax) * dx + (py - edge.ay) * dy) / len2
        if t < 0 then
            t = 0
        elseif t > 1 then
            t = 1
        end
    end
    local x = edge.ax + (edge.bx - edge.ax) * t
    local y = edge.ay + (edge.by - edge.ay) * t
    return x, y, t, dist(px, py, x, y)
end

local function nearestSnap(g, wi, px, py)
    local cell = Solver.SNAP_YDS
    local join = Solver.JOIN_YDS
    if type(join) ~= "number" or join < cell then
        join = cell
    end
    local cx, cy = math.floor(px / cell), math.floor(py / cell)
    local function search(limit, radius)
        local best
        local seen = {}
        for ox = -radius, radius do
            for oy = -radius, radius do
                local list = g.buckets[(cx + ox) .. ":" .. (cy + oy)]
                if list then
                    for i = 1, #list do
                        local edge = list[i]
                        if not seen[edge] then
                            seen[edge] = true
                            local x, y, t, gap = project(px, py, edge)
                            if gap <= limit then
                                local state = segState(wi, px, py, x, y)
                                local pen = penOf(state)
                                if pen < 2 and (not best or pen < best.pen or (pen == best.pen and gap < best.dist)) then
                                    best = { edge = edge, x = x, y = y, t = t, dist = gap, state = state, pen = pen }
                                end
                            end
                        end
                    end
                end
            end
        end
        return best
    end
    -- The 160 yd neighborhood is enough when the walker is already on a road.
    -- Farther objectives still join the nearest edge inside JOIN_YDS.
    local near = search(cell, 1)
    if near then
        return near
    end
    local reach = math.ceil(join / cell)
    if reach < 1 then
        reach = 1
    end
    return search(join, reach)
end

local function heapPush(h, item)
    h[#h + 1] = item
    local i = #h
    while i > 1 do
        local p = math.floor(i / 2)
        local a, b = h[i], h[p]
        local swap = false
        if a.f < b.f - 1e-9 then
            swap = true
        elseif math.abs(a.f - b.f) <= 1e-9 and a.id < b.id then
            swap = true
        end
        if not swap then
            break
        end
        h[i], h[p] = b, a
        i = p
    end
end

local function heapPop(h)
    local top = h[1]
    local last = h[#h]
    h[#h] = nil
    if not last or not top or top == last then
        return top
    end
    h[1] = last
    local i = 1
    while true do
        local l, r = i * 2, i * 2 + 1
        local s = i
        if h[l] and (h[l].f < h[s].f - 1e-9 or (math.abs(h[l].f - h[s].f) <= 1e-9 and h[l].id < h[s].id)) then
            s = l
        end
        if h[r] and (h[r].f < h[s].f - 1e-9 or (math.abs(h[r].f - h[s].f) <= 1e-9 and h[r].id < h[s].id)) then
            s = r
        end
        if s == i then
            break
        end
        h[i], h[s] = h[s], h[i]
        i = s
    end
    return top
end

local function linkExtra(extra, a, b, yds, surf)
    extra[a] = extra[a] or {}
    extra[b] = extra[b] or {}
    extra[a][#extra[a] + 1] = { to = b, yds = yds, surf = surf or 1 }
    extra[b][#extra[b] + 1] = { to = a, yds = yds, surf = surf or 1 }
end

local function neighbors(g, extra, id)
    local out = {}
    local base = g.adj[id]
    if base then
        for i = 1, #base do
            out[#out + 1] = base[i]
        end
    end
    local more = extra[id]
    if more then
        for i = 1, #more do
            out[#out + 1] = more[i]
        end
    end
    return out
end

local function virtualNode(id, map, wx, wy, mx, my, wi)
    return { id = id, map = map, wx = wx, wy = wy, x = mx, y = my, wi = wi, virtual = true }
end

local function mix(a, b, t)
    if type(a) ~= "number" or type(b) ~= "number" then
        return a or b
    end
    return a + (b - a) * t
end

-- Gerenzo Wrenchwhistle stands on the platform above Cragpool Lake. The climb
-- starts at 66.4, 37.7. The objective stays at 63.9, 39.9.
Solver.GERENZO_MAP = 1442
Solver.GERENZO_X = 0.639
Solver.GERENZO_Y = 0.399
Solver.TRAIL_X = 0.664
Solver.TRAIL_Y = 0.377
Solver.TRAIL_REACH = 30
Solver.TRAIL_CORRIDOR = 30
Solver.GERENZO_ARRIVE = 12
Solver.GERENZO_PLATFORM = 60
Solver.TRAIL_LABEL = "Trail start to Gerenzo"

local function asFrac(v)
    if type(v) ~= "number" then
        return nil
    end
    if v > 1 then
        return v / 100
    end
    return v
end

function Solver.isGerenzoGoal(goal)
    if type(goal) ~= "table" then
        return false
    end
    local map = goal.map or goal.uiMapID
    local x, y = asFrac(goal.x or goal.mx), asFrac(goal.y or goal.my)
    if map ~= Solver.GERENZO_MAP or not x or not y then
        return false
    end
    return math.abs(x - Solver.GERENZO_X) < 0.003 and math.abs(y - Solver.GERENZO_Y) < 0.003
end

function Solver.trailPoint()
    local p = {
        map = Solver.GERENZO_MAP,
        x = Solver.TRAIL_X,
        y = Solver.TRAIL_Y,
        title = Solver.TRAIL_LABEL,
        label = Solver.TRAIL_LABEL,
    }
    local wx, wy, wi = worldOf(p.map, p.x, p.y)
    if type(wx) == "number" then
        p.wx, p.wy, p.wi = wx, wy, wi
    end
    return p
end

local function trailYards(from, trail)
    if not (from and trail and type(from.wx) == "number" and type(trail.wx) == "number" and from.wi == trail.wi) then
        return nil
    end
    return dist(from.wx, from.wy, trail.wx, trail.wy)
end

-- True when the walker is at the trail start, or already on the climb toward Gerenzo.
function Solver.atGerenzoTrail(from)
    from = normPoint(from)
    local trail = Solver.trailPoint()
    local goal = normPoint({ map = Solver.GERENZO_MAP, x = Solver.GERENZO_X, y = Solver.GERENZO_Y })
    local toTrail = trailYards(from, trail)
    if not (toTrail and goal) then
        return false
    end
    if toTrail <= Solver.TRAIL_REACH then
        return true
    end
    local vx, vy = goal.wx - trail.wx, goal.wy - trail.wy
    local px, py = from.wx - trail.wx, from.wy - trail.wy
    local len2 = vx * vx + vy * vy
    if len2 <= 0 then
        return false
    end
    local t = (px * vx + py * vy) / len2
    if t <= 0 or t > 1 then
        return false
    end
    local cx, cy = trail.wx + t * vx, trail.wy + t * vy
    local off = dist(from.wx, from.wy, cx, cy)
    return off <= Solver.TRAIL_CORRIDOR
end

-- Trail start to visit before Gerenzo, or nil when the walker has already reached it.
function Solver.gerenzoVia(from, goal, opts)
    opts = opts or {}
    if opts.trailReached or not Solver.isGerenzoGoal(goal) then
        return nil
    end
    from, goal = normPoint(from), normPoint(goal)
    if not from or not goal or from.wi ~= goal.wi then
        return nil
    end
    if dist(from.wx, from.wy, goal.wx, goal.wy) <= Solver.GERENZO_PLATFORM then
        return nil
    end
    if Solver.atGerenzoTrail(from) then
        return nil
    end
    return Solver.trailPoint()
end

local function stitchVia(first, second)
    if not (first and second and type(first.pts) == "table" and type(second.pts) == "table") then
        return nil
    end
    local pts = {}
    for i = 1, #first.pts do
        local p = first.pts[i]
        local q = {
            map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy, wi = p.wi,
            label = p.label, title = p.title, verb = p.verb, arrive = p.arrive,
        }
        if i == #first.pts then
            q.stop = nil
            q.label = q.label or Solver.TRAIL_LABEL
            q.title = q.title or q.label
        elseif p.stop then
            q.stop = p.stop
        end
        pts[#pts + 1] = q
    end
    local last = pts[#pts]
    for i = 1, #second.pts do
        local p = second.pts[i]
        local dup = last and p and type(p.wx) == "number" and type(last.wx) == "number"
            and dist(last.wx, last.wy, p.wx, p.wy) <= 2
        if not (dup and i == 1) then
            pts[#pts + 1] = p
            last = p
        end
    end
    local how = (first.how == "roads" or second.how == "roads") and "roads" or (second.how or first.how or "direct")
    local yards = (first.yards or 0) + (second.yards or 0)
    return {
        pts = pts,
        how = how,
        yards = yards,
        terrain = second.terrain or first.terrain,
        cost = (first.cost or 0) + (second.cost or 0),
    }
end

-- Search from `from` to `goal`. Both need world yards. Returns nil when no walk is allowed.
local function solveWalk(from, goal)
    from, goal = normPoint(from), normPoint(goal)
    if not from or not goal then
        return nil
    end
    if from.wi ~= goal.wi then
        return nil
    end
    local wi = from.wi or 0
    local straight = dist(from.wx, from.wy, goal.wx, goal.wy)
    local directState = segState(wi, from.wx, from.wy, goal.wx, goal.wy)
    local directCost = nil
    if directState == "clear" then
        directCost = straight
    elseif directState == "unknown" then
        directCost = straight * Solver.OFFROAD
    end
    local gph = graph(wi)
    -- A legacy test stub parks a map at mapId * 100000 yards. That is not the
    -- frame the road nodes were measured in, so the guide keeps the leg.
    local function inZoneFrame(pt)
        local box = pt and gph.zbox and gph.zbox[pt.map]
        if not box then
            return true
        end
        local wx, wy = pt.wx, pt.wy
        if type(wx) ~= "number" or type(wy) ~= "number" then
            return false
        end
        if wx < box.minX - 5000 or wx > box.maxX + 5000 then
            return false
        end
        if wy < box.minY - 5000 or wy > box.maxY + 5000 then
            return false
        end
        return true
    end
    if not (inZoneFrame(from) and inZoneFrame(goal)) then
        return nil
    end
    local startSnap = nearestSnap(gph, wi, from.wx, from.wy)
    local goalSnap = nearestSnap(gph, wi, goal.wx, goal.wy)
    local roadCost, roadPts
    if startSnap and goalSnap then
        local nodes = {}
        local extra = {}
        local sid, gid = -1, -2
        nodes[sid] = virtualNode(sid, from.map, from.wx, from.wy, from.x, from.y, wi)
        nodes[gid] = virtualNode(gid, goal.map, goal.wx, goal.wy, goal.x, goal.y, wi)
        local function place(snap, id)
            local edge = snap.edge
            local map = edge.amap
            if snap.t >= 0.5 and edge.bmap then
                map = edge.bmap
            end
            local mx = mix(edge.amx, edge.bmx, snap.t)
            local my = mix(edge.amy, edge.bmy, snap.t)
            nodes[id] = virtualNode(id, map, snap.x, snap.y, mx, my, wi)
            local yds = edge.yds or dist(edge.ax, edge.ay, edge.bx, edge.by)
            if snap.t <= 0.002 then
                linkExtra(extra, id, edge.a, 0, edge.surf)
            elseif snap.t >= 0.998 then
                linkExtra(extra, id, edge.b, 0, edge.surf)
            else
                linkExtra(extra, id, edge.a, yds * snap.t, edge.surf)
                linkExtra(extra, id, edge.b, yds * (1 - snap.t), edge.surf)
            end
            return id
        end
        local sSnap = place(startSnap, -3)
        local gSnap = place(goalSnap, -4)
        local entry = dist(from.wx, from.wy, startSnap.x, startSnap.y)
        local entryMult = startSnap.state == "unknown" and Solver.OFFROAD or 1
        linkExtra(extra, sid, sSnap, entry * entryMult, 1)
        local exitD = dist(goalSnap.x, goalSnap.y, goal.wx, goal.wy)
        local exitMult = goalSnap.state == "unknown" and Solver.OFFROAD or 1
        linkExtra(extra, gSnap, gid, exitD * exitMult, 1)
        if startSnap.edge == goalSnap.edge then
            local span = math.abs(startSnap.t - goalSnap.t) * (startSnap.edge.yds or dist(startSnap.edge.ax, startSnap.edge.ay, startSnap.edge.bx, startSnap.edge.by))
            linkExtra(extra, sSnap, gSnap, span, startSnap.edge.surf)
        end
        local gScore, parent = {}, {}
        gScore[sid] = 0
        local open = {}
        local seq = 0
        heapPush(open, { f = straight, id = sid, g = 0 })
        local closed = {}
        local expanded = 0
        local reached
        while open[1] and expanded < Solver.MAX_EXPAND do
            local cur = heapPop(open)
            if not closed[cur.id] and (not gScore[cur.id] or cur.g <= gScore[cur.id] + 1e-6) then
                if cur.id == gid then
                    reached = cur.g
                    break
                end
                closed[cur.id] = true
                expanded = expanded + 1
                local here = nodes[cur.id] or gph.nodes[cur.id]
                local hx, hy = goal.wx, goal.wy
                local nlist = neighbors(gph, extra, cur.id)
                for i = 1, #nlist do
                    local e = nlist[i]
                    if not closed[e.to] then
                        local step = (e.yds or 0) * surfCost(e.surf)
                        local ng = cur.g + step
                        if not gScore[e.to] or ng + 1e-6 < gScore[e.to] then
                            gScore[e.to] = ng
                            parent[e.to] = cur.id
                            local nxt = nodes[e.to] or gph.nodes[e.to]
                            local h = 0
                            if nxt then
                                h = dist(nxt.wx, nxt.wy, hx, hy)
                            end
                            seq = seq + 1
                            heapPush(open, { f = ng + h, id = e.to, g = ng })
                        end
                    end
                end
            end
        end
        if reached then
            roadCost = reached
            local chain = {}
            local id = gid
            while id do
                local node = nodes[id] or gph.nodes[id]
                if node and id ~= sid then
                    chain[#chain + 1] = node
                end
                id = parent[id]
            end
            local pts = {}
            for i = #chain, 1, -1 do
                local n = chain[i]
                if n.id ~= gid then
                    local prev = pts[#pts]
                    if not prev or dist(prev.wx, prev.wy, n.wx, n.wy) > 2 then
                        pts[#pts + 1] = {
                            map = n.map, x = n.x, y = n.y, wx = n.wx, wy = n.wy, wi = wi,
                        }
                    end
                end
            end
            local last = pts[#pts]
            if not last or dist(last.wx, last.wy, goal.wx, goal.wy) > 2 then
                pts[#pts + 1] = {
                    map = goal.map, x = goal.x, y = goal.y, wx = goal.wx, wy = goal.wy, wi = wi,
                    title = goal.title, stop = true, verb = goal.verb, arrive = goal.arrive,
                }
            else
                last.title = goal.title
                last.stop = true
                last.verb = goal.verb
                last.arrive = goal.arrive
                last.map = goal.map or last.map
                last.x = goal.x or last.x
                last.y = goal.y or last.y
            end
            roadPts = pts
        end
    end
    local roadYards = nil
    if roadPts then
        roadYards = 0
        local prev = from
        for i = 1, #roadPts do
            roadYards = roadYards + dist(prev.wx, prev.wy, roadPts[i].wx, roadPts[i].wy)
            prev = roadPts[i]
        end
    end
    -- A short clear walk may leave the roads. A longer walk stays on them unless the
    -- road itself is a long detour. Unknown ground does not count as a clear shortcut.
    local function preferDirect()
        if directState == "blocked" then
            return false
        end
        if not roadYards then
            return true
        end
        if straight <= Solver.DIRECT_YARDS then
            return true
        end
        if straight <= Solver.DETOUR_SHORT and directState == "clear" then
            return true
        end
        if directState == "clear" then
            if roadYards > straight * Solver.DETOUR_RATIO and roadYards > Solver.DETOUR_MIN then
                return true
            end
            return false
        end
        if directState == "unknown" and roadYards <= straight * Solver.UNKNOWN_RATIO then
            return false
        end
        return true
    end
    if preferDirect() then
        return {
            pts = { {
                map = goal.map, x = goal.x, y = goal.y, wx = goal.wx, wy = goal.wy, wi = wi,
                title = goal.title, stop = true, verb = goal.verb, arrive = goal.arrive,
            } },
            how = "direct",
            yards = straight,
            terrain = directState,
            cost = directCost,
        }
    end
    if not roadPts then
        return nil
    end
    return {
        pts = roadPts,
        how = "roads",
        yards = roadYards,
        terrain = directState,
        cost = roadCost,
    }
end

function Solver.solve(from, goal, opts)
    local via = Solver.gerenzoVia(from, goal, opts)
    if via then
        local first = solveWalk(from, via)
        local second = solveWalk(via, goal)
        if first and not second then
            -- The climb from the trail start to the platform is not a road. Keep
            -- Gerenzo as the end of the leg after the trail start.
            local a, b = normPoint(via), normPoint(goal)
            if a and b then
                second = {
                    pts = { {
                        map = b.map, x = b.x, y = b.y, wx = b.wx, wy = b.wy, wi = b.wi,
                        title = b.title, stop = true, verb = b.verb, arrive = b.arrive,
                    } },
                    how = "direct",
                    yards = dist(a.wx, a.wy, b.wx, b.wy),
                }
            end
        end
        local joined = stitchVia(first, second)
        if joined then
            return joined
        end
    end
    return solveWalk(from, goal)
end
